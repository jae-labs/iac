"""Offline ledger tests. Run with python3 -B -m unittest discover -s scripts."""
import hashlib
import hmac
import importlib.util
import json
import os
import sqlite3
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("ci-pr-eligibility.py")
SPEC = importlib.util.spec_from_file_location("ci_pr_eligibility", SCRIPT)
ledger = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(ledger)
SECRET = b"fixture webhook secret"
A, B = "a" * 40, "b" * 40
PR = 44


def ts(second):
    return f"2026-03-01T12:00:{second:02}Z"


def uid(index):
    return f"f0000000-0000-4000-8000-{index:012d}"


def payload(action, sha=A, repo="jae-labs/jobpulse", pr=PR, draft=False):
    return json.dumps({
        "action": action, "repository": {"full_name": repo}, "number": pr,
        "pull_request": {
            "number": pr, "state": "closed" if action == "closed" else "open",
            "draft": draft, "head": {"sha": sha}, "base": {"repo": {"full_name": repo}},
            "updated_at": "1980-01-01T00:00:00Z", "title": "Private payload sentinel",
        },
    }).encode()


def sign(raw):
    return "sha256=" + hmac.new(SECRET, raw, hashlib.sha256).hexdigest()


class EligibilityTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.db = Path(self.temp.name) / "eligibility.sqlite"
        ledger.initialize(self.db)

    def send(self, index, at, action="opened", raw=None, **extra):
        raw = payload(action) if raw is None else raw
        options = dict(secret=SECRET, signature=sign(raw), event="pull_request",
                       delivery=uid(index), received_at=ts(at))
        return ledger.ingest(self.db, raw, **(options | extra))

    def export(self, at=50):
        return ledger.export(self.db, ts(at), 600)

    def test_signature_matches_github_reference(self):
        ledger.authenticate(b"Hello, World!", b"It's a Secret to Everybody",
                            "sha256=757107ea0eb2509fc211221cce984b8a37570b6d7586c22c46f4379c8b043e17")

    def test_signed_payload_requires_authentication_and_is_bounded(self):
        with self.assertRaisesRegex(ValueError, "signature"):
            self.send(1, 0, signature="sha256=" + "a" * 64)
        with self.assertRaisesRegex(ValueError, "missing webhook secret"):
            self.send(1, 0, secret=b"")
        with self.assertRaisesRegex(ValueError, "body size"):
            self.send(1, 0, raw=b"x" * (ledger.MAX_PAYLOAD + 1))
        self.assertEqual(self.export()["revisions"], [])

    def test_normalized_storage_does_not_keep_body_or_secret(self):
        self.send(1, 5)
        self.assertEqual(stat.S_IMODE(self.db.stat().st_mode), 0o600)
        raw = self.db.read_bytes()
        for value in (b"Private payload sentinel", b"1980-01-01", SECRET, sign(payload("opened")).encode()):
            self.assertNotIn(value, raw)

    def test_duplicate_delivery_and_conflicting_reuse(self):
        self.assertEqual(self.send(1, 2), "recorded")
        self.assertEqual(self.send(1, 40), "duplicate")
        with self.assertRaisesRegex(ValueError, "conflicting delivery"):
            self.send(1, 45, raw=payload("closed"))
        with self.assertRaisesRegex(ValueError, "conflicting delivery"):
            self.send(1, 45, event="push")
        rows = self.export()["revisions"]
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["eligible_at"], "2026-03-01T12:00:02.000000Z")

    def test_duplicate_head_no_reset_and_returning_sha_distinct(self):
        self.send(1, 5)
        self.send(2, 6, "synchronize")
        self.send(3, 10, raw=payload("synchronize", B))
        self.send(4, 20, "synchronize")
        rows = self.export()["revisions"]
        self.assertEqual([r["revision_id"] for r in rows], [uid(1), uid(3), uid(4)])
        self.assertEqual([r["head_sha"] for r in rows], [A, B, A])
        self.assertEqual(rows[0]["superseded_at"], "2026-03-01T12:00:10.000000Z")
        self.assertNotIn("superseded_at", rows[-1])

    def test_draft_promote_demote_close_reopen(self):
        self.send(1, 1, raw=payload("opened", draft=True))
        self.send(2, 2, raw=payload("synchronize", draft=True))
        self.send(3, 3, "ready_for_review")
        self.send(4, 4, raw=payload("converted_to_draft", draft=True))
        self.send(5, 5, "ready_for_review")
        self.send(6, 6, "closed")
        self.send(7, 7, "reopened")
        rows = self.export()["revisions"]
        self.assertEqual([r["revision_id"] for r in rows], [uid(3), uid(5), uid(7)])
        self.assertEqual([r.get("superseded_at") for r in rows], [
            "2026-03-01T12:00:04.000000Z", "2026-03-01T12:00:06.000000Z", None])

    def test_out_of_order_queue_writes_use_observation_order_and_honor_cutoff(self):
        self.send(2, 9, raw=payload("synchronize", B))
        self.send(1, 5)
        self.send(3, 20, "closed")
        rows = self.export(8)["revisions"]
        self.assertEqual([r["head_sha"] for r in rows], [A])
        self.assertNotIn("superseded_at", rows[0])
        self.assertEqual([r["head_sha"] for r in self.export()["revisions"]], [A, B])

    def test_receipt_timestamps_use_explicit_offset(self):
        self.send(1, 0, received_at="2026-03-01T07:00:00-05:00")
        self.assertEqual(self.export(0)["revisions"][0]["eligible_at"],
                         "2026-03-01T12:00:00.000000Z")
        with self.assertRaisesRegex(ValueError, "RFC3339"):
            self.send(2, 0, received_at="2026-03-01T12:00:00")

    def test_simultaneous_conflicting_observations_do_not_guess_order(self):
        self.send(1, 0)
        self.send(2, 0, raw=payload("synchronize", B))
        with self.assertRaisesRegex(ValueError, "simultaneous conflicting"):
            self.export()

    def test_repository_scope_forks_and_header_actions(self):
        self.assertEqual(self.send(1, 0, raw=payload("opened", repo="external/jobpulse")),
                         "ignored")
        self.assertEqual(self.send(2, 0, raw=payload("opened", repo="jae-labs/terraform")),
                         "ignored")
        self.assertEqual(self.send(3, 0, event="push"), "ignored")
        self.assertEqual(self.send(4, 0, "labeled"), "ignored")
        accepted = json.loads(payload("opened", repo="JAE-Labs/.github"))
        accepted["pull_request"]["head"]["repo"] = {"full_name": "contributor/.github"}
        self.assertEqual(self.send(5, 0, raw=json.dumps(accepted).encode()), "recorded")
        self.assertEqual(self.export()["revisions"][0]["repo"], "jae-labs/.github")

    def test_custom_scope_is_persistent_and_cannot_reinitialize(self):
        other = self.db.with_name("custom.sqlite")
        with self.assertRaisesRegex(ValueError, "only explicit lowercase"):
            ledger.initialize(other, ["external/a"])
        ledger.initialize(other, ["jae-labs/terraform"])
        self.assertEqual(ledger.export(other, ts(0), 30)["provenance"]["repositories"],
                         ["jae-labs/terraform"])
        with self.assertRaises(FileExistsError):
            ledger.initialize(other)

    def test_no_authoritative_coverage_or_check_sha(self):
        self.send(1, 0)
        result = self.export()
        self.assertIs(result["eligibility_complete"], False)
        self.assertIs(result["verdicts_complete"], False)
        self.assertEqual(result["attempts"], [])
        self.assertNotIn("check_sha", result["revisions"][0])
        self.assertEqual(result["provenance"]["clock"], "receiver_observation")

    def test_reject_inconsistent_payload_and_malformed_json(self):
        for mutate in [
            lambda row: row["pull_request"].update(number=45),
            lambda row: row["repository"].update(full_name="jae-labs/.github"),
            lambda row: row["pull_request"].update(state="closed"),
            lambda row: row["pull_request"].update(draft=0),
            lambda row: row["pull_request"]["head"].update(sha="short"),
        ]:
            with self.subTest(mutate=mutate):
                body = json.loads(payload("opened"))
                mutate(body)
                with self.assertRaises(ValueError):
                    self.send(1, 0, raw=json.dumps(body).encode())
        for raw in [b"\xff", b"not-json", b'{"a":1,"a":2}']:
            with self.assertRaises(ValueError):
                self.send(1, 0, raw=raw)
        with sqlite3.connect(self.db) as db:
            self.assertEqual(db.execute("SELECT COUNT(*) FROM deliveries").fetchone()[0], 0)

    def test_private_directory_file_and_no_symlink(self):
        link = self.db.with_name("link.sqlite")
        link.symlink_to(self.db)
        with self.assertRaisesRegex(ValueError, "non-linked file"):
            ledger.export(link, ts(0), 30)
        os.chmod(self.db, 0o644)
        with self.assertRaisesRegex(ValueError, "private, non-linked"):
            self.export()
        os.chmod(self.db.parent, 0o755)
        with self.assertRaisesRegex(ValueError, "private directory"):
            self.export()

    def test_cli_round_trip_from_signed_raw_stdin(self):
        db = self.db.with_name("cli.sqlite")
        base = [sys.executable, "-B", str(SCRIPT), "--db", str(db)]
        subprocess.run(base + ["init"], check=True, capture_output=True)
        raw = payload("opened")
        proc = subprocess.run(
            base + ["ingest", "--event", "pull_request", "--delivery", uid(1),
                    "--received-at", ts(9)], check=True, input=raw, capture_output=True,
            env=os.environ | {"GITHUB_WEBHOOK_SECRET": SECRET.decode(),
                              "GITHUB_WEBHOOK_SIGNATURE": sign(raw)})
        self.assertEqual(json.loads(proc.stdout)["status"], "recorded")
        report = subprocess.run(
            base + ["export", "--as-of", ts(15), "--deadline-seconds", "900"],
            check=True, capture_output=True)
        self.assertEqual(json.loads(report.stdout)["revisions"][0]["pr"], PR)


if __name__ == "__main__":
    unittest.main()
