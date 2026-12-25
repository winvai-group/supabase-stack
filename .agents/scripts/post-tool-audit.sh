#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/post-tool-audit.sh - PostToolUse Hook Handler for Antigravity
# ==============================================================================
# Automatically checks documentation synchronization after file edits using
# structured JSON parsing on stdin. Emits structured advisory output without
# silently swallowing drift or breaking execution flow.
# ==============================================================================
set -Eeuo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

if ! command -v python3 >/dev/null 2>&1; then
    printf '{"advisory": "python3 unavailable; post-tool doc sync check skipped"}\n'
    exit 0
fi

# Extract modified file path strictly from stdin (matches Path, path, TargetFile, file_path)
edited_path="$(
    PY_SCRIPT="$(
        cat <<'EOF_PY'
import json
import sys

try:
    payload = json.load(sys.stdin)
except Exception:
    sys.exit(0)

args = payload.get("arguments") or payload.get("tool_input") or payload
if isinstance(args, str):
    try:
        args = json.loads(args)
    except Exception:
        args = {}

if isinstance(args, dict):
    for key in ("Path", "path", "TargetFile", "target_file", "AbsolutePath", "file_path"):
        val = args.get(key)
        if isinstance(val, str) and val:
            print(val)
            break
EOF_PY
    )"
    python3 -c "$PY_SCRIPT"
)"

if [[ -n "$edited_path" && "$edited_path" =~ (/|^)(bin|lib|overlays|scripts|config)/ ]]; then
    sync_script="${REPO_ROOT}/.agents/scripts/check-readme-sync.sh"
    if [[ -f "$sync_script" ]]; then
        sync_out=""
        sync_rc=0
        sync_out="$(bash "$sync_script" 2>&1)" || sync_rc=$?
        if [[ $sync_rc -ne 0 ]]; then
            python3 - "$edited_path" "$sync_rc" "$sync_out" <<'EOF_PY'
import json
import sys

edited, rc, out = sys.argv[1], int(sys.argv[2]), sys.argv[3]
lines = [ln for ln in out.splitlines() if ln.strip()][:5]
print(json.dumps({
    "advisory": f"Documentation sync check reported drift (exit {rc}) after editing {edited}. Update README.md and README_RU.md.",
    "details": lines,
}))
EOF_PY
            exit 0
        fi
    fi
fi

echo '{}'
exit 0
