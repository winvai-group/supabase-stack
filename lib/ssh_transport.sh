#!/usr/bin/env bash
# ==============================================================================
# lib/ssh_transport.sh - Remote SSH/SCP transport operations & command execution
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_SSH_TRANSPORT_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_SSH_TRANSPORT_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/known_hosts.sh
source "$(dirname "${BASH_SOURCE[0]}")/known_hosts.sh"
# shellcheck source=lib/ssh_auth.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh_auth.sh"

# ------------------------------------------------------------------------------
# Remote Command Execution & Transfer Abstractions
# ------------------------------------------------------------------------------

# Execute remote command over SSH with automatic known_hosts auto-remediation
remote_exec() {
    local cmd="$1"
    local timeout_secs="${2:-$DEFAULT_SSH_TIMEOUT}"

    local helper_path=""
    if _needs_askpass; then
        helper_path=$(_build_askpass_helper)
    fi

    _ensure_ssh_control_master "$helper_path"

    local -a ssh_opts
    read -r -a ssh_opts <<<"$(_build_ssh_opts)"

    local err_log
    err_log=$(mktemp /tmp/supa_ssh_err_XXXXXX)
    local exit_code=0

    if [[ -n "$helper_path" ]]; then
        DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
            timeout "${timeout_secs}s" ssh -n "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" 2>"$err_log" || exit_code=$?
    else
        timeout "${timeout_secs}s" ssh -n -o BatchMode=yes "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" 2>"$err_log" || exit_code=$?
    fi

    # Host key mismatch detection & transparent retry
    if [[ $exit_code -ne 0 ]] && grep -qE "(REMOTE HOST IDENTIFICATION HAS CHANGED|Host key verification failed|Offending (ECDSA|ED25519|RSA) key)" "$err_log" 2>/dev/null; then
        log_warn "Host key verification failed for ${TARGET_HOST}:${TARGET_PORT}. Safely refreshing known_hosts..."
        ssh_reset_control_master
        ssh_auto_remediate_known_hosts
        _ensure_ssh_control_master "$helper_path"
        read -r -a ssh_opts <<<"$(_build_ssh_opts)"
        exit_code=0
        if [[ -n "$helper_path" ]]; then
            DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
                timeout "${timeout_secs}s" ssh -n "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" 2>"$err_log" || exit_code=$?
        else
            timeout "${timeout_secs}s" ssh -n -o BatchMode=yes "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" 2>"$err_log" || exit_code=$?
        fi
    # Transient connection reset / UFW rate-limit cooldown retry
    elif [[ $exit_code -ne 0 ]] && grep -qE "(Connection reset|Connection refused|broken pipe|Broken pipe|kex_exchange_identification|banner exchange)" "$err_log" 2>/dev/null; then
        local retry_delay
        for retry_delay in 8 15; do
            ssh_reset_control_master
            sleep "$retry_delay"
            _ensure_ssh_control_master "$helper_path"
            exit_code=0
            if [[ -n "$helper_path" ]]; then
                DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
                    timeout "${timeout_secs}s" ssh -n "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" 2>"$err_log" || exit_code=$?
            else
                timeout "${timeout_secs}s" ssh -n -o BatchMode=yes "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" 2>"$err_log" || exit_code=$?
            fi
            [[ $exit_code -eq 0 ]] && break
        done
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

    local -a raw_opts=()
    local -a ssh_opts=()
    read -r -a raw_opts <<<"$(_build_ssh_opts)"
    local idx=0 opt next_opt
    while [[ $idx -lt ${#raw_opts[@]} ]]; do
        opt="${raw_opts[$idx]}"
        if [[ "$opt" == "-o" && $((idx + 1)) -lt ${#raw_opts[@]} ]]; then
            next_opt="${raw_opts[$((idx + 1))]}"
            if [[ "$next_opt" == ControlMaster=* || "$next_opt" == ControlPath=* ]]; then
                idx=$((idx + 2))
                continue
            fi
        elif [[ "$opt" == -oControlMaster=* || "$opt" == -oControlPath=* ]]; then
            idx=$((idx + 1))
            continue
        fi
        ssh_opts+=("$opt")
        idx=$((idx + 1))
    done
    ssh_opts+=(-o "ControlMaster=no" -o "ControlPath=none")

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

    _ensure_ssh_control_master "$helper_path"

    local -a scp_opts
    read -r -a scp_opts <<<"$(_build_scp_opts)"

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
        read -r -a scp_opts <<<"$(_build_scp_opts)"
        exit_code=0
        if [[ -n "$helper_path" ]]; then
            DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
                timeout "${timeout_secs}s" scp -r "${scp_opts[@]}" "$src" "${TARGET_USER}@${TARGET_HOST}:${dest}" || exit_code=$?
        else
            timeout "${timeout_secs}s" scp -r -o BatchMode=yes "${scp_opts[@]}" "$src" "${TARGET_USER}@${TARGET_HOST}:${dest}" || exit_code=$?
        fi
    # Transient connection drop / banner timeout detection & fast retry
    elif [[ $exit_code -eq 255 || $exit_code -eq 124 ]] || { [[ $exit_code -ne 0 ]] && grep -qE "(Connection timed out|Connection reset|Connection refused|Operation timed out|broken pipe|Broken pipe|kex_exchange_identification|banner exchange)" "$err_log" 2>/dev/null; }; then
        sleep 2
        exit_code=0
        if [[ -n "$helper_path" ]]; then
            DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
                timeout "${timeout_secs}s" scp -r "${scp_opts[@]}" "$src" "${TARGET_USER}@${TARGET_HOST}:${dest}" 2>"$err_log" || exit_code=$?
        else
            timeout "${timeout_secs}s" scp -r -o BatchMode=yes "${scp_opts[@]}" "$src" "${TARGET_USER}@${TARGET_HOST}:${dest}" 2>"$err_log" || exit_code=$?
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
    local timeout_secs="${3:-${DEFAULT_OPERATION_TIMEOUT_SEC:-60}}"

    local helper_path=""
    if _needs_askpass; then
        helper_path=$(_build_askpass_helper)
    fi

    _ensure_ssh_control_master "$helper_path"

    local -a scp_opts
    read -r -a scp_opts <<<"$(_build_scp_opts)"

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
        read -r -a scp_opts <<<"$(_build_scp_opts)"
        exit_code=0
        if [[ -n "$helper_path" ]]; then
            DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
                timeout "${timeout_secs}s" scp -r "${scp_opts[@]}" "${TARGET_USER}@${TARGET_HOST}:${src}" "$dest" || exit_code=$?
        else
            timeout "${timeout_secs}s" scp -r -o BatchMode=yes "${scp_opts[@]}" "${TARGET_USER}@${TARGET_HOST}:${src}" "$dest" || exit_code=$?
        fi
    # Transient connection drop / banner timeout detection & fast retry
    elif [[ $exit_code -eq 255 || $exit_code -eq 124 ]] || { [[ $exit_code -ne 0 ]] && grep -qE "(Connection timed out|Connection reset|Connection refused|Operation timed out|broken pipe|Broken pipe|kex_exchange_identification|banner exchange)" "$err_log" 2>/dev/null; }; then
        sleep 2
        exit_code=0
        if [[ -n "$helper_path" ]]; then
            DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
                timeout "${timeout_secs}s" scp -r "${scp_opts[@]}" "${TARGET_USER}@${TARGET_HOST}:${src}" "$dest" 2>"$err_log" || exit_code=$?
        else
            timeout "${timeout_secs}s" scp -r -o BatchMode=yes "${scp_opts[@]}" "${TARGET_USER}@${TARGET_HOST}:${src}" "$dest" 2>"$err_log" || exit_code=$?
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

    _ensure_ssh_control_master "$helper_path"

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

    _ensure_ssh_control_master "$helper_path"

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
    local pre_boot_id=""
    if [[ "$wait_recovery" -eq 1 ]]; then
        pre_boot_id="$(remote_exec 'cat /proc/sys/kernel/random/boot_id 2>/dev/null || true' "${DEFAULT_SSH_CHECK_TIMEOUT_SEC:-15}" 2>/dev/null | tr -d '[:space:]' || true)"
    fi

    log_step "Triggering graceful host reboot on ${TARGET_USER}@${TARGET_HOST}:${port_label} [${env_label^^}]"
    local reboot_cmd="if command -v systemd-run >/dev/null 2>&1; then systemd-run --no-block systemctl reboot; else nohup bash -c 'sleep 2 && systemctl reboot' >/dev/null 2>&1 & fi"
    remote_sudo "$reboot_cmd" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}" || true
    ssh_reset_control_master

    if [[ "$wait_recovery" -eq 1 ]]; then
        log_info "Waiting for ${TARGET_HOST} to complete reboot..."
        sleep 8
        local elapsed=0
        local check_interval=5
        while [[ $elapsed -lt $max_timeout ]]; do
            local cur_boot_id=""
            cur_boot_id="$(remote_exec 'cat /proc/sys/kernel/random/boot_id 2>/dev/null || true' "${DEFAULT_SSH_CHECK_TIMEOUT_SEC:-15}" 2>/dev/null | tr -d '[:space:]' || true)"
            if [[ -n "$cur_boot_id" ]]; then
                if [[ -z "$pre_boot_id" || "$cur_boot_id" != "$pre_boot_id" ]]; then
                    local uptime_out
                    uptime_out="$(remote_exec 'uptime' "${DEFAULT_SSH_CHECK_TIMEOUT_SEC:-15}" 2>/dev/null | tr -d '\r\n' || true)"
                    log_success "Host ${TARGET_HOST} is back online after reboot! (${uptime_out})"
                    return 0
                fi
            elif [[ -z "$pre_boot_id" ]] && remote_exec "uname -a" "${DEFAULT_SSH_CHECK_TIMEOUT_SEC:-15}" >/dev/null 2>&1; then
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
