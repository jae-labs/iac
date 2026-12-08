# CI reliability and bottleneck diagnostics

## Observed CI objectives

The canonical dataset is `gha-builds`. A trusted workflow-run notification
uses Buildevents to emit one result per completed CI attempt, independently
of the required CI Gate. CI Success targets 99% successful attempts; CI
Speed targets 95% of attempts ending within ten minutes. Both use 28 days.
Cancelled attempts are recorded for diagnostics but excluded from both SLOs.
Skipped and manual runs, and CI that never starts, are excluded.
Job events remain diagnostic, not SLO observations. Verify counts and types
against GitHub before interpreting budgets or adding an alert recipient.

The retired PR feedback datasets and schema remain managed and delete-protected;
their obsolete SLIs and SLOs are removed. No separate collector is needed.
Job dashboards select root events with `job.status` present, retaining historical
job telemetry without a signal field. Workflow observations use
`ci.signal = workflow` and `ci.workflow.elapsed_ms`. Coverage diagnostics exclude
workflow events but retain roots without job status to expose instrumentation gaps.

CI exists to give a developer a trustworthy verdict on a revision. A failing
test can be the right verdict. A missing, late, or inconclusive verdict is a
problem even if the jobs that did report happen to be green.

## Availability and latency: measure the experience

| Signal | Population | Good event | Do not count as good |
| --- | --- | --- | --- |
| PR verdict by deadline | One eligible, non-superseded PR revision, regardless of workflow attempts | Its required check gives a definitive pass or code-related failure before the workflow's deadline | Runner or dependency infrastructure failure, timeout, or missing verdict at the deadline |
| Verified production deploy | One authorized deployment intent for an exact revision and target set | All intended targets serve that revision and pass required smoke checks by the deadline | Failed or missing checks, partial deploy, or rollback |

Start the PR clock when the revision becomes eligible for required checks, not
when a runner starts. Keep retries against the original clock. Track superseded
revisions separately; do not infer supersession from cancellation alone. For
deployment recovery, track time to restore separately rather than marking the
failed deployment good.

Use GitHub as the source for revision eligibility, job/check conclusions and
timing. Join independently observed smoke results where needed. A completion
event alone cannot identify revisions whose workflows never start: reconcile
against eligible revisions and emit one overdue outcome when a deadline passes.
Deduplicate by stable revision or deployment identity. Treat unclassified
failure as unknown until evidence supports a category; never silently drop it
from the denominator or call it good. Check counts against the source before
trusting any percentage.

Baseline for at least two weeks and show the sample count by repo/workflow.
Use a longer window or individual incident reviews for low-volume workflows.
Choose deadlines based on what a developer can reasonably wait for. A 6-minute
deadline and 95% target over 28 days are JobPulse pilot hypotheses, not a
commitment. Use a Terraform-managed Honeycomb SLI and native SLO only after
validating coverage, classification, and plan entitlement; otherwise track
good/total on a board. Do not page on a noisy percentile or a low-volume error
budget; use a clear action, such as investigating a failed verified deploy.

## Diagnostics: find what delayed the gate

The current `gha-builds` events represent jobs. They show when a job was slow
or did not succeed, on instrumented runs only. A review of the main CI workflow
in each of the 16 JAE Labs repos found direct Buildevents wiring in 10; even
there it is conditional, so this is not data coverage. These events are neither an eligibility
ledger nor a workflow critical path. Turn to GitHub for queue time and each
job's dependencies. For worker jobs whose completion directly gates a required
check, compare when they finished rather than adding up parallel durations.

For a concrete JobPulse run, export the exact attempt's jobs and pass the
direct prerequisites from the workflow's `needs` list (use display names):

```bash
gh api --paginate --slurp \
  'repos/jae-labs/jobpulse/actions/runs/47422248862/attempts/1/jobs?per_page=100' \
  --jq '{total_count: .[0].total_count, jobs: [.[].jobs[]]}' > /tmp/ci-jobs.json
python3 scripts/ci-gate-diagnostics.py /tmp/ci-jobs.json \
  --dependency 'Code Quality & Build Check' \
  --dependency 'Tenant Isolation Guardrails' \
  --dependency 'Scraper Quality & Tests' \
  --dependency 'Migration Upgrade Rehearsal'
```

This reports the last executed direct prerequisites, any ties, the gap before
the gate started, and the longest timestamped steps. The gap is not necessarily
runner queue time. The last direct prerequisite may itself have waited on
another job. Inspect that job and its prerequisites before changing anything.
Compare slow runs against comparable green or fast runs. For example, on that
run the database isolation job finished last; its schema and database behavior
step took 113 seconds. That is a clue, not proof that any particular Supabase
service is safe to remove.

Keep API keys in the runtime secret store. Never export job logs, raw payloads,
Terraform plans, or state into CI telemetry. Keep this collector or reporting
work outside the required product check so telemetry outages cannot block PRs.

References: [Google SRE Workbook: Implementing SLOs](https://sre.google/workbook/implementing-slos/),
[GitHub workflow jobs API](https://docs.github.com/en/rest/actions/workflow-jobs).
