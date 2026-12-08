#!/usr/bin/env bash
# ==============================================================================
# lib/ssl.sh - SSL / TLS certificate manager (Self-Signed Dev & Let's Encrypt)
# ==============================================================================

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"
# shellcheck source=lib/cache_certs.sh
source "$(dirname "${BASH_SOURCE[0]}")/cache_certs.sh"

# Generate cryptographically secure self-signed SAN certificates for Dev
generate_dev_ssl() {
    local domain="$TARGET_DOMAIN"
    local host_ip="$TARGET_HOST"
    local output_dir="$1"

    local ca_days="${DEFAULT_DEV_CA_EXPIRY_DAYS:-3650}"
    local cert_days="${DEFAULT_DEV_CERT_EXPIRY_DAYS:-365}"
    local rsa_bits="${DEFAULT_RSA_KEY_SIZE:-2048}"
    local loopback_ip="${DEFAULT_LOOPBACK_IP:-127.0.0.1}"
    local dev_localhost="${DEFAULT_DEV_LOCALHOST_ALIAS:-dev.localhost}"
    local dir_mode_sec="${DIR_MODE_SECURE:-0700}"
    local file_mode_sec="${FILE_MODE_SECURE:-0600}"

    log_step "Generating cryptographically secure self-signed SSL certificate for ${domain}"
    ensure_dir "$output_dir" "$dir_mode_sec"

    local ca_key="${output_dir}/local-ca.key"
    local ca_crt="${output_dir}/local-ca.crt"
    local srv_key="${output_dir}/privkey.pem"
    local srv_csr="${output_dir}/server.csr"
    local srv_crt="${output_dir}/cert.pem"
    local fullchain="${output_dir}/fullchain.pem"
    local chain="${output_dir}/chain.pem"
    local dhparam="${output_dir}/dhparam.pem"

    # 1. Generate Root CA
    openssl req -x509 -new -nodes -sha256 -days "$ca_days" \
        -newkey "rsa:${rsa_bits}" \
        -keyout "$ca_key" \
        -out "$ca_crt" \
        -subj "/CN=Supabase-Dev-Local-Root-CA/O=Supabase-Stack" 2>/dev/null
    chmod "$file_mode_sec" "$ca_key"

    # 2. Generate Server Key & CSR
    openssl req -new -nodes -sha256 \
        -newkey "rsa:${rsa_bits}" \
        -keyout "$srv_key" \
        -out "$srv_csr" \
        -subj "/CN=${domain}/O=Supabase-Stack" 2>/dev/null
    chmod "$file_mode_sec" "$srv_key"

    # 3. Create OpenSSL ext file for SAN (Subject Alternative Names)
    local ext_file="${output_dir}/san.cnf"
    cat <<EOF >"$ext_file"
authorityKeyIdentifier=keyid,issuer
basicConstraints=CA:FALSE
keyUsage = digitalSignature, nonRepudiation, keyEncipherment, dataEncipherment
subjectAltName = @alt_names

[alt_names]
DNS.1 = ${domain}
DNS.2 = ${dev_localhost}
DNS.3 = localhost
IP.1 = ${host_ip}
IP.2 = ${loopback_ip}
EOF

    # 4. Sign Server Certificate with Root CA
    openssl x509 -req -sha256 -days "$cert_days" \
        -in "$srv_csr" \
        -CA "$ca_crt" \
        -CAkey "$ca_key" \
        -CAcreateserial \
        -out "$srv_crt" \
        -extfile "$ext_file" 2>/dev/null

    # 5. Build fullchain and chain
    cat "$srv_crt" "$ca_crt" >"$fullchain"
    cp "$ca_crt" "$chain"

    # 6. Generate RFC 7919 standard DH parameters with standard PEM header expected by nginx-certbot
    if ! openssl genpkey -genparam -algorithm DH -pkeyopt group:ffdhe2048 -out "$dhparam" 2>/dev/null; then
        openssl dhparam -out "$dhparam" "$rsa_bits" 2>/dev/null
    fi
    chmod "$file_mode_sec" "$dhparam"

    rm -f "$srv_csr" "$ext_file" "${output_dir}/local-ca.srl"
    log_info "Generated self-signed certificates successfully in ${output_dir}"
}

