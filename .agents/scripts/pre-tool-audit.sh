#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/pre-tool-audit.sh - PreToolUse Hook Handler for Antigravity
# ==============================================================================
set -Eeuo pipefail

# Read stdin JSON payload
INPUT=$(cat)

# Resolve workspace/repository root dynamically
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

# Extract tool name and target path(s) accurately from JSON payload so file
# contents mentioning upstream vendor directories do not trigger false positives.
if command -v python3 >/dev/null 2>&1; then
    decision="$(
        python3 - "$REPO_ROOT" "$INPUT" <<'EOF_PY'
import json
import os
import re
import sys

repo_root = os.path.normpath(sys.argv[1])
raw = sys.argv[2]
try:
    payload = json.loads(raw)
except Exception:
    print("allow")
    sys.exit(0)

tool_name = payload.get("name") or payload.get("tool_name") or ""
write_tools = {
    "write_to_file",
    "replace_file_content",
    "multi_replace_file_content",
    "write_file",
    "edit_file",
}
if tool_name not in write_tools:
    print("allow")
    sys.exit(0)

args = payload.get("arguments") or payload.get("tool_input") or payload
if isinstance(args, str):
    try:
        args = json.loads(args)
    except Exception:
        args = {}

candidates = []
if isinstance(args, dict):
    for key in ("Path", "path", "TargetFile", "target_file", "AbsolutePath", "file_path"):
        val = args.get(key)
        if isinstance(val, str) and val:
            candidates.append(val)

vendor_dir = os.path.join(repo_root, "supabase-master")
for path_val in candidates:
    norm = os.path.normpath(path_val)
    if norm == vendor_dir or norm.startswith(vendor_dir + os.sep) or re.search(r'(?:^|[\\/])supabase-master(?:[\\/]|$)', path_val):
        print("deny")
        sys.exit(0)

print("allow")
EOF_PY
    )"
    if [[ "$decision" == "deny" ]]; then
        echo '{"decision": "deny", "reason": "Violation of Upstream Vendor Script Invariance: editing files in supabase-master is strictly forbidden."}'
        exit 0
    fi
fi

# Allow execution
echo '{"decision": "allow"}'
exit 0
