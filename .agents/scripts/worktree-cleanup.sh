#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/worktree-cleanup.sh - Safe Worktree & Merged Branch Pruner
# ==============================================================================
# Strictly protects official tri-branch topology: develop, stage, main.
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.agents/scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

REPO_ROOT="$(get_repo_root)"
MODE="dry-run"

case "${1:-}" in
    --prune)
        MODE="prune"
        ;;
    --dry-run | "")
        MODE="dry-run"
        ;;
    -h | --help)
        echo "Usage: $(basename "$0") [--dry-run|--prune]"
        exit 0
        ;;
    *)
        agent_die "Unknown option: '$1'. Use --dry-run or --prune."
        ;;
esac

is_protected_branch() {
    case "$1" in
        develop | stage | main) return 0 ;;
        *) return 1 ;;
    esac
}

agent_log_step "Inspecting Git worktrees and merged local branches (mode=${MODE})"

cd "$REPO_ROOT"

if [[ "$MODE" == "prune" ]]; then
    git worktree prune --verbose || true
else
    git worktree list
fi

base_ref="develop"
if git show-ref --verify --quiet "refs/remotes/origin/develop"; then
    base_ref="origin/develop"
fi

current_branch="$(git branch --show-current 2>/dev/null || echo "")"
mapfile -t MERGED_BRANCHES < <(
    git branch --merged "$base_ref" 2>/dev/null | sed -E 's/^[*+ ]+//' || true
)

declare -A ACTIVE_WORKTREE_BRANCHES=()
while IFS= read -r line; do
    if [[ "$line" =~ ^branch[[:space:]]refs/heads/(.+)$ ]]; then
        ACTIVE_WORKTREE_BRANCHES["${BASH_REMATCH[1]}"]=1
    fi
done < <(git worktree list --porcelain 2>/dev/null || true)

cleaned=0
for br in "${MERGED_BRANCHES[@]}"; do
    [[ -z "$br" ]] && continue
    is_protected_branch "$br" && continue
    [[ "$br" == "$current_branch" ]] && continue
    [[ -n "${ACTIVE_WORKTREE_BRANCHES[$br]:-}" ]] && continue

    if [[ "$MODE" == "prune" ]]; then
        agent_log_info "Deleting merged branch: ${br}"
        git branch -d "$br" || true
        cleaned=$((cleaned + 1))
    else
        agent_log_info "[DRY-RUN] Merged branch eligible for removal: ${br}"
    fi
done

agent_log_success "Worktree cleanup complete (mode=${MODE}, branches_removed=${cleaned})."
