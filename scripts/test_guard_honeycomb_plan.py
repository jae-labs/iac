import importlib.util
from pathlib import Path
import json
from subprocess import run
import sys
import unittest

spec = importlib.util.spec_from_file_location("guard", Path(__file__).with_name("guard-honeycomb-plan.py"))
guard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(guard)


def plan(actions, address="honeycombio_flexible_board.ci_diagnostics", **options):
    return {"format_version": "1.2", "complete": True, "resource_changes": [
        {"mode": "managed", "address": address, "change": {"actions": actions, **options}},
    ]}


class GuardTests(unittest.TestCase):
    def test_recovery_allows_at_most_two_refresh_only_updates(self):
        for drift_actions, allowed in (([["update"], ["update"]], True),
                                       ([["delete"]], False),
                                       ([["update"]] * 3, False)):
            candidate = plan(["create"])
            candidate["resource_drift"] = [
                {"mode": "managed", "change": {"actions": actions}} for actions in drift_actions
            ]
            self.assertFalse(guard.verify_plan(candidate)[1])
            self.assertEqual(allowed, guard.verify_plan(candidate, allow_update_drift=True)[1])
        candidate = plan(["update"])
        self.assertFalse(guard.verify_plan(candidate, allow_update_drift=True)[1])

    def test_preview_requires_exact_managed_additions(self):
        value = plan(["create"])
        value["resource_changes"] = [
            plan(["create"], address)["resource_changes"][0]
            for address in sorted(guard.PREVIEW_CREATES)
        ]
        self.assertEqual(len(value["resource_changes"]), 5)
        self.assertTrue(guard.verify_plan(value, preview=True)[1])
        self.assertFalse(guard.verify_plan(value)[1])
        original = value["resource_changes"][0]
        for wrong in ("honeycombio_dataset.unrelated", value["resource_changes"][1]["address"]):
            value["resource_changes"][0] = plan(["create"], wrong)["resource_changes"][0]
            self.assertFalse(guard.verify_plan(value, preview=True)[1])
        value["resource_changes"][0] = original
        value["resource_drift"] = [{"mode": "managed", "change": {"actions": ["update"]}}]
        self.assertFalse(guard.verify_plan(value, preview=True)[1])

    def test_preview_retry_allows_one_identity_preserving_refresh_update(self):
        value = plan(["create"])
        value["resource_changes"] = [
            plan(["create"], address)["resource_changes"][0]
            for address in sorted(guard.PREVIEW_CREATES)
        ]
        drift = {
            "mode": "managed", "address": "honeycombio_flexible_board.ci_diagnostics",
            "provider_name": "registry.terraform.io/honeycombio/honeycombio",
            "change": {
                "actions": ["update"], "before": {"id": "test", "example": 1},
                "after": {"id": "test", "example": 2},
            },
        }
        value["resource_drift"] = [drift]
        self.assertFalse(guard.verify_plan(value, preview=True)[1])
        self.assertTrue(guard.verify_plan(value, preview=True, preview_retry=True)[1])
        value["resource_drift"] = [drift, drift]
        self.assertFalse(guard.verify_plan(value, preview=True, preview_retry=True)[1])
        value["resource_drift"] = [drift]
        value["resource_changes"].append(plan(["update"])["resource_changes"][0])
        self.assertFalse(guard.verify_plan(value, preview=True, preview_retry=True)[1])
        value["resource_changes"].pop()
        drift["change"]["after"]["id"] = "different"
        self.assertFalse(guard.verify_plan(value, preview=True, preview_retry=True)[1])
        drift["change"]["after"]["id"] = "test"
        drift["change"]["actions"] = ["delete"]
        self.assertFalse(guard.verify_plan(value, preview=True, preview_retry=True)[1])
        drift["change"]["actions"] = ["update"]
        drift["change"]["importing"] = {"id": "test"}
        self.assertFalse(guard.verify_plan(value, preview=True, preview_retry=True)[1])

    def test_preview_resume_only_creates_missing_resources(self):
        ordered = sorted(guard.PREVIEW_CREATES)
        state = plan(["create"])
        state["resource_changes"] = [
            plan(["create"], address)["resource_changes"][0] for address in ordered[1:]
        ]
        self.assertFalse(guard.verify_plan(state, preview=True, preview_retry=True, preview_resume=True)[1])
        prior = {"id": "test-existing"}
        done = plan(["no-op"], ordered[0], before=prior, after=prior)["resource_changes"][0]
        state["resource_changes"].append(done)
        counts, accepted = guard.verify_plan(state, preview=True, preview_retry=True, preview_resume=True)
        self.assertTrue(accepted)
        self.assertEqual((counts["create"], counts["preview_already_in_state"]), (4, 1))
        state["resource_changes"].append(plan(["create"], ordered[0])["resource_changes"][0])
        self.assertFalse(guard.verify_plan(state, preview=True, preview_retry=True, preview_resume=True)[1])
        state["resource_changes"].pop()
        done["change"]["after"] = {"id": "different"}
        self.assertFalse(guard.verify_plan(state, preview=True, preview_retry=True, preview_resume=True)[1])

    def test_preview_schema_resume_accepts_only_known_schema_in_existing_dataset(self):
        opts = dict(preview=True, preview_retry=True, preview_resume=True, preview_schema_resume=True)
        existing = {"id": "test-existing"}
        required = guard.PREVIEW_CREATES | guard.PREVIEW_SCHEMA_ADDRESSES.keys()
        value = plan(["create"])
        entries = value["resource_changes"] = []
        for address in sorted(required):
            if address == guard.PREVIEW_DATASET:
                entry = plan(["no-op"], address, before=existing, after=existing)["resource_changes"][0]
            elif address in guard.PREVIEW_SCHEMA_ADDRESSES:
                name, kind = guard.PREVIEW_SCHEMA_ADDRESSES[address]
                entry = plan(["create"], address, after={
                    "name": name, "type": kind, "dataset": guard.PREVIEW_DATASET_SLUG,
                })["resource_changes"][0]
                entry["provider_name"] = "registry.terraform.io/honeycombio/honeycombio"
            else:
                entry = plan(["create"], address)["resource_changes"][0]
            entries.append(entry)
        counts, accepted = guard.verify_plan(value, **opts)
        self.assertTrue(accepted)
        self.assertEqual((counts["create"], counts["preview_already_in_state"]), (10, 1))
        self.assertFalse(guard.verify_plan(value, preview=True, preview_retry=True, preview_resume=True)[1])
        column = next(e for e in entries if e["address"] in guard.PREVIEW_SCHEMA_ADDRESSES)
        for key in ("dataset", "name", "type"):
            after = column["change"]["after"]
            prior = after[key]
            after[key] = "unexpected"
            self.assertFalse(guard.verify_plan(value, **opts)[1])
            after[key] = prior
        for action in (["update"], ["delete"], ["delete", "create"]):
            column["change"]["actions"] = action
            self.assertFalse(guard.verify_plan(value, **opts)[1])
        column["change"]["actions"] = ["create"]
        value["resource_drift"] = [{"mode": "managed", "change": {"actions": ["update"]}}]
        self.assertFalse(guard.verify_plan(value, **opts)[1])
        del value["resource_drift"]
        dataset = next(e for e in entries if e["address"] == guard.PREVIEW_DATASET)
        dataset["change"]["actions"] = ["create"]
        self.assertFalse(guard.verify_plan(value, **opts)[1])

    def test_preview_sample_exclusion_guards_exact_two_updates(self):
        old = 'IF(\n  AND(\n    $event.kind = "ci.pr.feedback",\n    true), true)'
        addition = '    OR(NOT(EXISTS($ci.feedback.validation_sample)), EQUALS($ci.feedback.validation_sample, false)),\n'
        new = old.replace('    true),', addition + '    true),')
        value = plan(["update"])
        entries = value["resource_changes"] = []
        addresses = [a for a in guard.PREVIEW_CREATES if a.startswith("honeycombio_derived_column.")]
        for addr in addresses:
            before = {"id": addr, "dataset": guard.PREVIEW_DATASET_SLUG, "expression": old}
            entry = plan(["update"], addr, before=before, after=dict(before, expression=new))["resource_changes"][0]
            entry["provider_name"] = "registry.terraform.io/honeycombio/honeycombio"
            entries.append(entry)
        self.assertTrue(guard.verify_sample_exclusion(value)[1])
        column, (name, kind) = next(iter(guard.PREVIEW_SCHEMA_ADDRESSES.items()))
        metadata = {"id": "test-column", "name": name, "type": kind, "dataset": guard.PREVIEW_DATASET_SLUG}
        refresh = plan(["update"], column, before=metadata, after=dict(
            metadata, last_written_at="2026-12-05T00:06:53Z",
        ))["resource_changes"][0]
        refresh["provider_name"] = "registry.terraform.io/honeycombio/honeycombio"
        value["resource_drift"] = [refresh]
        self.assertTrue(guard.verify_sample_exclusion(value)[1])
        refresh["change"]["after"]["updated_at"] = "2026-12-05T00:06:53Z"
        self.assertTrue(guard.verify_sample_exclusion(value)[1])
        for dataset_addr, slug in ((guard.PREVIEW_DATASET, guard.PREVIEW_DATASET_SLUG),
                                   ('honeycombio_dataset.datasets["gha-builds"]', "gha-builds")):
            prior = {"id": "test-dataset", "slug": slug, "name": slug}
            drift = plan(["update"], dataset_addr, before=prior, after=dict(
                prior, last_written_at="2026-12-05T00:06:53Z",
            ))["resource_changes"][0]
            drift["provider_name"] = "registry.terraform.io/honeycombio/honeycombio"
            value["resource_drift"].append(drift)
            self.assertTrue(guard.verify_sample_exclusion(value)[1])
            drift["change"]["after"]["delete_protected"] = False
            self.assertFalse(guard.verify_sample_exclusion(value)[1])
            value["resource_drift"].pop()
        refresh["change"]["after"]["description"] = "unreviewed drift"
        self.assertFalse(guard.verify_sample_exclusion(value)[1])
        del value["resource_drift"]
        self.assertFalse(guard.verify_plan(value, preview=True)[1])
        last = entries.pop()
        self.assertFalse(guard.verify_sample_exclusion(value)[1])
        entries.append(last)
        last["change"]["after"]["expression"] = new.replace("true), true", "true), false")
        self.assertFalse(guard.verify_sample_exclusion(value)[1])
        last["change"]["after"]["expression"] = new
        last["change"]["after"]["id"] = "different"
        self.assertFalse(guard.verify_sample_exclusion(value)[1])
        last["change"]["after"]["id"] = last["change"]["before"]["id"]
        del last["change"]["after"]["id"]
        last["change"]["after_unknown"] = {"id": True}
        self.assertTrue(guard.verify_sample_exclusion(value)[1])
        last["change"]["after_unknown"]["description"] = True
        self.assertFalse(guard.verify_sample_exclusion(value)[1])
        del last["change"]["after_unknown"]["description"]
        entries.append(plan(["delete"], "honeycombio_slo.unrelated")["resource_changes"][0])
        self.assertFalse(guard.verify_sample_exclusion(value)[1])

    def test_allowed_additive_paths_only(self):
        guard.verify_paths(["A\thoneycomb/ci_diagnostics.tf\n"])
        for entry in ("M\thoneycomb/terraform.tf", "A\t.github/workflows/action.yml", "A\toffscope.txt"):
            with self.assertRaises(ValueError):
                guard.verify_paths([entry])

    def test_expected_create_and_noop_pass(self):
        for actions, expected in ((["create"], 1), (["no-op"], 0)):
            counts, accepted = guard.verify_plan(plan(actions))
            self.assertTrue(accepted)
            self.assertEqual(counts["create"], expected)

    def test_changes_to_existing_or_unrelated_objects_fail(self):
        for actions, field in ((["update"], "update"), (["delete"], "delete"),
                               (["delete", "create"], "replace"), (["forget"], "other")):
            counts, accepted = guard.verify_plan(plan(actions))
            self.assertFalse(accepted)
            self.assertEqual(counts[field], 1)
        for address in ("honeycombio_dataset.unrelated", "honeycombio_flexible_board.ci_diagnostics_extra"):
            counts, accepted = guard.verify_plan(plan(["create"], address))
            self.assertFalse(accepted)
            self.assertEqual(counts["unrelated"], 1)

    def test_import_moves_and_drift_do_not_pass(self):
        counts, accepted = guard.verify_plan(plan(["no-op"], importing={"id": "redacted"}))
        self.assertFalse(accepted)
        self.assertEqual(counts["state_only"], 1)
        value = plan(["create"])
        value["resource_drift"] = [{"mode": "managed", "change": {"actions": ["update"]}}]
        self.assertFalse(guard.verify_plan(value)[1])
        value["complete"] = False
        with self.assertRaises(ValueError):
            guard.verify_plan(value)

    def test_exact_create_count_and_output_drift(self):
        value = plan(["create"])
        for expected, rc in ((1, 0), (0, 2), (7, 2)):
            result = run(
                [sys.executable, spec.origin, "summary", "--expect-create", str(expected)],
                input=json.dumps(value), text=True, capture_output=True, check=False,
            )
            self.assertEqual(result.returncode, rc)
            self.assertEqual(json.loads(result.stdout)["create"], 1)
        value["output_changes"] = {"private_example": {"actions": ["update"], "after": "not for logs"}}
        result = run([sys.executable, spec.origin, "summary"], input=json.dumps(value),
                     text=True, capture_output=True, check=False)
        self.assertEqual(result.returncode, 2)
        self.assertNotIn("not for logs", result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
