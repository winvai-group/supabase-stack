#!/usr/bin/env bash
# ==============================================================================
# lib/docker.sh - Docker and native upstream run.sh command dispatcher
# ==============================================================================

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"

# Run upstream run.sh command on target environment
run_upstream() {
    local cmd="$1"
    shift
    local args=("$@")

    log_step "Dispatching upstream run.sh '${cmd}' on ${TARGET_USER}@${TARGET_HOST}:${INSTALL_DIR}"

    local full_cmd="cd '${INSTALL_DIR}' && sh run.sh ${cmd}"
    if [[ ${#args[@]} -gt 0 ]]; then
        full_cmd+=" $(printf '%q ' "${args[@]}")"
    fi

    # Determine command timeout based on action
    local timeout_secs="$DEFAULT_SSH_TIMEOUT"
    case "$cmd" in
        pull)
            timeout_secs="${DEFAULT_PULL_TIMEOUT_SEC:-1800}"
            ;;
        start|up|restart|recreate)
            timeout_secs="${DEFAULT_START_TIMEOUT_SEC:-600}"
            ;;
        logs)
            timeout_secs="${DEFAULT_HARDEN_TIMEOUT_SEC:-60}"
            ;;
    esac

    remote_exec "$full_cmd" "$timeout_secs"
}

# Run raw docker compose command on target environment
run_docker_compose() {
    local args=("$@")
    local full_cmd="cd '${INSTALL_DIR}' && docker compose $(printf '%q ' "${args[@]}")"
    remote_exec "$full_cmd" "${DEFAULT_HARDEN_TIMEOUT_SEC:-60}"
}

# Check docker engine and compose status on target environment
check_docker_present() {
    remote_exec "command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1" "${DEFAULT_CONNECT_TIMEOUT_SEC:-5}"
}
