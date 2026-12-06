import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location("ci_critical_path", Path(__file__).with_name("ci-gate-diagnostics.py"))
ci = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ci)


def job(name, start, end, conclusion="success"):
    return {
        "name": name,
        "status": "completed",
        "conclusion": conclusion,
        "started_at": f"2026-01-01T00:00:{start:02}Z",
        "completed_at": f"2026-01-01T00:00:{end:02}Z",
        "steps": [],
    }


def report(jobs, dependencies=("A", "B")):
    return ci.analyze({"jobs": jobs, "total_count": len(jobs)}, "Gate", dependencies)


class GateDiagnosticsTests(unittest.TestCase):
    def test_latest_prerequisite_even_if_its_runtime_is_shorter(self):
        a, b = job("A", 0, 40), job("B", 39, 43)
        b["steps"] = [{"name": "Setup", "started_at": b["started_at"], "completed_at": b["completed_at"]}]
        result = report([a, b, job("Gate", 45, 50)])
        self.assertEqual(result["last_to_finish"], ["B"])
        self.assertEqual(result["gap_before_gate_seconds"], 2)
        self.assertEqual(result["direct_dependencies"][0]["longest_steps"], [{"name": "Setup", "seconds": 4}])

    def test_auto_selects_one_gate_with_legacy_fallback(self):
        prerequisites = [job("A", 0, 40)]
        legacy = job("Repository checks", 48, 50)
        canonical = job("CI Gate", 45, 47)
        for gates, name in [([legacy], "Repository checks"), ([canonical], "CI Gate"), ([canonical, legacy], "CI Gate")]:
            jobs = prerequisites + gates
            payload = {"jobs": jobs, "total_count": len(jobs)}
            self.assertEqual(ci.analyze(payload, None, ["A"])["gate"], name)
        self.assertEqual(ci.analyze(payload, "Repository checks", ["A"])["gate"], "Repository checks")

    def test_auto_does_not_fall_back_when_ci_gate_was_cancelled(self):
        jobs = [job("A", 0, 40), job("CI Gate", 45, 47, "cancelled"), job("Repository checks", 48, 50)]
        with self.assertRaisesRegex(ValueError, "did not execute"):
            ci.analyze({"jobs": jobs, "total_count": len(jobs)}, None, ["A"])

    def test_ties_and_skipped_rehearsal(self):
        jobs = [job("A", 10, 40), job("B", 7, 40), job("C", 41, 41, "skipped"), job("Gate", 45, 50)]
        result = report(jobs, ("A", "B", "C"))
        self.assertEqual(result["last_to_finish"], ["A", "B"])
        self.assertEqual(result["skipped_dependencies"], ["C"])

    def test_missing_and_incomplete_dependencies_are_not_inferred(self):
        with self.assertRaisesRegex(ValueError, "found 0"):
            report([job("Gate", 45, 50), job("A", 2, 20)])
        with self.assertRaisesRegex(ValueError, "Incomplete"):
            ci.analyze({"jobs": [], "total_count": 1}, "Gate", ["A"])

    def test_rejects_nonexecuted_gate_and_impossible_order(self):
        with self.assertRaisesRegex(ValueError, "did not execute"):
            report([job("Gate", 45, 50, "cancelled")])
        with self.assertRaisesRegex(ValueError, "Invalid timestamps"):
            report([job("A", 41, 46), job("B", 2, 30), job("Gate", 45, 50)])


if __name__ == "__main__":
    unittest.main()
