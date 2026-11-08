#!/usr/bin/env bash
# ==============================================================================
# tests/test_modules.sh - Automated unit & mock tests for core operational modules
# Target: POSIX.1-2024 / Bash 5.1+
# Covers: studio, superuser, templates, users_sec, sshd_sec, firewall_sec,
#         monitoring_sec, telegram_sec, upstream, deploy, verify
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
# shellcheck source=lib/known_hosts.sh
source "${PROJECT_ROOT}/lib/known_hosts.sh"
# shellcheck source=lib/ssh.sh
source "${PROJECT_ROOT}/lib/ssh.sh"
# shellcheck source=lib/mask.sh
source "${PROJECT_ROOT}/lib/mask.sh"
# shellcheck source=lib/studio.sh
source "${PROJECT_ROOT}/lib/studio.sh"
# shellcheck source=lib/superuser.sh
source "${PROJECT_ROOT}/lib/superuser.sh"
# shellcheck source=lib/templates.sh
source "${PROJECT_ROOT}/lib/templates.sh"
# shellcheck source=lib/users_sec.sh
source "${PROJECT_ROOT}/lib/users_sec.sh"
# shellcheck source=lib/sshd_sec.sh
source "${PROJECT_ROOT}/lib/sshd_sec.sh"
# shellcheck source=lib/firewall_sec.sh
source "${PROJECT_ROOT}/lib/firewall_sec.sh"
# shellcheck source=lib/monitoring_sec.sh
source "${PROJECT_ROOT}/lib/monitoring_sec.sh"
# shellcheck source=lib/telegram_sec.sh
source "${PROJECT_ROOT}/lib/telegram_sec.sh"
# shellcheck source=lib/upstream.sh
source "${PROJECT_ROOT}/lib/upstream.sh"
# shellcheck source=lib/deploy.sh
source "${PROJECT_ROOT}/lib/deploy.sh"
# shellcheck source=lib/verify.sh
source "${PROJECT_ROOT}/lib/verify.sh"
# shellcheck source=lib/harden.sh
source "${PROJECT_ROOT}/lib/harden.sh"

echo "=== Running Core Modules Unit & Mock Tests ==="

load_config "${PROJECT_ROOT}/config/supabase-stack.conf.example"
resolve_env "dev"
INSTALL_DIR="/opt/supabase-project"

# 1. Test studio.sh show_studio_credentials & export_dev_ca
echo -n "Test 1: studio.sh credentials presenter & export_dev_ca mock... "
(
    remote_exec() {
        if [[ "$1" =~ grep.*DASHBOARD_PASSWORD ]]; then
            echo "testpass123"
            return 0
        fi
        if [[ "$1" =~ \[.*-f.*chain.pem.*\] ]]; then
            return 0
        fi
        return 0
    }
    remote_fetch() {
        touch "$2"
        return 0
    }
    out=$(show_studio_credentials)
    if echo "$out" | grep -q "Supabase Studio Access & Credentials" && \
       echo "$out" | grep -q "dev.supabase.local"; then
        tmp_ca=$(mktemp /tmp/supa_test_ca_XXXXXX)
        export_dev_ca "$tmp_ca" >/dev/null 2>&1
        rm -f "$tmp_ca"
        exit 0
    fi
    exit 1
)
echo "PASS"

# 2. Test superuser.sh enforcement & mcp role configuration
echo -n "Test 2: superuser.sh non-superuser enforcement & MCP role... "
(
    remote_exec() {
        local script="$1"
        if echo "$script" | grep -q "OWNER TO postgres"; then
            echo "SUPERUSER_ENFORCED"
            return 0
        fi
        return 0
    }
    out=$(enforce_remove_superuser)
    if echo "$out" | grep -q "SUPERUSER_ENFORCED"; then
        configure_studio_mcp_db_role >/dev/null 2>&1 || true
        exit 0
    fi
    exit 1
)
echo "PASS"

# 3. Test templates.sh email templates deployer
echo -n "Test 3: templates.sh email templates deployment mock... "
(
    remote_sudo() {
        return 0
    }
    remote_copy() {
        return 0
    }
    remote_exec() {
        return 0
    }
    if deploy_email_templates; then
        exit 0
    fi
    exit 1
)
echo "PASS"

# 4. Test users_sec.sh access user detection & configuration
echo -n "Test 4: users_sec.sh access user detection & configuration mock... "
(
    remote_exec() {
        echo "dev-user-2204"
        return 0
    }
    remote_sudo() {
        local script="$1"
        if echo "$script" | grep -q "TARGET_U="; then
            return 0
        fi
        return 1
    }
    users=$(detect_target_access_user)
    if [[ "$users" == "dev-user-2204" ]]; then
        configure_target_access_user >/dev/null 2>&1
        exit 0
    fi
    exit 1
)
echo "PASS"

