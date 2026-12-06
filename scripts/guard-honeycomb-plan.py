#!/usr/bin/env python3
"""Fail closed on an unexpected path or state operation; print counts only."""
import argparse
from collections import Counter
import json
import re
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

PREVIEW_DATASET = "honeycombio_dataset.ci_feedback_preview"
PREVIEW_DATASET_SLUG = "gha-ci-pr-feedback-preview"
PREVIEW_SCHEMA = {
    "event.kind": "string",
    "ci.policy.scope": "string",
    "ci.feedback.hard_deadline_seconds": "integer",
    "ci.repository": "string",
    "ci.feedback.state": "string",
    "ci.feedback.elapsed_ms": "integer",
}
PREVIEW_SCHEMA_ADDRESSES = {
    f"honeycombio_column.ci_feedback_preview_source[{json.dumps(name)}]": (name, kind)
    for name, kind in PREVIEW_SCHEMA.items()
}


def verify_paths(lines):
    changes = {line.strip("\n") for line in lines if line.strip()}
    if not changes or changes - {f"A\t{path}" for path in ALLOWED_PATHS}:
        raise ValueError("Only known additive Honeycomb observability files are allowed")


class IncompletePlan(ValueError):
    """Terraform did not provide a complete, supported, error-free plan."""


def is_preview_refresh_update(entry):
    change = entry["change"]
    before, after = change.get("before"), change.get("after")
    return (
        entry.get("provider_name") == "registry.terraform.io/honeycombio/honeycombio"
        and isinstance(entry.get("address"), str)
        and entry["address"] not in PREVIEW_CREATES
        and change["actions"] == ["update"]
        and not entry.get("previous_address")
        and not change.get("importing")
        and isinstance(before, dict) and isinstance(after, dict)
        and isinstance(before.get("id"), str) and bool(before["id"])
        and before["id"] == after.get("id")
    )


def verify_plan(plan, allow_update_drift=False, preview=False, preview_retry=False,
                preview_resume=False, preview_schema_resume=False):
    if preview_schema_resume and not (preview and preview_retry and preview_resume and not allow_update_drift):
        raise ValueError("Invalid preview schema guard mode")
    preview_addresses = PREVIEW_CREATES | PREVIEW_SCHEMA_ADDRESSES.keys() if preview_schema_resume else PREVIEW_CREATES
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
            if preview_retry and not is_preview_refresh_update(drift):
                counts["other"] += 1
            if allow_update_drift and (drift["change"]["actions"] != ["update"] or
                                       drift["change"].get("importing") or drift.get("previous_address")):
                counts["other"] += 1
    created = []
    existing_preview = set()
    for entry in plan.get("resource_changes", []):
        if entry.get("mode") != "managed":
            continue
        change = entry["change"]
        actions = change["actions"]
        if change.get("importing") or entry.get("previous_address"):
            counts["state_only"] += 1
        if preview_schema_resume and entry["address"] in PREVIEW_SCHEMA_ADDRESSES:
            name, kind = PREVIEW_SCHEMA_ADDRESSES[entry["address"]]
            after = change.get("after")
            if (entry.get("provider_name") != "registry.terraform.io/honeycombio/honeycombio"
                    or not isinstance(after, dict)
                    or (after.get("name"), after.get("type"), after.get("dataset"))
                    != (name, kind, PREVIEW_DATASET_SLUG)):
                counts["other"] += 1
        if actions == ["no-op"]:
            if (preview_resume and entry["address"] in preview_addresses and
                    isinstance(change.get("before"), dict) and
                    isinstance(change["before"].get("id"), str) and change["before"]["id"] and
                    change["before"] == change.get("after")):
                existing_preview.add(entry["address"])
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
        allowed = (entry["address"] in preview_addresses if preview else
                   entry["address"].split("[", 1)[0] in ALLOWED_ADDRESSES)
        if not allowed:
            counts["unrelated"] += 1
    # This pilot is additive. In-place changes and existing drift also require
    # independent review, rather than a green result from a counts-only view.
    counts_are_safe = not any(count for key, count in counts.items() if key not in {"create", "drift"})
    if preview:
        expected = preview_addresses - existing_preview if preview_resume else preview_addresses
        if preview_schema_resume:
            counts_are_safe = counts_are_safe and PREVIEW_DATASET in existing_preview
        counts_are_safe = counts_are_safe and Counter(created) == Counter(expected)
        if preview_resume:
            counts["preview_already_in_state"] = len(existing_preview)
    drift_limit = 0 if preview_schema_resume else (1 if preview_retry else (2 if allow_update_drift else 0))
    return counts, counts_are_safe and counts["drift"] <= drift_limit


