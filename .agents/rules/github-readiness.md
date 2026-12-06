---
trigger: model_decision
description: "Standards for GitHub repository governance, portable relative links, standalone identity, and CI/CD readiness."
---

# GitHub Readiness & Standalone Hygiene Rule

1. **Governance Root Files**:
   The repository must maintain `VERSION`, `CHANGELOG.md`, `LICENSE`, `SECURITY.md`, `CONTRIBUTING.md`, `Makefile`, `.editorconfig`, `.yamllint.yml`, `.gitleaks.toml`, `.pre-commit-config.yaml`, and `.github/workflows/{ci,release}.yml`.

2. **Portable Relative Repository Links**:
   Documentation, rules, skills, and walkthroughs must always use portable relative Markdown links (e.g. `[lib/constants.sh](lib/constants.sh)`), never machine-specific absolute `file://` URIs.

3. **100% Standalone Identity**:
   Zero references to external orchestration or monitoring projects may exist anywhere in the codebase, tests, or documentation. Enforced automatically by [`.agents/scripts/audit-github.sh`](../scripts/audit-github.sh).

4. **GitHub Free Private Repository Compatibility**:
   Repository bootstrap and branch protection automation (`bootstrap-github.sh`, `configure-branch-protection.sh --allow-free-plan`) must gracefully handle GitHub Free API limits (`HTTP 403`) on private repositories, relying on local Git hooks and CI gatekeepers without failing.
