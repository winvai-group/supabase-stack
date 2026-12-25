#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/pre-tool-audit.sh - PreToolUse Hook Handler for Antigravity
# ==============================================================================
# Reads JSON payload strictly from stdin (never argv to avoid /proc cmdline
# leakage and ARG_MAX limits). Fails closed on missing parser or malformed JSON.
# ==============================================================================
set -Eeuo pipefail

# Fail closed if python3 is unavailable
if ! command -v python3 >/dev/null 2>&1; then
    printf '{"decision": "deny", "reason": "pre-tool-audit fail-closed: python3 is unavailable to validate tool call."}\n'
    exit 0
fi

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
COMMON_DIR="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"

PY_SCRIPT="$(
    cat <<'EOF_PY'
import json
import os
import re
import sys


def deny(reason: str) -> None:
    print(json.dumps({"decision": "deny", "reason": reason}))
    sys.exit(0)


def allow() -> None:
    print(json.dumps({"decision": "allow"}))
    sys.exit(0)


repo_root = os.path.realpath(sys.argv[1])
common_dir = sys.argv[2].strip()
roots = [repo_root]
if common_dir:
    common_root = os.path.realpath(os.path.dirname(common_dir))
    if common_root not in roots:
        roots.append(common_root)

try:
    raw = sys.stdin.read()
    payload = json.loads(raw)
except Exception as exc:
    deny(f"pre-tool-audit fail-closed: invalid JSON payload ({exc}).")

if not isinstance(payload, dict):
    deny("pre-tool-audit fail-closed: payload must be a JSON object.")

tool_name = payload.get("name") or payload.get("tool_name") or ""
args = payload.get("arguments") or payload.get("tool_input") or payload
if isinstance(args, str):
    try:
        args = json.loads(args)
    except Exception:
        deny("pre-tool-audit fail-closed: tool arguments JSON could not be parsed.")

if not isinstance(args, dict):
    args = {}

write_tools = {
    "write_to_file",
    "replace_file_content",
    "multi_replace_file_content",
    "write_file",
    "edit_file",
}

if tool_name in write_tools:
    candidates = []
    for key in ("Path", "path", "TargetFile", "target_file", "AbsolutePath", "file_path"):
        val = args.get(key)
        if isinstance(val, str) and val:
            candidates.append(val)

    for path_val in candidates:
        # Resolve both literal normalized path and realpath (defeats symlink bypasses)
        abs_val = path_val if os.path.isabs(path_val) else os.path.join(repo_root, path_val)
        norm_val = os.path.normpath(abs_val)
        real_val = os.path.realpath(abs_val)

        # 1. Strictly forbid any edits inside supabase-master/ across worktrees & symlinks
        for root in roots:
            vendor_dir = os.path.join(root, "supabase-master")
            for p in (norm_val, real_val):
                if p == vendor_dir or p.startswith(vendor_dir + os.sep):
                    deny("Violation of Upstream Vendor Script Invariance: editing files in supabase-master is strictly forbidden.")
        if re.search(r'(?:^|[\\/])supabase-master(?:[\\/]|$)', path_val):
            deny("Violation of Upstream Vendor Script Invariance: editing files in supabase-master is strictly forbidden.")

        # 2. Protect governance & live config files unless explicitly permitted by policy
        allow_gov = os.environ.get("SUPA_POLICY_ALLOW_GOVERNANCE_EDIT") == "1"
        if not allow_gov:
            for root in roots:
                for p in (norm_val, real_val):
                    try:
                        rel = os.path.relpath(p, root).replace("\\", "/")
                    except ValueError:
                        continue
                    if rel.startswith(".."):
                        continue
                    if rel == ".agents/hooks.json" or rel.startswith(".agents/scripts/") or rel == "VERSION":
                        deny(f"Protected governance file '{rel}' cannot be modified without explicit policy approval.")
                    if rel.startswith("config/") and not rel.endswith(".example"):
                        deny(f"Protected configuration file '{rel}' cannot be modified without explicit policy approval.")

    allow()

if tool_name == "run_command":
    cmd = str(args.get("CommandLine") or args.get("command") or "")
    if not cmd:
        allow()

    # Block mutating supabase-master/ via shell commands
    mut_re = r'\b(rm|mv|cp|chmod|chown|touch|truncate|dd|sed\s+-i|perl\s+-i|tee|install|mkdir)\b'
    if re.search(r'supabase-master', cmd) and (
        re.search(mut_re, cmd) or re.search(r'(>|>>)\s*[^\s]*supabase-master', cmd)
    ):
        deny("Violation of Upstream Vendor Script Invariance: mutating supabase-master via shell command is forbidden.")

    # Block reading sensitive local secret files via shell commands
    secret_file_re = r'(config/supabase-stack\.conf\b|config/\.secret_signatures\b|(^|[\s/"\'=])\.env($|[\s/"\'])|id_(rsa|ed25519|ecdsa|dsa)\b|\.bak\.\d{8}_\d{6}_\d{3})'
    read_cmd_re = r'\b(cat|head|tail|less|more|nl|sed|awk|grep|egrep|fgrep|rg|strings|base64|xxd|od|cp|mv|scp|rsync|curl|wget|tar|zip|python3?)\b'
    if re.search(secret_file_re, cmd) and re.search(read_cmd_re, cmd):
        # Allow git tracking checks and audit scripts referencing filenames without reading secrets
        if not re.search(r'\bgit\s+(ls-files|status|check-ignore)\b', cmd):
            deny("Security policy: reading or copying sensitive local secret files via run_command is blocked.")

    # Block unapproved external exfiltration primitives
    exfil_patterns = (
        r'\bcurl\b[^|;&]*\s(-d|--data|--data-raw|--data-binary|--data-urlencode|-F|--form|-T|--upload-file)\b',
        r'\bwget\b[^|;&]*\s(--post-data|--post-file)\b',
        r'\b(nc|ncat|netcat)\b\s',
    )
    for pat in exfil_patterns:
        if re.search(pat, cmd):
            deny("Security policy: unapproved outbound data upload/exfiltration command is blocked.")

    allow()

allow()
EOF_PY
)"
python3 -c "$PY_SCRIPT" "$REPO_ROOT" "$COMMON_DIR"