def verify_sample_exclusion(plan):
    """Allow only the reviewed expression change on both existing preview SLIs."""
    if (str(plan.get("format_version", "")).split(".")[0] != "1"
            or plan.get("errored") is True or plan.get("complete") is not True):
        raise IncompletePlan
    if (plan.get("deferred_changes") or plan.get("action_invocations")
            or any(v.get("actions") != ["no-op"] for v in plan.get("output_changes", {}).values())):
        raise ValueError("Unreviewed output or deferred change")
    expected = {a for a in PREVIEW_CREATES if a.startswith("honeycombio_derived_column.")}
    counts = Counter(update=0, create=0, other=0, source_write_refresh=0)
    metadata_fields = {"last_written_at", "updated_at"}
    datasets = {
        PREVIEW_DATASET: PREVIEW_DATASET_SLUG,
        'honeycombio_dataset.datasets["gha-builds"]': "gha-builds",
    }
    for entry in plan.get("resource_drift", []):
        change = entry["change"]
        if entry.get("mode") != "managed" or change["actions"] == ["no-op"]:
            continue
        address = entry.get("address")
        field = PREVIEW_SCHEMA_ADDRESSES.get(address)
        before, after = change.get("before"), change.get("after")
        if address in datasets:
            # Telemetry advances this server-maintained timestamp, even in this CI run.
            slug = datasets[address]
            if (entry.get("provider_name") == "registry.terraform.io/honeycombio/honeycombio"
                    and change["actions"] == ["update"] and not change.get("importing")
                    and not entry.get("previous_address")
                    and isinstance(before, dict) and isinstance(after, dict)
                    and isinstance(before.get("id"), str) and before["id"]
                    and before.get("slug") == slug and before.get("name") == slug
                    and isinstance(after.get("last_written_at"), str) and after["last_written_at"]
                    and before.get("last_written_at") != after["last_written_at"]
                    and {k: v for k, v in before.items() if k != "last_written_at"}
                    == {k: v for k, v in after.items() if k != "last_written_at"}):
                counts["dataset_write_refresh"] += 1
            else:
                counts["other"] += 1
                counts["rejected_refresh"] += 1
            continue
        # Ingestion can advance last_written_at on these six existing columns.
        # This is refresh-only; any managed update is still rejected below.
        if (field is None or entry.get("provider_name") != "registry.terraform.io/honeycombio/honeycombio"
                or change["actions"] != ["update"] or change.get("importing") or entry.get("previous_address")
                or not isinstance(before, dict) or not isinstance(after, dict)
                or not before.get("id")
                or not any(before.get(k) != after.get(k) for k in metadata_fields)
                or any(not isinstance(after.get(k), str) or not after[k]
                       for k in metadata_fields if before.get(k) != after.get(k))
                or (after.get("name"), after.get("type"), after.get("dataset"))
                != (*field, PREVIEW_DATASET_SLUG)
                or {k: v for k, v in before.items() if k not in metadata_fields}
                != {k: v for k, v in after.items() if k not in metadata_fields}):
            counts["other"] += 1
            counts["rejected_refresh"] += 1
        else:
            counts["source_write_refresh"] += 1
    changed = []
    for entry in plan.get("resource_changes", []):
        change = entry["change"]
        address = entry["address"]
        if change.get("importing") or entry.get("previous_address"):
            counts["other"] += 1
        if entry.get("mode") != "managed":
            if change["actions"] != ["no-op"]:
                counts["other"] += 1
            continue
        if change["actions"] == ["no-op"]:
            continue
        if change["actions"] != ["update"]:
            counts["other"] += 1
            continue
        counts["update"] += 1
        changed.append(address)
        before, after = change.get("before"), change.get("after")
        unknown = {k for k, v in change.get("after_unknown", {}).items() if v}
        if (address not in expected
                or entry.get("provider_name") != "registry.terraform.io/honeycombio/honeycombio"
                or not isinstance(before, dict) or not isinstance(after, dict)
                or not before.get("id") or before.get("dataset") != PREVIEW_DATASET_SLUG
                or unknown - {"id"}
                or (after.get("id") != before["id"] and not ("id" in unknown and after.get("id") is None))
                or {k: v for k, v in before.items() if k not in {"expression", "id"}}
                != {k: v for k, v in after.items() if k not in {"expression", "id"}}):
            counts["other"] += 1
            counts["rejected_sli_identity_or_attributes"] += 1
            continue
        expression = before.get("expression")
        if not isinstance(expression, str):
            counts["other"] += 1
            counts["rejected_sli_expression"] += 1
            continue
        anchor = r'(?m)^([ \t]*)\$event\.kind = "ci\.pr\.feedback",\n'
        matches = list(re.finditer(anchor, expression))
        if len(matches) != 1 or "$ci.feedback.validation_sample" in expression:
            counts["other"] += 1
            counts["rejected_sli_anchor"] += 1
            continue
        match = matches[0]
        insertion = match.group(1) + "OR(NOT(EXISTS($ci.feedback.validation_sample)), EQUALS($ci.feedback.validation_sample, false)),\n"
        if after.get("expression") != expression[:match.end()] + insertion + expression[match.end():]:
            counts["other"] += 1
            counts["rejected_sli_expression"] += 1
    return counts, counts["other"] == 0 and Counter(changed) == Counter(expected)


