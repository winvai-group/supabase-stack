#!/usr/bin/env bash
# ==============================================================================
# tests/test_security_remediations.sh - Security & functional remediation tests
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
# shellcheck source=lib/ssh.sh
source "${PROJECT_ROOT}/lib/ssh.sh"
# shellcheck source=lib/mask.sh
source "${PROJECT_ROOT}/lib/mask.sh"
# shellcheck source=lib/ssl.sh
source "${PROJECT_ROOT}/lib/ssl.sh"
# shellcheck source=lib/templates.sh
source "${PROJECT_ROOT}/lib/templates.sh"
# shellcheck source=lib/upstream.sh
source "${PROJECT_ROOT}/lib/upstream.sh"
# shellcheck source=lib/mcp_tunnel.sh
source "${PROJECT_ROOT}/lib/mcp_tunnel.sh"
# shellcheck source=lib/deploy.sh
source "${PROJECT_ROOT}/lib/deploy.sh"
# shellcheck source=lib/verify.sh
source "${PROJECT_ROOT}/lib/verify.sh"

echo "=== Running Security & Functional Remediation Tests ==="

load_config "${PROJECT_ROOT}/config/supabase-stack.conf.example"
resolve_env "dev"

# Use a minimal temporary vendor stub when gitignored supabase-master/ is absent (e.g. CI)
_real_vendor_dir="$(resolve_local_vendor_dir)"
if [[ ! -d "$_real_vendor_dir" ]]; then
    _stub_vendor_dir="$(mktemp -d /tmp/supa_remed_vendor_XXXXXX)"
    trap 'rm -rf "$_stub_vendor_dir"' EXIT
    touch "${_stub_vendor_dir}/docker-compose.yml" "${_stub_vendor_dir}/docker-compose.logs.yml" "${_stub_vendor_dir}/docker-compose.nginx.yml"
    export STACK_VENDOR_DIR="$_stub_vendor_dir"
    # shellcheck disable=SC2034 # Consumed by sourced lib/deploy.sh
    LOCAL_DOCKER_DIR="$_stub_vendor_dir"
fi

# 1. Test .env 0600 enforcement, .env.old cleanup & special-character safety
echo -n "Test 1: configure_target_env .env 0600, backup 0600, cleanup & special chars... "
(
    tmp_dir=$(mktemp -d /tmp/supa_remed_env_XXXXXX)
    trap 'rm -rf "$tmp_dir"' EXIT
    mkdir -p "${tmp_dir}/utils"
    cat <<'EOF' >"${tmp_dir}/.env.example"
POSTGRES_PASSWORD=your-super-secret
SMTP_PASS=pass
SMTP_SENDER_NAME=Sender
S3_PROTOCOL_ACCESS_KEY_ID=init_id
S3_PROTOCOL_ACCESS_KEY_SECRET=init_secret
EOF
    chmod 0644 "${tmp_dir}/.env.example"

    cat <<'EOF' >"${tmp_dir}/utils/generate-keys.sh"
#!/bin/sh
pg_key="POSTGRES_""PASSWORD"
pg_val="gen_pg_""pass_123"
sed -i.old -e "s|^${pg_key}=.*$|${pg_key}=${pg_val}|" .env
EOF
    cat <<'EOF' >"${tmp_dir}/utils/add-new-auth-keys.sh"
#!/bin/sh
cp docker-compose.yml docker-compose.yml.old 2>/dev/null || touch docker-compose.yml.old
echo "SUPABASE_SECRET_KEY=sb_secret_mock_123" >> .env
EOF
    touch "${tmp_dir}/docker-compose.yml"
    chmod +x "${tmp_dir}/utils/generate-keys.sh" "${tmp_dir}/utils/add-new-auth-keys.sh"

    remote_exec() {
        env -u BASH_ENV -u BASH_XTRACEFD -u KCOV_BASH_XTRACEFD PS4='+ ' bash -c "$1"
    }
    remote_sudo() { return 0; }
    remote_copy() { return 0; }
    configure_target_mcp() { return 0; }
    deploy_email_templates() { return 0; }
    deploy_ssl_to_target() { return 0; }

    # shellcheck disable=SC2034 # Fixture consumed by configure_target_env
    INSTALL_DIR="$tmp_dir"
    # shellcheck disable=SC2034 # Fixtures consumed by configure_target_env
    {
        TARGET_SMTP_PASS='p@ss|word&123'\''"\$'
        TARGET_SMTP_SENDER_NAME='Stack | Dev & Co '\''1'\'''
    }
    ENABLE_CUSTOM_EMAIL="true"
    # shellcheck disable=SC2034 # Fixture consumed by configure_target_env
    ENABLE_S3_PROTOCOL="true"

    configure_target_env >/dev/null 2>&1

    mode=$(stat -c '%a' "${tmp_dir}/.env")
    [[ "$mode" == "600" ]] || exit 1
    [[ ! -e "${tmp_dir}/.env.old" && ! -e "${tmp_dir}/docker-compose.yml.old" ]] || exit 1
    grep -Fxq "SMTP_PASS=p@ss|word&123'\"\\\$" "${tmp_dir}/.env" || exit 1
    grep -Fxq "SMTP_SENDER_NAME=Stack | Dev & Co '1'" "${tmp_dir}/.env" || exit 1

    # Re-run on existing .env (force 0644 before re-run to verify re-enforcement & backup 0600)
    chmod 0644 "${tmp_dir}/.env"
    configure_target_env >/dev/null 2>&1
    mode2=$(stat -c '%a' "${tmp_dir}/.env")
    [[ "$mode2" == "600" ]] || exit 1
    bak_count=0
    for bak in "${tmp_dir}"/.env.bak.*; do
        [[ -e "$bak" ]] || continue
        bak_count=$((bak_count + 1))
        [[ "$(stat -c '%a' "$bak")" == "600" ]] || exit 1
    done
    [[ "$bak_count" -ge 1 ]] || exit 1
)
echo "PASS"

