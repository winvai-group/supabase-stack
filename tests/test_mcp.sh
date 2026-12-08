#!/usr/bin/env bash
# ==============================================================================
# tests/test_mcp.sh - Unit tests for Model Context Protocol (MCP) tooling
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# shellcheck source=lib/common.sh
source "${PROJECT_ROOT}/lib/common.sh"
# shellcheck source=lib/constants.sh
source "${PROJECT_ROOT}/lib/constants.sh"
# shellcheck source=lib/config.sh
source "${PROJECT_ROOT}/lib/config.sh"
# shellcheck source=lib/mcp.sh
source "${PROJECT_ROOT}/lib/mcp.sh"

echo "=== Running Model Context Protocol (MCP) Unit Tests ==="

# 1. Test MCP default constants
echo -n "Test 1: Default MCP constants & resolution... "
if [[ "${DEFAULT_MCP_MODE}" == "disabled" && "${DEFAULT_MCP_LOCAL_PORT}" -eq 8000 && "$(_resolve_mcp_local_port stage)" == "8001" ]]; then
    echo "PASS"
else
    echo "FAIL: Expected DEFAULT_MCP_MODE=disabled, got ${DEFAULT_MCP_MODE}"
    exit 1
fi

# 2. Test resolve_docker_bridge_gateway mock (including 'invalid IP' fallback)
echo -n "Test 2: resolve_docker_bridge_gateway mock detection... "
(
    _is_valid_ipv4 "172.22.0.1"
    ! _is_valid_ipv4 "invalidIP"
    remote_exec() {
        echo "172.22.0.1"
    }
    TARGET_HOST="127.0.0.1"
    gw=$(resolve_docker_bridge_gateway)
    [[ "$gw" == "172.22.0.1" ]] || exit 1

    remote_exec() {
        if [[ "$1" == *"docker network inspect"* ]]; then
            echo "172.24.0.1"
        else
            echo "invalid IP"
        fi
    }
    gw_fallback=$(resolve_docker_bridge_gateway)
    [[ "$gw_fallback" == "172.24.0.1" ]] || exit 1
    exit 0
)
echo "PASS"

# 3. Test configure_target_mcp in disabled mode
echo -n "Test 3: configure_target_mcp disabled mode (Envoy RBAC DENY)... "
(
    tmp_dir=$(mktemp -d /tmp/supa_mcp_test_XXXXXX)
    mkdir -p "${tmp_dir}/volumes/api/envoy"
    cat <<'EOF' >"${tmp_dir}/volumes/api/envoy/lds.template.yaml"
                      - match:
                          prefix: /api/mcp
                        route:
                          cluster: studio
                          timeout: 30s
                        typed_per_filter_config:
                          envoy.filters.http.rbac:
                            '@type': >-
                              type.googleapis.com/envoy.extensions.filters.http.rbac.v3.RBACPerRoute
                            rbac:
                              rules:
                                action: ALLOW
                                policies:
                                  allow_local:
                                    permissions:
                                      - any: true
                                    principals:
                                      - any: true
                      - match:
                          prefix: /mcp
                        route:
                          cluster: studio
                        typed_per_filter_config:
                          envoy.filters.http.rbac:
                            '@type': >-
                              type.googleapis.com/envoy.extensions.filters.http.rbac.v3.RBACPerRoute
                            # Block access to /mcp by default
                            rbac:
                              rules:
                                action: ALLOW
                                policies:
                                  allow_local:
                                    permissions:
                                      - any: true
                                    principals:
                                      - any: true
                      - match:
                          prefix: /
                        route:
                          cluster: studio
EOF

    remote_exec() {
        local script="$1"
        bash -c "$script"
    }

    INSTALL_DIR="$tmp_dir"
    TARGET_HOST="127.0.0.1"
    TARGET_MCP_MODE="disabled"

    configure_target_mcp >/dev/null 2>&1

    content=$(cat "${tmp_dir}/volumes/api/envoy/lds.template.yaml")
    rm -rf "$tmp_dir"

    if echo "$content" | grep -q "action: DENY" && ! echo "$content" | grep -q "allow_local"; then
        exit 0
    fi
    exit 1
)
echo "PASS"

# 4. Test configure_target_mcp in ssh-tunnel mode
echo -n "Test 4: configure_target_mcp ssh-tunnel mode (Envoy RBAC ALLOW 127.0.0.1 & Gateway)... "
(
    tmp_dir=$(mktemp -d /tmp/supa_mcp_test_XXXXXX)
    mkdir -p "${tmp_dir}/volumes/api/envoy"
    cat <<'EOF' >"${tmp_dir}/volumes/api/envoy/lds.template.yaml"
                      - match:
                          prefix: /api/mcp
                        route:
                          cluster: studio
                          timeout: 30s
                        typed_per_filter_config:
                          envoy.filters.http.rbac:
                            '@type': >-
                              type.googleapis.com/envoy.extensions.filters.http.rbac.v3.RBACPerRoute
                            rbac:
                              rules:
                                action: DENY
                                policies:
                                  deny_all:
                                    permissions:
                                      - any: true
                                    principals:
                                      - any: true
                      - match:
                          prefix: /mcp
                        route:
                          cluster: studio
                        typed_per_filter_config:
                          envoy.filters.http.rbac:
                            '@type': >-
                              type.googleapis.com/envoy.extensions.filters.http.rbac.v3.RBACPerRoute
                            # Block access to /mcp by default
                            rbac:
                              rules:
                                action: DENY
                                policies:
                                  deny_all:
                                    permissions:
                                      - any: true
                                    principals:
                                      - any: true
                      - match:
                          prefix: /
                        route:
                          cluster: studio
EOF

    remote_exec() {
        local script="$1"
        bash -c "$script"
    }

    resolve_docker_bridge_gateway() {
        echo "172.25.0.1"
    }

    INSTALL_DIR="$tmp_dir"
    TARGET_HOST="127.0.0.1"
    TARGET_MCP_MODE="ssh-tunnel"

    configure_target_mcp >/dev/null 2>&1

    content=$(cat "${tmp_dir}/volumes/api/envoy/lds.template.yaml")
    rm -rf "$tmp_dir"

    if echo "$content" | grep -q "action: ALLOW" &&
        echo "$content" | grep -q "allow_local" &&
        echo "$content" | grep -q "172.25.0.1"; then
        exit 0
    fi
    exit 1
)
echo "PASS"

