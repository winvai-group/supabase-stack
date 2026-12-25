#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/run-vmware-matrix.sh - Sequential VMware E2E Verification
# ==============================================================================
# Runs Supabase Stack deployment & verification sequentially across 2 clean
# Ubuntu LTS VMware clones (ubuntu-24.04 & ubuntu-26.04, strictly 1 VM at a
# time). Reads all lab paths, IPs, and credentials from git-ignored
# config/vmware-lab.conf (chmod 600). Zero passwords on CLI argv.
# ==============================================================================
set -Eeuo pipefail

_RUN_VMWARE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.agents/scripts/lib/common.sh
source "${_RUN_VMWARE_DIR}/lib/common.sh"
# shellcheck source=.agents/scripts/lib/os_matrix_def.sh
source "${_RUN_VMWARE_DIR}/lib/os_matrix_def.sh"
# shellcheck source=.agents/scripts/lib/vmware_ctl.sh
source "${_RUN_VMWARE_DIR}/lib/vmware_ctl.sh"

REPO_ROOT="$(get_repo_root)"
# shellcheck source=lib/constants.sh
source "${REPO_ROOT}/lib/constants.sh"

CONF_FILE="${REPO_ROOT}/config/vmware-lab.conf"
TARGET_CHOICE="all"
CLEAN_MODE="snapshot"
VERIFY_ONLY=false
VERIFY_REBOOT=false
VERIFY_DOCKER_RESTART=false
VERIFY_LIVE=false
DRY_RUN=false
RECORD=true

ACTIVE_CLONE_NAME=""
ACTIVE_CLONE_VMX=""
ACTIVE_TMP_CONF=""
ACTIVE_KNOWN_HOSTS=""

usage() {
    local exit_code="${1:-${AGENT_EXIT_OK}}"
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Run sequential real-host Supabase Stack verification on clean VMware clones
(strictly 1 running VM at a time).

Options:
  -c, --config <path>       Path to VMware lab config (default: config/vmware-lab.conf)
  -t, --target <os_id|all>  Run single Ubuntu target or all sequentially (default: all)
      --reclone             Delete and Full-Clone each clone-* from golden template
      --snapshot-revert     Revert clone-* to clean-baseline snapshot (default)
      --no-reset            Use existing clone-* state without reclone or snapshot revert
      --verify-only         Run bin/supabase-stack verify without running setup first
      --verify-reboot       Reboot VM and re-run verify to assert boot persistence
      --test-docker-restart Restart Docker daemon during --verify-live smoke check
      --verify-live         Run tests/live_server_smoke.sh before VM shutdown
      --no-record           Do not update .agents/knowledge/os-matrix-state.json
  -n, --dry-run             Preview all VMware & deploy steps without booting VMs
  -h, --help                Show this help message
EOF
    exit "${exit_code}"
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -c | --config)
            [[ $# -ge 2 ]] || {
                agent_log_error "Missing value for $1"
                usage "${AGENT_EXIT_USAGE}"
            }
            CONF_FILE="$2"
            shift 2
            ;;
        -t | --target)
            [[ $# -ge 2 ]] || {
                agent_log_error "Missing value for $1"
                usage "${AGENT_EXIT_USAGE}"
            }
            TARGET_CHOICE="$2"
            shift 2
            ;;
        --reclone)
            CLEAN_MODE="reclone"
            shift
            ;;
        --snapshot-revert)
            CLEAN_MODE="snapshot"
            shift
            ;;
        --no-reset)
            CLEAN_MODE="existing"
            shift
            ;;
        --verify-only)
            VERIFY_ONLY=true
            shift
            ;;
        --verify-reboot)
            VERIFY_REBOOT=true
            shift
            ;;
        --test-docker-restart)
            VERIFY_DOCKER_RESTART=true
            shift
            ;;
        --verify-live)
            VERIFY_LIVE=true
            shift
            ;;
        --no-record)
            RECORD=false
            shift
            ;;
        -n | --dry-run)
            DRY_RUN=true
            shift
            ;;
        -h | --help)
            usage "${AGENT_EXIT_OK}"
            ;;
        *)
            agent_log_error "Unknown option: $1"
            usage "${AGENT_EXIT_USAGE}"
            ;;
    esac
