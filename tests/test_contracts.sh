#!/usr/bin/env bash
# ==============================================================================
# tests/test_contracts.sh - Behavioral security, contract & negative tests
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# shellcheck source=lib/common.sh
source "${PROJECT_ROOT}/lib/common.sh"
# shellcheck source=lib/constants.sh
source "${PROJECT_ROOT}/lib/constants.sh"
# shellcheck source=lib/config.sh
source "${PROJECT_ROOT}/lib/config.sh"
# shellcheck source=lib/mask.sh
source "${PROJECT_ROOT}/lib/mask.sh"
# shellcheck source=lib/ssh.sh
source "${PROJECT_ROOT}/lib/ssh.sh"
# shellcheck source=lib/mcp.sh
source "${PROJECT_ROOT}/lib/mcp.sh"
# shellcheck source=lib/studio.sh
source "${PROJECT_ROOT}/lib/studio.sh"

echo "=== Running Behavioral Security & Contract Tests ==="

# 1. remote_sudo must pass TARGET_SUDO_PASS via stdin only (immune to single-quote injection)
echo -n "Test 1: remote_sudo stdin-only password & single-quote safety... "
(
    tmp_dir="$(mktemp -d /tmp/supa_contract_sudo_XXXXXX)"
    trap 'rm -rf "$tmp_dir"' EXIT
    remote_stream_in() {
        printf '%s' "$1" >"${tmp_dir}/cmd"
        cat >"${tmp_dir}/stdin"
        return 0
    }
    TARGET_USER="operator"
    TARGET_SUDO_PASS="p'a\$s\"s;rm -rf /"
    remote_sudo "id" 10
    captured_cmd="$(cat "${tmp_dir}/cmd")"
    captured_stdin="$(cat "${tmp_dir}/stdin")"
    [[ "$captured_stdin" == "$TARGET_SUDO_PASS" ]] || exit 1
    [[ "$captured_cmd" != *"$TARGET_SUDO_PASS"* ]] || exit 1
    [[ "$captured_cmd" == *"sudo -S -p ''"* ]] || exit 1
)
echo "PASS"

# 2. SSH host key mismatch must fail closed without calling auto-remediation
echo -n "Test 2: SSH host key mismatch fails closed (no auto-TOFU)... "
(
    tmp_bin="$(mktemp -d /tmp/supa_contract_ssh_XXXXXX)"
    trap 'rm -rf "$tmp_bin"' EXIT
    cat <<'EOF' >"${tmp_bin}/ssh"
#!/usr/bin/env bash
echo "@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@" >&2
echo "@    WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!     @" >&2
echo "@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@" >&2
exit 255
EOF
    cat <<'EOF' >"${tmp_bin}/scp"
#!/usr/bin/env bash
echo "Host key verification failed." >&2
exit 255
EOF
    chmod +x "${tmp_bin}/ssh" "${tmp_bin}/scp"

    remediate_called=0
    ssh_auto_remediate_known_hosts() {
        remediate_called=1
        return 0
    }
    _ensure_ssh_control_master() { return 0; }
    export PATH="${tmp_bin}:${PATH}"
    # shellcheck disable=SC2034 # Fixtures consumed by sourced lib/ssh*.sh
    {
        TARGET_HOST="192.0.2.55"
        TARGET_USER="tester"
        TARGET_AUTH_METHOD="key"
        TARGET_PORT=22222
    }

    rc=0
    remote_exec "echo hi" 5 >/dev/null 2>&1 || rc=$?
    [[ $rc -ne 0 && $remediate_called -eq 0 ]] || exit 1

    rc=0
    remote_copy "/tmp/nonexistent" "/tmp/dest" 5 >/dev/null 2>&1 || rc=$?
    [[ $rc -ne 0 && $remediate_called -eq 0 ]] || exit 1
)
echo "PASS"

