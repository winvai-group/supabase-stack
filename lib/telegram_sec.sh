#!/usr/bin/env bash
# ==============================================================================
# lib/telegram_sec.sh - Host Watchdog & Multi-Host Telegram Bot integration
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# Rule: Zero hardcoded tokens or owner IDs; loaded from configuration.
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_TELEGRAM_SEC_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_TELEGRAM_SEC_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"

configure_target_telegram_watchdog() {
    local token="${TARGET_TG_BOT_TOKEN:-}"
    local owner_id="${TARGET_TG_OWNER_ID:-}"

    if [[ -z "$token" || -z "$owner_id" ]]; then
        log_info "Telegram Bot Token or Owner ID is empty. Skipping Watchdog daemon deployment."
        return 0
    fi

    log_step "Deploying autonomous Watchdog daemon on ${TARGET_HOST} (Environment: ${TARGET_ENV})"

    local local_watchdog_script="$(dirname "${BASH_SOURCE[0]}")/../services/supabase-watchdog.py"
    local b64_watchdog=""
    if [[ -f "$local_watchdog_script" ]]; then
        b64_watchdog="$(base64 -w0 "$local_watchdog_script" 2>/dev/null || base64 "$local_watchdog_script" | tr -d '\n')"
    fi

    local proxy_port="${DEV_PROXY_PORT:-${DEFAULT_DEV_PROXY_PORT:-8080}}"
    local tg_script="
set -Eeuo pipefail

daemon_dir=\"/opt/supabase-watchdog\"
env_dir=\"/etc/supabase-watchdog\"
env_file=\"\${env_dir}/supabase-watchdog.env\"

# 1. Provision dedicated unprivileged system user
if ! getent group tg-monitor >/dev/null 2>&1; then
    groupadd --system tg-monitor 2>/dev/null || true
fi
if ! id -u tg-monitor >/dev/null 2>&1; then
    useradd --system --no-create-home --home-dir \"\${daemon_dir}\" \
        --shell /usr/sbin/nologin -g tg-monitor tg-monitor 2>/dev/null || true
fi

# Add to docker group to inspect container status
if getent group docker >/dev/null 2>&1; then
    usermod -aG docker tg-monitor 2>/dev/null || true
fi

mkdir -p \"\${daemon_dir}\" \"\${env_dir}\"

# 2. Deploy script
if [ -n '${b64_watchdog}' ]; then
    echo '${b64_watchdog}' | base64 -d > \"\${daemon_dir}/supabase-watchdog.py\"
    chmod 0755 \"\${daemon_dir}/supabase-watchdog.py\"
    chown root:root \"\${daemon_dir}/supabase-watchdog.py\"
fi

# 3. Deploy environment configuration (chmod 0640)
cat << EOF > \"\${env_file}\"
TELEGRAM_BOT_TOKEN=${token}
TELEGRAM_OWNER_ID=${owner_id}
ENVIRONMENT_NAME=${TARGET_ENV}
SERVER_NAME=${TARGET_DOMAIN:-${TARGET_HOST}}
ALERT_CPU_THRESHOLD=${TARGET_ALERT_CPU:-90.0}
ALERT_RAM_THRESHOLD=${TARGET_ALERT_RAM:-90.0}
ALERT_DISK_THRESHOLD=${TARGET_ALERT_DISK:-85.0}
ALERT_CHECK_INTERVAL=${TARGET_ALERT_INTERVAL:-30}
ALERT_COOLDOWN_SEC=${TARGET_ALERT_COOLDOWN:-900}
TELEGRAM_PROXY_URL=${TELEGRAM_PROXY_URL:-}
DEV_HOST=${DEV_HOST:-}
DEV_PROXY_PORT=${proxy_port}
EOF

chown root:tg-monitor \"\${env_file}\"
chmod 0640 \"\${env_file}\"
chmod 0750 \"\${env_dir}\"

# 4. Install systemd service
cat << EOF > /etc/systemd/system/supabase-watchdog.service
[Unit]
Description=Supabase Stack Autonomous Host Watchdog & Alert Daemon
After=network-online.target docker.service
Wants=network-online.target

[Service]
Type=simple
User=tg-monitor
Group=tg-monitor
WorkingDirectory=\${daemon_dir}
EnvironmentFile=\${env_file}
ExecStart=/usr/bin/python3 \${daemon_dir}/supabase-watchdog.py
Restart=always
RestartSec=10s

# Sandboxing
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
ReadOnlyPaths=/
ReadWritePaths=\${daemon_dir}

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now supabase-watchdog
systemctl restart supabase-watchdog
"
    remote_sudo "$tg_script" "${DEFAULT_HARDEN_TIMEOUT_SEC:-60}"
    log_success "Supabase Watchdog daemon active on ${TARGET_HOST}."
}

