#!/usr/bin/env python3
"""Internal WSGI webhook handler. Expose only behind a trusted TLS proxy."""
from datetime import datetime, timezone
from functools import lru_cache
from importlib.util import module_from_spec, spec_from_file_location
import json
import os
from pathlib import Path
import re
import sqlite3

_spec = spec_from_file_location("ci_pr_eligibility", Path(__file__).with_name("ci-pr-eligibility.py"))
_ledger = module_from_spec(_spec)
_spec.loader.exec_module(_ledger)
PATH = "/webhooks/github/pull-request"


def create_app(db, secret, *, clock=lambda: datetime.now(timezone.utc)):
    if not isinstance(secret, bytes) or len(secret) < 32:
        raise ValueError("Configure a high-entropy webhook secret of at least 32 bytes")

    def app(environ, start_response):
        def reply(code, body):
            data = (json.dumps({"status": body}, separators=(",", ":")) + "\n").encode()
            start_response(code, [
                ("Content-Type", "application/json"),
                ("Content-Length", str(len(data))),
                ("Cache-Control", "no-store"),
            ])
            return [data]

        if environ.get("PATH_INFO") != PATH:
            return reply("404 Not Found", "not_found")
        if environ.get("REQUEST_METHOD") != "POST":
            return reply("405 Method Not Allowed", "method_not_allowed")
        arrived = clock()
        if arrived.tzinfo is None:
            return reply("503 Service Unavailable", "receiver_clock_invalid")
        if environ.get("HTTP_TRANSFER_ENCODING"):
            return reply("400 Bad Request", "proxy_must_dechunk")
        length = environ.get("CONTENT_LENGTH", "")
        if not isinstance(length, str) or not re.fullmatch(r"[1-9][0-9]{0,7}", length):
            return reply("400 Bad Request", "invalid_length")
        if int(length) > _ledger.MAX_PAYLOAD:
            return reply("413 Payload Too Large", "oversize")
        if environ.get("CONTENT_TYPE", "").split(";", 1)[0].strip().lower() != "application/json":
            return reply("415 Unsupported Media Type", "json_required")
        signature = environ.get("HTTP_X_HUB_SIGNATURE_256")
        if not isinstance(signature, str) or not re.fullmatch(r"sha256=[0-9a-f]{64}", signature):
            return reply("401 Unauthorized", "invalid_signature")
        event = environ.get("HTTP_X_GITHUB_EVENT", "")
        delivery = environ.get("HTTP_X_GITHUB_DELIVERY", "")
        if event not in {"pull_request", "ping"} or not re.fullmatch(r"[0-9a-fA-F-]{36}", delivery):
            return reply("400 Bad Request", "invalid_delivery_metadata")
        try:
            raw = environ["wsgi.input"].read(int(length))
        except (KeyError, OSError):
            return reply("400 Bad Request", "unreadable_body")
        if not isinstance(raw, bytes) or len(raw) != int(length):
            return reply("400 Bad Request", "truncated_body")
        try:
            _ledger.authenticate(raw, secret, signature)
        except ValueError:
            return reply("401 Unauthorized", "invalid_signature")
        if event == "ping":
            # A ping verifies transport, not PR admission or database health.
            return reply("200 OK", "signed_ping_received")
        try:
            result = _ledger.ingest(db, raw, secret=secret, signature=signature, event=event,
                                    delivery=delivery, received_at=arrived.isoformat())
        except (OSError, sqlite3.Error):
            # Never acknowledge an unsaved delivery. GitHub needs explicit
            # failed-delivery reconciliation; a retry is not automatic.
            return reply("503 Service Unavailable", "ledger_write_failed")
        except ValueError:
            return reply("400 Bad Request", "delivery_rejected")
        return reply("202 Accepted" if result == "recorded" else "200 OK", result)

    return app


@lru_cache(maxsize=1)
def from_environment():
    """Create the app using environment secrets from a trusted process manager."""
    return create_app(os.environ["CI_ELIGIBILITY_DB"], os.environb[b"GITHUB_WEBHOOK_SECRET"])


def application(environ, start_response):
    """WSGI entrypoint; restart worker processes after a secret rotation."""
    return from_environment()(environ, start_response)
