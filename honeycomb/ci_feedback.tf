# Configure reporting only after verifying reconciled GitHub events in an
# existing dataset. Free/report-only mode never creates an SLO or alerts.
# Default settings add no Honeycomb resources. Removing an applied opt-in
# deletes the corresponding managed Honeycomb object.
variable "ci_feedback" {
  description = "Activation gates for the CI feedback report, native SLO, and notifications."
  type = object({
    report                         = optional(bool, false)
    dataset                        = optional(string, "gha-ci-pr-feedback")
    scope                          = optional(string, "pilot-v1")
    hard_deadline_seconds          = optional(number, 0)
    latency_threshold_seconds      = optional(number, 0)
    ingestion_verified             = optional(bool, false)
    coverage_verified              = optional(bool, false)
    native_slo                     = optional(bool, false)
    native_availability_slo        = optional(bool, false)
    slo_entitlement                = optional(bool, false)
    slo_target_percentage          = optional(number, 0)
    availability_target_percentage = optional(number, 0)
    slo_period_days                = optional(number, 30)
    blocker_alert                  = optional(bool, false)
    blockers_verified              = optional(bool, false)
    trigger_entitlement            = optional(bool, false)
    trigger_frequency              = optional(number, 900)
    trigger_window_seconds         = optional(number, 2700)
    burn_alert                     = optional(bool, false)
    burn_policy_verified           = optional(bool, false)
    recipient_id                   = optional(string, "")
  })
  default  = {}
  nullable = false

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9_.-]{0,127}$", var.ci_feedback.dataset)) && can(regex("^[a-z0-9][a-z0-9_.-]{0,127}$", var.ci_feedback.scope))
    error_message = "Use a valid existing dataset slug and a versioned policy scope."
  }

  validation {
    condition = !var.ci_feedback.report || (
      var.ci_feedback.ingestion_verified &&
      var.ci_feedback.hard_deadline_seconds >= 1 && var.ci_feedback.hard_deadline_seconds <= 86400 &&
      floor(var.ci_feedback.hard_deadline_seconds) == var.ci_feedback.hard_deadline_seconds &&
      var.ci_feedback.trigger_window_seconds >= 60 && var.ci_feedback.trigger_window_seconds <= 86400 &&
      var.ci_feedback.trigger_window_seconds % 60 == 0
    )
    error_message = "Reporting requires observed ingestion, an integer deadline from 1 to 86400 seconds, and a current-blocker lookback of 1–1440 whole minutes."
  }

  validation {
    condition = var.ci_feedback.latency_threshold_seconds == 0 || (
      var.ci_feedback.latency_threshold_seconds >= 1 &&
      var.ci_feedback.latency_threshold_seconds < var.ci_feedback.hard_deadline_seconds &&
      floor(var.ci_feedback.latency_threshold_seconds) == var.ci_feedback.latency_threshold_seconds
    )
    error_message = "Omit the optional latency threshold (0), or use a whole number of seconds strictly below the hard deadline."
  }

  validation {
    condition = !(var.ci_feedback.native_slo || var.ci_feedback.native_availability_slo) || (
      var.ci_feedback.report && var.ci_feedback.coverage_verified && var.ci_feedback.slo_entitlement &&
      var.ci_feedback.slo_period_days >= 7 && var.ci_feedback.slo_period_days <= 90 &&
      floor(var.ci_feedback.slo_period_days) == var.ci_feedback.slo_period_days
    )
    error_message = "Native SLOs require reporting, verified coverage, entitlement, and an integer 7–90 day period."
  }

  validation {
    condition = !var.ci_feedback.native_slo || (
      var.ci_feedback.latency_threshold_seconds > 0 &&
      var.ci_feedback.slo_target_percentage > 0 && var.ci_feedback.slo_target_percentage <= 99.9999 &&
      abs(var.ci_feedback.slo_target_percentage * 10000 - floor(var.ci_feedback.slo_target_percentage * 10000 + 0.5)) < 0.000001
    )
    error_message = "The latency SLO requires a shorter latency threshold and target (0, 99.9999] with at most four decimal places."
  }

  validation {
    condition = !var.ci_feedback.native_availability_slo || (
      var.ci_feedback.availability_target_percentage > 0 && var.ci_feedback.availability_target_percentage <= 99.9999 &&
      abs(var.ci_feedback.availability_target_percentage * 10000 - floor(var.ci_feedback.availability_target_percentage * 10000 + 0.5)) < 0.000001
    )
    error_message = "The availability SLO requires its own target (0, 99.9999] with at most four decimal places."
  }

  validation {
    condition = !(var.ci_feedback.blocker_alert || var.ci_feedback.burn_alert) || (
      var.ci_feedback.report && var.ci_feedback.coverage_verified && length(trimspace(var.ci_feedback.recipient_id)) > 0
    )
    error_message = "Alerts require verified coverage and an approved existing Honeycomb recipient ID."
  }

  validation {
    condition = !var.ci_feedback.blocker_alert || (
      var.ci_feedback.blockers_verified && var.ci_feedback.trigger_entitlement &&
      var.ci_feedback.trigger_frequency >= 60 && var.ci_feedback.trigger_frequency <= 86400 &&
      var.ci_feedback.trigger_frequency % 60 == 0 &&
      var.ci_feedback.trigger_window_seconds >= var.ci_feedback.trigger_frequency &&
      var.ci_feedback.trigger_window_seconds <= var.ci_feedback.trigger_frequency * 4 &&
      var.ci_feedback.trigger_window_seconds <= 86400 && var.ci_feedback.trigger_window_seconds % 60 == 0
    )
    error_message = "Blocker alerts require verified fresh blocker snapshots and Trigger entitlement/quota. Use whole-minute evaluation and a lookback of one to four evaluations, at most one day."
  }

  validation {
    condition     = !var.ci_feedback.burn_alert || (var.ci_feedback.native_slo && var.ci_feedback.burn_policy_verified)
    error_message = "The latency burn alert requires a native latency SLO and verification of error-budget math, volume, notification routing, and burn-alert entitlement."
  }
}

