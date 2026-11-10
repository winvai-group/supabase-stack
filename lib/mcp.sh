#!/usr/bin/env bash
# ==============================================================================
# lib/mcp.sh - Secure Model Context Protocol (MCP) Configuration & Tooling
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================
# Enforces official Supabase self-hosting MCP security standards:
# - Default out-of-the-box state: MCP completely blocked (Envoy RBAC DENY).
# - Secure ssh-tunnel mode: api-gw bound to 127.0.0.1, Envoy RBAC allows only
#   loopback and Docker bridge gateway; WAN is blocked (403 Forbidden).
# - SSH tunnel management and AI agent configuration generation.
# ==============================================================================

if [[ -n "${_SUPA_MCP_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_MCP_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"

# Detect Docker bridge gateway IP on the target host
resolve_docker_bridge_gateway() {
    local detect_cmd="docker inspect supabase-envoy --format '{{range .NetworkSettings.Networks}}{{println .Gateway}}{{end}}' 2>/dev/null | head -n1 || true"
    local gateway_ip
    gateway_ip=$(remote_exec "$detect_cmd" "${DEFAULT_PREFLIGHT_TIMEOUT_SEC:-6}" 2>/dev/null || echo "")
    gateway_ip=$(echo "$gateway_ip" | tr -d '\r\n[:space:]')

    if [[ -z "$gateway_ip" ]]; then
        local net_cmd="docker network inspect supabase-project_default --format '{{range .IPAM.Config}}{{println .Gateway}}{{end}}' 2>/dev/null | head -n1 || true"
        gateway_ip=$(remote_exec "$net_cmd" "${DEFAULT_PREFLIGHT_TIMEOUT_SEC:-6}" 2>/dev/null || echo "")
        gateway_ip=$(echo "$gateway_ip" | tr -d '\r\n[:space:]')
    fi

    if [[ -z "$gateway_ip" ]]; then
        gateway_ip="${DEFAULT_DOCKER_BRIDGE_GATEWAY_IP}"
    fi

    echo "$gateway_ip"
}

# Configure Studio MCP Envoy RBAC and database role on target host
configure_target_mcp() {
    local mcp_mode="${TARGET_MCP_MODE:-${DEFAULT_MCP_MODE}}"
    log_step "Configuring Studio Model Context Protocol (MCP) in mode '${mcp_mode}' on ${TARGET_HOST}"

    local gateway_ip="${DEFAULT_DOCKER_BRIDGE_GATEWAY_IP}"
    if [[ "$mcp_mode" == "ssh-tunnel" ]]; then
        gateway_ip=$(resolve_docker_bridge_gateway)
        log_info "Detected target Docker bridge gateway: ${gateway_ip}"
    fi

    local config_script="set -Eeuo pipefail
cd '${INSTALL_DIR}'

mcp_mode='${mcp_mode}'
gateway_ip='${gateway_ip}'
envoy_template='volumes/api/envoy/lds.template.yaml'

if [ -f \"\$envoy_template\" ]; then
    python3 - \"\$envoy_template\" \"\$mcp_mode\" \"\$gateway_ip\" << 'EOF_PYTHON'
import sys, re

filepath = sys.argv[1]
mode = sys.argv[2]
gw_ip = sys.argv[3]

with open(filepath, 'r') as f:
    c = f.read()

deny_rbac = '''                            rbac:
                              rules:
                                action: DENY
                                policies:
                                  deny_all:
                                    permissions:
                                      - any: true
                                    principals:
                                      - any: true'''

allow_rbac = f'''                            rbac:
                              rules:
                                action: ALLOW
                                policies:
                                  allow_local:
                                    permissions:
                                      - any: true
                                    principals:
                                      - direct_remote_ip:
                                          address_prefix: 127.0.0.1
                                          prefix_len: 32
                                      - direct_remote_ip:
                                          address_prefix: ::1
                                          prefix_len: 128
                                      - direct_remote_ip:
                                          address_prefix: {gw_ip}
                                          prefix_len: 32'''

target = allow_rbac if mode == 'ssh-tunnel' else deny_rbac
if re.search(r'type\.googleapis\.com/envoy\.extensions\.filters\.http\.rbac\.v3\.RBACPerRoute', c):
    pattern = r'(prefix:\s*(?:/api)?/mcp\b.*?envoy\.filters\.http\.rbac:\s*\n\s*\'@type\':\s*>-?\s*\n\s*type\.googleapis\.com/envoy\.extensions\.filters\.http\.rbac\.v3\.RBACPerRoute\n).*?(?=\n\s*- match:)'
else:
    pattern = r'(prefix:\s*(?:/api)?/mcp\b.*?envoy\.filters\.http\.rbac:\n).*?(?=\n\s*- match:)'
new_c = re.sub(pattern, r'\g<1>' + target, c, flags=re.S)

with open(filepath, 'w') as f:
    f.write(new_c)
EOF_PYTHON
fi
"

    remote_exec "$config_script" "${DEFAULT_COMMAND_TIMEOUT_SEC:-30}"

    # Database role handling
    if [[ "$mcp_mode" == "ssh-tunnel" ]]; then
        local mcp_role_cmd="cd '${INSTALL_DIR}' && pg_pass=\$(grep '^POSTGRES_PASSWORD=' .env 2>/dev/null | cut -d= -f2-) && docker compose exec -T db psql -U supabase_admin -d postgres -c \"ALTER ROLE supabase_read_only_user WITH PASSWORD '\$pg_pass';\" 2>/dev/null || true"
        remote_exec "$mcp_role_cmd" "${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}"
        log_success "Studio MCP configured in secure ssh-tunnel mode (Envoy RBAC allow_local: 127.0.0.1 & ${gateway_ip})."
    else
        local mcp_disable_cmd="cd '${INSTALL_DIR}' && docker compose exec -T db psql -U supabase_admin -d postgres -c \"ALTER ROLE supabase_read_only_user WITH PASSWORD NULL;\" 2>/dev/null || true"
        remote_exec "$mcp_disable_cmd" "${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}"
        log_success "Studio MCP disabled (Envoy RBAC deny_all enforced, database role unassigned)."
    fi
}

# CLI command: Terminate active background MCP SSH tunnel
cmd_mcp_tunnel_stop() {
    local target_env="${TARGET_ENV:-dev}"
    local custom_local_port=""

    while [[ $# -gt 0 ]]; do
        case "$1" in
            dev|stage|prod)
                target_env="$1"
                shift
                ;;
            --port|-p)
                custom_local_port="$2"
                shift 2
                ;;
            [0-9]*)
                custom_local_port="$1"
                shift
                ;;
            stop|--stop)
                shift
                ;;
            *)
                shift
                ;;
        esac
    done

    resolve_env "$target_env" 2>/dev/null || true

    local local_port="$custom_local_port"
    if [[ -z "$local_port" ]]; then
        case "$target_env" in
            dev)
                local_port="${DEV_MCP_LOCAL_PORT:-${MCP_LOCAL_PORT:-${DEFAULT_MCP_DEV_LOCAL_PORT}}}"
                ;;
            stage)
                local_port="${STAGE_MCP_LOCAL_PORT:-${DEFAULT_MCP_STAGE_LOCAL_PORT}}"
                ;;
            prod)
                local_port="${PROD_MCP_LOCAL_PORT:-${DEFAULT_MCP_PROD_LOCAL_PORT}}"
                ;;
            *)
                local_port="${DEFAULT_MCP_LOCAL_PORT:-8000}"
                ;;
        esac
    fi

    log_step "Stopping MCP SSH tunnel on 127.0.0.1:${local_port} (${target_env})..."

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
        log_success "MCP SSH tunnel on 127.0.0.1:${local_port} (${target_env}) successfully terminated."
    else
        log_info "No active MCP SSH tunnel found on 127.0.0.1:${local_port} (${target_env})."
    fi
}

