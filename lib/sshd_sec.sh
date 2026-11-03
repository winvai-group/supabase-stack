#!/usr/bin/env bash
# ==============================================================================
# lib/sshd_sec.sh - SSH daemon hardening & port migration
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# Rule: Migrate SSH to target port, disable password auth, disable root login.
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_SSHD_SEC_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_SSHD_SEC_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"

configure_target_sshd() {
    local target_ssh_port="${TARGET_SSH_PORT:-${DEFAULT_HARDENED_SSH_PORT:-22222}}"
    local access_user="${1:-$TARGET_USER}"

    log_step "Hardening SSH daemon on ${TARGET_HOST} (Port: ${target_ssh_port}, User: ${access_user}, Root Login: disabled)"

    # Pre-flight check: ensure the access user has at least one valid authorized key
    local check_key_cmd="
if [ ! -f /home/${access_user}/.ssh/authorized_keys ] || ! grep -qE '^(ssh-|ecdsa-|sk-)' /home/${access_user}/.ssh/authorized_keys; then
    echo 'LOCKOUT_PREVENTION_FAIL'
else
    echo 'OK'
fi
"
    local key_status
    key_status="$(remote_sudo "$check_key_cmd" 15 || true)"
    if echo "$key_status" | grep -q "LOCKOUT_PREVENTION_FAIL"; then
        die "Safety gate abort: User '${access_user}' does not have authorized SSH keys. Aborting to prevent lockout!"
    fi

    local sshd_hardening_script="
set -Eeuo pipefail

SSH_PORT_NUM='${target_ssh_port}'

# Ensure sshd drop-in directory exists
mkdir -p /etc/ssh/sshd_config.d

# Ensure /etc/ssh/sshd_config includes drop-ins
if ! grep -qE '^[[:space:]]*Include[[:space:]]+/etc/ssh/sshd_config.d/\*\.conf' /etc/ssh/sshd_config 2>/dev/null; then
    # Prepend Include line to main config
    sed -i '1s|^|Include /etc/ssh/sshd_config.d/*.conf\n|' /etc/ssh/sshd_config
fi

# Pre-open port in iptables to ensure no instant lockout during migration
if command -v iptables >/dev/null 2>&1; then
    iptables -C INPUT -p tcp --dport \"\$SSH_PORT_NUM\" -j ACCEPT 2>/dev/null || \
        iptables -I INPUT 1 -p tcp --dport \"\$SSH_PORT_NUM\" -j ACCEPT
fi

# Generate hardened drop-in configuration
dropin_file=\"/etc/ssh/sshd_config.d/99-supabase-stack.conf\"
tmp_dropin=\"\$(mktemp)\"

cat << EOF > \"\$tmp_dropin\"
# Managed by Supabase Stack Hardening Suite
Port \${SSH_PORT_NUM}
PermitRootLogin no
PasswordAuthentication no
PubkeyAuthentication yes
KbdInteractiveAuthentication no
MaxAuthTries 3
LoginGraceTime 30
ClientAliveInterval 300
ClientAliveCountMax 2
X11Forwarding no
EOF
chmod 0644 \"\$tmp_dropin\"

# Syntax check
if sshd -t -f \"\$tmp_dropin\" >/dev/null 2>&1 || sshd -t >/dev/null 2>&1; then
    mv -f \"\$tmp_dropin\" \"\$dropin_file\"
    chmod 0644 \"\$dropin_file\"
    chown root:root \"\$dropin_file\"
else
    rm -f \"\$tmp_dropin\"
    echo \"ERROR: sshd syntax check failed for \$dropin_file\" >&2
    exit 1
fi

# 3. Check if SSH is already listening on target port with matching config
if [ -f \"\$dropin_file\" ] && grep -q \"Port \${SSH_PORT_NUM}\" \"\$dropin_file\" && ss -tln | grep -qE \":\${SSH_PORT_NUM}\b\"; then
    echo \"SSH daemon is already active on port \${SSH_PORT_NUM}.\"
else
    # On systems with ssh.socket (systemd socket activation), configure socket activation override to target port
    if systemctl list-unit-files 2>/dev/null | grep -q '^ssh\.socket'; then
        systemctl unmask ssh.socket 2>/dev/null || true
        mkdir -p /etc/systemd/system/ssh.socket.d
        cat << EOF_SOCK > /etc/systemd/system/ssh.socket.d/listen.conf
[Socket]
ListenStream=
ListenStream=${target_ssh_port}
EOF_SOCK
        systemctl daemon-reload
        systemctl enable ssh.socket 2>/dev/null || true
        systemctl restart ssh.socket 2>/dev/null || true
    fi

    systemctl daemon-reload
    if systemctl is-active --quiet ssh.service 2>/dev/null || systemctl is-enabled --quiet ssh.service 2>/dev/null; then
        (sleep 1 && systemctl restart ssh.service) >/dev/null 2>&1 &
    elif systemctl is-active --quiet sshd.service 2>/dev/null || systemctl is-enabled --quiet sshd.service 2>/dev/null; then
        (sleep 1 && systemctl restart sshd.service) >/dev/null 2>&1 &
    else
        (sleep 1 && systemctl restart ssh) >/dev/null 2>&1 &
    fi
fi
"
    remote_sudo "$sshd_hardening_script" 30
    log_success "SSH daemon reconfigured on port ${target_ssh_port} with root login disabled."
}

# Verify connectivity on target port
verify_ssh_migrated_connection() {
    local target_ssh_port="${TARGET_SSH_PORT:-${DEFAULT_HARDENED_SSH_PORT:-22222}}"
    local access_user="${1:-$TARGET_USER}"

    log_step "Verifying SSH connectivity on port ${target_ssh_port} for user ${access_user}@${TARGET_HOST}..."

    # Temporarily override port for connectivity check
    local saved_port="$TARGET_PORT"
    local saved_user="$TARGET_USER"
    TARGET_PORT="$target_ssh_port"
    TARGET_USER="$access_user"

    local probe_ok=0
    for attempt in 1 2 3 4 5; do
        if remote_exec "echo 'SSH_PORT_MIGRATION_SUCCESS'" 10 2>/dev/null | grep -q 'SSH_PORT_MIGRATION_SUCCESS'; then
            probe_ok=1
            break
        fi
        sleep 2
    done

    # Restore originals
    TARGET_PORT="$saved_port"
    TARGET_USER="$saved_user"

    if [[ "$probe_ok" -eq 1 ]]; then
        log_success "Verified: Target host accepts SSH connections on port ${target_ssh_port}!"
        return 0
    else
        log_warn "Connection probe on port ${target_ssh_port} did not succeed immediately. Checking fallback..."
        return 1
    fi
}