locals {
  ci_feedback_policy             = var.ci_feedback
  ci_feedback_latency            = local.ci_feedback_policy.latency_threshold_seconds > 0
  ci_feedback_availability_alias = "sli.ci.pr.feedback_available.${local.ci_feedback_policy.scope}"
  ci_feedback_latency_alias      = "sli.ci.pr.feedback_timely.${local.ci_feedback_policy.scope}"

  # Version the cohort and deadline together; a new policy must not silently
  # reinterpret historical data. ci.revision.key uniquely identifies a
  # revision occurrence (repo, PR, occurrence), even when a SHA is revisited.
  ci_feedback_scope_filter = { column = "ci.policy.scope", op = "=", value = local.ci_feedback_policy.scope }
  ci_feedback_verdict_filter = [
    local.ci_feedback_scope_filter,
    { column = "event.kind", op = "=", value = "ci.pr.feedback" },
  ]
  ci_feedback_coverage_filter = [
    local.ci_feedback_scope_filter,
    { column = "event.kind", op = "=", value = "ci.pr.coverage" },
  ]
  ci_feedback_blocker_filter = [
    local.ci_feedback_scope_filter,
    { column = "event.kind", op = "=", value = "ci.pr.blocker" },
    { column = "ci.blocker.active", op = "=", value = true },
  ]

  # decisive is not synonymous with passing: a correctly bound failing
  # required check is useful feedback. blocked means independently verified
  # missed deadline even if infrastructure cause is unknown, never missing
  # telemetry. The exporter alone determines maturity and eligibility, and
  # must emit one immutable verdict per occurrence. Native SLO events are not
  # deduplicated by Honeycomb. Other kinds/versions and unknowns return null.
  ci_feedback_expression = trimspace(<<-EOT
    IF(
      AND(
        $event.kind = "ci.pr.feedback",
        $ci.policy.scope = ${jsonencode(local.ci_feedback_policy.scope)},
        $ci.feedback.hard_deadline_seconds = ${local.ci_feedback_policy.hard_deadline_seconds}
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
          $ci.feedback.elapsed_ms <= %d,
          null
        )
      ),
      null
    )
  EOT
  )
}