# Deploy certificates to target environment volume for Nginx
deploy_ssl_to_target() {
    local ssl_mode="$TARGET_SSL_MODE"
    local domain="$TARGET_DOMAIN"

    if [[ "$ssl_mode" == "self-signed" ]]; then
        log_step "Deploying self-signed certificates to remote host volume"
        local local_tmp
        local_tmp=$(mktemp -d /tmp/supa_ssl_XXXXXX)
        generate_dev_ssl "$local_tmp"

        # Prepare target directories on remote host
        remote_sudo "mkdir -p ${INSTALL_DIR}/volumes/proxy/nginx/certs/live/${domain} ${INSTALL_DIR}/volumes/proxy/nginx/certs/dhparams"
        remote_sudo "chown -R ${TARGET_USER}:${TARGET_USER} ${INSTALL_DIR}/volumes/proxy/nginx/certs"

        # Transfer certificates
        local file_mode_sec="${FILE_MODE_SECURE:-0600}"
        remote_copy "${local_tmp}/fullchain.pem" "${INSTALL_DIR}/volumes/proxy/nginx/certs/live/${domain}/fullchain.pem"
        remote_copy "${local_tmp}/privkey.pem" "${INSTALL_DIR}/volumes/proxy/nginx/certs/live/${domain}/privkey.pem"
        remote_copy "${local_tmp}/chain.pem" "${INSTALL_DIR}/volumes/proxy/nginx/certs/live/${domain}/chain.pem"
        remote_copy "${local_tmp}/dhparam.pem" "${INSTALL_DIR}/volumes/proxy/nginx/certs/dhparams/dhparam.pem"
        remote_sudo "chmod '${file_mode_sec}' '${INSTALL_DIR}/volumes/proxy/nginx/certs/live/${domain}/privkey.pem'" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}"

        # Synchronize certificates into docker volume supabase_nginx_letsencrypt for jonasal/nginx-certbot
        local sync_vol_script="
docker volume create supabase_nginx_letsencrypt >/dev/null 2>&1 || true
vol_path=\$(docker volume inspect supabase_nginx_letsencrypt --format '{{.Mountpoint}}' 2>/dev/null || true)
if [ -n \"\$vol_path\" ]; then
    mkdir -p \"\$vol_path/live/${domain}\" \"\$vol_path/dhparams\"
    cp -f '${INSTALL_DIR}/volumes/proxy/nginx/certs/live/${domain}/'* \"\$vol_path/live/${domain}/\" 2>/dev/null || true
    if [ ! -f \"\$vol_path/dhparams/dhparam.pem\" ] || ! grep -q 'END DH PARAMETERS' \"\$vol_path/dhparams/dhparam.pem\" 2>/dev/null; then
        cp -f '${INSTALL_DIR}/volumes/proxy/nginx/certs/dhparams/'* \"\$vol_path/dhparams/\" 2>/dev/null || true
    fi
    chmod '${file_mode_sec}' \"\$vol_path/live/${domain}/privkey.pem\" \"\$vol_path/dhparams/dhparam.pem\" 2>/dev/null || true
fi
"
        remote_sudo "$sync_vol_script" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}" || true

        # Save local copy of Root CA for easy Windows 11 installation
        cp -f "${local_tmp}/local-ca.crt" "$(dirname "${BASH_SOURCE[0]}")/../config/dev-root-ca.crt" 2>/dev/null || true

        rm -rf "$local_tmp"
        log_info "Dev SSL certificates deployed to ${INSTALL_DIR}/volumes/proxy/nginx/certs"
    else
        # Stage / Prod with Let's Encrypt: restore cached certs if valid to prevent ACME rate limits
        if [[ "${FORCE_CERT_RENEWAL:-0}" != "1" ]] && is_cert_cache_valid "${TARGET_ENV}"; then
            log_info "Valid SSL certificate cache found for ${domain}. Restoring to avoid Let's Encrypt rate limits..."
            restore_certs "${TARGET_ENV}" || true
        else
            log_info "SSL mode is '${ssl_mode}'. Let's Encrypt certbot will handle certificate issuance via HTTP-01 challenge."
        fi
    fi
}
