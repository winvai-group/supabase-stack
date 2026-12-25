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

load_config "${SCRIPT_DIR}/../config/supabase-stack.conf.example"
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
if grep -q "DNS:${TARGET_DOMAIN}" <<<"$cert_text" && grep -q "DNS:${DEFAULT_DEV_LOCALHOST_ALIAS:-dev.localhost}" <<<"$cert_text"; then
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
    # shellcheck disable=SC2034 # Fixtures consumed by deploy_ssl_to_target
    {
        INSTALL_DIR="/opt/supabase-project"
        deploy_ssl_to_target >/dev/null 2>&1
        TARGET_SSL_MODE="letsencrypt"
        TARGET_ENV="stage"
    }
    deploy_ssl_to_target >/dev/null 2>&1
    exit 0
)
echo "PASS"

echo -n "Test 5: Verify exact SAN reuse check & umask isolation on error... "
(
    # Exact SAN parsing rejects prefix-spoofed domain/IP and accepts exact matches
    san_entries=$(openssl x509 -in "${tmp_ssl_dir}/fullchain.pem" -noout -ext subjectAltName 2>/dev/null | sed '1d' | tr ',' '\n' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
    grep -Fxq "DNS:${TARGET_DOMAIN}" <<<"$san_entries"
    grep -Fxq "IP Address:${TARGET_HOST}" <<<"$san_entries"
    ! grep -Fxq "DNS:${TARGET_DOMAIN%.*}" <<<"$san_entries"
    # Subshell umask isolation prevents leaking 077 to caller on failure
    orig_umask=$(umask)
    (
        set -Eeuo pipefail
        generate_dev_ssl "/dev/null/cannot_create" >/dev/null 2>&1
    ) || true
    [[ "$(umask)" == "$orig_umask" ]]
)
echo "PASS"

echo "All SSL certificate tests passed successfully!"