resource "honeycombio_derived_column" "ci_feedback_timely" {
  count       = local.ci_feedback_policy.report && local.ci_feedback_latency ? 1 : 0
  dataset     = local.ci_feedback_policy.dataset
  alias       = local.ci_feedback_latency_alias
  expression  = format(local.ci_feedback_expression, local.ci_feedback_policy.latency_threshold_seconds * 1000)
  description = "True for verified decisive feedback within the shorter latency threshold; false for slow feedback or a missed deadline; null outside the eligible sample."

  lifecycle {
    create_before_destroy = true
  }
}

resource "honeycombio_derived_column" "ci_feedback_available" {
  count       = local.ci_feedback_policy.report ? 1 : 0
  dataset     = local.ci_feedback_policy.dataset
  alias       = local.ci_feedback_availability_alias
  expression  = format(local.ci_feedback_expression, local.ci_feedback_policy.hard_deadline_seconds * 1000)
  description = "True for verified decisive feedback by the hard deadline; false for a verified missed deadline; null outside the eligible sample."

  lifecycle {
    create_before_destroy = true
  }
}

resource "honeycombio_slo" "ci_feedback" {
  count             = local.ci_feedback_policy.native_slo ? 1 : 0
  name              = "CI Speed (${local.ci_feedback_policy.scope})"
  description       = "A trustworthy verdict within ${local.ci_feedback_policy.latency_threshold_seconds} seconds is good. Check independent telemetry coverage before trusting this budget."
  datasets          = [local.ci_feedback_policy.dataset]
  sli               = honeycombio_derived_column.ci_feedback_timely[0].alias
  target_percentage = local.ci_feedback_policy.slo_target_percentage
  time_period       = local.ci_feedback_policy.slo_period_days
  tags              = { area = "ci" }
}

resource "honeycombio_slo" "ci_feedback_availability" {
  count             = local.ci_feedback_policy.native_availability_slo ? 1 : 0
  name              = "CI Availability (${local.ci_feedback_policy.scope})"
  description       = "A trustworthy verdict by the ${local.ci_feedback_policy.hard_deadline_seconds}-second hard deadline is good even if the checks fail. Check independent telemetry coverage before trusting this budget."
  datasets          = [local.ci_feedback_policy.dataset]
  sli               = honeycombio_derived_column.ci_feedback_available[0].alias
  target_percentage = local.ci_feedback_policy.availability_target_percentage
  time_period       = local.ci_feedback_policy.slo_period_days
  tags              = { area = "ci" }
}

# The reporter establishes fresh activity and complete reconciliation before
# emitting a blocker snapshot. A known bad historical verdict is not evidence
# that its PR is blocked now. Repeated scans of one head count once in a window.
resource "honeycombio_trigger" "ci_feedback_active_blocker" {
  count       = local.ci_feedback_policy.blocker_alert ? 1 : 0
  name        = "CI PR feedback: verified active overdue heads"
  description = "One or more PR revision occurrences were still blocked when reconciled. Verify current GitHub status and coverage; silence alone is not recovery."
  dataset     = local.ci_feedback_policy.dataset
  frequency   = local.ci_feedback_policy.trigger_frequency
  alert_type  = "on_change"
  query_json = jsonencode({
    calculations = [{ op = "COUNT_DISTINCT", column = "ci.revision.key" }]
    filters      = local.ci_feedback_blocker_filter
    time_range   = local.ci_feedback_policy.trigger_window_seconds
  })
  tags = { area = "ci" }

  threshold {
    op    = ">"
    value = 0
  }

  recipient {
    id = local.ci_feedback_policy.recipient_id
  }
}

