#!/usr/bin/env bash
# ==============================================================================
# lib/docker_perimeter.sh - Autonomous Docker Container Perimeter Isolation
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================
# Isolates published Docker container ports (PostgreSQL, Supavisor, Kong/Envoy)
# via the netfilter DOCKER-USER chain without modifying host INPUT rules,
# SSH settings, fail2ban, UFW, or firewalld.
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_DOCKER_PERIMETER_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_DOCKER_PERIMETER_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"

# Configure DOCKER-USER chain and IPv4 forwarding autonomously on target host
configure_docker_perimeter() {
    local http_port="${HTTP_PORT:-${DEFAULT_HTTP_PORT}}"
    local https_port="${HTTPS_PORT:-${DEFAULT_HTTPS_PORT}}"
    local loopback_cidr="${DEFAULT_LOOPBACK_IP}/32"
    local priv_cidr_a="${DEFAULT_RFC1918_CLASS_A:-10.0.0.0/8}"
    local priv_cidr_b="${DEFAULT_RFC1918_CLASS_B:-172.16.0.0/12}"
    local priv_cidr_c="${DEFAULT_RFC1918_CLASS_C:-192.168.0.0/16}"
    local dir_mode_std="${DIR_MODE_STD:-0755}"

    log_step "Configuring autonomous Docker perimeter isolation (DOCKER-USER) on ${TARGET_HOST} (WAN ports: ${http_port}, ${https_port})"

    local perimeter_script="
set -Eeuo pipefail

HTTP_PORT_NUM='${http_port}'
HTTPS_PORT_NUM='${https_port}'
LOOPBACK_NET='${loopback_cidr}'
PRIV_NET_A='${priv_cidr_a}'
PRIV_NET_B='${priv_cidr_b}'
PRIV_NET_C='${priv_cidr_c}'
DIR_MODE='${dir_mode_std}'

# 1. Enable IPv4 packet forwarding for Docker networking and persist in sysctl.d
sysctl -w net.ipv4.ip_forward=1 >/dev/null 2>&1 || true
mkdir -p /etc/sysctl.d
sysctl_conf='/etc/sysctl.d/99-supabase-stack.conf'
if [ -f \"\$sysctl_conf\" ]; then
    if ! grep -q '^net\.ipv4\.ip_forward[[:space:]]*=[[:space:]]*1' \"\$sysctl_conf\"; then
        cp -p \"\$sysctl_conf\" \"\${sysctl_conf}.bak.\$(date +%Y%m%d_%H%M%S_%3N)\"
        echo 'net.ipv4.ip_forward=1' >> \"\$sysctl_conf\"
    fi
else
    echo 'net.ipv4.ip_forward=1' > \"\$sysctl_conf\"
fi

# 2. Ensure iptables & netfilter persistence tools are present (host-firewall neutral)
if ! command -v iptables >/dev/null 2>&1 || { [ ! -f /usr/share/netfilter-persistent/plugins.d/15-ip4tables ] && ! command -v netfilter-persistent >/dev/null 2>&1; }; then
    if command -v apt-get >/dev/null 2>&1; then
        if command -v debconf-set-selections >/dev/null 2>&1; then
            echo iptables-persistent iptables-persistent/autosave_v4 boolean false | debconf-set-selections || true
            echo iptables-persistent iptables-persistent/autosave_v6 boolean false | debconf-set-selections || true
        fi
        export DEBIAN_FRONTEND=noninteractive
        apt-get update -qq >/dev/null 2>&1 || true
        apt-get install -y -qq iptables iptables-persistent netfilter-persistent >/dev/null 2>&1 || true
    elif command -v dnf >/dev/null 2>&1; then
        dnf install -y -q iptables iptables-services >/dev/null 2>&1 || true
        systemctl enable iptables >/dev/null 2>&1 || true
    fi
fi

# 3. Configure DOCKER-USER chain exclusively (never touch host INPUT, UFW, or firewalld)
iptables -N DOCKER-USER 2>/dev/null || true
iptables -F DOCKER-USER

# 3.1 Ensure FORWARD chain jumps to DOCKER-USER
if ! iptables -C FORWARD -j DOCKER-USER 2>/dev/null; then
    iptables -I FORWARD 1 -j DOCKER-USER
fi

# 3.2 Allow established and related container connections
iptables -A DOCKER-USER -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT

# 3.3 Allow loopback and RFC1918 private networks (inter-container & local checks)
iptables -A DOCKER-USER -s \"\$LOOPBACK_NET\" -j ACCEPT
iptables -A DOCKER-USER -s \"\$PRIV_NET_A\" -j ACCEPT
iptables -A DOCKER-USER -s \"\$PRIV_NET_B\" -j ACCEPT
iptables -A DOCKER-USER -s \"\$PRIV_NET_C\" -j ACCEPT

# 3.4 Allow external WAN inbound traffic ONLY to published web proxy ports
iptables -A DOCKER-USER -p tcp --dport \"\$HTTP_PORT_NUM\" -j ACCEPT
iptables -A DOCKER-USER -p tcp --dport \"\$HTTPS_PORT_NUM\" -j ACCEPT
iptables -A DOCKER-USER -p udp --dport \"\$HTTPS_PORT_NUM\" -j ACCEPT

# 3.5 Explicitly drop all other external inbound traffic to container ports
iptables -A DOCKER-USER -j DROP

# 4. Persist netfilter rules safely without duplicating dynamic Docker bridge chains
install -m \"\$DIR_MODE\" -d /etc/iptables
rules_v4='/etc/iptables/rules.v4'
if [ -f \"\$rules_v4\" ]; then
    cp -p \"\$rules_v4\" \"\${rules_v4}.bak.\$(date +%Y%m%d_%H%M%S_%3N)\"
fi
if command -v iptables-save >/dev/null 2>&1; then
    iptables-save | grep -Ev \
        -e '^:(DOCKER|DOCKER-ISOLATION-STAGE-1|DOCKER-ISOLATION-STAGE-2)[[:space:]]' \
        -e '^-A (DOCKER|DOCKER-ISOLATION-STAGE-1|DOCKER-ISOLATION-STAGE-2)[[:space:]]' \
        -e '-j (DOCKER|DOCKER-ISOLATION-STAGE-1|DOCKER-ISOLATION-STAGE-2)([[:space:]]|$)' \
        -e '(-i|-o)[[:space:]]+(docker0|br-[0-9a-fA-F]+|docker_gwbridge|veth[0-9a-fA-F]*)' \
        > \"\$rules_v4\" 2>/dev/null || iptables-save > \"\$rules_v4\"
fi

if command -v systemctl >/dev/null 2>&1; then
    systemctl enable netfilter-persistent >/dev/null 2>&1 || true
fi
"

    remote_sudo "$perimeter_script" "${DEFAULT_BACKUP_TIMEOUT_SEC:-120}"
    log_success "Docker perimeter isolation (DOCKER-USER) active on ${TARGET_HOST}."
}

# Verify DOCKER-USER chain, FORWARD link, and IPv4 forwarding on target host
verify_docker_perimeter() {
    local http_port="${HTTP_PORT:-${DEFAULT_HTTP_PORT}}"
    local https_port="${HTTPS_PORT:-${DEFAULT_HTTPS_PORT}}"

    log_step "Verifying Docker perimeter isolation (DOCKER-USER) on ${TARGET_HOST}"

    local verify_cmd="
set -Eeuo pipefail
HTTP_PORT_NUM='${http_port}'
HTTPS_PORT_NUM='${https_port}'

ip_fwd=\$(sysctl -n net.ipv4.ip_forward 2>/dev/null || echo '0')
if [ \"\$ip_fwd\" != '1' ]; then
    echo 'ERROR: net.ipv4.ip_forward is not enabled (expected 1)' >&2
    exit 1
fi
echo \"net.ipv4.ip_forward: \${ip_fwd} (OK)\"

if ! iptables -C FORWARD -j DOCKER-USER 2>/dev/null; then
    echo 'ERROR: FORWARD chain does not jump to DOCKER-USER' >&2
    exit 1
fi
echo 'FORWARD -> DOCKER-USER link: OK'

docker_user_rules=\$(iptables -S DOCKER-USER 2>/dev/null || true)
if [ -z \"\$docker_user_rules\" ]; then
    echo 'ERROR: DOCKER-USER chain is missing or empty' >&2
    exit 1
fi

if ! echo \"\$docker_user_rules\" | grep -q -- '-j DROP'; then
    echo 'ERROR: DOCKER-USER chain is missing trailing DROP rule' >&2
    exit 1
fi

if ! echo \"\$docker_user_rules\" | grep -q -- \"--dport \${HTTP_PORT_NUM} -j ACCEPT\" || ! echo \"\$docker_user_rules\" | grep -q -- \"--dport \${HTTPS_PORT_NUM} -j ACCEPT\"; then
    echo 'ERROR: DOCKER-USER chain missing HTTP/HTTPS allow rules' >&2
    exit 1
fi

echo 'DOCKER-USER rules:'
iptables -L DOCKER-USER -n --line-numbers
"

    if remote_sudo "$verify_cmd" "${DEFAULT_COMMAND_TIMEOUT_SEC:-30}"; then
        log_success "Docker perimeter isolation (DOCKER-USER) verified on ${TARGET_HOST}."
        return 0
    else
        log_error "Docker perimeter verification failed on ${TARGET_HOST}."
        return 1
    fi
}
