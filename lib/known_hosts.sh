#!/usr/bin/env bash
# ==============================================================================
# lib/known_hosts.sh - Safe SSH known_hosts remediation and key synchronization
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_KNOWN_HOSTS_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_KNOWN_HOSTS_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"

# Resolve active known_hosts file path
get_known_hosts_file() {
    echo "${KNOWN_HOSTS_FILE:-${HOME}/.ssh/known_hosts}"
}

# Safely remove host keys for specific host/port without deleting unrelated hosts
ssh_remove_known_host_entry() {
    local host="$1"
    local port="${2:-22}"
    local kh_file
    kh_file="$(get_known_hosts_file)"

    if [[ ! -f "$kh_file" || -z "$host" ]]; then
        return 0
    fi

    # Create automated millisecond-precision backup copy
    backup_file "$kh_file"

    # Remove bare host/IP entry
    ssh-keygen -R "$host" -f "$kh_file" >/dev/null 2>&1 || true

    # Remove [host]:port entry if port is specified and non-standard
    if [[ -n "$port" && "$port" != "22" ]]; then
        ssh-keygen -R "[${host}]:${port}" -f "$kh_file" >/dev/null 2>&1 || true
    fi

    rm -f "${kh_file}.old" 2>/dev/null || true
}

# Scan and append fresh host key using ssh-keyscan with anti-hang timeout
ssh_keyscan_host() {
    local host="$1"
    local port="${2:-22}"
    local timeout_secs="${3:-5}"
    local kh_file
    kh_file="$(get_known_hosts_file)"

    if [[ -z "$host" ]]; then
        return 0
    fi

    ensure_dir "$(dirname "$kh_file")" "${DIR_MODE_SECURE:-0700}"
    touch "$kh_file"
    chmod "${FILE_MODE_SECURE:-0600}" "$kh_file"

    local scanned_keys
    scanned_keys=$(timeout "${timeout_secs}s" ssh-keyscan -p "$port" -T "$timeout_secs" -H "$host" 2>/dev/null || true)
    if [[ -n "$scanned_keys" ]]; then
        echo "$scanned_keys" >> "$kh_file"
        log_info "Synchronized fresh SSH host key for ${host}:${port} into ${kh_file}"
        return 0
    fi
    return 1
}

# Auto-remediate known_hosts for target host, domain, and jump host
ssh_auto_remediate_known_hosts() {
    log_warn "Remediating SSH known_hosts for environment '${TARGET_ENV:-dev}'..."

    local default_p="${TARGET_SSH_DEFAULT_PORT:-${DEFAULT_SSH_PORT:-22}}"
    local custom_p="${TARGET_SSH_PORT:-${TARGET_SSH_CUSTOM_PORT:-${DEFAULT_HARDENED_SSH_PORT:-22222}}}"
    local active_p="${TARGET_PORT:-$default_p}"

    # 1. Clean and refresh target host
    if [[ -n "${TARGET_HOST:-}" ]]; then
        ssh_remove_known_host_entry "${TARGET_HOST}" "${active_p}"
        ssh_remove_known_host_entry "${TARGET_HOST}" "${default_p}"
        ssh_remove_known_host_entry "${TARGET_HOST}" "${custom_p}"
        ssh_keyscan_host "${TARGET_HOST}" "${active_p}" || true
    fi

    # 2. Clean target domain entries if configured
    if [[ -n "${TARGET_DOMAIN:-}" ]]; then
        ssh_remove_known_host_entry "${TARGET_DOMAIN}" "${active_p}"
        ssh_remove_known_host_entry "${TARGET_DOMAIN}" "${default_p}"
        ssh_remove_known_host_entry "${TARGET_DOMAIN}" "${custom_p}"
    fi

    # 3. Clean jump host entries if active
    local jump_host="${TARGET_JUMP_SPEC:-${TARGET_JUMP_HOST:-${JUMP_HOST:-}}}"
    if [[ -n "$jump_host" ]]; then
        local jump_ip="${jump_host#*@}"
        jump_ip="${jump_ip%:*}"
        local jump_p="${TARGET_JUMP_PORT:-${JUMP_PORT:-22}}"
        if [[ -n "$jump_ip" ]]; then
            ssh_remove_known_host_entry "${jump_ip}" "${jump_p}"
            ssh_keyscan_host "${jump_ip}" "${jump_p}" || true
        fi
    fi

    log_success "Known hosts remediation complete for ${TARGET_HOST}."
}
