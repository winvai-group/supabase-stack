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
bash "${SCRIPT_DIR}/test_common.sh"
echo ""
bash "${SCRIPT_DIR}/test_mask.sh"
echo ""
bash "${SCRIPT_DIR}/test_config.sh"
echo ""
bash "${SCRIPT_DIR}/test_ssl.sh"
echo ""
bash "${SCRIPT_DIR}/test_cache.sh"
echo ""
bash "${SCRIPT_DIR}/test_hosts.sh"
echo ""
bash "${SCRIPT_DIR}/test_docker.sh"
echo ""
bash "${SCRIPT_DIR}/test_docker_perimeter.sh"
echo ""
bash "${SCRIPT_DIR}/test_port_guard.sh"
echo ""
bash "${SCRIPT_DIR}/test_modules.sh"
echo ""
bash "${SCRIPT_DIR}/test_upstream_sync.sh"
echo ""
bash "${SCRIPT_DIR}/test_agents.sh"
echo ""
bash "${SCRIPT_DIR}/test_preflight.sh"
echo ""
bash "${SCRIPT_DIR}/test_mcp.sh"
echo ""
bash "${SCRIPT_DIR}/test_ssh.sh"
echo ""
bash "${SCRIPT_DIR}/test_readme_sync.sh"
echo ""
python3 "${SCRIPT_DIR}/coverage_analyzer.py"

echo ""
echo "=========================================================="
echo " ALL TESTS PASSED SUCCESSFULLY! "
echo "=========================================================="
