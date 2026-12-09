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

# Diagnostic tables for gha-builds. The unit is an emitted job root, not a workflow.
# These queries support the CI job diagnostics board.
data "honeycombio_query_specification" "ci_job_latency" {
  calculated_field {
    name       = "job_seconds"
    expression = "DIV($duration_ms, 1000)"
  }

  calculation {
    op = "COUNT"
  }

  calculation {
    op     = "P50"
    column = "job_seconds"
  }

  calculation {
    op     = "P95"
    column = "job_seconds"
  }

  filter {
    column = "trace.parent_id"
    op     = "does-not-exist"
  }

  filter {
    column = "ci.signal"
    op     = "!="
    value  = "workflow"
  }

  filter {
    column = "job.status"
    op     = "="
    value  = "success"
  }

  filter {
    column = "duration_ms"
    op     = ">"
    value  = "0"
  }

  breakdowns = ["github.repository", "github.workflow", "github.job", "runner.os"]

  # A triage floor, not an assertion of statistical confidence.
  having {
    calculate_op = "COUNT"
    op           = ">="
    value        = 20
  }

  order {
    op     = "P95"
    column = "job_seconds"
    order  = "descending"
  }

  limit      = 100
  time_range = local.board_time_range
}

data "honeycombio_query_specification" "ci_job_non_success" {
  calculation {
    op = "COUNT"
  }

  filter {
    column = "trace.parent_id"
    op     = "does-not-exist"
  }

  filter {
    column = "ci.signal"
    op     = "!="
    value  = "workflow"
  }

  filter {
    column = "job.status"
    op     = "exists"
  }

  filter {
    column = "job.status"
    op     = "!="
    value  = "success"
  }

  breakdowns = ["github.repository", "github.workflow", "github.job", "job.status", "runner.os"]

  order {
    op    = "COUNT"
    order = "descending"
  }

  limit      = 100
  time_range = local.board_time_range
}

data "honeycombio_query_specification" "ci_job_signal" {
  calculation {
    name = "emitted_roots"
    op   = "COUNT"
  }

  calculation {
    name = "positive_duration"
    op   = "COUNT"

    filter {
      column = "duration_ms"
      op     = ">"
      value  = "0"
    }
  }

  dynamic "calculation" {
    for_each = {
      with_job       = "github.job"
      with_runner_os = "runner.os"
      with_status    = "job.status"
      with_workflow  = "github.workflow"
    }

    content {
      name = calculation.key
      op   = "COUNT"

      filter {
        column = calculation.value
        op     = "exists"
      }
    }
  }

  filter {
    column = "trace.parent_id"
    op     = "does-not-exist"
  }

  filter {
    column = "ci.signal"
    op     = "!="
    value  = "workflow"
  }

  breakdowns = ["github.repository"]
  limit      = 100
  time_range = local.board_time_range
}

locals {
  ci_diagnostics = {
    volume = {
      y           = 5
      json        = data.honeycombio_query_specification.ci_job_signal.json
      name        = "1. Which repositories and fields are represented?"
      description = "Compare observed root count to counts with usable duration or a present field. Compare against GitHub Actions for the same window to find jobs that never emitted."
    }
    latency = {
      y           = 11
      json        = data.honeycombio_query_specification.ci_job_latency.json
      name        = "2. Which successful jobs have a slow tail?"
      description = "Count, P50 and P95 in seconds for the same job and runner OS. Requires 20 successful, positive-duration observations. Filter to a branch to compare similar work."
    }
    outcomes = {
      y           = 17
      json        = data.honeycombio_query_specification.ci_job_non_success.json
      name        = "3. Where are non-success outcomes concentrated?"
      description = "Observed counts split by exact job.status and runner OS. A cancellation or a correct test failure is not proof of CI infrastructure failure."
    }
  }
}

resource "honeycombio_query" "ci_diagnostics" {
  for_each = local.ci_diagnostics

  dataset    = local.board_dataset
  query_json = each.value.json

  depends_on = [honeycombio_dataset.datasets]
}

resource "honeycombio_query_annotation" "ci_diagnostics" {
  for_each = local.ci_diagnostics

  dataset     = local.board_dataset
  query_id    = honeycombio_query.ci_diagnostics[each.key].id
  name        = each.value.name
  description = each.value.description
}

