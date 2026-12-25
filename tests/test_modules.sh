#!/usr/bin/env bash
# ==============================================================================
# tests/test_modules.sh - Automated unit & mock tests for core operational modules
# Target: POSIX.1-2024 / Bash 5.1+
# Covers: studio, superuser, templates, docker_perimeter, upstream, deploy, verify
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
# shellcheck source=lib/docker_perimeter.sh
source "${PROJECT_ROOT}/lib/docker_perimeter.sh"
# shellcheck source=lib/upstream.sh
source "${PROJECT_ROOT}/lib/upstream.sh"
# shellcheck source=lib/deploy.sh
source "${PROJECT_ROOT}/lib/deploy.sh"
# shellcheck source=lib/verify.sh
source "${PROJECT_ROOT}/lib/verify.sh"

echo "=== Running Core Modules Unit & Mock Tests ==="

load_config "${PROJECT_ROOT}/config/supabase-stack.conf.example"
resolve_env "dev"
# shellcheck disable=SC2034 # Fixture consumed by sourced lib/*.sh modules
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
    out_custom=$(TARGET_HTTPS_PORT=8443 show_studio_credentials)
    if grep -q "Supabase Studio Access & Credentials" <<<"$out" &&
        grep -q "dev.supabase.local" <<<"$out" &&
        grep -q "https://dev.supabase.local:8443/" <<<"$out_custom"; then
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
        if grep -q "OWNER TO postgres" <<<"$script"; then
            echo "SUPERUSER_ENFORCED"
            return 0
        fi
        return 0
    }
    out=$(enforce_remove_superuser)
    if grep -q "SUPERUSER_ENFORCED" <<<"$out"; then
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

# 4. Test docker_perimeter.sh configure & verify mock
echo -n "Test 4: docker_perimeter.sh DOCKER-USER isolation & verify mock... "
(
    remote_sudo() {
        return 0
    }
    configure_docker_perimeter >/dev/null 2>&1
    verify_docker_perimeter >/dev/null 2>&1
    exit 0
)
echo "PASS"

# 5. Test upstream.sh wrappers & key management
echo -n "Test 5: upstream.sh utility dispatchers & key management mock... "
(
    remote_exec() {
        echo "UPSTREAM_DISPATCHED"
        return 0
    }
    remote_exec_live() {
        echo "UPSTREAM_DISPATCHED"
        return 0
    }
    remote_sudo() {
        echo "UPSTREAM_SUDO"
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

# 6. Test deploy.sh & verify.sh mock workflows & OS validation policy
echo -n "Test 6: deploy.sh & verify.sh orchestration workflow & Ubuntu 24.04/26.04 guard... "
(
    os_gate_ok=1
    remote_exec() {
        echo "DEPLOY_OK"
        return 0
    }
    remote_exec_live() {
        echo "DEPLOY_OK"
        return 0
    }
    remote_sudo() {
        local cmd="$1"
        if grep -q "REQ_OS_VERSIONS='24.04 26.04'" <<<"$cmd" &&
            grep -q "Unsupported OS" <<<"$cmd" &&
            ! grep -qE 'dnf|centos|rhel|almalinux' <<<"$cmd"; then
            os_gate_ok=0
        fi
        return 0
    }
    remote_copy() {
        return 0
    }
    remote_stream_in() {
        cat >/dev/null
        return 0
    }
    export SKIP_IMAGE_CACHE=1
    v_dir=$(resolve_local_vendor_dir)
    if [[ ! -d "$v_dir" ]]; then
        stub_vendor="$(mktemp -d /tmp/supa_mod_vendor_XXXXXX)"
        trap 'rm -rf "$stub_vendor"' EXIT
        touch "${stub_vendor}/docker-compose.yml" "${stub_vendor}/docker-compose.logs.yml" "${stub_vendor}/docker-compose.nginx.yml"
        export STACK_VENDOR_DIR="$stub_vendor"
        # shellcheck disable=SC2034 # Consumed by sourced lib/deploy.sh
        LOCAL_DOCKER_DIR="$stub_vendor"
    fi
    prepare_target_host 1 0 >/dev/null 2>&1
    [[ "$os_gate_ok" -eq 0 ]] || exit 1
    sync_project_files >/dev/null 2>&1
    configure_target_env >/dev/null 2>&1
    start_target_stack >/dev/null 2>&1
    verify_stack_health >/dev/null 2>&1
    exit 0
)
echo "PASS"

echo "All core modules unit & mock tests passed successfully!"
