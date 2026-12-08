moved {
  from = honeycombio_flexible_board.pr_analytics
  to   = honeycombio_flexible_board.ci_reliability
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
}
