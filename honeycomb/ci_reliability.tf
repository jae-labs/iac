moved {
  from = honeycombio_flexible_board.pr_analytics
  to   = honeycombio_flexible_board.ci_reliability
}

# These panels describe emitted workflow attempts, not all expected runs.
data "honeycombio_query_specification" "ci_workflow_outcomes" {
  calculation {
    op = "COUNT"
  }

  filter {
    column = "ci.signal"
    op     = "="
    value  = "workflow"
  }

  breakdowns  = ["ci.workflow.result"]
  time_range  = local.board_time_range
  granularity = 43200
}

data "honeycombio_query_specification" "ci_workflow_duration" {
  calculated_field {
    name       = "workflow_seconds"
    expression = "DIV($ci.workflow.elapsed_ms, 1000)"
  }

  calculation {
    op     = "HEATMAP"
    column = "workflow_seconds"
  }

  filter {
    column = "ci.signal"
    op     = "="
    value  = "workflow"
  }

  filter {
    column = "ci.workflow.result"
    op     = "in"
    value  = "success,failure,timed_out"
  }

  filter {
    column = "ci.workflow.elapsed_ms"
    op     = ">="
    value  = "0"
  }

  time_range  = local.board_time_range
  granularity = 43200
}

data "honeycombio_query_specification" "ci_eligible_count" {
  calculation {
    op = "COUNT"
  }

  filter {
    column = "sli.ci.observed.success.v1"
    op     = "exists"
  }

  time_range = 2419200 # SLO rolling window: 28 days
}

data "honeycombio_query_specification" "ci_slow_workflows" {
  calculation {
    op = "COUNT"
  }

  calculation {
    op     = "MAX"
    column = "ci.workflow.elapsed_ms"
  }

  filter {
    column = "sli.ci.observed.speed.v1"
    op     = "="
    value  = "false"
  }

  breakdowns = ["github.repository", "ci.workflow.name", "ci.workflow.result", "ci.workflow.run_id", "ci.workflow.attempt"]

  order {
    op     = "MAX"
    column = "ci.workflow.elapsed_ms"
    order  = "descending"
  }

  limit      = 100
  time_range = local.board_time_range
}

data "honeycombio_query_specification" "ci_workflow_failures" {
  calculation {
    op = "COUNT"
  }

  filter {
    column = "ci.signal"
    op     = "="
    value  = "workflow"
  }

  filter {
    column = "ci.workflow.result"
    op     = "in"
    value  = "failure,timed_out"
  }

  breakdowns = ["github.repository", "ci.workflow.name"]
  order {
    op    = "COUNT"
    order = "descending"
  }
  limit      = 25
  time_range = local.board_time_range
}

data "honeycombio_query_specification" "ci_workflow_volume" {
  calculation {
    op = "COUNT"
  }

  filter {
    column = "ci.signal"
    op     = "="
    value  = "workflow"
  }

  time_range  = local.board_time_range
  granularity = 43200
}

data "honeycombio_query_specification" "ci_runner_start_wait" {
  calculated_field {
    name       = "created_to_start_seconds"
    expression = "DIV($ci.job.created_to_started_ms, 1000)"
  }

  calculation {
    op = "COUNT"
  }
  calculation {
    op     = "P50"
    column = "created_to_start_seconds"
  }
  calculation {
    op     = "P95"
    column = "created_to_start_seconds"
  }

  filter {
    column = "ci.signal"
    op     = "="
    value  = "job"
  }
  filter {
    column = "ci.job.created_to_started_ms"
    op     = "exists"
  }
  breakdowns = ["runner.os", "github.repository", "github.job"]
  limit      = 100
  time_range = 2419200
}

data "honeycombio_query_specification" "ci_macos_duration" {
  calculated_field {
    name       = "job_seconds"
    expression = "DIV($duration_ms, 1000)"
  }

  calculation {
    op     = "HEATMAP"
    column = "job_seconds"
  }
  filter {
    column = "trace.parent_id"
    op     = "does-not-exist"
  }
  filter {
    column = "runner.os"
    op     = "="
    value  = "macOS"
  }
  filter {
    column = "job.status"
    op     = "exists"
  }
  time_range  = local.board_time_range
  granularity = 43200
}

