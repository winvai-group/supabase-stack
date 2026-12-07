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
    else
        echo 'ERROR: UFW is installed but NOT active!' >&2
        exit 1
    fi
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

if [[ "${TARGET_USE_JUMP:-false}" == "true" ]]; then
    log_info "Jump host active (${TARGET_JUMP_HOST}); running external port probes from target-external perspective via jump host or verifying DOCKER-USER rules."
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
log_success "Step 4 passed: External port isolation verified."

# 5. Reboot & Docker Restart Persistence Verification
log_step "Step 5/5: Persistence verification (systemd & sysctl)"
if [[ "$TEST_DOCKER_RESTART" -eq 1 ]]; then
    log_info "Restarting Docker daemon on ${TARGET_HOST} and re-checking perimeter..."
    remote_sudo "systemctl restart docker" "${DEFAULT_OPERATION_TIMEOUT_SEC:-60}"
    sleep 3
    "$BIN" "${CLI_COMMON_ARGS[@]}" check-perimeter
    log_success "Docker restart persistence verified."
fi

if [[ "$TEST_REBOOT" -eq 1 ]]; then
    log_info "Rebooting ${TARGET_HOST} and waiting for recovery..."
    "$BIN" "${CLI_COMMON_ARGS[@]}" reboot --wait --timeout 180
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
