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
"$BIN" -e stage check-connection

echo "All SSH connectivity tests passed successfully!"
