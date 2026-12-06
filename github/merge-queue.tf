# Roll out only after the target repository's main branch runs CI Gate on
# both pull_request and merge_group. Sandbox is the first live pilot.
variable "merge_queue_repositories" {
  description = "Public JAE Labs repositories verified and approved for merge queue enrollment."
  type        = set(string)
  default     = ["sandbox"]
  nullable    = false
}

data "github_repository_file" "merge_queue_ci" {
  for_each = var.merge_queue_repositories

  # Use configured names so Terraform reads the workflow during plan, not after writes.
  repository = "${local.org}/${each.key}"
  branch     = try(local.repos[each.key].default_branch, "main")
  file       = ".github/workflows/ci.yml"
}

locals {
  merge_queue_ci = {
    for name, file in data.github_repository_file.merge_queue_ci : name => yamldecode(file.content)
  }
  # yamldecode treats the unquoted YAML key on as the boolean true.
  merge_queue_ci_events = {
    for name, workflow in local.merge_queue_ci : name => try(workflow["on"], workflow["true"])
  }
}

# Add a queue without replacing the protected branch or its required checks.
resource "github_repository_ruleset" "merge_queue" {
  for_each = var.merge_queue_repositories

  repository  = github_repository.repos[each.key].name
  name        = "Merge queue"
  target      = "branch"
  enforcement = "active"

  conditions {
    ref_name {
      include = ["refs/heads/${github_branch_protection.repos[each.key].pattern}"]
      exclude = []
    }
  }

  rules {
    merge_queue {
      merge_method                      = "SQUASH"
      grouping_strategy                 = "ALLGREEN"
      check_response_timeout_minutes    = 60
      max_entries_to_build              = 1
      max_entries_to_merge              = 1
      min_entries_to_merge              = 1
      min_entries_to_merge_wait_minutes = 5
    }
  }

  lifecycle {
    precondition {
      condition = (
        github_repository.repos[each.key].visibility == "public" &&
        !github_repository.repos[each.key].archived &&
        github_repository.repos[each.key].allow_squash_merge
      )
      error_message = "Merge queues in this rollout require an active public repository with squash merges enabled."
    }

    precondition {
      condition = (
        github_branch_protection.repos[each.key].pattern == "main" &&
        contains(try(local.repos[each.key].branch_protection.required_status_checks, []), "CI Gate") &&
        try(
          contains(keys(local.merge_queue_ci_events[each.key]), "pull_request") &&
          contains(keys(local.merge_queue_ci_events[each.key]), "merge_group") &&
          anytrue([for job in values(local.merge_queue_ci[each.key].jobs) : try(job.name == "CI Gate", false)]),
          false,
        )
      )
      error_message = "Merge queues require main to retain its existing CI Gate protection and ci.yml to report CI Gate for pull_request and merge_group."
    }
  }
}
