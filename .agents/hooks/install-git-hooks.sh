#!/usr/bin/env bash
# ==============================================================================
# .agents/hooks/install-git-hooks.sh - Install Repository Git Hooks
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if ! REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)"; then
    REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
fi
HOOKS_DIR="${REPO_ROOT}/.agents/hooks/git-hooks"

chmod +x "${HOOKS_DIR}/pre-commit" "${HOOKS_DIR}/pre-push"
if [[ -f "${REPO_ROOT}/.githooks/pre-commit" ]]; then
    chmod +x "${REPO_ROOT}/.githooks/pre-commit"
fi

git -C "$REPO_ROOT" config core.hooksPath ".agents/hooks/git-hooks"
echo "[PASS] Configured git core.hooksPath -> .agents/hooks/git-hooks"
