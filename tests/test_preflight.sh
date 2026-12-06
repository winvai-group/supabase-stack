#!/usr/bin/env bash
# ==============================================================================
# tests/test_preflight.sh - Unit tests for constants and pre-flight validation
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# shellcheck source=lib/common.sh
source "${PROJECT_ROOT}/lib/common.sh"
# shellcheck source=lib/constants.sh
source "${PROJECT_ROOT}/lib/constants.sh"
# shellcheck source=lib/preflight.sh
source "${PROJECT_ROOT}/lib/preflight.sh"

echo "=== Running Constants & Pre-Flight Validation Tests ==="

# 1. Test presence and validity of protocol ports
echo -n "Test 1: Standard protocol ports constants... "
if [[ "${DEFAULT_SSH_PORT}" -eq 22 &&
    "${DEFAULT_HTTP_PORT}" -eq 80 &&
    "${DEFAULT_HTTPS_PORT}" -eq 443 &&
    "${DEFAULT_MCP_LOCAL_PORT}" -eq 8000 &&
    "${DEFAULT_TEMPLATES_PORT}" -eq 8088 &&
    "${DEFAULT_POSTGRES_PORT}" -eq 5432 &&
    "${DEFAULT_POOLER_PORT}" -eq 6543 ]]; then
    echo "PASS"
else
    echo "FAIL: Standard port constants missing or incorrect"
    exit 1
fi

# 2. Test operational timeouts constants
echo -n "Test 2: Operational timeout constants... "
if [[ "${DEFAULT_CONNECT_TIMEOUT_SEC}" -gt 0 &&
    "${DEFAULT_COMMAND_TIMEOUT_SEC}" -gt 0 &&
    "${DEFAULT_OPERATION_TIMEOUT_SEC}" -gt 0 &&
    "${DEFAULT_PROBE_TIMEOUT_SEC}" -gt 0 ]]; then
    echo "PASS"
else
    echo "FAIL: Operational timeouts invalid"
    exit 1
fi

# 3. Test URL catalog & OS support constants
echo -n "Test 3: External URL catalog & Ubuntu OS policy constants... "
if [[ -n "${URL_DOCKER_GPG_UBUNTU}" &&
    "${SUPPORTED_OS_ID}" == "ubuntu" &&
    "${SUPPORTED_OS_VERSIONS}" == "24.04 26.04" &&
    -n "${URL_AWS_CLI_V2}" &&
    -n "${URL_SUPABASE_UPSTREAM}" &&
    -n "${URL_SUPABASE_WEB}" ]]; then
    echo "PASS"
else
    echo "FAIL: External URL or supported OS definitions incomplete"
    exit 1
fi

# 4. Test pre-flight check function definition
echo -n "Test 4: preflight_check_urls function presence... "
if declare -f preflight_check_urls >/dev/null && declare -f validate_external_url >/dev/null; then
    echo "PASS"
else
    echo "FAIL: Preflight functions not exported"
    exit 1
fi

# 5. Test CLI help includes check-urls command
echo -n "Test 5: CLI help output includes check-urls command... "
help_out="$("${PROJECT_ROOT}/bin/supabase-stack" --help)"
if echo "$help_out" | grep -q "check-urls"; then
    echo "PASS"
else
    echo "FAIL: check-urls not documented in CLI help"
    exit 1
fi

echo "All constants and pre-flight unit tests passed successfully!"
