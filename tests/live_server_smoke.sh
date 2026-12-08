#!/usr/bin/env bash
# ==============================================================================
# tests/live_server_smoke.sh - Opt-in Live Server End-to-End Smoke & Security Test
# Target: Ubuntu Server 24.04 & 26.04 LTS (NEVER executed in offline CI)
# ==============================================================================
# Validates on a real target host:
#   1. `./bin/supabase-stack -e <env> verify` exits 0
#   2. Idempotency & key survival across `setup --skip-deps` re-runs
#   3. Host firewall coexistence (`ufw` preserved and active if installed)
#   4. External port isolation (`DOCKER-USER` drops 5432/6543/8000, allows 80/443)
#   5. Reboot & Docker restart persistence (`supabase-docker-perimeter.service`)
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
BIN="${PROJECT_ROOT}/bin/supabase-stack"

# shellcheck source=lib/common.sh
source "${PROJECT_ROOT}/lib/common.sh"
# shellcheck source=lib/constants.sh
source "${PROJECT_ROOT}/lib/constants.sh"
# shellcheck source=lib/config.sh
source "${PROJECT_ROOT}/lib/config.sh"
# shellcheck source=lib/ssh.sh
source "${PROJECT_ROOT}/lib/ssh.sh"

TARGET_ENV="dev"
CUSTOM_CONFIG=""
TEST_DOCKER_RESTART=0
TEST_REBOOT=0
EXPECT_UFW_ACTIVE=0
JUMP_FLAG=""

usage() {
    cat <<EOF
Usage: $(basename "$0") [options]

Opt-in live-server verification smoke suite (requires reachable target host).

Options:
  -e, --env <dev|stage|prod>   Target environment (default: dev)
  -c, --config <file>          Custom config file (default: config/supabase-stack.conf)
  -j, --jump                   Force SSH jump host routing
  --no-jump                    Force direct SSH routing
  --expect-ufw-active          Require UFW to be installed and active (pre-hardened hosts)
  --test-docker-restart        Restart Docker daemon on target and re-verify perimeter
  --test-reboot                Reboot target host (--wait) and verify boot persistence
  -h, --help                   Show this help message and exit
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -e | --env)
            TARGET_ENV="${2:-}"
            shift 2
            ;;
        -c | --config)
            CUSTOM_CONFIG="${2:-}"
            shift 2
            ;;
        -j | --jump)
            export CLI_USE_JUMP=1
            JUMP_FLAG="--jump"
            shift
            ;;
        --no-jump)
            export CLI_USE_JUMP=0
            JUMP_FLAG="--no-jump"
            shift
            ;;
        --expect-ufw-active)
            EXPECT_UFW_ACTIVE=1
            shift
            ;;
        --test-docker-restart)
            TEST_DOCKER_RESTART=1
            shift
            ;;
        --test-reboot)
            TEST_REBOOT=1
            shift
            ;;
        -h | --help)
            usage
            exit 0
            ;;
        *)
            die "Unknown option: '$1'. Run '$(basename "$0") --help' for usage."
            ;;
    esac
done

load_config "$CUSTOM_CONFIG"
resolve_env "$TARGET_ENV"

CLI_COMMON_ARGS=(-e "$TARGET_ENV")
[[ -n "$CUSTOM_CONFIG" ]] && CLI_COMMON_ARGS+=(-c "$CUSTOM_CONFIG")
[[ -n "$JUMP_FLAG" ]] && CLI_COMMON_ARGS+=("$JUMP_FLAG")

log_step "Starting Live Server Smoke Suite for '${TARGET_ENV}' (${TARGET_HOST} / ${TARGET_DOMAIN})"

# 1. Baseline verify gate
log_step "Step 1/5: Baseline verification gate (verify)"
"$BIN" "${CLI_COMMON_ARGS[@]}" verify
log_success "Step 1 passed: Baseline verify exited 0."

# 2. Idempotency & Key Survival across setup --skip-deps
log_step "Step 2/5: Idempotency & asymmetric/template key survival across setup --skip-deps"
"$BIN" "${CLI_COMMON_ARGS[@]}" setup --skip-deps --skip-image-cache
"$BIN" "${CLI_COMMON_ARGS[@]}" verify