# 5. Test sshd_sec.sh port migration & verification
echo -n "Test 5: sshd_sec.sh SSH port migration & verification mock... "
(
    remote_sudo() {
        if [[ "$1" =~ LOCKOUT_PREVENTION ]]; then
            echo "OK"
            return 0
        fi
        return 0
    }
    remote_exec() {
        echo "SSH_PORT_MIGRATION_SUCCESS"
        return 0
    }
    configure_target_sshd >/dev/null 2>&1
    verify_ssh_migrated_connection >/dev/null 2>&1
    exit 0
)
echo "PASS"

# 6. Test firewall_sec.sh 3-port perimeter & close_old_ssh_port
echo -n "Test 6: firewall_sec.sh perimeter & close_old_ssh_port mock... "
(
    remote_sudo() {
        return 0
    }
    configure_target_firewall >/dev/null 2>&1
    close_old_ssh_port "22" >/dev/null 2>&1
    exit 0
)
echo "PASS"

# 7. Test monitoring_sec.sh VictoriaMetrics configuration
echo -n "Test 7: monitoring_sec.sh VictoriaMetrics & exporter mock... "
(
    remote_sudo() {
        return 0
    }
    configure_target_monitoring >/dev/null 2>&1
    exit 0
)
echo "PASS"

# 8. Test telegram_sec.sh watchdog, bot deployment & test notification
echo -n "Test 8: telegram_sec.sh watchdog & bot management mock... "
(
    remote_sudo() {
        return 0
    }
    remote_exec() {
        echo '{"ok":true}'
        return 0
    }
    remote_stream_in() {
        cat > /dev/null
        return 0
    }
    configure_target_telegram_watchdog >/dev/null 2>&1
    test_telegram_alert >/dev/null 2>&1
    deploy_multihost_bot >/dev/null 2>&1 || true
    manage_multihost_bot "status" >/dev/null 2>&1 || true
    exit 0
)
echo "PASS"

# 9. Test upstream.sh wrappers & key management
echo -n "Test 9: upstream.sh utility dispatchers & key management mock... "
(
    remote_exec() {
        echo "UPSTREAM_DISPATCHED"
        return 0
    }
    remote_exec_masked() {
        echo "KEY=**************** [MASKED]"
        return 0
    }
    upstream_run "status" >/dev/null 2>&1
    upstream_update --dry-run >/dev/null 2>&1
    upstream_reset -y >/dev/null 2>&1
    _run_upstream_masked_util "test.sh" 10 >/dev/null 2>&1 || true
    upstream_generate_keys >/dev/null 2>&1
    upstream_add_auth_keys >/dev/null 2>&1
    upstream_rotate_api_keys >/dev/null 2>&1
    upstream_upgrade_pg17 --yes >/dev/null 2>&1
    upstream_db_passwd >/dev/null 2>&1
    upstream_reassign_owner >/dev/null 2>&1
    upstream_setup >/dev/null 2>&1
    exit 0
)
echo "PASS"

# 10. Test deploy.sh & verify.sh mock workflows
echo -n "Test 10: deploy.sh & verify.sh orchestration workflow mock... "
(
    remote_exec() {
        echo "DEPLOY_OK"
        return 0
    }
    remote_exec_live() {
        echo "DEPLOY_OK"
        return 0
    }
    remote_sudo() {
        return 0
    }
    remote_copy() {
        return 0
    }
    remote_stream_in() {
        cat > /dev/null
        return 0
    }
    export SKIP_IMAGE_CACHE=1
    v_dir=$(resolve_local_vendor_dir)
    if [[ -d "$v_dir" ]]; then
        prepare_target_host 1 0 >/dev/null 2>&1
        sync_project_files >/dev/null 2>&1
        configure_target_env >/dev/null 2>&1
        start_target_stack >/dev/null 2>&1
        verify_stack_health >/dev/null 2>&1
        exit 0
    fi
    exit 1
)
echo "PASS"

# 11. Test harden.sh master orchestrator mock
echo -n "Test 11: harden.sh master entrypoint orchestration mock... "
(
    remote_exec() {
        return 0
    }
    remote_sudo() {
        return 0
    }
    mock_cfg=$(mktemp /tmp/supa_mod_cfg_XXXXXX)
    echo "DEV_SSH_CUSTOM_PORT=\"22\"" > "$mock_cfg"
    echo "DEV_USER=\"deployer\"" >> "$mock_cfg"
    ACTIVE_CONFIG_FILE="$mock_cfg"
    prepare_system_security_baseline >/dev/null 2>&1
    update_config_ssh_port "dev" "22222" >/dev/null 2>&1
    update_config_access_user "dev" "dev-user-2204" >/dev/null 2>&1
    rm -f "$mock_cfg" "${mock_cfg}.bak."*
    exit 0
)
echo "PASS"

echo "All core modules unit & mock tests passed successfully!"
