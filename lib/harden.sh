#!/usr/bin/env bash
# ==============================================================================
# lib/harden.sh - Master Hardening & Server Preparation Orchestrator
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# Rule: Standalone profile without harming Supabase stack services.
#       Configurable 3-port perimeter (HTTP, HTTPS, SSH). VictoriaMetrics TSDB only.
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_HARDEN_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_HARDEN_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"
# shellcheck source=lib/users_sec.sh
source "$(dirname "${BASH_SOURCE[0]}")/users_sec.sh"
# shellcheck source=lib/sshd_sec.sh
source "$(dirname "${BASH_SOURCE[0]}")/sshd_sec.sh"
# shellcheck source=lib/firewall_sec.sh
source "$(dirname "${BASH_SOURCE[0]}")/firewall_sec.sh"
# shellcheck source=lib/monitoring_sec.sh
source "$(dirname "${BASH_SOURCE[0]}")/monitoring_sec.sh"
# shellcheck source=lib/telegram_sec.sh
source "$(dirname "${BASH_SOURCE[0]}")/telegram_sec.sh"

# Install fundamental security packages and kernel sysctl parameters
prepare_system_security_baseline() {
    log_step "Applying kernel sysctl tuning and security baseline on ${TARGET_HOST}"

    local baseline_script="
set -Eeuo pipefail

# 1. Sysctl security and Docker routing configuration
cat << 'EOF' > /etc/sysctl.d/99-supabase-stack.conf
# Supabase Stack Hardened Baseline
net.ipv4.ip_forward = 1
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
net.ipv6.conf.lo.disable_ipv6 = 1
net.ipv4.conf.all.rp_filter = 2
net.ipv4.conf.default.rp_filter = 2
fs.file-max = 2097152
fs.inotify.max_user_watches = 524288
fs.inotify.max_user_instances = 8192
net.core.somaxconn = 65535
net.ipv4.tcp_max_syn_backlog = 8192
net.ipv4.tcp_syncookies = 1
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.default.accept_source_route = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0
net.ipv4.tcp_keepalive_time = 60
net.ipv4.tcp_keepalive_intvl = 10
net.ipv4.tcp_keepalive_probes = 3
EOF

sysctl --system >/dev/null 2>&1 || true

# 2. Package repositories and fundamental tools
if command -v apt-get >/dev/null 2>&1; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq >/dev/null 2>&1 || true
    apt-get install -y -qq \
        curl git openssl jq ca-certificates apt-transport-https gnupg lsb-release \
        fail2ban iptables iptables-persistent netfilter-persistent python3 python3-pip unattended-upgrades \
        >/dev/null 2>&1 || true
elif command -v dnf >/dev/null 2>&1; then
    dnf install -y -q curl git openssl jq ca-certificates fail2ban iptables iptables-services python3 python3-pip >/dev/null 2>&1 || true
fi

# 3. Configure automated unattended security updates
cat << 'EOF' > /etc/apt/apt.conf.d/20auto-upgrades
APT::Periodic::Update-Package-Lists \"1\";
APT::Periodic::Unattended-Upgrade \"1\";
APT::Periodic::AutocleanInterval \"7\";
EOF

# 4. SSH performance & anti-delay baseline (disable reverse DNS to avoid banner timeouts)
mkdir -p /etc/ssh/sshd_config.d
if ! grep -qE '^[[:space:]]*Include[[:space:]]+/etc/ssh/sshd_config.d/\*\.conf' /etc/ssh/sshd_config 2>/dev/null; then
    sed -i '1s|^|Include /etc/ssh/sshd_config.d/*.conf\n|' /etc/ssh/sshd_config
fi
cat << 'EOF_DNS' > /etc/ssh/sshd_config.d/00-supabase-dns.conf
UseDNS no
MaxStartups 100:30:200
EOF_DNS
chmod 0644 /etc/ssh/sshd_config.d/00-supabase-dns.conf
systemctl reload ssh.service 2>/dev/null || systemctl reload ssh 2>/dev/null || true
sleep 2
"
    remote_sudo "$baseline_script" "${DEFAULT_EXTENDED_TIMEOUT_SEC:-300}"
    log_success "System security baseline and kernel tuning applied on ${TARGET_HOST}."
}

