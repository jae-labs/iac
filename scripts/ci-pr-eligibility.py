#!/usr/bin/env python3
"""Stage signed GitHub PR deliveries in a private SQLite observation ledger.

Trusted receiver responsibilities: restrict transport to your webhook, supply
its X-GitHub-{Event,Delivery} headers and the original arrival time, authenticate
against the raw bytes before enqueueing, and use the exact same bytes on replay.
GitHub signs the body, not the headers or time. This CLI is not a web server;
never expose it to callers who can choose receiver metadata. GitHub does not
guarantee delivery order, timeliness, or completeness. This ledger projects
observations in receipt order (not event cause order); it must NOT certify
eligibility coverage or bind verdicts/merge-test SHAs. No raw payloads are kept.
"""
import argparse
import hashlib
import hmac
import json
import os
import re
import sqlite3
import stat
import sys
import uuid
from contextlib import closing
from datetime import datetime, timezone
from pathlib import Path

DEFAULT_REPOS = ("jae-labs/.github", "jae-labs/jobpulse")
MAX_PAYLOAD = 2 * 1024 * 1024
ADMIT = {"opened", "reopened", "ready_for_review", "synchronize"}
RETIRE = {"closed", "converted_to_draft"}
SCHEMA = (
    "CREATE TABLE IF NOT EXISTS metadata (scope TEXT NOT NULL)",
    """CREATE TABLE IF NOT EXISTS deliveries (
        delivery TEXT PRIMARY KEY, digest TEXT NOT NULL, received_at TEXT NOT NULL,
        repo TEXT NOT NULL, pr INTEGER NOT NULL, action TEXT NOT NULL,
        head_sha TEXT NOT NULL, eligible INTEGER NOT NULL CHECK (eligible IN (0, 1))
    )""",
    "CREATE INDEX IF NOT EXISTS deliveries_receipt ON deliveries (received_at, delivery)",
)


def require(ok, message):
    if not ok:
        raise ValueError(message)


def stamp(raw):
    require(isinstance(raw, str) and re.fullmatch(
        r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|[+-]\d{2}:\d{2})", raw),
        "timestamp must be RFC3339 with explicit offset")
    try:
        as_utc = datetime.fromisoformat(raw.replace("Z", "+00:00")).astimezone(timezone.utc)
    except (ValueError, OverflowError):
        raise ValueError("invalid timestamp") from None
    return as_utc.isoformat(timespec="microseconds").replace("+00:00", "Z")


def normalize_scope(repos):
    require(repos and all(isinstance(s, str) and
            re.fullmatch(r"jae-labs/(?=[a-z0-9._-]{1,100}$)(?!\.{1,2}$)[a-z0-9._-]+", s)
            for s in repos), "only explicit lowercase jae-labs repositories are allowed")
    return tuple(sorted(set(repos)))


def authenticate(raw, secret, signature):
    require(isinstance(raw, bytes) and 0 < len(raw) <= MAX_PAYLOAD, "invalid body size")
    require(isinstance(secret, bytes) and secret, "missing webhook secret")
    expected = "sha256=" + hmac.new(secret, raw, hashlib.sha256).hexdigest()
    require(isinstance(signature, str) and
            re.fullmatch(r"sha256=[0-9a-f]{64}", signature) and
            hmac.compare_digest(expected, signature), "invalid webhook signature")


def load_payload(pairs):
    values = {}
    for key, value in pairs:
        require(key not in values, "duplicate webhook JSON field")
        values[key] = value
    return values


def normalize(raw, event, delivery, received_at, repos):
    # The caller must authenticate before attempting to interpret any field.
    received_at = stamp(received_at)
    try:
        require(isinstance(delivery, str) and str(uuid.UUID(delivery)) == delivery.lower(),
                "invalid delivery UUID")
    except (ValueError, AttributeError):
        raise ValueError("invalid delivery UUID") from None
    delivery = delivery.lower()
    if event != "pull_request":
        return None
    try:
        data = json.loads(raw.decode("utf-8"), object_pairs_hook=load_payload)
        action = data["action"]
        require(isinstance(action, str), "invalid action")
        if action not in ADMIT | RETIRE:
            return None
        repo = data["repository"]["full_name"]
        require(isinstance(repo, str), "invalid repository")
        repo = repo.lower()
        if repo not in repos:
            return None
        pr, info = data["number"], data["pull_request"]
        require(type(pr) is int and 0 < pr < 2**63 and
                type(info["number"]) is int and pr == info["number"], "invalid PR number")
        require(info["base"]["repo"]["full_name"].lower() == repo, "base repository mismatch")
        sha = info["head"]["sha"]
        require(isinstance(sha, str) and re.fullmatch(r"[a-fA-F0-9]{40}", sha),
                "expected full head SHA")
        state, draft = info["state"], info["draft"]
        require(type(draft) is bool and state == ("closed" if action == "closed" else "open"),
                "unexpected PR lifecycle state")
        require(action not in {"converted_to_draft", "ready_for_review"} or
                draft == (action == "converted_to_draft"), "inconsistent PR draft state")
        return (delivery, hashlib.sha256(raw).hexdigest(), received_at, repo, pr, action,
                sha.lower(), action in ADMIT and not draft)
    except (KeyError, TypeError, AttributeError, RecursionError, UnicodeError, json.JSONDecodeError):
        raise ValueError("invalid pull_request payload") from None


