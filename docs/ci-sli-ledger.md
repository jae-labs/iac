# CI eligibility ledger and Honeycomb event contract

The pilot records authenticated pull-request deliveries into a private SQLite
ledger. It preserves eligibility episodes across new heads, drafts, closure,
and reopening. It can ingest captured deliveries offline. It does not expose
an HTTP endpoint, install a webhook, send events, or activate SLOs.

## Capture and dry-run

Use a trusted receiver to capture the original arrival timestamp, event type,
delivery ID, signature, and raw bytes. The secret and signature are supplied
through `GITHUB_WEBHOOK_SECRET` and `GITHUB_WEBHOOK_SIGNATURE`. Never pass the
secret as a command argument or print the raw delivery. GitHub signs the
body, not the timestamp or headers. Restricted receiver access and delivery
reconciliation are separate responsibilities.

The default pilot scope is `jae-labs/jobpulse` and `jae-labs/.github`. The
repository list is fixed when the database is initialized. Do not copy the
database into source control or publish it as a CI artifact.

```bash
umask 077
mkdir -p "$HOME/.local/state/jae-ci-sli"
DB="$HOME/.local/state/jae-ci-sli/eligibility.sqlite"
python3 scripts/ci-pr-eligibility.py --db "$DB" init
python3 scripts/ci-pr-eligibility.py --db "$DB" ingest \
  --event pull_request --delivery "$DELIVERY_ID" --received-at "$RECEIVED_AT" \
  < "$RAW_GITHUB_DELIVERY"
python3 scripts/ci-pr-eligibility.py --db "$DB" export \
  --as-of "$REPORT_CUTOFF" --deadline-seconds 900 > "$PRIVATE_LEDGER_EXPORT"
python3 scripts/ci-sli-github.py "$PRIVATE_LEDGER_EXPORT" > "$PRIVATE_EVIDENCE"
python3 scripts/ci-sli-reconcile.py "$PRIVATE_EVIDENCE" > "$PRIVATE_REPORT"
```

Delivery arrival is not proof of when a revision first became eligible on
GitHub. The ledger export always marks admission coverage incomplete. It
does not invent a check SHA or a successful verdict. Match revisions to the
exact check SHA and the required check's GitHub app ID using independently
verified GitHub data; an unbound revision is preserved as unknown. Do not set
the coverage flags to true just because a worker wrote every row it saw.

## Render events, without sending them

```bash
python3 scripts/ci-sli-events.py "$PRIVATE_REPORT" "$PRIVATE_COVERAGE" \
  --blockers "$VERIFIED_CURRENT_BLOCKERS" > "$PRIVATE_EVENT_PREVIEW"
```

The coverage input is independently reconciled by repository and contains
`repo`, `expected`, `observed`, `complete`, and `window_end`. The cutoff
must match the report. The optional blockers input supplies `repo`, `pr`,
`revision_id`, `head_sha`, `observed_at`, and `active` for current heads
independently verified at that same cutoff.

| Event kind | Meaning |
| --- | --- |
| `ci.pr.coverage` | Coverage evidence for a repository and exact window; zero activity is not a health verdict. |
| `ci.pr.feedback` | A mature, verified verdict episode, marked `decisive` if trustworthy by the hard deadline or `blocked` otherwise. Duration is present only for decisive outcomes. |
| `ci.pr.blocker` | A separately verified current, overdue PR head still without a usable verdict. A reported historical miss alone cannot emit this. |

Use the same canonical cutoff, duration policy, and `--scope` when replaying. The preview
uses stable occurrence IDs, not SHA alone. Stable IDs are not exactly-once
delivery; a future sender needs a durable sent-event ledger, per-event result
checking, and an explicit retry policy. Before activation, test webhook
redelivery and missing deliveries, prove coverage against GitHub independently,
and validate the live dataset, plan tier, and notification recipients.

## Canonical PR Analytics contract

For the active `pr-analytics` dataset, reconcile a 1200-second hard-deadline
report and render with `--scope jae-labs-v1`. The result kind is
`pr.analytics.ci_result`; legacy scopes still render `ci.pr.feedback`.
Coverage remains mandatory; no validation sample or incomplete observation
can produce an eligible result. The renderer is still stdout-only.
Production capture, independently reconciled coverage and a durable sender
must be deployed before interpreting the active SLOs or enabling alerts.

A runtime with verified coverage can use the separate exporter:

```bash
python3 scripts/pr-analytics-export.py "$PRIVATE_EVENT_PREVIEW" \
  --db "$HOME/.local/state/jae-ci-sli/pr-analytics-delivery.sqlite"
```

Supply a dataset-authorized `HONEYCOMB_INGEST_KEY` through the runtime secret
store. Keep the persistent delivery database private. Only canonical result
events are sent; the event timestamp is the original deadline rather than
the time of export. Acknowledged events are skipped on replay; ambiguous
deliveries stop and require reconciliation by `ci.event.id` before retry.
This command has no deployment wiring and must not run against incomplete
or synthetic evidence.
