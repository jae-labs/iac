#!/usr/bin/env python3
"""Fail closed on an unexpected path or state operation; print counts only."""
import argparse
from collections import Counter
import json
import sys

ALLOWED_PATHS = {
    "honeycomb/ci_diagnostics.tf",
    "honeycomb/ci_feedback.tf",
}
ALLOWED_ADDRESSES = {
    "honeycombio_query.ci_diagnostics",
    "honeycombio_query_annotation.ci_diagnostics",
    "honeycombio_flexible_board.ci_diagnostics",
    "honeycombio_derived_column.ci_feedback_timely",
    "honeycombio_derived_column.ci_feedback_available",
    "honeycombio_query.ci_feedback_report",
    "honeycombio_query_annotation.ci_feedback_report",
    "honeycombio_flexible_board.ci_feedback_report",
    "honeycombio_slo.ci_feedback",
    "honeycombio_slo.ci_feedback_availability",
    "honeycombio_burn_alert.ci_feedback",
    "honeycombio_trigger.ci_feedback_active_blocker",
}
PREVIEW_CREATES = {
    "honeycombio_dataset.ci_feedback_preview",
    'honeycombio_derived_column.ci_feedback_preview["availability"]',
    'honeycombio_derived_column.ci_feedback_preview["speed"]',
    'honeycombio_slo.ci_feedback_preview["availability"]',
    'honeycombio_slo.ci_feedback_preview["speed"]',
}


def verify_paths(lines):
    changes = {line.strip("\n") for line in lines if line.strip()}
    if not changes or changes - {f"A\t{path}" for path in ALLOWED_PATHS}:
        raise ValueError("Only known additive Honeycomb observability files are allowed")


class IncompletePlan(ValueError):
    """Terraform did not provide a complete, supported, error-free plan."""


def verify_plan(plan, allow_update_drift=False, preview=False):
    if (str(plan.get("format_version", "")).split(".")[0] != "1" or
            plan.get("errored") is True or plan.get("complete") is not True):
        raise IncompletePlan
    counts = Counter(create=0, update=0, delete=0, replace=0, other=0, unrelated=0, state_only=0, drift=0)
    if (plan.get("deferred_changes") or plan.get("action_invocations") or
            any(v.get("actions") != ["no-op"] for v in plan.get("output_changes", {}).values())):
        counts["other"] += 1
    for drift in plan.get("resource_drift", []):
        if drift.get("mode") == "managed" and drift["change"]["actions"] != ["no-op"]:
            counts["drift"] += 1
            if allow_update_drift and (drift["change"]["actions"] != ["update"] or
                                       drift["change"].get("importing") or drift.get("previous_address")):
                counts["other"] += 1
    created = []
    for entry in plan.get("resource_changes", []):
        if entry.get("mode") != "managed":
            continue
        change = entry["change"]
        actions = change["actions"]
        if change.get("importing") or entry.get("previous_address"):
            counts["state_only"] += 1
        if actions == ["no-op"]:
            continue
        if actions == ["create"]:
            counts["create"] += 1
            created.append(entry["address"])
        elif actions == ["update"]:
            counts["update"] += 1
        elif actions == ["delete"]:
            counts["delete"] += 1
        elif set(actions) == {"create", "delete"}:
            counts["replace"] += 1
        else:
            counts["other"] += 1
        allowed = (entry["address"] in PREVIEW_CREATES if preview else
                   entry["address"].split("[", 1)[0] in ALLOWED_ADDRESSES)
        if not allowed:
            counts["unrelated"] += 1
    # This pilot is additive. In-place changes and existing drift also require
    # independent review, rather than a green result from a counts-only view.
    counts_are_safe = not any(count for key, count in counts.items() if key not in {"create", "drift"})
    if preview:
        counts_are_safe = counts_are_safe and Counter(created) == Counter(PREVIEW_CREATES)
    return counts, counts_are_safe and counts["drift"] <= (2 if allow_update_drift else 0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("paths", "summary"))
    parser.add_argument("--expect-create", type=int)
    parser.add_argument("--allow-update-drift", action="store_true")
    parser.add_argument("--preview", action="store_true")
    args = parser.parse_args()
    if args.preview and (args.mode != "summary" or args.expect_create != 5 or args.allow_update_drift):
        parser.error("The preview rollout accepts only the exact five expected additions and no drift.")
    if args.allow_update_drift and (args.mode != "summary" or args.expect_create != 7):
        parser.error("The refresh-only exception is limited to the seven-addition recovery.")
    try:
        if args.mode == "paths":
            verify_paths(sys.stdin)
        else:
            counts, accepted = verify_plan(json.load(sys.stdin), allow_update_drift=args.allow_update_drift,
                                           preview=args.preview)
            print(json.dumps(dict(counts), sort_keys=True))
            if not accepted or (args.expect_create is not None and counts["create"] != args.expect_create):
                parser.exit(2, "Unreviewed changes present. No raw plan was published.\n")
    except IncompletePlan:
        parser.exit(2, "Terraform plan is incomplete, errored, or uses an unsupported format. No raw plan was published.\n")
    except (ValueError, KeyError, TypeError, AttributeError):
        parser.exit(2, "Invalid or out-of-scope plan input. No raw details were published.\n")


if __name__ == "__main__":
    main()
