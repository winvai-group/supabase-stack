#!/usr/bin/env bash
# ==============================================================================
# lib/docker_perimeter.sh - Autonomous Docker Container Perimeter Isolation
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================
# Isolates published Docker container ports (PostgreSQL, Supavisor, Kong/Envoy)
# via the netfilter DOCKER-USER chain and a host-firewall-neutral systemd unit
# (supabase-docker-perimeter.service) without modifying host INPUT/OUTPUT rules,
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

# Configure DOCKER-USER chain, systemd perimeter service, and IPv4 forwarding autonomously
configure_docker_perimeter() {
    local http_port="${HTTP_PORT:-${DEFAULT_HTTP_PORT}}"
    local https_port="${HTTPS_PORT:-${DEFAULT_HTTPS_PORT}}"
    local loopback_cidr="${DEFAULT_LOOPBACK_IP}/32"
    local priv_cidr_a="${DEFAULT_RFC1918_CLASS_A:-10.0.0.0/8}"
    local priv_cidr_b="${DEFAULT_RFC1918_CLASS_B:-172.16.0.0/12}"
    local priv_cidr_c="${DEFAULT_RFC1918_CLASS_C:-192.168.0.0/16}"
    local script_mode="${DIR_MODE_RESTRICTED:-0750}"
    local unit_mode="${FILE_MODE_STD:-0644}"

    log_step "Configuring autonomous Docker perimeter isolation (DOCKER-USER) on ${TARGET_HOST} (WAN ports: ${http_port}, ${https_port})"

    local perimeter_script="
set -Eeuo pipefail

HTTP_PORT_NUM='${http_port}'
HTTPS_PORT_NUM='${https_port}'
LOOPBACK_NET='${loopback_cidr}'
PRIV_NET_A='${priv_cidr_a}'
PRIV_NET_B='${priv_cidr_b}'
PRIV_NET_C='${priv_cidr_c}'
SCRIPT_MODE='${script_mode}'
UNIT_MODE='${unit_mode}'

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

# 2. Ensure iptables binary is present (NEVER install packages that conflict with ufw/firewalld)
if ! command -v iptables >/dev/null 2>&1; then
    if command -v apt-get >/dev/null 2>&1; then
        export DEBIAN_FRONTEND=noninteractive
        timeout ${DEFAULT_BACKUP_TIMEOUT_SEC:-120}s apt-get update -qq >/dev/null 2>&1 || true
        timeout ${DEFAULT_BACKUP_TIMEOUT_SEC:-120}s apt-get install -y -qq iptables >/dev/null 2>&1 || true
    fi
    if ! command -v iptables >/dev/null 2>&1; then
        echo 'ERROR: iptables binary is required and could not be installed' >&2
        exit 1
    fi
fi

# 3. Install dedicated idempotent DOCKER-USER perimeter script
mkdir -p /usr/local/sbin
perimeter_bin='/usr/local/sbin/supabase-docker-perimeter.sh'
if [ -f \"\$perimeter_bin\" ]; then
    cp -p \"\$perimeter_bin\" \"\${perimeter_bin}.bak.\$(date +%Y%m%d_%H%M%S_%3N)\"
fi
cat << EOF_PERIMETER > \"\$perimeter_bin\"
#!/usr/bin/env bash
set -Eeuo pipefail

# Manage exclusively DOCKER-USER chain and FORWARD -> DOCKER-USER jump
sysctl -w net.ipv4.ip_forward=1 >/dev/null 2>&1 || true
iptables -N DOCKER-USER 2>/dev/null || true
iptables -F DOCKER-USER

if ! iptables -C FORWARD -j DOCKER-USER 2>/dev/null; then
    iptables -I FORWARD 1 -j DOCKER-USER
fi

iptables -A DOCKER-USER -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A DOCKER-USER -s \${LOOPBACK_NET} -j ACCEPT
iptables -A DOCKER-USER -s \${PRIV_NET_A} -j ACCEPT
iptables -A DOCKER-USER -s \${PRIV_NET_B} -j ACCEPT
iptables -A DOCKER-USER -s \${PRIV_NET_C} -j ACCEPT
iptables -A DOCKER-USER -p tcp --dport \${HTTP_PORT_NUM} -j ACCEPT
iptables -A DOCKER-USER -p tcp --dport \${HTTPS_PORT_NUM} -j ACCEPT
iptables -A DOCKER-USER -p udp --dport \${HTTPS_PORT_NUM} -j ACCEPT
iptables -A DOCKER-USER -j DROP
EOF_PERIMETER
chown root:root \"\$perimeter_bin\"
chmod \"\$SCRIPT_MODE\" \"\$perimeter_bin\"

# 4. Install host-firewall-neutral systemd oneshot service
mkdir -p /etc/systemd/system
unit_file='/etc/systemd/system/supabase-docker-perimeter.service'
if [ -f \"\$unit_file\" ]; then
    cp -p \"\$unit_file\" \"\${unit_file}.bak.\$(date +%Y%m%d_%H%M%S_%3N)\"
fi
cat << 'EOF_UNIT' > \"\$unit_file\"
[Unit]
Description=Supabase Stack Autonomous Docker Perimeter (DOCKER-USER)
After=network-online.target docker.service
Wants=docker.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/supabase-docker-perimeter.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF_UNIT
chown root:root \"\$unit_file\"
chmod \"\$UNIT_MODE\" \"\$unit_file\"

# 5. Apply perimeter rules and enable boot persistence
if command -v systemctl >/dev/null 2>&1; then
    systemctl daemon-reload
    systemctl enable --now supabase-docker-perimeter.service
else
    \"\$perimeter_bin\"
fi
"

    remote_sudo "$perimeter_script" "${DEFAULT_BACKUP_TIMEOUT_SEC:-120}"
    log_success "Docker perimeter isolation (DOCKER-USER) active via supabase-docker-perimeter.service on ${TARGET_HOST}."
}

# Verify DOCKER-USER chain, FORWARD link, systemd service, and IPv4 forwarding on target host
verify_docker_perimeter() {
    local http_port="${HTTP_PORT:-${DEFAULT_HTTP_PORT}}"
    local https_port="${HTTPS_PORT:-${DEFAULT_HTTPS_PORT}}"
    local legacy_pkg_a="iptables-""persistent"
    local legacy_pkg_b="netfilter-""persistent"

    log_step "Verifying Docker perimeter isolation (DOCKER-USER) on ${TARGET_HOST}"

    local verify_cmd="
set -Eeuo pipefail
HTTP_PORT_NUM='${http_port}'
HTTPS_PORT_NUM='${https_port}'
LEGACY_PKG_A='${legacy_pkg_a}'
LEGACY_PKG_B='${legacy_pkg_b}'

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

if [ ! -x /usr/local/sbin/supabase-docker-perimeter.sh ]; then
    echo 'ERROR: /usr/local/sbin/supabase-docker-perimeter.sh is missing or not executable' >&2
    exit 1
fi
echo 'Perimeter script: /usr/local/sbin/supabase-docker-perimeter.sh (OK)'

if command -v systemctl >/dev/null 2>&1; then
    if ! systemctl is-enabled --quiet supabase-docker-perimeter.service 2>/dev/null; then
        echo 'ERROR: supabase-docker-perimeter.service is not enabled' >&2
        exit 1
    fi
    if ! systemctl is-active --quiet supabase-docker-perimeter.service 2>/dev/null; then
        echo 'ERROR: supabase-docker-perimeter.service is not active' >&2
        exit 1
    fi
    echo 'Perimeter systemd unit: supabase-docker-perimeter.service enabled & active (OK)'
fi

if command -v dpkg-query >/dev/null 2>&1; then
    for pkg in \"\$LEGACY_PKG_A\" \"\$LEGACY_PKG_B\"; do
        if dpkg-query -W -f='\${Status}' \"\$pkg\" 2>/dev/null | grep -q 'install ok installed'; then
            echo \"ERROR: Conflicting legacy package '\${pkg}' is installed (breaks ufw); remove it and rely on supabase-docker-perimeter.service\" >&2
            exit 1
        fi
    done
    echo 'Legacy conflicting netfilter packages: absent (OK)'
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
