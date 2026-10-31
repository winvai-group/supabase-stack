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
if [[ -n "${DEV_HOST:-}" && -n "${STAGE_HOST:-}" ]]; then
    echo "PASS"
else
    echo "FAIL"
    exit 1
fi

# 2. Test resolving dev environment
echo -n "Test 2: Resolve 'dev' profile... "
resolve_env "dev"
if [[ "$TARGET_HOST" == "$DEV_HOST" && "$TARGET_DOMAIN" == "dev.supabase.local" && "$TARGET_SSL_MODE" == "self-signed" ]]; then
    echo "PASS"
else
    echo "FAIL (Unexpected values: HOST=$TARGET_HOST, DOMAIN=$TARGET_DOMAIN)"
    exit 1
fi

# 3. Test resolving stage environment
echo -n "Test 3: Resolve 'stage' profile... "
resolve_env "stage"
if [[ "$TARGET_HOST" == "$STAGE_HOST" && "$TARGET_DOMAIN" == "stage.winvai.ru" && -n "$TARGET_JUMP_HOST" ]]; then
    echo "PASS"
else
    echo "FAIL (Unexpected values: HOST=$TARGET_HOST, DOMAIN=$TARGET_DOMAIN, JUMP=$TARGET_JUMP_HOST)"
    exit 1
fi

# 4. Test error handling for invalid environment
echo -n "Test 4: Reject invalid environment... "
if (resolve_env "nonexistent" 2>/dev/null); then
    echo "FAIL (should have rejected invalid environment)"
    exit 1
else
    echo "PASS"
fi

echo "All configuration tests passed successfully!"
