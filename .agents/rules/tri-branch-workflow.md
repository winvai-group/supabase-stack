---
trigger: always_on
description: "Tri-branch Git workflow (develop -> stage -> main) mapped to dev, stage, and prod environments."
---

# Tri-Branch Workflow

1. **Topology**: `feat/*` / `fix/*` -> **`develop`** (`dev`) -> **`stage`** (`stage`) -> **`main`** (`prod`). Never commit feature work directly to `stage` or `main`.
2. **Same-PR Ordering**: Code + tests + updated docs (`README.md`, `README_RU.md`, `docs/`) in the **same PR** -> CI checks (+ VMware E2E for `stage`/`main`) -> review -> merge -> post-merge tag/release.
3. **Canonical Hooks**: Pre-commit/pre-push hooks live in `.agents/hooks/git-hooks/` (`make hooks`). Never use `--no-verify`, `ALLOW_PROTECTED_BRANCH_*`, or `DOCS_INTERNAL=1`.
