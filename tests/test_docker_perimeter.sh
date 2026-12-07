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
if grep -vE '^[[:space:]]*#' "$PERIMETER_LIB" | grep -qiE '(iptables[[:space:]].*(INPUT|OUTPUT)|systemctl.*(ufw|firewalld)|fail2ban|sshd|/etc/iptables/rules\.v)'; then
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

# 4. Verify DOCKER-USER rules, sysctl ip_forward, perimeter script & systemd unit
echo -n "Test 4: DOCKER-USER rules, RFC1918, sysctl ip_forward, script & systemd unit... "
if grep -q "net.ipv4.ip_forward=1" "$PERIMETER_LIB" &&
    grep -q "/etc/sysctl.d/99-supabase-stack.conf" "$PERIMETER_LIB" &&
    grep -q "iptables -N DOCKER-USER" "$PERIMETER_LIB" &&
    grep -q "iptables -C FORWARD -j DOCKER-USER" "$PERIMETER_LIB" &&
    grep -q "ESTABLISHED,RELATED" "$PERIMETER_LIB" &&
    grep -q "iptables -A DOCKER-USER -j DROP" "$PERIMETER_LIB" &&
    grep -q "/usr/local/sbin/supabase-docker-perimeter.sh" "$PERIMETER_LIB" &&
    grep -q "/etc/systemd/system/supabase-docker-perimeter.service" "$PERIMETER_LIB" &&
    grep -q "After=network-online.target docker.service" "$PERIMETER_LIB" &&
    grep -q "RemainAfterExit=yes" "$PERIMETER_LIB" &&
    grep -q "systemctl enable --now supabase-docker-perimeter.service" "$PERIMETER_LIB"; then
    echo "PASS"
else
    echo "FAIL: Required DOCKER-USER isolation, script, or systemd unit definitions missing"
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
        grep -q "PRIV_NET_A='10.0.0.0/8'" "$captured_file" &&
        grep -q "PRIV_NET_B='172.16.0.0/12'" "$captured_file" &&
        grep -q "PRIV_NET_C='192.168.0.0/16'" "$captured_file" &&
        grep -q "SCRIPT_MODE='0750'" "$captured_file" &&
        grep -q "chown root:root" "$captured_file" &&
        grep -q "iptables -A DOCKER-USER -j DROP" "$captured_file" &&
        grep -q "supabase-docker-perimeter.service" "$captured_file" &&
        ! grep -qE "iptables[[:space:]].*(INPUT|OUTPUT)" "$captured_file" &&
        ! grep -qiE "(iptables-persistent|netfilter-persistent)" "$captured_file"; then
        rm -f "$captured_file"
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
if echo "$help_out" | grep -q "docker-perimeter" &&
    echo "$help_out" | grep -q "check-perimeter" &&
    ! echo "$help_out" | grep -qE "\b(harden|security-check|tg-bot)\b"; then
    echo "PASS"
else
    echo "FAIL: CLI help mismatch for perimeter or removed commands"
    exit 1
fi

echo "All Docker perimeter isolation tests passed successfully!"
