#!/usr/bin/env bash
# ==============================================================================
# tests/test_docker_perimeter.sh - Unit & mock tests for lib/docker_perimeter.sh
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
# shellcheck source=lib/docker_perimeter.sh
source "${PROJECT_ROOT}/lib/docker_perimeter.sh"

echo "=== Running Docker Perimeter Isolation Tests ==="

load_config "${PROJECT_ROOT}/config/supabase-stack.conf.example"
resolve_env "dev"

PERIMETER_LIB="${PROJECT_ROOT}/lib/docker_perimeter.sh"

# 1. Verify exported functions exist
echo -n "Test 1: Exported perimeter functions exist... "
if declare -f configure_docker_perimeter >/dev/null && declare -f verify_docker_perimeter >/dev/null; then
    echo "PASS"
else
    echo "FAIL: Missing configure_docker_perimeter or verify_docker_perimeter"
    exit 1
fi

# 2. Verify host firewall neutrality (zero INPUT/OUTPUT/UFW/firewalld/fail2ban/sshd/rules.v* mutations)
echo -n "Test 2: Host firewall neutrality invariant (no INPUT/OUTPUT/UFW/fail2ban/sshd changes)... "
uncommented_lib="$(grep -vE '^[[:space:]]*#' "$PERIMETER_LIB")"
if grep -qiE '(iptables[[:space:]].*(INPUT|OUTPUT)|systemctl.*(ufw|firewalld)|fail2ban|sshd|/etc/iptables/rules\.v)' <<<"$uncommented_lib"; then
    echo "FAIL: lib/docker_perimeter.sh mutates host firewall, fail2ban, sshd, or /etc/iptables/rules.v*!"
    exit 1
fi
echo "PASS"

# 3. Forbid iptables-persistent and netfilter-persistent in lib/docker_perimeter.sh
echo -n "Test 3: Forbid iptables-persistent / netfilter-persistent in lib/docker_perimeter.sh... "
if grep -qiE '(iptables-persistent|netfilter-persistent)' "$PERIMETER_LIB"; then
    echo "FAIL: lib/docker_perimeter.sh must not reference or install iptables-persistent / netfilter-persistent!"
    exit 1
fi
echo "PASS"

# 4. Verify owned SUPABASE-PERIMETER sub-chain, sysctl ip_forward, script & systemd unit
echo -n "Test 4: SUPABASE-PERIMETER rules, DOCKER-USER jump, IPv6, sysctl ip_forward & systemd unit... "
if grep -q "net.ipv4.ip_forward=1" "$PERIMETER_LIB" &&
    grep -q "/etc/sysctl.d/99-supabase-stack.conf" "$PERIMETER_LIB" &&
    grep -q 'PERIMETER_CHAIN_NAME="SUPABASE-PERIMETER"' "$PERIMETER_LIB" &&
    grep -q "iptables -N DOCKER-USER" "$PERIMETER_LIB" &&
    grep -q "iptables -C FORWARD -j DOCKER-USER" "$PERIMETER_LIB" &&
    grep -q "ESTABLISHED,RELATED" "$PERIMETER_LIB" &&
    grep -Fq 'iptables -A \"\$CHAIN\" -j DROP' "$PERIMETER_LIB" &&
    ! grep -q "iptables -F DOCKER-USER" "$PERIMETER_LIB" &&
    ! grep -q "iptables -A DOCKER-USER -j DROP" "$PERIMETER_LIB" &&
    grep -q "ip6tables" "$PERIMETER_LIB" &&
    grep -q "{{println .Subnet}}" "$PERIMETER_LIB" &&
    grep -q "_insert_chain_before_return" "$PERIMETER_LIB" &&
    grep -q "/usr/local/sbin/supabase-docker-perimeter.sh" "$PERIMETER_LIB" &&
    grep -q "/etc/systemd/system/supabase-docker-perimeter.service" "$PERIMETER_LIB" &&
    grep -q "After=network-online.target docker.service" "$PERIMETER_LIB" &&
    grep -q "RemainAfterExit=yes" "$PERIMETER_LIB" &&
    grep -q "systemctl enable --now supabase-docker-perimeter.service" "$PERIMETER_LIB"; then
    echo "PASS"
else
    echo "FAIL: Required SUPABASE-PERIMETER isolation, IPv6, script, or systemd unit definitions missing"
    exit 1