# CLI command: Establish secure SSH tunnel for MCP access
cmd_mcp_tunnel() {
    local target_env="${TARGET_ENV:-dev}"
    local custom_local_port=""
    local remote_port="${DEFAULT_MCP_LOCAL_PORT:-8000}"
    local background=0
    local is_stop=0

    while [[ $# -gt 0 ]]; do
        case "$1" in
            stop|--stop|-k|kill|close)
                is_stop=1
                shift
                ;;
            dev|stage|prod)
                target_env="$1"
                shift
                ;;
            --port|-p)
                custom_local_port="$2"
                shift 2
                ;;
            --background|-d)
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

    local local_port="$custom_local_port"
    if [[ -z "$local_port" ]]; then
        case "$target_env" in
            dev)
                local_port="${DEV_MCP_LOCAL_PORT:-${MCP_LOCAL_PORT:-${DEFAULT_MCP_DEV_LOCAL_PORT}}}"
                ;;
            stage)
                local_port="${STAGE_MCP_LOCAL_PORT:-${DEFAULT_MCP_STAGE_LOCAL_PORT}}"
                ;;
            prod)
                local_port="${PROD_MCP_LOCAL_PORT:-${DEFAULT_MCP_PROD_LOCAL_PORT}}"
                ;;
            *)
                local_port="${DEFAULT_MCP_LOCAL_PORT:-8000}"
                ;;
        esac
    fi

    if [[ -z "${TARGET_HOST:-}" ]]; then
        die "Target host for environment '${target_env}' is not configured."
    fi

    log_step "Establishing secure MCP SSH tunnel to ${target_env} (${TARGET_USER}@${TARGET_HOST}:${TARGET_PORT})"
    log_info "Tunnel routing: http://127.0.0.1:${local_port} -> ${TARGET_HOST}:127.0.0.1:${remote_port}"

    local helper_path=""
    if type _needs_askpass >/dev/null 2>&1 && _needs_askpass; then
        helper_path=$(_build_askpass_helper)
    fi

    local -a ssh_opts=()
    read -r -a ssh_opts <<< "$(build_ssh_options "$target_env")"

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
        log_success "MCP SSH tunnel active in background on 127.0.0.1:${local_port}."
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

