import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location("ci_sli_events", Path(__file__).with_name("ci-sli-events.py"))
events = importlib.util.module_from_spec(spec)
spec.loader.exec_module(events)
AS_OF = "2026-12-05T00:00:00Z"


def report():
    return {
        "as_of": AS_OF,
        "eligibility_complete": True,
        "verdicts_complete": True,
        "deadline_seconds": 900,
        "rows": [dict(repo="jae-labs/jobpulse", pr=102, revision_id="revision-a",
                      head_sha="a" * 40, deadline_at=AS_OF, status="good", feedback_seconds=25.125)],
    }


def coverage(**changes):
    return [dict(dict(repo="jae-labs/jobpulse", expected=1, observed=1,
                      complete=True, window_end=AS_OF), **changes)]


class RenderTests(unittest.TestCase):
    def test_decisive_feedback_has_timing_and_deterministic_keys(self):
        value = report()
        result = events.render(value, coverage())
        self.assertEqual(len(result), 2)
        self.assertEqual(result[1]["ci.feedback.elapsed_ms"], 25125)
        self.assertEqual(result[1]["ci.feedback.state"], "decisive")
        self.assertEqual(result, events.render(value, coverage()))
        other = events.render(value, coverage(), scope="pilot-v2")
        self.assertEqual(other[1]["ci.policy.scope"], "pilot-v2")
        self.assertNotEqual(other[1]["ci.event.id"], result[1]["ci.event.id"])
        self.assertEqual(other[1]["ci.revision.key"], result[1]["ci.revision.key"])

    def test_canonical_result_matches_active_sli_contract(self):
        value = report()
        value["deadline_seconds"] = 1200
        result = events.render(value, coverage(), scope="jae-labs-v1")[1]
        self.assertEqual(result["event.kind"], "pr.analytics.ci_result")
        self.assertEqual(result["ci.policy.scope"], "jae-labs-v1")
        self.assertEqual(result["ci.feedback.hard_deadline_seconds"], 1200)
        self.assertEqual(result["ci.feedback.elapsed_ms"], 25125)
        self.assertNotIn("ci.feedback.validation_sample", result)
        self.assertEqual(len(events.render(value, coverage(complete=False), scope="jae-labs-v1")), 1)
        value["deadline_seconds"] = 900
        with self.assertRaisesRegex(ValueError, "1200-second"):
            events.render(value, coverage(), scope="jae-labs-v1")

    def test_late_verdict_cannot_overwrite_hard_deadline_miss(self):
        value = report()
        value["rows"][0]["status"] = "missing"
        missing = events.render(value, coverage())[1]
        value["rows"][0]["status"] = "late"
        late = events.render(value, coverage())[1]
        self.assertEqual(missing, late)
        self.assertEqual(late["ci.feedback.state"], "blocked")

    def test_no_feedback_on_incomplete_or_zero_volume(self):
        value = report()
        incomplete = events.render(value, coverage(observed=0))
        self.assertEqual(len(incomplete), 1)
        self.assertFalse(incomplete[0]["ci.coverage.complete"])
        value["eligibility_complete"] = False
        self.assertEqual(len(events.render(value, coverage())), 1)
        self.assertEqual(len(events.render(report(), coverage(expected=0, observed=0))), 1)

    def test_pending_superseded_and_provisional_never_render_as_verdicts(self):
        for status in ("pending", "superseded", "provisional_good", "unobserved"):
            value = report()
            value["rows"][0]["status"] = status
            self.assertEqual(len(events.render(value, coverage())), 1)

    def test_same_sha_different_occurrences_have_different_event_ids(self):
        value = report()
        value["rows"].append(dict(value["rows"][0], revision_id="revision-b"))
        a, b = events.render(value, coverage(expected=2, observed=2))[1:]
        self.assertNotEqual(a["ci.event.id"], b["ci.event.id"])

    def test_blocker_requires_current_head_and_incomplete_verdict(self):
        value = report()
        blocker = dict(repo="jae-labs/jobpulse", pr=102, revision_id="revision-a",
                       head_sha="a" * 40, observed_at=AS_OF, active=True)
        self.assertNotIn("ci.pr.blocker", [e["event.kind"] for e in events.render(value, coverage(), [blocker])])
        value["rows"][0]["status"] = "missing"
        self.assertEqual(events.render(value, coverage(), [blocker])[-1]["event.kind"], "ci.pr.blocker")
        self.assertEqual(len(events.render(value, coverage(), [dict(blocker, head_sha="b" * 40)])), 2)
        self.assertEqual(len(events.render(value, coverage(observed=0), [blocker])), 1)

    def test_coverage_cannot_describe_a_different_cutoff(self):
        with self.assertRaisesRegex(ValueError, "exact scoring report cutoff"):
            events.render(report(), coverage(window_end="2026-12-04T23:59:59Z"))


if __name__ == "__main__":
    unittest.main()
