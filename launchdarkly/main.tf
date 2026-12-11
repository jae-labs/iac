# ============================================================================
# Resource: launchdarkly_project.projects
#
# Purpose:
#   Manage LaunchDarkly projects and their environments defined in locals.tf.
# ============================================================================
import {
  to = launchdarkly_project.projects["default"]
  id = "default"
}

resource "launchdarkly_project" "projects" {
  for_each = local.projects

  key          = each.key
  name         = each.value.name
  tags         = each.value.tags
  environments = each.value.environments
}
