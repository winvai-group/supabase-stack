#!/usr/bin/env bash
# ==============================================================================
# tests/test_vmware_matrix.sh - VMware E2E Harness & Matrix Contract Tests
# ==============================================================================
# Verifies golden-template protection, RAM guard (0 running VMs), fail-closed
# missing clean-baseline snapshot check, IP dedup, vm_wait_ssh stdout purity,
# --dry-run preview, manual PASS refusal, and SHA-256 code_tree_hash gating.
# Zero real VMs or network connections are used.
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# shellcheck source=.agents/scripts/lib/os_matrix_def.sh
source "${ROOT_DIR}/.agents/scripts/lib/os_matrix_def.sh"
# shellcheck source=.agents/scripts/lib/vmware_ctl.sh
source "${ROOT_DIR}/.agents/scripts/lib/vmware_ctl.sh"

PASS_COUNT=0
FAIL_COUNT=0

assert_eq() {
    local expected="$1"
    local actual="$2"
    local label="$3"
    if [[ "${expected}" == "${actual}" ]]; then
        echo "  [PASS] ${label}"
        PASS_COUNT=$((PASS_COUNT + 1))
    else
        echo "  [FAIL] ${label} (expected='${expected}', actual='${actual}')" >&2
        FAIL_COUNT=$((FAIL_COUNT + 1))
    fi
}

assert_match() {
    local pattern="$1"
    local text="$2"
    local label="$3"
    if [[ "${text}" =~ ${pattern} ]]; then
        echo "  [PASS] ${label}"
        PASS_COUNT=$((PASS_COUNT + 1))
    else
        echo "  [FAIL] ${label} (pattern='${pattern}' did not match)" >&2
        FAIL_COUNT=$((FAIL_COUNT + 1))
    fi
}

test_os_matrix_definition() {
    echo "Test 1: Ubuntu LTS matrix definition..."
    assert_eq "2" "${#REQUIRED_OS_TARGETS[@]}" "REQUIRED_OS_TARGETS has exactly 2 targets"
    local joined=" ${REQUIRED_OS_TARGETS[*]} "
    assert_match " ubuntu-24\.04 " "${joined}" "Matrix includes ubuntu-24.04"
    assert_match " ubuntu-26\.04 " "${joined}" "Matrix includes ubuntu-26.04"
    if [[ "${joined}" =~ ubuntu-22\.04|debian-|almalinux-|centos-|fedora- ]]; then
        echo "  [FAIL] Non-Ubuntu target found in ${joined}" >&2
        FAIL_COUNT=$((FAIL_COUNT + 1))
    else
        echo "  [PASS] Strictly Ubuntu 24.04 & 26.04 LTS targets"
        PASS_COUNT=$((PASS_COUNT + 1))
    fi
}

