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
   - `.github/workflows/ci.yml` (`modules` and the `terraform-plan` job's secret passthrough), and `.github/dependabot.yml` (`/<provider>`).
   - `README.md`: badge, icon table (**keep the grid balanced** and verify external icon URLs return HTTP 200), "What this repo manages", "How it works", Prerequisites, Quick Start, and Validation loop.
   - `AGENTS.md`: provider roots list in Overview.
6. **Verify locally before opening the PR**:
   - `terraform fmt -check -recursive <provider>`
   - `terraform -chdir=<provider> validate`
   - `tflint --chdir=<provider> --config="$PWD/.tflint.hcl"`
   - `actionlint` on modified workflow files and `gitleaks detect --no-git --source <provider> --redact`
   - `cd <provider> && doppler run -- terraform plan -input=false -no-color`
   - Note: `CI Gate` requires the plan when applicable. Inspect the `Terraform plan` summary before merging an applicable provider change.

## Testing

Follow the [JAE Labs testing guidelines](https://github.com/jae-labs/.github/blob/main/AGENTS.md#testing).

- Use the Node version pinned in `.nvmrc` and run `make test-worker` for the media Worker's offline download, request, and cache policy contracts. This also runs in `make ci`; no infrastructure credentials or deploy required.

## Engineering Principles & Org Standards

Follow the shared JAE Labs [engineering principles](https://github.com/jae-labs/.github/blob/main/AGENTS.md#engineering-principles), [CI and security](https://github.com/jae-labs/.github/blob/main/AGENTS.md#ci-and-security), [dependencies and releases](https://github.com/jae-labs/.github/blob/main/AGENTS.md#dependencies-and-releases), and [pull request rules](https://github.com/jae-labs/.github/blob/main/AGENTS.md#pull-requests).
