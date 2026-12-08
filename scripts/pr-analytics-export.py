#!/usr/bin/env python3
"""Export reconciled canonical result events; ambiguous delivery requires manual reconciliation."""
import argparse
import json
import os
import re
from datetime import datetime
import sqlite3
import urllib.request
from contextlib import closing
from pathlib import Path

ENDPOINT = "https://api.honeycomb.io/1/events/pr-analytics"


def validate(event):
    if (event.get("event.kind") != "pr.analytics.ci_result"
            or event.get("ci.policy.scope") != "jae-labs-v1"
            or event.get("ci.feedback.hard_deadline_seconds") != 1200
            or event.get("ci.feedback.validation_sample", False) is not False
            or not isinstance(event.get("ci.event.id"), str)
            or not re.fullmatch(r"[0-9a-f]{64}", event["ci.event.id"])
            or not re.fullmatch(r"jae-labs/[a-z0-9._-]+", event.get("ci.repository", ""))
            or not isinstance(event.get("ci.feedback.deadline_at"), str)
            or event.get("ci.feedback.state") not in ("decisive", "blocked")):
        raise ValueError("Not a canonical reconciled result")
    if datetime.fromisoformat(event["ci.feedback.deadline_at"].replace("Z", "+00:00")).tzinfo is None:
        raise ValueError("Deadline requires timezone")
    if event["ci.feedback.state"] == "decisive":
        ms = event.get("ci.feedback.elapsed_ms")
        if type(ms) is not int or not 0 <= ms <= 1200000:
            raise ValueError("Invalid decisive result duration")


def export(db, events, send):
    db.execute("CREATE TABLE IF NOT EXISTS delivery (id TEXT PRIMARY KEY, payload TEXT NOT NULL, state TEXT NOT NULL)")
    db.commit()
    for event in events:
        validate(event)
        key = event["ci.event.id"]
        payload = json.dumps(event, sort_keys=True, separators=(",", ":"))
        with db:
            old = db.execute("SELECT payload, state FROM delivery WHERE id=?", (key,)).fetchone()
            if old:
                if old[0] != payload:
                    raise ValueError("Conflicting event identity")
                if old[1] == "sent":
                    continue
                raise RuntimeError("Unconfirmed delivery; reconcile event ID before retrying")
            db.execute("INSERT INTO delivery VALUES (?, ?, 'pending')", (key, payload))
        # A crash or ambiguous HTTP response is never blindly retried.
        send(payload)
        with db:
            db.execute("UPDATE delivery SET state='sent' WHERE id=?", (key,))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("events", type=argparse.FileType("r"))
    parser.add_argument("--db", required=True, type=Path)
    args = parser.parse_args()
    key = os.environ.get("HONEYCOMB_INGEST_KEY")
    if not key:
        parser.error("HONEYCOMB_INGEST_KEY is required")
    os.umask(0o077)
    events = [json.loads(line) for line in args.events if line.strip()]
    # Coverage and blocker streams are not result events.
    events = [e for e in events if e.get("event.kind") == "pr.analytics.ci_result"]
    for event in events:
        validate(event)

    def send(payload):
        request = urllib.request.Request(ENDPOINT, data=payload.encode(), headers={
            "Content-Type": "application/json", "X-Honeycomb-Team": key,
            "X-Honeycomb-Event-Time": json.loads(payload)["ci.feedback.deadline_at"]}, method="POST")
        with urllib.request.urlopen(request, timeout=15) as response:
            if not 200 <= response.status < 300:
                raise RuntimeError("Honeycomb did not acknowledge delivery")

    with closing(sqlite3.connect(args.db)) as db:
        export(db, events, send)


if __name__ == "__main__":
    main()
