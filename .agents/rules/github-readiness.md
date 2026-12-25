---
trigger: model_decision
description: "Standards for GitHub repository governance, portable relative links, standalone identity, and CI/CD readiness."
---

# GitHub Readiness & Standalone Hygiene Rule

1. **Governance Root Files**:
   The repository must maintain `VERSION`, `CHANGELOG.md`, `LICENSE`, `SECURITY.md`, `CONTRIBUTING.md`, `Makefile`, `.editorconfig`, `.yamllint.yml`, `.gitleaks.toml`, `.pre-commit-config.yaml`, and `.github/workflows/{ci,release}.yml`.

2. **Portable Relative Repository Links**:
   Documentation, rules, skills, and walkthroughs must always use portable relative Markdown links (e.g. `[lib/constants.sh](../../lib/constants.sh)` from `.agents/rules/`), never machine-specific absolute `file://` URIs.

3. **100% Standalone Identity**:
   Zero references to external orchestration or monitoring projects may exist anywhere in the codebase, tests, or documentation. Enforced automatically by [`.agents/scripts/audit-github.sh`](../scripts/audit-github.sh).

4. **Public Repository Branch Protection & Governance**:
   This repository is public. Branch protection (`configure-branch-protection.sh`, `bootstrap-github.sh`) enforces `enforce_admins: true`, `allow_force_pushes: false`, `allow_deletions: false`, `required_conversation_resolution: true`, and all required CI status checks with `required_approving_review_count: 0` (solo maintainer profile; switch to `1` when a second maintainer joins).
