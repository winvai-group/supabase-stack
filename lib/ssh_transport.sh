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
# Internal Helpers
# ------------------------------------------------------------------------------

# Return 0 if stderr log indicates an SSH host key verification failure
_is_host_key_mismatch() {
    local err_log="$1"
    [[ -s "$err_log" ]] && grep -qE "(REMOTE HOST IDENTIFICATION HAS CHANGED|Host key verification failed|Offending (ECDSA|ED25519|RSA) key)" "$err_log" 2>/dev/null
}

# Print fail-closed remediation guidance on SSH host key mismatch
_report_host_key_mismatch() {
    local err_log="$1"
    local env_label="${TARGET_ENV:-dev}"
    local port_label="${TARGET_PORT:-${DEFAULT_SSH_PORT}}"
    cat "$err_log" >&2
    log_error "SSH host key verification FAILED for ${TARGET_HOST}:${port_label} (fail-closed; auto-refresh disabled)."
    log_error "Verify the server host key fingerprint out-of-band before trusting the new key."
    log_error "If the host was intentionally rebuilt, run: bin/supabase-stack -e ${env_label} clean-known-hosts"
}

# Execute a command with scoped askpass environment variables (no plaintext on disk)
_exec_with_askpass() {
    local helper_path="$1"
    local timeout_secs="$2"
    shift 2
    if [[ -n "$helper_path" ]]; then
        local jump_host
        jump_host="$(_get_askpass_jump_host)"
        DISPLAY="${DISPLAY:-:0}" \
            SSH_ASKPASS="$helper_path" \
            SSH_ASKPASS_REQUIRE="force" \
            SUPA_ASKPASS_JUMP_HOST="$jump_host" \
            SUPA_ASKPASS_JUMP_PASS="${TARGET_JUMP_PASS:-}" \
            SUPA_ASKPASS_TARGET_HOST="${TARGET_HOST:-}" \
            SUPA_ASKPASS_TARGET_PASS="${TARGET_PASS:-}" \
            timeout "${timeout_secs}s" "$@"
    else
        timeout "${timeout_secs}s" "$@"
    fi
}

# ------------------------------------------------------------------------------
# Remote Command Execution & Transfer Abstractions
# ------------------------------------------------------------------------------

# Module-scoped cleanup state for active transport temp files & askpass helpers
_SUPA_SSH_ERR_LOG=""
_SUPA_SSH_ASKPASS=""

_ssh_transport_cleanup() {
    if [[ -n "${_SUPA_SSH_ERR_LOG:-}" ]]; then
        rm -f "$_SUPA_SSH_ERR_LOG"
        _SUPA_SSH_ERR_LOG=""
    fi
    if [[ -n "${_SUPA_SSH_ASKPASS:-}" ]]; then
        _cleanup_askpass_helper "$_SUPA_SSH_ASKPASS" 2>/dev/null || true
        _SUPA_SSH_ASKPASS=""
    fi
}

