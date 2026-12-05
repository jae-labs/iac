"""Offline contract tests. Run: python3 -m unittest discover -s scripts -p 'test_ci_sli_reconcile.py'."""
import importlib.util
import json
import subprocess
import sys
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("ci-sli-reconcile.py")
spec = importlib.util.spec_from_file_location("ci_sli_reconcile", SCRIPT)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
reconcile = module.reconcile

REF = {"repo": "jae-labs/example", "pr": 42, "head_sha": "1" * 40, "revision_id": "r1"}


def when(seconds):
    return f"2026-01-01T00:{seconds // 60:02}:{seconds % 60:02}Z"


def rev(**extra):
    return {**REF, "eligible_at": when(0), **extra}


def attempt(t, result="success", kind="unknown", **extra):
    return {**REF, "attempt_id": str(t), "finished_at": when(t),
            "conclusion": result, "failure_kind": kind, **extra}


def fixture(*attempts, **extra):
    return dict({"as_of": when(100), "deadline_seconds": 60,
                 "eligibility_complete": True, "verdicts_complete": True,
                 "revisions": [rev()], "attempts": list(attempts)}, **extra)


class Reconciliation(unittest.TestCase):
    def state(self, *args, **kwargs):
        return reconcile(fixture(*args, **kwargs))["rows"][0]["status"]

    def test_deadline_inclusive_even_for_code_failure(self):
        for result, kind in [("success", "unknown"), ("failure", "code")]:
            with self.subTest(result=result):
                self.assertEqual(self.state(attempt(60, result, kind)), "good")
                self.assertEqual(self.state(attempt(61, result, kind)), "late")

    def test_original_clock_across_retries(self):
        row = reconcile(fixture(attempt(2, "failure", "infra"), attempt(65)))["rows"][0]
        self.assertEqual((row["status"], row["feedback_seconds"]), ("late", 65))

    def test_red_is_not_necessarily_actionable(self):
        for result in ["failure", "timed_out", "cancelled", "neutral", "skipped",
                       "action_required", "startup_failure", "stale"]:
            self.assertEqual(self.state(attempt(20, result)), "no_usable_verdict")

    def test_no_attempt_and_empty_cohort(self):
        self.assertEqual(self.state(as_of=when(59)), "pending")
        self.assertEqual(self.state(as_of=when(60)), "missing")
        empty = reconcile(fixture(revisions=[]))["summary"]
        self.assertIsNone(empty["sli"])
        self.assertEqual(empty["denominator"], 0)

    def test_late_nonverdict_is_not_a_verdict_at_deadline(self):
        self.assertEqual(self.state(attempt(61, "timed_out")), "missing")

    def test_supersession_is_strictly_before_deadline(self):
        self.assertEqual(self.state(revisions=[rev(superseded_at=when(59))]), "superseded")
        self.assertEqual(self.state(revisions=[rev(superseded_at=when(60))]), "missing")

    def test_supersession_does_not_undo_prior_verdict_or_accept_later_one(self):
        for t, expected in [(9, "good"), (10, "superseded"), (11, "superseded")]:
            self.assertEqual(self.state(attempt(t), revisions=[rev(superseded_at=when(10))]),
                             expected)

    def test_future_events_are_not_visible(self):
        self.assertEqual(self.state(attempt(30), as_of=when(20),
                                    revisions=[rev(superseded_at=when(25))]), "pending")
        self.assertEqual(reconcile(fixture(revisions=[rev(eligible_at=when(101))]))["rows"], [])

    def test_do_not_bias_early_green_while_same_age_failures_are_pending(self):
        data = reconcile(fixture(attempt(10), as_of=when(20)))
        self.assertEqual(data["rows"][0]["status"], "provisional_good")
        self.assertIsNone(data["summary"]["sli"])

    def test_incomplete_pagination_or_inventory(self):
        self.assertEqual(self.state(verdicts_complete=False), "unobserved")
        for flag in ["verdicts_complete", "eligibility_complete"]:
            report = reconcile(fixture(attempt(5), **{flag: False}))
            self.assertIsNone(report["by_repo"][REF["repo"]]["sli"])
            self.assertIsNone(report["summary"]["sli"])

    def test_distinct_eligibility_occurrences_even_at_same_sha(self):
        r2 = rev(revision_id="r2", eligible_at=when(5))
        data = reconcile(fixture(attempt(10), revisions=[rev(), r2]))
        self.assertEqual(data["summary"]["sli"], .5)
        self.assertEqual(data["summary"]["denominator"], 2)

    def test_replay_is_idempotent_and_order_independent(self):
        a, b = attempt(15), attempt(3, "failure", "code")
        original = reconcile(fixture(a, b))
        replay = reconcile(fixture(b, a, a, revisions=[rev(), rev()]))
        self.assertEqual(original, replay)
        self.assertEqual(replay["rows"][0]["feedback_seconds"], 3)

    def test_reject_conflicts_and_misjoined_data(self):
        for data in [
            fixture(attempt(1), attempt(2, attempt_id="1")),
            fixture(revisions=[rev(), rev(eligible_at=when(1))]),
            fixture(attempt(2, head_sha="0" * 40)),
            fixture(attempt(1, revision_id="does-not-exist")),
            fixture(attempt(1), revisions=[rev(eligible_at=when(2))]),
            fixture(revisions=[rev(eligible_at=when(3), superseded_at=when(1))]),
            fixture(revisions=[rev(repo="another-owner/elsewhere")]),
            fixture(revisions=[rev(pr=True)]),
            fixture(eligibility_complete="true"), fixture(verdicts_complete=1),
            fixture(attempt(3, kind="code")), fixture(attempt(3, "running")),
            fixture(as_of="2026-01-01T00:02:00"), fixture(deadline_seconds=0),
        ]:
            with self.subTest(data=data), self.assertRaises((ValueError, KeyError)):
                reconcile(data)

    def test_global_aggregation_is_weighted_by_change(self):
        dest = "jae-labs/other"
        data = reconcile(fixture(attempt(5), revisions=[
            rev(), rev(repo=dest), rev(repo=dest, revision_id="other")]))
        self.assertEqual(data["summary"]["sli"], 1 / 3)
        self.assertEqual(data["by_repo"][dest]["sli"], 0)

    def test_cli_stdin_outputs_json_and_rejects_bad_input(self):
        for body, expected in [(json.dumps(fixture()), 0), ("{}", 2)]:
            proc = subprocess.run([sys.executable, "-B", str(SCRIPT)], input=body,
                                  text=True, capture_output=True, check=False)
            self.assertEqual(proc.returncode, expected, proc.stderr)
            if not expected:
                self.assertEqual(json.loads(proc.stdout)["summary"]["bad"], 1)
            else:
                self.assertEqual(proc.stdout, "")


if __name__ == "__main__":
    unittest.main()
