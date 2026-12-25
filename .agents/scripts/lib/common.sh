#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/lib/common.sh - Shared Helpers for Agent Workflow Scripts
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================

if [[ -n "${_AGENT_COMMON_SH_LOADED:-}" ]]; then
    return 0
fi
_AGENT_COMMON_SH_LOADED=1

readonly AGENT_COLOR_RESET='\033[0m'
readonly AGENT_COLOR_RED='\033[0;31m'
readonly AGENT_COLOR_GREEN='\033[0;32m'
readonly AGENT_COLOR_YELLOW='\033[0;33m'
readonly AGENT_COLOR_BLUE='\033[0;34m'
readonly AGENT_COLOR_CYAN='\033[0;36m'

# shellcheck disable=SC2034 # Shared exit-code constants consumed by sourcing scripts
readonly AGENT_EXIT_OK=0
readonly AGENT_EXIT_ERR=1
# shellcheck disable=SC2034 # Shared exit-code constants consumed by sourcing scripts
readonly AGENT_EXIT_USAGE=2

get_repo_root() {
    local root
    root="$(git rev-parse --show-toplevel 2>/dev/null || true)"
    if [[ -n "$root" && -d "$root" ]]; then
        printf '%s\n' "$root"
        return 0
    fi
    (cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
}

agent_log_info() {
    printf '%b[INFO]%b %s\n' "${AGENT_COLOR_BLUE}" "${AGENT_COLOR_RESET}" "$*"
}

agent_log_success() {
    printf '%b[PASS]%b %s\n' "${AGENT_COLOR_GREEN}" "${AGENT_COLOR_RESET}" "$*"
}

agent_log_warn() {
    printf '%b[WARN]%b %s\n' "${AGENT_COLOR_YELLOW}" "${AGENT_COLOR_RESET}" "$*" >&2
}

agent_log_error() {
    printf '%b[ERROR]%b %s\n' "${AGENT_COLOR_RED}" "${AGENT_COLOR_RESET}" "$*" >&2
}

agent_log_step() {
    printf '%b===>%b %s\n' "${AGENT_COLOR_CYAN}" "${AGENT_COLOR_RESET}" "$*"
}

agent_die() {
    agent_log_error "$*"
    exit "${AGENT_EXIT_ERR}"
}