test_vmware_guards_and_paths() {
    echo "Test 2: VMware golden-template, path, and RAM guards..."
    local rc=0
    (assert_clone_vm_name "clone-test-u2404ser64b") >/dev/null 2>&1 || rc=$?
    assert_eq "0" "${rc}" "assert_clone_vm_name permits clone-* VM name"

    rc=0
    (assert_clone_vm_name "test-u2404ser64b") >/dev/null 2>&1 || rc=$?
    assert_eq "1" "${rc}" "assert_clone_vm_name blocks golden template test-*"

    rc=0
    (assert_clone_vm_name "dev-u2604ser64b") >/dev/null 2>&1 || rc=$?
    assert_eq "1" "${rc}" "assert_clone_vm_name blocks golden template dev-*"

    rc=0
    (assert_clone_vm_name "clone-../test-u2404ser64b") >/dev/null 2>&1 || rc=$?
    assert_eq "1" "${rc}" "assert_clone_vm_name blocks path traversal in clone-* name"

    rc=0
    (assert_clone_vm_name "clone-") >/dev/null 2>&1 || rc=$?
    assert_eq "1" "${rc}" "assert_clone_vm_name blocks bare clone- prefix"

    local vmx_path
    vmx_path="$(build_vmx_win_path 'C:\Users\demo\Virtual Machines\' "clone-test-u2404ser64b")"
    assert_eq 'C:\Users\demo\Virtual Machines\clone-test-u2404ser64b\clone-test-u2404ser64b.vmx' "${vmx_path}" \
        "build_vmx_win_path normalizes trailing backslash and appends .vmx path"

    rc=0
    (build_vmx_win_path 'C:\VMs' "../escape") >/dev/null 2>&1 || rc=$?
    assert_eq "1" "${rc}" "build_vmx_win_path blocks parent-directory traversal"

    local mock_bin
    mock_bin="$(mktemp -d)"
    cat <<'EOF' >"${mock_bin}/vmrun_zero"
#!/usr/bin/env bash
echo "Total running VMs: 0"
EOF
    cat <<'EOF' >"${mock_bin}/vmrun_one"
#!/usr/bin/env bash
echo "Total running VMs: 1"
echo 'C:\VMs\clone-other\clone-other.vmx'
EOF
    cat <<'EOF' >"${mock_bin}/vmrun_bad"
#!/usr/bin/env bash
echo "vmrun error: unable to connect"
EOF
    cat <<'EOF' >"${mock_bin}/vmrun_nosnap"
#!/usr/bin/env bash
case "$1" in
    list) echo "Total running VMs: 0" ;;
    listSnapshots) echo "Total snapshots: 0" ;;
    snapshot) echo "ERROR: MUST NOT CREATE SNAPSHOT" >&2; exit 99 ;;
    *) exit 0 ;;
esac
EOF
    chmod +x "${mock_bin}"/vmrun_*

    rc=0
    (assert_zero_running_vms "${mock_bin}/vmrun_zero") >/dev/null 2>&1 || rc=$?
    assert_eq "0" "${rc}" "assert_zero_running_vms passes when Total running VMs: 0"

    rc=0
    (assert_zero_running_vms "${mock_bin}/vmrun_one") >/dev/null 2>&1 || rc=$?
    assert_eq "1" "${rc}" "assert_zero_running_vms blocks when 1 VM is running"

    rc=0
    (assert_zero_running_vms "${mock_bin}/vmrun_bad") >/dev/null 2>&1 || rc=$?
    assert_eq "1" "${rc}" "assert_zero_running_vms fails closed on unreadable vmrun output"

    rc=0
    (vm_prepare_clean_clone "${mock_bin}/vmrun_nosnap" "clone-same" 'C:\VMs\clone-same\clone-same.vmx' "clone-same" 'C:\VMs\clone-same\clone-same.vmx' "snapshot" "clean-baseline") >/dev/null 2>&1 || rc=$?
    assert_eq "1" "${rc}" "vm_prepare_clean_clone refuses template_name == clone_name"

    rc=0
    local snap_err=""
    snap_err="$(vm_prepare_clean_clone "${mock_bin}/vmrun_nosnap" "test-u2404ser64b" 'C:\VMs\test-u2404ser64b\test-u2404ser64b.vmx' "clone-test-u2404ser64b" 'C:\VMs\clone-test-u2404ser64b\clone-test-u2404ser64b.vmx' "snapshot" "clean-baseline" 2>&1)" || rc=$?
    assert_eq "1" "${rc}" "vm_prepare_clean_clone fails closed when clean-baseline snapshot is missing"
    assert_match "Refusing to snapshot" "${snap_err}" "Missing clean-baseline error refuses snapshotting dirty state"

    rm -rf "${mock_bin}"
}

