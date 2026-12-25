#!/usr/bin/env bash
# ==============================================================================
# tests/test_docker.sh - Automated unit tests for lib/docker.sh dispatchers
# Target: POSIX.1-2024 / Bash 5.1+
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# shellcheck source=lib/common.sh
source "${PROJECT_ROOT}/lib/common.sh"
# shellcheck source=lib/constants.sh
source "${PROJECT_ROOT}/lib/constants.sh"
# shellcheck source=lib/config.sh
source "${PROJECT_ROOT}/lib/config.sh"
# shellcheck source=lib/docker.sh
source "${PROJECT_ROOT}/lib/docker.sh"

echo "=== Running lib/docker.sh Unit Tests ==="

load_config "${PROJECT_ROOT}/config/supabase-stack.conf.example"
resolve_env "dev"
# shellcheck disable=SC2034 # Fixture consumed by sourced lib/docker.sh
INSTALL_DIR="/opt/supabase-project"

# 1. Test check_docker_present with mock remote_exec
echo -n "Test 1: check_docker_present mock execution... "
(
    remote_exec() {
        local cmd="$1"
        if grep -q "command -v docker" <<<"$cmd"; then
            return 0
        fi
        return 1
    }
    if check_docker_present; then
        exit 0
    else
        exit 1
    fi
)
echo "PASS"

# 2. Test run_docker_compose with mock remote_exec
echo -n "Test 2: run_docker_compose command construction... "
(
    remote_exec() {
        local cmd="$1"
        if grep -q "docker compose ps" <<<"$cmd"; then
            echo "MATCH_OK"
            return 0
        fi
        return 1
    }
    out=$(run_docker_compose ps)
    if [[ "$out" == "MATCH_OK" ]]; then
        exit 0
    fi
    exit 1
)
echo "PASS"

# 3. Test run_upstream dispatch delegation
echo -n "Test 3: run_upstream dispatch delegation... "
(
    upstream_run() {
        local subcmd="$1"
        if [[ "$subcmd" == "status" ]]; then
            echo "DELEGATED_OK"
            return 0
        fi
        return 1
    }
    out=$(run_upstream status)
    if [[ "$out" == "DELEGATED_OK" ]]; then
        exit 0
    fi
    exit 1
)
echo "PASS"

echo "All lib/docker.sh tests passed successfully!"
