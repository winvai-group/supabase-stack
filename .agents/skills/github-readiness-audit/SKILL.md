---
name: github-readiness-audit
description: Audits standalone hygiene, governance files, portable links, secrets, and bootstraps private GitHub repositories under GitHub Free plan limits.
---

# GitHub Readiness Audit Skill

Use this skill to verify production readiness before pushing or configuring a private GitHub repository on GitHub Free.

## Audit Commands

```bash
# Run standalone, governance, and link portability audit
bash .agents/scripts/audit-github.sh

# Run magic number & secret audits
bash .agents/scripts/audit-magic-numbers.sh
bash .agents/scripts/audit-secrets.sh

# Run full verification gate
make check
```

## Private GitHub Bootstrap (GitHub Free Plan)

```bash
# Dry-run GitHub repository and branch protection setup
bash .agents/scripts/bootstrap-github.sh --allow-free-plan --dry-run

# Apply settings gracefully (HTTP 403 on Free private repo branch protection is handled cleanly)
make github-bootstrap
```
