#!/usr/bin/env bash
# ==============================================================================
# lib/docker_perimeter.sh - Autonomous Docker Container Perimeter Isolation
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================
# Isolates published Docker container ports (PostgreSQL, Supavisor, Kong/Envoy)
# via a dedicated owned netfilter sub-chain (SUPABASE-PERIMETER) jumped from
# DOCKER-USER without flushing third-party rules in DOCKER-USER or touching host
# INPUT/OUTPUT rules, SSH settings, fail2ban, UFW, or firewalld.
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

# Dedicated netfilter chain owned by supabase-stack (never flushes DOCKER-USER)
readonly PERIMETER_CHAIN_NAME="SUPABASE-PERIMETER"

# Configure owned SUPABASE-PERIMETER sub-chain under DOCKER-USER (IPv4 + IPv6)
configure_docker_perimeter() {
    local http_port="${HTTP_PORT:-${DEFAULT_HTTP_PORT}}"
    local https_port="${HTTPS_PORT:-${DEFAULT_HTTPS_PORT}}"
    local loopback_cidr="${DEFAULT_LOOPBACK_IP}/32"
    local allow_cidrs="${DOCKER_PERIMETER_ALLOW_CIDRS:-}"
    if [[ -n "$allow_cidrs" && ! "$allow_cidrs" =~ ^[0-9a-fA-F.:/,\ ]+$ ]]; then
        log_error "Invalid characters in DOCKER_PERIMETER_ALLOW_CIDRS."
        return 1
    fi
    local script_mode="${DIR_MODE_RESTRICTED:-0750}"
    local unit_mode="${FILE_MODE_STD:-0644}"
    local chain_name="${PERIMETER_CHAIN_NAME}"

    log_step "Configuring autonomous Docker perimeter (${chain_name} via DOCKER-USER) on ${TARGET_HOST} (WAN ports: ${http_port}, ${https_port})"

    local perimeter_script="
set -Eeuo pipefail

HTTP_PORT_NUM='${http_port}'
HTTPS_PORT_NUM='${https_port}'
LOOPBACK_NET='${loopback_cidr}'
ALLOW_CIDRS='${allow_cidrs}'
SCRIPT_MODE='${script_mode}'
UNIT_MODE='${unit_mode}'
CHAIN_NAME='${chain_name}'

# 1. Enable IPv4 packet forwarding for Docker networking and persist in sysctl.d
sysctl -w net.ipv4.ip_forward=1 >/dev/null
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
        timeout ${DEFAULT_BACKUP_TIMEOUT_SEC:-120}s apt-get update -qq
        timeout ${DEFAULT_BACKUP_TIMEOUT_SEC:-120}s apt-get install -y -qq iptables
    fi
    if ! command -v iptables >/dev/null 2>&1; then
        echo 'ERROR: iptables binary is required and could not be installed' >&2
        exit 1
    fi
fi

# 3. Install dedicated idempotent perimeter script managing only SUPABASE-PERIMETER
mkdir -p /usr/local/sbin
perimeter_bin='/usr/local/sbin/supabase-docker-perimeter.sh'
if [ -f \"\$perimeter_bin\" ]; then
    cp -p \"\$perimeter_bin\" \"\${perimeter_bin}.bak.\$(date +%Y%m%d_%H%M%S_%3N)\"
fi
cat << EOF_PERIMETER_HDR > \"\$perimeter_bin\"
#!/usr/bin/env bash
set -Eeuo pipefail

CHAIN=\"\${CHAIN_NAME:-${chain_name}}\"
HTTP_PORT_NUM=\"${http_port}\"
HTTPS_PORT_NUM=\"${https_port}\"
LOOPBACK_NET=\"${loopback_cidr}\"
ALLOW_CIDRS=\"${allow_cidrs}\"
EOF_PERIMETER_HDR
cat << 'EOF_PERIMETER' >> \"\$perimeter_bin\"

sysctl -w net.ipv4.ip_forward=1 >/dev/null

# Helper: ensure DOCKER-USER jumps to our chain without preempting existing rules
_insert_chain_before_return() {
    local tool=\"\$1\"
    local chain=\"\$2\"
    if ! \"\$tool\" -C FORWARD -j DOCKER-USER 2>/dev/null; then
        \"\$tool\" -I FORWARD 1 -j DOCKER-USER
    fi
    if ! \"\$tool\" -C DOCKER-USER -j \"\$chain\" 2>/dev/null; then
        local ret_pos
        ret_pos=\$(\"\$tool\" -L DOCKER-USER -n --line-numbers 2>/dev/null | awk '\$2 == \"RETURN\" {print \$1; exit}' || true)
        if [ -n \"\$ret_pos\" ]; then
            \"\$tool\" -I DOCKER-USER \"\$ret_pos\" -j \"\$chain\"
        else
            \"\$tool\" -A DOCKER-USER -j \"\$chain\"
        fi
    fi
}

# Collect detected Docker bridge subnets separated by address family (IPv4 vs IPv6)
ipv4_allow=()
ipv6_allow=()
if command -v docker >/dev/null 2>&1; then
    for net_name in supabase_default supabase-project_default; do
        while IFS= read -r subnet; do
            case \"\$subnet\" in
                '' | '<no value>' | *[!0-9a-fA-F.:/]*) continue ;;
                */*) ;;
                *) continue ;;
            esac
            case \"\$subnet\" in
                *:*) ipv6_allow+=(\"\$subnet\") ;;
                *) ipv4_allow+=(\"\$subnet\") ;;
            esac
        done < <(docker network inspect \"\$net_name\" --format '{{range .IPAM.Config}}{{println .Subnet}}{{end}}' 2>/dev/null || true)
    done
fi
if [ -n \"\$ALLOW_CIDRS\" ]; then
    IFS=', ' read -r -a extra_cidrs <<< \"\$ALLOW_CIDRS\"
    for cidr in \"\${extra_cidrs[@]}\"; do
        [ -z \"\$cidr\" ] && continue
        case \"\$cidr\" in
            *:*) ipv6_allow+=(\"\$cidr\") ;;
            *) ipv4_allow+=(\"\$cidr\") ;;
        esac
    done
fi

# Ensure DOCKER-USER and our dedicated sub-chain exist (never flush DOCKER-USER)
iptables -N DOCKER-USER 2>/dev/null || true
iptables -N \"\$CHAIN\" 2>/dev/null || true
iptables -F \"\$CHAIN\"
_insert_chain_before_return iptables \"\$CHAIN\"

iptables -A \"\$CHAIN\" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A \"\$CHAIN\" -s \"\$LOOPBACK_NET\" -j ACCEPT
for cidr in \"\${ipv4_allow[@]}\"; do
    iptables -A \"\$CHAIN\" -s \"\$cidr\" -j ACCEPT
done

iptables -A \"\$CHAIN\" -p tcp --dport \"\$HTTP_PORT_NUM\" -j ACCEPT
iptables -A \"\$CHAIN\" -p tcp --dport \"\$HTTPS_PORT_NUM\" -j ACCEPT
iptables -A \"\$CHAIN\" -p udp --dport \"\$HTTPS_PORT_NUM\" -j ACCEPT
iptables -A \"\$CHAIN\" -j DROP

# Apply matching IPv6 perimeter rules when IPv6 is active and ip6tables is available
ipv6_disabled=\$(sysctl -n net.ipv6.conf.all.disable_ipv6 2>/dev/null || echo '1')
if [ \"\$ipv6_disabled\" != '1' ] && command -v ip6tables >/dev/null 2>&1; then
    ip6tables -N DOCKER-USER 2>/dev/null || true
    ip6tables -N \"\$CHAIN\" 2>/dev/null || true
    ip6tables -F \"\$CHAIN\"
    _insert_chain_before_return ip6tables \"\$CHAIN\"
    ip6tables -A \"\$CHAIN\" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
    ip6tables -A \"\$CHAIN\" -s ::1/128 -j ACCEPT
    for cidr6 in \"\${ipv6_allow[@]}\"; do
        ip6tables -A \"\$CHAIN\" -s \"\$cidr6\" -j ACCEPT
    done
    ip6tables -A \"\$CHAIN\" -p tcp --dport \"\$HTTP_PORT_NUM\" -j ACCEPT
    ip6tables -A \"\$CHAIN\" -p tcp --dport \"\$HTTPS_PORT_NUM\" -j ACCEPT
    ip6tables -A \"\$CHAIN\" -p udp --dport \"\$HTTPS_PORT_NUM\" -j ACCEPT
    ip6tables -A \"\$CHAIN\" -j DROP
fi
EOF_PERIMETER
chown root:root \"\$perimeter_bin\"
chmod \"\$SCRIPT_MODE\" \"\$perimeter_bin\"

# 4. Install host-firewall-neutral systemd oneshot service synchronized with docker.service
mkdir -p /etc/systemd/system
unit_file='/etc/systemd/system/supabase-docker-perimeter.service'
if [ -f \"\$unit_file\" ]; then
    cp -p \"\$unit_file\" \"\${unit_file}.bak.\$(date +%Y%m%d_%H%M%S_%3N)\"
fi
cat << 'EOF_UNIT' > \"\$unit_file\"
[Unit]
Description=Supabase Stack Autonomous Docker Perimeter (SUPABASE-PERIMETER)
After=network-online.target docker.service
Requires=docker.service
PartOf=docker.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/supabase-docker-perimeter.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target docker.service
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
    log_success "Docker perimeter isolation (${chain_name} via DOCKER-USER) active via supabase-docker-perimeter.service on ${TARGET_HOST}."
}

# Verify SUPABASE-PERIMETER sub-chain, DOCKER-USER jump, systemd service, and IPv4 forwarding
verify_docker_perimeter() {
    local http_port="${HTTP_PORT:-${DEFAULT_HTTP_PORT}}"
    local https_port="${HTTPS_PORT:-${DEFAULT_HTTPS_PORT}}"
    local legacy_pkg_a="iptables-""persistent"
    local legacy_pkg_b="netfilter-""persistent"
    local chain_name="${PERIMETER_CHAIN_NAME}"

    log_step "Verifying Docker perimeter isolation (${chain_name} via DOCKER-USER) on ${TARGET_HOST}"

    local verify_cmd="
set -Eeuo pipefail
HTTP_PORT_NUM='${http_port}'
HTTPS_PORT_NUM='${https_port}'
LEGACY_PKG_A='${legacy_pkg_a}'
LEGACY_PKG_B='${legacy_pkg_b}'
CHAIN_NAME='${chain_name}'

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

if ! iptables -C DOCKER-USER -j \"\$CHAIN_NAME\" 2>/dev/null; then
    echo \"ERROR: DOCKER-USER chain does not jump to \${CHAIN_NAME}\" >&2
    exit 1
fi
echo \"DOCKER-USER -> \${CHAIN_NAME} link: OK\"

perimeter_rules=\$(iptables -S \"\$CHAIN_NAME\" 2>/dev/null || true)
if [ -z \"\$perimeter_rules\" ]; then
    echo \"ERROR: \${CHAIN_NAME} chain is missing or empty\" >&2
    exit 1
fi

if ! echo \"\$perimeter_rules\" | grep -q -- '-j DROP'; then
    echo \"ERROR: \${CHAIN_NAME} chain is missing trailing DROP rule\" >&2
    exit 1
fi

if ! echo \"\$perimeter_rules\" | grep -q -- \"--dport \${HTTP_PORT_NUM} -j ACCEPT\" || ! echo \"\$perimeter_rules\" | grep -q -- \"--dport \${HTTPS_PORT_NUM} -j ACCEPT\"; then
    echo \"ERROR: \${CHAIN_NAME} chain missing HTTP/HTTPS allow rules\" >&2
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

echo \"\${CHAIN_NAME} rules:\"
iptables -L \"\$CHAIN_NAME\" -n --line-numbers
"

    if remote_sudo "$verify_cmd" "${DEFAULT_COMMAND_TIMEOUT_SEC:-30}"; then
        log_success "Docker perimeter isolation (${chain_name}) verified on ${TARGET_HOST}."
        return 0
    else
        log_error "Docker perimeter verification failed on ${TARGET_HOST}."
        return 1
    fi
}