# 2. Test lib/templates.sh idempotent updates & disable_email_templates
echo -n "Test 2: lib/templates.sh idempotent updates, disable & 0600 enforcement... "
(
    tmp_dir=$(mktemp -d /tmp/supa_remed_tpl_XXXXXX)
    trap 'rm -rf "$tmp_dir"' EXIT
    printf "GOTRUE_MAILER_TEMPLATES_CONFIRMATION=old\n" >"${tmp_dir}/.env"
    chmod 0644 "${tmp_dir}/.env"
    touch "${tmp_dir}/.env.old"

    remote_sudo() { return 0; }
    remote_copy() { return 0; }
    remote_exec() { env -u BASH_ENV -u BASH_XTRACEFD -u KCOV_BASH_XTRACEFD PS4='+ ' bash -c "$1"; }

    # shellcheck disable=SC2034 # Fixture consumed by deploy_email_templates/disable_email_templates
    INSTALL_DIR="$tmp_dir"
    deploy_email_templates >/dev/null 2>&1
    deploy_email_templates >/dev/null 2>&1

    [[ "$(stat -c '%a' "${tmp_dir}/.env")" == "600" ]] || exit 1
    [[ ! -e "${tmp_dir}/.env.old" ]] || exit 1
    [[ "$(grep -c '^GOTRUE_MAILER_TEMPLATES_CONFIRMATION=' "${tmp_dir}/.env")" -eq 1 ]] || exit 1
    grep -q '^GOTRUE_MAILER_SUBJECTS_INVITE=You have been invited$' "${tmp_dir}/.env" || exit 1

    disable_email_templates >/dev/null 2>&1
    [[ "$(stat -c '%a' "${tmp_dir}/.env")" == "600" ]] || exit 1
    grep -Fxq 'GOTRUE_MAILER_TEMPLATES_CONFIRMATION=' "${tmp_dir}/.env" || exit 1
    grep -Fxq 'GOTRUE_MAILER_SUBJECTS_INVITE=' "${tmp_dir}/.env" || exit 1
)
echo "PASS"

