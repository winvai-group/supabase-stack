#!/usr/bin/env bash
# ==============================================================================
# tests/test_port_guard.sh - Unit tests for Edge Proxy Port Conflict Guard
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
# shellcheck source=lib/port_guard.sh
source "${PROJECT_ROOT}/lib/port_guard.sh"

echo "=== Running Port Guard Preflight & Policy Tests ==="

load_config "${PROJECT_ROOT}/config/supabase-stack.conf.example"
resolve_env "dev"

# Helper to build an isolated mock bin directory for ss/docker/systemctl
_setup_mock_env() {
    local mock_dir="$1"
    local ss_body="$2"
    local docker_body="$3"
    local systemctl_body="$4"

    printf '#!/usr/bin/env bash\n%s\n' "$ss_body" >"${mock_dir}/ss"
    printf '#!/usr/bin/env bash\n%s\n' "$docker_body" >"${mock_dir}/docker"
    printf '#!/usr/bin/env bash\n%s\n' "$systemctl_body" >"${mock_dir}/systemctl"
    chmod +x "${mock_dir}/ss" "${mock_dir}/docker" "${mock_dir}/systemctl"
}

# 1. Free ports (8080/22 should not match 80/443) -> PASS
echo -n "Test 1: Free ports (unrelated ports 8080/22 ignored)... "
(
    tmp_bin=$(mktemp -d /tmp/supa_pg_test_XXXXXX)
    _setup_mock_env "$tmp_bin" \
        'cat <<EOF
tcp LISTEN 0 511 0.0.0.0:22 0.0.0.0:* users:(("sshd",pid=101,fd=3))
tcp LISTEN 0 511 0.0.0.0:8080 0.0.0.0:* users:(("app",pid=202,fd=4))
EOF' \
        'exit 0' \
        'exit 1'
    export PATH="${tmp_bin}:${PATH}"
    remote_sudo() { bash -c "$1"; }

    PORT_CONFLICT_POLICY="fail"
    TARGET_PORT_CONFLICT_POLICY="fail"
    raw_free=$(inspect_port_conflicts 80 443 "0.0.0.0")
    out=$(check_and_resolve_port_conflicts 2>&1)
    rm -rf "$tmp_bin"
    [[ -z "$raw_free" ]] && grep -q "clear for supabase-nginx" <<<"$out"
)
echo "PASS"

# 2. Idempotent re-run when supabase-nginx already owns ports 80/443 -> PASS
echo -n "Test 2: Idempotent re-run with running supabase-nginx container... "
(
    tmp_bin=$(mktemp -d /tmp/supa_pg_test_XXXXXX)
    _setup_mock_env "$tmp_bin" \
        'cat <<EOF
tcp LISTEN 0 4096 0.0.0.0:80 0.0.0.0:* users:(("docker-proxy",pid=555,fd=4))
tcp LISTEN 0 4096 0.0.0.0:443 0.0.0.0:* users:(("docker-proxy",pid=556,fd=4))
EOF' \
        'case "$1" in
  ps) echo "abc123def456" ;;
  port) printf "80/tcp -> 0.0.0.0:80\n443/tcp -> 0.0.0.0:443\n" ;;
esac' \
        'exit 1'
    export PATH="${tmp_bin}:${PATH}"
    remote_sudo() { bash -c "$1"; }

    PORT_CONFLICT_POLICY="fail"
    TARGET_PORT_CONFLICT_POLICY="fail"
    raw_free=$(inspect_port_conflicts 80 443 "0.0.0.0")
    out=$(check_and_resolve_port_conflicts 2>&1)
    rm -rf "$tmp_bin"
    [[ -z "$raw_free" ]] && grep -q "clear for supabase-nginx" <<<"$out"
)
echo "PASS"

# 3. Host nginx with policy=fail -> fails fast with PID diagnostics
echo -n "Test 3: Host nginx conflict with policy='fail' aborts with diagnostics... "
(
    tmp_bin=$(mktemp -d /tmp/supa_pg_test_XXXXXX)
    _setup_mock_env "$tmp_bin" \
        'cat <<EOF
tcp LISTEN 0 511 0.0.0.0:80 0.0.0.0:* users:(("nginx",pid=4321,fd=6))
tcp LISTEN 0 511 [::]:443 [::]:* users:(("nginx",pid=4321,fd=7))
EOF' \
        'exit 0' \
        'if [ "$1" = "is-active" ]; then exit 0; fi; exit 1'
    export PATH="${tmp_bin}:${PATH}"
    remote_sudo() { bash -c "$1"; }

    PORT_CONFLICT_POLICY="fail"
    TARGET_PORT_CONFLICT_POLICY="fail"
    if err_out=$(check_and_resolve_port_conflicts 2>&1); then
        rm -rf "$tmp_bin"
        exit 1
    fi
    rm -rf "$tmp_bin"
    grep -q "Port 80" <<<"$err_out" && grep -q "nginx" <<<"$err_out" && grep -q "PID 4321" <<<"$err_out" && grep -q "stop-host-nginx" <<<"$err_out"
)
echo "PASS"