def summarize_sample_drift(plan):
    """Emit only fixed counters; the caller must never apply this plan."""
    summary = Counter()
    fields = {"last_written_at", "updated_at", "created_at", "hidden",
              "name", "dataset", "type", "description", "id", "slug",
              "delete_protected", "expression", "tags", "target_percentage"}
    for entry in plan.get("resource_drift", []):
        change = entry["change"]
        if entry.get("mode") != "managed" or change["actions"] == ["no-op"]:
            continue
        address = entry.get("address", "")
        if address in PREVIEW_SCHEMA_ADDRESSES:
            kind = "source_column"
        elif address == PREVIEW_DATASET:
            kind = "preview_dataset"
        elif address in PREVIEW_CREATES:
            kind = "preview_other"
        else:
            kind = "unrelated"
        summary[kind] += 1
        before, after = change.get("before"), change.get("after")
        if change["actions"] != ["update"] or not isinstance(before, dict) or not isinstance(after, dict):
            summary[kind + "_non_update"] += 1
            continue
        for field in before.keys() | after.keys():
            if before.get(field) != after.get(field):
                summary[kind + "_" + (field if field in fields else "other_field")] += 1
    counts, matches = verify_sample_exclusion(dict(plan, resource_drift=[]))
    return {"guard_diagnosis": dict(summary), "non_drift_guard_other": counts["other"],
            "identity_and_expressions_match_without_drift": matches}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("paths", "summary"))
    parser.add_argument("--expect-create", type=int)
    parser.add_argument("--allow-update-drift", action="store_true")
    parser.add_argument("--preview", action="store_true")
    parser.add_argument("--preview-retry", action="store_true")
    parser.add_argument("--preview-resume", action="store_true")
    parser.add_argument("--preview-schema-resume", action="store_true")
    parser.add_argument("--exclude-preview-sample", action="store_true")
    parser.add_argument("--diagnose-preview-sample", action="store_true")
    args = parser.parse_args()
    if args.diagnose_preview_sample and (args.mode != "summary" or args.expect_create is not None
            or args.preview or args.preview_retry or args.preview_resume or args.preview_schema_resume
            or args.allow_update_drift or args.exclude_preview_sample):
        parser.error("Preview sample diagnosis is a separate read-only mode.")
    if args.exclude_preview_sample and (args.mode != "summary" or args.expect_create is not None
            or args.preview or args.preview_retry or args.preview_resume or args.preview_schema_resume
            or args.allow_update_drift):
        parser.error("Preview sample exclusion is a separate strict mode.")
    if args.preview_schema_resume and not args.preview_resume:
        parser.error("Preview schema mode requires guarded resume.")
    if args.preview_resume and (not args.preview_retry or args.expect_create is not None):
        parser.error("Preview resume uses the exact missing-address guard without a fixed count.")
    if args.preview_retry and not args.preview:
        parser.error("The refresh-only retry requires the five-addition preview guard.")
    if args.preview and (args.mode != "summary" or (not args.preview_resume and args.expect_create != 5) or args.allow_update_drift):
        parser.error("The preview rollout accepts only the exact five expected additions and no drift.")
    if args.allow_update_drift and (args.mode != "summary" or args.expect_create != 7):
        parser.error("The refresh-only exception is limited to the seven-addition recovery.")
    try:
        if args.mode == "paths":
            verify_paths(sys.stdin)
        else:
            value = json.load(sys.stdin)
            if args.diagnose_preview_sample:
                print(json.dumps(summarize_sample_drift(value), sort_keys=True))
                return
            if args.exclude_preview_sample:
                counts, accepted = verify_sample_exclusion(value)
            else:
                counts, accepted = verify_plan(value, allow_update_drift=args.allow_update_drift,
                                               preview=args.preview, preview_retry=args.preview_retry,
                                               preview_resume=args.preview_resume,
                                               preview_schema_resume=args.preview_schema_resume)
            print(json.dumps(dict(counts), sort_keys=True))
            if not accepted or (args.expect_create is not None and counts["create"] != args.expect_create):
                parser.exit(2, "Unreviewed changes present. No raw plan was published.\n")
    except IncompletePlan:
        parser.exit(2, "Terraform plan is incomplete, errored, or uses an unsupported format. No raw plan was published.\n")
    except (ValueError, KeyError, TypeError, AttributeError):
        parser.exit(2, "Invalid or out-of-scope plan input. No raw details were published.\n")


if __name__ == "__main__":
    main()
