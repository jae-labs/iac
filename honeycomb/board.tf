locals {
  board_dataset = local.datasets["gha-builds"].name

  # Every board query is scoped to root spans (one per GitHub Actions job run)
  # over the last 7 days.
  board_time_range = 604800 # 7 days in seconds
}

# -----------------------------------------------------------------------------
# Query specifications
# -----------------------------------------------------------------------------

# Job Runs (stat)
data "honeycombio_query_specification" "job_runs" {
  calculation {
    op = "COUNT"
  }

  filter {
    column = "trace.parent_id"
    op     = "does-not-exist"
  }

  filter {
    column = "job.status"
    op     = "exists"
  }

  time_range  = local.board_time_range
  granularity = 7200
}

# Job Success Rate (%) (stat)
data "honeycombio_query_specification" "job_success_rate" {
  calculation {
    op   = "COUNT"
    name = "total"

    filter {
      column = "trace.parent_id"
      op     = "does-not-exist"
    }

    filter {
      column = "job.status"
      op     = "exists"
    }
  }

  calculation {
    op   = "COUNT"
    name = "succeeded"

    filter {
      column = "trace.parent_id"
      op     = "does-not-exist"
    }

    filter {
      column = "job.status"
      op     = "exists"
    }

    filter {
      column = "job.status"
      op     = "="
      value  = "success"
    }
  }

  formula {
    name       = "success_rate_pct"
    expression = "$succeeded / $total * 100"
  }

  time_range  = local.board_time_range
  granularity = 7200
}

# Failed Jobs on main (stat)
data "honeycombio_query_specification" "failed_jobs_on_main" {
  calculation {
    op = "COUNT"
  }

  filter {
    column = "trace.parent_id"
    op     = "does-not-exist"
  }

  filter {
    column = "job.status"
    op     = "exists"
  }

  filter {
    column = "job.status"
    op     = "in"
    value  = "failure,cancelled"
  }

  filter {
    column = "branch"
    op     = "in"
    value  = "refs/heads/main,refs/heads/master"
  }

  time_range  = local.board_time_range
  granularity = 7200
}

# CI Minutes (stat)
data "honeycombio_query_specification" "ci_minutes" {
  calculated_field {
    name       = "duration_min"
    expression = "DIV($duration_ms, 60000)"
  }

  calculation {
    op     = "SUM"
    column = "duration_min"
  }

  filter {
    column = "trace.parent_id"
    op     = "does-not-exist"
  }

  filter {
    column = "job.status"
    op     = "exists"
  }

  time_range  = local.board_time_range
  granularity = 7200
}

# Job Success Rate Over Time (%)
data "honeycombio_query_specification" "job_success_rate_over_time" {
  calculation {
    op   = "COUNT"
    name = "total"

    filter {
      column = "trace.parent_id"
      op     = "does-not-exist"
    }

    filter {
      column = "job.status"
      op     = "exists"
    }
  }

  calculation {
    op   = "COUNT"
    name = "succeeded"

    filter {
      column = "trace.parent_id"
      op     = "does-not-exist"
    }

    filter {
      column = "job.status"
      op     = "exists"
    }

    filter {
      column = "job.status"
      op     = "="
      value  = "success"
    }
  }

  formula {
    name       = "success_rate_pct"
    expression = "$succeeded / $total * 100"
  }

  time_range  = local.board_time_range
  granularity = 43200
}

# Job Runs by Repository
data "honeycombio_query_specification" "job_runs_by_repository" {
  calculation {
    op = "COUNT"
  }

  filter {
    column = "trace.parent_id"
    op     = "does-not-exist"
  }

  filter {
    column = "job.status"
    op     = "exists"
  }

  breakdowns = ["github.repository"]

  order {
    op    = "COUNT"
    order = "descending"
  }

  time_range  = local.board_time_range
  granularity = 43200
}

# Failed and Cancelled Jobs
data "honeycombio_query_specification" "failed_and_cancelled_jobs" {
  calculation {
    op = "COUNT"
  }

  filter {
    column = "trace.parent_id"
    op     = "does-not-exist"
  }

  filter {
    column = "job.status"
    op     = "exists"
  }

  filter {
    column = "job.status"
    op     = "in"
    value  = "failure,cancelled"
  }

  breakdowns = ["github.repository", "github.workflow", "github.job", "branch", "job.status"]

  order {
    op    = "COUNT"
    order = "descending"
  }

  limit       = 50
  time_range  = local.board_time_range
  granularity = 7200
}