test_ip_dedup_and_stdout_purity() {
    echo "Test 3: IP deduplication and vm_wait_ssh stdout purity..."
    local mock_vmrun
    mock_vmrun="$(mktemp)"
    printf '#!/usr/bin/env bash\nexit 0\n' >"${mock_vmrun}"
    chmod +x "${mock_vmrun}"

    local dedup_count=""
    dedup_count="$(
        probe_calls=0
        # shellcheck disable=SC2329
        tcp_port_open() {
            probe_calls=$((probe_calls + 1))
            return 1
        }
        vm_resolve_reachable_ip "${mock_vmrun}" "dummy.vmx" "192.0.2.99" "192.0.2.99" "22" "auto" >/dev/null 2>&1 || true
        echo "${probe_calls}"
    )"
    assert_eq "1" "${dedup_count}" "vm_resolve_reachable_ip probes identical host/NAT IP only once"

    local resolved_stdout=""
    resolved_stdout="$(
        # shellcheck disable=SC2329
        vm_resolve_reachable_ip() {
            echo "192.0.2.55"
        }
        vm_wait_ssh "${mock_vmrun}" "clone-test-u2404ser64b" "dummy.vmx" "192.0.2.55" "198.51.100.55" "22" "auto" "5" 2>/dev/null
    )"
    assert_eq "192.0.2.55" "${resolved_stdout}" "vm_wait_ssh stdout emits strictly IPv4 without log lines"

    rm -f "${mock_vmrun}"
}

test_runner_dry_run() {
    echo "Test 4: run-vmware-matrix.sh --dry-run preview..."
    local dry_out="" rc=0
    dry_out="$(bash "${ROOT_DIR}/.agents/scripts/run-vmware-matrix.sh" --dry-run 2>&1)" || rc=$?
    assert_eq "0" "${rc}" "run-vmware-matrix.sh --dry-run exits 0 using example template"
    assert_match "clone-test-u2404ser64b" "${dry_out}" "--dry-run includes ubuntu-24.04 clone"
    assert_match "clone-test-u2604ser64b" "${dry_out}" "--dry-run includes ubuntu-26.04 clone"
    assert_match "bin/supabase-stack" "${dry_out}" "--dry-run calls bin/supabase-stack"

    local dry_live_out=""
    rc=0
    dry_live_out="$(bash "${ROOT_DIR}/.agents/scripts/run-vmware-matrix.sh" --dry-run --verify-live --test-docker-restart --verify-reboot 2>&1)" || rc=$?
    assert_eq "0" "${rc}" "--dry-run --verify-live --test-docker-restart --verify-reboot exits 0"
    assert_match "live_server_smoke\.sh.*--test-docker-restart.*--test-reboot" "${dry_live_out}" "--dry-run integrates live_server_smoke.sh --test-docker-restart --test-reboot"

    local dry_single_out=""
    rc=0
    dry_single_out="$(bash "${ROOT_DIR}/.agents/scripts/run-vmware-matrix.sh" --dry-run --target ubuntu-26.04 2>&1)" || rc=$?
    assert_eq "0" "${rc}" "--dry-run --target ubuntu-26.04 exits 0"
    if grep -q "clone-test-u2404ser64b" <<<"${dry_single_out}"; then
        echo "  [FAIL] --target ubuntu-26.04 should not include ubuntu-24.04 clone" >&2
        FAIL_COUNT=$((FAIL_COUNT + 1))
    else
        echo "  [PASS] --target ubuntu-26.04 filters strictly to ubuntu-26.04"
        PASS_COUNT=$((PASS_COUNT + 1))
    fi

    local tmp_lab="" err_out=""
    tmp_lab="$(mktemp --suffix=.conf)"
    cp "${ROOT_DIR}/config/vmware-lab.conf.example" "${tmp_lab}"
    chmod 644 "${tmp_lab}"
    rc=0
    err_out="$(bash "${ROOT_DIR}/.agents/scripts/run-vmware-matrix.sh" -c "${tmp_lab}" --dry-run 2>&1)" || rc=$?
    assert_eq "1" "${rc}" "run-vmware-matrix.sh refuses chmod 644 live config file"
    assert_match "Insecure permissions" "${err_out}" "Loose config permission error explains chmod 600 requirement"

    chmod 600 "${tmp_lab}"
    python3 - "${tmp_lab}" <<'PYEOF'
import sys
p = sys.argv[1]
txt = open(p, encoding="utf-8").read().replace("ubuntu-24.04|test-u2404ser64b", "../escape|test-u2404ser64b")
open(p, "w", encoding="utf-8").write(txt)
PYEOF
    rc=0
    err_out="$(bash "${ROOT_DIR}/.agents/scripts/run-vmware-matrix.sh" -c "${tmp_lab}" --dry-run --target "../escape" 2>&1)" || rc=$?
    assert_eq "1" "${rc}" "run-vmware-matrix.sh blocks os_id path traversal"
    assert_match "Invalid os_id" "${err_out}" "Invalid os_id error fails closed"
    rm -f "${tmp_lab}"
}