done

# shellcheck disable=SC2317,SC2329
cleanup_active_vm() {
    if [[ -n "${ACTIVE_TMP_CONF}" && -f "${ACTIVE_TMP_CONF}" ]]; then
        rm -f "${ACTIVE_TMP_CONF}"
    fi
    if [[ -n "${ACTIVE_KNOWN_HOSTS}" && -f "${ACTIVE_KNOWN_HOSTS}" ]]; then
        rm -f "${ACTIVE_KNOWN_HOSTS}"
    fi
    if [[ "${DRY_RUN}" == false && -n "${ACTIVE_CLONE_VMX}" && -n "${VMRUN_BIN:-}" && -x "${VMRUN_BIN:-}" ]]; then
        vm_stop_clean "${VMRUN_BIN}" "${ACTIVE_CLONE_NAME}" "${ACTIVE_CLONE_VMX}" "${VMWARE_STOP_TIMEOUT_SEC:-60}" || true
    fi
}
trap cleanup_active_vm EXIT

if [[ ! -f "${CONF_FILE}" ]]; then
    if [[ "${DRY_RUN}" == true && -f "${REPO_ROOT}/config/vmware-lab.conf.example" ]]; then
        agent_log_warn "Local '${CONF_FILE}' not found; using config/vmware-lab.conf.example for --dry-run preview."
        CONF_FILE="${REPO_ROOT}/config/vmware-lab.conf.example"
    else
        agent_die "Missing VMware lab config '${CONF_FILE}'. Copy config/vmware-lab.conf.example to config/vmware-lab.conf, chmod 600, and populate locally."
    fi
fi

# Enforce restrictive ownership & permissions before sourcing live lab config
if [[ "${CONF_FILE}" != *.example ]]; then
    cur_uid="$(id -u)"
    file_uid="$(stat -c '%u' "${CONF_FILE}" 2>/dev/null || echo '')"
    file_mode="$(stat -c '%a' "${CONF_FILE}" 2>/dev/null || echo '')"
    if [[ -n "${file_uid}" && "${file_uid}" != "${cur_uid}" && "${cur_uid}" != "0" ]]; then
        agent_die "Insecure ownership on '${CONF_FILE}' (uid=${file_uid}, expected=${cur_uid}). Refusing to source."
    fi
    if [[ -n "${file_mode}" && "${file_mode}" != "600" && "${file_mode}" != "400" ]]; then
        agent_die "Insecure permissions '${file_mode}' on '${CONF_FILE}' (expected 600). Run: chmod 600 '${CONF_FILE}'"
    fi
fi

# shellcheck source=config/vmware-lab.conf.example
source "${CONF_FILE}"

VMRUN_BIN="${VMRUN_BIN:-}"
VMWARE_VM_ROOT_WIN="${VMWARE_VM_ROOT_WIN:-}"
VMWARE_NETWORK_MODE="${VMWARE_NETWORK_MODE:-auto}"
VMWARE_BASELINE_SNAPSHOT="${VMWARE_BASELINE_SNAPSHOT:-clean-baseline}"
VMWARE_SSH_PORT="${VMWARE_SSH_PORT:-${DEFAULT_SSH_PORT}}"
VMWARE_SSH_KEY_FILE="${VMWARE_SSH_KEY_FILE:-}"
VMWARE_DEV_DOMAIN_SUFFIX="${VMWARE_DEV_DOMAIN_SUFFIX:-lab.example.invalid}"
VMWARE_STACK_INSTALL_DIR="${VMWARE_STACK_INSTALL_DIR:-/opt/supabase-project}"
VMWARE_MCP_MODE="${VMWARE_MCP_MODE:-${DEFAULT_MCP_MODE}}"
VMWARE_PORT_CONFLICT_POLICY="${VMWARE_PORT_CONFLICT_POLICY:-${DEFAULT_PORT_CONFLICT_POLICY}}"
VMWARE_CERTBOT_EMAIL="${VMWARE_CERTBOT_EMAIL:-admin@lab.example.invalid}"
VMWARE_COMPOSE_OVERRIDES="${VMWARE_COMPOSE_OVERRIDES:-logs:nginx}"
VMWARE_BOOT_TIMEOUT_SEC="${VMWARE_BOOT_TIMEOUT_SEC:-180}"
VMWARE_STOP_TIMEOUT_SEC="${VMWARE_STOP_TIMEOUT_SEC:-60}"

