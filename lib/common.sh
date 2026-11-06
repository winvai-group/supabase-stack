#!/usr/bin/env bash
# ==============================================================================
# lib/common.sh - Shared utilities, logging, timeouts, and backup handler
# ==============================================================================

set -Eeuo pipefail

# Include guard to allow multiple safe sourcings
if [[ -n "${_SUPA_COMMON_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_COMMON_SH_LOADED=1

COMMON_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "${COMMON_LIB_DIR}/constants.sh" ]]; then
    # shellcheck source=lib/constants.sh
    source "${COMMON_LIB_DIR}/constants.sh"
fi

# ANSI color codes
readonly COLOR_RESET="\033[0m"
readonly COLOR_BOLD="\033[1m"
readonly COLOR_GREEN="\033[32m"
readonly COLOR_YELLOW="\033[33m"
readonly COLOR_RED="\033[31m"
readonly COLOR_CYAN="\033[36m"
readonly COLOR_BLUE="\033[34m"

# Default timeouts in seconds
readonly DEFAULT_CMD_TIMEOUT=30
readonly DEFAULT_NET_TIMEOUT=15
readonly DEFAULT_SSH_TIMEOUT=30

# Logging functions
log_info() {
    printf "${COLOR_GREEN}[INFO]${COLOR_RESET} %s\n" "$*"
}

log_success() {
    printf "${COLOR_GREEN}[SUCCESS]${COLOR_RESET} %s\n" "$*"
}

log_step() {
    printf "${COLOR_CYAN}===> %s${COLOR_RESET}\n" "$*"
}

log_warn() {
    printf "${COLOR_YELLOW}[WARN]${COLOR_RESET} %s\n" "$*" >&2
}

log_error() {
    printf "${COLOR_RED}[ERROR]${COLOR_RESET} %s\n" "$*" >&2
}

die() {
    log_error "$*"
    exit 1
}

# Millisecond-precision backup handler (Rule 8 compliant)
# Format: <filename>.bak.YYYYMMDD_HHMMSS_mmm
backup_file() {
    local target="$1"
    if [[ ! -f "$target" ]]; then
        return 0
    fi

    local ts
    ts=$(date +%Y%m%d_%H%M%S_%3N)
    local backup_target="${target}.bak.${ts}"

    cp -p "$target" "$backup_target"
    log_info "Created backup: ${backup_target}"
}

create_backup() {
    backup_file "$@"
}

# Run command with explicit timeout (Rule 1 compliant)
run_with_timeout() {
    local timeout_secs="$1"
    shift
    timeout "${timeout_secs}s" "$@"
}

# Ensure directory exists with given permissions
ensure_dir() {
    local dir="$1"
    local mode="${2:-0755}"
    if [[ ! -d "$dir" ]]; then
        mkdir -p "$dir"
        chmod "$mode" "$dir"
    fi
}