# 3. Test lib/ssl.sh 0600 permissions on local keys and remote volume sync
echo -n "Test 3: lib/ssl.sh enforces 0600 on privkey.pem and local-ca.key... "
(
    tmp_ssl=$(mktemp -d /tmp/supa_remed_ssl_XXXXXX)
    trap 'rm -rf "$tmp_ssl"' EXIT
    generate_dev_ssl "$tmp_ssl" >/dev/null 2>&1
    [[ "$(stat -c '%a' "${tmp_ssl}/local-ca.key")" == "600" ]] || exit 1
    [[ "$(stat -c '%a' "${tmp_ssl}/privkey.pem")" == "600" ]] || exit 1

    captured_cmds=$(mktemp /tmp/supa_remed_ssl_cmds_XXXXXX)
    trap 'rm -rf "$tmp_ssl" "$captured_cmds"' EXIT
    remote_sudo() {
        printf '%s\n' "$1" >>"$captured_cmds"
        return 0
    }
    remote_copy() { return 0; }
    # shellcheck disable=SC2034 # Fixtures consumed by deploy_ssl_to_target
    {
        TARGET_SSL_MODE="self-signed"
        TARGET_DOMAIN="dev.supabase.local"
    }
    INSTALL_DIR="/opt/supabase-project"
    deploy_ssl_to_target >/dev/null 2>&1
    grep -q "chmod '0600' '/opt/supabase-project/volumes/proxy/nginx/certs/live/dev.supabase.local/privkey.pem'" "$captured_cmds" || exit 1
    grep -q "chmod '0600' \"\$vol_path/live/dev.supabase.local/privkey.pem\"" "$captured_cmds" || exit 1
)
echo "PASS"

# 4. Test lib/mask.sh pipefail propagation
echo -n "Test 4: lib/mask.sh remote_exec_masked propagates non-zero exit codes... "
(
    remote_exec() {
        env -u BASH_ENV -u BASH_XTRACEFD -u KCOV_BASH_XTRACEFD PS4='+ ' bash -c "$1"
    }
    set +e
    out=$(remote_exec_masked "echo 'JWT_SECRET=raw_secret_value'; exit 42" 10 "false")
    rc=$?
    set -e
    [[ "$rc" -eq 42 ]] || exit 1
    ! grep -q "raw_secret_value" <<<"$out" || exit 1
    grep -q 'JWT_SECRET=\*\*\*\*\*\*\*\*\*\*\*\*\*\*\*\* \[MASKED\]' <<<"$out" || exit 1
)
echo "PASS"

# 5. Test lib/upstream.sh cleanup & 0600 enforcement
echo -n "Test 5: lib/upstream.sh cleans .old artifacts & enforces 0600 .env... "
(
    tmp_dir=$(mktemp -d /tmp/supa_remed_up_XXXXXX)
    trap 'rm -rf "$tmp_dir"' EXIT
    # shellcheck disable=SC2034 # Fixture consumed by upstream_* helpers
    INSTALL_DIR="$tmp_dir"
    remote_exec() { env -u BASH_ENV -u BASH_XTRACEFD -u KCOV_BASH_XTRACEFD PS4='+ ' bash -c "$1"; }
    remote_exec_masked() { return 0; }

    for fn in "upstream_generate_keys" "upstream_add_auth_keys" "upstream_rotate_api_keys" "upstream_db_passwd" "upstream_reset"; do
        echo "KEY=val" >"${tmp_dir}/.env"
        chmod 0644 "${tmp_dir}/.env"
        touch "${tmp_dir}/.env.old" "${tmp_dir}/docker-compose.yml.old"
        # Mock remote command no-op for db_passwd/reset while keeping cleanup running
        if [[ "$fn" == "upstream_db_passwd" || "$fn" == "upstream_reset" ]]; then
            remote_exec() {
                if [[ "$1" == *"sh utils/db-passwd.sh"* || "$1" == *"sh reset.sh"* ]]; then
                    return 0
                fi
                env -u BASH_ENV -u BASH_XTRACEFD -u KCOV_BASH_XTRACEFD PS4='+ ' bash -c "$1"
            }
        fi
        "$fn" >/dev/null 2>&1
        [[ "$(stat -c '%a' "${tmp_dir}/.env")" == "600" ]] || exit 1
        [[ ! -e "${tmp_dir}/.env.old" && ! -e "${tmp_dir}/docker-compose.yml.old" ]] || exit 1
    done
)
echo "PASS"

