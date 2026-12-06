# Reviewed sample exclusion final: accept write timestamps on the two known datasets.
# Reviewed read-only guard diagnosis: classify refreshes without applying.
# Reviewed sample exclusion retry: permit only verified provider metadata.
# Reviewed sample exclusion: keep validation events out of preview SLIs.
# Approved schema retry: declare only the six preview source columns.
# Approved diagnostic retry: identify the remaining Honeycomb apply failure.
# Approved resume: reconcile only missing preview resources.
# Approved retry: at most one refresh-only update with unchanged identity.
# Provisional CI feedback objectives. Never interpret an empty or unreconciled
# dataset as a healthy error budget. No alerts are attached to this rollout.
locals {
  # The provider invalidates its computed slug during dataset updates. Keep
  # dependent schema resources bound to the existing, immutable dataset slug.
  ci_feedback_preview_dataset = "gha-ci-pr-feedback-preview"
  ci_feedback_preview_scope   = "jae-labs-preview-v1"

  ci_feedback_preview_repositories = toset([
    "jae-labs/.github",
    "jae-labs/dotfiles",
    "jae-labs/flashcards",
    "jae-labs/ha-eufy-mower-e15",
    "jae-labs/ha-eufy-omni-c20",
    "jae-labs/ha-eufy-scale-p2-pro",
    "jae-labs/homebrew-formulae",
    "jae-labs/jobpulse",
    "jae-labs/pages",
    "jae-labs/repo-sentinel",
    "jae-labs/sandbox",
    "jae-labs/scripts",
    "jae-labs/skills",
    "jae-labs/template",
    "jae-labs/terraform",
    "jae-labs/tools",
  ])
  ci_feedback_preview_repo_checks = join(", ", [
    for repo in sort(tolist(local.ci_feedback_preview_repositories)) :
    format("$ci.repository = %s", jsonencode(repo))
  ])
  ci_feedback_preview_objectives = {
    availability = {
      deadline_seconds = 1200
      target           = 99
    }
    speed = {
      deadline_seconds = 600
      target           = 95
    }
  }
}

resource "honeycombio_dataset" "ci_feedback_preview" {
  name             = local.ci_feedback_preview_dataset
  description      = "PR Analytics for all 16 JAE Labs repositories. Reconcile event coverage and deduplication against GitHub before interpreting organization-wide results."
  delete_protected = true

  lifecycle {
    prevent_destroy = true
  }
}

resource "honeycombio_column" "ci_feedback_preview_source" {
  depends_on = [honeycombio_dataset.ci_feedback_preview]

  for_each = {
    "ci.feedback.elapsed_ms"            = "integer"
    "ci.feedback.hard_deadline_seconds" = "integer"
    "ci.feedback.state"                 = "string"
    "ci.policy.scope"                   = "string"
    "ci.repository"                     = "string"
    "event.kind"                        = "string"
  }

  dataset     = local.ci_feedback_preview_dataset
  name        = each.key
  type        = each.value
  description = "Source field for the provisional CI feedback event contract."

  lifecycle {
    prevent_destroy = true
  }
}

resource "honeycombio_derived_column" "ci_feedback_preview" {
  depends_on = [honeycombio_column.ci_feedback_preview_source]

  for_each    = local.ci_feedback_preview_objectives
  dataset     = local.ci_feedback_preview_dataset
  alias       = "sli.ci.pr.feedback.${each.key}.preview_v1"
  description = "Provisional. One event per eligible PR revision, with a trustworthy verdict within ${each.value.deadline_seconds} seconds. Reconcile ingestion against GitHub before interpreting the result."

  expression = trimspace(<<-EOT
    IF(
      AND(
        $event.kind = "ci.pr.feedback",
        OR(NOT(EXISTS($ci.feedback.validation_sample)), EQUALS($ci.feedback.validation_sample, false)),
        $ci.policy.scope = ${jsonencode(local.ci_feedback_preview_scope)},
        $ci.feedback.hard_deadline_seconds = 1200,
        OR(${local.ci_feedback_preview_repo_checks})
      ),
      IF(
        $ci.feedback.state = "blocked",
        false,
        IF(
          AND(
            $ci.feedback.state = "decisive",
            EXISTS($ci.feedback.elapsed_ms),
            $ci.feedback.elapsed_ms >= 0
          ),
          $ci.feedback.elapsed_ms <= ${each.value.deadline_seconds * 1000},
          null
        )
      ),
      null
    )
  EOT
  )
}

resource "honeycombio_slo" "ci_feedback_preview" {
  for_each          = local.ci_feedback_preview_objectives
  name              = each.key == "availability" ? "CI Availability" : "CI Speed"
  description       = "Eligible PR revisions in the 16 JAE Labs repositories with a trustworthy CI result within ${each.value.deadline_seconds} seconds. Confirm complete, deduplicated coverage against GitHub. No alerts configured."
  datasets          = [local.ci_feedback_preview_dataset]
  sli               = honeycombio_derived_column.ci_feedback_preview[each.key].alias
  target_percentage = each.value.target
  time_period       = 28
  tags              = { area = "ci", status = "provisional" }
}