# Execute remote command over SSH (fails closed on host key mismatch)
remote_exec() {
    local cmd="$1"
    local timeout_secs="${2:-${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}}"

    local helper_path=""
    if _needs_askpass; then
        helper_path=$(_build_askpass_helper)
    fi
    _SUPA_SSH_ASKPASS="$helper_path"
    _SUPA_SSH_ERR_LOG=""
    trap '_ssh_transport_cleanup' RETURN INT TERM

    local err_log
    err_log=$(mktemp /tmp/supa_ssh_err_XXXXXX)
    _SUPA_SSH_ERR_LOG="$err_log"
    local exit_code=0

    # Establish ControlMaster once and inspect stderr before spawning another TCP attempt
    _ensure_ssh_control_master "$helper_path" "$err_log" || exit_code=$?

    local -a ssh_opts=()
    mapfile -d '' -t ssh_opts < <(_build_ssh_opts_nul)
    if [[ -z "$helper_path" ]]; then
        ssh_opts=(-o "BatchMode=yes" "${ssh_opts[@]}")
    fi

    if [[ $exit_code -eq 0 ]]; then
        _exec_with_askpass "$helper_path" "$timeout_secs" \
            ssh -n "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" 2>"$err_log" || exit_code=$?
    fi

    if [[ $exit_code -ne 0 ]] && _is_host_key_mismatch "$err_log"; then
        ssh_reset_control_master
        _report_host_key_mismatch "$err_log"
        _ssh_transport_cleanup
        trap - RETURN INT TERM
        return "$exit_code"
    fi

    # Single-connection cooldown retry on transient reset / ufw limit (never on host key mismatch or reboot polls)
    if [[ "${SUPA_SSH_NO_RETRY:-0}" != "1" && $exit_code -ne 0 ]] && grep -qE "(Connection reset|Connection refused|broken pipe|Broken pipe|kex_exchange_identification|banner exchange)" "$err_log" 2>/dev/null; then
        local retry_delay="${SUPA_SSH_RETRY_DELAY_SEC:-32}"
        ssh_reset_control_master
        sleep "$retry_delay"
        exit_code=0
        _exec_with_askpass "$helper_path" "$timeout_secs" \
            ssh -n -o "ControlPersist=180" "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" 2>"$err_log" || exit_code=$?
        if [[ $exit_code -ne 0 ]] && _is_host_key_mismatch "$err_log"; then
            ssh_reset_control_master
            _report_host_key_mismatch "$err_log"
            _ssh_transport_cleanup
            trap - RETURN INT TERM
            return "$exit_code"
        fi
    fi

    if [[ $exit_code -ne 0 && -s "$err_log" ]]; then
        cat "$err_log" >&2
    fi

    _ssh_transport_cleanup
    trap - RETURN INT TERM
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
    _SUPA_SSH_ASKPASS="$helper_path"
    _SUPA_SSH_ERR_LOG=""
    trap '_ssh_transport_cleanup' RETURN INT TERM

    local -a raw_opts=()
    local -a ssh_opts=()
    mapfile -d '' -t raw_opts < <(_build_ssh_opts_nul)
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
    if [[ -z "$helper_path" ]]; then
        ssh_opts=(-o "BatchMode=yes" "${ssh_opts[@]}")
    fi

    local exit_code=0
    _exec_with_askpass "$helper_path" "$timeout_secs" \
        ssh -n "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" || exit_code=$?

    _ssh_transport_cleanup
    trap - RETURN INT TERM
    return "$exit_code"
}

# Internal shared SCP transfer handler (avoids tee process-substitution race & auto-TOFU)
_scp_transfer() {
    local src="$1"
    local dest="$2"
    local timeout_secs="$3"

    local helper_path=""
    if _needs_askpass; then
        helper_path=$(_build_askpass_helper)
    fi
    _SUPA_SSH_ASKPASS="$helper_path"
    _SUPA_SSH_ERR_LOG=""
    trap '_ssh_transport_cleanup' RETURN INT TERM

    local err_log
    err_log=$(mktemp /tmp/supa_scp_err_XXXXXX)
    _SUPA_SSH_ERR_LOG="$err_log"
    local exit_code=0

    _ensure_ssh_control_master "$helper_path" "$err_log" || exit_code=$?

    local -a scp_opts=()
    mapfile -d '' -t scp_opts < <(_build_scp_opts_nul)
    if [[ -z "$helper_path" ]]; then
        scp_opts=(-o "BatchMode=yes" "${scp_opts[@]}")
    fi

    if [[ $exit_code -eq 0 ]]; then
        _exec_with_askpass "$helper_path" "$timeout_secs" \
            scp -r "${scp_opts[@]}" "$src" "$dest" 2>"$err_log" || exit_code=$?
    fi

    if [[ $exit_code -ne 0 ]] && _is_host_key_mismatch "$err_log"; then
        ssh_reset_control_master
        _report_host_key_mismatch "$err_log"
        _ssh_transport_cleanup
        trap - RETURN INT TERM
        return "$exit_code"
    fi

    # Single-connection retry on transient drop / banner timeout (never on host key mismatch)
    if [[ $exit_code -eq 255 || $exit_code -eq 124 ]] || { [[ $exit_code -ne 0 ]] && grep -qE "(Connection timed out|Connection reset|Connection refused|Operation timed out|broken pipe|Broken pipe|kex_exchange_identification|banner exchange)" "$err_log" 2>/dev/null; }; then
        local retry_delay="${SUPA_SSH_RETRY_DELAY_SEC:-32}"
        ssh_reset_control_master
        sleep "$retry_delay"
        exit_code=0
        _exec_with_askpass "$helper_path" "$timeout_secs" \
            scp -r -o "ControlPersist=180" "${scp_opts[@]}" "$src" "$dest" 2>"$err_log" || exit_code=$?
        if [[ $exit_code -ne 0 ]] && _is_host_key_mismatch "$err_log"; then
            ssh_reset_control_master
            _report_host_key_mismatch "$err_log"
            _ssh_transport_cleanup
            trap - RETURN INT TERM
            return "$exit_code"
        fi
    fi

    if [[ $exit_code -ne 0 && -s "$err_log" ]]; then
        cat "$err_log" >&2
    fi

    _ssh_transport_cleanup
    trap - RETURN INT TERM
    return "$exit_code"
}

