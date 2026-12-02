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

# shellcheck source=lib/upstream.sh
source "$(dirname "${BASH_SOURCE[0]}")/upstream.sh"

# Run upstream run.sh command on target environment (delegates to upstream_run in lib/upstream.sh)
run_upstream() {
    upstream_run "$@"
}

# Run raw docker compose command on target environment
run_docker_compose() {
    local args=("$@")
    local quoted_args
    quoted_args="$(printf '%q ' "${args[@]}")"
    local full_cmd="cd '${INSTALL_DIR}' && docker compose ${quoted_args}"
    remote_exec "$full_cmd" "${DEFAULT_OPERATION_TIMEOUT_SEC:-60}"
}

# Check docker engine and compose status on target environment
check_docker_present() {
    remote_exec "command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1" "${DEFAULT_CONNECT_TIMEOUT_SEC:-5}"
}