# Off until a replay demonstrates useful detection for this cohort and the
# receiver is tested. Exhaustion projections are noisy at low volume.
resource "honeycombio_burn_alert" "ci_feedback" {
  count              = local.ci_feedback_policy.burn_alert ? 1 : 0
  slo_id             = honeycombio_slo.ci_feedback[0].id
  alert_type         = "exhaustion_time"
  exhaustion_minutes = 480
  description        = "PR feedback budget projected to exhaust within eight hours. Verify reconciliation coverage and inspect current blockers before escalating."

  recipient {
    id = local.ci_feedback_policy.recipient_id
  }
}
# The report is the free-tier path. Explicit counts, including zero or no
# rows, are more actionable than a percentage by itself.
locals {
  ci_feedback_report_panels = {
    coverage = {
      y           = 5
      name        = "1. GitHub reconciliation coverage"
      description = "One GitHub comparison window by repository; compare rows rather than summing across windows. Missing windows are unknown, not zero expected revisions."
      query = {
        calculations = [
          { op = "SUM", column = "ci.coverage.expected" },
          { op = "SUM", column = "ci.coverage.observed" },
        ]
        filters    = local.ci_feedback_coverage_filter
        breakdowns = ["ci.repository", "ci.coverage.window_end", "ci.coverage.complete"]
        orders     = [{ column = "ci.coverage.window_end", order = "descending" }]
        time_range = 604800
        limit      = 100
      }
    }
    verdict = {
      y           = 11
      name        = "2. PR feedback availability: verdict by hard deadline"
      description = "True = available by the hard deadline; false = missed it; null is outside the budget. Compare raw and distinct counts for duplicate-ingestion indications (distinct counts may be approximate)."
      query = {
        calculations = [{ op = "COUNT" }, { op = "COUNT_DISTINCT", column = "ci.event.id" }]
        filters      = local.ci_feedback_verdict_filter
        breakdowns   = ["ci.repository", local.ci_feedback_availability_alias, "ci.feedback.state"]
        orders       = [{ op = "COUNT", order = "descending" }]
        time_range   = 604800
        limit        = 100
      }
    }
    latency = {
      y           = 17
      name        = "3. PR feedback speed: verdict by shorter threshold"
      description = "A verdict can be available but slow. A missed hard deadline is also bad for speed; null is outside the budget. The speed threshold is ${local.ci_feedback_policy.latency_threshold_seconds} seconds."
      query = {
        calculations = [{ op = "COUNT" }]
        filters      = local.ci_feedback_verdict_filter
        breakdowns   = ["ci.repository", local.ci_feedback_latency_alias, "ci.feedback.state"]
        orders       = [{ op = "COUNT", order = "descending" }]
        time_range   = 604800
        limit        = 100
      }
    }
    blockers = {
      y           = local.ci_feedback_latency ? 23 : 17
      name        = "${local.ci_feedback_latency ? 4 : 3}. Recent evidence of active overdue heads"
      description = "Only snapshots verified as active and overdue when observed. Confirm the current PR status in GitHub; no recent events alone is not recovery."
      query = {
        calculations = [{ op = "COUNT_DISTINCT", column = "ci.revision.key" }]
        filters      = local.ci_feedback_blocker_filter
        breakdowns   = ["ci.repository", "ci.pr.number"]
        time_range   = local.ci_feedback_policy.trigger_window_seconds
        limit        = 100
      }
    }
  }
}

resource "honeycombio_query" "ci_feedback_report" {
  for_each   = { for key, panel in local.ci_feedback_report_panels : key => panel if local.ci_feedback_policy.report && (key != "latency" || local.ci_feedback_latency) }
  dataset    = local.ci_feedback_policy.dataset
  query_json = jsonencode(each.value.query)

  depends_on = [honeycombio_derived_column.ci_feedback_available, honeycombio_derived_column.ci_feedback_timely]
}

resource "honeycombio_query_annotation" "ci_feedback_report" {
  for_each    = honeycombio_query.ci_feedback_report
  dataset     = local.ci_feedback_policy.dataset
  query_id    = each.value.id
  name        = local.ci_feedback_report_panels[each.key].name
  description = local.ci_feedback_report_panels[each.key].description
}

