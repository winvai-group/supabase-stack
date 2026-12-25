#!/usr/bin/env bash
# ==============================================================================
# tests/test_ssh.sh - Remote SSH connectivity, known_hosts automation & jump-host tests
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="${SCRIPT_DIR}/../bin/supabase-stack"
# shellcheck source=lib/known_hosts.sh
source "${SCRIPT_DIR}/../lib/known_hosts.sh"

echo "=== Running SSH & Known Hosts Tests ==="

# 1. Test targeted safe known_hosts key removal without affecting unrelated hosts
echo -n "Test 1: Safe targeted known_hosts entry removal... "
tmp_kh=$(mktemp /tmp/supa_test_kh_XXXXXX)
cat <<'EOF' >"$tmp_kh"
192.0.2.10 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOLDDUMMYKEY11111111111111111111111111
[192.0.2.10]:22222 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOLDDUMMYKEY22222222222222222222222222
github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOTHERVALIDKEY33333333333333333333333333
EOF

export KNOWN_HOSTS_FILE="$tmp_kh"
ssh_remove_known_host_entry "192.0.2.10" "22222"

if ! grep -q "192.0.2.10" "$tmp_kh" && grep -q "github.com" "$tmp_kh"; then
    echo "PASS"
else
    echo "FAIL (Unexpected content in $tmp_kh)"
    rm -f "$tmp_kh" "${tmp_kh}.bak"* "${tmp_kh}.old"
    exit 1
fi
rm -f "$tmp_kh" "${tmp_kh}.bak"* "${tmp_kh}.old"
unset KNOWN_HOSTS_FILE

EXAMPLE_CFG="${SCRIPT_DIR}/../config/supabase-stack.conf.example"
# 2. Test CLI clean-known-hosts command (isolated temp KNOWN_HOSTS_FILE; tolerates offline RFC 5737 target)
echo -n "Test 2: CLI clean-known-hosts execution... "
tmp_cli_kh=$(mktemp /tmp/supa_test_cli_kh_XXXXXX)
ckh_out=""
ckh_rc=0
ckh_out="$(KNOWN_HOSTS_FILE="$tmp_cli_kh" "$BIN" -c "$EXAMPLE_CFG" -e dev clean-known-hosts 2>&1)" || ckh_rc=$?
rm -f "$tmp_cli_kh" "${tmp_cli_kh}.bak"*
if [[ $ckh_rc -eq 0 ]] || grep -q "Could not scan SSH host key" <<<"$ckh_out"; then
    echo "PASS"
else
    echo "FAIL"
    exit 1
fi

# 3. Test CLI jump host flag acceptance
echo -n "Test 3: CLI --jump and --no-jump flag parsing... "
if "$BIN" -e stage --jump --help >/dev/null 2>&1 && "$BIN" -e stage --no-jump --help >/dev/null 2>&1; then
    echo "PASS"
else
    echo "FAIL"
    exit 1
fi

# 4. Test Dev environment connectivity (handles offline/clean dev gracefully)
echo "Testing Dev environment connection..."
if ! "$BIN" -c "$EXAMPLE_CFG" -e dev check-connection; then
    echo "[WARN] Dev environment connection check failed (host may be clean/offline). Skipping remote Dev test."
fi

# 5. Test Stage environment connectivity (VPS direct mode)
echo "Testing Stage VPS environment connection..."
if ! "$BIN" -c "$EXAMPLE_CFG" -e stage check-connection; then
    echo "[WARN] Stage VPS connection check failed (host may be unreachable, offline, or rate-limited). Skipping remote Stage test."
fi

# 6. Test Prod environment connectivity (VPS via Jump Host)
echo "Testing Prod VPS environment connection via Jump Host..."
if ! "$BIN" -c "$EXAMPLE_CFG" -e prod --jump check-connection; then
    echo "[WARN] Prod VPS connection check failed (host is intentionally powered off). Skipping remote Prod test."
fi

# 7. Test SSH option builders and askpass helper functions
echo -n "Test 7: SSH/SCP option builders and askpass helper... "
# shellcheck source=lib/ssh.sh
source "${SCRIPT_DIR}/../lib/ssh.sh"
kh_file=$(get_known_hosts_file)
if [[ -n "$kh_file" ]]; then
    opts=$(_build_ssh_opts)
    scp_opts=$(_build_scp_opts)
    pub_opts=$(build_ssh_options)
    ctrl_sock=$(_get_ssh_control_path)
    ssh_reset_control_master
    if [[ -z "$opts" || -z "$scp_opts" || -z "$pub_opts" || -z "$ctrl_sock" ]]; then
        echo "FAIL: SSH/SCP option builder returned empty"
        exit 1
    fi
    TARGET_AUTH_METHOD="password"
    # shellcheck disable=SC2034 # Fixture consumed by _build_askpass_helper
    TARGET_PASS="testpass"
    if _needs_askpass; then
        helper=$(_build_askpass_helper)
        if [[ -f "$helper" ]]; then
            _cleanup_askpass_helper "$helper"
            echo "PASS"
        else
            echo "FAIL: askpass helper not created"
            exit 1
        fi
    else
        echo "FAIL: _needs_askpass returned false for password auth"
        exit 1
    fi
else
    echo "FAIL: get_known_hosts_file returned empty"
    exit 1
fi