def open_db(path, mode):
    path = Path(path).absolute()
    parent = path.parent.lstat()
    require(stat.S_ISDIR(parent.st_mode) and parent.st_uid == os.geteuid() and
            parent.st_mode & 0o077 == 0, "database parent must be an owned private directory")
    if mode == "create":
        fd = os.open(path, os.O_CREAT | os.O_EXCL | os.O_WRONLY | os.O_NOFOLLOW, 0o600)
        os.close(fd)
    entry = path.lstat()
    require(stat.S_ISREG(entry.st_mode) and entry.st_uid == os.geteuid() and
            entry.st_nlink == 1 and entry.st_mode & 0o077 == 0,
            "database must be an owned private, non-linked file")
    return sqlite3.connect(path.as_uri() + ("?mode=ro" if mode == "ro" else "?mode=rw"),
                           uri=True, timeout=5)


def initialize(path, repos=DEFAULT_REPOS):
    repos = normalize_scope(repos)
    with closing(open_db(path, "create")) as db, db:
        db.execute("BEGIN IMMEDIATE")
        for statement in SCHEMA:
            db.execute(statement)
        db.execute("INSERT INTO metadata VALUES (?)", (json.dumps(repos),))


def scope_from(db):
    records = db.execute("SELECT scope FROM metadata").fetchall()
    require(len(records) == 1, "invalid ledger scope")
    return normalize_scope(json.loads(records[0][0]))


def ingest(path, raw, *, secret, signature, event, delivery, received_at):
    authenticate(raw, secret, signature)
    with closing(open_db(path, "rw")) as db, db:
        db.execute("BEGIN IMMEDIATE")
        record = normalize(raw, event, delivery, received_at, scope_from(db))
        existing = db.execute("SELECT digest FROM deliveries WHERE delivery = ?",
                              (delivery.lower(),)).fetchone()
        if existing is not None:
            require(record is not None and hmac.compare_digest(existing[0], record[1]),
                    "conflicting delivery UUID")
            return "duplicate"
        if record is None:
            return "ignored"
        db.execute("INSERT INTO deliveries VALUES (?, ?, ?, ?, ?, ?, ?, ?)", record)
    return "recorded"


def export(path, as_of, deadline_seconds):
    cutoff = stamp(as_of)
    require(type(deadline_seconds) is int and 0 < deadline_seconds <= 86400 * 30,
            "invalid deadline_seconds")
    with closing(open_db(path, "ro")) as db, db:
        db.execute("BEGIN")
        repos = scope_from(db)
        rows = db.execute("""SELECT received_at, delivery, repo, pr, head_sha, eligible
                             FROM deliveries WHERE received_at <= ?
                             ORDER BY received_at, delivery""", (cutoff,))
        active = {}
        revisions = []
        previous = {}
        for at, delivery, repo, pr, sha, eligible in rows:
            key = repo, pr
            # At equal observation time there is no trustworthy event order.
            # Do not publish even exploratory rows if these observations conflict.
            require(key not in previous or previous[key][0] != at or
                    previous[key][1:] == (sha, eligible),
                    "simultaneous conflicting observations for a PR")
            previous[key] = at, sha, eligible
            prior = active.get(key)
            if eligible and prior and sha == prior["head_sha"]:
                continue
            if prior:
                prior["superseded_at"] = at
                del active[key]
            if eligible:
                revision = dict(repo=repo, pr=pr, revision_id=delivery, head_sha=sha,
                                eligible_at=at)
                active[key] = revision
                revisions.append(revision)
    return dict(as_of=cutoff, deadline_seconds=deadline_seconds,
                eligibility_complete=False, verdicts_complete=False,
                revisions=revisions, attempts=[],
                provenance=dict(repositories=list(repos), clock="receiver_observation",
                                verdict_binding="none"))


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--db", required=True, help="ledger under an existing 0700 directory")
    sub = parser.add_subparsers(dest="command", required=True)
    init = sub.add_parser("init")
    init.add_argument("--repo", action="append", help="repeat to replace default repository scope")
    stage = sub.add_parser("ingest", help="read raw bytes on stdin; signature and secret via env")
    stage.add_argument("--event", required=True)
    stage.add_argument("--delivery", required=True)
    stage.add_argument("--received-at", required=True)
    view = sub.add_parser("export")
    view.add_argument("--as-of", required=True)
    view.add_argument("--deadline-seconds", required=True, type=int)
    args = parser.parse_args()
    try:
        if args.command == "init":
            initialize(args.db, args.repo or DEFAULT_REPOS)
            result = {"status": "initialized"}
        elif args.command == "ingest":
            result = dict(status=ingest(
                args.db, sys.stdin.buffer.read(MAX_PAYLOAD + 1),
                secret=os.environb.get(b"GITHUB_WEBHOOK_SECRET", b""),
                signature=os.environ.get("GITHUB_WEBHOOK_SIGNATURE"), event=args.event,
                delivery=args.delivery, received_at=args.received_at))
        else:
            result = export(args.db, args.as_of, args.deadline_seconds)
    except (ValueError, OSError, sqlite3.Error) as exc:
        parser.exit(2, f"ledger error: {exc}\n")
    print(json.dumps(result, indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