fi

# 5. Mock configure_docker_perimeter and inspect rendered script
echo -n "Test 5: configure_docker_perimeter rendered script verification... "
(
    captured_file=$(mktemp /tmp/supa_perimeter_test_XXXXXX)
    remote_sudo() {
        printf '%s' "$1" >"$captured_file"
        return 0
    }
    configure_docker_perimeter >/dev/null 2>&1
    if grep -q "HTTP_PORT_NUM='80'" "$captured_file" &&
        grep -q "HTTPS_PORT_NUM='443'" "$captured_file" &&
        grep -q "LOOPBACK_NET='127.0.0.1/32'" "$captured_file" &&
        grep -q "CHAIN_NAME='SUPABASE-PERIMETER'" "$captured_file" &&
        grep -q "ALLOW_CIDRS=" "$captured_file" &&
        grep -q "SCRIPT_MODE='0750'" "$captured_file" &&
        grep -q "chown root:root" "$captured_file" &&
        grep -Fq "cat << 'EOF_PERIMETER' >>" "$captured_file" &&
        bash -n "$captured_file" &&
        grep -Fq 'local tool="$1"' "$captured_file" &&
        grep -Fq 'iptables -A "$CHAIN" -j DROP' "$captured_file" &&
        grep -Fq 'ip6tables -A "$CHAIN" -j DROP' "$captured_file" &&
        grep -q '{{range .IPAM.Config}}{{println .Subnet}}{{end}}' "$captured_file" &&
        grep -q '_insert_chain_before_return' "$captured_file" &&
        grep -q "supabase-docker-perimeter.service" "$captured_file" &&
        ! grep -q "PRIV_NET_A" "$captured_file" &&
        ! grep -q "iptables -F DOCKER-USER" "$captured_file" &&
        ! grep -q "iptables -A DOCKER-USER -j DROP" "$captured_file" &&
        ! grep -qE "iptables[[:space:]].*(INPUT|OUTPUT)" "$captured_file" &&
        ! grep -qiE "(iptables-persistent|netfilter-persistent)" "$captured_file"; then
        inner_file=$(mktemp /tmp/supa_perimeter_inner_XXXXXX)
        awk "/^cat << 'EOF_PERIMETER'/{flag=1; next} /^EOF_PERIMETER$/{flag=0} flag" "$captured_file" >"$inner_file"
        bash -n "$inner_file"
        rm -f "$inner_file" "$captured_file"
        exit 0
    fi
    rm -f "$captured_file"
    exit 1
)
echo "PASS"

# 6. Mock verify_docker_perimeter pass & fail paths
echo -n "Test 6: verify_docker_perimeter pass and fail handling... "
(
    remote_sudo() { return 0; }
    verify_docker_perimeter >/dev/null 2>&1
)
(
    remote_sudo() { return 1; }
    if verify_docker_perimeter >/dev/null 2>&1; then
        exit 1
    fi
    exit 0
)
echo "PASS"

# 7. CLI help and legacy command removal check
echo -n "Test 7: CLI exposes docker-perimeter/check-perimeter and excludes removed commands... "
help_out="$("${PROJECT_ROOT}/bin/supabase-stack" --help)"
if grep -q "docker-perimeter" <<<"$help_out" &&
    grep -q "check-perimeter" <<<"$help_out" &&
    ! grep -qE "\b(harden|security-check|tg-bot)\b" <<<"$help_out"; then
    echo "PASS"
else
    echo "FAIL: CLI help mismatch for perimeter or removed commands"
    exit 1
fi

# 8. Reject shell metacharacters in DOCKER_PERIMETER_ALLOW_CIDRS
echo -n "Test 8: DOCKER_PERIMETER_ALLOW_CIDRS rejects shell metacharacters... "
(
    remote_sudo() { return 0; }
    if DOCKER_PERIMETER_ALLOW_CIDRS="192.0.2.0/24; id" configure_docker_perimeter >/dev/null 2>&1; then
        exit 1
    fi
    DOCKER_PERIMETER_ALLOW_CIDRS="10.0.0.0/8, 2001:db8::/32" configure_docker_perimeter >/dev/null 2>&1
)
echo "PASS"

echo "All Docker perimeter isolation tests passed successfully!"