resource "honeycombio_flexible_board" "ci_feedback_report" {
  count = local.ci_feedback_policy.report ? 1 : 0
  name  = "PR Analytics (${local.ci_feedback_policy.scope})"
  tags  = { area = "ci" }

  # Alphabetical key ordering matches the board provider; coordinates dictate
  # investigative order. Defining the SLO or either notification is optional.
  dynamic "panel" {
    for_each = honeycombio_query.ci_feedback_report
    content {
      type = "query"
      position {
        x_coordinate = 0
        y_coordinate = local.ci_feedback_report_panels[panel.key].y
        width        = 12
        height       = 6
      }
      query_panel {
        query_id            = honeycombio_query.ci_feedback_report[panel.key].id
        query_annotation_id = honeycombio_query_annotation.ci_feedback_report[panel.key].id
        query_style         = "table"
      }
    }
  }

  panel {
    type = "text"
    position {
      x_coordinate = 0
      y_coordinate = 0
      width        = 12
      height       = 5
    }
    text_panel {
      content = trimspace(<<-EOT
        ## PR feedback: start with coverage
        A trustworthy PR verdict by the ${local.ci_feedback_policy.hard_deadline_seconds}-second hard deadline counts as available, even if a required check correctly fails. ${local.ci_feedback_latency ? "Feedback can be available yet miss the shorter ${local.ci_feedback_policy.latency_threshold_seconds}-second speed target." : "No shorter speed threshold is configured."} The unit is one eligible revision occurrence, not an attempt or job.
        First compare independent GitHub expected counts and reconciled counts. An incomplete or missing window invalidates conclusions about overall reliability. A complete zero-work window is different from no data.
        Read verdict counts from the last seven days. Unknown and superseded work is not counted as success. Confirm current blockers in GitHub. These panels cover PR feedback, not deployment or pipeline root cause.
      EOT
      )
    }
  }
}

# Keep the stable dataset slug known at plan time during metadata updates.
# The PR result producer is versioned independently from these readers.
locals {
  pr_analytics_dataset    = "pr-analytics"
  pr_analytics_event_kind = "pr.analytics.ci_result"
  pr_analytics_scope      = "jae-labs-v1"
}

resource "honeycombio_dataset" "pr_analytics" {
  name             = local.pr_analytics_dataset
  description      = "Canonical PR Analytics dataset for JAE Labs. Verify collector delivery and GitHub coverage before interpreting SLO results."
  delete_protected = true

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

resource "honeycombio_derived_column" "pr_analytics" {
  depends_on = [honeycombio_column.pr_analytics_result]

  for_each    = local.ci_feedback_preview_objectives
  dataset     = local.pr_analytics_dataset
  alias       = "sli.pr.analytics.${each.key}.v1"
  description = "True for a trustworthy CI result within ${each.value.deadline_seconds} seconds, false for a verified miss, null for ineligible events."

  expression = trimspace(<<-EOT
    IF(
      AND(
        $event.kind = ${jsonencode(local.pr_analytics_event_kind)},
        OR(NOT(EXISTS($ci.feedback.validation_sample)), EQUALS($ci.feedback.validation_sample, false)),
        $ci.policy.scope = ${jsonencode(local.pr_analytics_scope)},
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

  lifecycle {
    prevent_destroy = true
  }
}

resource "honeycombio_slo" "pr_analytics" {
  for_each          = local.ci_feedback_preview_objectives
  name              = each.key == "availability" ? "CI Availability (PR Analytics)" : "CI Speed (PR Analytics)"
  description       = "Eligible JAE Labs PR revisions with a trustworthy CI result within ${each.value.deadline_seconds} seconds. No events is not a healthy error budget; verify collector delivery and GitHub coverage."
  datasets          = [local.pr_analytics_dataset]
  sli               = honeycombio_derived_column.pr_analytics[each.key].alias
  target_percentage = each.value.target
  time_period       = 28
  tags              = { area = "ci", dataset = "pr-analytics" }

  lifecycle {
    prevent_destroy = true
  }
}

resource "honeycombio_flexible_board" "pr_analytics" {
  name        = "PR Analytics"
  description = "PR-level CI objectives on the pr-analytics dataset. Use CI job diagnostics to investigate runner and job behavior."

  panel {
    type = "text"
    text_panel {
      content = "A passing or correctly failing result counts as feedback. Missed deadlines and verified infrastructure blockers count as misses. No Events means there are no eligible results to measure; check collector delivery and GitHub coverage before drawing conclusions."
    }
  }

  dynamic "panel" {
    for_each = honeycombio_slo.pr_analytics
    content {
      type = "slo"
      slo_panel {
        slo_id = panel.value.id
      }
    }
  }
}