# 3. Askpass helper stores zero plaintext passwords on disk and uses grep -qF
echo -n "Test 3: _build_askpass_helper zero plaintext on disk & fixed-string grep... "
(
    TARGET_PASS="SUPA_SUPER_SECRET_SENTINEL_123"
    # shellcheck disable=SC2034 # Fixture consumed by _build_askpass_helper
    TARGET_JUMP_PASS="SUPA_JUMP_SECRET_SENTINEL_456"
    TARGET_HOST="192.0.2.10"
    helper="$(_build_askpass_helper)"
    trap '_cleanup_askpass_helper "$helper"' EXIT
    mode="$(stat -c '%a' "$helper")"
    [[ "$mode" == "700" ]] || exit 1
    ! grep -q "SUPA_SUPER_SECRET_SENTINEL_123" "$helper" || exit 1
    ! grep -q "SUPA_JUMP_SECRET_SENTINEL_456" "$helper" || exit 1
    grep -q "grep -qF" "$helper" || exit 1
    out="$(SUPA_ASKPASS_TARGET_HOST="192.0.2.10" SUPA_ASKPASS_TARGET_PASS="$TARGET_PASS" "$helper" "user@192.0.2.10's password:")"
    [[ "$out" == "$TARGET_PASS" ]] || exit 1
)
echo "PASS"

# 4. Strict IPv4 validation rejects out-of-range octets
echo -n "Test 4: _is_valid_ipv4 rejects out-of-range and leading-zero octets... "
(
    _is_valid_ipv4 "0.0.0.0"
    _is_valid_ipv4 "172.18.0.1"
    _is_valid_ipv4 "192.0.2.255"
    if _is_valid_ipv4 "999.0.0.1"; then exit 1; fi
    if _is_valid_ipv4 "256.1.1.1"; then exit 1; fi
    if _is_valid_ipv4 "1.2.3.300"; then exit 1; fi
    if _is_valid_ipv4 "01.2.3.4"; then exit 1; fi
    if _is_valid_ipv4 "1.2.3"; then exit 1; fi
    if _is_valid_ipv4 "invalidIP"; then exit 1; fi
)
echo "PASS"

# 5. configure_target_mcp backs up lds.template.yaml and fails loudly on bad template
echo -n "Test 5: configure_target_mcp backup & fail-closed on missing RBAC block... "
(
    tmp_dir="$(mktemp -d /tmp/supa_contract_mcp_XXXXXX)"
    trap 'rm -rf "$tmp_dir"' EXIT
    mkdir -p "${tmp_dir}/volumes/api/envoy"
    printf 'unrelated: yaml\n' >"${tmp_dir}/volumes/api/envoy/lds.template.yaml"
    remote_exec() {
        env -u BASH_ENV -u BASH_XTRACEFD -u KCOV_BASH_XTRACEFD PS4='+ ' bash -c "$1"
    }
    INSTALL_DIR="$tmp_dir"
    TARGET_HOST="127.0.0.1"
    TARGET_MCP_MODE="disabled"
    rc=0
    configure_target_mcp >/dev/null 2>&1 || rc=$?
    [[ $rc -ne 0 ]] || exit 1
    compgen -G "${tmp_dir}/volumes/api/envoy/lds.template.yaml.bak.*" >/dev/null || exit 1
)
echo "PASS"