locals {
  ci_reliability_queries = {
    outcomes = {
      json        = data.honeycombio_query_specification.ci_workflow_outcomes.json
      name        = "Observed workflow outcomes"
      description = "Emitted workflow attempts by result, including cancellations, in 12-hour buckets. Cancellations are excluded from both SLOs. Missing events do not prove health."
      query_style = "combo"
      chart_type  = "stacked"
    }
    duration = {
      json        = data.honeycombio_query_specification.ci_workflow_duration.json
      name        = "Observed workflow duration distribution (seconds)"
      description = "Heatmap of emitted successful, failed and timed-out workflow attempts with valid elapsed time, the same population as the SLOs. Sparse buckets may be misleading."
      query_style = "graph"
      chart_type  = "default"
    }
    eligible_count = {
      json        = data.honeycombio_query_specification.ci_eligible_count.json
      name        = "SLO-eligible observed attempts (28 days)"
      description = "Count of events populated by the success SLI. Excludes cancelled and missing attempts; compare with GitHub Actions for coverage."
      query_style = "graph"
      chart_type  = "stat"
    }
    slow_workflows = {
      json        = data.honeycombio_query_specification.ci_slow_workflows.json
      name        = "Observed attempts over ten minutes"
      description = "SLO-eligible attempts exceeding ten minutes, sorted by elapsed milliseconds. Run ID and attempt identify the source run."
      query_style = "table"
      chart_type  = "default"
    }
    failures = {
      json        = data.honeycombio_query_specification.ci_workflow_failures.json
      name        = "Failed or timed-out workflows by repository"
      description = "Observed counts, not infrastructure-failure rates. Compare with total attempts before interpreting differences."
      query_style = "combo"
      chart_type  = "cbar"
    }
    volume = {
      json        = data.honeycombio_query_specification.ci_workflow_volume.json
      name        = "Observed workflow attempts over time"
      description = "Emitted workflow events in 12-hour buckets. A quiet period can reflect either low activity or missing telemetry."
      query_style = "graph"
      chart_type  = "line"
    }
    runner_start_wait = {
      json        = data.honeycombio_query_specification.ci_runner_start_wait.json
      name        = "Job creation to start by runner OS (seconds)"
      description = "Observed creation-to-start interval with count and P50/P95 by OS, repository and job. A waiting-time proxy, not confirmed runner queue time. Missing values and missing jobs are excluded."
      query_style = "table"
      chart_type  = "default"
    }
    macos_duration = {
      json        = data.honeycombio_query_specification.ci_macos_duration.json
      name        = "macOS job execution duration (seconds)"
      description = "Emitted macOS job durations, not queue or end-to-end feedback time. OS is inferred from runner labels; sparse buckets can mislead."
      query_style = "graph"
      chart_type  = "default"
    }
  }
}

resource "honeycombio_query" "ci_reliability" {
  for_each = local.ci_reliability_queries

  dataset    = local.board_dataset
  query_json = each.value.json

  depends_on = [honeycombio_dataset.datasets]
}

resource "honeycombio_query_annotation" "ci_reliability" {
  for_each = local.ci_reliability_queries

  dataset     = local.board_dataset
  query_id    = honeycombio_query.ci_reliability[each.key].id
  name        = each.value.name
  description = each.value.description
}

resource "honeycombio_flexible_board" "ci_reliability" {
  name        = "CI Reliability"
  description = "Observed CI objectives on gha-builds. Use CI job diagnostics to investigate runner and job behavior."

  panel {
    type = "text"
    text_panel {
      content = "One emitted completed CI attempt is one observation. Cancelled attempts are diagnostic only; CI that never starts is excluded. No Events is not evidence of health. Inspect source runs and CI job diagnostics."
    }
  }

  dynamic "panel" {
    for_each = honeycombio_slo.ci_observed
    content {
      type = "slo"
      slo_panel {
        slo_id = panel.value.id
      }
    }
  }

  dynamic "panel" {
    for_each = local.ci_reliability_queries
    content {
      type = "query"
      query_panel {
        query_id            = honeycombio_query.ci_reliability[panel.key].id
        query_annotation_id = honeycombio_query_annotation.ci_reliability[panel.key].id
        query_style         = panel.value.query_style

        visualization_settings {
          chart {
            chart_index = 0
            chart_type  = panel.value.chart_type
          }
        }
      }
    }
  }
}