# 6. Test overlays/docker-compose.custom.yml vars
echo -n "Test 6: overlays/docker-compose.custom.yml defines 10 mailer vars & 5 JWKS vars... "
(
    overlay="${PROJECT_ROOT}/overlays/docker-compose.custom.yml"
    for key in \
        GOTRUE_MAILER_TEMPLATES_CONFIRMATION GOTRUE_MAILER_TEMPLATES_RECOVERY \
        GOTRUE_MAILER_TEMPLATES_MAGIC_LINK GOTRUE_MAILER_TEMPLATES_INVITE GOTRUE_MAILER_TEMPLATES_EMAIL_CHANGE \
        GOTRUE_MAILER_SUBJECTS_CONFIRMATION GOTRUE_MAILER_SUBJECTS_RECOVERY \
        GOTRUE_MAILER_SUBJECTS_MAGIC_LINK GOTRUE_MAILER_SUBJECTS_INVITE GOTRUE_MAILER_SUBJECTS_EMAIL_CHANGE \
        GOTRUE_JWT_KEYS PGRST_JWT_SECRET API_JWT_JWKS JWT_JWKS SUPABASE_JWKS; do
        grep -q "${key}:" "$overlay" || exit 1
    done
)
echo "PASS"

# 7. Test COMPOSE_OVERRIDES, ENABLE_CUSTOM_EMAIL=false, ENABLE_S3_PROTOCOL=false & CERTBOT_EMAIL validation
echo -n "Test 7: Config toggles (COMPOSE_OVERRIDES, S3, custom email, CERTBOT_EMAIL)... "
(
    v_dir=$(resolve_local_vendor_dir)
    if [[ -d "$v_dir" ]]; then
        cf_default=$(build_compose_file_list "$v_dir" "logs:nginx" "disabled")
        [[ "$cf_default" == "docker-compose.yml:docker-compose.logs.yml:docker-compose.nginx.yml:docker-compose.custom.yml" ]] || exit 1
        cf_mcp=$(build_compose_file_list "$v_dir" "nginx" "ssh-tunnel")
        [[ "$cf_mcp" == "docker-compose.yml:docker-compose.nginx.yml:docker-compose.custom.yml:docker-compose.mcp.yml" ]] || exit 1
        cf_empty=$(build_compose_file_list "$v_dir" "" "disabled")
        [[ "$cf_empty" == "docker-compose.yml:docker-compose.custom.yml" ]] || exit 1
        if (build_compose_file_list "$v_dir" "does-not-exist" "disabled" 2>/dev/null); then
            exit 1
        fi
    fi

    # CERTBOT_EMAIL validation
    for bad_email in "" "notanemail" "admin@example.com" "ops@example.org" "admin@dev.local" "root@localhost"; do
        if (validate_certbot_email "letsencrypt" "$bad_email" 2>/dev/null); then
            exit 1
        fi
    done
    validate_certbot_email "letsencrypt" "ops@realcompany.io"
    validate_certbot_email "self-signed" "admin@dev.local"

    # ENABLE_CUSTOM_EMAIL=false and ENABLE_S3_PROTOCOL=false
    tmp_dir=$(mktemp -d /tmp/supa_remed_toggles_XXXXXX)
    trap 'rm -rf "$tmp_dir"' EXIT
    mkdir -p "${tmp_dir}/utils"
    printf "POSTGRES_PASSWORD=your-super-secret\nS3_PROTOCOL_ACCESS_KEY_ID=old\nS3_PROTOCOL_ACCESS_KEY_SECRET=old\n" >"${tmp_dir}/.env.example"
    cat <<'EOF' >"${tmp_dir}/utils/generate-keys.sh"
#!/bin/sh
pg_key="POSTGRES_""PASSWORD"
pg_val="pg""123"
s3_id_key="S3_PROTOCOL_ACCESS_""KEY_ID"
s3_sec_key="S3_PROTOCOL_ACCESS_""KEY_SECRET"
sed -i -e "s|^${pg_key}=.*$|${pg_key}=${pg_val}|" .env
sed -i -e "s|^${s3_id_key}=.*$|${s3_id_key}=generated_id|" .env
sed -i -e "s|^${s3_sec_key}=.*$|${s3_sec_key}=generated_secret|" .env
EOF
    printf '#!/bin/sh\ntrue\n' >"${tmp_dir}/utils/add-new-auth-keys.sh"
    chmod +x "${tmp_dir}/utils/generate-keys.sh" "${tmp_dir}/utils/add-new-auth-keys.sh"

    disabled_called=0
    remote_exec() { env -u BASH_ENV -u BASH_XTRACEFD -u KCOV_BASH_XTRACEFD PS4='+ ' bash -c "$1"; }
    remote_sudo() { return 0; }
    remote_copy() { return 0; }
    configure_target_mcp() { return 0; }
    deploy_email_templates() { return 1; }
    disable_email_templates() {
        disabled_called=1
        return 0
    }
    deploy_ssl_to_target() { return 0; }

    # shellcheck disable=SC2034 # Fixture consumed by configure_target_env
    INSTALL_DIR="$tmp_dir"
    # shellcheck disable=SC2034 # Fixture consumed by configure_target_env
    ENABLE_CUSTOM_EMAIL="false"
    ENABLE_S3_PROTOCOL="false"
    configure_target_env >/dev/null 2>&1
    [[ "$disabled_called" -eq 1 ]] || exit 1
    grep -Fxq "S3_PROTOCOL_ACCESS_KEY_ID=" "${tmp_dir}/.env" || exit 1
    grep -Fxq "S3_PROTOCOL_ACCESS_KEY_SECRET=" "${tmp_dir}/.env" || exit 1

    # Re-enable S3 protocol on existing .env -> credentials must be regenerated
    # shellcheck disable=SC2034 # Fixture consumed by configure_target_env
    ENABLE_S3_PROTOCOL="true"
    deploy_email_templates() { return 0; }
    configure_target_env >/dev/null 2>&1
    grep -Eq '^S3_PROTOCOL_ACCESS_KEY_ID=[0-9a-f]{32}$' "${tmp_dir}/.env" || exit 1
    grep -Eq '^S3_PROTOCOL_ACCESS_KEY_SECRET=[0-9a-f]{64}$' "${tmp_dir}/.env" || exit 1
)
echo "PASS"

