#!/usr/bin/env bash
# ==============================================================================
# tests/test_readme_sync.sh - Documentation Synchronization Unit Tests
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

CHECK_SCRIPT="${ROOT_DIR}/.agents/scripts/check-readme-sync.sh"

echo "=== Running Documentation Synchronization Tests ==="

# 1. Verify existence of audit script
echo -n "Test 1: check-readme-sync.sh script existence and permissions... "
if [[ -f "$CHECK_SCRIPT" && -x "$CHECK_SCRIPT" ]]; then
    echo "PASS"
else
    echo "FAIL (Script missing or not executable)"
    exit 1
fi

# 2. Verify git pre-commit hook exists
echo -n "Test 2: Pre-commit git hook existence... "
if [[ -f "${ROOT_DIR}/.githooks/pre-commit" && -x "${ROOT_DIR}/.githooks/pre-commit" ]]; then
    echo "PASS"
else
    echo "FAIL (.githooks/pre-commit missing or not executable)"
    exit 1
fi

# 3. Verify rule definition exists
echo -n "Test 3: Documentation sync invariant rule definition... "
if [[ -f "${ROOT_DIR}/.agents/rules/readme-sync-invariant.md" ]]; then
    echo "PASS"
else
    echo "FAIL (.agents/rules/readme-sync-invariant.md missing)"
    exit 1
fi

# 4. Execute audit script
echo "Test 4: Running check-readme-sync.sh..."
if bash "$CHECK_SCRIPT"; then
    echo "PASS: Documentation is fully synchronized with codebase"
else
    echo "FAIL: Documentation synchronization violations found"
    exit 1
fi

# 5. Verify pre-commit mode execution
echo "Test 5: Running check-readme-sync.sh --pre-commit..."
if DOCS_INTERNAL=1 bash "$CHECK_SCRIPT" --pre-commit; then
    echo "PASS: Pre-commit mode executed successfully"
else
    echo "FAIL: Pre-commit mode failed"
    exit 1
fi

echo "All documentation synchronization tests passed successfully!"
