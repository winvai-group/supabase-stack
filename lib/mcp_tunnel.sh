#!/usr/bin/env bash
# ==============================================================================
# lib/mcp_tunnel.sh - Secure SSH Tunnel Lifecycle for Studio MCP Access
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================
# Manages foreground and background SSH port-forwarding tunnels to the target
# host's loopback-bound Studio MCP endpoint without exposing WAN ports.
# ==============================================================================

if [[ -n "${_SUPA_MCP_TUNNEL_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_MCP_TUNNEL_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"

# Resolve local MCP tunnel port for the given environment profile
_resolve_mcp_local_port() {
    local target_env="${1:-dev}"
    local custom_port="${2:-}"

    if [[ -n "$custom_port" ]]; then
        echo "$custom_port"
        return 0
    fi

    case "$target_env" in
        dev)
            echo "${DEV_MCP_LOCAL_PORT:-${MCP_LOCAL_PORT:-${DEFAULT_MCP_DEV_LOCAL_PORT}}}"
            ;;
        stage)
            echo "${STAGE_MCP_LOCAL_PORT:-${DEFAULT_MCP_STAGE_LOCAL_PORT}}"
            ;;
        prod)
            echo "${PROD_MCP_LOCAL_PORT:-${DEFAULT_MCP_PROD_LOCAL_PORT}}"
            ;;
        *)
            echo "${DEFAULT_MCP_LOCAL_PORT}"
            ;;
    esac
}

# Return 0 if PID is a live non-ssh process that must never be killed by tunnel stop
_is_live_non_ssh_pid() {
    local pid="$1"
    if kill -0 "$pid" 2>/dev/null; then
        local comm=""
        comm="$(ps -p "$pid" -o comm= 2>/dev/null | tr -d '[:space:]' || true)"
        if [[ -n "$comm" && "$comm" != "ssh" ]]; then
            return 0
        fi
    fi
    return 1
}

