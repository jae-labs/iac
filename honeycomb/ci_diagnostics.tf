# Diagnostic tables for gha-builds. The unit is an emitted job root, not a workflow.
# Keep these new objects separate from the imported GHA Buildevents board.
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
  name = "CI job diagnostics"
  tags = { area = "ci" }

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
        3. **Find the cause.** For a slow or non-successful job, compare its GitHub Actions steps with a normal run of the same job, runner OS and branch. Verify queue delay, dependency setup, tests, cancellation or runner failure from timings and logs. These panels do not measure queue time, end-to-end feedback or the critical path and do not spend an error budget.
      EOT
      )
    }
  }
}
