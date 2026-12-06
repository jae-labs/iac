# Report-only PR feedback measurement

This pilot reconciles an explicit eligibility ledger against the required
GitHub Actions check and classifies outcomes offline. It does not create an
SLO, configure a trigger, send telemetry, or start a deployment. It does not
replace Buildevents job diagnostics.

## Input and evidence

An admission source must record one revision when its required checks become
eligible. Persist the event's timestamp; do not use commit time, polling time,
or the PR's `updated_at` as a substitute. Retain the old revision and explicitly
record supersession time, including on force-pushes. Use a distinct revision ID
even if a SHA appears again after a later push or reopen.

The adapter ledger has:

- `deadline_seconds`: positive deadline for this workflow class. Run separate
  observations for a strict feedback-time budget and a longer hard deadline.
- `eligibility_complete`: an explicit assertion from the admissions source. Use
  `false` when events are missing or the input is sampled.
- `revisions`: rows with `repo` (under `jae-labs`), `pr`, `revision_id`,
  `head_sha`, `eligible_at`, and optional `superseded_at`.
- For each row, provide `check_sha` as the exact commit GitHub checks ran
  against, `check_app_id` from the protected branch rule, and optionally
  `check_name`. Bind one exact name per revision: `Repository checks` for the
  legacy required check (also the default for historical ledgers), or `CI Gate`
  once the protected branch requires it. Do not bind both during the compatibility
  window. The check SHA may be a synthetic PR merge commit. Never join by branch
  name or assume head and merge SHA match.

This adapter is for repositories with a single required aggregate check. Do
not use it to score repositories with additional, independent required checks
until the adapter represents their full required set.

## Run locally

```bash
umask 077
python3 scripts/ci-sli-github.py ledger.json > /tmp/ci-verdict-evidence.json
python3 scripts/ci-sli-reconcile.py /tmp/ci-verdict-evidence.json
python3 -m unittest discover -s scripts -v
```

The adapter uses read-only GitHub check history, paginates attempts, checks the
application identity, and records an observation cutoff. It never writes to
GitHub. If public access hits a rate limit, use a read-only token supplied as
`GH_TOKEN`; it is never part of the output. A missing check with a complete read
is different from an API error or truncated history. The latter makes the
observation incomplete. A red aggregate check is **unknown** unless separately
classified with positive evidence of a test or code failure. The reducer
suppresses the SLI if either source is incomplete and waits for each deadline
before including a revision in the ratio. Otherwise, fast passes could enter
the calculation while equally recent misses were still pending.

## Before activating an objective or trigger

1. Capture the PR eligibility events in a durable ledger from a trusted source;
   a completion-only webhook cannot produce the denominator. Reconcile
   delivery gaps with GitHub and retain explicit coverage markers.
2. Run report-only for JobPulse and a fast repo, then expand to JAE Labs. Check
   that a missed run, rerun, red test, timeout, and superseded revision produce
   the intended classifications. An empty or partial sample is not green.
3. Choose budgets based on observed developer wait and show repo/workflow
   breakdowns and sample sizes. Configure alerts only once someone owns the
   action: inspect a blocked PR, a bad deploy, or a stale collector.
4. Only then add a Honeycomb export and SLO resources as a separately reviewed
   change. Buildevents remains the independent job-level diagnosis layer.
