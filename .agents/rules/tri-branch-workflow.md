---
trigger: always_on
description: "Tri-branch Git workflow (develop -> stage -> main) mapped to dev, stage, and prod deployment environments."
---

# Tri-Branch Workflow & Release Governance Rule

1. **Tri-Branch Topology (Aligned with Target Environments)**:
   The repository uses a three-branch workflow mirroring the three target deployment environments (`dev`, `stage`, `prod`):
   - **`develop`** (`dev` / Integration): Active development branch. All `feat/*`, `fix/*`, and `refactor/*` branches originate from and merge into `develop` after passing `tests/run_all.sh`, secret audits, and documentation parity checks.
   - **`stage`** (`stage` / Pre-Production): Staging promotion branch matching the `stage` environment profile (`-e stage`, `STAGE_*` variables). Receives tested states promoted from `develop` for staging VPS validation. Direct development commits are prohibited.
   - **`main`** (`prod` / Production): Canonical production release branch matching the `prod` environment profile (`-e prod`, `PROD_*` variables). Direct development commits are prohibited; only code promoted from verified `stage` states may enter `main`.

2. **Protected Branch Rules**:
   - Never commit feature or exploratory work directly onto `main` or `stage`.
   - Promotion flow: `feat/*` / `fix/*` -> `develop` -> `stage` -> `main`.
   - If `stage` or `main` was initialized as a clean empty orphan branch prior to first promotion, perform the first promotion with `git merge --allow-unrelated-histories` (or fast-forward once lineage is connected).
   - Direct commits to `main` and `stage` are guarded by `.githooks/pre-commit` (allowing promotion merge commits when `MERGE_HEAD` is present).