# 5b. configure_target_mcp preserves named next route, single-line @type, and /mcp-admin
echo -n "Test 5b: configure_target_mcp preserves - name: route, inline @type, and /mcp-admin... "
(
    tmp_dir="$(mktemp -d /tmp/supa_contract_mcp_edge_XXXXXX)"
    trap 'rm -rf "$tmp_dir"' EXIT
    mkdir -p "${tmp_dir}/volumes/api/envoy"
    cat <<'EOF' >"${tmp_dir}/volumes/api/envoy/lds.template.yaml"
virtual_hosts:
                  - name: supabase_host
                    routes:
                      - match:
                          prefix: /auth/v1/verify
                        route:
                          cluster: auth
                        typed_per_filter_config:
                          envoy.filters.http.rbac:
                            '@type': type.googleapis.com/envoy.extensions.filters.http.rbac.v3.RBACPerRoute
                            rbac:
                              rules:
                                action: ALLOW
                                policies:
                                  allow_all:
                                    permissions:
                                      - any: true
                                    principals:
                                      - any: true
                      - match:
                          prefix: /mcp-admin
                        route:
                          cluster: studio
                        typed_per_filter_config:
                          envoy.filters.http.rbac:
                            '@type': type.googleapis.com/envoy.extensions.filters.http.rbac.v3.RBACPerRoute
                            rbac:
                              rules:
                                action: DENY
                                policies:
                                  admin_sentinel:
                                    permissions:
                                      - any: true
                                    principals:
                                      - any: true
                      - match:
                          prefix: /api/mcp
                        route:
                          cluster: studio
                        typed_per_filter_config:
                          envoy.filters.http.rbac:
                            '@type': type.googleapis.com/envoy.extensions.filters.http.rbac.v3.RBACPerRoute
                            rbac:
                              rules:
                                action: DENY
                                policies:
                                  deny_all:
                                    permissions:
                                      - any: true
                                    principals:
                                      - any: true
                      - match:
                          prefix: /mcp
                        route:
                          cluster: studio
                        typed_per_filter_config:
                          envoy.filters.http.rbac:
                            '@type': >-
                              type.googleapis.com/envoy.extensions.filters.http.rbac.v3.RBACPerRoute
                            rbac:
                              rules:
                                action: DENY
                                policies:
                                  deny_all:
                                    permissions:
                                      - any: true
                                    principals:
                                      - any: true
                      - name: catchall
                        match:
                          prefix: /
                        route:
                          cluster: studio
EOF
    remote_exec() {
        env -u BASH_ENV -u BASH_XTRACEFD -u KCOV_BASH_XTRACEFD PS4='+ ' bash -c "$1"
    }
    resolve_docker_bridge_gateway() { echo "172.18.0.1"; }
    configure_mcp_db_role() { return 0; }
    INSTALL_DIR="$tmp_dir"
    TARGET_HOST="127.0.0.1"
    # shellcheck disable=SC2034 # Fixture consumed by configure_target_mcp
    TARGET_MCP_MODE="ssh-tunnel"
    configure_target_mcp >/dev/null 2>&1
    python3 - "${tmp_dir}/volumes/api/envoy/lds.template.yaml" <<'EOF_PY'
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
routes = doc["virtual_hosts"][0]["routes"]
assert len(routes) == 5, f"Expected 5 routes, got {len(routes)}"
assert routes[0]["match"]["prefix"] == "/auth/v1/verify"
assert "allow_all" in routes[0]["typed_per_filter_config"]["envoy.filters.http.rbac"]["rbac"]["rules"]["policies"]
assert routes[1]["match"]["prefix"] == "/mcp-admin"
assert "admin_sentinel" in routes[1]["typed_per_filter_config"]["envoy.filters.http.rbac"]["rbac"]["rules"]["policies"]
assert routes[2]["typed_per_filter_config"]["envoy.filters.http.rbac"]["@type"].endswith("RBACPerRoute")
assert routes[2]["typed_per_filter_config"]["envoy.filters.http.rbac"]["rbac"]["rules"]["action"] == "ALLOW"
assert routes[3]["typed_per_filter_config"]["envoy.filters.http.rbac"]["@type"].endswith("RBACPerRoute")
assert routes[3]["typed_per_filter_config"]["envoy.filters.http.rbac"]["rbac"]["rules"]["action"] == "ALLOW"
assert routes[4].get("name") == "catchall"
EOF_PY
)
echo "PASS"

