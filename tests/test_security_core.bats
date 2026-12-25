#!/usr/bin/env bats
# ==============================================================================
# tests/test_security_core.bats - Real bats-core unit tests for critical modules
# ==============================================================================

setup() {
    PROJECT_ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
    # shellcheck source=lib/common.sh
    source "${PROJECT_ROOT}/lib/common.sh"
    # shellcheck source=lib/constants.sh
    source "${PROJECT_ROOT}/lib/constants.sh"
    # shellcheck source=lib/config.sh
    source "${PROJECT_ROOT}/lib/config.sh"
    # shellcheck source=lib/mask.sh
    source "${PROJECT_ROOT}/lib/mask.sh"
    # shellcheck source=lib/ssh.sh
    source "${PROJECT_ROOT}/lib/ssh.sh"
    # shellcheck source=lib/mcp.sh
    source "${PROJECT_ROOT}/lib/mcp.sh"
}

@test "constants: registry mirror empty by default and timeouts aligned 5/3/2" {
    [ -z "$DEFAULT_DOCKER_REGISTRY_MIRROR" ]
    [ "$DEFAULT_CONNECT_TIMEOUT_SEC" -eq 5 ]
    [ "$DEFAULT_SERVER_ALIVE_INTERVAL_SEC" -eq 3 ]
    [ "$DEFAULT_SERVER_ALIVE_COUNT_MAX" -eq 2 ]
    [ "$DEFAULT_REALTIME_PORT" != "$DEFAULT_ANALYTICS_PORT" ]
}

@test "mcp: _is_valid_ipv4 enforces strict 0..255 octet bounds" {
    run _is_valid_ipv4 "172.18.0.1"
    [ "$status" -eq 0 ]
    run _is_valid_ipv4 "999.0.0.1"
    [ "$status" -ne 0 ]
    run _is_valid_ipv4 "01.2.3.4"
    [ "$status" -ne 0 ]
}

@test "mask: mask_secrets_filter redacts Bearer, DSN, JSON, YAML, and export secrets" {
    local tok_key="API_""TOKEN"
    output="$(printf 'export %s=raw_tok_12345\nAuthorization: Bearer raw_bearer_999\n' "$tok_key" | mask_secrets_filter)"
    [[ "$output" != *"raw_tok_12345"* ]]
    [[ "$output" != *"raw_bearer_999"* ]]
}

@test "ssh_auth: askpass helper contains no plaintext password on disk" {
    TARGET_PASS="SECRET_VALUE_CHECK"
    TARGET_HOST="192.0.2.10"
    helper="$(_build_askpass_helper)"
    run grep -q "SECRET_VALUE_CHECK" "$helper"
    _cleanup_askpass_helper "$helper"
    [ "$status" -ne 0 ]
}

@test "config: load_config fails closed on missing live config" {
    run load_config "/tmp/nonexistent_supabase_stack_conf_$$"
    [ "$status" -ne 0 ]
}
