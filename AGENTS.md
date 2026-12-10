# AGENTS.md

## Overview

Infrastructure-as-Code repository for `jae-labs`, organized into flat, independent Terraform provider roots (`cloudflare/`, `doppler/`, `github/`, `honeycomb/`, `oci/`, `sentry/`, `tailscale/`). Each provider root has isolated remote state in a Pulumi Cloud backend with its own stack, and merges to `main` trigger path-filtered applies for only the affected provider root.

## Commands

```bash
lefthook install                     # Install local Git hooks (lefthook.yml)
lefthook run pre-commit              # Run local format, lint, and secrets checks
make ci                              # Run repo-level CI validation
cd <provider> && doppler run -- sh -c 'export TF_TOKEN_tf_pulumi_com="$PULUMI_ACCESS_TOKEN"; terraform plan'
```

## Agent Workflow & Rules

- **Plan only, never apply locally**: Run `terraform plan` for verification. Applies happen via CI (`*-provider.yml` → `repo-terraform-apply.yml@main`) on merge to `main`.
- **Use Doppler for secrets**: Wrap local Terraform invocations with `doppler run --` so provider credentials and `PULUMI_ACCESS_TOKEN` are injected.
- **Keep changes scoped**: Edit only the provider root(s) the task requires; avoid cross-root drive-by changes.
- **Ask before acting on ambiguity**: If a request is unclear, destructive, or changes a schema-managed `locals.tf` key/path, stop and ask.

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
