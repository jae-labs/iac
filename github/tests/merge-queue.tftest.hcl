mock_provider "github" {}

run "no_enrollment_when_opt_in_is_empty" {
  command = plan

  variables {
    merge_queue_repositories = []
  }

  assert {
    condition     = length(github_repository_ruleset.merge_queue) == 0
    error_message = "The infrastructure change must not enable an unverified queue."
  }
}

run "enroll_verified_sandbox" {
  command = plan

  variables {
    merge_queue_repositories = ["sandbox"]
  }

  override_data {
    target          = data.github_repository_file.merge_queue_ci["sandbox"]
    override_during = plan
    values = {
      content = <<-YAML
        "on":
          pull_request:
          merge_group:
            types: [checks_requested]
        jobs:
          repository-checks:
            name: CI Gate
      YAML
    }
  }

  assert {
    condition = (
      length(github_repository_ruleset.merge_queue) == 1 &&
      github_repository_ruleset.merge_queue["sandbox"].enforcement == "active" &&
      one(one(github_repository_ruleset.merge_queue["sandbox"].conditions).ref_name).include[0] == "refs/heads/main" &&
      one(one(github_repository_ruleset.merge_queue["sandbox"].rules).merge_queue).merge_method == "SQUASH" &&
      one(one(github_repository_ruleset.merge_queue["sandbox"].rules).merge_queue).grouping_strategy == "ALLGREEN"
    )
    error_message = "Enrollment must add only the intended strict squash queue on sandbox/main."
  }
}

run "reject_missing_merge_group_trigger" {
  command = plan

  variables {
    merge_queue_repositories = ["sandbox"]
  }

  override_data {
    target          = data.github_repository_file.merge_queue_ci["sandbox"]
    override_during = plan
    values = {
      content = <<-YAML
        "on":
          pull_request:
        jobs:
          repository-checks:
            name: CI Gate
      YAML
    }
  }

  expect_failures = [github_repository_ruleset.merge_queue["sandbox"]]
}