# Copy files to remote host via SCP (fails closed on host key mismatch)
remote_copy() {
    local src="$1"
    local dest="$2"
    local timeout_secs="${3:-${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}}"
    _scp_transfer "$src" "${TARGET_USER}@${TARGET_HOST}:${dest}" "$timeout_secs"
}

# Fetch files from remote host via SCP (fails closed on host key mismatch)
remote_fetch() {
    local src="$1"
    local dest="$2"
    local timeout_secs="${3:-${DEFAULT_OPERATION_TIMEOUT_SEC:-60}}"
    _scp_transfer "${TARGET_USER}@${TARGET_HOST}:${src}" "$dest" "$timeout_secs"
}

# Stream stdin to remote command over SSH
remote_stream_in() {
    local cmd="$1"
    local timeout_secs="${2:-${DEFAULT_EXTENDED_TIMEOUT_SEC:-300}}"

    local helper_path=""
    if _needs_askpass; then
        helper_path=$(_build_askpass_helper)
    fi
    _SUPA_SSH_ASKPASS="$helper_path"
    _SUPA_SSH_ERR_LOG=""
    trap '_ssh_transport_cleanup' RETURN INT TERM

    local err_log exit_code=0
    err_log=$(mktemp /tmp/supa_ssh_err_XXXXXX)
    _SUPA_SSH_ERR_LOG="$err_log"
    _ensure_ssh_control_master "$helper_path" "$err_log" || exit_code=$?
    if [[ $exit_code -ne 0 ]] && _is_host_key_mismatch "$err_log"; then
        ssh_reset_control_master
        _report_host_key_mismatch "$err_log"
        _ssh_transport_cleanup
        trap - RETURN INT TERM
        return "$exit_code"
    fi
    local -a ssh_opts=()
    mapfile -d '' -t ssh_opts < <(_build_ssh_opts_nul)
    if [[ -z "$helper_path" ]]; then
        ssh_opts=(-o "BatchMode=yes" "${ssh_opts[@]}")
    fi
    if [[ $exit_code -eq 0 ]]; then
        _exec_with_askpass "$helper_path" "$timeout_secs" \
            ssh "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" || exit_code=$?
    elif [[ -s "$err_log" ]]; then
        cat "$err_log" >&2
    fi

    _ssh_transport_cleanup
    trap - RETURN INT TERM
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
    _SUPA_SSH_ASKPASS="$helper_path"
    _SUPA_SSH_ERR_LOG=""
    trap '_ssh_transport_cleanup' RETURN INT TERM

    local err_log exit_code=0
    err_log=$(mktemp /tmp/supa_ssh_err_XXXXXX)
    _SUPA_SSH_ERR_LOG="$err_log"
    _ensure_ssh_control_master "$helper_path" "$err_log" || exit_code=$?
    if [[ $exit_code -ne 0 ]] && _is_host_key_mismatch "$err_log"; then
        ssh_reset_control_master
        _report_host_key_mismatch "$err_log"
        _ssh_transport_cleanup
        trap - RETURN INT TERM
        return "$exit_code"
    fi
    local -a ssh_opts=()
    mapfile -d '' -t ssh_opts < <(_build_ssh_opts_nul)
    if [[ -z "$helper_path" ]]; then
        ssh_opts=(-o "BatchMode=yes" "${ssh_opts[@]}")
    fi
    if [[ $exit_code -eq 0 ]]; then
        _exec_with_askpass "$helper_path" "$timeout_secs" \
            ssh -n "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" || exit_code=$?
    elif [[ -s "$err_log" ]]; then
        cat "$err_log" >&2
    fi

    _ssh_transport_cleanup
    trap - RETURN INT TERM
    return "$exit_code"
}

