# Disable Honeycomb deletion protection before the approved dataset retirement.
# Terraform prevent_destroy remains until the removal change is reviewed.
locals {
  pr_analytics_dataset        = "pr-analytics"
  ci_feedback_preview_dataset = "gha-ci-pr-feedback-preview"
}

resource "honeycombio_dataset" "pr_analytics" {
  name             = local.pr_analytics_dataset
  description      = "Retired PR Analytics dataset retained for historical reference. Active CI objectives use gha-builds."
  delete_protected = false

  lifecycle {
    prevent_destroy = true
  }
}

resource "honeycombio_column" "pr_analytics_result" {
  depends_on = [honeycombio_dataset.pr_analytics]

  for_each = {
    "ci.feedback.elapsed_ms"            = "integer"
    "ci.feedback.hard_deadline_seconds" = "integer"
    "ci.feedback.state"                 = "string"
    "ci.feedback.validation_sample"     = "boolean"
    "ci.policy.scope"                   = "string"
    "ci.repository"                     = "string"
    "event.kind"                        = "string"
  }

  dataset     = local.pr_analytics_dataset
  name        = each.key
  type        = each.value
  description = "Source field for a PR Analytics result event."

  lifecycle {
    prevent_destroy = true
  }
}

resource "honeycombio_dataset" "ci_feedback_preview" {
  name             = local.ci_feedback_preview_dataset
  description      = "Retired PR feedback preview retained for historical reference. Active CI objectives use gha-builds."
  delete_protected = false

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