# CLI command: Print ready-to-use MCP client configurations (Google Antigravity)
cmd_mcp_config() {
    local target_env="${TARGET_ENV:-dev}"
    local custom_port=""

    while [[ $# -gt 0 ]]; do
        case "$1" in
            dev|stage|prod)
                target_env="$1"
                shift
                ;;
            --port|-p)
                custom_port="$2"
                shift 2
                ;;
            [0-9]*)
                custom_port="$1"
                shift
                ;;
            *)
                shift
                ;;
        esac
    done

    resolve_env "$target_env" 2>/dev/null || true

    local port="$custom_port"
    if [[ -z "$port" ]]; then
        case "$target_env" in
            dev)
                port="${DEV_MCP_LOCAL_PORT:-${MCP_LOCAL_PORT:-${DEFAULT_MCP_DEV_LOCAL_PORT}}}"
                ;;
            stage)
                port="${STAGE_MCP_LOCAL_PORT:-${DEFAULT_MCP_STAGE_LOCAL_PORT}}"
                ;;
            prod)
                port="${PROD_MCP_LOCAL_PORT:-${DEFAULT_MCP_PROD_LOCAL_PORT}}"
                ;;
            *)
                port="${DEFAULT_MCP_LOCAL_PORT:-8000}"
                ;;
        esac
    fi

    cat <<EOF
{
  "mcpServers": {
    "supabase": {
      "serverUrl": "http://${DEFAULT_LOOPBACK_IP}:${port}/mcp?read_only=true&features=docs%2Cdatabase%2Cdebugging%2Cdevelopment"
    }
  }
}


{
  "mcpServers": {
    "supabase": {
      "serverUrl": "http://${DEFAULT_LOOPBACK_IP}:${port}/mcp?features=docs%2Cdatabase%2Cdebugging%2Cdevelopment"
    }
  }
}
EOF
}

# CLI command: Query MCP operational status
cmd_mcp_status() {
    local target_env="${1:-dev}"
    resolve_env "$target_env"

    log_step "Inspecting MCP status on ${target_env} (${TARGET_HOST})"
    local status_script='
cd "'"${INSTALL_DIR}"'"
echo -n "Compose layer: "
if grep -q "docker-compose.mcp.yml" .env 2>/dev/null; then
    echo "ACTIVE (docker-compose.mcp.yml enabled)"
else
    echo "DISABLED (standard out-of-the-box)"
fi

echo -n "Envoy RBAC policy: "
if grep -q "allow_local" volumes/api/envoy/lds.template.yaml 2>/dev/null; then
    echo "ALLOW_LOCAL (Loopback & Docker bridge only)"
elif grep -q "deny_all" volumes/api/envoy/lds.template.yaml 2>/dev/null; then
    echo "DENY_ALL (Default blocked)"
else
    echo "CUSTOM/UNKNOWN"
fi

echo -n "Host loopback port 8000: "
if ss -tulpn 2>/dev/null | grep -q "127.0.0.1:8000"; then
    echo "LISTENING on 127.0.0.1:8000"
else
    echo "NOT BOUND (WAN-safe)"
fi
'
    remote_exec "$status_script" "${DEFAULT_COMMAND_TIMEOUT_SEC:-30}"
}