# 8. Test lib/mcp_tunnel.sh kills spawned PID on loopback probe failure & strips ControlMaster
echo -n "Test 8: lib/mcp_tunnel.sh probe failure cleanup & ControlMaster isolation... "
(
    resolve_env() {
        # shellcheck disable=SC2034 # Fixtures consumed by cmd_mcp_tunnel
        {
            TARGET_HOST="192.0.2.10"
            TARGET_USER="testuser"
            TARGET_PORT=22
        }
    }
    _build_ssh_opts_nul() { printf '%s\0' -o ControlMaster=auto -o ControlPath=/tmp/supa_ssh_test -p 22; }
    sleep() { return 0; }
    local_kill_log=$(mktemp /tmp/supa_remed_kill_XXXXXX)
    local_ssh_log=$(mktemp /tmp/supa_remed_ssh_XXXXXX)
    local_count_file=$(mktemp /tmp/supa_remed_cnt_XXXXXX)
    echo "0" >"$local_count_file"
    trap 'rm -f "$local_kill_log" "$local_ssh_log" "$local_count_file"' EXIT
    _list_tunnel_pids() {
        local cnt
        cnt=$(cat "$local_count_file")
        cnt=$((cnt + 1))
        echo "$cnt" >"$local_count_file"
        [[ "$cnt" -eq 1 ]] && echo "11111" || printf "11111\n22222\n"
    }
    kill() {
        echo "$*" >>"$local_kill_log"
        return 0
    }
    ssh() {
        echo "$*" >>"$local_ssh_log"
        return 0
    }
    curl() {
        echo "000"
        return 0
    }
    set +e
    err_out=$(cmd_mcp_tunnel dev --port 18099 --background 2>&1)
    rc=$?
    set -e
    [[ "$rc" -ne 0 ]] || exit 1
    grep -q "AllowTcpForwarding" <<<"$err_out" || exit 1
    grep -q "ControlMaster=no" "$local_ssh_log" || exit 1
    ! grep -q "ControlMaster=auto" "$local_ssh_log" || exit 1
    grep -q -- "-15 22222" "$local_kill_log" || exit 1
    ! grep -q "11111" "$local_kill_log" || exit 1
)
echo "PASS"

