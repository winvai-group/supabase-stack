#!/usr/bin/env bash
# ==============================================================================
# lib/ssh_auth.sh - Ephemeral AskPass helpers and SSH/SCP option builders
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_SSH_AUTH_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_SSH_AUTH_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/known_hosts.sh
source "$(dirname "${BASH_SOURCE[0]}")/known_hosts.sh"

# ------------------------------------------------------------------------------
# 1. AskPass Helper Management
# ------------------------------------------------------------------------------

# Check if askpass helper is required for password-based authentication
_needs_askpass() {
    # If both target and jump host use key authentication, askpass is not needed
    if [[ "${TARGET_AUTH_METHOD:-}" == "key" ]]; then
        if [[ "${TARGET_USE_JUMP:-false}" != "true" || "${TARGET_JUMP_AUTH_METHOD:-key}" == "key" ]]; then
            return 1
        fi
    fi
    if [[ "${TARGET_AUTH_METHOD:-}" == "password" || "${TARGET_AUTH_METHOD:-}" == "both" || "${TARGET_AUTH_METHOD:-}" == "key+password" ]]; then
        return 0
    fi
    if [[ "${TARGET_USE_JUMP:-false}" == "true" && "${TARGET_JUMP_AUTH_METHOD:-}" =~ ^(password|both)$ ]]; then
        return 0
    fi
    if [[ -n "${TARGET_PASS:-}" ]]; then
        return 0
    fi
    return 1
}

# Build ephemeral askpass helper script
_build_askpass_helper() {
    local helper_dir
    helper_dir=$(mktemp -d /tmp/supa_askpass_XXXXXX)
    chmod 0700 "$helper_dir"
    local helper_path="${helper_dir}/askpass.sh"

    local jump_host_spec="${TARGET_JUMP_SPEC:-${TARGET_JUMP_HOST:-}}"
    local jump_ip="${jump_host_spec#*@}"
    jump_ip="${jump_ip%:*}"

    local target_jump_pass="${TARGET_JUMP_PASS:-}"
    local target_host="${TARGET_HOST:-}"
    local target_pass="${TARGET_PASS:-}"

    cat <<EOF >"$helper_path"
#!/bin/sh
prompt="\$1"
if [ -n "${jump_ip}" ] && echo "\$prompt" | grep -q "${jump_ip}"; then
    printf '%s\n' "${target_jump_pass}"
elif [ -n "${target_host}" ] && echo "\$prompt" | grep -q "${target_host}"; then
    printf '%s\n' "${target_pass}"
else
    printf '%s\n' "${target_pass:-${target_jump_pass}}"
fi
EOF
    chmod 0700 "$helper_path"
    echo "$helper_path"
}

# Cleanup askpass helper script
_cleanup_askpass_helper() {
    local helper_path="$1"
    if [[ -n "$helper_path" && -f "$helper_path" ]]; then
        local helper_dir
        helper_dir=$(dirname "$helper_path")
        rm -rf "$helper_dir"
    fi
}

# ------------------------------------------------------------------------------
# 2. SSH & SCP Option Builders
# ------------------------------------------------------------------------------

# Return ControlMaster socket path for current target host/port/user
_get_ssh_control_path() {
    local host="${TARGET_HOST:-none}"
    local port="${TARGET_PORT:-${DEFAULT_SSH_PORT:-22}}"
    local user="${TARGET_USER:-user}"
    echo "/tmp/supa_ssh_${host//[^a-zA-Z0-9._-]/_}_${port}_${user//[^a-zA-Z0-9._-]/_}"
}

# Close active ControlMaster socket cleanly (e.g. after group membership change)
ssh_reset_control_master() {
    local ctrl_sock
    ctrl_sock="$(_get_ssh_control_path)"
    if [[ -S "$ctrl_sock" && -n "${TARGET_USER:-}" && -n "${TARGET_HOST:-}" ]]; then
        timeout 5s ssh -O exit -o "ControlPath=${ctrl_sock}" "${TARGET_USER}@${TARGET_HOST}" >/dev/null 2>&1 || true
    fi
    rm -f "/tmp/supa_ssh_${TARGET_HOST:-none}_"* 2>/dev/null || true
}

