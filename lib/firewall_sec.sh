#!/usr/bin/env bash
# ==============================================================================
# lib/firewall_sec.sh - Standalone profile firewall & 3-port perimeter security
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# Rule: Exactly 3 open ports: HTTP, HTTPS, and SSH (configurable).
#       Docker bridge forwarding preserved (ip_forward=1, DOCKER-USER isolation).
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_FIREWALL_SEC_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_FIREWALL_SEC_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"

configure_target_firewall() {
    local target_ssh_port="${TARGET_SSH_CUSTOM_PORT:-${DEFAULT_HARDENED_SSH_PORT}}"
    local http_port="${HTTP_PORT:-${DEFAULT_HTTP_PORT}}"
    local https_port="${HTTPS_PORT:-${DEFAULT_HTTPS_PORT}}"
    local vm_port="${VM_PORT:-${DEFAULT_VM_PORT}}"
    local exporter_port="${NODE_EXPORTER_PORT:-${DEFAULT_NODE_EXPORTER_PORT}}"
    local std_ssh_port="${TARGET_SSH_DEFAULT_PORT:-${DEFAULT_SSH_PORT}}"
    local fail2ban_bantime="${DEFAULT_FAIL2BAN_BANTIME:-3600}"
    local fail2ban_findtime="${DEFAULT_FAIL2BAN_FINDTIME:-600}"
    local fail2ban_maxretry="${DEFAULT_FAIL2BAN_MAXRETRY:-5}"

    local loopback_cidr="${DEFAULT_LOOPBACK_IP}/32"
    local priv_cidr_class_b="172.16.0.0/12"
    local priv_cidr_class_a="10.0.0.0/8"
    local priv_cidr_class_c="192.168.0.0/16"

    log_step "Configuring Standalone 3-Port Perimeter Firewall on ${TARGET_HOST} (Ports: ${http_port}, ${https_port}, ${target_ssh_port})"

    local fw_script="
set -Eeuo pipefail

SSH_PORT_NUM='${target_ssh_port}'
HTTP_PORT_NUM='${http_port}'
HTTPS_PORT_NUM='${https_port}'
VM_PORT_NUM='${vm_port}'
EXPORTER_PORT_NUM='${exporter_port}'
STD_SSH_PORT_NUM='${std_ssh_port}'
F2B_BANTIME='${fail2ban_bantime}'
F2B_FINDTIME='${fail2ban_findtime}'
F2B_MAXRETRY='${fail2ban_maxretry}'

LOOPBACK_NET='${loopback_cidr}'
PRIV_NET_B='${priv_cidr_class_b}'
PRIV_NET_A='${priv_cidr_class_a}'
PRIV_NET_C='${priv_cidr_class_c}'

# 1. Enable packet forwarding for Docker container networking
sysctl -w net.ipv4.ip_forward=1 >/dev/null 2>&1 || true
if [ -f /etc/sysctl.d/99-supabase-stack.conf ]; then
    grep -q 'net.ipv4.ip_forward=1' /etc/sysctl.d/99-supabase-stack.conf || echo 'net.ipv4.ip_forward=1' >> /etc/sysctl.d/99-supabase-stack.conf
else
    echo 'net.ipv4.ip_forward=1' > /etc/sysctl.d/99-supabase-stack.conf
fi

# 2. Disable conflicting firewall managers (e.g. UFW) to prevent rule flushing on boot
if command -v systemctl >/dev/null 2>&1; then
    systemctl disable --now ufw >/dev/null 2>&1 || true
    systemctl mask ufw >/dev/null 2>&1 || true
fi

# 2.1 Install iptables-persistent & netfilter-persistent non-interactively if missing
if [ ! -f /usr/share/netfilter-persistent/plugins.d/15-ip4tables ] || ! command -v netfilter-persistent >/dev/null 2>&1; then
    if command -v apt-get >/dev/null 2>&1; then
        if command -v debconf-set-selections >/dev/null 2>&1; then
            echo iptables-persistent iptables-persistent/autosave_v4 boolean false | debconf-set-selections || true
            echo iptables-persistent iptables-persistent/autosave_v6 boolean false | debconf-set-selections || true
        fi
        export DEBIAN_FRONTEND=noninteractive
        apt-get update -qq >/dev/null 2>&1 || true
        apt-get install -y -qq iptables-persistent netfilter-persistent >/dev/null 2>&1 || true
    elif command -v dnf >/dev/null 2>&1; then
        dnf install -y -q iptables-services >/dev/null 2>&1 || true
        systemctl enable iptables >/dev/null 2>&1 || true
    fi
fi

# 3. Setup host INPUT chain (Host 3-port perimeter)
iptables -P INPUT ACCEPT
iptables -F INPUT 2>/dev/null || true

# 3.1 Allow loopback
iptables -A INPUT -i lo -j ACCEPT

# 3.2 Allow established & related
iptables -A INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT

# 3.2.1 Allow container-to-host ingress from internal Docker bridge networks
iptables -A INPUT -s "\$PRIV_NET_B" -j ACCEPT

# 3.3 Allow SSH port (and temporary transition fallback port)
iptables -A INPUT -p tcp --dport \"\$SSH_PORT_NUM\" -m conntrack --ctstate NEW,ESTABLISHED -j ACCEPT
if [ \"\$SSH_PORT_NUM\" != \"\$STD_SSH_PORT_NUM\" ]; then
    iptables -A INPUT -p tcp --dport \"\$STD_SSH_PORT_NUM\" -m conntrack --ctstate NEW,ESTABLISHED -j ACCEPT 2>/dev/null || true
fi

# 3.4 Allow HTTP Port (TCP for HTTP / Certbot ACME)
iptables -A INPUT -p tcp --dport \"\$HTTP_PORT_NUM\" -m conntrack --ctstate NEW,ESTABLISHED -j ACCEPT

# 3.5 Allow HTTPS Port (TCP & UDP for HTTPS & HTTP/3 QUIC)
iptables -A INPUT -p tcp --dport \"\$HTTPS_PORT_NUM\" -m conntrack --ctstate NEW,ESTABLISHED -j ACCEPT
iptables -A INPUT -p udp --dport \"\$HTTPS_PORT_NUM\" -m conntrack --ctstate NEW,ESTABLISHED -j ACCEPT

# 3.6 Explicitly drop internal monitoring ports on external interfaces
for p in \"\$VM_PORT_NUM\" \"\$EXPORTER_PORT_NUM\"; do
    iptables -A INPUT ! -i lo -p tcp --dport \"\$p\" -j DROP 2>/dev/null || true
done

# 3.7 Enforce default DROP policy once rules are active
iptables -P INPUT DROP

# 4. Setup DOCKER-USER chain for container isolation without breaking internal services
iptables -N DOCKER-USER 2>/dev/null || true
iptables -F DOCKER-USER

# 4.1 Ensure DOCKER-USER is called from FORWARD
if ! iptables -C FORWARD -j DOCKER-USER 2>/dev/null; then
    iptables -I FORWARD 1 -j DOCKER-USER
fi

# 4.2 Allow established/related container connections
iptables -A DOCKER-USER -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT

# 4.3 Allow all inter-container and internal network traffic
iptables -A DOCKER-USER -s \"\$LOOPBACK_NET\" -j ACCEPT
iptables -A DOCKER-USER -s \"\$PRIV_NET_B\" -j ACCEPT
iptables -A DOCKER-USER -s \"\$PRIV_NET_A\" -j ACCEPT
iptables -A DOCKER-USER -s \"\$PRIV_NET_C\" -j ACCEPT

# 4.4 Allow external inbound traffic to published web proxy ports
iptables -A DOCKER-USER -p tcp --dport \"\$HTTP_PORT_NUM\" -j ACCEPT
iptables -A DOCKER-USER -p tcp --dport \"\$HTTPS_PORT_NUM\" -j ACCEPT
iptables -A DOCKER-USER -p udp --dport \"\$HTTPS_PORT_NUM\" -j ACCEPT

# 4.5 Drop all other external attempts to directly access published container ports
iptables -A DOCKER-USER -j DROP

# 5. Setup Fail2ban protection for SSH port
if ! command -v fail2ban-client >/dev/null 2>&1; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get install -y -qq fail2ban >/dev/null 2>&1 || true
fi

if [ -d /etc/fail2ban ]; then
    cat << EOF > /etc/fail2ban/jail.local
[DEFAULT]
bantime  = \${F2B_BANTIME}
findtime = \${F2B_FINDTIME}
maxretry = \${F2B_MAXRETRY}
banaction = iptables-multiport
ignoreip = \${LOOPBACK_NET} ::1 \${PRIV_NET_B} \${PRIV_NET_A} \${PRIV_NET_C}

[sshd]
enabled  = true
port     = \${SSH_PORT_NUM},\${STD_SSH_PORT_NUM}
mode     = aggressive
backend  = systemd
EOF
    systemctl enable fail2ban >/dev/null 2>&1 || true
    systemctl restart fail2ban >/dev/null 2>&1 || true
fi

# 6. Save netfilter rules safely
mkdir -p /etc/iptables
if command -v iptables-save >/dev/null 2>&1; then
    iptables-save | grep -Ev \
        -e '^:(DOCKER|DOCKER-ISOLATION-STAGE-1|DOCKER-ISOLATION-STAGE-2)[[:space:]]' \
        -e '^-A (DOCKER|DOCKER-ISOLATION-STAGE-1|DOCKER-ISOLATION-STAGE-2)[[:space:]]' \
        -e '-j (DOCKER|DOCKER-ISOLATION-STAGE-1|DOCKER-ISOLATION-STAGE-2)([[:space:]]|$)' \
        -e '(-i|-o)[[:space:]]+(docker0|br-[0-9a-fA-F]+|docker_gwbridge|veth[0-9a-fA-F]*)' \
        > /etc/iptables/rules.v4 2>/dev/null || iptables-save > /etc/iptables/rules.v4
fi

if command -v systemctl >/dev/null 2>&1; then
    systemctl enable netfilter-persistent >/dev/null 2>&1 || true
fi
"
    remote_sudo "$fw_script" "${DEFAULT_BACKUP_TIMEOUT_SEC:-120}"
    log_success "Standalone 3-port perimeter firewall and DOCKER-USER isolation active on ${TARGET_HOST}."
}

# Safely close old SSH port after verified migration
close_old_ssh_port() {
    local target_ssh_port="${TARGET_SSH_CUSTOM_PORT:-${DEFAULT_HARDENED_SSH_PORT}}"
    local std_ssh_port="${TARGET_SSH_DEFAULT_PORT:-${DEFAULT_SSH_PORT}}"
    if [[ "$target_ssh_port" != "$std_ssh_port" ]]; then
        local drop_cmd="
if iptables -C INPUT -p tcp --dport ${std_ssh_port} -m conntrack --ctstate NEW,ESTABLISHED -j ACCEPT 2>/dev/null; then
    iptables -D INPUT -p tcp --dport ${std_ssh_port} -m conntrack --ctstate NEW,ESTABLISHED -j ACCEPT
fi
if ! iptables -C INPUT -p tcp --dport ${std_ssh_port} -j DROP 2>/dev/null; then
    iptables -A INPUT -p tcp --dport ${std_ssh_port} -j DROP
fi
if command -v iptables-save >/dev/null 2>&1; then
    iptables-save | grep -Ev \
        -e '^:(DOCKER|DOCKER-ISOLATION-STAGE-1|DOCKER-ISOLATION-STAGE-2)[[:space:]]' \
        -e '^-A (DOCKER|DOCKER-ISOLATION-STAGE-1|DOCKER-ISOLATION-STAGE-2)[[:space:]]' \
        -e '-j (DOCKER|DOCKER-ISOLATION-STAGE-1|DOCKER-ISOLATION-STAGE-2)([[:space:]]|$)' \
        -e '(-i|-o)[[:space:]]+(docker0|br-[0-9a-fA-F]+|docker_gwbridge|veth[0-9a-fA-F]*)' \
        > /etc/iptables/rules.v4 2>/dev/null || true
fi
"
        remote_sudo "$drop_cmd" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}"
        log_info "Old default SSH port ${std_ssh_port} safely closed in perimeter firewall."
    fi
}