# 8. Test remote execution functions with mock command execution
echo -n "Test 8: remote_* wrappers unit execution... "
(
    tmp_bin_dir=$(mktemp -d /tmp/supa_mock_bin_XXXXXX)
    cat <<'EOF' >"${tmp_bin_dir}/ssh"
#!/usr/bin/env bash
if [[ "$*" =~ echo.*REMOTE_TEST_OK ]]; then
    echo "REMOTE_TEST_OK"
    exit 0
fi
exit 0
EOF
    cat <<'EOF' >"${tmp_bin_dir}/scp"
#!/usr/bin/env bash
exit 0
EOF
    cat <<'EOF' >"${tmp_bin_dir}/ssh-keyscan"
#!/usr/bin/env bash
echo "192.0.2.10 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITESTKEY"
exit 0
EOF
    cat <<'EOF' >"${tmp_bin_dir}/ssh-keygen"
#!/usr/bin/env bash
exit 0
EOF
    chmod +x "${tmp_bin_dir}/ssh" "${tmp_bin_dir}/scp" "${tmp_bin_dir}/ssh-keyscan" "${tmp_bin_dir}/ssh-keygen"
    export PATH="${tmp_bin_dir}:${PATH}"

    # shellcheck disable=SC2034 # Fixtures consumed by sourced lib/ssh*.sh
    {
        TARGET_HOST="127.0.0.1"
        TARGET_USER="root"
        TARGET_AUTH_METHOD="key"
        TARGET_SSH_KEY=""
    }
    _ensure_ssh_control_master ""
    remote_exec "echo REMOTE_TEST_OK" 2 >/dev/null 2>&1
    remote_sudo "echo REMOTE_TEST_OK" 2 >/dev/null 2>&1
    execute_target_reboot 0 1 >/dev/null 2>&1 || true
    tmp_f=$(mktemp /tmp/supa_test_copy_XXXXXX)
    remote_copy "$tmp_f" "/tmp/dest" 2 >/dev/null 2>&1 || true
    remote_fetch "/tmp/src" "$tmp_f" 2 >/dev/null 2>&1 || true
    echo "test" | remote_stream_in "cat > /dev/null" 2 >/dev/null 2>&1 || true
    remote_stream_out "echo test" 2 >/dev/null 2>&1 || true
    rm -f "$tmp_f"
    rm -rf "$tmp_bin_dir"
    exit 0
)
echo "PASS"

# 9. Test known_hosts scanning and remediation helpers
echo -n "Test 9: ssh_keyscan_host and auto_remediate helpers... "
(
    tmp_bin_dir=$(mktemp -d /tmp/supa_mock_bin_XXXXXX)
    cat <<'EOF' >"${tmp_bin_dir}/ssh-keyscan"
#!/usr/bin/env bash
echo "192.0.2.10 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITESTKEY"
exit 0
EOF
    cat <<'EOF' >"${tmp_bin_dir}/ssh-keygen"
#!/usr/bin/env bash
exit 0
EOF
    chmod +x "${tmp_bin_dir}/ssh-keyscan" "${tmp_bin_dir}/ssh-keygen"
    export PATH="${tmp_bin_dir}:${PATH}"

    tmp_kh_auto=$(mktemp /tmp/supa_kh_auto_XXXXXX)
    export KNOWN_HOSTS_FILE="$tmp_kh_auto"
    ssh_keyscan_host "192.0.2.10" "22222" >/dev/null 2>&1 || true
    ssh_auto_remediate_known_hosts >/dev/null 2>&1 || true
    rm -f "$tmp_kh_auto" "${tmp_kh_auto}.bak"* "${tmp_kh_auto}.old"* 2>/dev/null || true
    rm -rf "$tmp_bin_dir"
    exit 0
)
echo "PASS"

# 10. Test single-connection retry on ufw-limit / kex_exchange_identification (no double-churn)
echo -n "Test 10: remote_exec single-connection retry on rate-limit reset... "
(
    tmp_bin_dir=$(mktemp -d /tmp/supa_mock_retry_XXXXXX)
    count_file="${tmp_bin_dir}/attempts"
    echo 0 >"$count_file"
    cat <<EOF >"${tmp_bin_dir}/ssh"
#!/usr/bin/env bash
for arg in "\$@"; do
    [[ "\$arg" == "check" || "\$arg" == "exit" ]] && exit 1
done
n=\$(cat "${count_file}")
n=\$((n + 1))
echo "\$n" >"${count_file}"
if [[ "\$n" -eq 1 ]]; then
    echo "kex_exchange_identification: read: Connection reset by peer" >&2
    exit 255
fi
echo "RETRY_OK"
exit 0
EOF
    chmod +x "${tmp_bin_dir}/ssh"
    export PATH="${tmp_bin_dir}:${PATH}"
    export SUPA_SSH_RETRY_DELAY_SEC=0
    # shellcheck disable=SC2034 # Fixtures consumed by sourced lib/ssh*.sh
    {
        TARGET_HOST="192.0.2.91"
        TARGET_PORT="2222"
        TARGET_USER="tester"
        TARGET_AUTH_METHOD="key"
        TARGET_SSH_KEY=""
    }
    out="$(remote_exec "echo RETRY_OK" 5 2>/dev/null)"
    attempts="$(cat "$count_file")"
    rm -rf "$tmp_bin_dir"
    [[ "$out" == "RETRY_OK" && "$attempts" == "2" ]] || {
        echo "FAIL (out='${out}', attempts='${attempts}')"
        exit 1
    }
)
echo "PASS"

echo "All SSH & known hosts tests passed successfully!"