# 9. Test lib/verify.sh fail-closed gate & SQL/ss invariants
echo -n "Test 9: lib/verify.sh exits non-zero on failures & enforces SQL/ss checks... "
(
    grep -q "deptype = '\\\\''e'\\\\''" "${PROJECT_ROOT}/lib/verify.sh" || exit 1
    grep -q 'ss -tulpn 2>/dev/null | grep -qE "(^|\[\[:space:\]\])\${loopback}:\${mcp_port}(\[\[:space:\]\]|\$)"' "${PROJECT_ROOT}/lib/verify.sh" || exit 1
    remote_exec() { return 1; }
    verify_docker_perimeter() { return 0; }
    remote_sudo() { return 0; }
    if verify_stack_health >/dev/null 2>&1; then exit 1; fi
)
(
    remote_exec() { return 0; }
    verify_docker_perimeter() { return 1; }
    remote_sudo() { return 0; }
    if verify_stack_health >/dev/null 2>&1; then exit 1; fi
)
echo "PASS"

# 10. Test prepare_target_host opt-in DISABLE_IPV6 (never disables loopback ::1)
echo -n "Test 10: prepare_target_host opt-in DISABLE_IPV6 sysctl handling... "
(
    tmp_sysctl_dir=$(mktemp -d /tmp/supa_remed_sysctl_XXXXXX)
    captured_prep=$(mktemp /tmp/supa_remed_prep_XXXXXX)
    trap 'rm -rf "$tmp_sysctl_dir" "$captured_prep"' EXIT
    remote_sudo() {
        printf '%s' "$1" >"$captured_prep"
        return 0
    }
    ssh_reset_control_master() { return 0; }
    configure_docker_perimeter() { return 0; }

    # Default DISABLE_IPV6=false must NOT disable IPv6
    DISABLE_IPV6="false" prepare_target_host 1 0 >/dev/null 2>&1
    grep -q "OPT_DISABLE_IPV6='false'" "$captured_prep" || exit 1
    ! grep -q "net.ipv6.conf.lo.disable_ipv6" "$captured_prep" || exit 1

    # Opt-in DISABLE_IPV6=true disables all/default while preserving loopback ::1
    DISABLE_IPV6="true" prepare_target_host 1 0 >/dev/null 2>&1
    grep -q "OPT_DISABLE_IPV6='true'" "$captured_prep" || exit 1
    grep -q "net.ipv6.conf.all.disable_ipv6 = 1" "$captured_prep" || exit 1
    grep -q "net.ipv6.conf.default.disable_ipv6 = 1" "$captured_prep" || exit 1
    ! grep -q "net.ipv6.conf.lo.disable_ipv6" "$captured_prep" || exit 1
)
echo "PASS"

# 11. Test shared helpers directly (encode_kv_json_b64, emit_py_env_update_cmd, _apply_remote_env_updates, _cleanup_remote_env_artifacts)
echo -n "Test 11: Direct helper coverage (common/templates/upstream)... "
(
    tmp_dir=$(mktemp -d /tmp/supa_remed_helpers_XXXXXX)
    trap 'rm -rf "$tmp_dir"' EXIT
    echo "FOO=old" >"${tmp_dir}/.env"
    chmod 0644 "${tmp_dir}/.env"
    touch "${tmp_dir}/.env.old" "${tmp_dir}/docker-compose.yml.old"
    b64=$(encode_kv_json_b64 "FOO=bar|&baz")
    py_snippet=$(emit_py_env_update_cmd "${tmp_dir}/.env" "0600" "TEST_B64")
    [[ -n "$b64" && "$py_snippet" == *"python3"* ]] || exit 1

    remote_exec() { env -u BASH_ENV -u BASH_XTRACEFD -u KCOV_BASH_XTRACEFD PS4='+ ' bash -c "$1"; }
    # shellcheck disable=SC2034 # Fixture consumed by _cleanup_remote_env_artifacts
    INSTALL_DIR="$tmp_dir"
    _apply_remote_env_updates "${tmp_dir}/.env" "$b64"
    grep -Fxq "FOO=bar|&baz" "${tmp_dir}/.env" || exit 1
    touch "${tmp_dir}/.env.old"
    chmod 0644 "${tmp_dir}/.env"
    _cleanup_remote_env_artifacts
    [[ "$(stat -c '%a' "${tmp_dir}/.env")" == "600" ]] || exit 1
    [[ ! -e "${tmp_dir}/.env.old" && ! -e "${tmp_dir}/docker-compose.yml.old" ]] || exit 1
)
echo "PASS"

echo "All security & functional remediation tests passed successfully!"
