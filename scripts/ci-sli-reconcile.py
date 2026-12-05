#!/usr/bin/env python3
"""Offline, report-only CI feedback SLI. Read one JSON snapshot; print JSON.

Supply a cohort of eligible jae-labs PR revisions, not a list of CI runs.
revision_id identifies an occurrence (a PR may revisit the same SHA).
eligible_at is when the revision first qualified, never runner/commit time.
Leave superseded_at absent unless authoritative; cancellation is not evidence.
An attempt is an authenticated observation of the configured required verdict
for that revision, not an arbitrary green job or a successful telemetry upload.
failure_kind=code requires corroborated author-actionable evidence.

Set eligibility_complete and verdicts_complete true only after reconciling all
pages, repositories, deliveries, retry attempts and the collection window up
to as_of. Incomplete input suppresses SLI publication; this tool does not
verify collector claims. A snapshot of open PRs is not a historical ledger.
"""
import argparse
import json
import re
import sys
from collections import Counter, defaultdict
from datetime import datetime, timedelta, timezone

UTC = timezone.utc
TERMINAL = {"success", "failure", "cancelled", "timed_out", "skipped", "neutral",
            "action_required", "stale", "startup_failure"}
BAD = {"missing", "no_usable_verdict", "late"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def timestamp(value):
    require(isinstance(value, str) and re.fullmatch(
        r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|[+-]\d{2}:\d{2})", value),
        "expected timestamp with explicit UTC offset")
    return datetime.fromisoformat(value.replace("Z", "+00:00")).astimezone(UTC)


def iso(value):
    return value.isoformat().replace("+00:00", "Z")


def token(value):
    require(isinstance(value, str) and value.strip() == value and 0 < len(value) <= 256,
            "expected non-empty identifier")
    return value


def key(row):
    repo, pr = row["repo"], row["pr"]
    require(isinstance(repo, str) and re.fullmatch(r"jae-labs/[a-z0-9._-]+", repo),
            "expected lowercase jae-labs/repository")
    require(type(pr) is int and pr > 0, "PR must be a positive integer")
    return repo, pr, token(row["revision_id"])


def sha(row):
    value = row["head_sha"]
    require(isinstance(value, str) and re.fullmatch(r"[a-fA-F0-9]{40}", value),
            "expected full head SHA")
    return value.lower()


def unique(mapping, identity, record):
    require(identity not in mapping or mapping[identity] == record,
            "conflicting duplicate identity; snapshot is not reconcilable")
    mapping[identity] = record


def reconcile(data):
    now = timestamp(data["as_of"])
    seconds = data["deadline_seconds"]
    require(type(seconds) is int and 0 < seconds <= 86400 * 30, "invalid deadline_seconds")
    flags = {k: data[k] for k in ("eligibility_complete", "verdicts_complete")}
    require(all(type(v) is bool for v in flags.values()), "coverage flags must be booleans")
    require(all(isinstance(data[k], list) for k in ("revisions", "attempts")), "expected lists")
    revisions, attempts = {}, defaultdict(dict)
    for row in data["revisions"]:
        start = timestamp(row["eligible_at"])
        end = timestamp(row["superseded_at"]) if row.get("superseded_at") is not None else None
        require(end is None or end >= start, "supersession precedes eligibility")
        unique(revisions, key(row), (sha(row), start, end))
    for row in data["attempts"]:
        ident = key(row)
        require(ident in revisions and sha(row) == revisions[ident][0],
                "attempt is not linked to the exact eligible PR revision")
        finish = timestamp(row["finished_at"])
        require(finish >= revisions[ident][1], "attempt predates eligibility")
        result = row["conclusion"]
        kind = row.get("failure_kind", "unknown")
        require(result in TERMINAL and kind in {"code", "infra", "unknown"}, "unknown verdict")
        require(kind == "unknown" or result == "failure", "failure_kind requires a failure")
        unique(attempts[ident], token(row["attempt_id"]), (finish, result, kind))

    rows, counts = [], defaultdict(Counter)
    for ident, (head, start, end) in sorted(revisions.items()):
        if start > now:
            continue
        repo, pr, revision = ident
        deadline = start + timedelta(seconds=seconds)
        # A tie at supersession is conservatively NOT assigned to the old head.
        seen = sorted((t, aid, c, k) for aid, (t, c, k) in attempts[ident].items()
                      if t <= now and (end is None or t < end))
        first = next((a for a in seen if a[2] == "success" or
                      (a[2] == "failure" and a[3] == "code")), None)
        if first and first[0] <= deadline:
            # Mature the whole cohort before reporting its ratio (no early-green bias).
            status = "good" if now >= deadline else "provisional_good"
        elif end is not None and end <= now and end < deadline:
            status = "superseded"
        elif now < deadline:
            status = "pending"
        elif not flags["verdicts_complete"]:
            status = "unobserved"
        elif first:
            status = "late"
        elif any(a[0] <= deadline for a in seen):
            status = "no_usable_verdict"
        else:
            status = "missing"
        counts[repo][status] += 1
        rows.append(dict(repo=repo, pr=pr, revision_id=revision, head_sha=head,
                         eligible_at=iso(start), deadline_at=iso(deadline), status=status,
                         observations=len(seen), first_usable_attempt=first[1] if first else None,
                         conclusion=first[2] if first else None,
                         feedback_seconds=(first[0] - start).total_seconds() if first else None))

    def summary(counter):
        good, bad = counter["good"], sum(counter[s] for s in BAD)
        n = good + bad
        return dict(good=good, bad=bad, denominator=n,
                    sli=good / n if n and all(flags.values()) else None,
                    statuses=dict(sorted(counter.items())))

    return dict(as_of=iso(now), deadline_seconds=seconds, **flags,
                summary=summary(sum(counts.values(), Counter())),
                by_repo={repo: summary(c) for repo, c in sorted(counts.items())}, rows=rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("snapshot", nargs="?", type=argparse.FileType("r"), default=sys.stdin)
    args = parser.parse_args()
    try:
        report = reconcile(json.load(args.snapshot))
    except (ValueError, KeyError, TypeError, OverflowError) as exc:
        parser.exit(2, f"invalid snapshot: {exc}\n")
    print(json.dumps(report, indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