# 5c. configure_target_mcp preserves sibling filter after rbac & nested - name: inside rbac
echo -n "Test 5c: configure_target_mcp preserves sibling filter & nested - name:... "
(
    tmp_dir="$(mktemp -d /tmp/supa_contract_mcp_sib_XXXXXX)"
    trap 'rm -rf "$tmp_dir"' EXIT
    mkdir -p "${tmp_dir}/volumes/api/envoy"
    cat <<'EOF' >"${tmp_dir}/volumes/api/envoy/lds.template.yaml"
routes:
                      - match:
                          prefix: /mcp
                        route:
                          cluster: studio
                        typed_per_filter_config:
                          envoy.filters.http.rbac:
                            '@type': type.googleapis.com/envoy.extensions.filters.http.rbac.v3.RBACPerRoute
                            rbac:
                              rules:
                                action: DENY
                                policies:
                                  deny_all:
                                    permissions:
                                      - name: nested-item
                                    principals:
                                      - any: true
                          envoy.filters.http.cors:
                            '@type': type.googleapis.com/envoy.config.route.v3.FilterConfig
                            disabled: true
                      - name: catchall
                        match:
                          prefix: /
                        route:
                          cluster: studio
EOF
    remote_exec() {
        env -u BASH_ENV -u BASH_XTRACEFD -u KCOV_BASH_XTRACEFD PS4='+ ' bash -c "$1"
    }
    resolve_docker_bridge_gateway() { echo "172.18.0.1"; }
    configure_mcp_db_role() { return 0; }
    INSTALL_DIR="$tmp_dir"
    TARGET_HOST="127.0.0.1"
    # shellcheck disable=SC2034 # Fixture consumed by configure_target_mcp
    TARGET_MCP_MODE="ssh-tunnel"
    configure_target_mcp >/dev/null 2>&1
    python3 - "${tmp_dir}/volumes/api/envoy/lds.template.yaml" <<'EOF_PY'
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
routes = doc["routes"]
assert len(routes) == 2, f"Expected 2 routes, got {len(routes)}"
tpc = routes[0]["typed_per_filter_config"]
assert "envoy.filters.http.cors" in tpc, "Sibling cors filter was swallowed!"
assert tpc["envoy.filters.http.cors"]["disabled"] is True
assert tpc["envoy.filters.http.rbac"]["rbac"]["rules"]["action"] == "ALLOW"
assert "nested-item" not in str(tpc["envoy.filters.http.rbac"]), "Stale nested item left behind!"
EOF_PY
)
echo "PASS"

