#!/usr/bin/env bash
# ==============================================================================
# lib/ssh.sh - Remote SSH and SCP execution abstraction with timeouts
# ==============================================================================

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"

# Check if askpass helper is required
_needs_askpass() {
    if [[ "${TARGET_AUTH_METHOD:-}" == "key" ]]; then
        return 1
    fi
    if [[ "${TARGET_AUTH_METHOD:-}" == "password" || "${TARGET_AUTH_METHOD:-}" == "both" || "${TARGET_AUTH_METHOD:-}" == "key+password" ]]; then
        return 0
    fi
    if [[ -n "${TARGET_PASS:-}" ]]; then
        return 0
    fi
    return 1
}

# Build ephemeral askpass helper script
_build_askpass_helper() {
    local helper_dir
    helper_dir=$(mktemp -d /tmp/supa_askpass_XXXXXX)
    chmod 0700 "$helper_dir"
    local helper_path="${helper_dir}/askpass.sh"

    local jump_ip="${TARGET_JUMP_HOST#*@}"
    jump_ip="${jump_ip%:*}"

    cat <<EOF > "$helper_path"
#!/bin/sh
prompt="\$1"
if [ -n "${jump_ip}" ] && echo "\$prompt" | grep -q "${jump_ip}"; then
    printf '%s\n' "${TARGET_JUMP_PASS}"
elif [ -n "${TARGET_HOST}" ] && echo "\$prompt" | grep -q "${TARGET_HOST}"; then
    printf '%s\n' "${TARGET_PASS}"
else
    printf '%s\n' "${TARGET_PASS:-${TARGET_JUMP_PASS}}"
fi
EOF
    chmod 0700 "$helper_path"
    echo "$helper_path"
}

# Cleanup askpass helper script
_cleanup_askpass_helper() {
    local helper_path="$1"
    if [[ -n "$helper_path" && -f "$helper_path" ]]; then
        local helper_dir
        helper_dir=$(dirname "$helper_path")
        rm -rf "$helper_dir"
    fi
}

# Build common SSH options
_build_ssh_opts() {
    local -a opts=(
        -o "StrictHostKeyChecking=no"
        -o "UserKnownHostsFile=/dev/null"
        -o "LogLevel=ERROR"
        -o "ConnectTimeout=${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}"
        -o "ServerAliveInterval=${DEFAULT_PROBE_TIMEOUT_SEC:-10}"
        -o "ServerAliveCountMax=${DEFAULT_SSHD_CLIENT_ALIVE_COUNT_MAX:-3}"
        -o "KexAlgorithms=curve25519-sha256,diffie-hellman-group-exchange-sha256,diffie-hellman-group14-sha256"
        -o "Ciphers=chacha20-poly1305@openssh.com,aes256-gcm@openssh.com,aes128-gcm@openssh.com"
        -o "ControlMaster=no"
        -p "${TARGET_PORT:-${DEFAULT_SSH_PORT}}"
    )

    if [[ -n "${TARGET_SSH_KEY:-}" && -f "${TARGET_SSH_KEY}" ]]; then
        opts+=(-i "${TARGET_SSH_KEY}")
    fi

    if [[ -n "${TARGET_JUMP_HOST:-}" ]]; then
        opts+=(-J "${TARGET_JUMP_HOST}")
    fi

    echo "${opts[@]}"
}

# Execute remote command over SSH with strict anti-hang guarantees
remote_exec() {
    local cmd="$1"
    local timeout_secs="${2:-$DEFAULT_SSH_TIMEOUT}"

    local helper_path=""
    if _needs_askpass; then
        helper_path=$(_build_askpass_helper)
    fi

    local ssh_opts
    read -r -a ssh_opts <<< "$(_build_ssh_opts)"

    local exit_code=0
    if [[ -n "$helper_path" ]]; then
        DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
            timeout "${timeout_secs}s" ssh "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" < /dev/null || exit_code=$?
    else
        timeout "${timeout_secs}s" ssh -o BatchMode=yes "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" < /dev/null || exit_code=$?
    fi

    _cleanup_askpass_helper "$helper_path"
    return "$exit_code"
}

# Copy files to remote host via SCP with strict anti-hang guarantees
remote_copy() {
    local src="$1"
    local dest="$2"
    local timeout_secs="${3:-${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}}"

    # Fast and reliable streaming for single files
    if [[ -f "$src" ]]; then
        if cat "$src" | remote_stream_in "cat > '${dest}'" "$timeout_secs"; then
            return 0
        fi
    fi

    local helper_path=""
    if _needs_askpass; then
        helper_path=$(_build_askpass_helper)
    fi

    local -a scp_opts=(
        -o "StrictHostKeyChecking=no"
        -o "UserKnownHostsFile=/dev/null"
        -o "LogLevel=ERROR"
        -o "ConnectTimeout=${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}"
        -o "ServerAliveInterval=${DEFAULT_PROBE_TIMEOUT_SEC:-10}"
        -o "ServerAliveCountMax=${DEFAULT_SSHD_CLIENT_ALIVE_COUNT_MAX:-3}"
        -o "KexAlgorithms=curve25519-sha256,diffie-hellman-group-exchange-sha256,diffie-hellman-group14-sha256"
        -o "Ciphers=chacha20-poly1305@openssh.com,aes256-gcm@openssh.com,aes128-gcm@openssh.com"
        -o "ControlMaster=no"
        -P "${TARGET_PORT:-${DEFAULT_SSH_PORT}}"
    )

    if [[ -n "${TARGET_SSH_KEY:-}" && -f "${TARGET_SSH_KEY}" ]]; then
        scp_opts+=(-i "${TARGET_SSH_KEY}")
    fi

    if [[ -n "${TARGET_JUMP_HOST:-}" ]]; then
        scp_opts+=(-J "${TARGET_JUMP_HOST}")
    fi

    local exit_code=0
    if [[ -n "$helper_path" ]]; then
        DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
            timeout "${timeout_secs}s" scp -r "${scp_opts[@]}" "$src" "${TARGET_USER}@${TARGET_HOST}:${dest}" < /dev/null || exit_code=$?
    else
        timeout "${timeout_secs}s" scp -r -o BatchMode=yes "${scp_opts[@]}" "$src" "${TARGET_USER}@${TARGET_HOST}:${dest}" < /dev/null || exit_code=$?
    fi

    _cleanup_askpass_helper "$helper_path"
    return "$exit_code"
}

