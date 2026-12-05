#!/usr/bin/env python3
"""Read GitHub check results for an explicit, externally captured PR ledger.

No GitHub writes, repository checkout, PR payload execution, or Honeycomb export.
"""
import argparse
from collections import defaultdict
from datetime import datetime, timezone
import json
import os
import re
import sys
from urllib.error import URLError
from urllib.parse import urlparse
from urllib.request import HTTPRedirectHandler, Request, build_opener

PAGE_SIZE = 100
MAX_PAGES = 10
REPO = re.compile(r"jae-labs/[a-z0-9._-]+", re.ASCII)
SHA = re.compile(r"[0-9a-f]{40}", re.ASCII)
CONCLUSIONS = {"success", "failure", "neutral", "cancelled", "skipped", "timed_out", "action_required", "stale", "startup_failure"}


class SameHostOnly(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        target = urlparse(newurl)
        if target.scheme != "https" or target.netloc != "api.github.com":
            raise ValueError("GitHub redirected outside its API host")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def request_page(repo, sha, page, token=None):
    if not REPO.fullmatch(repo) or not SHA.fullmatch(sha):
        raise ValueError("Expected a JAE Labs repository and exact 40-character check SHA")
    url = f"https://api.github.com/repos/{repo}/commits/{sha}/check-runs?filter=all&per_page={PAGE_SIZE}&page={page}"
    headers = {
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "jae-labs-ci-sli-report-only",
    }
    if token:
        headers["Authorization"] = f"Bearer {token}"
    with build_opener(SameHostOnly()).open(Request(url, headers=headers), timeout=12) as result:
        return json.load(result)


def check_pages(fetch, repo, sha):
    seen = {}
    total = None
    for page in range(1, MAX_PAGES + 1):
        payload = fetch(repo, sha, page)
        current = payload["total_count"]
        if type(current) is not int or current < 0:
            raise ValueError("Invalid total_count")
        if total is not None and current != total:
            return [], False
        total = current
        for row in payload["check_runs"]:
            check_id = row["id"]
            if check_id in seen:
                return [], False
            seen[check_id] = row
        if len(seen) == total:
            # GitHub caps check history; do not claim a complete read at the cap.
            return list(seen.values()), total < PAGE_SIZE * MAX_PAGES
        if len(payload["check_runs"]) != PAGE_SIZE:
            return [], False
    return [], False


def reconcile_input(ledger, fetch, now):
    if type(ledger["eligibility_complete"]) is not bool:
        raise ValueError("eligibility_complete must explicitly be true or false")
    if type(ledger["deadline_seconds"]) is not int or ledger["deadline_seconds"] < 1:
        raise ValueError("deadline_seconds must be a positive integer")
    if now.tzinfo is None:
        raise ValueError("as_of must have an explicit timezone")
    cutoff = now.astimezone(timezone.utc)
    cached, attempts, gaps = {}, [], []
    revisions = []
    owners = defaultdict(set)
    for row in ledger["revisions"]:
        if row.get("check_sha"):
            owners[(row["repo"], row["check_sha"])].add((row["pr"], row["revision_id"]))
    for row in ledger["revisions"]:
        repo, sha = row["repo"], row.get("check_sha")
        if not REPO.fullmatch(repo) or not SHA.fullmatch(row["head_sha"]):
            raise ValueError("Out-of-scope repository or missing exact head SHA")
        revision = {key: row[key] for key in ("repo", "pr", "revision_id", "head_sha", "eligible_at")}
        if "superseded_at" in row:
            revision["superseded_at"] = row["superseded_at"]
        revisions.append(revision)
        app, name = row.get("check_app_id"), row.get("check_name", "Repository checks")
        if sha is None and app is None:
            gaps.append({"repo": repo, "revision_id": row["revision_id"], "reason": "check_identity_unbound"})
            continue
        if not isinstance(sha, str) or not SHA.fullmatch(sha) or type(app) is not int or app < 1 or not name:
            raise ValueError("Pin the exact check SHA, name, and positive application ID")
        eligible = datetime.fromisoformat(row["eligible_at"].replace("Z", "+00:00"))
        if eligible.tzinfo is None:
            raise ValueError("eligible_at must have an explicit timezone")
        key = (repo, sha)
        if len(owners[key]) != 1:
            gaps.append({"repo": repo, "revision_id": row["revision_id"], "reason": "ambiguous_check_association"})
            continue
        if key not in cached:
            try:
                cached[key] = check_pages(fetch, *key)
            except (URLError, OSError, ValueError, KeyError, TypeError):
                cached[key] = [], False
        runs, complete = cached[key]
        if not complete:
            gaps.append({"repo": repo, "revision_id": row["revision_id"], "reason": "check_history_unverified"})
            continue
        for check in runs:
            if check.get("name") != name or (check.get("app") or {}).get("id") != app:
                continue
            if check.get("status") != "completed":
                continue
            finished = check.get("completed_at")
            conclusion = check.get("conclusion")
            if check.get("head_sha") != sha or not finished or conclusion not in CONCLUSIONS:
                gaps.append({"repo": repo, "revision_id": row["revision_id"], "reason": "invalid_check_evidence"})
                continue
            try:
                timestamp = datetime.fromisoformat(finished.replace("Z", "+00:00"))
                if timestamp.tzinfo is None:
                    raise ValueError("timestamp needs timezone")
            except (TypeError, ValueError):
                gaps.append({"repo": repo, "revision_id": row["revision_id"], "reason": "invalid_check_timestamp"})
                continue
            if timestamp < eligible or timestamp > cutoff:
                continue
            attempt = {key: row[key] for key in ("repo", "pr", "revision_id", "head_sha")}
            attempt.update(attempt_id=str(check["id"]), finished_at=finished, conclusion=conclusion)
            if conclusion == "failure":
                # A red aggregate check is not positive proof of a code failure.
                attempt["failure_kind"] = "unknown"
            attempts.append(attempt)
    return {
        "as_of": cutoff.isoformat().replace("+00:00", "Z"),
        "deadline_seconds": ledger["deadline_seconds"],
        "eligibility_complete": ledger["eligibility_complete"],
        "verdicts_complete": not gaps,
        "revisions": revisions,
        "attempts": attempts,
    }, gaps


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ledger", type=argparse.FileType("r"))
    args = parser.parse_args()
    token = os.environ.get("GH_TOKEN")
    try:
        # Capture the cutoff before reads; a check finishing during collection
        # must not silently become part of this observation.
        now = datetime.now(timezone.utc)
        record, gaps = reconcile_input(json.load(args.ledger), lambda r, s, p: request_page(r, s, p, token), now)
    except (ValueError, KeyError, TypeError, OSError) as exc:
        parser.exit(2, f"Invalid input ledger: {exc}\n")
    for gap in gaps:
        print(json.dumps(gap), file=sys.stderr)
    print(json.dumps(record, indent=2, sort_keys=True))


if __name__ == "__main__":
    main()

