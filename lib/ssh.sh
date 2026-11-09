#!/usr/bin/env bash
# ==============================================================================
# lib/ssh.sh - Remote SSH/SCP execution with anti-hang timeouts & auto-remediation
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_SSH_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_SSH_SH_LOADED=1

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

    cat <<EOF > "$helper_path"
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

# Build common SSH options
_build_ssh_opts() {
    local kh_file
    kh_file="$(get_known_hosts_file)"

    local jump_spec="${TARGET_JUMP_SPEC:-${TARGET_JUMP_HOST:-}}"
    local conn_timeout="${DEFAULT_CONNECT_TIMEOUT_SEC:-15}"
    if [[ -n "$jump_spec" ]]; then
        conn_timeout=15
    fi

    local -a opts=(
        -o "StrictHostKeyChecking=accept-new"
        -o "UserKnownHostsFile=${kh_file}"
        -o "LogLevel=ERROR"
        -o "ConnectTimeout=${conn_timeout}"
        -o "ServerAliveInterval=${DEFAULT_SERVER_ALIVE_INTERVAL_SEC:-3}"
        -o "ServerAliveCountMax=${DEFAULT_SERVER_ALIVE_COUNT_MAX:-2}"
        -o "ControlMaster=no"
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

# Build common SCP options
_build_scp_opts() {
    local kh_file
    kh_file="$(get_known_hosts_file)"

    local jump_spec="${TARGET_JUMP_SPEC:-${TARGET_JUMP_HOST:-}}"
    local conn_timeout="${DEFAULT_CONNECT_TIMEOUT_SEC:-15}"
    if [[ -n "$jump_spec" ]]; then
        conn_timeout=15
    fi

    local -a opts=(
        -o "StrictHostKeyChecking=accept-new"
        -o "UserKnownHostsFile=${kh_file}"
        -o "LogLevel=ERROR"
        -o "ConnectTimeout=${conn_timeout}"
        -o "ServerAliveInterval=${DEFAULT_SERVER_ALIVE_INTERVAL_SEC:-3}"
        -o "ServerAliveCountMax=${DEFAULT_SERVER_ALIVE_COUNT_MAX:-2}"
        -o "ControlMaster=no"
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

# ------------------------------------------------------------------------------
# 3. Command Execution & Transfer Abstractions
# ------------------------------------------------------------------------------

# Execute remote command over SSH with automatic known_hosts auto-remediation
remote_exec() {
    local cmd="$1"
    local timeout_secs="${2:-$DEFAULT_SSH_TIMEOUT}"

    local helper_path=""
    if _needs_askpass; then
        helper_path=$(_build_askpass_helper)
    fi

    local -a ssh_opts
    read -r -a ssh_opts <<< "$(_build_ssh_opts)"

    local err_log
    err_log=$(mktemp /tmp/supa_ssh_err_XXXXXX)
    local exit_code=0

    if [[ -n "$helper_path" ]]; then
        DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
            timeout "${timeout_secs}s" ssh -n "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" 2> "$err_log" || exit_code=$?
    else
        timeout "${timeout_secs}s" ssh -n -o BatchMode=yes "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" 2> "$err_log" || exit_code=$?
    fi

    # Host key mismatch detection & transparent retry
    if [[ $exit_code -ne 0 ]] && grep -qE "(REMOTE HOST IDENTIFICATION HAS CHANGED|Host key verification failed|Offending (ECDSA|ED25519|RSA) key)" "$err_log" 2>/dev/null; then
        log_warn "Host key verification failed for ${TARGET_HOST}:${TARGET_PORT}. Safely refreshing known_hosts..."
        ssh_auto_remediate_known_hosts
        read -r -a ssh_opts <<< "$(_build_ssh_opts)"
        exit_code=0
        if [[ -n "$helper_path" ]]; then
            DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
                timeout "${timeout_secs}s" ssh -n "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" 2> "$err_log" || exit_code=$?
        else
            timeout "${timeout_secs}s" ssh -n -o BatchMode=yes "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" 2> "$err_log" || exit_code=$?
        fi
    # Transient connection drop / banner timeout detection & fast retry
    elif [[ $exit_code -eq 255 ]]; then
        sleep 2
        exit_code=0
        if [[ -n "$helper_path" ]]; then
            DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
                timeout "${timeout_secs}s" ssh -n "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" 2> "$err_log" || exit_code=$?
        else
            timeout "${timeout_secs}s" ssh -n -o BatchMode=yes "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" 2> "$err_log" || exit_code=$?
        fi
    fi

    if [[ $exit_code -ne 0 && -s "$err_log" ]]; then
        cat "$err_log" >&2
    fi

    rm -f "$err_log"
    _cleanup_askpass_helper "$helper_path"
    return "$exit_code"
}

# Execute remote command with real-time stdout/stderr streaming (for long operations like pull/up)
remote_exec_live() {
    local cmd="$1"
    local timeout_secs="${2:-${DEFAULT_EXTENDED_TIMEOUT_SEC:-300}}"

    local helper_path=""
    if _needs_askpass; then
        helper_path=$(_build_askpass_helper)
    fi

    local -a ssh_opts
    read -r -a ssh_opts <<< "$(_build_ssh_opts)"

    local exit_code=0
    if [[ -n "$helper_path" ]]; then
        DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
            timeout "${timeout_secs}s" ssh -n "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" || exit_code=$?
    else
        timeout "${timeout_secs}s" ssh -n -o BatchMode=yes "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" || exit_code=$?
    fi

    _cleanup_askpass_helper "$helper_path"
    return "$exit_code"
}

# Copy files to remote host via SCP with automatic known_hosts auto-remediation
remote_copy() {
    local src="$1"
    local dest="$2"
    local timeout_secs="${3:-${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}}"

    local helper_path=""
    if _needs_askpass; then
        helper_path=$(_build_askpass_helper)
    fi

    local -a scp_opts
    read -r -a scp_opts <<< "$(_build_scp_opts)"

    local err_log
    err_log=$(mktemp /tmp/supa_scp_err_XXXXXX)
    local exit_code=0

    if [[ -n "$helper_path" ]]; then
        DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
            timeout "${timeout_secs}s" scp -r "${scp_opts[@]}" "$src" "${TARGET_USER}@${TARGET_HOST}:${dest}" 2> >(tee "$err_log" >&2) || exit_code=$?
    else
        timeout "${timeout_secs}s" scp -r -o BatchMode=yes "${scp_opts[@]}" "$src" "${TARGET_USER}@${TARGET_HOST}:${dest}" 2> >(tee "$err_log" >&2) || exit_code=$?
    fi

    if [[ $exit_code -ne 0 ]] && grep -qE "(REMOTE HOST IDENTIFICATION HAS CHANGED|Host key verification failed|Offending (ECDSA|ED25519|RSA) key)" "$err_log" 2>/dev/null; then
        log_warn "Host key verification failed during copy to ${TARGET_HOST}. Remediating known_hosts..."
        ssh_auto_remediate_known_hosts
        read -r -a scp_opts <<< "$(_build_scp_opts)"
        exit_code=0
        if [[ -n "$helper_path" ]]; then
            DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
                timeout "${timeout_secs}s" scp -r "${scp_opts[@]}" "$src" "${TARGET_USER}@${TARGET_HOST}:${dest}" || exit_code=$?
        else
            timeout "${timeout_secs}s" scp -r -o BatchMode=yes "${scp_opts[@]}" "$src" "${TARGET_USER}@${TARGET_HOST}:${dest}" || exit_code=$?
        fi
    # Transient connection drop / banner timeout detection & fast retry
    elif [[ $exit_code -eq 255 ]]; then
        sleep 2
        exit_code=0
        if [[ -n "$helper_path" ]]; then
            DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
                timeout "${timeout_secs}s" scp -r "${scp_opts[@]}" "$src" "${TARGET_USER}@${TARGET_HOST}:${dest}" 2> "$err_log" || exit_code=$?
        else
            timeout "${timeout_secs}s" scp -r -o BatchMode=yes "${scp_opts[@]}" "$src" "${TARGET_USER}@${TARGET_HOST}:${dest}" 2> "$err_log" || exit_code=$?
        fi
    fi

    rm -f "$err_log"
    _cleanup_askpass_helper "$helper_path"
    return "$exit_code"
}

# Fetch files from remote host via SCP with automatic known_hosts auto-remediation
remote_fetch() {
    local src="$1"
    local dest="$2"
    local timeout_secs="${3:-${DEFAULT_HARDEN_TIMEOUT_SEC:-60}}"

    local helper_path=""
    if _needs_askpass; then
        helper_path=$(_build_askpass_helper)
    fi

    local -a scp_opts
    read -r -a scp_opts <<< "$(_build_scp_opts)"

    local err_log
    err_log=$(mktemp /tmp/supa_scp_err_XXXXXX)
    local exit_code=0

    if [[ -n "$helper_path" ]]; then
        DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
            timeout "${timeout_secs}s" scp -r "${scp_opts[@]}" "${TARGET_USER}@${TARGET_HOST}:${src}" "$dest" 2> >(tee "$err_log" >&2) || exit_code=$?
    else
        timeout "${timeout_secs}s" scp -r -o BatchMode=yes "${scp_opts[@]}" "${TARGET_USER}@${TARGET_HOST}:${src}" "$dest" 2> >(tee "$err_log" >&2) || exit_code=$?
    fi

    if [[ $exit_code -ne 0 ]] && grep -qE "(REMOTE HOST IDENTIFICATION HAS CHANGED|Host key verification failed|Offending (ECDSA|ED25519|RSA) key)" "$err_log" 2>/dev/null; then
        log_warn "Host key verification failed during fetch from ${TARGET_HOST}. Remediating known_hosts..."
        ssh_auto_remediate_known_hosts
        read -r -a scp_opts <<< "$(_build_scp_opts)"
        exit_code=0
        if [[ -n "$helper_path" ]]; then
            DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
                timeout "${timeout_secs}s" scp -r "${scp_opts[@]}" "${TARGET_USER}@${TARGET_HOST}:${src}" "$dest" || exit_code=$?
        else
            timeout "${timeout_secs}s" scp -r -o BatchMode=yes "${scp_opts[@]}" "${TARGET_USER}@${TARGET_HOST}:${src}" "$dest" || exit_code=$?
        fi
    # Transient connection drop / banner timeout detection & fast retry
    elif [[ $exit_code -eq 255 ]]; then
        sleep 2
        exit_code=0
        if [[ -n "$helper_path" ]]; then
            DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
                timeout "${timeout_secs}s" scp -r "${scp_opts[@]}" "${TARGET_USER}@${TARGET_HOST}:${src}" "$dest" 2> "$err_log" || exit_code=$?
        else
            timeout "${timeout_secs}s" scp -r -o BatchMode=yes "${scp_opts[@]}" "${TARGET_USER}@${TARGET_HOST}:${src}" "$dest" 2> "$err_log" || exit_code=$?
        fi
    fi

    rm -f "$err_log"
    _cleanup_askpass_helper "$helper_path"
    return "$exit_code"
}

# Stream stdin to remote command over SSH
remote_stream_in() {
    local cmd="$1"
    local timeout_secs="${2:-${DEFAULT_EXTENDED_TIMEOUT_SEC:-300}}"

    local helper_path=""
    if _needs_askpass; then
        helper_path=$(_build_askpass_helper)
    fi

    local -a ssh_opts
    read -ra ssh_opts < <(_build_ssh_opts)

    local exit_code=0
    if [[ -n "$helper_path" ]]; then
        DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
            timeout "${timeout_secs}s" ssh "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" || exit_code=$?
    else
        timeout "${timeout_secs}s" ssh -o BatchMode=yes "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" || exit_code=$?
    fi

    _cleanup_askpass_helper "$helper_path"
    return "$exit_code"
}

# Stream stdout from remote command over SSH
remote_stream_out() {
    local cmd="$1"
    local timeout_secs="${2:-${DEFAULT_EXTENDED_TIMEOUT_SEC:-300}}"

    local helper_path=""
    if _needs_askpass; then
        helper_path=$(_build_askpass_helper)
    fi

    local -a ssh_opts
    read -ra ssh_opts < <(_build_ssh_opts)

    local exit_code=0
    if [[ -n "$helper_path" ]]; then
        DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
            timeout "${timeout_secs}s" ssh -n "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" || exit_code=$?
    else
        timeout "${timeout_secs}s" ssh -n -o BatchMode=yes "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" || exit_code=$?
    fi

    _cleanup_askpass_helper "$helper_path"
    return "$exit_code"
}

# Run command with sudo privileges on remote host
remote_sudo() {
    local cmd="$1"
    local timeout_secs="${2:-$DEFAULT_SSH_TIMEOUT}"

    local b64_cmd
    b64_cmd=$(printf '%s' "$cmd" | base64 | tr -d '\r\n')

    if [[ "${TARGET_USER}" == "root" ]]; then
        remote_exec "bash -c \"\$(echo '${b64_cmd}' | base64 -d)\"" "$timeout_secs"
    elif [[ -n "${TARGET_SUDO_PASS:-}" ]]; then
        remote_exec "echo '${TARGET_SUDO_PASS}' | sudo -S bash -c \"\$(echo '${b64_cmd}' | base64 -d)\"" "$timeout_secs"
    else
        remote_exec "sudo bash -c \"\$(echo '${b64_cmd}' | base64 -d)\"" "$timeout_secs"
    fi
}

# Gracefully reboot remote target host and optionally wait for recovery
execute_target_reboot() {
    local wait_recovery="${1:-0}"
    local max_timeout="${2:-120}"

    local env_label="${TARGET_ENV:-dev}"
    local port_label="${TARGET_PORT:-${DEFAULT_SSH_PORT}}"
    log_step "Triggering graceful host reboot on ${TARGET_USER}@${TARGET_HOST}:${port_label} [${env_label^^}]"
    local reboot_cmd="if command -v systemd-run >/dev/null 2>&1; then sudo systemd-run --no-block bash -c 'sleep 2 && systemctl reboot'; else sudo nohup bash -c 'sleep 2 && systemctl reboot' >/dev/null 2>&1 & fi"
    remote_sudo "$reboot_cmd" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}" || true

    if [[ "$wait_recovery" -eq 1 ]]; then
        log_info "Waiting for ${TARGET_HOST} to initiate reboot..."
        sleep 6
        local elapsed=0
        local check_interval=5
        while [[ $elapsed -lt $max_timeout ]]; do
            if remote_exec "uname -a" "${DEFAULT_SSH_CHECK_TIMEOUT_SEC:-15}" >/dev/null 2>&1; then
                local uptime_out
                uptime_out="$(remote_exec 'uptime' "${DEFAULT_SSH_CHECK_TIMEOUT_SEC:-15}" 2>/dev/null | tr -d '\r\n' || true)"
                log_success "Host ${TARGET_HOST} is back online after reboot! (${uptime_out})"
                return 0
            fi
            sleep "$check_interval"
            elapsed=$((elapsed + check_interval))
        done
        die "Host ${TARGET_HOST} did not recover within ${max_timeout}s after reboot."
    fi
}