# P95 Job Duration by Workflow (s)
data "honeycombio_query_specification" "p95_duration_by_workflow" {
  calculated_field {
    name       = "duration_s"
    expression = "DIV($duration_ms, 1000)"
  }

  calculation {
    op     = "P95"
    column = "duration_s"
  }

  filter {
    column = "trace.parent_id"
    op     = "does-not-exist"
  }

  filter {
    column = "job.status"
    op     = "exists"
  }

  breakdowns = ["github.repository", "github.workflow"]

  order {
    op     = "P95"
    column = "duration_s"
    order  = "descending"
  }

  limit       = 50
  time_range  = local.board_time_range
  granularity = 43200
}

# CI Minutes by Repository and Runner OS
data "honeycombio_query_specification" "ci_minutes_by_repository_os" {
  calculated_field {
    name       = "duration_min"
    expression = "DIV($duration_ms, 60000)"
  }

  calculation {
    op     = "SUM"
    column = "duration_min"
  }

  filter {
    column = "trace.parent_id"
    op     = "does-not-exist"
  }

  filter {
    column = "job.status"
    op     = "exists"
  }

  breakdowns = ["github.repository", "runner.os"]

  order {
    op     = "SUM"
    column = "duration_min"
    order  = "descending"
  }

  time_range  = local.board_time_range
  granularity = 43200
}

# Pipeline Scorecard
# Written as literal JSON: it orders and filters (having) on formula results,
# which honeycombio_query_specification cannot express.
locals {
  job_root_filters = [
    { column = "trace.parent_id", op = "does-not-exist" },
    { column = "job.status", op = "exists" },
  ]

  pipeline_scorecard_query = jsonencode({
    calculated_fields = [
      { name = "duration_s", expression = "DIV($duration_ms, 1000)" },
      { name = "duration_min", expression = "DIV($duration_ms, 60000)" },
    ]
    filters    = local.job_root_filters
    breakdowns = ["github.repository", "github.workflow", "github.job"]
    calculations = [
      { op = "COUNT", name = "total" },
      {
        op   = "COUNT"
        name = "succeeded"
        filters = [
          { column = "job.status", op = "=", value = "success" },
        ]
      },
      { op = "P50", column = "duration_s", name = "p50" },
      { op = "P95", column = "duration_s", name = "p95" },
      { op = "SUM", column = "duration_min", name = "minutes" },
    ]
    formulas = [
      { name = "runs", expression = "$total" },
      { name = "success_pct", expression = "$succeeded / $total * 100" },
      { name = "p50_s", expression = "$p50" },
      { name = "p95_s", expression = "$p95" },
      { name = "ci_minutes", expression = "$minutes" },
    ]
    orders = [
      { column = "success_pct" },
      { column = "runs", order = "descending" },
    ]
    havings     = [{ column = "runs", op = ">", value = 0 }]
    limit       = 100
    time_range  = local.board_time_range
    granularity = 7200
  })
}

# -----------------------------------------------------------------------------
# Queries & annotations
# -----------------------------------------------------------------------------

