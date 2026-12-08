# Repository CI/CD

GitHub Actions workflows live in `.github/workflows/`.

## Workflows

| Workflow | Scope | Purpose |
|---|---|---|
| `ci.yml` | all provider roots and workflows | format, lint, validate, and actionlint |
| `github-provider.yml` | `github/**` | apply GitHub root |
| `cloudflare-provider.yml` | `cloudflare/**` | apply Cloudflare root |
| `doppler-provider.yml` | `doppler/**` | apply Doppler root |
| `oci-provider.yml` | `oci/**` | apply OCI root |
| `sentry-provider.yml` | `sentry/**` | apply Sentry root |
| `tailscale-provider.yml` | `tailscale/**` | apply Tailscale root |
| `honeycomb-provider.yml` | `honeycomb/**` | apply Honeycomb root |

## Execution model

- CI runs on every pull request, regardless of target branch, and on relevant pushes
- CI cancels superseded runs for the same ref; push filters include all provider workflows
- applies run on `main` only for changed provider roots
- All provider roots use the standard reusable apply workflow (`.github/workflows/terraform-reusable.yml`)
- applies are serialized repository-wide across all provider roots using a shared concurrency group

## Repository merge policy

- Terraform enables GitHub auto-merge, squash merging, and automatic deletion of merged head branches for managed repositories.
- Auto-merge is opt-in per pull request and waits for required checks and branch protection, including administrators. It does not bypass CI Gate.
- Dependabot major updates require individual compatibility review before enabling auto-merge.

## Notes

- action SHAs are ratchet-pinned
- CI runs actionlint with shellcheck; its narrowly scoped `queue` warning is suppressed until actionlint supports GitHub's concurrency queue property
- Dependabot checks every provider root and GitHub Actions daily, with a three-day cooldown and grouped minor/patch version updates. Major updates remain separate. It updates existing `.terraform.lock.hcl` files for provider updates; Terraform module dependencies are not recorded in those lockfiles.
- CI initializes providers with `-lockfile=readonly` to reject missing or inconsistent lockfile entries instead of silently updating them.
- After readonly initialization verifies the provider packages, CI adds Linux checksums to its temporary checkout so `terraform validate` can verify unpacked providers; these checksums are not committed.
- Fork and Dependabot pull requests run the same checks without Honeycomb instrumentation; no elevated token or repository secrets are needed.
- Honeycomb instrumentation is skipped when its API key is unavailable and cannot block CI or applies if it fails.
- Terraform repository main requires pull requests, resolved conversations, and passing CI checks, including for administrators; zero approvals are required for the single-maintainer workflow
- apply workflows use `-lock-timeout=5m` on lock-capable Terraform commands to tolerate transient backend lock contention
- provider-specific runtime details should stay in workflows, not duplicated here

## CI observability

See [CI reliability and bottleneck diagnostics](ci-observability.md) for what we
measure, why job spans are not an SLI, and how to inspect a slow required check.
