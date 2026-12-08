#!/usr/bin/env bash
# ==============================================================================
# lib/cache_certs.sh - Local SSL Certificate Cache Manager (Stage & Prod)
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_CACHE_CERTS_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_CACHE_CERTS_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"

get_cert_cache_dir() {
    local env_name="${1:-$TARGET_ENV}"
    local base_dir
    if [[ -n "${STACK_CACHE_DIR:-}" ]]; then
        base_dir="${STACK_CACHE_DIR}/certs/${env_name}"
        ensure_dir "$base_dir" "${DIR_MODE_SECURE:-0700}"
        echo "$base_dir"
        return 0
    fi
    base_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/cache/certs/${env_name}"
    if [[ ! -s "${base_dir}/letsencrypt-certs.tar.gz" ]] && command -v git >/dev/null 2>&1; then
        local common_git
        common_git=$(git rev-parse --git-common-dir 2>/dev/null || true)
        if [[ -n "$common_git" && -s "$(dirname "$common_git")/cache/certs/${env_name}/letsencrypt-certs.tar.gz" ]]; then
            echo "$(dirname "$common_git")/cache/certs/${env_name}"
            return 0
        fi
    fi
    ensure_dir "$base_dir" "${DIR_MODE_SECURE:-0700}"
    echo "$base_dir"
}

get_cert_cache_archive() {
    local env_name="${1:-$TARGET_ENV}"
    local cache_dir
    cache_dir="$(get_cert_cache_dir "$env_name")"
    echo "${cache_dir}/letsencrypt-certs.tar.gz"
}

is_cert_cache_valid() {
    local env_name="${1:-${TARGET_ENV:-stage}}"
    local archive
    archive="$(get_cert_cache_archive "$env_name")"

    if [[ ! -f "$archive" || ! -s "$archive" ]]; then
        return 1
    fi

    # Extract certificate text from archive
    local cert_text
    cert_text=$(tar -xzf "$archive" -O --wildcards '*archive/*/cert*.pem' 2>/dev/null ||
        tar -xzf "$archive" -O --wildcards '*cert*.pem' 2>/dev/null ||
        tar -xzf "$archive" -O --wildcards '*fullchain*.pem' 2>/dev/null || true)

    if [[ -z "$cert_text" ]]; then
        return 1
    fi

    # Check if certificate is valid for at least required seconds (default: 1 day)
    local check_sec="${DEFAULT_CERT_CHECKEND_SEC:-86400}"
    if ! echo "$cert_text" | openssl x509 -noout -checkend "$check_sec" >/dev/null 2>&1; then
        return 1
    fi

    # Check if certificate matches expected TARGET_DOMAIN if configured
    local expected_domain="${TARGET_DOMAIN:-}"
    if [[ -n "$expected_domain" ]]; then
        local cert_subject cert_san
        cert_subject=$(echo "$cert_text" | openssl x509 -noout -subject 2>/dev/null || true)
        cert_san=$(echo "$cert_text" | openssl x509 -noout -ext subjectAltName 2>/dev/null || true)
        if ! echo "$cert_subject $cert_san" | grep -q "$expected_domain"; then
            return 1
        fi
    fi

    return 0
}

backup_certs() {
    local env_name="${1:-${TARGET_ENV:-stage}}"
    local domain="${TARGET_DOMAIN:-}"
    log_step "Backing up SSL certificates from ${TARGET_HOST:-localhost} to local cache (${env_name})"

    local remote_script="
set -e
vol_path=\$(docker volume inspect supabase_nginx_letsencrypt --format '{{.Mountpoint}}' 2>/dev/null || true)
if [ -z \"\$vol_path\" ] || [ ! -d \"\$vol_path/live\" ]; then
    echo 'ERROR: No certificates found in docker volume supabase_nginx_letsencrypt' >&2
    exit 2
fi

tar -czf /tmp/supa_certs_backup.tar.gz -C \"\$vol_path\" .
chown '${TARGET_USER}:${TARGET_USER}' /tmp/supa_certs_backup.tar.gz
chmod ${FILE_MODE_SECURE:-0600} /tmp/supa_certs_backup.tar.gz
"

    if ! remote_sudo "$remote_script" "${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}"; then
        log_warn "Could not create certificate archive on target ${TARGET_HOST}."
        return 1
    fi

    local archive
    archive="$(get_cert_cache_archive "$env_name")"
    ensure_dir "$(dirname "$archive")" "${DIR_MODE_SECURE:-0700}"

    if ! remote_fetch "/tmp/supa_certs_backup.tar.gz" "$archive" "${DEFAULT_OPERATION_TIMEOUT_SEC:-60}"; then
        remote_sudo "rm -f /tmp/supa_certs_backup.tar.gz" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}" || true
        log_warn "Failed to download certificate backup from ${TARGET_HOST}."
        return 1
    fi

    remote_sudo "rm -f /tmp/supa_certs_backup.tar.gz" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}" || true
    chmod "${FILE_MODE_SECURE:-0600}" "$archive"

    # Extract human-readable cert details
    local expiry
    expiry=$(tar -xzf "$archive" -O --wildcards '*archive/*/cert*.pem' 2>/dev/null | openssl x509 -noout -enddate 2>/dev/null | cut -d= -f2- || echo 'Unknown')

    log_info "Certificates cached locally: ${archive}"
    log_info "Domain: ${domain} | Expiration: ${expiry}"
    return 0
}

