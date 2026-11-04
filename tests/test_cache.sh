#!/usr/bin/env bash
# ==============================================================================
# tests/test_cache.sh - SSL Certificate & Container Image Cache Tests
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="${SCRIPT_DIR}/../bin/supabase-stack"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/../lib/common.sh"
# shellcheck source=lib/config.sh
source "${SCRIPT_DIR}/../lib/config.sh"
# shellcheck source=lib/cache_certs.sh
source "${SCRIPT_DIR}/../lib/cache_certs.sh"
# shellcheck source=lib/cache_images.sh
source "${SCRIPT_DIR}/../lib/cache_images.sh"

echo "=== Running Cache & Optimization Tests ==="

load_config "${SCRIPT_DIR}/../config/supabase-stack.conf"

# 1. Test Git ignore policy for cache directory
echo -n "Test 1: Git ignore policy for cache directory... "
if git check-ignore -q "${SCRIPT_DIR}/../cache/certs/stage/letsencrypt-certs.tar.gz" 2>/dev/null && \
   git check-ignore -q "${SCRIPT_DIR}/../cache/images/test.tar" 2>/dev/null; then
    echo "PASS"
else
    echo "FAIL (cache files must be ignored by git)"
    exit 1
fi

# 2. Test SSL Certificate Cache validity check
echo -n "Test 2: SSL Certificate cache detection... "
resolve_env "stage"
stage_cert_dir="${SCRIPT_DIR}/../cache/certs/stage"
stage_cert_archive="${stage_cert_dir}/letsencrypt-certs.tar.gz"
if [[ ! -f "$stage_cert_archive" ]] || ! is_cert_cache_valid "stage"; then
    mkdir -p "$stage_cert_dir"
    tar_tmp="$(mktemp -d)"
    openssl req -x509 -newkey rsa:2048 -nodes -keyout "${tar_tmp}/privkey.pem" -out "${tar_tmp}/fullchain.pem" -days 30 -subj "/CN=${STAGE_DOMAIN:-stage.example.com}" 2>/dev/null
    cp "${tar_tmp}/fullchain.pem" "${tar_tmp}/cert.pem"
    tar -czf "$stage_cert_archive" -C "$tar_tmp" privkey.pem fullchain.pem cert.pem
    rm -rf "$tar_tmp"
fi
if is_cert_cache_valid "stage"; then
    echo "PASS"
else
    echo "FAIL (Valid stage certificate was expected in cache)"
    exit 1
fi

# 3. Test CLI cert-status output
echo -n "Test 3: CLI cert-status output... "
cert_status_out=$("$BIN" -e stage cert-status)
if echo "$cert_status_out" | grep -q "SSL Certificate Cache Status" && \
   echo "$cert_status_out" | grep -q "VALID (Active & Unexpired)"; then
    echo "PASS"
else
    echo "FAIL (Unexpected cert-status output)"
    exit 1
fi

# 4. Test image name sanitization
echo -n "Test 4: Image name sanitization... "
sanitized=$(sanitize_image_name "supabase/postgres:17.6.1.136")
if [[ "$sanitized" == "supabase_postgres_17.6.1.136" ]]; then
    echo "PASS"
else
    echo "FAIL (Expected 'supabase_postgres_17.6.1.136', got '$sanitized')"
    exit 1
fi

# 5. Test CLI image-status output
echo -n "Test 5: CLI image-status output... "
img_status_out=$("$BIN" -e dev image-status)
if echo "$img_status_out" | grep -q "Container Image Cache Status"; then
    echo "PASS"
else
    echo "FAIL (Unexpected image-status output)"
    exit 1
fi

# 6. Test caching commands documented in help
echo -n "Test 6: Caching commands in help output... "
help_out=$("$BIN" --help)
if echo "$help_out" | grep -q "backup-certs" && \
   echo "$help_out" | grep -q "restore-certs" && \
   echo "$help_out" | grep -q "cache-images" && \
   echo "$help_out" | grep -q "update-images"; then
    echo "PASS"
else
    echo "FAIL (Caching commands missing from help)"
    exit 1
fi

echo "All cache tests passed successfully!"
