#!/usr/bin/env bash
# ==============================================================================
# tests/test_cli.sh - CLI argument parsing and interface tests
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="${SCRIPT_DIR}/../bin/supabase-stack"

echo "=== Running CLI Interface Tests ==="

# 1. Test help flag
echo -n "Test 1: --help output... "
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

echo "All CLI tests passed successfully!"
