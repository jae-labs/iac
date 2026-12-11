locals {
  projects = {
    "default" = {
      name = "Luiz F.'s Account"
      tags = []

      environments = {
        "test" = {
          name             = "Test"
          color            = "F5A623"
          default_ttl      = 0
          secure_mode      = false
          confirm_changes  = false
          require_comments = false
          critical         = false
        }
        "production" = {
          name             = "Production"
          color            = "417505"
          default_ttl      = 0
          secure_mode      = false
          confirm_changes  = true
          require_comments = true
          critical         = true
        }
      }
    }
  }
}
