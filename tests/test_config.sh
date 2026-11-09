#!/usr/bin/env bash
# ==============================================================================
# tests/test_config.sh - Configuration loader and environment resolver tests
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/config.sh
source "${SCRIPT_DIR}/../lib/config.sh"

echo "=== Running Configuration Tests ==="

# 1. Test loading valid config file
echo -n "Test 1: Load active configuration... "
load_config "${SCRIPT_DIR}/../config/supabase-stack.conf"
if [[ -n "${DEV_HOST:-}" && ( -n "${STAGE_HOST:-}" || -n "${PROD_HOST:-}" ) ]]; then
    echo "PASS"
else
    echo "FAIL"
    exit 1
fi

# 2. Test resolving dev environment
echo -n "Test 2: Resolve 'dev' profile... "
resolve_env "dev"
if [[ "$TARGET_HOST" == "$DEV_HOST" && "$TARGET_DOMAIN" == "$DEV_DOMAIN" && "$TARGET_SSL_MODE" == "self-signed" ]]; then
    echo "PASS"
else
    echo "FAIL (Unexpected values: HOST=$TARGET_HOST, DOMAIN=$TARGET_DOMAIN)"
    exit 1
fi

# 3. Test resolving stage environment (default direct connection)
echo -n "Test 3: Resolve 'stage' profile direct mode... "
STAGE_HOST="${STAGE_HOST:-198.51.100.25}"
STAGE_USER="${STAGE_USER:-ubuntu}"
STAGE_DOMAIN="${STAGE_DOMAIN:-stage.example.com}"
export CLI_USE_JUMP=0
resolve_env "stage"
if [[ "$TARGET_HOST" == "$STAGE_HOST" && "$TARGET_DOMAIN" == "$STAGE_DOMAIN" && -z "$TARGET_JUMP_HOST" ]]; then
    echo "PASS"
else
    echo "FAIL (Unexpected values: HOST=$TARGET_HOST, DOMAIN=$TARGET_DOMAIN, JUMP=$TARGET_JUMP_HOST)"
    exit 1
fi

# 3b. Test resolving environment with jump host flag
echo -n "Test 3b: Resolve profile with jump host flag... "
_saved_jump_host="${JUMP_HOST:-}"
JUMP_HOST="bastion.test.local"
export CLI_USE_JUMP=1
resolve_env "stage"
expected_jump="bastion.test.local"
if [[ "$TARGET_HOST" == "$STAGE_HOST" && "$TARGET_DOMAIN" == "$STAGE_DOMAIN" && "$TARGET_JUMP_HOST" == "$expected_jump" && "$TARGET_USE_JUMP" == "true" ]]; then
    echo "PASS (JUMP_SPEC=$TARGET_JUMP_SPEC)"
else
    echo "FAIL (Unexpected jump values: JUMP=$TARGET_JUMP_HOST, EXPECTED=$expected_jump, USE_JUMP=$TARGET_USE_JUMP)"
    exit 1
fi

# 3c. Test self-jump prevention when jump host matches target host
echo -n "Test 3c: Prevent self-jump when jump host matches target host... "
JUMP_HOST="$STAGE_HOST"
resolve_env "stage"
if [[ "$TARGET_USE_JUMP" == "false" && -z "${TARGET_JUMP_HOST:-}" ]]; then
    echo "PASS"
else
    echo "FAIL (Expected self-jump to be disabled, got TARGET_USE_JUMP=$TARGET_USE_JUMP)"
    exit 1
fi
JUMP_HOST="$_saved_jump_host"
unset _saved_jump_host
unset CLI_USE_JUMP

# 4. Test error handling for invalid environment
echo -n "Test 4: Reject invalid environment... "
if (resolve_env "nonexistent" 2>/dev/null); then
    echo "FAIL (should have rejected invalid environment)"
    exit 1
else
    echo "PASS"
fi

# 5. Test resolving dev SMTP configuration
echo -n "Test 5: Resolve dev SMTP configuration... "
resolve_env "dev"
expected_dev_port="${DEV_SMTP_PORT:-$SMTP_PORT}"
expected_dev_host="${DEV_SMTP_HOST:-$SMTP_HOST}"
if [[ "$TARGET_SMTP_PORT" == "$expected_dev_port" && "$TARGET_SMTP_HOST" == "$expected_dev_host" ]]; then
    echo "PASS"