if [[ "${DRY_RUN}" == false && ! -x "${VMRUN_BIN}" ]]; then
    agent_die "vmrun executable not found or not executable at '${VMRUN_BIN}'."
fi

CURRENT_COMMIT="working-tree"
if git -C "${REPO_ROOT}" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    CURRENT_COMMIT="$(git -C "${REPO_ROOT}" rev-parse HEAD 2>/dev/null || echo "working-tree")"
fi

render_supabase_vmware_conf() {
    local out_path="$1"
    local active_ip="$2"
    local clone_name="$3"
    local init_user="$4"
    local init_pass="$5"
    local priv_esc="$6"

    local auth_method="password"
    local sudo_pass=""
    if [[ -z "${init_pass}" && -n "${VMWARE_SSH_KEY_FILE}" ]]; then
        auth_method="key"
    fi
    if [[ "${priv_esc}" == "sudo_password" ]]; then
        sudo_pass="${init_pass}"
    fi

    local old_umask
    old_umask="$(umask)"
    umask 077
    VM_OUT_PATH="${out_path}" \
        VM_INSTALL_DIR="${VMWARE_STACK_INSTALL_DIR}" \
        VM_COMPOSE_OVERRIDES="${VMWARE_COMPOSE_OVERRIDES}" \
        VM_MCP_MODE="${VMWARE_MCP_MODE}" \
        VM_PORT_CONFLICT_POLICY="${VMWARE_PORT_CONFLICT_POLICY}" \
        VM_DEV_HOST="${active_ip}" \
        VM_DEV_PORT="${VMWARE_SSH_PORT}" \
        VM_DEV_USER="${init_user}" \
        VM_DEV_AUTH_METHOD="${auth_method}" \
        VM_DEV_PASS="${init_pass}" \
        VM_DEV_SSH_KEY="${VMWARE_SSH_KEY_FILE}" \
        VM_DEV_DOMAIN="${clone_name}.${VMWARE_DEV_DOMAIN_SUFFIX}" \
        VM_DEV_CERTBOT_EMAIL="${VMWARE_CERTBOT_EMAIL}" \
        VM_DEV_SUDO_PASS="${sudo_pass}" \
        python3 - <<'PYEOF'
import os

def sh_quote(val: str) -> str:
    return "'" + val.replace("'", "'\"'\"'") + "'"

lines = [
    "# Ephemeral VMware E2E config rendered in-memory (mode 0600, auto-deleted on EXIT).",
    f"STACK_INSTALL_DIR={sh_quote(os.environ['VM_INSTALL_DIR'])}",
    f"STACK_COMPOSE_OVERRIDES={sh_quote(os.environ['VM_COMPOSE_OVERRIDES'])}",
    f"MCP_MODE={sh_quote(os.environ['VM_MCP_MODE'])}",
    f"PORT_CONFLICT_POLICY={sh_quote(os.environ['VM_PORT_CONFLICT_POLICY'])}",
    "USE_JUMP_HOST='false'",
    f"DEV_HOST={sh_quote(os.environ['VM_DEV_HOST'])}",
    f"DEV_PORT={sh_quote(os.environ['VM_DEV_PORT'])}",
    f"DEV_USER={sh_quote(os.environ['VM_DEV_USER'])}",
    f"DEV_AUTH_METHOD={sh_quote(os.environ['VM_DEV_AUTH_METHOD'])}",
    f"DEV_PASS={sh_quote(os.environ['VM_DEV_PASS'])}",
    f"DEV_SSH_KEY={sh_quote(os.environ['VM_DEV_SSH_KEY'])}",
    f"DEV_DOMAIN={sh_quote(os.environ['VM_DEV_DOMAIN'])}",
    "DEV_SSL_MODE='self-signed'",
    f"DEV_CERTBOT_EMAIL={sh_quote(os.environ['VM_DEV_CERTBOT_EMAIL'])}",
    f"DEV_SUDO_PASS={sh_quote(os.environ['VM_DEV_SUDO_PASS'])}",
]
out_path = os.environ["VM_OUT_PATH"]
with open(out_path, "w", encoding="utf-8") as f:
    f.write("\n".join(lines) + "\n")
os.chmod(out_path, 0o600)
PYEOF
    umask "${old_umask}"
}

