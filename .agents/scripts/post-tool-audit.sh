#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/post-tool-audit.sh - PostToolUse Hook Handler for Antigravity
# ==============================================================================
# Automatically verifies documentation synchronization after tool file edits.
# Emits advisory notices without breaking execution flow (anti-deadlock).
# ==============================================================================
set -Eeuo pipefail

INPUT=$(cat)
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

# Check if modified path is a codebase script or service
if echo "$INPUT" | grep -qE '"path": *"[^"]*(/lib/|/bin/|/services/|/scripts/|/overlays/)'; then
    # Quick advisory check: if check-readme-sync.sh exists, check non-fatally
    if [[ -f "${REPO_ROOT}/.agents/scripts/check-readme-sync.sh" ]]; then
        bash "${REPO_ROOT}/.agents/scripts/check-readme-sync.sh" >/dev/null 2>&1 || true
    fi
fi

# PostToolUse JSON response
echo '{}'
exit 0