locals {
  board_queries = {
    job_runs = {
      json        = data.honeycombio_query_specification.job_runs.json
      name        = "Job Runs"
      description = "Count of job roots with a known status, including legacy job events."
    }
    job_success_rate = {
      json        = data.honeycombio_query_specification.job_success_rate.json
      name        = "Job Success Rate (%)"
      description = "Share of job runs with job.status = success. Failed and cancelled jobs count as unsuccessful."
    }
    failed_jobs_on_main = {
      json        = data.honeycombio_query_specification.failed_jobs_on_main.json
      name        = "Failed Jobs on main"
      description = "Failed or cancelled job runs on refs/heads/main or refs/heads/master."
    }
    ci_minutes = {
      json        = data.honeycombio_query_specification.ci_minutes.json
      name        = "CI Minutes"
      description = "Total job wall-clock time in minutes."
    }
    job_success_rate_over_time = {
      json        = data.honeycombio_query_specification.job_success_rate_over_time.json
      name        = "Job Success Rate Over Time (%)"
      description = "Share of job runs that succeeded, in 12-hour buckets."
    }
    job_runs_by_repository = {
      json        = data.honeycombio_query_specification.job_runs_by_repository.json
      name        = "Job Runs by Repository"
      description = "Job runs in 12-hour buckets, stacked by repository. The table is the legend."
    }
    failed_and_cancelled_jobs = {
      json        = data.honeycombio_query_specification.failed_and_cancelled_jobs.json
      name        = "Failed and Cancelled Jobs"
      description = "Job runs where job.status is failure or cancelled, over time and by repository, workflow, job, branch, and status."
    }
    pipeline_scorecard = {
      json        = local.pipeline_scorecard_query
      name        = "Pipeline Scorecard"
      description = "Per repository, workflow, and job: runs, success rate, P50 and P95 duration in seconds, and CI minutes. Sorted by lowest success rate first."
    }
    p95_duration_by_workflow = {
      json        = data.honeycombio_query_specification.p95_duration_by_workflow.json
      name        = "P95 Job Duration by Workflow (s)"
      description = "P95 job duration in seconds per repository and workflow, in 12-hour buckets."
    }
    ci_minutes_by_repository_os = {
      json        = data.honeycombio_query_specification.ci_minutes_by_repository_os.json
      name        = "CI Minutes by Repository and Runner OS"
      description = "Job wall-clock minutes in 12-hour buckets, stacked by repository and runner OS."
    }
  }
}

resource "honeycombio_query" "board" {
  for_each = local.board_queries

  dataset    = local.board_dataset
  query_json = each.value.json

  depends_on = [honeycombio_dataset.datasets]
}

resource "honeycombio_query_annotation" "board" {
  for_each = local.board_queries

  dataset     = local.board_dataset
  query_id    = honeycombio_query.board[each.key].id
  name        = each.value.name
  description = each.value.description
}

# -----------------------------------------------------------------------------
# Board
# -----------------------------------------------------------------------------

locals {
  # Layout is a 12-column grid. Panels without a chart render as tables.
  # Order matches the order Honeycomb returns, keeping plans diff-free.
  board_panels = [
    { key = "ci_minutes", x = 9, y = 2, w = 3, h = 4, style = "graph", chart = "stat", hide_markers = true, hide_hovers = true },
    { key = "failed_and_cancelled_jobs", x = 0, y = 14, w = 12, h = 8, style = "combo", chart = "stacked", hide_markers = true, hide_hovers = false },
    { key = "failed_jobs_on_main", x = 6, y = 2, w = 3, h = 4, style = "graph", chart = "stat", hide_markers = true, hide_hovers = true },
    { key = "pipeline_scorecard", x = 0, y = 22, w = 12, h = 7, style = "table", chart = null, hide_markers = false, hide_hovers = false },
    { key = "job_success_rate", x = 3, y = 2, w = 3, h = 4, style = "graph", chart = "stat", hide_markers = true, hide_hovers = true },
    { key = "job_runs", x = 0, y = 2, w = 3, h = 4, style = "graph", chart = "stat", hide_markers = true, hide_hovers = true },
    { key = "job_success_rate_over_time", x = 0, y = 6, w = 6, h = 8, style = "graph", chart = "line", hide_markers = false, hide_hovers = false },
    { key = "job_runs_by_repository", x = 6, y = 6, w = 6, h = 8, style = "combo", chart = "stacked", hide_markers = true, hide_hovers = false },
    { key = "p95_duration_by_workflow", x = 0, y = 29, w = 6, h = 9, style = "combo", chart = "line", hide_markers = false, hide_hovers = false },
    { key = "ci_minutes_by_repository_os", x = 6, y = 29, w = 6, h = 9, style = "combo", chart = "stacked", hide_markers = true, hide_hovers = false },
  ]
}