run_single_vm_entry() {
    local entry="$1"
    local os_id template_name clone_name init_user init_pass host_ip nat_ip priv_esc
    IFS='|' read -r os_id template_name clone_name init_user init_pass host_ip nat_ip priv_esc <<<"${entry}"

    if [[ ! "${os_id}" =~ ^[A-Za-z0-9._-]+$ || "${os_id}" == *".."* ]]; then
        agent_die "SAFETY GUARD: Invalid os_id '${os_id}' in VMWARE_TEST_TARGETS."
    fi
    assert_clone_vm_name "${clone_name}"

    local template_vmx clone_vmx tmp_conf
    template_vmx="$(build_vmx_win_path "${VMWARE_VM_ROOT_WIN}" "${template_name}")"
    clone_vmx="$(build_vmx_win_path "${VMWARE_VM_ROOT_WIN}" "${clone_name}")"
    tmp_conf="${REPO_ROOT}/config/vmware-active-${os_id}.conf"

    agent_log_info "============================================================"
    agent_log_info "VMware Target: ${os_id} | Clone: ${clone_name} | Template: ${template_name}"
    agent_log_info "============================================================"

    if [[ "${DRY_RUN}" == true ]]; then
        echo "[DRY-RUN] 1. Verify 0 running VMs via vmrun list"
        echo "[DRY-RUN] 2. Prepare clean clone '${clone_name}' (mode=${CLEAN_MODE}, source='${template_name}')"
        echo "[DRY-RUN] 3. Start '${clone_vmx}' nogui"
        echo "[DRY-RUN] 4. Wait SSH on port ${VMWARE_SSH_PORT} (nat=${nat_ip}, host_only=${host_ip})"
        echo "[DRY-RUN] 5. Pin ed25519 host key into mktemp 0600 file and export KNOWN_HOSTS_FILE"
        echo "[DRY-RUN] 6. Render '${tmp_conf}' (mode 0600, env-only, zero argv secrets)"
        if [[ "${VERIFY_ONLY}" == true ]]; then
            echo "[DRY-RUN] 7. Execute bin/supabase-stack -e dev -c '${tmp_conf}' --no-jump verify"
        else
            echo "[DRY-RUN] 7. Execute bin/supabase-stack -e dev -c '${tmp_conf}' --no-jump setup -y && verify"
        fi
        if [[ "${VERIFY_LIVE}" == true ]]; then
            local smoke_preview="tests/live_server_smoke.sh -e dev -c '${tmp_conf}' --no-jump"
            [[ "${VERIFY_DOCKER_RESTART}" == true ]] && smoke_preview+=" --test-docker-restart"
            [[ "${VERIFY_REBOOT}" == true ]] && smoke_preview+=" --test-reboot"
            echo "[DRY-RUN] 7b. Execute ${smoke_preview}"
        elif [[ "${VERIFY_REBOOT}" == true ]]; then
            echo "[DRY-RUN] 7b. Reboot '${clone_name}' via bin/supabase-stack -e dev -c '${tmp_conf}' --no-jump reboot --wait && verify"
        fi
        echo "[DRY-RUN] 8. Remove temp conf/known_hosts and stop '${clone_name}' cleanly before next VM"
        return 0
    fi

    ACTIVE_CLONE_NAME="${clone_name}"
    ACTIVE_CLONE_VMX="${clone_vmx}"
    ACTIVE_TMP_CONF="${tmp_conf}"

    # shellcheck disable=SC2329
    reset_active_vm_state() {
        ACTIVE_CLONE_NAME=""
        ACTIVE_CLONE_VMX=""
        ACTIVE_TMP_CONF=""
        if [[ -n "${ACTIVE_KNOWN_HOSTS}" ]]; then
            rm -f "${ACTIVE_KNOWN_HOSTS}"
            ACTIVE_KNOWN_HOSTS=""
        fi
    }

    if ! vm_prepare_clean_clone "${VMRUN_BIN}" "${template_name}" "${template_vmx}" "${clone_name}" "${clone_vmx}" "${CLEAN_MODE}" "${VMWARE_BASELINE_SNAPSHOT}"; then
        reset_active_vm_state
        [[ "${RECORD}" == true ]] && update_os_test_status "${os_id}" "FAIL" "${CURRENT_COMMIT}" "VMware clone preparation failed for ${clone_name}" "real" "vmware-runner"
        return 1
    fi

    if ! vm_start_nogui "${VMRUN_BIN}" "${clone_name}" "${clone_vmx}"; then
        reset_active_vm_state
        [[ "${RECORD}" == true ]] && update_os_test_status "${os_id}" "FAIL" "${CURRENT_COMMIT}" "VMware start failed for ${clone_name}" "real" "vmware-runner"
        return 1
    fi

    local active_ip=""
    if ! active_ip="$(vm_wait_ssh "${VMRUN_BIN}" "${clone_name}" "${clone_vmx}" "${host_ip}" "${nat_ip}" "${VMWARE_SSH_PORT}" "${VMWARE_NETWORK_MODE}" "${VMWARE_BOOT_TIMEOUT_SEC}")"; then
        vm_stop_clean "${VMRUN_BIN}" "${clone_name}" "${clone_vmx}" "${VMWARE_STOP_TIMEOUT_SEC}"
        reset_active_vm_state
        [[ "${RECORD}" == true ]] && update_os_test_status "${os_id}" "FAIL" "${CURRENT_COMMIT}" "Timed out waiting for SSH on ${clone_name}" "real" "vmware-runner"
        return 1
    fi

    local pinned_kh=""
    if ! pinned_kh="$(pin_vm_host_key "${active_ip}" "${VMWARE_SSH_PORT}" "${ACTIVE_KNOWN_HOSTS}" "${clone_name}")"; then
        vm_stop_clean "${VMRUN_BIN}" "${clone_name}" "${clone_vmx}" "${VMWARE_STOP_TIMEOUT_SEC}"
        reset_active_vm_state
        [[ "${RECORD}" == true ]] && update_os_test_status "${os_id}" "FAIL" "${CURRENT_COMMIT}" "ssh-keyscan failed for ${clone_name}" "real" "vmware-runner"
        return 1
    fi
    ACTIVE_KNOWN_HOSTS="${pinned_kh}"

    if [[ -z "${init_pass}" && -z "${VMWARE_SSH_KEY_FILE}" ]]; then
        agent_log_error "No password or VMWARE_SSH_KEY_FILE configured for '${os_id}' (${clone_name})."
        vm_stop_clean "${VMRUN_BIN}" "${clone_name}" "${clone_vmx}" "${VMWARE_STOP_TIMEOUT_SEC}"
        reset_active_vm_state
        [[ "${RECORD}" == true ]] && update_os_test_status "${os_id}" "FAIL" "${CURRENT_COMMIT}" "Missing auth credentials for ${clone_name}" "real" "vmware-runner"
        return 1
    fi

    render_supabase_vmware_conf "${tmp_conf}" "${active_ip}" "${clone_name}" "${init_user}" "${init_pass}" "${priv_esc}"

    local status=0
    local -a cli_args=(-e dev -c "${tmp_conf}" --no-jump)
    if [[ "${VERIFY_ONLY}" == true ]]; then
        KNOWN_HOSTS_FILE="${ACTIVE_KNOWN_HOSTS}" "${REPO_ROOT}/bin/supabase-stack" "${cli_args[@]}" verify || status=$?
    else
        KNOWN_HOSTS_FILE="${ACTIVE_KNOWN_HOSTS}" "${REPO_ROOT}/bin/supabase-stack" "${cli_args[@]}" setup -y || status=$?
        if [[ "${status}" -eq 0 ]]; then
            KNOWN_HOSTS_FILE="${ACTIVE_KNOWN_HOSTS}" "${REPO_ROOT}/bin/supabase-stack" "${cli_args[@]}" verify || status=$?
        fi
    fi

    if [[ "${status}" -eq 0 && "${VERIFY_LIVE}" == true ]]; then
        local -a smoke_args=(-e dev -c "${tmp_conf}" --no-jump)
        [[ "${VERIFY_DOCKER_RESTART}" == true ]] && smoke_args+=(--test-docker-restart)
        [[ "${VERIFY_REBOOT}" == true ]] && smoke_args+=(--test-reboot)
        KNOWN_HOSTS_FILE="${ACTIVE_KNOWN_HOSTS}" bash "${REPO_ROOT}/tests/live_server_smoke.sh" "${smoke_args[@]}" || status=$?
    elif [[ "${status}" -eq 0 && "${VERIFY_REBOOT}" == true ]]; then
        KNOWN_HOSTS_FILE="${ACTIVE_KNOWN_HOSTS}" "${REPO_ROOT}/bin/supabase-stack" "${cli_args[@]}" reboot --wait --timeout "${VMWARE_BOOT_TIMEOUT_SEC}" || status=$?
        if [[ "${status}" -eq 0 ]]; then
            KNOWN_HOSTS_FILE="${ACTIVE_KNOWN_HOSTS}" "${REPO_ROOT}/bin/supabase-stack" "${cli_args[@]}" verify || status=$?
        fi
    fi

    rm -f "${tmp_conf}"
    vm_stop_clean "${VMRUN_BIN}" "${clone_name}" "${clone_vmx}" "${VMWARE_STOP_TIMEOUT_SEC}"
    reset_active_vm_state

    if [[ "${status}" -eq 0 ]]; then
        agent_log_success "VMware target '${os_id}' (${clone_name}) PASSED."
        [[ "${RECORD}" == true ]] && update_os_test_status "${os_id}" "PASS" "${CURRENT_COMMIT}" "VMware E2E passed on ${clone_name}" "real" "vmware-runner"
        return 0
    fi
    agent_log_error "VMware target '${os_id}' (${clone_name}) FAILED (exit=${status})."
    [[ "${RECORD}" == true ]] && update_os_test_status "${os_id}" "FAIL" "${CURRENT_COMMIT}" "VMware E2E failed on ${clone_name} (exit=${status})" "real" "vmware-runner"
    return 1
}

