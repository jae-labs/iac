# AGENTS.md

## Overview

Infrastructure-as-Code repository for `jae-labs`, organized into flat, independent Terraform provider roots (`cloudflare/`, `doppler/`, `github/`, `honeycomb/`, `launchdarkly/`, `oci/`, `sentry/`, `supabase/`, `tailscale/`). Each provider root has isolated remote state in a Pulumi Cloud backend with its own stack, and merges to `main` trigger path-filtered applies for only the affected provider root.

## Commands

```bash
lefthook install                     # Install local Git hooks (lefthook.yml)
lefthook run pre-commit              # Run local format, lint, and secrets checks
make ci                              # Run repo-level CI validation
cd <provider> && doppler run -- terraform plan
```

## Agent Workflow & Rules

- **Plan only, never apply locally**: Run `terraform plan` for verification. Applies happen via CI (`*-provider.yml` → `repo-terraform-apply.yml@main`) on merge to `main`.
- **Use Doppler for secrets**: Wrap local Terraform invocations with `doppler run --` so provider credentials and `TF_TOKEN_TF_PULUMI_COM` are injected.
- **Keep changes scoped**: Edit only the provider root(s) the task requires; avoid cross-root drive-by changes.
- **Ask before acting on ambiguity**: If a request is unclear, destructive, or changes a schema-managed `locals.tf` key/path, stop and ask.

## Adding a New Provider

When adding a new provider root `<provider>/`, follow this checklist end to end:

1. **Create the flat provider root** (`<provider>/`):
   - `terraform.tf`: `required_version = ">= 1.5"`, pinned `required_providers`, and `backend "remote"` using `hostname = "tf.pulumi.com"`, `organization = "luiz1361-gmail-com"`, and `workspaces { name = "terraform-<provider>_prod" }`.
   - `providers.tf`: minimal provider block reading credentials from environment variables (no hardcoded tokens).
   - `locals.tf`: declarative configuration maps (omit secrets such as OAuth client secrets or DB passwords).
   - `main.tf`: resources plus `import` blocks when adopting existing infrastructure. Aim for a clean zero-diff import (`0 to change`) before modifying attributes.
2. **Lock both macOS and Linux checksums** (CI runs on `ubuntu-24.04` with `-lockfile=readonly`):
   ```bash
   cd <provider>
   doppler run -- terraform init -input=false
   terraform providers lock -platform=linux_amd64 -platform=darwin_arm64
   ```
   Verify `.terraform.lock.hcl` contains both `h1:` hashes (macOS and Linux). Missing the `linux_amd64` `h1:` hash causes CI to fail with `Error: Required plugins are not installed`.
3. **Switch the Pulumi Cloud stack to `local` execution mode**:
   New Pulumi Cloud Terraform stacks default to `remote` execution mode (which runs OpenTofu in Pulumi Cloud and fails when secrets live in Doppler or GitHub Actions). Set the stack tag `terraform:execution-mode = "local"` on `luiz1361-gmail-com/terraform-<provider>/prod` via the Pulumi Cloud UI or API while preserving the `pulumi:project` and `pulumi:runtime` tags.
4. **Update `jae-labs/.github` first** (`repo-terraform-plan.yml` and `repo-terraform-apply.yml`):
   - Add `<provider>` to `inputs.modules`, the Python `allowed` set, and the `if:` guard.
   - Declare the provider token secret and add it to the `case` / `unset` blocks so tokens are only exposed to their own provider.
   - Merge the `jae-labs/.github` PR **before** merging the `jae-labs/terraform` PR.
5. **Wire `<provider>` into this repo**:
   - `.github/workflows/<provider>-provider.yml` (thin caller of `repo-terraform-apply.yml@main`, zero comments in YAML).
   - `.github/workflows/ci.yml` (`modules`), `.github/workflows/terraform-plan.yml` (secret passthrough), and `.github/dependabot.yml` (`/<provider>`).
   - `README.md`: badge, icon table (**keep the grid balanced** and verify external icon URLs return HTTP 200), "What this repo manages", "How it works", Prerequisites, Quick Start, and Validation loop.
   - `AGENTS.md`: provider roots list in Overview.
6. **Verify locally before opening the PR**:
   - `terraform fmt -check -recursive <provider>`
   - `terraform -chdir=<provider> validate`
   - `tflint --chdir=<provider> --config="$PWD/.tflint.hcl"`
   - `actionlint` on modified workflow files and `gitleaks detect --no-git --source <provider> --redact`
   - `cd <provider> && doppler run -- terraform plan -input=false -no-color`
   - Note: `CI Gate` only gates `ci.yml` (not `terraform-plan.yml`), so always inspect the `Terraform plan` PR check before merging.

## Testing

Follow the [JAE Labs testing guidelines](https://github.com/jae-labs/.github/blob/main/AGENTS.md#testing).

## Engineering Principles & Org Standards

This repository follows the shared `jae-labs` engineering principles and baseline standards:

- **Principles**:
  - **Reusability**: Centralize shared CI/CD, security, auditing, and telemetry in `jae-labs/.github` (`@main`); keep consumer workflows thin and declarative.
  - **Predictability**: Pin toolchains, lockfiles, and third-party action commit SHAs; fail closed on missing checks or ambiguous inputs.
  - **Consistency**: Keep `README.md` structure (title, badges, overview, quick start, contributing, agent notes, license), `Makefile` (`make ci`), `lefthook.yml`, `.gitignore`, `CODEOWNERS` (`* @jae-labs/maintainers`), `.markdownlint-cli2.yaml`, and daily grouped `.github/dependabot.yml` aligned across `jae-labs`.
  - **Idempotency**: Scripts, hooks, builds, and CI steps must produce the same result on re-run without side effects.
  - **Correctness**: All changes go through pull requests with passing `CI Gate` (`ci-gate-results@main`) and strict branch protection; never bypass checks.
  - **Simplicity**: Avoid unnecessary abstractions, dead code, comments in workflow YAML files, and standalone `docs/` folders outside complex multi-service projects (`jobpulse`).
- **Central `.github` CI/CD**: `jae-labs/.github` hosts org-wide community health files (`profile/`, `CODEOWNERS`, `CONTRIBUTING.md`, `SECURITY.md`, `CODE_OF_CONDUCT.md`) and shared `reusable-{ci,cd,ops}-*.yml` / `repo-*.yml` workflows. Consumer repos keep the 5 canonical callers (`ci.yml`, `ci-telemetry.yml`, `dependabot-auto-merge.yml`, `license-report.yml`, `security-advisory.yml`) with `permissions: {}`, `pull_request.types: [opened, synchronize, reopened, ready_for_review]` (no `edited`), `concurrency.cancel-in-progress: ${{ github.event_name == 'pull_request' }}`, path-filtered change detection, and zero comments in workflow YAML files.
- **Repo Basics**:
  - Run `lefthook install` to enable local pre-commit checks (`markdownlint-cli2`, `actionlint`, `gitleaks`, plus ecosystem linters).
  - Keep `.gitignore` tailored to the repo's stack (build artifacts, caches, OS/IDE files, `.env*` with `!.env.example`, AI tooling state).
  - Never commit secrets; use Doppler or GitHub Secrets for runtime credentials.
  - Squash-merge PRs (branches auto-delete on merge) and keep `AGENTS.md`, `README.md`, and `Makefile` in sync when structure or commands change.
