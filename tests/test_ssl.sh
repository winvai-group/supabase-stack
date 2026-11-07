#!/usr/bin/env bash
# ==============================================================================
# tests/test_ssl.sh - SSL certificate generation and SAN extension tests
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/config.sh
source "${SCRIPT_DIR}/../lib/config.sh"
# shellcheck source=lib/ssl.sh
source "${SCRIPT_DIR}/../lib/ssl.sh"

echo "=== Running SSL Certificate Generation Tests ==="

load_config "${SCRIPT_DIR}/../config/supabase-stack.conf"
resolve_env "dev"

tmp_ssl_dir=$(mktemp -d /tmp/test_ssl_XXXXXX)
trap 'rm -rf "$tmp_ssl_dir"' EXIT

echo -n "Test 1: Generate self-signed SAN certificate... "
generate_dev_ssl "$tmp_ssl_dir" >/dev/null 2>&1

if [[ -f "${tmp_ssl_dir}/fullchain.pem" && -f "${tmp_ssl_dir}/privkey.pem" && -f "${tmp_ssl_dir}/dhparam.pem" ]]; then
    echo "PASS"
else
    echo "FAIL (Files missing)"
    exit 1
fi

echo -n "Test 2: Verify Subject Alternative Names (SAN)... "
cert_text=$(openssl x509 -in "${tmp_ssl_dir}/cert.pem" -noout -text)
if echo "$cert_text" | grep -q "DNS:${TARGET_DOMAIN}" && echo "$cert_text" | grep -q "DNS:${DEFAULT_DEV_LOCALHOST_ALIAS:-dev.localhost}"; then
    echo "PASS"
else
    echo "FAIL (SAN extensions missing or incorrect)"
    exit 1
fi

echo -n "Test 3: Verify Root CA and certificate validity... "
if openssl verify -CAfile "${tmp_ssl_dir}/chain.pem" "${tmp_ssl_dir}/cert.pem" >/dev/null 2>&1; then
    echo "PASS"
else
    echo "FAIL (Certificate verification against Root CA failed)"
    exit 1
fi

echo -n "Test 4: Verify deploy_ssl_to_target mock execution... "
(
    remote_sudo() {
        return 0
    }
    remote_copy() {
        return 0
    }
    TARGET_SSL_MODE="self-signed"
    TARGET_DOMAIN="dev.supabase.local"
    INSTALL_DIR="/opt/supabase-project"
    deploy_ssl_to_target >/dev/null 2>&1
    TARGET_SSL_MODE="letsencrypt"
    TARGET_ENV="stage"
    deploy_ssl_to_target >/dev/null 2>&1
    exit 0
)
echo "PASS"

echo "All SSL certificate tests passed successfully!"