# Ensure a shared ControlMaster SSH socket is active to avoid per-call TCP churn
_ensure_ssh_control_master() {
    local helper_path="${1:-}"
    if [[ -z "${TARGET_HOST:-}" || -z "${TARGET_USER:-}" ]]; then
        return 0
    fi
    local ctrl_sock
    ctrl_sock="$(_get_ssh_control_path)"
    if [[ -S "$ctrl_sock" ]] && timeout 5s ssh -O check -o "ControlPath=${ctrl_sock}" "${TARGET_USER}@${TARGET_HOST}" >/dev/null 2>&1; then
        return 0
    fi

    local kh_file
    kh_file="$(get_known_hosts_file)"
    local jump_spec="${TARGET_JUMP_SPEC:-${TARGET_JUMP_HOST:-}}"
    local conn_timeout="${DEFAULT_PREFLIGHT_TIMEOUT_SEC:-6}"
    if [[ -n "$jump_spec" ]]; then
        conn_timeout="${DEFAULT_PROBE_TIMEOUT_SEC:-15}"
    fi
    local -a master_opts=(
        -MNf
        -o "StrictHostKeyChecking=accept-new"
        -o "UserKnownHostsFile=${kh_file}"
        -o "IPQoS=none"
        -o "LogLevel=ERROR"
        -o "ConnectTimeout=${conn_timeout}"
        -o "ServerAliveInterval=${DEFAULT_SERVER_ALIVE_INTERVAL_SEC:-3}"
        -o "ServerAliveCountMax=${DEFAULT_SERVER_ALIVE_COUNT_MAX:-2}"
        -o "ControlMaster=yes"
        -o "ControlPath=${ctrl_sock}"
        -o "ControlPersist=180"
        -p "${TARGET_PORT:-${DEFAULT_SSH_PORT}}"
    )
    if [[ -n "${TARGET_SSH_KEY:-}" && -f "${TARGET_SSH_KEY}" ]]; then
        master_opts+=(-i "${TARGET_SSH_KEY}" -o "IdentitiesOnly=yes")
    fi
    if [[ -n "$jump_spec" ]]; then
        master_opts+=(-J "${jump_spec}")
    fi

    if [[ -n "$helper_path" ]]; then
        DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
            timeout "${conn_timeout}s" ssh "${master_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" >/dev/null 2>&1 </dev/null || true
    else
        timeout "${conn_timeout}s" ssh -o BatchMode=yes "${master_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" >/dev/null 2>&1 </dev/null || true
    fi
}

# Build common SSH options
_build_ssh_opts() {
    local kh_file
    kh_file="$(get_known_hosts_file)"
    local ctrl_sock
    ctrl_sock="$(_get_ssh_control_path)"

    local jump_spec="${TARGET_JUMP_SPEC:-${TARGET_JUMP_HOST:-}}"
    local conn_timeout="${DEFAULT_PREFLIGHT_TIMEOUT_SEC:-6}"
    if [[ -n "$jump_spec" ]]; then
        conn_timeout="${DEFAULT_PROBE_TIMEOUT_SEC:-15}"
    fi

    local -a opts=(
        -o "StrictHostKeyChecking=accept-new"
        -o "UserKnownHostsFile=${kh_file}"
        -o "IPQoS=none"
        -o "LogLevel=ERROR"
        -o "ConnectTimeout=${conn_timeout}"
        -o "ServerAliveInterval=${DEFAULT_SERVER_ALIVE_INTERVAL_SEC:-3}"
        -o "ServerAliveCountMax=${DEFAULT_SERVER_ALIVE_COUNT_MAX:-2}"
        -o "ControlMaster=auto"
        -o "ControlPath=${ctrl_sock}"
        -p "${TARGET_PORT:-${DEFAULT_SSH_PORT}}"
    )

    if [[ -n "${TARGET_SSH_KEY:-}" && -f "${TARGET_SSH_KEY}" ]]; then
        opts+=(-i "${TARGET_SSH_KEY}" -o "IdentitiesOnly=yes")
    fi

    if [[ -n "$jump_spec" ]]; then
        opts+=(-J "${jump_spec}")
    fi

    echo "${opts[@]}"
}

# Public helper for building SSH options
build_ssh_options() {
    _build_ssh_opts "$@"
}

# Build common SCP options
_build_scp_opts() {
    local kh_file
    kh_file="$(get_known_hosts_file)"
    local ctrl_sock
    ctrl_sock="$(_get_ssh_control_path)"

    local jump_spec="${TARGET_JUMP_SPEC:-${TARGET_JUMP_HOST:-}}"
    local conn_timeout="${DEFAULT_PREFLIGHT_TIMEOUT_SEC:-6}"
    if [[ -n "$jump_spec" ]]; then
        conn_timeout="${DEFAULT_PROBE_TIMEOUT_SEC:-15}"
    fi

    local -a opts=(
        -o "StrictHostKeyChecking=accept-new"
        -o "UserKnownHostsFile=${kh_file}"
        -o "IPQoS=none"
        -o "LogLevel=ERROR"
        -o "ConnectTimeout=${conn_timeout}"
        -o "ServerAliveInterval=${DEFAULT_SERVER_ALIVE_INTERVAL_SEC:-3}"
        -o "ServerAliveCountMax=${DEFAULT_SERVER_ALIVE_COUNT_MAX:-2}"
        -o "ControlMaster=auto"
        -o "ControlPath=${ctrl_sock}"
        -P "${TARGET_PORT:-${DEFAULT_SSH_PORT}}"
    )

    if [[ -n "${TARGET_SSH_KEY:-}" && -f "${TARGET_SSH_KEY}" ]]; then
        opts+=(-i "${TARGET_SSH_KEY}" -o "IdentitiesOnly=yes")
    fi

    if [[ -n "$jump_spec" ]]; then
        opts+=(-J "${jump_spec}")
    fi

    echo "${opts[@]}"
}
