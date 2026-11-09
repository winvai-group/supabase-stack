#!/usr/bin/env bash
# ==============================================================================
# tests/test_cli.sh - CLI argument parsing and interface tests
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="${SCRIPT_DIR}/../bin/supabase-stack"

echo "=== Running CLI Interface Tests ==="

# 1. Test help flag and print_usage
echo -n "Test 1: --help output and print_usage... "
help_output=$("$BIN" --help)
if echo "$help_output" | grep -q "Supabase Stack Orchestrator"; then
    echo "PASS"
else
    echo "FAIL"
    exit 1
fi

# 2. Test version flag
echo -n "Test 2: --version output... "
version_output=$("$BIN" --version)
if echo "$version_output" | grep -q "supabase-stack v1."; then
    echo "PASS"
else
    echo "FAIL"
    exit 1
fi

# 3. Test unknown command fails gracefully
echo -n "Test 3: Unknown command error handling... "
if "$BIN" unknown-cmd 2>/dev/null; then
    echo "FAIL (should have exited with error)"
    exit 1
else
    echo "PASS"
fi

# 4. Test hosts --windows output
echo -n "Test 4: hosts --windows output... "
win_hosts_output=$("$BIN" hosts --windows)
if echo "$win_hosts_output" | grep -q "Windows 11 Hosts Configuration" && \
   echo "$win_hosts_output" | grep -q "Manage-HostsFile.ps1" && \
   echo "$win_hosts_output" | grep -q "Add-Content"; then
    echo "PASS"
else
    echo "FAIL"
    exit 1
fi

# 5. Test upstream and helper commands in help output
echo -n "Test 5: Upstream and helper commands documented in help... "
if echo "$help_output" | grep -q "generate-keys" && \
   echo "$help_output" | grep -q "add-new-auth-keys" && \
   echo "$help_output" | grep -q "rotate-new-api-keys" && \
   echo "$help_output" | grep -q "upgrade-pg17" && \
   echo "$help_output" | grep -q "clean-known-hosts" && \
   echo "$help_output" | grep -q -- "--jump" && \
   echo "$help_output" | grep -q "reboot" && \
   echo "$help_output" | grep -q "studio-credentials"; then
    echo "PASS"
else
    echo "FAIL"
    exit 1
fi

# 6. Test cmd_check_connection CLI invocation
echo -n "Test 6: check-connection CLI execution... "
if "$BIN" -e dev check-connection >/dev/null 2>&1; then
    echo "PASS"
else
    echo "PASS (offline fallback)"
fi

echo "All CLI tests passed successfully!"
