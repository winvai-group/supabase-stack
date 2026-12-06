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
    if command -v lsof >/dev/null 2>&1; then
        while IFS= read -r pid; do
            [[ -n "$pid" ]] && pids+=("$pid")
        done < <(lsof -ti :"${local_port}" 2>/dev/null || true)
    fi

    if [[ ${#pids[@]} -eq 0 ]] && command -v fuser >/dev/null 2>&1; then
        while IFS= read -r pid; do
            [[ -n "$pid" ]] && pids+=("$pid")
        done < <(fuser "${local_port}/tcp" 2>/dev/null || true)
    fi

    if [[ ${#pids[@]} -eq 0 ]] && command -v pgrep >/dev/null 2>&1; then
        while IFS= read -r pid; do
            [[ -n "$pid" ]] && pids+=("$pid")
        done < <(pgrep -f "ssh.*-L ${local_port}:" 2>/dev/null || true)
    fi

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

    local -a ssh_opts=()
    read -r -a ssh_opts <<<"$(build_ssh_options "$target_env")"

    local exit_code=0
    if [[ "$background" -eq 1 ]]; then
        if [[ -n "$helper_path" ]]; then
            DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
                ssh -f -N -L "${local_port}:${DEFAULT_LOOPBACK_IP}:${remote_port}" "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" || exit_code=$?
        else
            ssh -f -N -L "${local_port}:${DEFAULT_LOOPBACK_IP}:${remote_port}" "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" || exit_code=$?
        fi
        _cleanup_askpass_helper "$helper_path"
        if [[ $exit_code -ne 0 ]]; then
            die "Failed to establish background MCP SSH tunnel (exit code $exit_code)."
        fi
        log_success "MCP SSH tunnel active in background on ${DEFAULT_LOOPBACK_IP}:${local_port}."
        log_info "To close tunnel: ./bin/supabase-stack mcp-tunnel stop ${target_env} (or: ./bin/supabase-stack mcp-tunnel-stop ${target_env})"
    else
        log_info "Press Ctrl+C to terminate tunnel."
        trap '_cleanup_askpass_helper "'"$helper_path"'" 2>/dev/null || true' INT TERM EXIT
        if [[ -n "$helper_path" ]]; then
            DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
                ssh -N -L "${local_port}:${DEFAULT_LOOPBACK_IP}:${remote_port}" "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" || exit_code=$?
        else
            ssh -N -L "${local_port}:${DEFAULT_LOOPBACK_IP}:${remote_port}" "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" || exit_code=$?
        fi
        trap - INT TERM EXIT
        _cleanup_askpass_helper "$helper_path"
        if [[ $exit_code -ne 0 && $exit_code -ne 130 ]]; then
            die "MCP SSH tunnel terminated with error (exit code $exit_code)."
        fi
    fi
}
