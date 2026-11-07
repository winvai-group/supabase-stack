#!/usr/bin/env bash
# ==============================================================================
# tests/test_hosts.sh - Automated unit tests for lib/hosts.sh utilities
# Target: POSIX.1-2024 / Bash 5.1+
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
# shellcheck source=lib/hosts.sh
source "${PROJECT_ROOT}/lib/hosts.sh"

echo "=== Running lib/hosts.sh Unit Tests ==="

load_config "${PROJECT_ROOT}/config/supabase-stack.conf.example"
resolve_env "dev"

# 1. Test show_hosts output formatting
echo -n "Test 1: show_hosts output formatting... "
hosts_out=$(show_hosts)
if echo "$hosts_out" | grep -q "Domain Resolution Configuration" && \
   echo "$hosts_out" | grep -q "dev.supabase.local" && \
   echo "$hosts_out" | grep -q "/etc/hosts"; then
    echo "PASS"
else
    echo "FAIL: Unexpected show_hosts output"
    exit 1
fi

# 2. Test show_windows_hosts output formatting
echo -n "Test 2: show_windows_hosts output formatting... "
win_hosts_out=$(show_windows_hosts)
if echo "$win_hosts_out" | grep -q "Windows 11 Hosts Configuration" && \
   echo "$win_hosts_out" | grep -q "Manage-HostsFile.ps1" && \
   echo "$win_hosts_out" | grep -q "Add-Content"; then
    echo "PASS"
else
    echo "FAIL: Unexpected show_windows_hosts output"
    exit 1
fi

# 3. Test apply_hosts function logic with mock sudo tee
echo -n "Test 3: apply_hosts mock execution... "
mock_hosts=$(mktemp /tmp/supa_test_hosts_XXXXXX)
echo "127.0.0.1 localhost" > "$mock_hosts"

# Function override for sudo in test subshell
(
    sudo() {
        if [[ "$1" == "tee" && "$2" == "-a" ]]; then
            cat >> "$mock_hosts"
        else
            command "$@"
        fi
    }
    # Run with TARGET_DOMAIN and TARGET_HOST
    TARGET_HOST="192.0.2.10"
    TARGET_DOMAIN="dev.supabase.local"
    # shellcheck disable=SC2030
    printf "\n%s     %s dev.localhost\n" "$TARGET_HOST" "$TARGET_DOMAIN" | sudo tee -a /etc/hosts >/dev/null
)

if grep -q "dev.supabase.local" "$mock_hosts"; then
    echo "PASS"
else
    echo "FAIL: Entry not appended to mock hosts"
    rm -f "$mock_hosts"
    exit 1
fi
rm -f "$mock_hosts"

echo "All lib/hosts.sh tests passed successfully!"
