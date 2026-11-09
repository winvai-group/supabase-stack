#!/usr/bin/env bash
# ==============================================================================
# lib/telegram_deploy.sh - Interactive Multi-Host Telegram Bot Deployment
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_TELEGRAM_DEPLOY_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_TELEGRAM_DEPLOY_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"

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