# 4. Host nginx with policy=stop-host-nginx -> stops nginx and passes
echo -n "Test 4: Host nginx conflict with policy='stop-host-nginx' stops nginx and passes... "
(
    tmp_bin=$(mktemp -d /tmp/supa_pg_test_XXXXXX)
    state_file="${tmp_bin}/nginx_stopped"
    _setup_mock_env "$tmp_bin" \
        "if [ -f '${state_file}' ]; then exit 0; fi
cat <<EOF
tcp LISTEN 0 511 0.0.0.0:80 0.0.0.0:* users:((\"nginx\",pid=9876,fd=6))
EOF" \
        'exit 0' \
        "if [ \"\$1\" = \"is-active\" ]; then
    [ -f '${state_file}' ] && exit 3 || exit 0
fi
if [ \"\$1\" = \"disable\" ]; then
    touch '${state_file}'
    exit 0
fi
exit 0"
    export PATH="${tmp_bin}:${PATH}"
    remote_sudo() { bash -c "$1"; }

    PORT_CONFLICT_POLICY="stop-host-nginx"
    TARGET_PORT_CONFLICT_POLICY="stop-host-nginx"
    out=$(check_and_resolve_port_conflicts 2>&1)
    stopped=0
    [[ -f "$state_file" ]] && stopped=1
    rm -rf "$tmp_bin"
    [[ "$stopped" -eq 1 ]] && grep -q "Host nginx.service stopped and disabled" <<<"$out"
)
echo "PASS"

# 5. Non-nginx conflict (e.g. caddy) with policy=stop-host-nginx -> fails safely without stopping anything
echo -n "Test 5: Non-nginx conflict (caddy) with policy='stop-host-nginx' fails safely... "
(
    tmp_bin=$(mktemp -d /tmp/supa_pg_test_XXXXXX)
    stop_called="${tmp_bin}/stop_called"
    _setup_mock_env "$tmp_bin" \
        'cat <<EOF
tcp LISTEN 0 511 0.0.0.0:443 0.0.0.0:* users:(("caddy",pid=777,fd=8))
EOF' \
        'exit 0' \
        "if [ \"\$1\" = \"disable\" ] || [ \"\$1\" = \"stop\" ]; then touch '${stop_called}'; fi; exit 3"
    export PATH="${tmp_bin}:${PATH}"
    remote_sudo() { bash -c "$1"; }

    PORT_CONFLICT_POLICY="stop-host-nginx"
    TARGET_PORT_CONFLICT_POLICY="stop-host-nginx"
    if err_out=$(check_and_resolve_port_conflicts 2>&1); then
        rm -rf "$tmp_bin"
        exit 1
    fi
    was_stopped=0
    [[ -f "$stop_called" ]] && was_stopped=1
    rm -rf "$tmp_bin"
    [[ "$was_stopped" -eq 0 ]] && grep -q "caddy" <<<"$err_out" && grep -q "will NOT terminate non-nginx" <<<"$err_out"
)
echo "PASS"

# 6. Invalid PORT_CONFLICT_POLICY and ports rejected by lib/config.sh
echo -n "Test 6: Invalid PORT_CONFLICT_POLICY and port validation in lib/config.sh... "
(
    PORT_CONFLICT_POLICY="kill-all"
    if (resolve_env "dev" 2>/dev/null); then
        exit 1
    fi
    PORT_CONFLICT_POLICY="fail"
    HTTP_PORT="not-a-port"
    if (resolve_env "dev" 2>/dev/null); then
        exit 1
    fi
    HTTP_PORT="80"
    HTTPS_PORT="70000"
    if (resolve_env "dev" 2>/dev/null); then
        exit 1
    fi
    exit 0
)
echo "PASS"

# 7. Compose overlay and verify.sh dynamic port wiring
echo -n "Test 7: Compose overlay PROXY_BIND_ADDR and verify.sh dynamic HTTPS_PORT... "
if grep -q 'PROXY_BIND_ADDR' "${PROJECT_ROOT}/overlays/docker-compose.custom.yml" &&
    grep -q 'TARGET_HTTPS_PORT' "${PROJECT_ROOT}/lib/verify.sh"; then
    echo "PASS"
else
    echo "FAIL"
    exit 1
fi

echo "All port guard unit tests passed successfully!"
