# ============================================================================
# Resource: supabase_settings.projects
#
# Purpose:
#   Manage project-level Supabase settings for each project defined in
#   locals.tf. auth and storage are ignored in lifecycle until all live
#   defaults/templates are codified (partial JSON PATCHes trigger HTTP 4xx
#   "Client Error" from the Supabase Management API).
# ============================================================================
resource "supabase_settings" "projects" {
  for_each = local.projects

  project_ref     = each.value.ref
  api             = jsonencode(each.value.api)
  database        = jsonencode(each.value.database)
  network         = jsonencode(each.value.network)
  ssl_enforcement = each.value.ssl_enforcement
  auth            = jsonencode(each.value.auth)
  storage         = jsonencode(each.value.storage)

  lifecycle {
    ignore_changes = [auth, storage]
  }
}
