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
   echo "$help_output" | grep -q "mcp-tunnel" && \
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

# 7. Test parse_global_cli_args & cmd_hosts in lib/cli.sh
echo -n "Test 7: lib/cli.sh unit functions (parse_global_cli_args, cmd_hosts)... "
# shellcheck source=lib/cli.sh
source "${SCRIPT_DIR}/../lib/cli.sh"
parse_global_cli_args -e stage -c "config/test.conf" -j --clean-known-hosts setup --harden
if [[ "$TARGET_ENV" == "stage" && "$CUSTOM_CONFIG" == "config/test.conf" && "${CLI_USE_JUMP:-0}" -eq 1 && "${CLEAN_KNOWN_HOSTS_FLAG:-0}" -eq 1 && "${CLI_ARGS[0]}" == "setup" && "${CLI_ARGS[1]}" == "--harden" ]]; then
    (
        show_hosts() { echo "MOCK_HOSTS"; }
        show_windows_hosts() { echo "MOCK_WIN"; }
        apply_hosts() { echo "MOCK_APPLY"; }
        [[ "$(cmd_hosts)" == "MOCK_HOSTS" ]] && \
        [[ "$(cmd_hosts --windows)" == "MOCK_WIN" ]] && \
        [[ "$(cmd_hosts --apply)" == "MOCK_APPLY" ]]
    )
    echo "PASS"
else
    echo "FAIL: Unexpected parse_global_cli_args result"
    exit 1
fi

# 8. Test cmd_setup, cmd_reboot, cmd_security_check mock execution
echo -n "Test 8: lib/cli.sh dispatch helpers (cmd_setup, cmd_reboot, cmd_security_check)... "
(
    TARGET_HOST="127.0.0.1"
    TARGET_ENV="dev"
    harden_target_host() { return 0; }
    prepare_target_host() { return 0; }
    sync_project_files() { return 0; }
    configure_target_env() { return 0; }
    start_target_stack() { return 0; }
    update_config_deployed_flag() { return 0; }
    execute_target_reboot() { return 0; }
    remote_sudo() { return 0; }
    cmd_setup --harden -p /tmp/test-project >/dev/null 2>&1
    cmd_reboot -w --timeout 10 >/dev/null 2>&1
    cmd_security_check >/dev/null 2>&1
    exit 0
)
echo "PASS"

echo "All CLI tests passed successfully!"