resource "honeycombio_flexible_board" "buildevents_board" {
  name = "GHA Buildevents"

  tags = {
    area = "ci"
  }

  dynamic "panel" {
    for_each = local.board_panels

    content {
      type = "query"

      position {
        x_coordinate = panel.value.x
        y_coordinate = panel.value.y
        width        = panel.value.w
        height       = panel.value.h
      }

      query_panel {
        query_id            = honeycombio_query.board[panel.value.key].id
        query_annotation_id = honeycombio_query_annotation.board[panel.value.key].id
        query_style         = panel.value.style

        # NOTE: chart thresholds (e.g. "Below 95%") are set in the UI only;
        # provider 0.57 cannot manage them.
        dynamic "visualization_settings" {
          for_each = panel.value.chart == null ? [] : [panel.value]

          content {
            hide_markers = visualization_settings.value.hide_markers
            hide_hovers  = visualization_settings.value.hide_hovers

            chart {
              chart_index = 0
              chart_type  = visualization_settings.value.chart
            }
          }
        }
      }
    }
  }

  panel {
    type = "text"

    position {
      x_coordinate = 0
      y_coordinate = 0
      width        = 12
      height       = 2
    }

    text_panel {
      content = chomp(<<-EOT
        ## CI Builds
        GitHub Actions job telemetry from buildevents for the `jae-labs` repositories. Each root span is one job run, and `duration_ms` is the job's wall-clock time. Success rate counts cancelled jobs as unsuccessful. Use the filters above to scope by repository, workflow, branch, or job status.
      EOT
      )
    }
  }
}

# -----------------------------------------------------------------------------
# Adopt objects created in the Honeycomb UI.
# Safe to delete once applied.
# -----------------------------------------------------------------------------

# Static blocks: CI runs Terraform 1.5, which lacks for_each on import.
import {
  to = honeycombio_query.board["job_runs"]
  id = "gha-builds/tTF5SFrMKP3"
}

import {
  to = honeycombio_query_annotation.board["job_runs"]
  id = "gha-builds/4MKnsbgvML2"
}

import {
  to = honeycombio_query.board["job_success_rate"]
  id = "gha-builds/o7FNgSyQQc8"
}

import {
  to = honeycombio_query_annotation.board["job_success_rate"]
  id = "gha-builds/EjLt1b2MmqM"
}

import {
  to = honeycombio_query.board["failed_jobs_on_main"]
  id = "gha-builds/n6w9VJHKznd"
}

import {
  to = honeycombio_query_annotation.board["failed_jobs_on_main"]
  id = "gha-builds/c43hGekc5p8"
}

import {
  to = honeycombio_query.board["ci_minutes"]
  id = "gha-builds/oXp5yjVJ3v4"
}

import {
  to = honeycombio_query_annotation.board["ci_minutes"]
  id = "gha-builds/i8kLcNBFpDP"
}

import {
  to = honeycombio_query.board["job_success_rate_over_time"]
  id = "gha-builds/DUxf9h2DsWy"
}

import {
  to = honeycombio_query_annotation.board["job_success_rate_over_time"]
  id = "gha-builds/eYqs3PQsPQs"
}

import {
  to = honeycombio_query.board["job_runs_by_repository"]
  id = "gha-builds/ecVmzFxncvS"
}

import {
  to = honeycombio_query_annotation.board["job_runs_by_repository"]
  id = "gha-builds/mRqQpoZ8WFg"
}

import {
  to = honeycombio_query.board["failed_and_cancelled_jobs"]
  id = "gha-builds/fN9MZTPMVp3"
}

import {
  to = honeycombio_query_annotation.board["failed_and_cancelled_jobs"]
  id = "gha-builds/82KMsbJXSCB"
}

import {
  to = honeycombio_query.board["pipeline_scorecard"]
  id = "gha-builds/yizSSWL9ueS"
}

import {
  to = honeycombio_query_annotation.board["pipeline_scorecard"]
  id = "gha-builds/jUEFyHmim6i"
}

import {
  to = honeycombio_query.board["p95_duration_by_workflow"]
  id = "gha-builds/Aj514yF6PiN"
}

import {
  to = honeycombio_query_annotation.board["p95_duration_by_workflow"]
  id = "gha-builds/dE89gfvoFrg"
}

import {
  to = honeycombio_query.board["ci_minutes_by_repository_os"]
  id = "gha-builds/pninQ7upUJ9"
}

import {
  to = honeycombio_query_annotation.board["ci_minutes_by_repository_os"]
  id = "gha-builds/kaiV1pZbdiz"
}
