---
name: tri-branch-workflow
description: Automates isolated feature worktrees, quality gates (make check), and PR promotions across the tri-branch workflow (develop -> stage -> main).
---

# Tri-Branch Workflow Skill

Use this skill when creating feature branches/worktrees, running the full quality gate, opening PRs to `develop`, promoting `develop` to `stage`, or preparing a release PR from `stage` to `main`.

## Commands

```bash
# 1. Install local Git pre-commit & pre-push hooks
make hooks

# 2. Create an isolated worktree from develop
make worktree-new BRANCH=feat/my-change

# 3. Run full quality gate (lint, format, audits, unit tests, coverage)
make check

# 4. Rebase onto develop, verify, push, and open PR -> develop
make pr-develop

# 5. Promote verified develop -> stage
make promote-stage

# 6. Bump VERSION/CHANGELOG on stage and open Release PR -> main
make release-pr BUMP=minor

# 7. Clean up stale worktrees and merged branches (protecting develop, stage, main)
make worktree-clean
make worktree-prune
```
