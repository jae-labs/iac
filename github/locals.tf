locals {
  org = "jae-labs"

  # Repositories opt in only after their standardized CI gate exists on main.
  required_ci_checks = ["CI Gate"]

  org_settings = {
    name                                                         = "JAE Labs"
    billing_email                                                = "luiz@justanother.engineer"
    blog                                                         = "https://justanother.engineer"
    email                                                        = null
    description                                                  = "Just Another Engineer. A home for pet projects, experiments, and OSS projects."
    location                                                     = "Ireland"
    has_organization_projects                                    = true
    has_repository_projects                                      = true
    members_can_create_repositories                              = false
    members_can_create_public_repositories                       = false
    members_can_create_private_repositories                      = false
    members_can_create_pages                                     = true
    members_can_create_public_pages                              = true
    members_can_create_private_pages                             = false
    members_can_fork_private_repositories                        = false
    default_repository_permission                                = "none"
    web_commit_signoff_required                                  = false
    dependabot_alerts_enabled_for_new_repositories               = true
    dependabot_security_updates_enabled_for_new_repositories     = true
    dependency_graph_enabled_for_new_repositories                = true
    advanced_security_enabled_for_new_repositories               = false
    secret_scanning_enabled_for_new_repositories                 = false
    secret_scanning_push_protection_enabled_for_new_repositories = false
  }

  actions_permissions = {
    enabled_repositories             = "all"
    allowed_actions                  = "all"
    sha_pinning_required             = true
    default_workflow_permissions     = "read"
    can_approve_pull_request_reviews = false
  }

  members = {
    "luiz1361" = { role = "admin", full_name = "Luiz F. C. Martins" }
  }

  teams = {
    "Maintainers" = {
      description = "Maintainers"
      privacy     = "closed"
      members     = ["luiz1361"]
      maintainers = ["luiz1361"]
      org_roles   = {}
    }
    "Collaborators" = {
      description = "Collaborators"
      privacy     = "closed"
      members     = []
      maintainers = ["luiz1361"]
      org_roles   = {}
    }
  }

  repos = {
    ".github" = {
      allow_auto_merge    = true
      allow_merge_commit  = true
      allow_rebase_merge  = true
      allow_squash_merge  = true
      allow_update_branch = false
      archived            = false
      branch_protection = {
        enforce_admins                  = true
        required_reviews                = 0
        require_conversation_resolution = false
        required_status_checks          = local.required_ci_checks
      }
      default_branch              = "main"
      delete_branch_on_merge      = true
      dependabot_security_updates = true
      description                 = "Organization-wide shared GitHub templates for internal use."
      environments = {
        "development" = {}
        "production" = {
          deployment_branch_policy = {
            protected_branches     = true
            custom_branch_policies = false
          }
        }
      }
      has_discussions      = false
      has_issues           = true
      has_projects         = false
      has_wiki             = false
      homepage_url         = null
      is_template          = false
      merge_commit_message = "PR_TITLE"
      merge_commit_title   = "MERGE_MESSAGE"
      pages                = null
      security_and_analysis = {
        secret_scanning                 = { status = "enabled" }
        secret_scanning_push_protection = { status = "enabled" }
      }
      squash_merge_commit_message = "COMMIT_MESSAGES"
      squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
      team_access                 = { "Maintainers" = "admin" }
      topics                      = ["organization-templates"]
      visibility                  = "public"
      vulnerability_alerts        = true
      web_commit_signoff_required = false
    },
    "terraform" = {
      allow_auto_merge    = true
      allow_merge_commit  = true
      allow_rebase_merge  = true
      allow_squash_merge  = true
      allow_update_branch = false
      archived            = false
      branch_protection = {
        enforce_admins                  = true
        required_reviews                = 0
        require_conversation_resolution = false
        required_status_checks          = local.required_ci_checks
      }
      default_branch              = "main"
      delete_branch_on_merge      = true
      dependabot_security_updates = true
      description                 = "Terraform for internal use."
      environments = {
        "development" = {}
        "production" = {
          deployment_branch_policy = {
            protected_branches     = true
            custom_branch_policies = false
          }
        }
      }
      has_discussions      = false
      has_issues           = true
      has_projects         = false
      has_wiki             = false
      homepage_url         = null
      is_template          = false
      merge_commit_message = "PR_TITLE"
      merge_commit_title   = "MERGE_MESSAGE"
      pages                = null
      security_and_analysis = {
        secret_scanning                 = { status = "enabled" }
        secret_scanning_push_protection = { status = "enabled" }
      }
      squash_merge_commit_message = "COMMIT_MESSAGES"
      squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
      team_access                 = { "Maintainers" = "admin" }
      topics                      = ["terraform", "iac", "infrastructure-as-code"]
      visibility                  = "public"
      vulnerability_alerts        = true
      web_commit_signoff_required = false
    },
    "jobpulse" = {
      allow_auto_merge    = true
      allow_merge_commit  = true
      allow_rebase_merge  = true
      allow_squash_merge  = true
      allow_update_branch = false
      archived            = false
      branch_protection = {
        enforce_admins                  = true
        required_reviews                = 0
        require_conversation_resolution = false
        required_status_checks          = local.required_ci_checks
      }
      default_branch              = "main"
      delete_branch_on_merge      = true
      dependabot_security_updates = true
      description                 = "jobpulse website source."
      environments = {
        "development" = {}
        "production" = {
          deployment_branch_policy = {
            protected_branches     = true
            custom_branch_policies = false
          }
        }
      }
      has_discussions      = false
      has_issues           = true
      has_projects         = false
      has_wiki             = false
      homepage_url         = null
      is_template          = false
      merge_commit_message = "PR_TITLE"
      merge_commit_title   = "MERGE_MESSAGE"
      pages                = null
      security_and_analysis = {
        secret_scanning                 = { status = "enabled" }
        secret_scanning_push_protection = { status = "enabled" }
      }
      squash_merge_commit_message = "COMMIT_MESSAGES"
      squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
      team_access                 = { "Maintainers" = "admin" }
      topics                      = ["ats", "career", "dashboard", "job-search", "job-tracker", "jobs", "postgresql", "react", "supabase", "typescript"]
      visibility                  = "public"
      vulnerability_alerts        = true
      web_commit_signoff_required = false
    },
    "dotfiles" = {
      allow_auto_merge    = true
      allow_merge_commit  = true
      allow_rebase_merge  = true
      allow_squash_merge  = true
      allow_update_branch = false
      archived            = false
      branch_protection = {
        enforce_admins                  = true
        required_reviews                = 0
        require_conversation_resolution = false
        required_status_checks          = local.required_ci_checks
      }
      default_branch              = "main"
      delete_branch_on_merge      = true
      dependabot_security_updates = true
      description                 = "dotfiles for macOS."
      environments = {
        "development" = {}
        "production" = {
          deployment_branch_policy = {
            protected_branches     = true
            custom_branch_policies = false
          }
        }
      }
      has_discussions      = false
      has_issues           = true
      has_projects         = false
      has_wiki             = false
      homepage_url         = null
      is_template          = false
      merge_commit_message = "PR_TITLE"
      merge_commit_title   = "MERGE_MESSAGE"
      pages                = null
      security_and_analysis = {
        secret_scanning                 = { status = "enabled" }
        secret_scanning_push_protection = { status = "enabled" }
      }
      squash_merge_commit_message = "COMMIT_MESSAGES"
      squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
      team_access                 = { "Maintainers" = "admin" }
      topics                      = ["dotfiles", "macos", "mise", "neovim", "tmux", "zsh"]
      visibility                  = "public"
      vulnerability_alerts        = true
      web_commit_signoff_required = false
    },
    "flashcards" = {
      allow_auto_merge    = true
      allow_merge_commit  = true
      allow_rebase_merge  = true
      allow_squash_merge  = true
      allow_update_branch = true
      archived            = false
      branch_protection = {
        enforce_admins                  = true
        required_reviews                = 0
        require_conversation_resolution = false
        required_status_checks          = local.required_ci_checks
      }
      default_branch              = "main"
      delete_branch_on_merge      = true
      dependabot_security_updates = true
      description                 = "Transform notes into flashcards with local AI. Study offline, stay private, learn smarter—for free!"
      environments = {
        "development" = {}
        "production" = {
          deployment_branch_policy = {
            protected_branches     = true
            custom_branch_policies = false
          }
        }
      }
      has_discussions      = false
      has_issues           = true
      has_projects         = false
      has_wiki             = false
      homepage_url         = null
      is_template          = false
      merge_commit_message = "PR_TITLE"
      merge_commit_title   = "MERGE_MESSAGE"
      pages                = null
      security_and_analysis = {
        secret_scanning                 = { status = "enabled" }
        secret_scanning_push_protection = { status = "enabled" }
      }
      squash_merge_commit_message = "COMMIT_MESSAGES"
      squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
      team_access                 = { "Maintainers" = "admin" }
      topics                      = ["ai", "cli", "flashcards", "flashcards-cli", "golang", "llama", "ollama", "sqlite"]
      visibility                  = "public"
      vulnerability_alerts        = true
      web_commit_signoff_required = false
    },
    "pages" = {
      allow_auto_merge    = true
      allow_merge_commit  = true
      allow_rebase_merge  = true
      allow_squash_merge  = true
      allow_update_branch = false
      archived            = false
      branch_protection = {
        enforce_admins                  = true
        required_reviews                = 0
        require_conversation_resolution = false
        required_status_checks          = local.required_ci_checks
      }
      default_branch              = "main"
      delete_branch_on_merge      = true
      dependabot_security_updates = true
      description                 = "justanother.engineer website source."
      environments = {
        "development" = {}
        "review"      = {}
        "production" = {
          deployment_branch_policy = {
            protected_branches     = true
            custom_branch_policies = false
          }
        }
      }
      has_discussions      = false
      has_issues           = true
      has_projects         = false
      has_wiki             = false
      homepage_url         = "http://justanother.engineer"
      is_template          = false
      merge_commit_message = "PR_TITLE"
      merge_commit_title   = "MERGE_MESSAGE"
      pages = {
        build_type = "workflow"
        cname      = "justanother.engineer"
      }
      security_and_analysis = {
        secret_scanning                 = { status = "enabled" }
        secret_scanning_push_protection = { status = "enabled" }
      }
      squash_merge_commit_message = "COMMIT_MESSAGES"
      squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
      team_access                 = { "Maintainers" = "admin" }
      topics                      = ["astro", "blog", "cloudflare-pages", "personal-website", "portfolio", "typescript"]
      visibility                  = "public"
      vulnerability_alerts        = true
      web_commit_signoff_required = false
    },
    "sandbox" = {
      allow_auto_merge    = true
      allow_merge_commit  = true
      allow_rebase_merge  = true
      allow_squash_merge  = true
      allow_update_branch = false
      archived            = false
      branch_protection = {
        enforce_admins                  = true
        required_reviews                = 0
        require_conversation_resolution = false
        required_status_checks          = local.required_ci_checks
      }
      default_branch              = "main"
      delete_branch_on_merge      = true
      dependabot_security_updates = true
      description                 = "Playground for internal use."
      environments = {
        "development" = {}
        "production" = {
          deployment_branch_policy = {
            protected_branches     = true
            custom_branch_policies = false
          }
        }
      }
      has_discussions      = true
      has_issues           = true
      has_projects         = true
      has_wiki             = true
      homepage_url         = null
      is_template          = false
      merge_commit_message = "PR_TITLE"
      merge_commit_title   = "MERGE_MESSAGE"
      pages                = null
      security_and_analysis = {
        secret_scanning                 = { status = "enabled" }
        secret_scanning_push_protection = { status = "enabled" }
      }
      squash_merge_commit_message = "COMMIT_MESSAGES"
      squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
      team_access                 = { "Maintainers" = "admin" }
      topics                      = []
      visibility                  = "public"
      vulnerability_alerts        = true
      web_commit_signoff_required = false
    },
    "homebrew-formulae" = {
      allow_auto_merge    = true
      allow_merge_commit  = true
      allow_rebase_merge  = true
      allow_squash_merge  = true
      allow_update_branch = false
      archived            = false
      branch_protection = {
        enforce_admins                  = true
        required_reviews                = 0
        require_conversation_resolution = false
        required_status_checks          = local.required_ci_checks
      }
      default_branch              = "main"
      delete_branch_on_merge      = true
      dependabot_security_updates = true
      description                 = "A Homebrew tap that provides formulae for installing my projects."
      environments = {
        "development" = {}
        "production" = {
          deployment_branch_policy = {
            protected_branches     = true
            custom_branch_policies = false
          }
        }
      }
      has_discussions      = false
      has_issues           = true
      has_projects         = false
      has_wiki             = false
      homepage_url         = null
      is_template          = false
      merge_commit_message = "PR_TITLE"
      merge_commit_title   = "MERGE_MESSAGE"
      pages                = null
      security_and_analysis = {
        secret_scanning                 = { status = "enabled" }
        secret_scanning_push_protection = { status = "enabled" }
      }
      squash_merge_commit_message = "COMMIT_MESSAGES"
      squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
      team_access                 = { "Maintainers" = "admin" }
      topics                      = ["brew", "homebrew-formulae", "homebrew-tap"]
      visibility                  = "public"
      vulnerability_alerts        = true
      web_commit_signoff_required = false
    },
    "scripts" = {
      allow_auto_merge    = true
      allow_merge_commit  = true
      allow_rebase_merge  = true
      allow_squash_merge  = true
      allow_update_branch = false
      archived            = false
      branch_protection = {
        enforce_admins                  = true
        required_reviews                = 0
        require_conversation_resolution = false
        required_status_checks          = local.required_ci_checks
      }
      default_branch              = "main"
      delete_branch_on_merge      = true
      dependabot_security_updates = true
      description                 = "Collection of handy utility scripts."
      environments = {
        "development" = {}
        "production" = {
          deployment_branch_policy = {
            protected_branches     = true
            custom_branch_policies = false
          }
        }
      }
      has_discussions      = false
      has_issues           = true
      has_projects         = false
      has_wiki             = false
      homepage_url         = null
      is_template          = false
      merge_commit_message = "PR_TITLE"
      merge_commit_title   = "MERGE_MESSAGE"
      pages                = null
      security_and_analysis = {
        secret_scanning                 = { status = "enabled" }
        secret_scanning_push_protection = { status = "enabled" }
      }
      squash_merge_commit_message = "COMMIT_MESSAGES"
      squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
      team_access                 = { "Maintainers" = "admin" }
      topics                      = ["automation", "bash", "python", "scripting", "shell"]
      visibility                  = "public"
      vulnerability_alerts        = true
      web_commit_signoff_required = false
    },
    "template" = {
      allow_auto_merge    = true
      allow_merge_commit  = true
      allow_rebase_merge  = true
      allow_squash_merge  = true
      allow_update_branch = false
      archived            = false
      branch_protection = {
        enforce_admins                  = true
        required_reviews                = 0
        require_conversation_resolution = false
        required_status_checks          = local.required_ci_checks
      }
      default_branch              = "main"
      delete_branch_on_merge      = true
      dependabot_security_updates = true
      description                 = "GitHub Repository Template."
      environments = {
        "development" = {}
        "production" = {
          deployment_branch_policy = {
            protected_branches     = true
            custom_branch_policies = false
          }
        }
      }
      has_discussions      = false
      has_issues           = true
      has_projects         = false
      has_wiki             = false
      homepage_url         = null
      is_template          = true
      merge_commit_message = "PR_TITLE"
      merge_commit_title   = "MERGE_MESSAGE"
      pages                = null
      security_and_analysis = {
        secret_scanning                 = { status = "enabled" }
        secret_scanning_push_protection = { status = "enabled" }
      }
      squash_merge_commit_message = "COMMIT_MESSAGES"
      squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
      team_access                 = { "Maintainers" = "admin" }
      topics                      = ["template", "bootstrap", "github-template", "repository-template"]
      visibility                  = "public"
      vulnerability_alerts        = true
      web_commit_signoff_required = false
    }
    "repo-sentinel" = {
      allow_auto_merge    = true
      allow_merge_commit  = true
      allow_rebase_merge  = true
      allow_squash_merge  = true
      allow_update_branch = false
      archived            = false
      branch_protection = {
        enforce_admins                  = true
        required_reviews                = 0
        require_conversation_resolution = false
        required_status_checks          = local.required_ci_checks
      }
      default_branch              = "main"
      delete_branch_on_merge      = true
      dependabot_security_updates = true
      description                 = "Scheduled security scanning for third-party repositories."
      environments = {
        "development" = {}
        "production" = {
          deployment_branch_policy = {
            protected_branches     = true
            custom_branch_policies = false
          }
        }
      }
      has_discussions      = false
      has_issues           = true
      has_projects         = false
      has_wiki             = false
      homepage_url         = null
      is_template          = false
      merge_commit_message = "PR_TITLE"
      merge_commit_title   = "MERGE_MESSAGE"
      pages                = null
      security_and_analysis = {
        secret_scanning                 = { status = "enabled" }
        secret_scanning_push_protection = { status = "enabled" }
      }
      squash_merge_commit_message = "COMMIT_MESSAGES"
      squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
      team_access                 = { "Maintainers" = "admin" }
      topics                      = ["security", "security-scanning", "github-actions"]
      visibility                  = "public"
      vulnerability_alerts        = true
      web_commit_signoff_required = false
    }
    "skills" = {
      allow_auto_merge    = true
      allow_merge_commit  = true
      allow_rebase_merge  = true
      allow_squash_merge  = true
      allow_update_branch = false
      archived            = false
      branch_protection = {
        enforce_admins                  = true
        required_reviews                = 0
        require_conversation_resolution = false
        required_status_checks          = local.required_ci_checks
      }
      default_branch              = "main"
      delete_branch_on_merge      = true
      dependabot_security_updates = true
      description                 = "Agent Skills."
      environments = {
        "development" = {}
        "production" = {
          deployment_branch_policy = {
            protected_branches     = true
            custom_branch_policies = false
          }
        }
      }
      has_discussions      = false
      has_issues           = true
      has_projects         = false
      has_wiki             = false
      homepage_url         = null
      is_template          = false
      merge_commit_message = "PR_TITLE"
      merge_commit_title   = "MERGE_MESSAGE"
      pages                = null
      security_and_analysis = {
        secret_scanning                 = { status = "enabled" }
        secret_scanning_push_protection = { status = "enabled" }
      }
      squash_merge_commit_message = "COMMIT_MESSAGES"
      squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
      team_access                 = { "Maintainers" = "admin" }
      topics                      = ["skills", "agent", "agent-skills", "cursor", "antigravity", "claude-code", "opencode", "prompt-engineering", "ai", "codex"]
      visibility                  = "public"
      vulnerability_alerts        = true
      web_commit_signoff_required = false
    }
    "tools" = {
      allow_auto_merge    = true
      allow_merge_commit  = true
      allow_rebase_merge  = true
      allow_squash_merge  = true
      allow_update_branch = false
      archived            = false
      branch_protection = {
        enforce_admins                  = true
        required_reviews                = 0
        require_conversation_resolution = false
        required_status_checks          = local.required_ci_checks
      }
      default_branch              = "main"
      delete_branch_on_merge      = true
      dependabot_security_updates = true
      description                 = "Miscellaneous tools."
      environments = {
        "development" = {}
        "production" = {
          deployment_branch_policy = {
            protected_branches     = true
            custom_branch_policies = false
          }
        }
      }
      has_discussions      = false
      has_issues           = true
      has_projects         = false
      has_wiki             = false
      homepage_url         = "https://tools.justanother.engineer"
      is_template          = false
      merge_commit_message = "PR_TITLE"
      merge_commit_title   = "MERGE_MESSAGE"
      pages                = null
      security_and_analysis = {
        secret_scanning                 = { status = "enabled" }
        secret_scanning_push_protection = { status = "enabled" }
      }
      squash_merge_commit_message = "COMMIT_MESSAGES"
      squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
      team_access                 = { "Maintainers" = "admin" }
      topics                      = ["tools", "utilities", "misc"]
      visibility                  = "public"
      vulnerability_alerts        = true
      web_commit_signoff_required = false
    }
    "ha-eufy-mower-e15" = {
      allow_auto_merge    = true
      allow_merge_commit  = true
      allow_rebase_merge  = true
      allow_squash_merge  = true
      allow_update_branch = false
      archived            = false
      branch_protection = {
        enforce_admins                  = true
        required_reviews                = 0
        require_conversation_resolution = false
        required_status_checks          = local.required_ci_checks
      }
      default_branch              = "main"
      delete_branch_on_merge      = true
      dependabot_security_updates = true
      description                 = "Home Assistant custom integration for the Eufy Robot Lawn Mower E15 (T2880)."
      environments = {
        "development" = {}
        "production" = {
          deployment_branch_policy = {
            protected_branches     = true
            custom_branch_policies = false
          }
        }
      }
      has_discussions      = false
      has_issues           = true
      has_projects         = false
      has_wiki             = false
      homepage_url         = null
      is_template          = false
      merge_commit_message = "PR_TITLE"
      merge_commit_title   = "MERGE_MESSAGE"
      pages                = null
      security_and_analysis = {
        secret_scanning                 = { status = "enabled" }
        secret_scanning_push_protection = { status = "enabled" }
      }
      squash_merge_commit_message = "COMMIT_MESSAGES"
      squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
      team_access                 = { "Maintainers" = "admin" }
      topics                      = ["home-assistant", "hacs", "eufy", "lawn-mower", "python"]
      visibility                  = "public"
      vulnerability_alerts        = true
      web_commit_signoff_required = false
    }
    "ha-eufy-omni-c20" = {
      allow_auto_merge    = true
      allow_merge_commit  = true
      allow_rebase_merge  = true
      allow_squash_merge  = true
      allow_update_branch = false
      archived            = false
      branch_protection = {
        enforce_admins                  = true
        required_reviews                = 0
        require_conversation_resolution = false
        required_status_checks          = local.required_ci_checks
      }
      default_branch              = "main"
      delete_branch_on_merge      = true
      dependabot_security_updates = true
      description                 = "Home Assistant custom integration for the Eufy Omni C20 (T2280) robot vacuum."
      environments = {
        "development" = {}
        "production" = {
          deployment_branch_policy = {
            protected_branches     = true
            custom_branch_policies = false
          }
        }
      }
      has_discussions      = false
      has_issues           = true
      has_projects         = false
      has_wiki             = false
      homepage_url         = null
      is_template          = false
      merge_commit_message = "PR_TITLE"
      merge_commit_title   = "MERGE_MESSAGE"
      pages                = null
      security_and_analysis = {
        secret_scanning                 = { status = "enabled" }
        secret_scanning_push_protection = { status = "enabled" }
      }
      squash_merge_commit_message = "COMMIT_MESSAGES"
      squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
      team_access                 = { "Maintainers" = "admin" }
      topics                      = ["home-assistant", "hacs", "eufy", "robot-vacuum", "python"]
      visibility                  = "public"
      vulnerability_alerts        = true
      web_commit_signoff_required = false
    }
    "ha-eufy-scale-p2-pro" = {
      allow_auto_merge    = true
      allow_merge_commit  = true
      allow_rebase_merge  = true
      allow_squash_merge  = true
      allow_update_branch = false
      archived            = false
      branch_protection = {
        enforce_admins                  = true
        required_reviews                = 0
        require_conversation_resolution = false
        required_status_checks          = local.required_ci_checks
      }
      default_branch              = "main"
      delete_branch_on_merge      = true
      dependabot_security_updates = true
      description                 = "Home Assistant custom integration for the Eufy Smart Scale P2 Pro (T9149)."
      environments = {
        "development" = {}
        "production" = {
          deployment_branch_policy = {
            protected_branches     = true
            custom_branch_policies = false
          }
        }
      }
      has_discussions      = false
      has_issues           = true
      has_projects         = false
      has_wiki             = false
      homepage_url         = null
      is_template          = false
      merge_commit_message = "PR_TITLE"
      merge_commit_title   = "MERGE_MESSAGE"
      pages                = null
      security_and_analysis = {
        secret_scanning                 = { status = "enabled" }
        secret_scanning_push_protection = { status = "enabled" }
      }
      squash_merge_commit_message = "COMMIT_MESSAGES"
      squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
      team_access                 = { "Maintainers" = "admin" }
      topics                      = ["home-assistant", "hacs", "eufy", "smart-scale", "python"]
      visibility                  = "public"
      vulnerability_alerts        = true
      web_commit_signoff_required = false
    }
  }
}
