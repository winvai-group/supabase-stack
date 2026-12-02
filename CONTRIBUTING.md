# Contributing to Supabase Stack

Thank you for contributing to **Supabase Stack**! All contributions must preserve the project's core engineering invariants and tri-branch governance model.

## Tri-Branch Workflow (`develop` -> `stage` -> `main`)

The repository mirrors the three target deployment environments:

- **`develop`** (`dev` profile): Active integration branch. All `feat/*`, `fix/*`, and `refactor/*` branches originate from and target `develop`.
- **`stage`** (`stage` profile): Pre-production staging promotion branch. Receives tested states promoted from `develop` via Pull Request. Direct commits are blocked.
- **`main`** (`prod` profile): Canonical production release branch. Receives verified states promoted from `stage` via Release PR (`VERSION` + `CHANGELOG.md`). Direct commits are blocked.

## Standard Developer Workflow

1. **Install local Git hooks** (once per clone):
   ```bash
   make hooks
   ```
2. **Create an isolated feature worktree**:
   ```bash
   make worktree-new BRANCH=feat/my-change
   ```
3. **Implement changes** while obeying:
   - **Upstream Invariance**: Never modify files inside `supabase-master/docker/*`.
   - **Zero Hardcoded Config**: Define defaults in [`lib/constants.sh`](lib/constants.sh) and resolve dynamically.
   - **Modular Sizing**: Keep every module in `lib/` strictly under ~350–400 lines (`bin/supabase-stack` ~200 lines).
   - **Bilingual Documentation Parity**: Document all operational/CLI/config changes in both [`README.md`](README.md) and [`README_RU.md`](README_RU.md).
4. **Run the full quality gate**:
   ```bash
   make check
   ```
5. **Open a Pull Request into `develop`**:
   ```bash
   make pr-develop
   ```

## Quality & Audit Requirements

Before any PR can be merged, `make check` verifies:
- Bash syntax (`bash -n`), `shellcheck`, and `shfmt` formatting (`-i 4 -ci`).
- YAML syntax and `.yamllint.yml` compliance.
- Full unit test suite and 100% function utility / coverage (`tests/run_all.sh`).
- Zero hardcoded operational literals, secrets, or external project references (`audit-secrets.sh`, `audit-magic-numbers.sh`, `audit-github.sh`).
- 100% bilingual parity between `README.md` and `README_RU.md` (`check-readme-sync.sh`).