# 5d. cmd_mcp_status ignores commented allow_local and unrelated deny_all routes
echo -n "Test 5d: cmd_mcp_status ignores commented allow_local & unrelated deny_all... "
(
    tmp_dir="$(mktemp -d /tmp/supa_contract_mcp_stat_XXXXXX)"
    trap 'rm -rf "$tmp_dir"' EXIT
    mkdir -p "${tmp_dir}/volumes/api/envoy"
    cat <<'EOF' >"${tmp_dir}/volumes/api/envoy/lds.template.yaml"
routes:
                      - name: other-blocked
                        match:
                          prefix: /realtime/v1/api/openapi
                        typed_per_filter_config:
                          envoy.filters.http.rbac:
                            rbac:
                              rules:
                                action: DENY
                                policies:
                                  deny_all:
                                    permissions:
                                      - any: true
                                    principals:
                                      - any: true
                      - match:
                          prefix: /api/mcp
                        typed_per_filter_config:
                          envoy.filters.http.rbac:
                            rbac:
                              rules:
                                action: DENY
                                policies:
                                  deny_all:
                                    permissions:
                                      - any: true
                                    principals:
                                      - any: true
                      - match:
                          prefix: /mcp
                        typed_per_filter_config:
                          envoy.filters.http.rbac:
                            rbac:
                              rules:
                                action: DENY
                                policies:
                                  deny_all:
                                    permissions:
                                      - any: true
                                    principals:
                                      - any: true
                            #      allow_local:
EOF
    resolve_env() { TARGET_HOST="127.0.0.1"; }
    remote_exec() {
        env -u BASH_ENV -u BASH_XTRACEFD -u KCOV_BASH_XTRACEFD PS4='+ ' bash -c "$1"
    }
    INSTALL_DIR="$tmp_dir"
    out="$(cmd_mcp_status dev)"
    grep -q "DENY_ALL" <<<"$out" || {
        echo "Got: $out" >&2
        exit 1
    }
    if grep -q "ALLOW_LOCAL" <<<"$out"; then
        echo "False positive ALLOW_LOCAL: $out" >&2
        exit 1
    fi
    # Verify ss regex rejects suffix/IPv4-mapped substring matches and matches exact loopback endpoint
    status_src="$(_emit_envoy_mcp_status_script "/opt/supa's dir/\$(id)" "8000" "127.0.0.1")"
    grep -qF "cd '/opt/supa'\\''s dir/\$(id)'" <<<"$status_src" || {
        echo "Unsafe quoting in _emit_envoy_mcp_status_script" >&2
        exit 1
    }
    grep -qF '(^|[[:space:]])' <<<"$status_src" || {
        echo "Missing left anchor on ss loopback regex" >&2
        exit 1
    }
    fake_bin="$(mktemp -d /tmp/supa_contract_ss_XXXXXX)"
    cat <<'EOF_SS' >"${fake_bin}/ss"
#!/usr/bin/env bash
printf 'LISTEN 0 4096 ::ffff:127.0.0.1:8000 0.0.0.0:*\n'
EOF_SS
    chmod +x "${fake_bin}/ss"
    out_mapped="$(PATH="${fake_bin}:${PATH}" cmd_mcp_status dev)"
    rm -rf "$fake_bin"
    grep -q "NOT BOUND" <<<"$out_mapped" || {
        echo "False positive on mapped loopback address: $out_mapped" >&2
        exit 1
    }
)
echo "PASS"

# 6. configure_mcp_db_role uses dedicated password & psql \getenv on stdin (no || true)
echo -n "Test 6: configure_mcp_db_role dedicated password & parameterized stdin... "
(
    captured=""
    remote_exec() {
        captured="$1"
        return 0
    }
    INSTALL_DIR="/opt/supabase-project"
    configure_mcp_db_role "ssh-tunnel"
    [[ "$captured" == *"MCP_READ_ONLY_PASSWORD"* ]] || exit 1
    [[ "$captured" == *'\getenv ro_pass MCP_RO_PASS'* ]] || exit 1
    [[ "$captured" != *"|| true"* ]] || exit 1
    [[ "$captured" != *"WITH PASSWORD '\$pg_pass'"* ]] || exit 1
)
echo "PASS"

# 7. cmd_mcp_config emits single valid JSON document
echo -n "Test 7: cmd_mcp_config emits single valid JSON document... "
(
    resolve_env() { TARGET_HOST="127.0.0.1"; }
    cfg="$(cmd_mcp_config dev)"
    python3 -c 'import json, sys; d = json.loads(sys.stdin.read()); assert "mcpServers" in d' <<<"$cfg"
)
echo "PASS"