# Update active configuration file with migrated SSH port
update_config_ssh_port() {
    local env="$1"
    local new_port="${2:-}"
    update_config_deployed_flag "$env" "true"

    local cfg_file="${ACTIVE_CONFIG_FILE}"
    if [[ ! -f "$cfg_file" ]]; then
        return 0
    fi
    local real_cfg
    real_cfg="$(readlink -f "$cfg_file")"
    if [[ "$env" == "dev" && -n "${DEV_HOST:-}" && -n "${new_port:-}" ]]; then
        sed -i -E "s|(@${DEV_HOST}):[0-9]+|\1:${new_port}|g" "$real_cfg"
        log_info "Updated jump host references targeting ${DEV_HOST} to port ${new_port} in ${real_cfg}."
    fi
}

# Update active configuration file with migrated access user
update_config_access_user() {
    local env="$1"
    local new_user="$2"
    local cfg_file="${ACTIVE_CONFIG_FILE}"

    if [[ ! -f "$cfg_file" || -z "$new_user" ]]; then
        return 0
    fi

    local real_cfg
    real_cfg="$(readlink -f "$cfg_file")"

    local env_var=""
    case "$env" in
        dev) env_var="DEV_USER" ;;
        stage) env_var="STAGE_USER" ;;
        prod) env_var="PROD_USER" ;;
        *) return 0 ;;
    esac

    (
        flock -x 200
        backup_file "$real_cfg"

        if grep -q "^${env_var}=" "$real_cfg"; then
            sed -i -e "s|^${env_var}=.*$|${env_var}=\"${new_user}\"|" "$real_cfg"
        else
            echo "${env_var}=\"${new_user}\"" >> "$real_cfg"
        fi
        log_info "Updated ${env_var}=\"${new_user}\" in ${real_cfg}."
    ) 200>"/tmp/supa_cfg.lock"
}

