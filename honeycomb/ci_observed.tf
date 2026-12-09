# One completed CI attempt per explicit workflow event. Job roots, cancelled
# attempts and workflows that never start are not part of these objectives.
locals {
  ci_observed_population = <<-EOT
    AND(
      EQUALS($ci.signal, "workflow"),
      OR(EQUALS($ci.workflow.result, "success"), EQUALS($ci.workflow.result, "failure"), EQUALS($ci.workflow.result, "timed_out")),
      EXISTS($ci.workflow.elapsed_ms),
      $ci.workflow.elapsed_ms >= 0
    )
  EOT
  ci_observed_objectives = {
    success = {
      name        = "CI Success (observed)"
      target      = 99
      description = "Completed CI attempts with a successful conclusion."
      condition   = "EQUALS($ci.workflow.result, \"success\")"
    }
    speed = {
      name        = "CI Speed (observed)"
      target      = 95
      description = "Completed CI attempts within ten minutes, regardless of verdict."
      condition   = "$ci.workflow.elapsed_ms <= 600000"
    }
  }
}

resource "honeycombio_derived_column" "ci_observed" {
  for_each    = local.ci_observed_objectives
  dataset     = local.datasets["gha-builds"].name
  alias       = "sli.ci.observed.${each.key}.v1"
  description = each.value.description
  expression  = "IF(${trimspace(local.ci_observed_population)}, ${each.value.condition}, null)"
}

resource "honeycombio_slo" "ci_observed" {
  for_each          = local.ci_observed_objectives
  name              = each.value.name
  description       = "${each.value.description} Only emitted attempts; no events is not evidence of health."
  datasets          = [local.datasets["gha-builds"].name]
  sli               = honeycombio_derived_column.ci_observed[each.key].alias
  target_percentage = each.value.target
  time_period       = 28
  tags              = { area = "ci", dataset = "gha-builds" }
}

variable "ci_slack_burn_alerts_enabled" {
  description = "Enable after the Honeycomb Slack integration and channel access are verified."
  type        = bool
  default     = false
}

resource "honeycombio_slack_recipient" "ci_alerts" {
  count   = var.ci_slack_burn_alerts_enabled ? 1 : 0
  channel = "C0CKC6H6AC8"
}

resource "honeycombio_burn_alert" "ci_observed" {
  for_each           = var.ci_slack_burn_alerts_enabled ? honeycombio_slo.ci_observed : {}
  slo_id             = each.value.id
  alert_type         = "exhaustion_time"
  exhaustion_minutes = 480
  description        = "Observed CI budget projected to exhaust in eight hours. Inspect CI job diagnostics and source runs."

  recipient {
    id = honeycombio_slack_recipient.ci_alerts[0].id
  }
}
