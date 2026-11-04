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

    local full_cmd="cd '${INSTALL_DIR}' && sh run.sh ${cmd}"
    if [[ ${#args[@]} -gt 0 ]]; then
        full_cmd+=" $(printf '%q ' "${args[@]}")"
    fi

    local timeout_secs="$DEFAULT_SSH_TIMEOUT"
    case "$cmd" in
        pull)
            timeout_secs="${DEFAULT_PULL_TIMEOUT_SEC:-1800}"
            ;;
        start|up|restart|recreate)
            timeout_secs="${DEFAULT_START_TIMEOUT_SEC:-600}"
            ;;
        logs)
            timeout_secs="${DEFAULT_HARDEN_TIMEOUT_SEC:-60}"
            ;;
        status|ps)
            timeout_secs="${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}"
            ;;
        secrets)
            local unmask="false"
            for arg in "${args[@]:-}"; do
                if [[ "$arg" == "--unmask" ]]; then
                    unmask="true"
                fi
            done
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

# Run upstream reset.sh supporting -y
upstream_reset() {
    local args=("$@")
    log_step "Executing upstream reset.sh on ${TARGET_USER}@${TARGET_HOST}:${INSTALL_DIR}"

    local full_cmd="cd '${INSTALL_DIR}' && sh reset.sh"
    if [[ ${#args[@]} -gt 0 ]]; then
        full_cmd+=" $(printf '%q ' "${args[@]}")"
    fi

    remote_exec "$full_cmd" "${DEFAULT_BACKUP_TIMEOUT_SEC:-120}"
}

# Run upstream utils/generate-keys.sh supporting --update-env with secret masking
upstream_generate_keys() {
    local unmask="false"
    local -a filtered_args=()

    for arg in "$@"; do
        if [[ "$arg" == "--unmask" ]]; then
            unmask="true"
        else
            filtered_args+=("$arg")
        fi
    done

    log_step "Executing upstream utils/generate-keys.sh on ${TARGET_USER}@${TARGET_HOST}:${INSTALL_DIR}"

    local full_cmd="cd '${INSTALL_DIR}' && sh utils/generate-keys.sh"
    if [[ ${#filtered_args[@]} -gt 0 ]]; then
        full_cmd+=" $(printf '%q ' "${filtered_args[@]}")"
    fi

    remote_exec_masked "$full_cmd" "${DEFAULT_HARDEN_TIMEOUT_SEC:-60}" "$unmask"
}

# Run upstream utils/add-new-auth-keys.sh supporting --update-env with secret masking
upstream_add_auth_keys() {
    local unmask="false"
    local -a filtered_args=()

    for arg in "$@"; do
        if [[ "$arg" == "--unmask" ]]; then
            unmask="true"
        else
            filtered_args+=("$arg")
        fi
    done

    log_step "Executing upstream utils/add-new-auth-keys.sh on ${TARGET_USER}@${TARGET_HOST}:${INSTALL_DIR}"

    local full_cmd="cd '${INSTALL_DIR}' && sh utils/add-new-auth-keys.sh"
    if [[ ${#filtered_args[@]} -gt 0 ]]; then
        full_cmd+=" $(printf '%q ' "${filtered_args[@]}")"
    fi

    remote_exec_masked "$full_cmd" "${DEFAULT_BACKUP_TIMEOUT_SEC:-120}" "$unmask"
}

# Run upstream utils/rotate-new-api-keys.sh supporting --update-env with secret masking
upstream_rotate_api_keys() {
    local unmask="false"
    local -a filtered_args=()

    for arg in "$@"; do
        if [[ "$arg" == "--unmask" ]]; then
            unmask="true"
        else
            filtered_args+=("$arg")
        fi
    done

    log_step "Executing upstream utils/rotate-new-api-keys.sh on ${TARGET_USER}@${TARGET_HOST}:${INSTALL_DIR}"

    local full_cmd="cd '${INSTALL_DIR}' && sh utils/rotate-new-api-keys.sh"
    if [[ ${#filtered_args[@]} -gt 0 ]]; then
        full_cmd+=" $(printf '%q ' "${filtered_args[@]}")"
    fi

    remote_exec_masked "$full_cmd" "${DEFAULT_BACKUP_TIMEOUT_SEC:-120}" "$unmask"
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
    remote_exec "cd '${INSTALL_DIR}' && sh utils/db-passwd.sh" "${DEFAULT_HARDEN_TIMEOUT_SEC:-60}"
}

# Run upstream utils/reassign-owner.sh
upstream_reassign_owner() {
    log_step "Executing upstream utils/reassign-owner.sh on ${TARGET_USER}@${TARGET_HOST}:${INSTALL_DIR}"
    remote_exec "cd '${INSTALL_DIR}' && sh utils/reassign-owner.sh" "${DEFAULT_HARDEN_TIMEOUT_SEC:-60}"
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
