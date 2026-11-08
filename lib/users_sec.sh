#!/usr/bin/env bash
# ==============================================================================
# lib/users_sec.sh - Target user access management & root login restriction
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# Rule: Exactly 2 interactive accounts (root and access user).
#       If non-root user exists, retain their name. If only root exists, create
#       access user (${TARGET_USER:-${TARGET_ENV}-user}). Never delete existing users.
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_USERS_SEC_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_USERS_SEC_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"

# Detect existing interactive non-root users on remote target
detect_target_access_user() {
    local detect_cmd='
set -Eeuo pipefail
found_users=""
while IFS=: read -r username _ uid _ _ home shell; do
    if [ "$uid" -ge 1000 ] && [ "$username" != "nobody" ] && [ "$shell" != "/usr/sbin/nologin" ] && [ "$shell" != "/bin/false" ]; then
        found_users="${found_users} ${username}"
    fi
done < /etc/passwd
echo "${found_users}" | xargs
'
    remote_exec "$detect_cmd" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}"
}

# Configure access user on target machine
configure_target_access_user() {
    log_step "Ensuring access user security invariant on ${TARGET_HOST} (Environment: ${TARGET_ENV})"

    local existing_users
    existing_users="$(detect_target_access_user | tr -d '\r' | xargs || true)"

    local access_user=""
    if [[ -n "$existing_users" ]]; then
        # Pick first existing non-root user (or match TARGET_USER if present among them)
        if echo " $existing_users " | grep -qw "${TARGET_USER}"; then
            access_user="${TARGET_USER}"
        else
            access_user="$(echo "$existing_users" | awk '{print $1}')"
        fi
        log_info "Existing non-root user detected: '${access_user}'. Preserving existing user name as per policy."
    else
        # Only root exists; create dedicated access user
        if [[ "${TARGET_USER}" == "root" || -z "${TARGET_USER}" ]]; then
            access_user="${TARGET_ENV}-user"
        else
            access_user="${TARGET_USER}"
        fi
        log_info "Only root account detected on ${TARGET_HOST}. Creating new access user: '${access_user}'."
    fi

    # Pass public keys into remote script safely via base64
    local b64_keys=""
    if [[ -n "${TARGET_SSH_PUBLIC_KEY:-}" ]]; then
        b64_keys="$(printf '%s\n' "${TARGET_SSH_PUBLIC_KEY}" | base64 | tr -d '\n')"
    fi

    local setup_user_script="
set -Eeuo pipefail

TARGET_U='${access_user}'
B64_KEYS='${b64_keys}'

# 1. Create access user if not already present
if ! id -u \"\$TARGET_U\" >/dev/null 2>&1; then
    echo \"Creating access user '\$TARGET_U'...\"
    useradd -m -s /bin/bash -c \"Supabase Stack Access User\" \"\$TARGET_U\"
fi

USER_HOME=\$(getent passwd \"\$TARGET_U\" | cut -d: -f6)
if [ -z \"\$USER_HOME\" ] || [ ! -d \"\$USER_HOME\" ]; then
    mkdir -p \"\$USER_HOME\"
    chown \"\${TARGET_U}:\${TARGET_U}\" \"\$USER_HOME\"
fi

# 2. Add to sudo and docker groups, enable user linger
usermod -aG sudo \"\$TARGET_U\" 2>/dev/null || true
if getent group docker >/dev/null 2>&1; then
    usermod -aG docker \"\$TARGET_U\" 2>/dev/null || true
fi
if command -v loginctl >/dev/null 2>&1; then
    loginctl enable-linger \"\$TARGET_U\" 2>/dev/null || true
fi

# 3. Configure passwordless sudo for non-interactive automation
sudoers_file=\"/etc/sudoers.d/99-access-\${TARGET_U}\"
tmp_sudoers=\"\$(mktemp)\"
cat << EOF > \"\$tmp_sudoers\"
# Managed by Supabase Stack Hardening
Defaults:\${TARGET_U} env_keep += \"SSH_CLIENT SSH_CONNECTION\"
\${TARGET_U} ALL=(ALL) NOPASSWD:ALL
EOF
chmod 0440 \"\$tmp_sudoers\"

if visudo -cf \"\$tmp_sudoers\" >/dev/null 2>&1; then
    mv -f \"\$tmp_sudoers\" \"\$sudoers_file\"
    chmod 0440 \"\$sudoers_file\"
    chown root:root \"\$sudoers_file\"
else
    rm -f \"\$tmp_sudoers\"
    echo \"ERROR: visudo validation failed for \$sudoers_file\" >&2
    exit 1
fi

# 4. Install authorized SSH public keys
ssh_dir=\"\${USER_HOME}/.ssh\"
auth_keys=\"\${ssh_dir}/authorized_keys\"
mkdir -p \"\$ssh_dir\"
chmod 0700 \"\$ssh_dir\"

tmp_keys=\"\$(mktemp)\"
if [ -f \"\$auth_keys\" ]; then
    cat \"\$auth_keys\" >> \"\$tmp_keys\"
fi

# Also inherit any authorized keys from root if present
if [ -f /root/.ssh/authorized_keys ]; then
    cat /root/.ssh/authorized_keys >> \"\$tmp_keys\"
fi

if [ -n \"\$B64_KEYS\" ]; then
    echo \"\$B64_KEYS\" | base64 -d >> \"\$tmp_keys\"
fi

# Deduplicate valid keys
grep -E '^(ssh-(ed25519|rsa|dss)|ecdsa-sha2-nistp(256|384|521)|sk-ssh-|sk-ecdsa-)' \"\$tmp_keys\" 2>/dev/null \
    | awk '!seen[\$0]++' > \"\${tmp_keys}.clean\" || true

if [ -s \"\${tmp_keys}.clean\" ]; then
    mv -f \"\${tmp_keys}.clean\" \"\$auth_keys\"
    chmod 0600 \"\$auth_keys\"
    chown -R \"\${TARGET_U}:\${TARGET_U}\" \"\$ssh_dir\"
    rm -f \"\$tmp_keys\"
else
    rm -f \"\$tmp_keys\" \"\${tmp_keys}.clean\"
    echo \"WARNING: No valid SSH public keys found to install for '\$TARGET_U'!\" >&2
fi
"
    if ! remote_sudo "$setup_user_script" "${DEFAULT_HARDEN_TIMEOUT_SEC:-60}"; then
        die "Failed to configure access user '${access_user}' on ${TARGET_HOST}. SSH command failed or timed out."
    fi
    log_success "Access user '${access_user}' configured with sudo and SSH keys on ${TARGET_HOST}."
    TARGET_ACCESS_USER="${access_user}"
    echo "$access_user"
}
