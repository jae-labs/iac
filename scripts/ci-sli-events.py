#!/usr/bin/env python3
"""Render proposed Honeycomb CI SLI events; stdout only, no network export."""
import argparse
from datetime import datetime
import hashlib
import json
import re

REPO = re.compile(r"jae-labs/[a-z0-9._-]+", re.ASCII)


def event_key(*fields):
    canonical = json.dumps(fields, separators=(",", ":"), ensure_ascii=True)
    return hashlib.sha256(canonical.encode()).hexdigest()


def repo_slug(value):
    if not isinstance(value, str) or not REPO.fullmatch(value):
        raise ValueError("Only jae-labs repositories are supported")
    return value


def aware_timestamp(value):
    stamp = datetime.fromisoformat(value.replace("Z", "+00:00"))
    if stamp.tzinfo is None:
        raise ValueError("Timestamp must include a timezone")
    return stamp


def as_count(value):
    if type(value) is not int or value < 0:
        raise ValueError("Coverage counts must be nonnegative integers")
    return value


CANONICAL_SCOPE = "jae-labs-v1"
CANONICAL_EVENT_KIND = "pr.analytics.ci_result"


def render(report, coverage, blockers=(), scope="pilot-v1"):
    if not isinstance(scope, str) or not re.fullmatch(r"[a-z0-9][a-z0-9._-]{0,62}", scope):
        raise ValueError("Set a stable, explicit policy scope")
    cutoff = aware_timestamp(report["as_of"])
    for flag in ("eligibility_complete", "verdicts_complete"):
        if type(report[flag]) is not bool:
            raise ValueError("Source coverage flags must be booleans")
    if type(report["deadline_seconds"]) is not int or report["deadline_seconds"] < 1:
        raise ValueError("Set the actual hard deadline of the scoring report")
    if scope == CANONICAL_SCOPE and report["deadline_seconds"] != 1200:
        raise ValueError("Canonical PR Analytics requires a 1200-second hard deadline")
    complete_source = report["eligibility_complete"] and report["verdicts_complete"]
    output, covered = {}, set()

    def put(fields):
        key = fields["ci.event.id"]
        fields["ci.policy.scope"] = scope
        if key in output and output[key] != fields:
            raise ValueError("Conflicting event identity in report")
        output[key] = fields

    for window in coverage:
        repo = repo_slug(window["repo"])
        if repo in covered:
            raise ValueError("Supply one reconciled coverage window per repository")
        expected, observed = as_count(window["expected"]), as_count(window["observed"])
        if type(window["complete"]) is not bool:
            raise ValueError("Window completeness needs explicit provenance")
        end = window["window_end"]
        if aware_timestamp(end) != cutoff:
            raise ValueError("Coverage must describe this exact scoring report cutoff")
        # A zero-volume complete window is not evidence that jobs are currently healthy.
        complete = complete_source and window["complete"] is True and expected == observed
        put({
            "event.kind": "ci.pr.coverage",
            "ci.event.id": event_key("coverage", scope, repo, end, report["deadline_seconds"]),
            "ci.repository": repo,
            "ci.coverage.window_end": end,
            "ci.coverage.expected": expected,
            "ci.coverage.observed": observed,
            "ci.coverage.complete": complete,
        })
        covered.add(repo)
    trusted = {x["ci.repository"] for x in output.values()
               if x["ci.coverage.complete"] and x["ci.coverage.expected"] > 0}
    feedback_rows = {}
    for row in report["rows"]:
        repo = repo_slug(row["repo"])
        status = row["status"]
        if repo not in trusted or status not in {"good", "late", "missing", "no_usable_verdict"}:
            continue
        if aware_timestamp(row["deadline_at"]) > cutoff:
            raise ValueError("Refusing to render an immature feedback event")
        if type(row["pr"]) is not int or row["pr"] < 1 or not row["revision_id"]:
            raise ValueError("Exact PR and revision occurrence are required")
        fields = {
            "event.kind": CANONICAL_EVENT_KIND if scope == CANONICAL_SCOPE else "ci.pr.feedback",
            "ci.event.id": event_key("feedback", scope, repo, row["pr"], row["revision_id"], report["deadline_seconds"]),
            "ci.repository": repo,
            "ci.pr.number": row["pr"],
            "ci.revision.id": row["revision_id"],
            "ci.revision.key": event_key(repo, row["pr"], row["revision_id"]),
            "ci.head.sha": row["head_sha"],
            "ci.feedback.deadline_at": row["deadline_at"],
            "ci.feedback.hard_deadline_seconds": report["deadline_seconds"],
            "ci.feedback.state": "decisive" if status == "good" else "blocked",
        }
        if status == "good":
            elapsed_ms = round(row["feedback_seconds"] * 1000)
            if not 0 <= elapsed_ms <= report["deadline_seconds"] * 1000:
                raise ValueError("Invalid elapsed time for qualifying verdict")
            fields["ci.feedback.elapsed_ms"] = elapsed_ms
        put(fields)
        feedback_rows[(repo, row["pr"], row["revision_id"])] = (row, fields)
    for blocker in blockers:
        repo = repo_slug(blocker["repo"])
        if type(blocker["active"]) is not bool:
            raise ValueError("Blocker activity requires explicit current-head evidence")
        if not blocker["active"] or repo not in trusted:
            continue
        observed = blocker["observed_at"]
        if aware_timestamp(observed) != cutoff:
            raise ValueError("Blocker evidence must be verified for this cutoff")
        key = (repo, blocker["pr"], blocker["revision_id"])
        row, fields = feedback_rows.get(key, (None, None))
        if row is None or row["status"] not in {"missing", "no_usable_verdict"} or row["head_sha"] != blocker["head_sha"]:
            continue
        put({
            "event.kind": "ci.pr.blocker",
            "ci.event.id": event_key("blocker", scope, *key, observed),
            "ci.repository": repo,
            "ci.pr.number": row["pr"],
            "ci.revision.id": row["revision_id"],
            "ci.revision.key": event_key(repo, row["pr"], row["revision_id"]),
            "ci.head.sha": row["head_sha"],
            "ci.blocker.active": True,
            "ci.blocker.observed_at": observed,
        })
    return list(output.values())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=argparse.FileType("r"))
    parser.add_argument("coverage", type=argparse.FileType("r"))
    parser.add_argument("--blockers", type=argparse.FileType("r"))
    parser.add_argument("--scope", default="pilot-v1")
    args = parser.parse_args()
    try:
        blockers = json.load(args.blockers) if args.blockers else []
        events = render(json.load(args.report), json.load(args.coverage), blockers, args.scope)
    except (ValueError, KeyError, TypeError, OverflowError) as exc:
        parser.exit(2, f"invalid report or coverage: {exc}\n")
    for event in events:
        print(json.dumps(event, sort_keys=True))


if __name__ == "__main__":
    main()
