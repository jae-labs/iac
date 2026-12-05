# Staged PR webhook receiver

`scripts/ci_pr_webhook.py:application` is a private WSGI entry point for the
existing [eligibility ledger](ci-sli-ledger.md). It accepts signed JSON
deliveries at `POST /webhooks/github/pull-request`. It returns success only
after a new delivery is committed, or when an existing duplicate or
out-of-scope delivery is deliberately ignored. A signed ping proves transport
only. A database error returns 503 so the delivery can be reconciled.

No endpoint, GitHub webhook, secret, public URL, or production worker is
created by this change.

## Deployment prerequisites

- A trusted TLS proxy in front of a private loopback or Unix-socket WSGI
  service. Never expose a development WSGI server publicly. Limit request
  size to 2 MiB and enforce a bounded total read timeout at the proxy.
- Preserve the exact request bytes and the GitHub event, delivery and signature
  headers. Reject ambiguous duplicate headers. Do not log request bodies,
  signatures, or secrets. Store the database on a persistent private volume
  and run the receiver as its owner.
- Provide `CI_ELIGIBILITY_DB` and a high-entropy `GITHUB_WEBHOOK_SECRET` from the
  service's secret store. The GitHub webhook must use the matching secret,
  JSON payloads, and only the pilot repositories. Restart receiver workers
  after rotation.
- Check actual delivery history and replay failed deliveries using GitHub's
  tools. Receiver timestamps are observed arrival, not a guarantee of
  GitHub event creation time. No SLI is publishable on this source alone
  until admission coverage and check bindings are verified.

Use `python3 -m unittest discover -s scripts -v` before deployment. Tests
exercise the WSGI request handler without binding a socket. A live TLS,
signed delivery, persistent restart and redelivery check are still required.
