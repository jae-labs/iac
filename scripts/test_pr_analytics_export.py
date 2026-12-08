import importlib.util
from pathlib import Path
import sqlite3
import unittest

spec = importlib.util.spec_from_file_location("exporter", Path(__file__).with_name("pr-analytics-export.py"))
exporter = importlib.util.module_from_spec(spec)
spec.loader.exec_module(exporter)


class ExportTests(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(":memory:")
        self.addCleanup(self.db.close)
        self.e = {"event.kind": "pr.analytics.ci_result", "ci.policy.scope": "jae-labs-v1",
                  "ci.feedback.hard_deadline_seconds": 1200, "ci.event.id": "a" * 64,
                  "ci.repository": "jae-labs/jobpulse", "ci.feedback.deadline_at": "2026-12-08T00:00:00Z",
                  "ci.feedback.state": "decisive", "ci.feedback.elapsed_ms": 1000}

    def test_replay_skips_acknowledged_events(self):
        sent = []
        exporter.export(self.db, [self.e, self.e], sent.append)
        self.assertEqual(len(sent), 1)
        with self.assertRaises(ValueError):
            exporter.export(self.db, [dict(self.e, **{"ci.feedback.elapsed_ms": 999})], sent.append)

    def test_ambiguous_delivery_is_not_retried(self):
        def fail(_):
            raise TimeoutError()
        with self.assertRaises(TimeoutError):
            exporter.export(self.db, [self.e], fail)
        with self.assertRaises(RuntimeError):
            exporter.export(self.db, [self.e], self.fail)

    def test_validation_sample_rejected(self):
        with self.assertRaises(ValueError):
            exporter.export(self.db, [dict(self.e, **{"ci.feedback.validation_sample": True})], self.fail)
