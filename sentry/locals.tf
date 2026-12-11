locals {
  organization = {
    slug        = "jae-ij"
    name        = "JAE"
    agree_terms = true
  }

  teams = {
    "jae" = {
      name = "JAE"
    }
  }

  projects = {
    "pages" = {
      name                   = "pages"
      platform               = "javascript-astro"
      teams                  = ["jae"]
      default_key            = false
      data_scrubber          = true
      data_scrubber_defaults = true
      scrub_ip_addresses     = true
      digests_min_delay      = 300
      digests_max_delay      = 1800
    }
    "jobpulse" = {
      name                   = "jobpulse"
      platform               = "javascript-react"
      teams                  = ["jae"]
      default_key            = false
      data_scrubber          = true
      data_scrubber_defaults = true
      scrub_ip_addresses     = true
      digests_min_delay      = 300
      digests_max_delay      = 1800
    }
  }

  keys = {
    # these are the existing default client-key ids used to adopt unmanaged keys into terraform.
    "pages:default" = {
      project = "pages"
      id      = "6ca80b329356604c3c9d65bfce559e2f"
      name    = "Default"
    }
    "jobpulse:default" = {
      project = "jobpulse"
      id      = "9486ce21bcd546a289bd1fde16c21ca5"
      name    = "Actual Hare"
    }
  }

  default_uptime_assertion = {
    root = {
      op = "and"
      children = [
        {
          op = "status_code_check"
          operator = {
            cmp = "greater_than"
          }
          value = 199
        },
        {
          op = "status_code_check"
          operator = {
            cmp = "less_than"
          }
          value = 300
        },
      ]
    }
  }

  uptime_monitors = {
    "pages" = {
      project            = "pages"
      name               = "Uptime Monitoring for https://justanother.engineer"
      environment        = "production"
      url                = "https://justanother.engineer"
      method             = "GET"
      interval_seconds   = 60
      timeout_ms         = 10000
      recovery_threshold = 1
      downtime_threshold = 3
      enabled            = true
    }
    "jobpulse" = {
      project            = "jobpulse"
      name               = "Uptime Monitoring for https://jobpulse.justanother.engineer"
      environment        = "production"
      url                = "https://jobpulse.justanother.engineer"
      method             = "GET"
      interval_seconds   = 60
      timeout_ms         = 10000
      recovery_threshold = 1
      downtime_threshold = 3
      enabled            = true
    }
  }
}
