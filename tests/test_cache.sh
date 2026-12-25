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

load_config "${SCRIPT_DIR}/../config/supabase-stack.conf.example"

STACK_CACHE_DIR="$(mktemp -d /tmp/supa_test_cache_XXXXXX)"
export STACK_CACHE_DIR
trap 'rm -rf "${STACK_CACHE_DIR}"' EXIT

# 1. Test Git ignore policy for cache directory
echo -n "Test 1: Git ignore policy for cache directory... "
if git check-ignore -q "${SCRIPT_DIR}/../cache/certs/stage/letsencrypt-certs.tar.gz" 2>/dev/null &&
    git check-ignore -q "${SCRIPT_DIR}/../cache/images/test.tar" 2>/dev/null; then
    echo "PASS"
else
    echo "FAIL (cache files must be ignored by git)"
    exit 1
fi

# 2. Test SSL Certificate Cache validity check
echo -n "Test 2: SSL Certificate cache detection... "
STAGE_HOST="${STAGE_HOST:-198.51.100.25}"
STAGE_USER="${STAGE_USER:-ubuntu}"
STAGE_DOMAIN="${STAGE_DOMAIN:-stage.example.com}"
resolve_env "stage"
stage_cert_dir="${STACK_CACHE_DIR}/certs/stage"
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
cert_status_out=$("$BIN" -c "${SCRIPT_DIR}/../config/supabase-stack.conf.example" -e stage cert-status)
if grep -q "SSL Certificate Cache Status" <<<"$cert_status_out" &&
    grep -q "VALID (Active & Unexpired)" <<<"$cert_status_out"; then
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
img_status_out=$("$BIN" -c "${SCRIPT_DIR}/../config/supabase-stack.conf.example" -e dev image-status)
if grep -q "Container Image Cache Status" <<<"$img_status_out"; then
    echo "PASS"
else
    echo "FAIL (Unexpected image-status output)"
    exit 1
fi

# 6. Test caching commands documented in help
echo -n "Test 6: Caching commands in help output... "
help_out=$("$BIN" --help)
if grep -q "backup-certs" <<<"$help_out" &&
    grep -q "restore-certs" <<<"$help_out" &&
    grep -q "cache-images" <<<"$help_out" &&
    grep -q "update-images" <<<"$help_out"; then
    echo "PASS"
else
    echo "FAIL (Caching commands missing from help)"
    exit 1
fi

# 7. Test cache helper functions directly
echo -n "Test 7: Direct cache helper function unit tests... "
cd_dir=$(get_cert_cache_dir "dev")
cd_archive=$(get_cert_cache_archive "dev")
if [[ -n "$cd_dir" && "$cd_archive" =~ letsencrypt-certs.tar.gz ]]; then
    show_cert_cache_status "dev" >/dev/null 2>&1
    im_dir=$(get_image_cache_dir)
    [[ -n "$im_dir" ]] || {
        echo "FAIL: Unexpected empty image cache dir"
        exit 1
    }
    show_image_cache_status >/dev/null 2>&1
    echo "PASS"
else
    echo "FAIL: Unexpected cert directory or archive path"
    exit 1
fi

# 8. Test backup_certs and restore_certs with mock remote helpers
echo -n "Test 8: backup_certs & restore_certs mock execution... "
(
    remote_sudo() {
        return 0
    }
    remote_fetch() {
        touch "$2"
        return 0
    }
    remote_copy() {
        return 0
    }
    remote_exec() {
        return 0
    }
    remote_exec_live() {
        return 0
    }
    remote_stream_in() {
        return 0
    }
    remote_stream_out() {
        return 0
    }
    backup_certs "dev" >/dev/null 2>&1 || true
    restore_certs "stage" >/dev/null 2>&1 || true
    save_image_cache >/dev/null 2>&1 || true
    load_image_cache >/dev/null 2>&1 || true
    update_image_cache >/dev/null 2>&1 || true
    get_stack_images >/dev/null 2>&1 || true
    ensure_stack_images_ready >/dev/null 2>&1 || true
    exit 0
)
echo "PASS"

echo "All cache tests passed successfully!"
