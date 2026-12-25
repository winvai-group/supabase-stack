#!/usr/bin/env bash
# ==============================================================================
# lib/upstream.sh - Dispatcher for upstream Supabase Docker scripts & flags
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_UPSTREAM_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_UPSTREAM_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"
# shellcheck source=lib/mask.sh
source "$(dirname "${BASH_SOURCE[0]}")/mask.sh"

# Run upstream run.sh with all supported flags and subcommands
upstream_run() {
    local cmd="$1"
    shift
    local args=("$@")

    log_step "Executing upstream run.sh '${cmd}' on ${TARGET_USER}@${TARGET_HOST}:${INSTALL_DIR}"

    local unmask="false"
    local -a filtered_args=()
    for arg in "${args[@]}"; do
        if [[ "$arg" == "--unmask" ]]; then
            unmask="true"
        else
            filtered_args+=("$arg")
        fi
    done

    local full_cmd="cd '${INSTALL_DIR}' && sh run.sh ${cmd}"
    if [[ ${#filtered_args[@]} -gt 0 ]]; then
        full_cmd+=" $(printf '%q ' "${filtered_args[@]}")"
    fi

    local timeout_secs="$DEFAULT_SSH_TIMEOUT"
    case "$cmd" in
        pull)
            timeout_secs="${DEFAULT_PULL_TIMEOUT_SEC:-1800}"
            ;;
        start | up | restart | recreate)
            timeout_secs="${DEFAULT_START_TIMEOUT_SEC:-600}"
            ;;
        logs)
            timeout_secs="${DEFAULT_OPERATION_TIMEOUT_SEC:-60}"
            ;;
        status | ps)
            timeout_secs="${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}"
            ;;
        secrets | printenv | compose-config | inspect)
            remote_exec_masked "$full_cmd" "${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}" "$unmask"
            return $?
            ;;
    esac

    remote_exec "$full_cmd" "$timeout_secs"
}