idemp_cmd="
set -Eeuo pipefail
cd '${INSTALL_DIR}'
[ \"\$(stat -c '%a' .env)\" = '${FILE_MODE_SECURE#0}' ]
[ ! -e .env.old ] && [ ! -e docker-compose.yml.old ]
secret_key=\$(grep '^SUPABASE_SECRET_KEY=' .env | cut -d= -f2- | tr -d '\r' || true)
[ -n \"\$secret_key\" ]
auth_env=\$(docker compose exec -T auth printenv 2>/dev/null || docker inspect supabase-auth --format '{{range .Config.Env}}{{println .}}{{end}}')
printf '%s\n' \"\$auth_env\" | grep -q '^GOTRUE_MAILER_TEMPLATES_INVITE=http'
"
remote_exec "$idemp_cmd" "${DEFAULT_OPERATION_TIMEOUT_SEC:-60}"
log_success "Step 2 passed: Idempotency, 0600 permissions, .old cleanup, sb_secret_*, and email templates survived."

# 3. Host Firewall Coexistence Check (ufw)
log_step "Step 3/5: Host firewall coexistence check (ufw neutrality)"
ufw_check_cmd="
set -Eeuo pipefail
if command -v dpkg-query >/dev/null 2>&1 && dpkg-query -W -f='\${Status}' ufw 2>/dev/null | grep -q 'install ok installed'; then
    echo 'UFW package is installed.'
    if ufw status | grep -qi 'Status: active'; then
        echo 'UFW is active and preserved.'
    elif [ '${EXPECT_UFW_ACTIVE}' -eq 1 ]; then
        echo 'ERROR: UFW expected active (--expect-ufw-active) but is NOT active!' >&2
        exit 1
    else
        echo 'UFW is inactive on clean Ubuntu host (unchanged by supabase-stack).'
    fi
elif [ '${EXPECT_UFW_ACTIVE}' -eq 1 ]; then
    echo 'ERROR: UFW expected active (--expect-ufw-active) but ufw package is not installed!' >&2
    exit 1
else
    echo 'UFW not installed on this host (clean Ubuntu host).'
fi
"
remote_sudo "$ufw_check_cmd" "${DEFAULT_COMMAND_TIMEOUT_SEC:-30}"
log_success "Step 3 passed: Host firewall status preserved."

# 4. External Port Isolation Probe (DOCKER-USER drops DB/gateway ports, allows HTTP/HTTPS)
log_step "Step 4/5: External TCP port isolation probe against ${TARGET_HOST}"
http_p="${TARGET_HTTP_PORT:-${HTTP_PORT:-${DEFAULT_HTTP_PORT}}}"
https_p="${TARGET_HTTPS_PORT:-${HTTPS_PORT:-${DEFAULT_HTTPS_PORT}}}"
pg_p="${DEFAULT_POSTGRES_PORT:-5432}"
pool_p="${DEFAULT_POOLER_PORT:-6543}"
gw_p="${DEFAULT_KONG_HTTP_PORT:-8000}"

is_rfc1918_host() {
    local ip="$1"
    [[ "$ip" =~ ^10\. ]] && return 0
    [[ "$ip" =~ ^192\.168\. ]] && return 0
    [[ "$ip" =~ ^172\.(1[6-9]|2[0-9]|3[0-1])\. ]] && return 0
    return 1
}

wait_for_stack_healthy() {
    local max_wait="${1:-240}"
    local elapsed=0
    local interval=5
    log_info "Waiting up to ${max_wait}s for all stack containers and HTTPS gateway on ${TARGET_HOST} to become healthy..."
    while [[ "$elapsed" -lt "$max_wait" ]]; do
        if remote_exec "cd '${INSTALL_DIR}' && lines=\$(docker compose ps --format '{{.Service}} {{.Status}}' 2>/dev/null) && [ -n \"\$lines\" ] && ! printf '%s\n' \"\$lines\" | grep -qE '(starting|unhealthy|Exited|Restarting)' && hc=\$(curl -sk --max-time 3 -o /dev/null -w '%{http_code}' 'https://${DEFAULT_LOOPBACK_IP:-127.0.0.1}:${https_p}/auth/v1/health' 2>/dev/null || echo 000) && [ \"\$hc\" = '${HTTP_STATUS_OK:-200}' -o \"\$hc\" = '${HTTP_STATUS_UNAUTHORIZED:-401}' ]" "${DEFAULT_COMMAND_TIMEOUT_SEC:-30}" 2>/dev/null; then
            log_info "All stack containers and HTTPS gateway settled in healthy state (${elapsed}s)."
            return 0
        fi
        sleep "$interval"
        elapsed=$((elapsed + interval))
    done
    die "Timed out waiting ${max_wait}s for containers on ${TARGET_HOST} to reach healthy state."
}

probe_tcp_closed() {
    local host="$1"
    local port="$2"
    if timeout 3s bash -c "exec 3<>/dev/tcp/${host}/${port}" 2>/dev/null; then
        exec 3>&- 2>/dev/null || true
        return 1
    fi
    return 0
}

probe_tcp_open() {
    local host="$1"
    local port="$2"
    if timeout 5s bash -c "exec 3<>/dev/tcp/${host}/${port}" 2>/dev/null; then
        exec 3>&- 2>/dev/null || true
        return 0
    fi
    return 1
}

probe_pg_l7_closed() {
    local host="$1"
    local port="$2"
    python3 - "$host" "$port" <<'PY'
import socket
import sys

host = sys.argv[1]
port = int(sys.argv[2])
s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s.settimeout(3.0)
try:
    s.connect((host, port))
    # Postgres SSLRequest wire packet: if server responds ('S'/'N'/Error), port is exposed.
    s.sendall(b"\x00\x00\x00\x08\x04\xd2\x16\x2f")
    data = s.recv(16)
    if data:
        sys.exit(1)
    sys.exit(0)
except (OSError, TimeoutError):
    sys.exit(0)
finally:
    s.close()
PY
}

probe_http_open() {
    local url="$1"
    local code
    code=$(curl -sk --max-time 5 --connect-timeout 3 -o /dev/null -w '%{http_code}' "$url" 2>/dev/null || echo "000")
    [[ "$code" != "000" ]]
}

if [[ "${TARGET_USE_JUMP:-false}" == "true" ]]; then
    log_info "Jump host active (${TARGET_JUMP_HOST}); verifying DOCKER-USER rules remotely."
    "$BIN" "${CLI_COMMON_ARGS[@]}" check-perimeter
elif is_rfc1918_host "$TARGET_HOST"; then
    log_info "RFC1918 LAN/VMware target (${TARGET_HOST}): verifying HTTP isolation on ${gw_p} and DOCKER-USER WAN DROP rules."
    if curl -sS -o /dev/null --max-time 3 --connect-timeout 2 "http://${TARGET_HOST}:${gw_p}/mcp" 2>/dev/null; then
        die "External HTTP on ${TARGET_HOST}:${gw_p}/mcp succeeded from LAN (expected loopback-only bind)!"
    fi
    log_info "  [PASS] External HTTP ${TARGET_HOST}:${gw_p}/mcp refused/reset cleanly."
    "$BIN" "${CLI_COMMON_ARGS[@]}" check-perimeter
else
    sentinel_closed_port="${PROBE_SENTINEL_CLOSED_PORT:-59999}"
    if probe_tcp_open "$TARGET_HOST" "$sentinel_closed_port"; then
        log_warn "Client-side transparent TCP proxy detected (${TARGET_HOST}:${sentinel_closed_port} handshake completed locally); using L7 probes + remote DOCKER-USER verification."
        for blocked_pg_port in "$pg_p" "$pool_p"; do
            if probe_pg_l7_closed "$TARGET_HOST" "$blocked_pg_port"; then
                log_info "  [PASS] External PostgreSQL L7 probe ${TARGET_HOST}:${blocked_pg_port} returned no response."
            else
                die "External PostgreSQL L7 handshake succeeded on ${TARGET_HOST}:${blocked_pg_port} (DOCKER-USER failure)!"
            fi
        done
        if curl -sS -o /dev/null --max-time 3 --connect-timeout 2 "http://${TARGET_HOST}:${gw_p}/mcp" 2>/dev/null; then
            die "External HTTP on ${TARGET_HOST}:${gw_p}/mcp succeeded (expected blocked)!"
        fi
        log_info "  [PASS] External HTTP ${TARGET_HOST}:${gw_p}/mcp returned no response."
        if probe_http_open "http://${TARGET_HOST}:${http_p}/"; then
            log_info "  [PASS] External HTTP ${TARGET_HOST}:${http_p}/ responded cleanly."
        else
            die "External HTTP ${TARGET_HOST}:${http_p}/ did NOT respond!"
        fi
        if probe_http_open "https://${TARGET_HOST}:${https_p}/auth/v1/health"; then
            log_info "  [PASS] External HTTPS ${TARGET_HOST}:${https_p}/auth/v1/health responded cleanly."
        else
            die "External HTTPS ${TARGET_HOST}:${https_p}/auth/v1/health did NOT respond!"
        fi
        "$BIN" "${CLI_COMMON_ARGS[@]}" check-perimeter
    else
        for blocked_port in "$pg_p" "$pool_p" "$gw_p"; do
            if probe_tcp_closed "$TARGET_HOST" "$blocked_port"; then
                log_info "  [PASS] External TCP ${TARGET_HOST}:${blocked_port} is blocked/dropped."
            else
                die "External TCP ${TARGET_HOST}:${blocked_port} is reachable from outside (DOCKER-USER failure)!"
            fi
        done
        for open_port in "$http_p" "$https_p"; do
            if probe_tcp_open "$TARGET_HOST" "$open_port"; then
                log_info "  [PASS] External TCP ${TARGET_HOST}:${open_port} is reachable."
            else
                die "External TCP ${TARGET_HOST}:${open_port} is NOT reachable!"
            fi
        done
    fi
fi
log_success "Step 4 passed: External port isolation verified."

if [[ "${TARGET_MCP_MODE:-disabled}" == "ssh-tunnel" ]]; then
    log_step "Step 4b/5: Live MCP SSH tunnel start, JSON-RPC probe & stop"
    "$BIN" "${CLI_COMMON_ARGS[@]}" mcp-tunnel -d
    "$BIN" "${CLI_COMMON_ARGS[@]}" mcp-tunnel --stop
    log_success "Step 4b passed: MCP SSH tunnel lifecycle verified."
fi

# 5. Reboot & Docker Restart Persistence Verification
log_step "Step 5/5: Persistence verification (systemd & sysctl)"
if [[ "$TEST_DOCKER_RESTART" -eq 1 ]]; then
    log_info "Restarting Docker daemon on ${TARGET_HOST} and re-checking perimeter..."
    remote_sudo "systemctl restart docker" "${DEFAULT_OPERATION_TIMEOUT_SEC:-60}"
    wait_for_stack_healthy 180
    "$BIN" "${CLI_COMMON_ARGS[@]}" verify
    log_success "Docker restart persistence verified."
fi

if [[ "$TEST_REBOOT" -eq 1 ]]; then
    log_info "Rebooting ${TARGET_HOST} and waiting for recovery..."
    "$BIN" "${CLI_COMMON_ARGS[@]}" reboot --wait --timeout 180
    wait_for_stack_healthy 180
    "$BIN" "${CLI_COMMON_ARGS[@]}" verify
    log_success "Full host reboot persistence verified."
else
    cat <<EOF

================================================================================
                  Reboot Persistence Verification Checklist
================================================================================
Run the following commands to verify survival across Docker restart & reboot:
  1. ./bin/supabase-stack ${CLI_COMMON_ARGS[*]} reboot --wait
  2. ./bin/supabase-stack ${CLI_COMMON_ARGS[*]} verify
  3. On target host, confirm:
     - systemctl is-enabled supabase-docker-perimeter.service  (enabled)
     - systemctl is-active supabase-docker-perimeter.service   (active)
     - sysctl net.ipv4.ip_forward net.ipv6.conf.all.disable_ipv6
     - sudo iptables -L DOCKER-USER -n --line-numbers
================================================================================
EOF
fi

log_success "Live Server Smoke Suite completed successfully for '${TARGET_ENV}'!"