test_host_key_pinning_and_conf_render() {
    echo "Test 4b: pin_vm_host_key & render_supabase_vmware_conf safety..."
    local mock_bin kh_before kh_after kh_file="" kh_mode="" rc=0
    mock_bin="$(mktemp -d)"

    printf '#!/usr/bin/env bash\nexit 0\n' >"${mock_bin}/ssh-keyscan"
    chmod +x "${mock_bin}/ssh-keyscan"
    kh_before="$(find /tmp -maxdepth 1 -name 'vmware-known-hosts.*' 2>/dev/null | wc -l)"
    rc=0
    (PATH="${mock_bin}:${PATH}" pin_vm_host_key "192.0.2.10" "22" "" "clone-test") >/dev/null 2>&1 || rc=$?
    kh_after="$(find /tmp -maxdepth 1 -name 'vmware-known-hosts.*' 2>/dev/null | wc -l)"
    assert_eq "1" "${rc}" "pin_vm_host_key fails closed on empty ssh-keyscan output"
    assert_eq "${kh_before}" "${kh_after}" "pin_vm_host_key removes temp file when ssh-keyscan fails"

    printf '#!/usr/bin/env bash\necho "# 192.0.2.10:22 SSH-2.0-OpenSSH_9.6p1"\n' >"${mock_bin}/ssh-keyscan"
    chmod +x "${mock_bin}/ssh-keyscan"
    rc=0
    (PATH="${mock_bin}:${PATH}" pin_vm_host_key "192.0.2.10" "22" "" "clone-test") >/dev/null 2>&1 || rc=$?
    kh_after="$(find /tmp -maxdepth 1 -name 'vmware-known-hosts.*' 2>/dev/null | wc -l)"
    assert_eq "1" "${rc}" "pin_vm_host_key rejects comment-only ssh-keyscan output"
    assert_eq "${kh_before}" "${kh_after}" "pin_vm_host_key cleans up temp file on comment-only output"

    printf '#!/usr/bin/env bash\necho "192.0.2.10 ssh-ed25519 PLACEHOLDER_ED25519_BLOB"\n' >"${mock_bin}/ssh-keyscan"
    chmod +x "${mock_bin}/ssh-keyscan"
    kh_file="$(PATH="${mock_bin}:${PATH}" pin_vm_host_key "192.0.2.10" "22" "" "clone-test" 2>/dev/null)"
    kh_mode="$(stat -c '%a' "${kh_file}")"
    assert_eq "600" "${kh_mode}" "pin_vm_host_key writes pinned known_hosts with mode 0600"
    assert_match "ssh-ed25519" "$(cat "${kh_file}")" "pin_vm_host_key stores real ed25519 host key line"
    rm -f "${kh_file}"
    rm -rf "${mock_bin}"

    local tmp_conf="" conf_mode="" special_pass=""
    tmp_conf="$(mktemp)"
    rm -f "${tmp_conf}"
    special_pass="p'a\$s\\w\`o\"r|d"
    (
        # shellcheck disable=SC2034
        VMWARE_STACK_INSTALL_DIR="/opt/supabase-project"
        # shellcheck disable=SC2034
        VMWARE_COMPOSE_OVERRIDES="logs:nginx"
        # shellcheck disable=SC2034
        VMWARE_MCP_MODE="disabled"
        # shellcheck disable=SC2034
        VMWARE_PORT_CONFLICT_POLICY="fail"
        # shellcheck disable=SC2034
        VMWARE_SSH_PORT=22
        # shellcheck disable=SC2034
        VMWARE_SSH_KEY_FILE=""
        # shellcheck disable=SC2034
        VMWARE_DEV_DOMAIN_SUFFIX="lab.example.invalid"
        # shellcheck disable=SC2034
        VMWARE_CERTBOT_EMAIL="admin@lab.example.invalid"
        eval "$(sed -n '/^render_supabase_vmware_conf()/,/^}/p' "${ROOT_DIR}/.agents/scripts/run-vmware-matrix.sh")"
        render_supabase_vmware_conf "${tmp_conf}" "192.0.2.10" "clone-test" "testuser" "${special_pass}" "sudo_password"
    )
    conf_mode="$(stat -c '%a' "${tmp_conf}")"
    assert_eq "600" "${conf_mode}" "render_supabase_vmware_conf creates config with mode 0600"
    rc=0
    (
        # shellcheck disable=SC1090
        source "${tmp_conf}"
        [[ "${DEV_PASS}" == "${special_pass}" && "${DEV_SUDO_PASS}" == "${special_pass}" ]]
    ) || rc=$?
    assert_eq "0" "${rc}" "render_supabase_vmware_conf round-trips special characters safely"
    rm -f "${tmp_conf}"
}