resource "honeycombio_flexible_board" "ci_diagnostics" {
  name        = "CI job diagnostics"
  description = "Investigate observed CI job outcomes, duration, runner OS and creation-to-start waiting, with links to source runs."
  tags        = { area = "ci" }

  dynamic "panel" {
    for_each = local.ci_diagnostics

    content {
      type = "query"

      position {
        x_coordinate = 0
        y_coordinate = panel.value.y
        width        = 12
        height       = 6
      }

      query_panel {
        query_id            = honeycombio_query.ci_diagnostics[panel.key].id
        query_annotation_id = honeycombio_query_annotation.ci_diagnostics[panel.key].id
        query_style         = "table"
      }
    }
  }

  dynamic "panel" {
    for_each = {
      runner_start_wait = { x = 0, y = 23, w = 12, h = 6 }
      macos_duration    = { x = 0, y = 29, w = 12, h = 6 }
    }
    content {
      type = "query"
      position {
        x_coordinate = panel.value.x
        y_coordinate = panel.value.y
        width        = panel.value.w
        height       = panel.value.h
      }
      query_panel {
        query_id            = honeycombio_query.ci_reliability[panel.key].id
        query_annotation_id = honeycombio_query_annotation.ci_reliability[panel.key].id
        query_style         = local.ci_reliability_queries[panel.key].query_style
        visualization_settings {
          chart {
            chart_index = 0
            chart_type  = local.ci_reliability_queries[panel.key].chart_type
          }
        }
      }
    }
  }

  dynamic "panel" {
    for_each = {
      pipeline_scorecard          = { x = 0, y = 35, w = 12, h = 7, style = "table", chart = "default" }
      job_success_rate_over_time  = { x = 0, y = 42, w = 6, h = 6, style = "graph", chart = "line" }
      ci_minutes_by_repository_os = { x = 6, y = 42, w = 6, h = 6, style = "combo", chart = "stacked" }
      job_runs                    = { x = 0, y = 48, w = 3, h = 4, style = "graph", chart = "stat" }
      job_success_rate            = { x = 3, y = 48, w = 3, h = 4, style = "graph", chart = "stat" }
      failed_jobs_on_main         = { x = 6, y = 48, w = 3, h = 4, style = "graph", chart = "stat" }
      ci_minutes                  = { x = 9, y = 48, w = 3, h = 4, style = "graph", chart = "stat" }
      job_runs_by_repository      = { x = 0, y = 52, w = 6, h = 8, style = "combo", chart = "stacked" }
      p95_duration_by_workflow    = { x = 6, y = 52, w = 6, h = 8, style = "combo", chart = "line" }
      failed_and_cancelled_jobs   = { x = 0, y = 60, w = 12, h = 8, style = "combo", chart = "stacked" }
    }
    content {
      type = "query"
      position {
        x_coordinate = panel.value.x
        y_coordinate = panel.value.y
        width        = panel.value.w
        height       = panel.value.h
      }
      query_panel {
        query_id            = honeycombio_query.board[panel.key].id
        query_annotation_id = honeycombio_query_annotation.board[panel.key].id
        query_style         = panel.value.style
        visualization_settings {
          chart {
            chart_index = 0
            chart_type  = panel.value.chart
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
      height       = 5
    }

    text_panel {
      content = chomp(<<-EOT
        ## Investigate CI jobs, not workflow uptime
        1. **Check the sample.** These are emitted job roots over seven days. Retries can contribute more than once. Compare to the matching jobs in GitHub Actions; a missing repository or an empty table does not mean healthy.
        2. **Choose a comparable job.** P50 is typical execution time; P95 shows the tail. Groups below 20 successful timed observations are hidden only in the latency table. Widen the time range or inspect individual runs for rare jobs. A percentile is not a target.
        3. **Find the cause.** Compare slow or non-successful jobs with similar GitHub Actions runs. Creation-to-start is a waiting-time proxy, not verified runner queue time. These panels do not measure end-to-end feedback or the critical path. Job success rates include cancellations and are not the workflow SLO.
      EOT
      )
    }
  }
}