# 5. Test cmd_mcp_config generation
echo -n "Test 5: cmd_mcp_config snippet generation (Google Antigravity)... "
(
    resolve_env() {
        TARGET_HOST="127.0.0.1"
    }
    cfg_dev=$(cmd_mcp_config dev)
    if ! echo "$cfg_dev" | grep -q '"serverUrl": "http://127.0.0.1:8000/mcp?read_only=true&features=docs%2Cdatabase%2Cdebugging%2Cdevelopment"' ||
        ! echo "$cfg_dev" | grep -q '"serverUrl": "http://127.0.0.1:8000/mcp?features=docs%2Cdatabase%2Cdebugging%2Cdevelopment"'; then
        exit 1
    fi
    cfg_stage=$(cmd_mcp_config stage)
    if ! echo "$cfg_stage" | grep -q 'http://127.0.0.1:8001/mcp'; then
        exit 1
    fi
    cfg_prod=$(cmd_mcp_config prod)
    if ! echo "$cfg_prod" | grep -q 'http://127.0.0.1:8002/mcp'; then
        exit 1
    fi
    exit 0
)
echo "PASS"

# 6. Test cmd_mcp_status mock
echo -n "Test 6: cmd_mcp_status inspection mock... "
(
    resolve_env() {
        TARGET_HOST="127.0.0.1"
        INSTALL_DIR="/opt/supabase-project"
    }
    remote_exec() {
        local script="$1"
        if echo "$script" | grep -q "lds.template.yaml"; then
            echo "Compose layer: ACTIVE"
            echo "Envoy RBAC policy: ALLOW_LOCAL"
            echo "Host loopback port 8000: LISTENING on 127.0.0.1:8000"
            return 0
        fi
        return 1
    }
    status_out=$(cmd_mcp_status dev)
    if echo "$status_out" | grep -q "ALLOW_LOCAL"; then
        exit 0
    fi
    exit 1
)
echo "PASS"

# 7. Test cmd_mcp_tunnel argument resolution mock
echo -n "Test 7: cmd_mcp_tunnel argument parsing & mock invocation... "
(
    resolve_env() {
        TARGET_HOST="127.0.0.1"
        TARGET_USER="testuser"
        TARGET_PORT=22222
    }
    build_ssh_options() {
        echo "-p 22222"
    }
    ssh() {
        echo "SSH_TUNNEL_EXEC: $*"
        return 0
    }
    curl() {
        echo "200"
        return 0
    }
    tunnel_out=$(cmd_mcp_tunnel dev --port 8000 --background)
    if ! echo "$tunnel_out" | grep -q "SSH_TUNNEL_EXEC: -f -N -o ExitOnForwardFailure=yes -L 8000:127.0.0.1:8000 -p 22222 testuser@127.0.0.1"; then
        exit 1
    fi
    tunnel_fg=$(cmd_mcp_tunnel dev --port 8000)
    if ! echo "$tunnel_fg" | grep -q "SSH_TUNNEL_EXEC: -N -o ExitOnForwardFailure=yes -L 8000:127.0.0.1:8000 -p 22222 testuser@127.0.0.1"; then
        exit 1
    fi
    exit 0
)
echo "PASS"

# 8. Test cmd_mcp_tunnel_stop & mcp-tunnel stop
echo -n "Test 8: cmd_mcp_tunnel_stop & mcp-tunnel stop dispatch... "
(
    resolve_env() {
        TARGET_HOST="127.0.0.1"
    }
    lsof() {
        echo "99999"
    }
    kill() {
        return 0
    }
    stop_out1=$(cmd_mcp_tunnel stop dev)
    stop_out2=$(cmd_mcp_tunnel_stop dev)
    if echo "$stop_out1" | grep -q "MCP SSH tunnel on 127.0.0.1:8000 (dev) successfully terminated" &&
        echo "$stop_out2" | grep -q "MCP SSH tunnel on 127.0.0.1:8000 (dev) successfully terminated"; then
        exit 0
    fi
    exit 1
)
echo "PASS"

# 9. Test _list_tunnel_pids ignores non-ssh client PIDs
echo -n "Test 9: _list_tunnel_pids filters out non-ssh client processes... "
(
    lsof() {
        printf '11111\n22222\n'
    }
    kill() {
        return 0
    }
    ps() {
        if [[ "$2" == "11111" ]]; then
            echo "language_server"
        else
            echo "ssh"
        fi
    }
    _is_live_non_ssh_pid 11111
    pids_out="$(_list_tunnel_pids 8000)"
    if [[ "$pids_out" == "22222" ]]; then
        exit 0
    fi
    exit 1
)
echo "PASS"

echo "All Model Context Protocol (MCP) tests passed successfully!"
