#!/usr/bin/env bash
# ==============================================================================
# tests/test_harden.sh - Automated unit tests for security hardening modules
# Target: POSIX.1-2024 / Bash 5.1+
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# shellcheck source=lib/common.sh
source "${PROJECT_ROOT}/lib/common.sh"
# shellcheck source=lib/config.sh
source "${PROJECT_ROOT}/lib/config.sh"
# shellcheck source=lib/users_sec.sh
source "${PROJECT_ROOT}/lib/users_sec.sh"
# shellcheck source=lib/sshd_sec.sh
source "${PROJECT_ROOT}/lib/sshd_sec.sh"
# shellcheck source=lib/firewall_sec.sh
source "${PROJECT_ROOT}/lib/firewall_sec.sh"
# shellcheck source=lib/monitoring_sec.sh
source "${PROJECT_ROOT}/lib/monitoring_sec.sh"
# shellcheck source=lib/telegram_sec.sh
source "${PROJECT_ROOT}/lib/telegram_sec.sh"

echo "=== Running Security Hardening Unit Tests ==="

load_config "${PROJECT_ROOT}/config/supabase-stack.conf.example"
resolve_env "dev"

# 1. Test Users Security Invariant (No Deletions, Retain Existing, Root Prohibited)
echo -n "Test 1: User security policy invariant... "
if grep -q "userdel" "${PROJECT_ROOT}/lib/users_sec.sh"; then
    echo "FAIL: userdel found in users_sec.sh! Policy prohibits deleting accounts."
    exit 1
fi
if grep -q "PermitRootLogin no" "${PROJECT_ROOT}/lib/sshd_sec.sh"; then
    echo "PASS"
else
    echo "FAIL: PermitRootLogin no missing from sshd_sec.sh"
    exit 1
fi

# 2. Test SSH Daemon Custom Port Migration Configuration
echo -n "Test 2: SSH custom port migration configuration... "
if grep -qF 'Port \${SSH_PORT_NUM}' "${PROJECT_ROOT}/lib/sshd_sec.sh" && \
   grep -q "PasswordAuthentication no" "${PROJECT_ROOT}/lib/sshd_sec.sh" && \
   grep -q "PubkeyAuthentication yes" "${PROJECT_ROOT}/lib/sshd_sec.sh"; then
    echo "PASS"
else
    echo "FAIL: SSH hardening parameters incomplete"
    exit 1
fi

# 3. Test Standalone 3-Port Perimeter Firewall Rules
echo -n "Test 3: Standalone 3-port perimeter & DOCKER-USER isolation... "
if grep -q 'iptables -A INPUT -p tcp --dport .*HTTP_PORT_NUM' "${PROJECT_ROOT}/lib/firewall_sec.sh" && \
   grep -q 'iptables -A INPUT -p tcp --dport .*HTTPS_PORT_NUM' "${PROJECT_ROOT}/lib/firewall_sec.sh" && \
   grep -q 'iptables -A INPUT -p tcp --dport .*SSH_PORT_NUM' "${PROJECT_ROOT}/lib/firewall_sec.sh" && \
   grep -q "iptables -A DOCKER-USER -j DROP" "${PROJECT_ROOT}/lib/firewall_sec.sh" && \
   grep -q "net.ipv4.ip_forward=1" "${PROJECT_ROOT}/lib/firewall_sec.sh"; then
    echo "PASS"
else
    echo "FAIL: Firewall 3-port perimeter or Docker isolation rules missing"
    exit 1
fi

# 4. Test VictoriaMetrics & Exporter Configuration
echo -n "Test 4: VictoriaMetrics monitoring configuration... "
if grep -qF -- '-httpListenAddr=\${LOOPBACK}:\${VM_PORT_NUM}' "${PROJECT_ROOT}/lib/monitoring_sec.sh" && \
   grep -qF -- '--web.listen-address=\${LOOPBACK}:\${EXPORTER_PORT_NUM}' "${PROJECT_ROOT}/lib/monitoring_sec.sh" && \
   grep -q "supabase-exporter.timer" "${PROJECT_ROOT}/lib/monitoring_sec.sh"; then
    echo "PASS"
else
    echo "FAIL: VictoriaMetrics isolated loopback configuration incomplete"
    exit 1
fi

# 5. Test Supabase Container Exporter Metrics Format
echo -n "Test 5: Supabase container exporter syntax... "
if bash -n "${PROJECT_ROOT}/services/supabase-exporter.sh" && \
   grep -q "supabase_container_status" "${PROJECT_ROOT}/services/supabase-exporter.sh" && \
   grep -q "fail2ban_banned_ips_total" "${PROJECT_ROOT}/services/supabase-exporter.sh"; then
    echo "PASS"
else
    echo "FAIL: Supabase metric exporter syntax or metric keys invalid"
    exit 1
fi

# 6. Test Watchdog & Python Bot Syntax
echo -n "Test 6: Python Watchdog & Multi-Host Bot compilation... "
python3 -m py_compile "${PROJECT_ROOT}/services/supabase-watchdog.py" "${PROJECT_ROOT}/services/tg_bot"/*.py
echo "PASS"

# 7. Test CLI Commands Integration
echo -n "Test 7: CLI help documentation includes harden & tg-bot... "
help_out="$("${PROJECT_ROOT}/bin/supabase-stack" --help)"
if echo "$help_out" | grep -q "harden" && \
   echo "$help_out" | grep -q "security-check" && \
   echo "$help_out" | grep -q "tg-bot"; then
    echo "PASS"
else
    echo "FAIL: CLI help output missing new security commands"
    exit 1
fi

# 8. Test harden_target_host mock orchestration
echo -n "Test 8: harden_target_host orchestrator mock execution... "
(
    # shellcheck source=lib/harden.sh
    source "${PROJECT_ROOT}/lib/harden.sh"
    remote_sudo() {
        return 0
    }
    remote_exec() {
        echo "dev-user-2204"
        return 0
    }
    harden_target_host "dev" >/dev/null 2>&1
    exit 0
)
echo "PASS"

echo "All security hardening unit tests passed successfully!"
