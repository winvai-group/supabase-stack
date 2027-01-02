---
trigger: model_decision
description: "Standards for GitHub repository governance, portable relative links, standalone identity, and CI/CD readiness."
---

# GitHub Readiness & Standalone Hygiene Rule

1. **Governance Root, `.github/`, and Declarative `governance/` Files**:
   The repository must maintain `VERSION`, `CHANGELOG.md`, `LICENSE`, `SECURITY.md`, `CONTRIBUTING.md`, `Makefile`, `.editorconfig`, `.yamllint.yml`, `.gitleaks.toml`, `.pre-commit-config.yaml` (SHA-pinned hook revisions), `.github/{CODEOWNERS,dependabot.yml,PULL_REQUEST_TEMPLATE.md}`, `.github/ISSUE_TEMPLATE/{bug_report,feature_request,config}.yml`, `.github/workflows/{ci,codeql,release,pin-monitor}.yml`, `governance/{ruleset-develop,ruleset-stage,ruleset-main,ruleset-tags,environment-release,deployment-policy-tags,actions-selected-allowlist}.json`, `governance/apply-governance.sh`, and `docs/adr/0001-github-free-public-cicd-architecture.md`.

2. **Portable Relative Repository Links**:
   Documentation, rules, skills, and walkthroughs must always use portable relative Markdown links (e.g. `[lib/constants.sh](../../lib/constants.sh)` from `.agents/rules/`), never machine-specific absolute `file://` URIs.

3. **100% Standalone Identity**:
   Zero references to external orchestration or monitoring projects may exist anywhere in the codebase, tests, or documentation. Enforced automatically by [`.agents/scripts/audit-github.sh`](../scripts/audit-github.sh).

4. **Public Repository Governance (GitHub Free — Rulesets & Environments)**:
   This repository is public under a personal `User` account (`@winvai-group`; no GitHub Teams). Declarative governance (`governance/apply-governance.sh`, dry-run by default; `--apply` requires human approval) enforces:
   - Rulesets `protect-develop` (`squash`), `protect-stage` (`merge`), `protect-main` (`merge`), `protect-release-tags` (`v*`), `required_signatures: true`, `integration_id: 15368`, and `required_approving_review_count: 0` (solo maintainer profile; switch to `1` with `require_code_owner_review: true` when a second maintainer joins).
   - Actions & security policies: `allowed_actions: "selected"`, `sha_pinning_required: true`, `default_workflow_permissions: "read"`, `can_approve_pull_request_reviews: false`, `approval_policy: "all_external_contributors"`, `use_immutable_subject: true`, `immutable-releases`, `private-vulnerability-reporting`, Dependabot alerts/security updates, and `delete_branch_on_merge: true`.
   - Environment `release` (`wait_timer: 15`, `custom_branch_policies: true` allowing `v*` tags only; add `reviewers` + `prevent_self_review: true` in team mode).
   - Do **not** enable conflicting Default CodeQL setup alongside `.github/workflows/codeql.yml`.
