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
    local port="${2:-${DEFAULT_SSH_PORT}}"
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
    if [[ -n "$port" && "$port" != "${DEFAULT_SSH_PORT}" ]]; then
        ssh-keygen -R "[${host}]:${port}" -f "$kh_file" >/dev/null 2>&1 || true
    fi

    rm -f "${kh_file}.old" 2>/dev/null || true
}

# Scan and append fresh host key using ssh-keyscan with anti-hang timeout.
# NOTE: Must only be invoked by explicit user opt-in commands (clean-known-hosts /
# refresh-known-hosts), never silently on host key mismatch.
ssh_keyscan_host() {
    local host="$1"
    local port="${2:-${DEFAULT_SSH_PORT}}"
    local timeout_secs="${3:-${DEFAULT_CONNECT_TIMEOUT_SEC:-5}}"
    local kh_file
    kh_file="$(get_known_hosts_file)"

    if [[ -z "$host" ]]; then
        return 0
    fi

    ensure_dir "$(dirname "$kh_file")" "${DIR_MODE_SECURE:-0700}"
    touch "$kh_file"
    chmod "${FILE_MODE_SECURE:-0600}" "$kh_file"

    local scanned_keys
    scanned_keys=$(timeout "${timeout_secs}s" ssh-keyscan -t ed25519 -p "$port" -T "$timeout_secs" -H "$host" 2>/dev/null) || return 1
    if [[ -n "$scanned_keys" ]]; then
        printf '%s\n' "$scanned_keys" >>"$kh_file"
        log_info "Synchronized fresh SSH host key for ${host}:${port} into ${kh_file}"
        return 0
    fi
    return 1
}

# Explicit opt-in remediation of known_hosts for target host, domain, and jump host
ssh_auto_remediate_known_hosts() {
    log_warn "Explicitly refreshing SSH known_hosts for environment '${TARGET_ENV:-dev}'..."

    local active_p="${TARGET_PORT:-${DEFAULT_SSH_PORT}}"
    local status=0

    # 1. Clean and refresh target host
    if [[ -n "${TARGET_HOST:-}" ]]; then
        ssh_remove_known_host_entry "${TARGET_HOST}" "${active_p}"
        if ! ssh_keyscan_host "${TARGET_HOST}" "${active_p}"; then
            log_warn "Could not scan SSH host key for ${TARGET_HOST}:${active_p}."
            status=1
        fi
    fi

    # 2. Clean target domain entries if configured
    if [[ -n "${TARGET_DOMAIN:-}" ]]; then
        ssh_remove_known_host_entry "${TARGET_DOMAIN}" "${active_p}"
    fi

    # 3. Clean jump host entries if active
    local jump_host="${TARGET_JUMP_SPEC:-${TARGET_JUMP_HOST:-${JUMP_HOST:-}}}"
    if [[ -n "$jump_host" ]]; then
        local jump_ip="${jump_host#*@}"
        jump_ip="${jump_ip%:*}"
        local jump_p="${TARGET_JUMP_PORT:-${JUMP_PORT:-${DEFAULT_SSH_PORT}}}"
        if [[ -n "$jump_ip" ]]; then
            ssh_remove_known_host_entry "${jump_ip}" "${jump_p}"
            if ! ssh_keyscan_host "${jump_ip}" "${jump_p}"; then
                log_warn "Could not scan SSH host key for jump host ${jump_ip}:${jump_p}."
                status=1
            fi
        fi
    fi

    if [[ $status -eq 0 ]]; then
        log_success "Known hosts remediation complete for ${TARGET_HOST:-${TARGET_ENV:-unknown}}."
    fi
    return "$status"
}
