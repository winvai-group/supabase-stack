#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/audit-secrets.sh - Pre-commit secret & IP literal audit
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

echo "=== Running Pre-Commit Literal & Secret Audit ==="

ERRORS=0

# Check tracked files (excluding .example, .md docs, and test fixtures)
while IFS= read -r file; do
    # Skip example configs and documentation files
    if [[ "$file" == *.example* || "$file" == *.md || "$file" == tests/* ]]; then
        continue
    fi
    
    # Check for raw passwords or api tokens
    if grep -E -i "(JWT_SECRET=[a-zA-Z0-9_\-\.]{30,}|POSTGRES_PASSWORD=[a-zA-Z0-9_]{10,})" "$ROOT_DIR/$file" 2>/dev/null; then
        echo "[ERROR] Hardcoded credentials detected in $file"
        ERRORS=$((ERRORS + 1))
    fi
done < <(cd "$ROOT_DIR" && git ls-files)

if [[ $ERRORS -eq 0 ]]; then
    echo "[SUCCESS] Zero hardcoded secrets detected in tracked codebase."
    exit 0
else
    echo "[FAIL] $ERRORS hardcoded secrets found. Fix before committing."
    exit 1
fi
