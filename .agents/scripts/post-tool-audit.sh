#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/post-tool-audit.sh - PostToolUse Hook Handler for Antigravity
# ==============================================================================
set -Eeuo pipefail

# Read stdin JSON payload
cat > /dev/null

# Output empty JSON object as required by PostToolUse specification
echo '{}'
exit 0