# Fetch files from remote host via SCP with strict anti-hang guarantees
remote_fetch() {
    local src="$1"
    local dest="$2"
    local timeout_secs="${3:-${DEFAULT_HARDEN_TIMEOUT_SEC:-60}}"

    # Fast and reliable streaming for single files
    if remote_stream_out "cat '${src}' 2>/dev/null" "$timeout_secs" > "$dest"; then
        if [[ -s "$dest" ]]; then
            return 0
        fi
    fi

    local helper_path=""
    if _needs_askpass; then
        helper_path=$(_build_askpass_helper)
    fi

    local -a scp_opts=(
        -o "StrictHostKeyChecking=no"
        -o "UserKnownHostsFile=/dev/null"
        -o "LogLevel=ERROR"
        -o "ConnectTimeout=${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}"
        -o "ServerAliveInterval=${DEFAULT_PROBE_TIMEOUT_SEC:-10}"
        -o "ServerAliveCountMax=${DEFAULT_SSHD_CLIENT_ALIVE_COUNT_MAX:-3}"
        -o "KexAlgorithms=curve25519-sha256,diffie-hellman-group-exchange-sha256,diffie-hellman-group14-sha256"
        -o "Ciphers=chacha20-poly1305@openssh.com,aes256-gcm@openssh.com,aes128-gcm@openssh.com"
        -o "ControlMaster=no"
        -P "${TARGET_PORT:-${DEFAULT_SSH_PORT}}"
    )

    if [[ -n "${TARGET_SSH_KEY:-}" && -f "${TARGET_SSH_KEY}" ]]; then
        scp_opts+=(-i "${TARGET_SSH_KEY}")
    fi

    if [[ -n "${TARGET_JUMP_HOST:-}" ]]; then
        scp_opts+=(-J "${TARGET_JUMP_HOST}")
    fi

    local exit_code=0
    if [[ -n "$helper_path" ]]; then
        DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
            timeout "${timeout_secs}s" scp -r "${scp_opts[@]}" "${TARGET_USER}@${TARGET_HOST}:${src}" "$dest" < /dev/null || exit_code=$?
    else
        timeout "${timeout_secs}s" scp -r -o BatchMode=yes "${scp_opts[@]}" "${TARGET_USER}@${TARGET_HOST}:${src}" "$dest" < /dev/null || exit_code=$?
    fi

    _cleanup_askpass_helper "$helper_path"
    return "$exit_code"
}

# Stream stdin to remote command over SSH
remote_stream_in() {
    local cmd="$1"
    local timeout_secs="${2:-${DEFAULT_EXTENDED_TIMEOUT_SEC:-300}}"

    local helper_path=""
    if _needs_askpass; then
        helper_path=$(_build_askpass_helper)
    fi

    local -a ssh_opts
    read -ra ssh_opts < <(_build_ssh_opts)

    local exit_code=0
    if [[ -n "$helper_path" ]]; then
        DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
            timeout "${timeout_secs}s" ssh "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" || exit_code=$?
    else
        timeout "${timeout_secs}s" ssh -o BatchMode=yes "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" || exit_code=$?
    fi

    _cleanup_askpass_helper "$helper_path"
    return "$exit_code"
}

# Stream stdout from remote command over SSH
remote_stream_out() {
    local cmd="$1"
    local timeout_secs="${2:-${DEFAULT_EXTENDED_TIMEOUT_SEC:-300}}"

    local helper_path=""
    if _needs_askpass; then
        helper_path=$(_build_askpass_helper)
    fi

    local -a ssh_opts
    read -ra ssh_opts < <(_build_ssh_opts)

    local exit_code=0
    if [[ -n "$helper_path" ]]; then
        DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
            timeout "${timeout_secs}s" ssh "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" < /dev/null || exit_code=$?
    else
        timeout "${timeout_secs}s" ssh -o BatchMode=yes "${ssh_opts[@]}" "${TARGET_USER}@${TARGET_HOST}" "$cmd" < /dev/null || exit_code=$?
    fi

    _cleanup_askpass_helper "$helper_path"
    return "$exit_code"
}

# Run command with sudo privileges on remote host
remote_sudo() {
    local cmd="$1"
    local timeout_secs="${2:-$DEFAULT_SSH_TIMEOUT}"

    local b64_cmd
    b64_cmd=$(printf '%s' "$cmd" | base64 | tr -d '\r\n')

    if [[ "${TARGET_USER}" == "root" ]]; then
        remote_exec "bash -c \"\$(echo '${b64_cmd}' | base64 -d)\"" "$timeout_secs"
    elif [[ -n "${TARGET_SUDO_PASS:-}" ]]; then
        remote_exec "echo '${TARGET_SUDO_PASS}' | sudo -S bash -c \"\$(echo '${b64_cmd}' | base64 -d)\"" "$timeout_secs"
    else
        remote_exec "sudo bash -c \"\$(echo '${b64_cmd}' | base64 -d)\"" "$timeout_secs"
    fi
}
