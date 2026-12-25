#!/usr/bin/env bash
# ==============================================================================
# lib/mcp_envoy.sh - Shared Envoy MCP Route Locator, RBAC & Status Builders
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================

if [[ -n "${_SUPA_MCP_ENVOY_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_MCP_ENVOY_SH_LOADED=1

# Emit shared Python helper defining find_mcp_route_ranges(lines) and regexes.
# Reused identically by configure_target_mcp() and cmd_mcp_status() so route
# matching rules never drift between mutation and status inspection.
_emit_envoy_mcp_locator_py() {
    cat <<'EOF_LOCATOR'
_ROUTE_ITEM_RE = re.compile(r"^(\s*)- (?:match|name):\s*(?:.*)?$")
_MATCH_KEY_RE = re.compile(r"^(\s*)(?:-\s+)?match:\s*(?:#.*)?$")
_NAMED_ROUTE_RE = re.compile(r"^(\s*)- name:\s*(?:.*)?$")
_MCP_PREFIX_RE = re.compile(r"^\s*prefix:\s*[\x27\x22]?(?:/api)?/mcp/?[\x27\x22]?\s*(?:#.*)?$")

def find_mcp_route_ranges(lines):
    ranges = []
    seen = set()
    for p_idx, line in enumerate(lines):
        if line.lstrip().startswith("#") or not _MCP_PREFIX_RE.match(line):
            continue
        p_indent = len(line) - len(line.lstrip(" "))
        min_indent = p_indent
        match_idx = None
        for k in range(p_idx - 1, -1, -1):
            st = lines[k].strip()
            if not st or st.startswith("#"):
                continue
            ind = len(lines[k]) - len(lines[k].lstrip(" "))
            if ind < min_indent:
                if _MATCH_KEY_RE.match(lines[k]):
                    match_idx = k
                    break
                min_indent = ind
        if match_idx is None:
            continue
        m_line = lines[match_idx]
        m_indent = len(m_line) - len(m_line.lstrip(" "))
        if m_line.lstrip().startswith("- match:"):
            r_idx, r_indent = match_idx, m_indent
        else:
            r_idx, r_indent = None, None
            for k in range(match_idx - 1, -1, -1):
                st = lines[k].strip()
                if not st or st.startswith("#"):
                    continue
                ind = len(lines[k]) - len(lines[k].lstrip(" "))
                if ind < m_indent:
                    if _NAMED_ROUTE_RE.match(lines[k]):
                        r_idx, r_indent = k, ind
                    break
        if r_idx is None or r_idx in seen:
            continue
        seen.add(r_idx)
        end_idx = len(lines)
        for k in range(r_idx + 1, len(lines)):
            st = lines[k].strip()
            if not st or st.startswith("#"):
                continue
            ind = len(lines[k]) - len(lines[k].lstrip(" "))
            if ind < r_indent or (ind == r_indent and _ROUTE_ITEM_RE.match(lines[k])):
                end_idx = k
                break
        ranges.append((r_idx, end_idx))
    return sorted(ranges)
EOF_LOCATOR
}

# Single-quote a value safely for embedding into POSIX sh / Bash remote scripts.
_sh_quote() {
    local val="${1:-}"
    local esc="'\\''"
    printf "'%s'" "${val//\'/$esc}"
}

# Emit remote shell script to update Envoy MCP RBAC rules in lds.template.yaml.
_emit_envoy_mcp_rbac_script() {
    local install_dir="$1"
    local mcp_mode="$2"
    local gateway_ip="$3"
    local locator_py
    locator_py="$(_emit_envoy_mcp_locator_py)"
    local q_install_dir q_mcp_mode q_gateway_ip
    q_install_dir="$(_sh_quote "$install_dir")"
    q_mcp_mode="$(_sh_quote "$mcp_mode")"
    q_gateway_ip="$(_sh_quote "$gateway_ip")"

    cat <<EOF_SCRIPT
set -Eeuo pipefail
cd ${q_install_dir}

mcp_mode=${q_mcp_mode}
gateway_ip=${q_gateway_ip}
envoy_template="volumes/api/envoy/lds.template.yaml"

if [ -f "\$envoy_template" ]; then
    cp -p "\$envoy_template" "\${envoy_template}.bak.\$(date +%Y%m%d_%H%M%S_%3N)"
    python3 - "\$envoy_template" "\$mcp_mode" "\$gateway_ip" << "EOF_PYTHON"
import sys, re

filepath = sys.argv[1]
mode = sys.argv[2]
gw_ip = sys.argv[3]

with open(filepath, "r", encoding="utf-8") as f:
    lines = f.readlines()

def build_rbac_block(base_indent, mode, gw_ip):
    i = " " * base_indent
    if mode == "ssh-tunnel":
        return [
            f"{i}rbac:\n",
            f"{i}  rules:\n",
            f"{i}    action: ALLOW\n",
            f"{i}    policies:\n",
            f"{i}      allow_local:\n",
            f"{i}        permissions:\n",
            f"{i}          - any: true\n",
            f"{i}        principals:\n",
            f"{i}          - direct_remote_ip:\n",
            f"{i}              address_prefix: 127.0.0.1\n",
            f"{i}              prefix_len: 32\n",
            f"{i}          - direct_remote_ip:\n",
            f"{i}              address_prefix: ::1\n",
            f"{i}              prefix_len: 128\n",
            f"{i}          - direct_remote_ip:\n",
            f"{i}              address_prefix: {gw_ip}\n",
            f"{i}              prefix_len: 32\n",
        ]
    return [
        f"{i}rbac:\n",
        f"{i}  rules:\n",
        f"{i}    action: DENY\n",
        f"{i}    policies:\n",
        f"{i}      deny_all:\n",
        f"{i}        permissions:\n",
        f"{i}          - any: true\n",
        f"{i}        principals:\n",
        f"{i}          - any: true\n",
    ]

${locator_py}

rbac_key_re = re.compile(r"^(\s*)envoy\.filters\.http\.rbac:\s*(?:#.*)?$")
type_inline_re = re.compile(r"^\s*[\x27\x22]?@type[\x27\x22]?:\s*type\.googleapis\.com/envoy\.extensions\.filters\.http\.rbac\.v3\.RBACPerRoute\s*$")
type_folded_re = re.compile(r"^\s*[\x27\x22]?@type[\x27\x22]?:\s*>-\s*$")
type_value_re = re.compile(r"^\s*type\.googleapis\.com/envoy\.extensions\.filters\.http\.rbac\.v3\.RBACPerRoute\s*$")

mcp_route_ranges = find_mcp_route_ranges(lines)

# Apply replacements in reverse order so line indices stay valid
count = 0
out = list(lines)
for start_idx, end_idx in reversed(mcp_route_ranges):
    rbac_idx = None
    rbac_indent = None
    for k in range(start_idx, end_idx):
        m = rbac_key_re.match(out[k])
        if m:
            rbac_idx = k
            rbac_indent = len(m.group(1))
            break
    if rbac_idx is None:
        continue

    body_start = rbac_idx + 1
    if body_start < end_idx:
        if type_inline_re.match(out[body_start]):
            body_start += 1
        elif type_folded_re.match(out[body_start]) and body_start + 1 < end_idx and type_value_re.match(out[body_start + 1]):
            body_start += 2

    # Stop at the first non-blank, non-comment line with indent <= rbac_indent
    body_end = end_idx
    for k in range(body_start, end_idx):
        stripped = out[k].strip()
        if not stripped or stripped.startswith("#"):
            continue
        cur_indent = len(out[k]) - len(out[k].lstrip(" "))
        if cur_indent <= rbac_indent:
            body_end = k
            break

    # Preserve trailing blank lines immediately before the next sibling/route
    while body_end > body_start and out[body_end - 1].strip() == "":
        body_end -= 1

    out[body_start:body_end] = build_rbac_block(rbac_indent + 2, mode, gw_ip)
    count += 1

if count == 0:
    print(f"[ERROR] Envoy MCP RBAC block not found in {filepath}; template structure may have changed.", file=sys.stderr)
    sys.exit(1)

with open(filepath, "w", encoding="utf-8") as f:
    f.writelines(out)
EOF_PYTHON
fi
EOF_SCRIPT
}

# Emit remote shell script to inspect MCP Compose/RBAC/loopback status.
_emit_envoy_mcp_status_script() {
    local install_dir="$1"
    local mcp_port="$2"
    local loopback_ip="$3"
    local locator_py
    locator_py="$(_emit_envoy_mcp_locator_py)"
    local q_install_dir q_mcp_port q_loopback_ip
    q_install_dir="$(_sh_quote "$install_dir")"
    q_mcp_port="$(_sh_quote "$mcp_port")"
    q_loopback_ip="$(_sh_quote "$loopback_ip")"

    cat <<EOF_STATUS
cd ${q_install_dir}
mcp_port=${q_mcp_port}
loopback_ip=${q_loopback_ip}
echo -n "Compose layer: "
if grep -q "docker-compose.mcp.yml" .env 2>/dev/null; then
    echo "ACTIVE (docker-compose.mcp.yml enabled)"
else
    echo "DISABLED (standard out-of-the-box)"
fi

echo -n "Envoy RBAC policy: "
if [[ -f volumes/api/envoy/lds.template.yaml ]]; then
    python3 - volumes/api/envoy/lds.template.yaml << "PY_STATUS"
import re, sys

with open(sys.argv[1], "r", encoding="utf-8") as f:
    lines = f.readlines()

${locator_py}

policies = set()
for r_idx, e_idx in find_mcp_route_ranges(lines):
    for k in range(r_idx, e_idx):
        st = lines[k].strip()
        if not st or st.startswith("#"):
            continue
        if re.match(r"^allow_local\s*:", st):
            policies.add("allow_local")
        elif re.match(r"^deny_all\s*:", st):
            policies.add("deny_all")
if policies == {"allow_local"}:
    print("ALLOW_LOCAL (Loopback & Docker bridge only)")
elif policies == {"deny_all"}:
    print("DENY_ALL (Default blocked)")
elif "allow_local" in policies and "deny_all" in policies:
    print("MIXED (check /api/mcp and /mcp routes)")
else:
    print("CUSTOM/UNKNOWN")
PY_STATUS
else
    echo "CUSTOM/UNKNOWN"
fi

echo -n "Host loopback port \${mcp_port}: "
if ss -tulpn 2>/dev/null | grep -qE "(^|[[:space:]])\${loopback_ip//./\\.}:\${mcp_port}([[:space:]]|\$)"; then
    echo "LISTENING on \${loopback_ip}:\${mcp_port}"
else
    echo "NOT BOUND (WAN-safe)"
fi
EOF_STATUS
}
