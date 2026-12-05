import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location("guard", Path(__file__).with_name("guard-honeycomb-plan.py"))
guard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(guard)


def plan(actions, address="honeycombio_flexible_board.ci_diagnostics", **options):
    return {"format_version": "1.2", "complete": True, "resource_changes": [
        {"mode": "managed", "address": address, "change": {"actions": actions, **options}},
    ]}


class GuardTests(unittest.TestCase):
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


if __name__ == "__main__":
    unittest.main()