test_telegram_alert() {
    local token="${TARGET_TG_BOT_TOKEN:-${TELEGRAM_BOT_TOKEN:-}}"
    local owner_id="${TARGET_TG_OWNER_ID:-${TELEGRAM_OWNER_ID:-}}"
    local target_host="${TARGET_HOST:-localhost}"
    local target_env="${TARGET_ENV:-dev}"

    local http_port="${HTTP_PORT:-${DEFAULT_HTTP_PORT}}"
    local https_port="${HTTPS_PORT:-${DEFAULT_HTTPS_PORT}}"
    local ssh_port="${TARGET_SSH_CUSTOM_PORT:-${DEFAULT_HARDENED_SSH_PORT}}"
    local loopback_ip="${DEFAULT_LOOPBACK_IP:-127.0.0.1}"
    local vm_port="${VM_PORT:-${DEFAULT_VM_PORT}}"
    local tg_api_url="${URL_TELEGRAM_API:-https://api.telegram.org}"
    local tg_timeout=6
    local exec_timeout=20

    local dev_host="${DEV_HOST:-}"
    local dev_proxy_p="${DEV_PROXY_PORT:-${DEFAULT_DEV_PROXY_PORT:-8080}}"
    local custom_proxy="${TELEGRAM_PROXY_URL:-}"
    local fallback_proxy=""
    if [[ -n "$custom_proxy" ]]; then
        fallback_proxy="$custom_proxy"
    elif [[ -n "$dev_host" && "$target_env" != "dev" ]]; then
        fallback_proxy="http://${dev_host}:${dev_proxy_p}"
    fi

    if [[ -z "$token" || -z "$owner_id" ]]; then
        log_warn "Cannot send test alert: TELEGRAM_BOT_TOKEN or TELEGRAM_OWNER_ID is empty."
        return 1
    fi

    log_step "Sending test notification to Telegram Owner ID: ${owner_id} (Env: ${target_env}, Host: ${target_host})..."

    local now_str
    now_str="$(date '+%Y-%m-%d %H:%M:%S')"
    local msg="🔔 *[SUPABASE STACK SECURITY]*
━━━━━━━━━━━━━━━━━━━━
├ 🖥️ *Host:* \`${target_host}\`
├ 🌐 *Env:* \`${target_env^^}\`
├ 🕒 *Time:* \`${now_str}\`
├ 🛡️ *Profile:* \`standalone (3 ports: ${http_port}, ${https_port}, ${ssh_port})\`
├ 📊 *TSDB:* \`VictoriaMetrics (${loopback_ip}:${vm_port})\`
└ 👤 *Access:* \`SSH Keys Only (Root Disabled)\`
━━━━━━━━━━━━━━━━━━━━
_Host watchdog & bot synchronization active._"

    local b64_msg
    b64_msg="$(printf '%s' "$msg" | base64 | tr -d '\r\n')"

    local test_script="
set -Eeuo pipefail
msg=\$(echo '${b64_msg}' | base64 -d)

# 1. Attempt direct connection (show error with -sS)
direct_rc=0
direct_out=\$(curl -sS -m ${tg_timeout} -X POST '${tg_api_url}/bot${token}/sendMessage' \
    --data-urlencode 'chat_id=${owner_id}' \
    --data-urlencode \"text=\${msg}\" \
    --data-urlencode 'parse_mode=Markdown' 2>&1) || direct_rc=\$?

if [ \"\$direct_rc\" -eq 0 ] && echo \"\$direct_out\" | grep -q '\"ok\":true'; then
    echo '===RESULT:DIRECT_OK==='
    exit 0
fi

if echo \"\$direct_out\" | grep -q 'chat not found'; then
    echo '===RESULT:CHAT_NOT_FOUND==='
    exit 0
fi

# 2. Direct connection failed. Try fallback proxy via DEV (or configured proxy)
if [ -n '${fallback_proxy}' ]; then
    proxy_rc=0
    proxy_out=\$(curl -sS -m ${tg_timeout} -x '${fallback_proxy}' -X POST '${tg_api_url}/bot${token}/sendMessage' \
        --data-urlencode 'chat_id=${owner_id}' \
        --data-urlencode \"text=\${msg}\" \
        --data-urlencode 'parse_mode=Markdown' 2>&1) || proxy_rc=\$?

    if [ \"\$proxy_rc\" -eq 0 ] && echo \"\$proxy_out\" | grep -q '\"ok\":true'; then
        echo '===RESULT:PROXY_OK==='
        exit 0
    fi

    if echo \"\$proxy_out\" | grep -q 'chat not found'; then
        echo '===RESULT:CHAT_NOT_FOUND==='
        exit 0
    fi

    echo '===RESULT:FAIL_BOTH==='
    echo \"DIRECT_ERR:\${direct_out}\"
    echo \"PROXY_ERR:\${proxy_out}\"
    exit 1
fi

echo '===RESULT:FAIL_DIRECT==='
echo \"DIRECT_ERR:\${direct_out}\"
exit 1
"

    local resp
    resp="$(remote_exec "$test_script" "$exec_timeout" 2>&1 || true)"

    if echo "$resp" | grep -q '===RESULT:DIRECT_OK===' || echo "$resp" | grep -q '"ok":true'; then
        log_success "Telegram test notification delivered successfully (direct connection)!"
        return 0
    elif echo "$resp" | grep -q '===RESULT:PROXY_OK==='; then
        log_success "Telegram test notification delivered successfully via DEV proxy (${fallback_proxy})!"
        return 0
    elif echo "$resp" | grep -q '===RESULT:CHAT_NOT_FOUND==='; then
        log_warn "Telegram test notification: Bot returned 'chat not found'."
        log_info "NOTE: You must first open @supabase_stack_bot in Telegram and send /start to activate communication with owner ID ${owner_id}!"
        return 0
    elif echo "$resp" | grep -q '===RESULT:FAIL_BOTH==='; then
        local direct_err proxy_err
        direct_err="$(echo "$resp" | grep '^DIRECT_ERR:' | sed 's/^DIRECT_ERR://' | head -n 1)"
        proxy_err="$(echo "$resp" | grep '^PROXY_ERR:' | sed 's/^PROXY_ERR://' | head -n 1)"

        log_warn "Telegram test notification failed for [${target_env^^}] ${target_host}:"
        log_error "  • Direct access failed: ${direct_err:-Connection failed}"
        log_error "  • Fallback proxy via DEV (${fallback_proxy}) failed: ${proxy_err:-Connection failed}"

        if [[ "$dev_host" =~ ^(192\.168\.|10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.) ]]; then
            log_info "  • Diagnostic: DEV host (${dev_host}) uses a private RFC1918 IP address not routable from public VPS ${target_host} without an active VPN tunnel or reverse SSH proxy."
            log_info "  • Remediation: If direct access is blocked in this region (e.g. by ISP/TSPU), configure a reachable TELEGRAM_PROXY_URL in config/supabase-stack.conf or establish a VPN/reverse tunnel between DEV and ${target_host}."
        else
            log_info "  • Diagnostic: DEV proxy host (${fallback_proxy}) could not be reached from ${target_host} (connection refused, route unreachable, or timeout)."
            log_info "  • Remediation: Ensure DEV proxy daemon is active and listening on ${dev_proxy_p}, or configure TELEGRAM_PROXY_URL in config/supabase-stack.conf."
        fi
        return 1
    else
        local direct_err
        direct_err="$(echo "$resp" | grep '^DIRECT_ERR:' | sed 's/^DIRECT_ERR://' | head -n 1)"
        [[ -z "$direct_err" ]] && direct_err="$resp"

        log_warn "Telegram test notification failed for [${target_env^^}] ${target_host}:"
        log_error "  • Direct access failed: ${direct_err}"
        log_info "  • Fallback proxy: DEV proxy is not configured or target is DEV host."
        return 1
    fi
}

# Deploy multi-host interactive Telegram bot onto configured runner host
deploy_multihost_bot() {
    local runner="${TELEGRAM_BOT_RUNNER:-dev}"
    local token="${TELEGRAM_BOT_TOKEN:-}"
    local owner_id="${TELEGRAM_OWNER_ID:-}"
    local project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

    if [[ -z "$token" || -z "$owner_id" ]]; then
        log_warn "TELEGRAM_BOT_TOKEN or TELEGRAM_OWNER_ID is empty. Cannot deploy Telegram bot."
        return 1
    fi

    if [[ "$runner" =~ ^(dev|stage|prod)$ ]]; then
        resolve_env "$runner"
        log_step "Deploying multi-host Telegram bot onto ${runner} host (${TARGET_HOST})..."

        # 1. Transfer code package (services/supabase-tg-bot.py, services/tg_bot/, config/supabase-stack.conf)
        local tmp_pkg
        tmp_pkg=$(mktemp)
        tar -czhf "$tmp_pkg" -C "${project_root}" services/supabase-tg-bot.py services/tg_bot config/supabase-stack.conf
        remote_sudo "mkdir -p /opt/supabase-tg-bot /etc/supabase-stack && chown -R ${TARGET_USER}:${TARGET_USER} /opt/supabase-tg-bot" 30
        cat "$tmp_pkg" | remote_stream_in "tar -xzf - -C /opt/supabase-tg-bot" 60
        rm -f "$tmp_pkg"

        # Copy config to /etc/supabase-stack/
        remote_sudo "cp -f /opt/supabase-tg-bot/config/supabase-stack.conf /etc/supabase-stack/supabase-stack.conf && chmod 0600 /etc/supabase-stack/supabase-stack.conf" 15

        # Also copy SSH keys for access to stage and prod if available
        remote_sudo "mkdir -p /home/${TARGET_USER}/.ssh && chmod 700 /home/${TARGET_USER}/.ssh" 15
        local ssh_key_file="${STAGE_SSH_KEY:-${PROD_SSH_KEY:-${DEV_SSH_KEY:-${HOME}/.ssh/id_ed25519}}}"
        if [[ -f "$ssh_key_file" ]]; then
            cat "$ssh_key_file" | remote_stream_in "cat > /home/${TARGET_USER}/.ssh/id_ed25519 && chmod 600 /home/${TARGET_USER}/.ssh/id_ed25519 && chown ${TARGET_USER}:${TARGET_USER} /home/${TARGET_USER}/.ssh/id_ed25519" 30
        fi

        # 2. Setup Python environment and install python-telegram-bot
        local setup_script="
set -Eeuo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null 2>&1 || true
apt-get install -y -qq python3 python3-pip python3-venv >/dev/null 2>&1 || true

if [ ! -d /opt/supabase-tg-bot/venv ]; then
    python3 -m venv /opt/supabase-tg-bot/venv
fi

/opt/supabase-tg-bot/venv/bin/pip install --upgrade pip >/dev/null 2>&1 || true
/opt/supabase-tg-bot/venv/bin/pip install --timeout 30 'python-telegram-bot>=21.0' 'httpx>=0.27.0' >/dev/null 2>&1 || \
    pip install --break-system-packages --timeout 30 'python-telegram-bot>=21.0' 'httpx>=0.27.0' >/dev/null 2>&1 || true

chown -R ${TARGET_USER}:${TARGET_USER} /opt/supabase-tg-bot

# Systemd unit
cat << 'EOF' > /etc/systemd/system/supabase-tg-bot.service
[Unit]
Description=Supabase Stack Interactive Multi-Host Telegram Bot
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=${TARGET_USER}
Group=${TARGET_USER}
WorkingDirectory=/opt/supabase-tg-bot
Environment=HOME=/home/${TARGET_USER}
Environment=PYTHONPATH=/opt/supabase-tg-bot/services
ExecStart=/opt/supabase-tg-bot/venv/bin/python3 /opt/supabase-tg-bot/services/supabase-tg-bot.py
Restart=always
RestartSec=10s

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable supabase-tg-bot
systemctl restart supabase-tg-bot
"
        remote_sudo "$setup_script" 180
        log_success "Multi-host Telegram bot deployed and started on ${runner} host (${TARGET_HOST})."
    fi
}

# Manage multi-host interactive Telegram bot daemon
manage_multihost_bot() {
    local action="${1:-status}"
    local runner="${TELEGRAM_BOT_RUNNER:-dev}"
    local exec_timeout="${DEFAULT_COMMAND_TIMEOUT_SEC:-15}"
    local probe_timeout="${DEFAULT_PROBE_TIMEOUT_SEC:-10}"

    # Test alert notification routes to the environment selected via -e flag
    if [[ "$action" == "test" ]]; then
        test_telegram_alert
        return $?
    fi

    if [[ "$runner" =~ ^(dev|stage|prod)$ ]]; then
        resolve_env "$runner"
        case "$action" in
            deploy)
                deploy_multihost_bot
                ;;
            start)
                log_step "Starting multi-host interactive Telegram bot service on ${runner} host (${TARGET_HOST})..."
                if ! remote_exec "systemctl list-unit-files 2>/dev/null | grep -q '^supabase-tg-bot\.service'" "$probe_timeout" >/dev/null 2>&1; then
                    deploy_multihost_bot
                else
                    remote_sudo "systemctl start supabase-tg-bot" "$exec_timeout"
                fi
                log_success "Telegram bot service started on ${TARGET_HOST}."
                ;;
            stop)
                log_step "Stopping Telegram bot service on ${runner} host (${TARGET_HOST})..."
                remote_sudo "systemctl stop supabase-tg-bot" "$exec_timeout"
                log_success "Telegram bot service stopped on ${TARGET_HOST}."
                ;;
            restart)
                log_step "Restarting multi-host interactive Telegram bot service on ${runner} host (${TARGET_HOST})..."
                if ! remote_exec "systemctl list-unit-files 2>/dev/null | grep -q '^supabase-tg-bot\.service'" "$probe_timeout" >/dev/null 2>&1; then
                    deploy_multihost_bot
                else
                    remote_sudo "systemctl restart supabase-tg-bot" "$exec_timeout"
                fi
                log_success "Telegram bot service restarted on ${TARGET_HOST}."
                ;;
            status)
                if remote_exec "systemctl is-active --quiet supabase-tg-bot" "$probe_timeout" >/dev/null 2>&1; then
                    log_success "Telegram bot is running on ${runner} host (${TARGET_HOST}) as systemd service supabase-tg-bot."
                else
                    log_info "Telegram bot service is inactive on ${runner} host (${TARGET_HOST})."
                fi
                ;;
            *)
                die "Unknown tg-bot subcommand: '${action}'. Allowed: start, stop, restart, status, deploy, test"
                ;;
        esac
    else
        case "$action" in
            start)
                log_step "Starting multi-host interactive Telegram bot daemon in background..."
                python3 "${PROJECT_ROOT}/services/supabase-tg-bot.py" >/dev/null 2>&1 &
                log_success "Telegram bot started with PID $!."
                ;;
            stop)
                log_step "Stopping Telegram bot daemon..."
                pkill -f "services/supabase-tg-bot.py" 2>/dev/null || true
                log_success "Telegram bot stopped."
                ;;
            status)
                if pgrep -f "services/supabase-tg-bot.py" >/dev/null 2>&1; then
                    log_success "Telegram bot is running (PID: $(pgrep -f "services/supabase-tg-bot.py" | xargs))."
                else
                    log_info "Telegram bot is not currently running."
                fi
                ;;
            *)
                die "Unknown tg-bot subcommand: '${action}'. Allowed: start, stop, restart, status, test"
                ;;
        esac
    fi
}
