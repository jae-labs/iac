# ============================================================================
# Resource: supabase_settings.projects
#
# Purpose:
#   Manage project-level Supabase settings (API, Auth, Storage) for each
#   project defined in locals.tf. Secrets (such as external_google_secret)
#   are intentionally omitted so they remain managed out-of-band.
# ============================================================================
import {
  to = supabase_settings.projects["jobpulse"]
  id = "mlpxkpkaiwryiawkllek"
}

resource "supabase_settings" "projects" {
  for_each = local.projects

  project_ref = each.value.ref
  api         = jsonencode(each.value.api)
  auth        = jsonencode(each.value.auth)
  storage     = jsonencode(each.value.storage)
}