# 8. mask_secrets_filter covers ENV, export, JSON, YAML, Bearer, DSN, PEM
echo -n "Test 8: mask_secrets_filter comprehensive redaction... "
(
    jwt_hdr="eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9"
    jwt_key_name="JWT_""SECRET"
    api_key_val="sk-test-value-9999999"
    bearer_hdr="Bearer"" ${jwt_hdr}"
    pem_begin="-----BEGIN ""PRIVATE KEY-----"
    pem_end="-----END ""PRIVATE KEY-----"
    masked="$(
        printf '%s\n' \
            "  export ${jwt_key_name}=supersecretvalue123456" \
            "\"api_key\": \"${api_key_val}\"" \
            "password: yamlsecretvalue" \
            "Authorization: ${bearer_hdr}.test" \
            "\"Authorization\": \"${bearer_hdr}.jsonleak\"" \
            "'Authorization': '${bearer_hdr}.singleqleak'" \
            "DATABASE_URL=postgres://admin:dsnsecretpass@db.example:5432/postgres" \
            "${pem_begin}" \
            "MIIEvgIBADANBgkqhkiG9w0BAQEFAASCBK" \
            "${pem_end}" | mask_secrets_filter
    )"
    for leak in supersecretvalue123456 sk-test-value-9999999 yamlsecretvalue eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9 jsonleak singleqleak dsnsecretpass MIIEvgIBADANBgkqhkiG9w0BAQEFAASCBK; do
        ! grep -q "$leak" <<<"$masked" || {
            echo "LEAKED: $leak" >&2
            exit 1
        }
    done
)
echo "PASS"

# 9. studio.sh preserves '|' character inside DASHBOARD_PASSWORD
echo -n "Test 9: studio.sh preserves '|' in DASHBOARD_PASSWORD... "
(
    # shellcheck disable=SC2034 # Fixtures consumed by show_studio_credentials
    {
        TARGET_ENV="dev"
        TARGET_HOST="192.0.2.10"
        TARGET_DOMAIN="dev.example"
        INSTALL_DIR="/opt/supabase-project"
    }
    remote_exec() {
        printf 'admin\npass|with|pipes\n'
    }
    out="$(show_studio_credentials)"
    grep -qF 'pass|with|pipes' <<<"$out"
)
echo "PASS"

# 10. config.sh fails closed on missing config and insecure permissions
echo -n "Test 10: config.sh rejects missing file and world-readable mode... "
(
    tmp_dir="$(mktemp -d /tmp/supa_contract_cfg_XXXXXX)"
    trap 'rm -rf "$tmp_dir"' EXIT
    rc=0
    (load_config "${tmp_dir}/missing.conf") >/dev/null 2>&1 || rc=$?
    [[ $rc -ne 0 ]] || exit 1
    touch "${tmp_dir}/live.conf"
    chmod 0644 "${tmp_dir}/live.conf"
    rc=0
    (load_config "${tmp_dir}/live.conf") >/dev/null 2>&1 || rc=$?
    [[ $rc -ne 0 ]] || exit 1
    chmod 0600 "${tmp_dir}/live.conf"
    (load_config "${tmp_dir}/live.conf") >/dev/null 2>&1
)
echo "PASS"

# 11. Security invariants in static configs & constants
echo -n "Test 11: TLS, constants, perimeter, overlay & workflow invariants... "
if grep -qE 'curl[^|]*[[:space:]]-k([[:space:]]|$)' "${PROJECT_ROOT}/lib/verify.sh"; then exit 1; fi
if grep -qE 'curl[^|]*[[:space:]]-k([[:space:]]|$)' "${PROJECT_ROOT}/lib/preflight.sh"; then exit 1; fi
[[ -z "$DEFAULT_DOCKER_REGISTRY_MIRROR" ]]
[[ "$DEFAULT_REALTIME_PORT" != "$DEFAULT_ANALYTICS_PORT" ]]
[[ "$DEFAULT_CONNECT_TIMEOUT_SEC" -lt "$DEFAULT_PREFLIGHT_TIMEOUT_SEC" ]]
[[ "$DEFAULT_CONNECT_TIMEOUT_SEC" -eq 5 && "$DEFAULT_SERVER_ALIVE_INTERVAL_SEC" -eq 3 && "$DEFAULT_SERVER_ALIVE_COUNT_MAX" -eq 2 ]]
if grep -qE 'iptables -F DOCKER-USER' "${PROJECT_ROOT}/lib/docker_perimeter.sh"; then exit 1; fi
grep -q 'SUPABASE-PERIMETER' "${PROJECT_ROOT}/lib/docker_perimeter.sh"
grep -q 'ip6tables' "${PROJECT_ROOT}/lib/docker_perimeter.sh"
if grep -q 'apr1' "${PROJECT_ROOT}/overlays/docker-compose.custom.yml"; then exit 1; fi
if grep -qF 'Bearer ${ANON_KEY}' "${PROJECT_ROOT}/overlays/docker-compose.custom.yml"; then exit 1; fi
if grep -qE 'ALLOW_PROTECTED_BRANCH_(COMMIT|PUSH)=1|DOCS_INTERNAL=1' "${PROJECT_ROOT}/.agents/scripts/dev-workflow.sh"; then exit 1; fi
echo "PASS"

