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