else
    echo "FAIL (Unexpected SMTP: HOST=$TARGET_SMTP_HOST, PORT=$TARGET_SMTP_PORT)"
    exit 1
fi

# 6. Test resolving stage SMTP configuration
echo -n "Test 6: Resolve stage SMTP configuration... "
resolve_env "stage"
expected_stage_port="${STAGE_SMTP_PORT:-$SMTP_PORT}"
expected_stage_host="${STAGE_SMTP_HOST:-$SMTP_HOST}"
if [[ "$TARGET_SMTP_PORT" == "$expected_stage_port" && "$TARGET_SMTP_HOST" == "$expected_stage_host" ]]; then
    echo "PASS"
else
    echo "FAIL (Unexpected SMTP: HOST=$TARGET_SMTP_HOST, PORT=$TARGET_SMTP_PORT)"
    exit 1
fi

# 7. Test resolving default and custom SSH ports
echo -n "Test 7: Resolve default and custom SSH ports... "
resolve_env "dev"
if [[ -n "${TARGET_SSH_DEFAULT_PORT:-}" && -n "${TARGET_SSH_CUSTOM_PORT:-}" ]]; then
    echo "PASS (DEFAULT=$TARGET_SSH_DEFAULT_PORT, CUSTOM=$TARGET_SSH_CUSTOM_PORT)"
else
    echo "FAIL (TARGET_SSH_DEFAULT_PORT or TARGET_SSH_CUSTOM_PORT not resolved)"
    exit 1
fi

# 8. Test TARGET_PORT resolution via DEPLOYED flag
echo -n "Test 8: Port resolution via DEPLOYED flag... "
DEV_DEPLOYED="false"
resolve_env "dev"
if [[ "$TARGET_PORT" != "$TARGET_SSH_DEFAULT_PORT" ]]; then
    echo "FAIL (DEV_DEPLOYED=false expected $TARGET_SSH_DEFAULT_PORT, got $TARGET_PORT)"
    exit 1
fi
DEV_DEPLOYED="true"
resolve_env "dev"
if [[ "$TARGET_PORT" != "$TARGET_SSH_CUSTOM_PORT" ]]; then
    echo "FAIL (DEV_DEPLOYED=true expected $TARGET_SSH_CUSTOM_PORT, got $TARGET_PORT)"
    exit 1
fi
unset DEV_DEPLOYED
echo "PASS"

# 9. Test config example template invariants (no global SSH_PORT, only 2 port vars per machine)
echo -n "Test 9: Template invariants (zero global SSH_PORT, 2 port vars per machine)... "
example_file="${SCRIPT_DIR}/../config/supabase-stack.conf.example"
if grep -q "^SSH_PORT=" "$example_file"; then
    echo "FAIL (Global SSH_PORT found in example config!)"
    exit 1
fi
if grep -q "^DEV_PORT=" "$example_file" || grep -q "^STAGE_PORT=" "$example_file" || grep -q "^PROD_PORT=" "$example_file"; then
    echo "FAIL (Legacy *_PORT variable found in example config!)"
    exit 1
fi
if grep -q "^DEV_DEPLOYED=" "$example_file" && grep -q "^STAGE_DEPLOYED=" "$example_file" && grep -q "^PROD_DEPLOYED=" "$example_file"; then
    echo "PASS"
else
    echo "FAIL (Missing *_DEPLOYED flags in example config!)"
    exit 1
fi

# 10. Test update_config_deployed_flag & update_config_ssh_port
echo -n "Test 10: update_config_deployed_flag & update_config_ssh_port... "
tmp_cfg=$(mktemp /tmp/supa_test_cfg_XXXXXX)
echo "DEV_DEPLOYED=\"false\"" > "$tmp_cfg"
ACTIVE_CONFIG_FILE="$tmp_cfg"
update_config_deployed_flag "dev" "true"
if grep -q 'DEV_DEPLOYED="true"' "$tmp_cfg"; then
    update_config_ssh_port "dev" "22222"
    rm -f "$tmp_cfg" "${tmp_cfg}.bak."*
    echo "PASS"
else
    echo "FAIL: Expected DEV_DEPLOYED=\"true\" in config"
    rm -f "$tmp_cfg" "${tmp_cfg}.bak."*
    exit 1
fi

echo "All configuration tests passed successfully!"