# Run upstream update.sh supporting --dry-run, --to, --from, -y/--yes
upstream_update() {
    local args=("$@")
    log_step "Executing upstream update.sh on ${TARGET_USER}@${TARGET_HOST}:${INSTALL_DIR}"

    local full_cmd="cd '${INSTALL_DIR}' && sh update.sh"
    if [[ ${#args[@]} -gt 0 ]]; then
        full_cmd+=" $(printf '%q ' "${args[@]}")"
    fi

    remote_exec "$full_cmd" "${DEFAULT_EXTENDED_TIMEOUT_SEC:-300}"
}

# Enforce 0600 on .env and remove leftover .old artifacts after upstream utilities
_cleanup_remote_env_artifacts() {
    local file_mode_sec="${FILE_MODE_SECURE:-0600}"
    remote_exec "set -Eeuo pipefail; cd '${INSTALL_DIR}' && rm -f .env.old docker-compose.yml.old && if [ -f .env ]; then chmod '${file_mode_sec}' .env; fi" "${DEFAULT_COMMAND_TIMEOUT_SEC:-30}"
}

# Run upstream reset.sh supporting -y
upstream_reset() {
    local args=("$@")
    log_step "Executing upstream reset.sh on ${TARGET_USER}@${TARGET_HOST}:${INSTALL_DIR}"

    local full_cmd="cd '${INSTALL_DIR}' && sh reset.sh"
    if [[ ${#args[@]} -gt 0 ]]; then
        full_cmd+=" $(printf '%q ' "${args[@]}")"
    fi

    local rc=0
    remote_exec "$full_cmd" "${DEFAULT_BACKUP_TIMEOUT_SEC:-120}" || rc=$?
    _cleanup_remote_env_artifacts
    return "$rc"
}

# Internal runner for upstream utility scripts with secret masking
_run_upstream_masked_util() {
    local script_name="$1"
    local timeout_secs="$2"
    shift 2

    local unmask="false"
    local -a filtered_args=()

    for arg in "$@"; do
        if [[ "$arg" == "--unmask" ]]; then
            unmask="true"
        else
            filtered_args+=("$arg")
        fi
    done

    log_step "Executing upstream utils/${script_name} on ${TARGET_USER}@${TARGET_HOST}:${INSTALL_DIR}"

    local full_cmd="cd '${INSTALL_DIR}' && sh utils/${script_name}"
    if [[ ${#filtered_args[@]} -gt 0 ]]; then
        full_cmd+=" $(printf '%q ' "${filtered_args[@]}")"
    fi

    local rc=0
    remote_exec_masked "$full_cmd" "$timeout_secs" "$unmask" || rc=$?
    _cleanup_remote_env_artifacts
    return "$rc"
}

# Run upstream utils/generate-keys.sh supporting --update-env with secret masking
upstream_generate_keys() {
    _run_upstream_masked_util "generate-keys.sh" "${DEFAULT_OPERATION_TIMEOUT_SEC:-60}" "$@"
}

# Run upstream utils/add-new-auth-keys.sh supporting --update-env with secret masking
upstream_add_auth_keys() {
    _run_upstream_masked_util "add-new-auth-keys.sh" "${DEFAULT_BACKUP_TIMEOUT_SEC:-120}" "$@"
}

# Run upstream utils/rotate-new-api-keys.sh supporting --update-env with secret masking
upstream_rotate_api_keys() {
    _run_upstream_masked_util "rotate-new-api-keys.sh" "${DEFAULT_BACKUP_TIMEOUT_SEC:-120}" "$@"
}

# Run upstream utils/upgrade-pg17.sh supporting --yes
upstream_upgrade_pg17() {
    local args=("$@")
    log_step "Executing upstream utils/upgrade-pg17.sh on ${TARGET_USER}@${TARGET_HOST}:${INSTALL_DIR}"

    local full_cmd="cd '${INSTALL_DIR}' && sudo bash utils/upgrade-pg17.sh"
    if [[ ${#args[@]} -gt 0 ]]; then
        full_cmd+=" $(printf '%q ' "${args[@]}")"
    fi

    remote_sudo "$full_cmd" "${DEFAULT_START_TIMEOUT_SEC:-600}"
}

# Run upstream utils/db-passwd.sh
upstream_db_passwd() {
    log_step "Executing upstream utils/db-passwd.sh on ${TARGET_USER}@${TARGET_HOST}:${INSTALL_DIR}"
    local rc=0
    remote_exec "cd '${INSTALL_DIR}' && sh utils/db-passwd.sh" "${DEFAULT_OPERATION_TIMEOUT_SEC:-60}" || rc=$?
    _cleanup_remote_env_artifacts
    return "$rc"
}

# Run upstream utils/reassign-owner.sh
upstream_reassign_owner() {
    log_step "Executing upstream utils/reassign-owner.sh on ${TARGET_USER}@${TARGET_HOST}:${INSTALL_DIR}"
    remote_exec "cd '${INSTALL_DIR}' && sh utils/reassign-owner.sh" "${DEFAULT_OPERATION_TIMEOUT_SEC:-60}"
}

# Run upstream setup.sh supporting -p, --skip-deps, --with-aws, --ref, --head, -y
upstream_setup() {
    local args=("$@")
    log_step "Executing upstream setup.sh on ${TARGET_USER}@${TARGET_HOST}:${INSTALL_DIR}"

    local full_cmd="cd '${INSTALL_DIR}' && sh setup.sh"
    if [[ ${#args[@]} -gt 0 ]]; then
        full_cmd+=" $(printf '%q ' "${args[@]}")"
    fi

    remote_exec "$full_cmd" "${DEFAULT_EXTENDED_TIMEOUT_SEC:-300}"
}

# Dynamically resolve the upstream supabase-master path relative to repository root
resolve_supabase_master_dir() {
    if [[ -n "${SUPABASE_MASTER_DIR:-}" ]]; then
        echo "${SUPABASE_MASTER_DIR}"
        return 0
    fi

    local repo_root
    repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    local candidate="${repo_root}/supabase-master"
    if [[ -d "${candidate}" ]]; then
        echo "${candidate}"
        return 0
    fi

    if command -v git >/dev/null 2>&1; then
        local common_git common_root
        common_git="$(git -C "${repo_root}" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
        if [[ -n "${common_git}" ]]; then
            common_root="$(cd "$(dirname "${common_git}")" 2>/dev/null && pwd || true)"
            if [[ -n "${common_root}" && -d "${common_root}/supabase-master" ]]; then
                echo "${common_root}/supabase-master"
                return 0
            fi
        fi
    fi

    echo "${candidate}"
}

# Safely clone or fast-forward update supabase-master from official upstream Git
update_supabase_master() {
    local target_dir=""
    local repo_url="${SUPABASE_UPSTREAM_REPO:-${DEFAULT_SUPABASE_UPSTREAM_REPO}}"
    local target_ref="${SUPABASE_UPSTREAM_REF:-${DEFAULT_SUPABASE_UPSTREAM_REF}}"
    local depth="${SUPABASE_UPSTREAM_DEPTH:-${DEFAULT_SUPABASE_UPSTREAM_DEPTH}}"
    local keep_backup=0

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --dir)
                [[ $# -ge 2 ]] || die "Missing value for --dir"
                target_dir="$2"
                shift 2
                ;;
            --repo)
                [[ $# -ge 2 ]] || die "Missing value for --repo"
                repo_url="$2"
                shift 2
                ;;
            --ref)
                [[ $# -ge 2 ]] || die "Missing value for --ref"
                target_ref="$2"
                shift 2
                ;;
            --depth)
                [[ $# -ge 2 ]] || die "Missing value for --depth"
                depth="$2"
                shift 2
                ;;
            --keep-backup)
                keep_backup=1
                shift
                ;;
            *)
                die "Unknown option for --update-supabase-master: '$1'"
                ;;
        esac
    done

    command -v git >/dev/null 2>&1 || die "git is required to update supabase-master."

    if [[ -z "${target_dir}" ]]; then
        target_dir="$(resolve_supabase_master_dir)"
    fi
    if ! [[ "${depth}" =~ ^[0-9]+$ ]]; then
        die "Invalid SUPABASE_UPSTREAM_DEPTH '${depth}': must be a non-negative integer."
    fi

    local sync_timeout="${DEFAULT_GIT_SYNC_TIMEOUT_SEC:-600}"
    local ssh_opts="-o ConnectTimeout=${DEFAULT_CONNECT_TIMEOUT_SEC:-5} -o ServerAliveInterval=${DEFAULT_SERVER_ALIVE_INTERVAL_SEC:-3} -o ServerAliveCountMax=${DEFAULT_SERVER_ALIVE_COUNT_MAX:-2} -o BatchMode=yes"
    local git_ssh_cmd="${GIT_SSH_COMMAND:-ssh ${ssh_opts}}"

    log_step "Synchronizing upstream vendor repository into '${target_dir}' from '${repo_url}'"

    local -a clone_args=()
    if [[ "${depth}" -gt 0 ]]; then
        clone_args+=(--depth "${depth}")
    fi
    if [[ -n "${target_ref}" ]]; then
        clone_args+=(--branch "${target_ref}")
    fi

    if [[ ! -e "${target_dir}" ]] || [[ -d "${target_dir}" && -z "$(ls -A "${target_dir}" 2>/dev/null)" ]]; then
        mkdir -p "$(dirname "${target_dir}")"
        if ! GIT_SSH_COMMAND="${git_ssh_cmd}" timeout "${sync_timeout}s" \
            git clone "${clone_args[@]}" "${repo_url}" "${target_dir}"; then
            die "Failed to clone upstream repository '${repo_url}' into '${target_dir}'."
        fi
        local cloned_rev
        cloned_rev="$(git -C "${target_dir}" rev-parse --short HEAD 2>/dev/null || echo 'unknown')"
        log_success "Cloned upstream repository into '${target_dir}' at ${cloned_rev}."
        return 0
    fi

    if [[ ! -d "${target_dir}/.git" ]]; then
        local parent_dir base_name stage_dir backup_dir
        parent_dir="$(dirname "${target_dir}")"
        base_name="$(basename "${target_dir}")"
        stage_dir="${parent_dir}/.${base_name}.clone.$$"
        backup_dir="${target_dir}.bak.$(date +%Y%m%d_%H%M%S_%3N)"

        rm -rf "${stage_dir}"
        log_warn "'${target_dir}' is not a Git repository; cloning clean upstream copy into staging path..."
        if ! GIT_SSH_COMMAND="${git_ssh_cmd}" timeout "${sync_timeout}s" \
            git clone "${clone_args[@]}" "${repo_url}" "${stage_dir}"; then
            rm -rf "${stage_dir}"
            die "Failed to clone upstream repository '${repo_url}' while migrating '${target_dir}'."
        fi

        mv "${target_dir}" "${backup_dir}"
        if ! mv "${stage_dir}" "${target_dir}"; then
            mv "${backup_dir}" "${target_dir}" 2>/dev/null || true
            rm -rf "${stage_dir}"
            die "Failed to swap staged clone into '${target_dir}'."
        fi
        if [[ "${keep_backup}" -eq 0 ]]; then
            rm -rf "${backup_dir}"
        else
            log_info "Pre-migration copy preserved at '${backup_dir}'."
        fi
        local migrated_rev
        migrated_rev="$(git -C "${target_dir}" rev-parse --short HEAD 2>/dev/null || echo 'unknown')"
        log_success "Initialized Git-tracked supabase-master at '${target_dir}' (${migrated_rev})."
        return 0
    fi

    # Verify clean upstream working tree before fetching/updating
    local dirty
    dirty="$(git -C "${target_dir}" status --porcelain 2>/dev/null || true)"
    if [[ -n "${dirty}" ]]; then
        die "Refusing to update '${target_dir}': local modifications detected (upstream invariance violation)."
    fi

    local cur_origin
    cur_origin="$(git -C "${target_dir}" remote get-url origin 2>/dev/null || true)"
    if [[ -z "${cur_origin}" ]]; then
        git -C "${target_dir}" remote add origin "${repo_url}"
    elif [[ "${cur_origin}" != "${repo_url}" ]]; then
        log_info "Updating origin remote for '${target_dir}': ${cur_origin} -> ${repo_url}"
        git -C "${target_dir}" remote set-url origin "${repo_url}"
    fi

    local old_rev
    old_rev="$(git -C "${target_dir}" rev-parse --short HEAD 2>/dev/null || echo 'none')"

    local -a fetch_args=(--prune origin)
    if [[ "${depth}" -gt 0 ]]; then
        fetch_args=(--depth "${depth}" --prune origin)
    fi
    if [[ -n "${target_ref}" ]]; then
        fetch_args+=("${target_ref}")
    fi

    if ! GIT_SSH_COMMAND="${git_ssh_cmd}" timeout "${sync_timeout}s" \
        git -C "${target_dir}" fetch "${fetch_args[@]}"; then
        die "Failed to fetch upstream changes from '${repo_url}'."
    fi

    if [[ -n "${target_ref}" ]]; then
        if git -C "${target_dir}" show-ref --verify --quiet "refs/remotes/origin/${target_ref}"; then
            git -C "${target_dir}" checkout -q -B "${target_ref}" "origin/${target_ref}"
        else
            git -C "${target_dir}" checkout -q --detach FETCH_HEAD
        fi
    else
        GIT_SSH_COMMAND="${git_ssh_cmd}" timeout "${sync_timeout}s" \
            git -C "${target_dir}" remote set-head origin -a >/dev/null 2>&1 || true

        local remote_head_ref=""
        remote_head_ref="$(git -C "${target_dir}" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || true)"
        local target_branch="${remote_head_ref#origin/}"
        if [[ -z "${target_branch}" ]]; then
            if git -C "${target_dir}" show-ref --verify --quiet "refs/remotes/origin/master"; then
                target_branch="master"
            elif git -C "${target_dir}" show-ref --verify --quiet "refs/remotes/origin/main"; then
                target_branch="main"
            else
                die "Could not determine upstream default branch for '${target_dir}'."
            fi
        fi

        local current_branch
        current_branch="$(git -C "${target_dir}" symbolic-ref -q --short HEAD 2>/dev/null || true)"
        if [[ "${current_branch}" == "${target_branch}" ]]; then
            git -C "${target_dir}" merge --ff-only "origin/${target_branch}" >/dev/null
        else
            git -C "${target_dir}" checkout -q -B "${target_branch}" "origin/${target_branch}"
        fi
    fi

    local new_rev
    new_rev="$(git -C "${target_dir}" rev-parse --short HEAD 2>/dev/null || echo 'unknown')"
    if [[ "${old_rev}" == "${new_rev}" ]]; then
        log_success "supabase-master is already up to date at ${new_rev}."
    else
        log_success "Updated supabase-master: ${old_rev} -> ${new_rev}."
    fi
}
