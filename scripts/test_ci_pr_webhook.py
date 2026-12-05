import hashlib
import hmac
from importlib.util import module_from_spec, spec_from_file_location
from datetime import datetime, timezone
from io import BytesIO
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

spec = spec_from_file_location("ci_pr_webhook", Path(__file__).with_name("ci_pr_webhook.py"))
receiver = module_from_spec(spec)
spec.loader.exec_module(receiver)
SECRET = b"a-test-secret-not-for-production-12345"
WHEN = datetime(2026, 12, 5, tzinfo=timezone.utc)
DELIVERY = "00000000-0000-4000-8000-000000000001"
BODY = json.dumps({
    "action": "opened", "number": 123,
    "repository": {"full_name": "jae-labs/jobpulse"},
    "pull_request": {
        "number": 123, "state": "open", "draft": False,
        "base": {"repo": {"full_name": "jae-labs/jobpulse"}},
        "head": {"sha": "a" * 40},
    },
}).encode()


class ReceiverTests(unittest.TestCase):
    def setUp(self):
        self.temp = TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / "ledger.sqlite"
        receiver._ledger.initialize(self.path)
        self.app = receiver.create_app(self.path, SECRET, clock=lambda: WHEN)

    def send(self, raw=BODY, **overrides):
        headers = dict(
            REQUEST_METHOD="POST", PATH_INFO=receiver.PATH,
            CONTENT_LENGTH=str(len(raw)), CONTENT_TYPE="application/json",
            HTTP_X_GITHUB_EVENT="pull_request", HTTP_X_GITHUB_DELIVERY=DELIVERY,
            HTTP_X_HUB_SIGNATURE_256="sha256=" + hmac.new(SECRET, raw, hashlib.sha256).hexdigest(),
        )
        headers["wsgi.input"] = BytesIO(raw)
        headers.update(overrides)
        statuses = []
        response = b"".join(self.app(headers, lambda status, _headers: statuses.append(status)))
        return statuses[0], json.loads(response)["status"]

    def test_persists_before_ack_and_idempotent_redelivery(self):
        self.assertEqual(self.send(), ("202 Accepted", "recorded"))
        self.assertEqual(self.send(), ("200 OK", "duplicate"))
        report = receiver._ledger.export(self.path, WHEN.isoformat(), 900)
        self.assertEqual(len(report["revisions"]), 1)
        self.assertFalse(report["eligibility_complete"])

    def test_invalid_signature_and_bad_payload_never_persist(self):
        generated = "sha256=" + "0" * 64
        self.assertEqual(self.send(HTTP_X_HUB_SIGNATURE_256=generated)[0], "401 Unauthorized")
        self.assertEqual(self.send(b'{}')[0], "400 Bad Request")
        self.assertEqual(receiver._ledger.export(self.path, WHEN.isoformat(), 900)["revisions"], [])

    def test_proxy_validation_bounds_and_method(self):
        for changes, status in (
            ({"CONTENT_LENGTH": str(receiver._ledger.MAX_PAYLOAD + 1)}, "413 Payload Too Large"),
            ({"CONTENT_LENGTH": str(len(BODY) + 1)}, "400 Bad Request"),
            ({"HTTP_TRANSFER_ENCODING": "chunked"}, "400 Bad Request"),
            ({"REQUEST_METHOD": "GET"}, "405 Method Not Allowed"),
            ({"CONTENT_TYPE": "text/plain"}, "415 Unsupported Media Type"),
            ({"PATH_INFO": "/other"}, "404 Not Found"),
        ):
            with self.subTest(changes=changes):
                self.assertEqual(self.send(**changes)[0], status)

    def test_failed_write_is_not_acknowledged(self):
        self.path.unlink()
        self.assertEqual(self.send(), ("503 Service Unavailable", "ledger_write_failed"))

    def test_signed_ping_is_not_an_admission(self):
        self.assertEqual(self.send(b'{}', HTTP_X_GITHUB_EVENT="ping"), ("200 OK", "signed_ping_received"))
        self.assertEqual(receiver._ledger.export(self.path, WHEN.isoformat(), 900)["revisions"], [])


if __name__ == "__main__":
    unittest.main()