test_code_tree_hash_and_attestation() {
    echo "Test 5: code_tree_hash & manual PASS refusal..."
    local tmp_repo tmp_state
    tmp_repo="$(mktemp -d)"
    tmp_state="$(mktemp)"
    rm -f "${tmp_state}"

    git -C "${tmp_repo}" init -b develop >/dev/null 2>&1
    git -C "${tmp_repo}" config user.name "Test Runner"
    git -C "${tmp_repo}" config user.email "test@example.invalid"
    git -C "${tmp_repo}" config commit.gpgSign false
    printf 'all:\n\t@true\n' >"${tmp_repo}/Makefile"
    git -C "${tmp_repo}" add Makefile
    git -C "${tmp_repo}" commit -m "init" >/dev/null 2>&1
    local prev_sha head_sha meta_sha side_sha tree_hash
    prev_sha="$(git -C "${tmp_repo}" rev-parse HEAD)"
    printf 'all:\n\t@echo v2\n' >"${tmp_repo}/Makefile"
    git -C "${tmp_repo}" add Makefile
    git -C "${tmp_repo}" commit -m "v2" >/dev/null 2>&1
    head_sha="$(git -C "${tmp_repo}" rev-parse HEAD)"
    tree_hash="$(compute_code_tree_hash "${tmp_repo}" "${head_sha}")"
    assert_match '^[0-9a-f]{64}$' "${tree_hash}" "compute_code_tree_hash returns 64-char SHA-256 hex digest"

    local wt_hash_clean="" wt_hash_pyc=""
    mkdir -p "${tmp_repo}/scripts"
    printf 'print(1)\n' >"${tmp_repo}/scripts/sample.py"
    wt_hash_clean="$(compute_code_tree_hash "${tmp_repo}")"
    mkdir -p "${tmp_repo}/scripts/__pycache__"
    printf 'bytecode' >"${tmp_repo}/scripts/__pycache__/sample.cpython-312.pyc"
    wt_hash_pyc="$(compute_code_tree_hash "${tmp_repo}")"
    assert_eq "${wt_hash_clean}" "${wt_hash_pyc}" "compute_code_tree_hash working-tree mode ignores __pycache__/*.pyc"
    rm -rf "${tmp_repo}/scripts"

    (
        # shellcheck disable=SC2329
        get_repo_root() { echo "${tmp_repo}"; }
        # shellcheck disable=SC2329
        get_matrix_state_file() { echo "${tmp_state}"; }

        local rc=0
        (update_os_test_status "ubuntu-24.04" "PASS" "${head_sha}" "manual override" "real" "manual") >/dev/null 2>&1 || rc=$?
        assert_eq "1" "${rc}" "update_os_test_status refuses manual PASS attestation"

        rc=0
        (update_os_test_status "ubuntu-24.04" "PASS" "${head_sha}" "empty attestor" "real" "") >/dev/null 2>&1 || rc=$?
        assert_eq "1" "${rc}" "update_os_test_status refuses empty attestor on PASS"

        update_os_test_status "ubuntu-24.04" "PASS" "${head_sha}" "ok" "docker" "docker-runner" >/dev/null
        update_os_test_status "ubuntu-26.04" "PASS" "${head_sha}" "ok" "docker" "docker-runner" >/dev/null
        update_os_test_status "ubuntu-26.04" "PASS" "${head_sha}" "ok" "real" "vmware-runner" >/dev/null

        rc=0
        verify_all_targets_passed "${head_sha}" >/dev/null 2>&1 || rc=$?
        assert_eq "1" "${rc}" "verify_all_targets_passed blocks when ubuntu-24.04 real_host_e2e is PENDING"

        rc=0
        verify_all_targets_passed "${prev_sha}" >/dev/null 2>&1 || rc=$?
        assert_eq "1" "${rc}" "verify_all_targets_passed rejects stale commit_sha mismatch (prev_sha)"

        update_os_test_status "ubuntu-24.04" "PASS" "${head_sha}" "ok" "real" "vmware-runner" >/dev/null
        rc=0
        verify_all_targets_passed "${head_sha}" >/dev/null 2>&1 || rc=$?
        assert_eq "0" "${rc}" "verify_all_targets_passed clears when all 4 tier entries PASS on active tree hash"

        printf '1.0.1\n' >"${tmp_repo}/VERSION"
        git -C "${tmp_repo}" add VERSION
        git -C "${tmp_repo}" commit -m "chore: bump version" >/dev/null 2>&1
        meta_sha="$(git -C "${tmp_repo}" rev-parse HEAD)"
        rc=0
        verify_all_targets_passed "${meta_sha}" >/dev/null 2>&1 || rc=$?
        assert_eq "0" "${rc}" "Metadata-only descendant commit keeps valid attestation"

        git -C "${tmp_repo}" checkout -b side "${head_sha}" >/dev/null 2>&1
        printf 'note\n' >"${tmp_repo}/CHANGELOG.md"
        git -C "${tmp_repo}" add CHANGELOG.md
        git -C "${tmp_repo}" commit -m "docs: side branch" >/dev/null 2>&1
        side_sha="$(git -C "${tmp_repo}" rev-parse HEAD)"
        python3 - "${tmp_state}" "${side_sha}" <<'PYEOF'
import json, sys
p, s = sys.argv[1:3]
with open(p, "r", encoding="utf-8") as f:
    d = json.load(f)
d["targets"]["ubuntu-26.04"]["docker_smoke"]["commit_sha"] = s
with open(p, "w", encoding="utf-8") as f:
    json.dump(d, f)
PYEOF
        rc=0
        verify_all_targets_passed "${meta_sha}" >/dev/null 2>&1 || rc=$?
        assert_eq "1" "${rc}" "Non-ancestor branch commit is rejected even with identical code tree"

        # Save PASS/FAIL counts outside subshell via sentinel file
        printf '%s %s\n' "${PASS_COUNT}" "${FAIL_COUNT}" >"${tmp_state}.counts"
    )
    read -r PASS_COUNT FAIL_COUNT <"${tmp_state}.counts"
    rm -rf "${tmp_repo}" "${tmp_state}" "${tmp_state}.counts"
}

main() {
    echo "=== Running VMware Matrix & Safety Guard Tests ==="
    test_os_matrix_definition
    test_vmware_guards_and_paths
    test_ip_dedup_and_stdout_purity
    test_runner_dry_run
    test_host_key_pinning_and_conf_render
    test_code_tree_hash_and_attestation
    echo "VMware Matrix Tests Completed: ${PASS_COUNT} passed, ${FAIL_COUNT} failed."
    ((FAIL_COUNT == 0)) || exit 1
}

main "$@"