# List SSH tunnel PIDs listening on the given local MCP tunnel port
_list_tunnel_pids() {
    local local_port="$1"
    local -a pids=()

    if command -v lsof >/dev/null 2>&1; then
        while IFS= read -r pid; do
            [[ -n "$pid" ]] || continue
            _is_live_non_ssh_pid "$pid" && continue
            pids+=("$pid")
        done < <(lsof -tiTCP:"${local_port}" -sTCP:LISTEN 2>/dev/null || true)
    fi

    if [[ ${#pids[@]} -eq 0 ]] && command -v fuser >/dev/null 2>&1; then
        while IFS= read -r pid; do
            [[ -n "$pid" ]] || continue
            _is_live_non_ssh_pid "$pid" && continue
            pids+=("$pid")
        done < <(fuser "${local_port}/tcp" 2>/dev/null || true)
    fi

    if [[ ${#pids[@]} -eq 0 ]] && command -v pgrep >/dev/null 2>&1; then
        while IFS= read -r pid; do
            [[ -n "$pid" ]] && pids+=("$pid")
        done < <(pgrep -f "^ssh .*-L ${local_port}:" 2>/dev/null || true)
    fi

    if [[ ${#pids[@]} -gt 0 ]]; then
        printf '%s\n' "${pids[@]}" | sort -u
    fi
}

# CLI command: Terminate active background MCP SSH tunnel
cmd_mcp_tunnel_stop() {
    local target_env="${TARGET_ENV:-dev}"
    local custom_local_port=""

    while [[ $# -gt 0 ]]; do
        case "$1" in
            dev | stage | prod)
                target_env="$1"
                shift
                ;;
            --port | -p)
                custom_local_port="$2"
                shift 2
                ;;
            [0-9]*)
                custom_local_port="$1"
                shift
                ;;
            stop | --stop)
                shift
                ;;
            *)
                shift
                ;;
        esac
    done

    resolve_env "$target_env" 2>/dev/null || true

    local local_port
    local_port="$(_resolve_mcp_local_port "$target_env" "$custom_local_port")"

    log_step "Stopping MCP SSH tunnel on ${DEFAULT_LOOPBACK_IP}:${local_port} (${target_env})..."

    local -a pids=()
    while IFS= read -r pid; do
        [[ -n "$pid" ]] && pids+=("$pid")
    done < <(_list_tunnel_pids "$local_port")

    if [[ ${#pids[@]} -gt 0 ]]; then
        for pid in "${pids[@]}"; do
            kill -15 "$pid" 2>/dev/null || kill -9 "$pid" 2>/dev/null || true
        done
        sleep 1
        log_success "MCP SSH tunnel on ${DEFAULT_LOOPBACK_IP}:${local_port} (${target_env}) successfully terminated."
    else
        log_info "No active MCP SSH tunnel found on ${DEFAULT_LOOPBACK_IP}:${local_port} (${target_env})."
    fi
}

# CLI command: Establish secure SSH tunnel for MCP access
cmd_mcp_tunnel() {
    local target_env="${TARGET_ENV:-dev}"
    local custom_local_port=""
    local remote_port="${DEFAULT_MCP_LOCAL_PORT}"
    local background=0
    local is_stop=0

    while [[ $# -gt 0 ]]; do
        case "$1" in
            stop | --stop | -k | kill | close)
                is_stop=1
                shift
                ;;
            dev | stage | prod)
                target_env="$1"
                shift
                ;;
            --port | -p)
                custom_local_port="$2"
                shift 2
                ;;
            --background | -d)
                background=1
                shift
                ;;
            *)
                log_warn "Unknown mcp-tunnel argument: $1"
                shift
                ;;
        esac
    done

    if [[ "$is_stop" -eq 1 ]]; then
        cmd_mcp_tunnel_stop "$target_env" ${custom_local_port:+--port "$custom_local_port"}
        return 0
    fi

    resolve_env "$target_env"

    local local_port
    local_port="$(_resolve_mcp_local_port "$target_env" "$custom_local_port")"

    if [[ -z "${TARGET_HOST:-}" ]]; then
        die "Target host for environment '${target_env}' is not configured."
    fi

    log_step "Establishing secure MCP SSH tunnel to ${target_env} (${TARGET_USER}@${TARGET_HOST}:${TARGET_PORT:-${DEFAULT_SSH_PORT}})"
    log_info "Tunnel routing: http://${DEFAULT_LOOPBACK_IP}:${local_port} -> ${TARGET_HOST}:${DEFAULT_LOOPBACK_IP}:${remote_port}"

    local helper_path=""
    if type _needs_askpass >/dev/null 2>&1 && _needs_askpass; then
        helper_path=$(_build_askpass_helper)
    fi

    local -a raw_ssh_opts=()
    local -a ssh_opts=()
    mapfile -d '' -t raw_ssh_opts < <(_build_ssh_opts_nul "$target_env")
    local stripped_cm=0 idx=0
    while [[ $idx -lt ${#raw_ssh_opts[@]} ]]; do
        local opt="${raw_ssh_opts[$idx]}"
        if [[ "$opt" == "-o" && $((idx + 1)) -lt ${#raw_ssh_opts[@]} ]]; then
            local next_opt="${raw_ssh_opts[$((idx + 1))]}"
            if [[ "$next_opt" == ControlMaster=* || "$next_opt" == ControlPath=* ]]; then
                stripped_cm=1
                idx=$((idx + 2))
                continue
            fi
        elif [[ "$opt" == -oControlMaster=* || "$opt" == -oControlPath=* ]]; then
            stripped_cm=1
            idx=$((idx + 1))
            continue
        fi
        ssh_opts+=("$opt")
        idx=$((idx + 1))
    done
    if [[ "$stripped_cm" -eq 1 ]]; then
        ssh_opts+=(-o "ControlMaster=no" -o "ControlPath=none")
    fi

    local exit_code=0
    local jump_host=""
    if [[ -n "$helper_path" ]]; then
        jump_host="$(_get_askpass_jump_host)"
    fi
    _MCP_TUNNEL_TMP_OUT=""
    _MCP_TUNNEL_TMP_ERR=""
    _MCP_TUNNEL_ASKPASS="$helper_path"
    _mcp_tunnel_cleanup() {
        [[ -n "${_MCP_TUNNEL_TMP_OUT:-}" ]] && rm -f "$_MCP_TUNNEL_TMP_OUT"
        [[ -n "${_MCP_TUNNEL_TMP_ERR:-}" ]] && rm -f "$_MCP_TUNNEL_TMP_ERR"
        _MCP_TUNNEL_TMP_OUT=""
        _MCP_TUNNEL_TMP_ERR=""
        if [[ -n "${_MCP_TUNNEL_ASKPASS:-}" ]]; then
            _cleanup_askpass_helper "$_MCP_TUNNEL_ASKPASS" 2>/dev/null || true
            _MCP_TUNNEL_ASKPASS=""
        fi
    }
    if [[ "$background" -eq 1 ]]; then
        local pre_pids ssh_out ssh_err
        pre_pids="$(_list_tunnel_pids "$local_port" || true)"
        ssh_out=$(mktemp /tmp/supa_mcp_out_XXXXXX)
        ssh_err=$(mktemp /tmp/supa_mcp_err_XXXXXX)
        _MCP_TUNNEL_TMP_OUT="$ssh_out"
        _MCP_TUNNEL_TMP_ERR="$ssh_err"
        trap '_mcp_tunnel_cleanup' INT TERM EXIT

        if [[ -n "$helper_path" ]]; then
            DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
                SUPA_ASKPASS_JUMP_HOST="$jump_host" \
                SUPA_ASKPASS_JUMP_PASS="${TARGET_JUMP_PASS:-}" \
                SUPA_ASKPASS_TARGET_HOST="${TARGET_HOST:-}" \
                SUPA_ASKPASS_TARGET_PASS="${TARGET_PASS:-}" \
                ssh -f -N -o ExitOnForwardFailure=yes -L "${local_port}:${DEFAULT_LOOPBACK_IP}:${remote_port}" "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" </dev/null >"$ssh_out" 2>"$ssh_err" || exit_code=$?
        else
            ssh -f -N -o ExitOnForwardFailure=yes -L "${local_port}:${DEFAULT_LOOPBACK_IP}:${remote_port}" "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" </dev/null >"$ssh_out" 2>"$ssh_err" || exit_code=$?
        fi
        [[ -s "$ssh_out" ]] && cat "$ssh_out"
        if [[ $exit_code -ne 0 && -s "$ssh_err" ]]; then
            cat "$ssh_err" >&2
        fi
        _mcp_tunnel_cleanup
        trap - INT TERM EXIT
        if [[ $exit_code -ne 0 ]]; then
            die "Failed to establish background MCP SSH tunnel (exit code $exit_code)."
        fi

        # Probe active loopback forwarding with JSON-RPC initialize (up to 5s retry loop)
        local mcp_payload='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"supabase-stack-probe","version":"1.0"}}}'
        local probe_ok=0
        local probe_code="000"
        local attempt
        for attempt in 1 2 3 4 5; do
            probe_code=$(curl -sS -o /dev/null -w "%{http_code}" \
                --max-time 5 --connect-timeout 3 \
                -X POST \
                -H "Content-Type: application/json" \
                -H "Accept: application/json, text/event-stream" \
                -H "MCP-Protocol-Version: 2025-06-18" \
                -d "$mcp_payload" \
                "http://${DEFAULT_LOOPBACK_IP}:${local_port}/mcp" 2>/dev/null || echo "000")
            if [[ "$probe_code" == "${HTTP_STATUS_OK:-200}" ]]; then
                probe_ok=1
                break
            fi
            [[ "$attempt" -lt 5 ]] && sleep 1
        done

        if [[ "$probe_ok" -ne 1 ]]; then
            local post_pids pid
            post_pids="$(_list_tunnel_pids "$local_port" || true)"
            for pid in $post_pids; do
                if ! grep -qx "$pid" <<<"$pre_pids"; then
                    kill -15 "$pid" 2>/dev/null || kill -9 "$pid" 2>/dev/null || true
                fi
            done
            die "MCP SSH tunnel loopback probe failed (HTTP ${probe_code} on http://${DEFAULT_LOOPBACK_IP}:${local_port}/mcp). Verify 'AllowTcpForwarding yes' in ${TARGET_HOST} sshd_config and that the target stack is deployed with MCP_MODE=\"ssh-tunnel\"."
        fi

        log_success "MCP SSH tunnel active and verified in background on ${DEFAULT_LOOPBACK_IP}:${local_port}."
        log_info "To close tunnel: ./bin/supabase-stack mcp-tunnel stop ${target_env} (or: ./bin/supabase-stack mcp-tunnel-stop ${target_env})"
    else
        log_info "Press Ctrl+C to terminate tunnel."
        trap '_mcp_tunnel_cleanup' INT TERM EXIT
        if [[ -n "$helper_path" ]]; then
            DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
                SUPA_ASKPASS_JUMP_HOST="$jump_host" \
                SUPA_ASKPASS_JUMP_PASS="${TARGET_JUMP_PASS:-}" \
                SUPA_ASKPASS_TARGET_HOST="${TARGET_HOST:-}" \
                SUPA_ASKPASS_TARGET_PASS="${TARGET_PASS:-}" \
                ssh -N -o ExitOnForwardFailure=yes -L "${local_port}:${DEFAULT_LOOPBACK_IP}:${remote_port}" "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" || exit_code=$?
        else
            ssh -N -o ExitOnForwardFailure=yes -L "${local_port}:${DEFAULT_LOOPBACK_IP}:${remote_port}" "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" || exit_code=$?
        fi
        _mcp_tunnel_cleanup
        trap - INT TERM EXIT
        if [[ $exit_code -ne 0 && $exit_code -ne 130 ]]; then
            die "MCP SSH tunnel terminated with error (exit code $exit_code)."
        fi
    fi
}
