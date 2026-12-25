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
load_config "${SCRIPT_DIR}/../config/supabase-stack.conf.example"
if [[ -n "${DEV_HOST:-}" && (-n "${STAGE_HOST:-}" || -n "${PROD_HOST:-}") ]]; then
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

# 7. Test direct TARGET_PORT resolution from DEV_PORT / STAGE_PORT / PROD_PORT
echo -n "Test 7: Direct TARGET_PORT resolution... "
DEV_PORT="22222"
resolve_env "dev"
if [[ "$TARGET_PORT" != "22222" ]]; then
    echo "FAIL (Expected TARGET_PORT=22222, got $TARGET_PORT)"
    exit 1
fi
# shellcheck disable=SC2034 # Fixture consumed by resolve_env in lib/config.sh
DEV_PORT="22"
resolve_env "dev"
if [[ "$TARGET_PORT" != "22" ]]; then
    echo "FAIL (Expected TARGET_PORT=22, got $TARGET_PORT)"
    exit 1
fi
echo "PASS (PORT=$TARGET_PORT)"

# 8. Test config example template invariants (single immutable *_PORT per env, no hardening/monitoring)
echo -n "Test 8: Template invariants (single *_PORT per env, zero hardening/monitoring)... "
example_file="${SCRIPT_DIR}/../config/supabase-stack.conf.example"
if grep -q "^SSH_PORT=" "$example_file" ||
    grep -qE "^(DEV|STAGE|PROD)_(SSH_DEFAULT_PORT|SSH_CUSTOM_PORT|DEPLOYED)=" "$example_file" ||
    grep -qE "^(SERVER_PROFILE|MONITORING_ENGINE|TELEGRAM_BOT_TOKEN)=" "$example_file"; then
    echo "FAIL (Legacy hardening, monitoring, or port migration variables found in example config!)"
    exit 1
fi
if grep -q "^DEV_PORT=" "$example_file" &&
    grep -q "^STAGE_PORT=" "$example_file" &&
    grep -q "^PROD_PORT=" "$example_file"; then
    echo "PASS"
else
    echo "FAIL (Missing DEV_PORT, STAGE_PORT, or PROD_PORT in example config!)"
    exit 1
fi

echo "All configuration tests passed successfully!"
