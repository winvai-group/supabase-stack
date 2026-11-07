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
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"

configure_target_sshd() {
    local target_ssh_port="${TARGET_SSH_CUSTOM_PORT:-${DEFAULT_HARDENED_SSH_PORT}}"
    local access_user="${1:-$TARGET_USER}"
    local max_auth_tries="${DEFAULT_SSHD_MAX_AUTH_TRIES:-3}"
    local login_grace_time="${DEFAULT_SSHD_LOGIN_GRACE_TIME:-30}"
    local client_alive_interval="${DEFAULT_SSHD_CLIENT_ALIVE_INTERVAL:-300}"
    local client_alive_count_max="${DEFAULT_SSHD_CLIENT_ALIVE_COUNT_MAX:-2}"
    local file_mode_std="${FILE_MODE_STD:-0644}"
    local socket_restart_delay="${DEFAULT_SOCKET_RESTART_DELAY_SEC:-1}"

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
    key_status="$(remote_sudo "$check_key_cmd" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}" || true)"
    if echo "$key_status" | grep -q "LOCKOUT_PREVENTION_FAIL"; then
        die "Safety gate abort: User '${access_user}' does not have authorized SSH keys. Aborting to prevent lockout!"
    fi

    local sshd_hardening_script="
set -Eeuo pipefail

SSH_PORT_NUM='${target_ssh_port}'
MAX_AUTH='${max_auth_tries}'
LOGIN_GRACE='${login_grace_time}'
ALIVE_INTERVAL='${client_alive_interval}'
ALIVE_COUNT='${client_alive_count_max}'
FILE_MODE='${file_mode_std}'
DELAY_SEC='${socket_restart_delay}'

# Ensure sshd drop-in directory exists
mkdir -p /etc/ssh/sshd_config.d

# Ensure /etc/ssh/sshd_config includes drop-ins
if ! grep -qE '^[[:space:]]*Include[[:space:]]+/etc/ssh/sshd_config.d/\*\.conf' /etc/ssh/sshd_config 2>/dev/null; then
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
ListenAddress 0.0.0.0
PermitRootLogin no
PasswordAuthentication no
PubkeyAuthentication yes
KbdInteractiveAuthentication no
MaxAuthTries \${MAX_AUTH}
MaxStartups 100:30:200
MaxSessions 100
LoginGraceTime \${LOGIN_GRACE}
ClientAliveInterval \${ALIVE_INTERVAL}
ClientAliveCountMax \${ALIVE_COUNT}
X11Forwarding no
UseDNS no
EOF
chmod \"\${FILE_MODE}\" \"\$tmp_dropin\"

# Syntax check
if sshd -t -f \"\$tmp_dropin\" >/dev/null 2>&1 || sshd -t >/dev/null 2>&1; then
    mv -f \"\$tmp_dropin\" \"\$dropin_file\"
    chmod \"\${FILE_MODE}\" \"\$dropin_file\"
    chown root:root \"\$dropin_file\"
else
    rm -f \"\$tmp_dropin\"
    echo \"ERROR: sshd syntax check failed for \$dropin_file\" >&2
    exit 1
fi

# 3. Configure systemd service / socket activation with reboot persistence
use_socket_activation=0
if [ -x /usr/lib/systemd/system-generators/sshd-socket-generator ] || systemctl is-active --quiet ssh.socket 2>/dev/null || systemctl is-enabled ssh.socket 2>/dev/null | grep -q '^enabled'; then
    use_socket_activation=1
fi

if [ "\$use_socket_activation" -eq 1 ]; then
    systemctl unmask ssh.socket 2>/dev/null || true
    mkdir -p /etc/systemd/system/ssh.socket.d
    cat << EOF_SOCK > /etc/systemd/system/ssh.socket.d/override.conf
[Socket]
ListenStream=
ListenStream=0.0.0.0:\${SSH_PORT_NUM}
TriggerLimitIntervalSec=0
EOF_SOCK
    systemctl daemon-reload
    systemctl enable ssh.socket 2>/dev/null || true
    (sleep "\$DELAY_SEC" && systemctl restart ssh.socket && systemctl restart ssh.service 2>/dev/null || true) >/dev/null 2>&1 &
else
    # Standalone service mode (Ubuntu 22.04, Debian, RHEL)
    systemctl unmask ssh.socket 2>/dev/null || true
    systemctl daemon-reload
    if systemctl list-unit-files 2>/dev/null | grep -q '^ssh\.service'; then
        systemctl unmask ssh.service 2>/dev/null || true
        systemctl enable ssh.service 2>/dev/null || true
        (sleep "\$DELAY_SEC" && systemctl restart ssh.service) >/dev/null 2>&1 &
    elif systemctl list-unit-files 2>/dev/null | grep -q '^sshd\.service'; then
        systemctl unmask sshd.service 2>/dev/null || true
        systemctl enable sshd.service 2>/dev/null || true
        (sleep "\$DELAY_SEC" && systemctl restart sshd.service) >/dev/null 2>&1 &
    else
        (sleep "\$DELAY_SEC" && systemctl restart ssh) >/dev/null 2>&1 &
    fi
fi
"
    remote_sudo "$sshd_hardening_script" "${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}"
    log_success "SSH daemon reconfigured on port ${target_ssh_port} with root login disabled."
}

# Verify connectivity on target port
verify_ssh_migrated_connection() {
    local target_ssh_port="${TARGET_SSH_CUSTOM_PORT:-${DEFAULT_HARDENED_SSH_PORT}}"
    local access_user="${1:-$TARGET_USER}"
    local retries="${DEFAULT_RETRY_COUNT:-5}"
    local retry_interval="${DEFAULT_RETRY_INTERVAL_SEC:-2}"
    local probe_timeout="${DEFAULT_PROBE_TIMEOUT_SEC:-10}"

    log_step "Verifying SSH connectivity on port ${target_ssh_port} for user ${access_user}@${TARGET_HOST}..."

    # Temporarily override port for connectivity check
    local saved_port="$TARGET_PORT"
    local saved_user="$TARGET_USER"
    TARGET_PORT="$target_ssh_port"
    TARGET_USER="$access_user"

    local probe_ok=0
    for ((attempt=1; attempt<=retries; attempt++)); do
        if remote_exec "echo 'SSH_PORT_MIGRATION_SUCCESS'" "$probe_timeout" 2>/dev/null | grep -q 'SSH_PORT_MIGRATION_SUCCESS'; then
            probe_ok=1
            break
        fi
        sleep "$retry_interval"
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
