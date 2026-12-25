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
    (
        umask 077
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
    )
    log_info "Generated self-signed certificates successfully in ${output_dir}"
}

# Deploy certificates to target environment volume for Nginx
deploy_ssl_to_target() {
    local ssl_mode="$TARGET_SSL_MODE"
    local domain="$TARGET_DOMAIN"

    if [[ "$ssl_mode" == "self-signed" ]]; then
        local file_mode_sec="${FILE_MODE_SECURE:-0600}"
        local checkend_sec="${DEFAULT_CERT_CHECKEND_SEC:-86400}"

        # Idempotent reuse: preserve existing valid Dev CA & SAN cert across re-runs
        # so trusted Windows 11 Dev Root CA and running supabase-nginx stay in sync.
        if [[ "${FORCE_CERT_RENEWAL:-0}" != "1" ]]; then
            local reuse_check="set -Eeuo pipefail
cert_dir='${INSTALL_DIR}/volumes/proxy/nginx/certs/live/${domain}'
dh_file='${INSTALL_DIR}/volumes/proxy/nginx/certs/dhparams/dhparam.pem'
[ -s \"\$cert_dir/fullchain.pem\" ] && [ -s \"\$cert_dir/privkey.pem\" ] && [ -s \"\$cert_dir/chain.pem\" ]
[ -s \"\$dh_file\" ] && grep -q 'END DH PARAMETERS' \"\$dh_file\"
openssl x509 -in \"\$cert_dir/fullchain.pem\" -checkend '${checkend_sec}' -noout >/dev/null
openssl verify -CAfile \"\$cert_dir/chain.pem\" \"\$cert_dir/fullchain.pem\" >/dev/null
san_entries=\$(openssl x509 -in \"\$cert_dir/fullchain.pem\" -noout -ext subjectAltName 2>/dev/null | sed '1d' | tr ',' '\\n' | sed 's/^[[:space:]]*//; s/[[:space:]]*\$//' || true)
printf '%s\\n' \"\$san_entries\" | grep -Fxq 'DNS:${domain}'
printf '%s\\n' \"\$san_entries\" | grep -Fxq 'IP Address:${TARGET_HOST}'
docker volume create supabase_nginx_letsencrypt >/dev/null
vol_path=\$(docker volume inspect supabase_nginx_letsencrypt --format '{{.Mountpoint}}')
[ -n \"\$vol_path\" ]
mkdir -p \"\$vol_path/live/${domain}\" \"\$vol_path/dhparams\"
if [ ! -s \"\$vol_path/live/${domain}/fullchain.pem\" ] || [ ! -s \"\$vol_path/live/${domain}/privkey.pem\" ] || ! cmp -s \"\$cert_dir/fullchain.pem\" \"\$vol_path/live/${domain}/fullchain.pem\"; then
    cp -f \"\$cert_dir/\"* \"\$vol_path/live/${domain}/\"
    chmod '${file_mode_sec}' \"\$vol_path/live/${domain}/privkey.pem\"
fi
if [ ! -s \"\$vol_path/dhparams/dhparam.pem\" ] || ! grep -q 'END DH PARAMETERS' \"\$vol_path/dhparams/dhparam.pem\" 2>/dev/null; then
    cp -f \"\$dh_file\" \"\$vol_path/dhparams/dhparam.pem\"
    chmod '${file_mode_sec}' \"\$vol_path/dhparams/dhparam.pem\"
fi
echo 'DEV_SSL_REUSE_OK'
"
            local reuse_out=""
            if reuse_out="$(remote_sudo "$reuse_check" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}" 2>/dev/null)" && [[ "$reuse_out" == *"DEV_SSL_REUSE_OK"* ]]; then
                log_info "Existing valid self-signed Dev SSL certificate found for ${domain} (${TARGET_HOST}); reusing to preserve Dev CA trust."
                export SUPA_SSL_CERT_UPDATED=0
                return 0
            fi
        fi

        log_step "Deploying self-signed certificates to remote host volume"
        local old_umask
        old_umask=$(umask)
        umask 077
        local local_tmp=""
        local_tmp=$(mktemp -d /tmp/supa_ssl_XXXXXX)
        trap '[[ -n "${local_tmp:-}" ]] && rm -rf "${local_tmp}"; umask "${old_umask:-022}"' RETURN
        generate_dev_ssl "$local_tmp"

        # Prepare target directories on remote host
        remote_sudo "mkdir -p '${INSTALL_DIR}/volumes/proxy/nginx/certs/live/${domain}' '${INSTALL_DIR}/volumes/proxy/nginx/certs/dhparams'"
        remote_sudo "chown -R '${TARGET_USER}:${TARGET_USER}' '${INSTALL_DIR}/volumes/proxy/nginx/certs'"

        # Transfer certificates
        remote_copy "${local_tmp}/fullchain.pem" "${INSTALL_DIR}/volumes/proxy/nginx/certs/live/${domain}/fullchain.pem"
        remote_copy "${local_tmp}/privkey.pem" "${INSTALL_DIR}/volumes/proxy/nginx/certs/live/${domain}/privkey.pem"
        remote_copy "${local_tmp}/chain.pem" "${INSTALL_DIR}/volumes/proxy/nginx/certs/live/${domain}/chain.pem"
        remote_copy "${local_tmp}/dhparam.pem" "${INSTALL_DIR}/volumes/proxy/nginx/certs/dhparams/dhparam.pem"
        remote_sudo "chmod '${file_mode_sec}' '${INSTALL_DIR}/volumes/proxy/nginx/certs/live/${domain}/privkey.pem'" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}"

        # Synchronize certificates into docker volume supabase_nginx_letsencrypt for jonasal/nginx-certbot
        local sync_vol_script="set -Eeuo pipefail
docker volume create supabase_nginx_letsencrypt >/dev/null
vol_path=\$(docker volume inspect supabase_nginx_letsencrypt --format '{{.Mountpoint}}')
if [ -z \"\$vol_path\" ]; then
    echo '[ERROR] Failed to resolve mountpoint for docker volume supabase_nginx_letsencrypt' >&2
    exit 1
fi
mkdir -p \"\$vol_path/live/${domain}\" \"\$vol_path/dhparams\"
cp -f '${INSTALL_DIR}/volumes/proxy/nginx/certs/live/${domain}/'* \"\$vol_path/live/${domain}/\"
if [ ! -f \"\$vol_path/dhparams/dhparam.pem\" ] || ! grep -q 'END DH PARAMETERS' \"\$vol_path/dhparams/dhparam.pem\" 2>/dev/null; then
    cp -f '${INSTALL_DIR}/volumes/proxy/nginx/certs/dhparams/'* \"\$vol_path/dhparams/\"
fi
chmod '${file_mode_sec}' \"\$vol_path/live/${domain}/privkey.pem\" \"\$vol_path/dhparams/dhparam.pem\"
"
        remote_sudo "$sync_vol_script" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}"

        # Save local copy of Root CA for easy Windows 11 installation
        local ca_dest
        ca_dest="$(dirname "${BASH_SOURCE[0]}")/../config/dev-root-ca.crt"
        mkdir -p "$(dirname "$ca_dest")"
        cp -f "${local_tmp}/local-ca.crt" "$ca_dest"
        chmod "${FILE_MODE_STD:-0644}" "$ca_dest"

        rm -rf "$local_tmp"
        local_tmp=""
        trap - RETURN
        umask "$old_umask"
        export SUPA_SSL_CERT_UPDATED=1
        log_info "Dev SSL certificates deployed to ${INSTALL_DIR}/volumes/proxy/nginx/certs"
    else
        # Stage / Prod with Let's Encrypt: restore cached certs if valid to prevent ACME rate limits
        if [[ "${FORCE_CERT_RENEWAL:-0}" != "1" ]] && is_cert_cache_valid "${TARGET_ENV}"; then
            log_info "Valid SSL certificate cache found for ${domain}. Restoring to avoid Let's Encrypt rate limits..."
            restore_certs "${TARGET_ENV}"
        else
            log_info "SSL mode is '${ssl_mode}'. Let's Encrypt certbot will handle certificate issuance via HTTP-01 challenge."
        fi
    fi
}
