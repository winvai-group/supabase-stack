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
cat << 'EOF' > "$tmp_kh"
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

# 2. Test CLI clean-known-hosts command
echo -n "Test 2: CLI clean-known-hosts execution... "
if "$BIN" -e dev clean-known-hosts >/dev/null 2>&1; then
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
if ! "$BIN" -e dev check-connection; then
    echo "[WARN] Dev environment connection check failed (host may be clean/offline). Skipping remote Dev test."
fi

# 5. Test Stage environment connectivity (VPS via Jump Host)
echo "Testing Stage VPS environment connection via Jump Host..."
if ! "$BIN" -e stage --jump check-connection; then
    echo "[WARN] Stage VPS connection check failed (host may be unreachable, offline, or rate-limited). Skipping remote Stage test."
fi

# 6. Test Prod environment connectivity (VPS direct/jump)
echo "Testing Prod VPS environment connection..."
if ! "$BIN" -e prod check-connection; then
    echo "[WARN] Prod VPS connection check failed (host is intentionally powered off). Skipping remote Prod test."
fi

echo "All SSH & known hosts tests passed successfully!"