restore_certs() {
    local env_name="${1:-${TARGET_ENV:-stage}}"
    local domain="${TARGET_DOMAIN:-}"
    local archive
    archive="$(get_cert_cache_archive "$env_name")"

    if ! is_cert_cache_valid "$env_name"; then
        log_warn "No valid cached certificates found for ${env_name} in ${archive}."
        return 1
    fi

    log_step "Restoring cached SSL certificates for ${domain} on ${TARGET_HOST:-localhost}"

    # Copy archive to remote host
    if ! remote_copy "$archive" "/tmp/supa_certs_restore.tar.gz" "${DEFAULT_OPERATION_TIMEOUT_SEC:-60}"; then
        log_warn "Failed to upload certificate archive to ${TARGET_HOST}."
        return 1
    fi

    local remote_restore_script="
set -e
docker volume create supabase_nginx_letsencrypt >/dev/null 2>&1 || true
vol_path=\$(docker volume inspect supabase_nginx_letsencrypt --format '{{.Mountpoint}}')
mkdir -p \"\$vol_path\"
tar -xzf /tmp/supa_certs_restore.tar.gz -C \"\$vol_path\"
find \"\$vol_path\" -type f -name 'privkey*.pem' -exec chmod ${FILE_MODE_SECURE:-0600} {} + 2>/dev/null || true
rm -f /tmp/supa_certs_restore.tar.gz

# If nginx container is running, trigger config reload
if docker compose ps -q nginx 2>/dev/null | grep -q .; then
    docker compose exec -T nginx nginx -s reload 2>/dev/null || true
fi
"

    if ! remote_sudo "$remote_restore_script" "${DEFAULT_CERT_RESTORE_TIMEOUT_SEC:-45}"; then
        remote_sudo "rm -f /tmp/supa_certs_restore.tar.gz" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}" || true
        log_warn "Failed to extract certificates into docker volume on ${TARGET_HOST}."
        return 1
    fi

    log_info "Cached SSL certificates successfully restored to volume supabase_nginx_letsencrypt."
    return 0
}

show_cert_cache_status() {
    local env_name="${1:-${TARGET_ENV:-stage}}"
    local archive
    archive="$(get_cert_cache_archive "$env_name")"

    echo ""
    echo "================================================================================"
    echo "                      SSL Certificate Cache Status (${env_name})"
    echo "================================================================================"
    echo "Cache File:   ${archive}"

    if [[ ! -f "$archive" ]]; then
        echo "Status:       NOT CACHED (No local certificate backup)"
        echo "================================================================================"
        echo ""
        return 0
    fi

    local size
    size=$(du -h "$archive" 2>/dev/null | awk '{print $1}')
    local cert_text
    cert_text=$(tar -xzf "$archive" -O --wildcards '*archive/*/cert*.pem' 2>/dev/null ||
        tar -xzf "$archive" -O --wildcards '*cert*.pem' 2>/dev/null ||
        tar -xzf "$archive" -O --wildcards '*fullchain*.pem' 2>/dev/null || true)

    if [[ -z "$cert_text" ]]; then
        echo "Status:       INVALID (Archive does not contain expected certificate)"
        echo "Size:         ${size}"
        echo "================================================================================"
        echo ""
        return 0
    fi

    local subject expiry
    subject=$(echo "$cert_text" | openssl x509 -noout -subject 2>/dev/null | sed 's/^subject=//')
    expiry=$(echo "$cert_text" | openssl x509 -noout -enddate 2>/dev/null | cut -d= -f2-)

    local is_valid="VALID (Active & Unexpired)"
    if ! echo "$cert_text" | openssl x509 -noout -checkend 0 >/dev/null 2>&1; then
        is_valid="EXPIRED"
    fi

    echo "Status:       ${is_valid}"
    echo "Subject:      ${subject}"
    echo "Expires:      ${expiry}"
    echo "Archive Size: ${size}"
    echo "================================================================================"
    echo ""
}
