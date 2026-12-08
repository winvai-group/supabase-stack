#!/usr/bin/env bash
# ==============================================================================
# lib/mcp.sh - Secure Model Context Protocol (MCP) Configuration & Status
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================
# Enforces official Supabase self-hosting MCP security standards:
# - Default out-of-the-box state: MCP completely blocked (Envoy RBAC DENY).
# - Secure ssh-tunnel mode: api-gw bound to 127.0.0.1, Envoy RBAC allows only
#   loopback and Docker bridge gateway; WAN is blocked (403 Forbidden).
# - AI agent configuration generation and remote MCP inspection.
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
# shellcheck source=lib/mcp_tunnel.sh
source "$(dirname "${BASH_SOURCE[0]}")/mcp_tunnel.sh"

# Validate dotted IPv4 address syntax
_is_valid_ipv4() {
    local ip="${1:-}"
    [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]
}

# Detect Docker bridge gateway IP on the target host
resolve_docker_bridge_gateway() {
    local detect_cmd="docker inspect supabase-envoy --format '{{range .NetworkSettings.Networks}}{{println .Gateway}}{{end}}' 2>/dev/null | head -n1 || true"
    local gateway_ip
    gateway_ip=$(remote_exec "$detect_cmd" "${DEFAULT_PREFLIGHT_TIMEOUT_SEC:-6}" 2>/dev/null || echo "")
    gateway_ip=$(echo "$gateway_ip" | tr -d '\r\n[:space:]')

    if ! _is_valid_ipv4 "$gateway_ip"; then
        local net_cmd="docker network inspect supabase_default supabase-project_default --format '{{range .IPAM.Config}}{{println .Gateway}}{{end}}' 2>/dev/null | head -n1 || true"
        gateway_ip=$(remote_exec "$net_cmd" "${DEFAULT_PREFLIGHT_TIMEOUT_SEC:-6}" 2>/dev/null || echo "")
        gateway_ip=$(echo "$gateway_ip" | tr -d '\r\n[:space:]')
    fi

    if ! _is_valid_ipv4 "$gateway_ip"; then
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
        log_success "Studio MCP configured in secure ssh-tunnel mode (Envoy RBAC allow_local: ${DEFAULT_LOOPBACK_IP} & ${gateway_ip})."
    else
        local mcp_disable_cmd="cd '${INSTALL_DIR}' && docker compose exec -T db psql -U supabase_admin -d postgres -c \"ALTER ROLE supabase_read_only_user WITH PASSWORD NULL;\" 2>/dev/null || true"
        remote_exec "$mcp_disable_cmd" "${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}"
        log_success "Studio MCP disabled (Envoy RBAC deny_all enforced, database role unassigned)."
    fi
}

# CLI command: Print ready-to-use MCP client configurations (Google Antigravity)
cmd_mcp_config() {
    local target_env="${TARGET_ENV:-dev}"
    local custom_port=""

    while [[ $# -gt 0 ]]; do
        case "$1" in
            dev | stage | prod)
                target_env="$1"
                shift
                ;;
            --port | -p)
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

    local port
    port="$(_resolve_mcp_local_port "$target_env" "$custom_port")"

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

    local mcp_port="${DEFAULT_MCP_LOCAL_PORT}"
    local loopback_ip="${DEFAULT_LOOPBACK_IP}"

    log_step "Inspecting MCP status on ${target_env} (${TARGET_HOST})"
    # shellcheck disable=SC2016
    local status_script='
cd "'"${INSTALL_DIR}"'"
mcp_port="'"${mcp_port}"'"
loopback_ip="'"${loopback_ip}"'"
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

echo -n "Host loopback port ${mcp_port}: "
if ss -tulpn 2>/dev/null | grep -q "${loopback_ip}:${mcp_port}"; then
    echo "LISTENING on ${loopback_ip}:${mcp_port}"
else
    echo "NOT BOUND (WAN-safe)"
fi
'
    remote_exec "$status_script" "${DEFAULT_COMMAND_TIMEOUT_SEC:-30}"
}