# Run command with sudo privileges on remote host without exposing password in argv
remote_sudo() {
    local cmd="$1"
    local timeout_secs="${2:-${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}}"

    local b64_cmd
    b64_cmd=$(printf '%s' "$cmd" | base64 | tr -d '\r\n')

    if [[ "${TARGET_USER}" == "root" ]]; then
        remote_exec "bash -c \"\$(printf '%s' '${b64_cmd}' | base64 -d)\"" "$timeout_secs"
    elif [[ -n "${TARGET_SUDO_PASS:-}" ]]; then
        # Pass sudo password exclusively over stdin; never interpolate into argv/shell text.
        printf '%s\n' "${TARGET_SUDO_PASS}" |
            remote_stream_in "sudo -S -p '' bash -c \"\$(printf '%s' '${b64_cmd}' | base64 -d)\"" "$timeout_secs"
    else
        remote_exec "sudo -n bash -c \"\$(printf '%s' '${b64_cmd}' | base64 -d)\"" "$timeout_secs"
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
    # systemctl reboot may immediately terminate the SSH transport
    remote_sudo "$reboot_cmd" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}" || true
    ssh_reset_control_master

    if [[ "$wait_recovery" -eq 1 ]]; then
        log_info "Waiting for ${TARGET_HOST} to complete reboot..."
        sleep 8
        local start_ts="$SECONDS"
        local check_interval=5
        local last_err=""
        local poll_err_file
        poll_err_file=$(mktemp /tmp/supa_reboot_poll_XXXXXX)
        while ((SECONDS - start_ts < max_timeout)); do
            local cur_boot_id=""
            cur_boot_id="$(SUPA_SSH_NO_RETRY=1 remote_exec 'cat /proc/sys/kernel/random/boot_id 2>/dev/null || true' "${DEFAULT_SSH_CHECK_TIMEOUT_SEC:-15}" 2>"$poll_err_file" | tr -d '[:space:]' || true)"
            if [[ -s "$poll_err_file" ]]; then
                last_err="$(tr '\n' ' ' <"$poll_err_file")"
            fi
            if [[ -n "$cur_boot_id" ]]; then
                if [[ -z "$pre_boot_id" || "$cur_boot_id" != "$pre_boot_id" ]]; then
                    local uptime_out
                    uptime_out="$(SUPA_SSH_NO_RETRY=1 remote_exec 'uptime' "${DEFAULT_SSH_CHECK_TIMEOUT_SEC:-15}" 2>/dev/null | tr -d '\r\n' || true)"
                    rm -f "$poll_err_file"
                    log_success "Host ${TARGET_HOST} is back online after reboot! (${uptime_out})"
                    return 0
                fi
                last_err="boot_id unchanged (reboot has not completed yet)"
            elif [[ -z "$pre_boot_id" ]] && SUPA_SSH_NO_RETRY=1 remote_exec "uname -a" "${DEFAULT_SSH_CHECK_TIMEOUT_SEC:-15}" >/dev/null 2>"$poll_err_file"; then
                local uptime_out
                uptime_out="$(SUPA_SSH_NO_RETRY=1 remote_exec 'uptime' "${DEFAULT_SSH_CHECK_TIMEOUT_SEC:-15}" 2>/dev/null | tr -d '\r\n' || true)"
                rm -f "$poll_err_file"
                log_success "Host ${TARGET_HOST} is back online after reboot! (${uptime_out})"
                return 0
            fi
            sleep "$check_interval"
        done
        rm -f "$poll_err_file"
        [[ -n "$last_err" ]] && log_error "Last reboot poll diagnostic: ${last_err}"
        die "Host ${TARGET_HOST} did not recover within ${max_timeout}s after reboot."
    fi
}
