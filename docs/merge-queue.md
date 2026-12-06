# GitHub merge queues

Terraform adds a repository-level merge queue ruleset on `main` for explicitly
enrolled public JAE Labs repositories. It does not replace classic branch
protection, loosen the existing required `CI Gate` check, or grant bypasses.
Queues start with squash merges, one entry at a time, and all checks required.
GitHub has up to 60 minutes to receive a required check result.

## Rollout

1. Merge and validate the `merge_group` CI changes on the target repository's
   `main`. Confirm a regular pull request still runs and passes `CI Gate`,
   required jobs cannot be skipped, and queue CI checks the combined commit.
2. Enroll only `sandbox` in the committed default for
   `merge_queue_repositories`. Check that the GitHub provider plan adds only the
   intended ruleset. Let the usual protected provider workflow apply it.
3. Enqueue a harmless green pilot pull request. Confirm a `merge_group` run
   posts the required `CI Gate` on the queue SHA and that GitHub merges it
   normally. Test a non-green queue result without enabling any bypass.
4. Enroll verified repositories in small batches, recording queue and CI
   evidence for each. Enroll the Terraform repository last and confirm the
   GitHub provider workflow still runs after squash merges to `main`.

Terraform checks the presence of the queue trigger and gate on `main` before
adding a rule. The readiness check does not replace the live pilot.

## Rollback

Remove only the affected repositories from `merge_queue_repositories` and
confirm the next GitHub provider plan removes only their queue rulesets. Keep
the workflow triggers and classic branch protection. If Terraform's own queue
is stuck and cannot accept a rollback pull request, a repository administrator
can disable only that queue ruleset in GitHub, leaving `CI Gate` and all classic
branch protection in place. Reconcile Terraform immediately after recovery.

See [GitHub merge queue requirements](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue).
