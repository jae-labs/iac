resource "sentry_organization" "org" {
  name        = local.organization.name
  slug        = local.organization.slug
  agree_terms = local.organization.agree_terms
}

resource "sentry_team" "teams" {
  for_each = local.teams

  organization = sentry_organization.org.slug
  slug         = each.key
  name         = each.value.name
}

resource "sentry_project" "projects" {
  for_each = local.projects

  organization           = sentry_organization.org.slug
  slug                   = each.key
  name                   = each.value.name
  platform               = each.value.platform
  teams                  = [for team in each.value.teams : sentry_team.teams[team].slug]
  default_key            = try(each.value.default_key, false)
  data_scrubber          = try(each.value.data_scrubber, true)
  data_scrubber_defaults = try(each.value.data_scrubber_defaults, true)
  scrub_ip_addresses     = try(each.value.scrub_ip_addresses, true)
  digests_min_delay      = try(each.value.digests_min_delay, 300)
  digests_max_delay      = try(each.value.digests_max_delay, 1800)
}

import {
  to = sentry_key.keys["jobpulse:default"]
  id = "jae-ij/jobpulse/9486ce21bcd546a289bd1fde16c21ca5"
}

resource "sentry_key" "keys" {
  for_each = local.keys

  organization = sentry_organization.org.slug
  project      = sentry_project.projects[each.value.project].slug
  name         = each.value.name
}

import {
  to = sentry_uptime_monitor.monitors["pages"]
  id = "jae-ij/2710027"
}

resource "sentry_uptime_monitor" "monitors" {
  for_each = local.uptime_monitors

  organization       = sentry_organization.org.slug
  project            = sentry_project.projects[each.value.project].slug
  name               = each.value.name
  environment        = each.value.environment
  url                = each.value.url
  method             = each.value.method
  interval_seconds   = each.value.interval_seconds
  timeout_ms         = each.value.timeout_ms
  recovery_threshold = each.value.recovery_threshold
  downtime_threshold = each.value.downtime_threshold
  enabled            = each.value.enabled
  assertion_json     = jsonencode(local.default_uptime_assertion)
}

resource "sentry_project_spike_protection" "projects" {
  for_each = local.projects

  organization = sentry_organization.org.slug
  project      = sentry_project.projects[each.key].slug
  enabled      = true
}