# Master execution entrypoint for hardening a target environment
harden_target_host() {
    local env="${1:-$TARGET_ENV}"
    resolve_env "$env"

    log_step "=========================================================="
    log_step " Initiating Supabase Stack Hardening on [${env^^}] ${TARGET_HOST}"
    log_step "=========================================================="

    # Phase 1: Test Initial Connectivity
    log_info "Phase 1: Testing initial connectivity to ${TARGET_USER}@${TARGET_HOST}:${TARGET_PORT}..."
    local default_port="${TARGET_SSH_DEFAULT_PORT:-${DEFAULT_SSH_PORT}}"
    local custom_port="${TARGET_SSH_CUSTOM_PORT:-${DEFAULT_HARDENED_SSH_PORT}}"
    local check_timeout="${DEFAULT_SSH_CHECK_TIMEOUT_SEC:-15}"

    local connected=0
    for attempt in 1 2; do
        if remote_exec "uname -a" "$check_timeout" >/dev/null 2>&1; then
            connected=1
            break
        fi
        sleep 2
    done

    if [[ "$connected" -eq 0 ]]; then
        # Probe default port (first access to clean server)
        if [[ "$TARGET_PORT" != "$default_port" ]]; then
            log_info "Initial probe on port ${TARGET_PORT} failed. Checking default SSH port ${default_port}..."
            local old_port="$TARGET_PORT"
            TARGET_PORT="$default_port"
            for attempt in 1 2; do
                if remote_exec "uname -a" "$check_timeout" >/dev/null 2>&1; then
                    log_info "Host responded on default SSH port ${default_port}!"
                    connected=1
                    break
                fi
                sleep 2
            done
            if [[ "$connected" -eq 0 ]]; then
                TARGET_PORT="$old_port"
            fi
        fi

        # Probe custom port if already migrated
        if [[ "$connected" -eq 0 && "$TARGET_PORT" != "$custom_port" ]]; then
            log_info "Probe on port ${TARGET_PORT} failed. Checking custom hardened port ${custom_port}..."
            local old_port="$TARGET_PORT"
            TARGET_PORT="$custom_port"
            for attempt in 1 2; do
                if remote_exec "uname -a" "$check_timeout" >/dev/null 2>&1; then
                    log_info "Host is already responding on custom hardened port ${custom_port}!"
                    connected=1
                    break
                fi
                sleep 2
            done
            if [[ "$connected" -eq 0 ]]; then
                TARGET_PORT="$old_port"
            fi
        fi

        if [[ "$connected" -eq 0 ]]; then
            die "Cannot connect to ${TARGET_USER}@${TARGET_HOST} on port ${TARGET_PORT} (checked ${default_port}, ${custom_port}). Verify network and credentials."
        fi
    fi
    log_success "Connection confirmed on port ${TARGET_PORT}."

    # Phase 2: Security Baseline & Kernel Tuning
    prepare_system_security_baseline

    # Phase 3: Access User Management & 2-Users Invariant
    configure_target_access_user
    local access_user="${TARGET_ACCESS_USER:-$TARGET_USER}"
    if [[ -z "$access_user" ]]; then
        access_user="$TARGET_USER"
    fi

    # Phase 4: SSH Daemon Hardening & Port Migration
    configure_target_sshd "$access_user"
    if verify_ssh_migrated_connection "$access_user"; then
        TARGET_PORT="${TARGET_SSH_CUSTOM_PORT:-${DEFAULT_HARDENED_SSH_PORT}}"
        TARGET_USER="$access_user"
        update_config_deployed_flag "$env" "true"
        update_config_access_user "$env" "$access_user"
    fi

    # Phase 5: Standalone Perimeter Firewall & DOCKER-USER Isolation
    configure_target_firewall

    # Phase 6: VictoriaMetrics TSDB & Node Exporter
    configure_target_monitoring

    # Phase 7: Autonomous Telegram Watchdog
    configure_target_telegram_watchdog

    # Phase 8: Safely close old SSH default port once custom port is verified
    local target_ssh_port_configured="${TARGET_SSH_CUSTOM_PORT:-${DEFAULT_HARDENED_SSH_PORT}}"
    if [[ "$TARGET_PORT" == "$target_ssh_port_configured" ]]; then
        close_old_ssh_port
    fi

    # Phase 9: Final Verification & Audit
    log_step "Phase 9: Running final security audit on ${TARGET_HOST}..."
    local default_ssh_port="${TARGET_SSH_DEFAULT_PORT:-${DEFAULT_SSH_PORT}}"
    local http_port="${HTTP_PORT:-${DEFAULT_HTTP_PORT}}"
    local https_port="${HTTPS_PORT:-${DEFAULT_HTTPS_PORT}}"
    local audit_port_filter=":(${http_port}|${https_port}|${target_ssh_port_configured}|${default_ssh_port})\b"
    local audit_script="
set -Eeuo pipefail
echo '--- Active Listening External Ports ---'
ss -tuln | grep -E '${audit_port_filter}' || true

echo '--- Netfilter Policy ---'
iptables -L INPUT -n | head -n 8

echo '--- VictoriaMetrics Status ---'
systemctl is-active victoria-metrics node_exporter supabase-exporter.timer supabase-watchdog || true
"
    remote_sudo "$audit_script" "${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}"

    log_success "=========================================================="
    log_success " Server [${env^^}] ${TARGET_HOST} successfully hardened!"
    log_success " Perimeter: 3 Ports (${http_port}, ${https_port}, ${TARGET_PORT})"
    log_success " Direct Root Access: DISABLED"
    log_success " Access User: ${TARGET_USER} (SSH Keys Only)"
    log_success " Monitoring: VictoriaMetrics (${DEFAULT_LOOPBACK_IP}:${DEFAULT_VM_PORT})"
    log_success " Watchdog: Active (Autonomous Telegram Alerts)"
    log_success "=========================================================="
}
