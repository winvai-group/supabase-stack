#!/usr/bin/env bash
# ==============================================================================
# lib/mcp.sh - Secure Model Context Protocol (MCP) Configuration & Status
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================
# Enforces official Supabase self-hosting MCP security standards:
# - Default out-of-the-box state: MCP completely blocked (Envoy RBAC DENY).
# - Secure ssh-tunnel mode: api-gw bound to 127.0.0.1, Envoy RBAC allows only
#   loopback and Docker bridge gateway; WAN is blocked (403 Forbidden).
# - Dedicated cryptographically random password for supabase_read_only_user
#   (never reuses POSTGRES_PASSWORD); parameterized via psql \getenv on stdin.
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
# shellcheck source=lib/mcp_envoy.sh
source "$(dirname "${BASH_SOURCE[0]}")/mcp_envoy.sh"

# Validate strict dotted IPv4 address (each octet 0..255)
_is_valid_ipv4() {
    local ip="${1:-}"
    [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
    local IFS='.'
    local -a octets=()
    read -r -a octets <<<"$ip"
    [[ ${#octets[@]} -eq 4 ]] || return 1
    local octet
    for octet in "${octets[@]}"; do
        if [[ ${#octet} -gt 1 && "$octet" == 0* ]]; then
            return 1
        fi
        if ((10#$octet < 0 || 10#$octet > 255)); then
            return 1
        fi
    done
    return 0
}

# Detect Docker bridge gateway IP on the target host
resolve_docker_bridge_gateway() {
    local detect_cmd="docker inspect supabase-envoy --format '{{range .NetworkSettings.Networks}}{{println .Gateway}}{{end}}' 2>/dev/null | head -n1 || true"
    local gateway_ip
    gateway_ip=$(remote_exec "$detect_cmd" "${DEFAULT_PREFLIGHT_TIMEOUT_SEC:-5}" 2>/dev/null || echo "")
    gateway_ip=$(echo "$gateway_ip" | tr -d '\r\n[:space:]')

    if ! _is_valid_ipv4 "$gateway_ip"; then
        local net_cmd="docker network inspect supabase_default supabase-project_default --format '{{range .IPAM.Config}}{{println .Gateway}}{{end}}' 2>/dev/null | head -n1 || true"
        gateway_ip=$(remote_exec "$net_cmd" "${DEFAULT_PREFLIGHT_TIMEOUT_SEC:-5}" 2>/dev/null || echo "")
        gateway_ip=$(echo "$gateway_ip" | tr -d '\r\n[:space:]')
    fi

    if ! _is_valid_ipv4 "$gateway_ip"; then
        gateway_ip="${DEFAULT_DOCKER_BRIDGE_GATEWAY_IP}"
    fi

    echo "$gateway_ip"
}

# Shared helper: configure supabase_read_only_user database role safely
# Uses a dedicated cryptographically random MCP_READ_ONLY_PASSWORD stored in
# remote .env (0600) and passed to psql strictly via env + \getenv on stdin.
configure_mcp_db_role() {
    local mcp_mode="${1:-${TARGET_MCP_MODE:-${DEFAULT_MCP_MODE}}}"

    if [[ "$mcp_mode" == "ssh-tunnel" ]]; then
        # shellcheck disable=SC2016
        local mcp_role_cmd='set -Eeuo pipefail
cd "'"${INSTALL_DIR}"'"
if [[ ! -f .env ]]; then
    echo "[ERROR] .env not found in $(pwd)" >&2
    exit 1
fi
pg_pass=""
if grep -q "^POSTGRES_PASSWORD=" .env; then
    pg_pass="$(grep -m1 "^POSTGRES_PASSWORD=" .env | cut -d= -f2-)"
fi
ro_pass=""
if grep -q "^MCP_READ_ONLY_PASSWORD=" .env; then
    ro_pass="$(grep -m1 "^MCP_READ_ONLY_PASSWORD=" .env | cut -d= -f2-)"
fi
if [[ -z "$ro_pass" || ( -n "$pg_pass" && "$ro_pass" == "$pg_pass" ) ]]; then
    cp -p .env ".env.bak.$(date +%Y%m%d_%H%M%S_%3N)"
    ro_pass="$(python3 -c "import secrets; print(secrets.token_urlsafe(32))")"
    MCP_RO_PASS="$ro_pass" python3 - .env << "PY_ENV"
import os, sys, tempfile
path = sys.argv[1]
val = os.environ["MCP_RO_PASS"]
with open(path, "r", encoding="utf-8") as f:
    lines = f.readlines()
out = []
replaced = False
for line in lines:
    if line.startswith("MCP_READ_ONLY_PASSWORD="):
        out.append(f"MCP_READ_ONLY_PASSWORD={val}\n")
        replaced = True
    else:
        out.append(line)
if not replaced:
    if out and not out[-1].endswith("\n"):
        out[-1] += "\n"
    out.append(f"MCP_READ_ONLY_PASSWORD={val}\n")
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(os.path.abspath(path)), prefix=".env.tmp.")
try:
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.writelines(out)
    os.chmod(tmp, 0o600)
    os.replace(tmp, path)
except Exception:
    if os.path.exists(tmp):
        os.unlink(tmp)
    raise
PY_ENV
fi
chmod 0600 .env
export MCP_RO_PASS="$ro_pass"
docker compose exec -T -e MCP_RO_PASS db psql -v ON_ERROR_STOP=1 -U supabase_admin -d postgres << "SQL_EOF"
\getenv ro_pass MCP_RO_PASS
ALTER ROLE supabase_read_only_user WITH LOGIN PASSWORD :'\''ro_pass'\'';
SQL_EOF
'
        remote_exec "$mcp_role_cmd" "${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}"
    else
        local mcp_disable_cmd="set -Eeuo pipefail
cd '${INSTALL_DIR}'
docker compose exec -T db psql -v ON_ERROR_STOP=1 -U supabase_admin -d postgres << 'SQL_EOF'
ALTER ROLE supabase_read_only_user WITH PASSWORD NULL;
SQL_EOF
"
        remote_exec "$mcp_disable_cmd" "${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}"
    fi
}

# Configure Studio MCP Envoy RBAC and database role on target host
# Pass --defer-db-role when invoked before `docker compose up -d` (caller must invoke configure_mcp_db_role once db is healthy)
configure_target_mcp() {
    local defer_db_role=0
    if [[ "${1:-}" == "--defer-db-role" ]]; then
        defer_db_role=1
    fi
    local mcp_mode="${TARGET_MCP_MODE:-${DEFAULT_MCP_MODE}}"
    log_step "Configuring Studio Model Context Protocol (MCP) in mode '${mcp_mode}' on ${TARGET_HOST}"

    local gateway_ip="${DEFAULT_DOCKER_BRIDGE_GATEWAY_IP}"
    if [[ "$mcp_mode" == "ssh-tunnel" ]]; then
        gateway_ip=$(resolve_docker_bridge_gateway)
        log_info "Detected target Docker bridge gateway: ${gateway_ip}"
    fi

    local config_script
    config_script="$(_emit_envoy_mcp_rbac_script "${INSTALL_DIR}" "${mcp_mode}" "${gateway_ip}")"

    remote_exec "$config_script" "${DEFAULT_COMMAND_TIMEOUT_SEC:-30}" || return 1

    if [[ "$defer_db_role" -eq 1 ]]; then
        log_info "Studio MCP Envoy RBAC configured for mode '${mcp_mode}' (database role update deferred until db is running)."
        return 0
    fi

    # Configure dedicated database role safely via shared helper (fails loudly on error)
    configure_mcp_db_role "$mcp_mode" || return 1

    if [[ "$mcp_mode" == "ssh-tunnel" ]]; then
        log_success "Studio MCP configured in secure ssh-tunnel mode (Envoy RBAC allow_local: ${DEFAULT_LOOPBACK_IP} & ${gateway_ip})."
    else
        log_success "Studio MCP disabled (Envoy RBAC deny_all enforced, database role unassigned)."
    fi
}

# CLI command: Print ready-to-use valid JSON MCP client configuration (read-only by default)
cmd_mcp_config() {
    local target_env="${TARGET_ENV:-dev}"
    local custom_port=""
    local read_write="false"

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
            --read-write)
                read_write="true"
                shift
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

    local query="read_only=true&features=docs"
    if [[ "$read_write" == "true" ]]; then
        query="features=docs"
    fi

    cat <<EOF
{
  "mcpServers": {
    "supabase": {
      "serverUrl": "http://${DEFAULT_LOOPBACK_IP}:${port}/mcp?${query}"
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
    local status_script
    status_script="$(_emit_envoy_mcp_status_script "${INSTALL_DIR}" "${mcp_port}" "${loopback_ip}")"
    remote_exec "$status_script" "${DEFAULT_COMMAND_TIMEOUT_SEC:-30}"
}