main() {
    if [[ "${#VMWARE_TEST_TARGETS[@]}" -eq 0 ]]; then
        agent_die "VMWARE_TEST_TARGETS array is empty in '${CONF_FILE}'."
    fi

    local -a selected=()
    local entry os_id
    for entry in "${VMWARE_TEST_TARGETS[@]}"; do
        os_id="${entry%%|*}"
        if [[ "${TARGET_CHOICE}" == "all" || "${TARGET_CHOICE}" == "${os_id}" ]]; then
            selected+=("${entry}")
        fi
    done

    if [[ "${#selected[@]}" -eq 0 ]]; then
        agent_log_error "No VMware target matched '${TARGET_CHOICE}'."
        usage "${AGENT_EXIT_USAGE}"
    fi

    local passed=0 failed=0 entry_rc=0
    for entry in "${selected[@]}"; do
        entry_rc=0
        set +e
        run_single_vm_entry "${entry}"
        entry_rc=$?
        set -e
        if [[ "${entry_rc}" -eq 0 ]]; then
            passed=$((passed + 1))
        else
            failed=$((failed + 1))
        fi
    done

    agent_log_info "============================================================"
    agent_log_info "VMware Sequential Matrix Summary: Total=${#selected[@]}, Passed=${passed}, Failed=${failed}"
    agent_log_info "============================================================"

    ((failed == 0)) || exit "${AGENT_EXIT_ERR}"
    exit "${AGENT_EXIT_OK}"
}

main "$@"
