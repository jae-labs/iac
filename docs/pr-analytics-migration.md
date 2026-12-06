# PR Analytics migration

| Surface | Name |
| --- | --- |
| GitHub required check | CI Gate |
| Honeycomb board | PR Analytics |
| New event dataset | `pr-analytics` |
| PR outcome event | `pr.analytics.ci_result` |
| Objectives | CI Availability and CI Speed |

Keep `gha-builds` for job-level diagnostics. A useful CI result can pass or
fail tests; runner errors, timeouts, and missing results are not useful.
The existing objectives are 99% within 20 minutes and 95% within 10 minutes,
over 28 days. Keep the Preview label until all 16 repositories have verified
reconciled coverage. Renaming is not a change to the objectives.

## Deployment sequence

1. Rename existing SLOs in place. PR CI checks configuration; the protected
   Terraform plan runs on `main` after merge. The intended changes are
   display names only, with no replacement, deletion, or scope changes.
2. Create `pr-analytics` as a new, separately managed dataset. Version the
   producer and schema together. The pinned provider would replace the
   dataset if its name changed, so leave the legacy dataset protected and
   readable. Do not copy test samples or turn on alerts just to populate it.
3. Support both GitHub names during the CI Gate migration. Reconcile one
   result per eligible PR revision even when both checks exist. Write each
   logical result at most once to each destination; never count a legacy
   and a new copy together. Keep the old signal live until coverage, timing,
   SLI parity, sample exclusion, and missing-result handling are verified.
4. Switch the board and SLO inputs after a comparable measurement window.
   Check fractional coverage per repo and gaps on fork and Dependabot PRs.
   Keep the old dataset readable; stop legacy writes only after parity.
   Roll back by switching readers back to the legacy pipeline if parity fails.

No credential, endpoint secret, raw Terraform plan, or private state belongs
in a PR, artifact, or log.
