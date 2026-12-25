#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/format-code.sh - Shell Script Formatting (shfmt)
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.agents/scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

REPO_ROOT="$(get_repo_root)"
MODE="check"

case "${1:-}" in
    --check | "")
        MODE="check"
        ;;
    --fix)
        MODE="fix"
        ;;
    -h | --help)
        echo "Usage: $(basename "$0") [--check|--fix]"
        exit 0
        ;;
    *)
        agent_die "Unknown option: '$1'. Use --check or --fix."
        ;;
esac

if ! command -v shfmt >/dev/null 2>&1; then
    agent_die "shfmt is not installed. Install via APT ('sudo apt-get install -y shfmt') or a pinned SHA-256-verified release (see docs/toolchain.md)."
fi

mapfile -t TARGET_FILES < <(
    find "${REPO_ROOT}/bin" "${REPO_ROOT}/lib" "${REPO_ROOT}/tests" \
        "${REPO_ROOT}/.agents/scripts" "${REPO_ROOT}/.agents/hooks" "${REPO_ROOT}/.githooks" \
        -type f \( -name "*.sh" -o -path "*/bin/supabase-stack" -o -name "pre-commit" -o -name "pre-push" \) \
        2>/dev/null | sort
)

if [[ ${#TARGET_FILES[@]} -eq 0 ]]; then
    agent_log_warn "No shell files found to format."
    exit 0
fi

agent_log_step "Running shfmt (mode=${MODE}, files=${#TARGET_FILES[@]})"

if [[ "$MODE" == "fix" ]]; then
    shfmt -w -i 4 -ci "${TARGET_FILES[@]}"
    agent_log_success "Formatted ${#TARGET_FILES[@]} shell files with shfmt (-i 4 -ci)."
else
    if shfmt -d -i 4 -ci "${TARGET_FILES[@]}"; then
        agent_log_success "All ${#TARGET_FILES[@]} shell files match shfmt (-i 4 -ci) formatting."
    else
        agent_die "Formatting differences detected. Run '.agents/scripts/format-code.sh --fix' or 'make format-fix'."
    fi
fi
