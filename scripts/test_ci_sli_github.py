import importlib.util
from datetime import datetime, timezone
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location("ci_sli_github", Path(__file__).with_name("ci-sli-github.py"))
adapter = importlib.util.module_from_spec(spec)
spec.loader.exec_module(adapter)
HEAD = "a" * 40
MERGE = "b" * 40
NOW = datetime(2026, 12, 4, 12, 30, tzinfo=timezone.utc)


def ledger():
    return {
        "deadline_seconds": 360,
        "eligibility_complete": False,
        "revisions": [{
            "repo": "jae-labs/jobpulse",
            "pr": 102,
            "revision_id": "jobpulse-102-1",
            "head_sha": HEAD,
            "check_sha": MERGE,
            "check_app_id": 15368,
            "eligible_at": "2026-12-04T12:00:00Z",
        }],
    }


def check(check_id=1, **values):
    return dict({
        "id": check_id,
        "name": "Repository checks",
        "app": {"id": 15368},
        "status": "completed",
        "conclusion": "success",
        "completed_at": "2026-12-04T12:04:00Z",
        "head_sha": MERGE,
    }, **values)


class GitHubCheckAdapterTests(unittest.TestCase):
    def test_exact_merge_sha_app_and_observation_cutoff(self):
        rows = [
            check(),
            check(2, app={"id": 9}),
            check(3, completed_at="2026-12-04T12:31:00Z"),
            check(4, completed_at="2026-12-04T11:59:59Z"),
        ]
        fetched = []

        def page(repo, sha, index):
            fetched.append((repo, sha, index))
            return {"total_count": len(rows), "check_runs": rows}

        report, gaps = adapter.reconcile_input(ledger(), page, NOW)
        self.assertEqual(fetched, [("jae-labs/jobpulse", MERGE, 1)])
        self.assertEqual(gaps, [])
        self.assertFalse(report["eligibility_complete"])
        self.assertTrue(report["verdicts_complete"])
        self.assertEqual([x["attempt_id"] for x in report["attempts"]], ["1"])
        self.assertEqual(report["attempts"][0]["head_sha"], HEAD)

    def test_red_gate_does_not_infer_a_code_failure(self):
        report, _ = adapter.reconcile_input(
            ledger(), lambda *_: {"total_count": 1, "check_runs": [check(conclusion="failure")]}, NOW)
        self.assertEqual(report["attempts"][0]["failure_kind"], "unknown")

    def test_missing_check_is_distinct_from_missing_history(self):
        complete, _ = adapter.reconcile_input(ledger(), lambda *_: {"total_count": 0, "check_runs": []}, NOW)
        incomplete, gaps = adapter.reconcile_input(ledger(), lambda *_: {"total_count": 2, "check_runs": []}, NOW)
        self.assertTrue(complete["verdicts_complete"])
        self.assertEqual(complete["attempts"], [])
        self.assertFalse(incomplete["verdicts_complete"])
        self.assertEqual(gaps[0]["reason"], "check_history_unverified")

    def test_changing_pages_and_wrong_sha_fail_closed(self):
        def unstable(_repo, _sha, page):
            return {"total_count": 102 if page == 1 else 103, "check_runs": [check(i) for i in range(100)]}

        _, stable = adapter.check_pages(unstable, "jae-labs/jobpulse", MERGE)
        self.assertFalse(stable)
        incomplete, gaps = adapter.reconcile_input(
            ledger(), lambda *_: {"total_count": 1, "check_runs": [check(head_sha=HEAD)]}, NOW)
        self.assertFalse(incomplete["verdicts_complete"])
        self.assertEqual(gaps[0]["reason"], "invalid_check_evidence")

    def test_shared_check_sha_cannot_be_allocated_to_two_revisions(self):
        value = ledger()
        value["revisions"].append(dict(value["revisions"][0], pr=103, revision_id="other"))
        report, gaps = adapter.reconcile_input(value, lambda *_: self.fail("ambiguous request"), NOW)
        self.assertFalse(report["verdicts_complete"])
        self.assertEqual(report["attempts"], [])
        self.assertEqual([x["reason"] for x in gaps], ["ambiguous_check_association"] * 2)

    def test_unbound_ledger_revision_is_retained_and_unknown(self):
        value = ledger()
        value["revisions"][0].pop("check_sha")
        value["revisions"][0].pop("check_app_id")
        report, gaps = adapter.reconcile_input(value, lambda *_: self.fail("unexpected request"), NOW)
        self.assertEqual(len(report["revisions"]), 1)
        self.assertFalse(report["verdicts_complete"])
        self.assertEqual(report["attempts"], [])
        self.assertEqual(gaps[0]["reason"], "check_identity_unbound")

    def test_rejects_non_jae_labs_before_requesting(self):
        value = ledger()
        value["revisions"][0]["repo"] = "personal/other"
        with self.assertRaisesRegex(ValueError, "Out-of-scope"):
            adapter.reconcile_input(value, lambda *_: self.fail("unexpected request"), NOW)


if __name__ == "__main__":
    unittest.main()

