# ADR 0001: GitHub Free (Public) CI/CD and Repository Governance Architecture

- **Status:** Accepted
- **Date:** 2026-12-30
- **Scope:** Standalone public repository (`winvai-group/supabase-stack`, personal `User` account on GitHub Free)

## Context

`supabase-stack` is a public self-hosted Supabase orchestration CLI built primarily with Bash, PowerShell, and Docker Compose overlays. It requires production-grade supply-chain security, repeatable releases, and enforceable branch/tag governance **strictly within GitHub Free limits for public repositories**, with zero reliance on paid runners, `self-hosted` runners, or Organization-only features (`Team` reviewers, `@org/team` code owners, org-level rulesets).

## Decision

1. **Standalone Topology:** All workflows and actions live directly under `.github/`.
2. **Tri-Branch Promotion Model:** Keep `develop` (`squash`), `stage` (`merge`), and `main` (`merge`) — preserving commit ancestry (`git merge-base --is-ancestor`) from `stage` to `main` and into signed release tags `v*`.
3. **Zero-Trust GitHub Actions Defaults:**
   - Top-level `permissions: {}` with minimal per-job scopes and explicit `timeout-minutes`.
   - Standard GitHub-hosted `ubuntu-24.04` runners only (`ubuntu-slim` optional for lightweight jobs).
   - Full 40-char commit SHA pinning on every third-party Action (`@<40-hex> # vX.Y.Z`) and `.pre-commit-config.yaml` hook revision.
   - `persist-credentials: false` on every `actions/checkout` step.
   - Script-injection hardening: pass all dynamic/step expressions through `env:` and expand double-quoted `"${VAR}"`.
   - `concurrency` with `cancel-in-progress: false` for `main`, `release`, and `pin-monitor` jobs.
   - `zizmor` runs offline at `--min-severity medium` in both `.github/workflows/ci.yml` and `make zizmor`, with all job-level permission grants documented inline so `--persona auditor` reports zero findings.
   - Split-job SARIF upload: read-only scan job writes short-lived artifact (`retention-days: 1`); separate `upload-sarif` job holds `security-events: write` guarded against fork PRs.
   - Anti-bypass promotion gatekeeper: runs inline inside `.github/workflows/ci.yml` and reads PR metadata via `git show "${HEAD_SHA}:VERSION"` / `CHANGELOG.md` rather than executing untrusted PR-head scripts.
4. **Immutable Supply-Chain Releases (`release.yml`):**
   - Triggered solely by human-signed annotated tags (`push: tags: ['v*']`), never bot-pushed tags.
   - Job 1 (`verify-release-eligibility`) validates SemVer 2.0.0, `VERSION` parity, ancestry to `origin/main`, annotated tag object (`git cat-file -t == "tag"`), cryptographic signature via GitHub API `.verification.verified == "true"` (GPG/SSH/S/MIME; optional pinned-key verification via an `origin/main` keyring can be layered later if team policy requires pinning beyond GitHub account keys), and green `ci.yml` + `codeql.yml` runs on `main` for `GITHUB_SHA` (fail-closed pagination check).
   - Job 2 (`build-and-release`, `environment: release`) builds deterministic release tarball + SPDX SBOM (`<= 16 MiB` asserted) + `SHA256SUMS`, emits `actions/attest-build-provenance` and `actions/attest` (public repos), creates a **draft** release, uploads assets, and publishes (`draft: false`).
5. **Code Scanning & Dependency Hygiene:**
   - Advanced `codeql.yml` (split-job, `languages: [actions]`, weekly schedule) — do **not** enable conflicting Default CodeQL setup. Deprecated `tests/coverage_analyzer.py` is intentionally excluded from `languages` so the repository retains a single `CodeQL Analyze` ruleset check without splitting SARIF categories.
   - `ci.yml` adapts the Shell/Infra CLI scan profile: `trivy-action` runs `misconfig,secret` (no compiled artifacts or dependency lockfiles exist in this repo), while SPDX SBOM emission and attestation run in `release.yml`.
   - `dependency-review` job on `pull_request` (`fail-on-severity: high`).
   - `.github/dependabot.yml` targeting `develop` for `github-actions` (and `pre-commit`), with 3-day+ cooldown (`default-days: 7`).
   - Weekly `pin-monitor.yml` (Section 8) tracking non-Dependabot pinned CLI binaries (`actionlint`, `zizmor`); `gitleaks/gitleaks-action` is maintained by Dependabot. Advisory feed polling is out of scope for `pin-monitor.yml`.
6. **Declarative Governance-as-Code (`governance/`):**
   - Repository Rulesets (`protect-develop`, `protect-stage`, `protect-main`, `protect-release-tags`) with `integration_id: 15368`, `required_signatures: true`, and solo-maintainer `User` review defaults (`required_approving_review_count: 0`, switch to `1` in team mode).
   - Environment `release` with `wait_timer: 15`, `custom_branch_policies: true` (`v*` tag policy); add `reviewers` + `prevent_self_review: true` in `team` mode (GitHub API requires at least one reviewer to enable `prevent_self_review`).
   - Idempotent `governance/apply-governance.sh` (**dry-run by default**; `--apply` requires human approval and performs read-back verification).

## Consequences

- Every release artifact is independently verifiable via `gh release verify`, `gh release verify-asset`, and `gh attestation verify --deny-self-hosted-runners`.
- Direct pushes, force-pushes, unsigned commits/tags, and status-check spoofing are blocked once `governance/apply-governance.sh --apply` is executed.
- Switching from solo (`User`) to multi-maintainer (`team`) requires setting `required_approving_review_count: 1`, `require_code_owner_review: true`, `require_last_push_approval: true`, and adding numeric `reviewers` to `governance/environment-release.json`.