# 12. Declarative governance dry-run validates strict Rulesets & Release Environment
echo -n "Test 12: configure-branch-protection.sh --dry-run strict rulesets payload... "
(
    bp_out="$(bash "${PROJECT_ROOT}/.agents/scripts/configure-branch-protection.sh" --repo owner/repo --dry-run)"
    grep -q '"sha_pinning_required":true' <<<"$bp_out"
    grep -q '"allowed_actions":"selected"' <<<"$bp_out"
    grep -q '"approval_policy":"all_external_contributors"' <<<"$bp_out"
    grep -q 'immutable-releases' <<<"$bp_out"
    grep -q 'private-vulnerability-reporting' <<<"$bp_out"
    grep -q '"name": "protect-develop"' <<<"$bp_out"
    grep -q '"name": "protect-stage"' <<<"$bp_out"
    grep -q '"name": "protect-main"' <<<"$bp_out"
    grep -q '"name": "protect-release-tags"' <<<"$bp_out"
    grep -q '"required_signatures"' <<<"$bp_out"
    grep -q '"integration_id": 15368' <<<"$bp_out"
    grep -q '"allowed_merge_methods": \["squash"\]' <<<"$bp_out"
    grep -q '"allowed_merge_methods": \["merge"\]' <<<"$bp_out"
    grep -q '"Security Scan (Trivy)"' <<<"$bp_out"
    grep -q '"Tri-Branch Promotion Gatekeeper"' <<<"$bp_out"
    grep -q '"CodeQL Analyze"' <<<"$bp_out"
    grep -q '"Dependency Review"' <<<"$bp_out"
    grep -q '"wait_timer": 15' <<<"$bp_out"
)
echo "PASS"

# 13. MCP config committed default has no active database/debugging/development
echo -n "Test 13: .agents/mcp_config.json disables dangerous features by default... "
python3 - "${PROJECT_ROOT}/.agents/mcp_config.json" <<'EOF_PY'
import json, sys
cfg = json.load(open(sys.argv[1], encoding="utf-8"))
servers = cfg.get("mcpServers", {})
assert servers == {}, f"Expected empty mcpServers by default, got {servers!r}"
EOF_PY
echo "PASS"

# 14. CLI docs parity: every command in bin/supabase-stack appears in lib/cli.sh
echo -n "Test 14: bin/supabase-stack commands match lib/cli.sh help... "
(
    help_txt="$(bash "${PROJECT_ROOT}/bin/supabase-stack" --help)"
    for cmd in setup start stop restart recreate status logs pull update reset \
        generate-keys add-new-auth-keys rotate-new-api-keys upgrade-pg17 db-passwd reassign-owner \
        config compose-config secrets inspect printenv studio-credentials \
        check-urls update-supabase-master check-connection clean-known-hosts refresh-known-hosts \
        docker-perimeter check-perimeter verify reboot remove-superuser hosts export-dev-ca \
        mcp-tunnel mcp-config mcp-status backup-certs restore-certs cert-status \
        cache-images load-images update-images image-status; do
        grep -qF "$cmd" <<<"$help_txt" || {
            echo "Missing in --help: $cmd" >&2
            exit 1
        }
    done
)
echo "PASS"

echo "All behavioral security & contract tests passed successfully!"
