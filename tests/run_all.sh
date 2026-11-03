#!/usr/bin/env bash
# ==============================================================================
# tests/run_all.sh - Run all automated tests in the test suite
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "=========================================================="
echo " Starting Supabase Stack Automated Test Suite"
echo "=========================================================="

bash "${SCRIPT_DIR}/test_cli.sh"
echo ""
bash "${SCRIPT_DIR}/test_mask.sh"
echo ""
bash "${SCRIPT_DIR}/test_config.sh"
echo ""
bash "${SCRIPT_DIR}/test_ssl.sh"
echo ""
bash "${SCRIPT_DIR}/test_cache.sh"
echo ""
bash "${SCRIPT_DIR}/test_harden.sh"
echo ""
bash "${SCRIPT_DIR}/test_agents.sh"
echo ""
bash "${SCRIPT_DIR}/test_preflight.sh"
echo ""
bash "${SCRIPT_DIR}/test_ssh.sh"

echo ""
echo "=========================================================="
echo " ALL TESTS PASSED SUCCESSFULLY! "
echo "=========================================================="
