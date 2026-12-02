#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/pre-tool-audit.sh - PreToolUse Hook Handler for Antigravity
# ==============================================================================
set -Eeuo pipefail

# Read stdin JSON payload
INPUT=$(cat)

# Extract tool call details
TOOL_NAME=$(echo "$INPUT" | grep -o '"name": *"[^"]*"' | head -n1 | cut -d'"' -f4 || echo "")

# Resolve workspace/repository root dynamically
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

# If tool is modifying or editing files, check if targeting forbidden paths
if [[ "$TOOL_NAME" == "write_to_file" || "$TOOL_NAME" == "replace_file_content" || "$TOOL_NAME" == "multi_replace_file_content" || "$TOOL_NAME" == "write_file" || "$TOOL_NAME" == "edit_file" ]]; then
    if grep -q "${REPO_ROOT}/supabase-master" <<<"$INPUT" || grep -q 'supabase-master/' <<<"$INPUT"; then
        echo '{"decision": "deny", "reason": "Violation of Upstream Vendor Script Invariance: editing files in supabase-master/ is strictly forbidden."}'
        exit 0
    fi
fi

# Allow execution
echo '{"decision": "allow"}'
exit 0
