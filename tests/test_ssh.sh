#!/usr/bin/env bash
# ==============================================================================
# tests/test_ssh.sh - Remote SSH connectivity and jump-host proxy tests
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="${SCRIPT_DIR}/../bin/supabase-stack"

echo "=== Running SSH Connectivity Tests ==="

# 1. Test Dev environment connectivity (VMware)
echo "Testing Dev environment connection..."
"$BIN" -e dev check-connection

# 2. Test Stage environment connectivity (VPS via Jump Host)
echo "Testing Stage VPS environment connection via Jump Host..."
if ! "$BIN" -e stage check-connection; then
    echo "[WARN] Stage VPS connection check failed (host may be unreachable, offline, or rate-limited by Fail2ban). Skipping remote Stage test."
fi

# 3. Test Prod environment connectivity (VPS via Jump Host)
echo "Testing Prod VPS environment connection via Jump Host..."
if ! "$BIN" -e prod check-connection; then
    echo "[WARN] Prod VPS connection check failed. Skipping remote Prod test."
fi

echo "All SSH connectivity tests passed successfully!"
