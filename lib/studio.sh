#!/usr/bin/env bash
# ==============================================================================
# lib/studio.sh - Supabase Studio credentials retrieval and Windows 11 access
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_STUDIO_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_STUDIO_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"

# Retrieve and display Supabase Studio authentication credentials
show_studio_credentials() {
    log_step "Retrieving Supabase Studio credentials for environment '${TARGET_ENV}' (${TARGET_HOST})"

    local creds_script="
if [ ! -f '${INSTALL_DIR}/.env' ]; then
    echo 'ERROR: Deployment .env file not found at ${INSTALL_DIR}/.env. Run setup first.' >&2
    exit 1
fi
dashboard_user=\$(grep '^DASHBOARD_USERNAME=' '${INSTALL_DIR}/.env' | cut -d= -f2- | tr -d '\r')
dashboard_pass=\$(grep '^DASHBOARD_PASSWORD=' '${INSTALL_DIR}/.env' | cut -d= -f2- | tr -d '\r')
[ -z \"\$dashboard_user\" ] && dashboard_user=\"supabase\"
printf '%s|%s\n' \"\$dashboard_user\" \"\$dashboard_pass\"
"

    local raw_output
    if ! raw_output=$(remote_exec "$creds_script" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}"); then
        die "Failed to retrieve Studio credentials from ${TARGET_HOST}"
    fi

    local user pass
    user=$(echo "$raw_output" | tail -n1 | cut -d'|' -f1)
    pass=$(echo "$raw_output" | tail -n1 | cut -d'|' -f2)

    if [[ -z "$pass" ]]; then
        die "DASHBOARD_PASSWORD is empty in ${TARGET_HOST}:${INSTALL_DIR}/.env"
    fi

    local localhost_alias="${DEFAULT_DEV_LOCALHOST_ALIAS:-dev.localhost}"
    local https_port="${DEFAULT_HTTPS_PORT:-443}"

    cat <<EOF

================================================================================
                    Supabase Studio Access & Credentials
================================================================================
Environment:    ${TARGET_ENV}
Target Host:    ${TARGET_HOST} (Port: ${https_port} / HTTPS)
Studio URL:     https://${TARGET_DOMAIN}/
EOF

    if [[ "$TARGET_ENV" == "dev" ]]; then
        cat <<EOF
Direct IP URL:  https://${TARGET_HOST}/ (Subject to SAN certificate)
EOF
    fi

    cat <<EOF
Username:       ${user}
Password:       ${pass}
================================================================================

Connecting from Windows 11 Browser:
1. Ensure host resolution in C:\\Windows\\System32\\drivers\\etc\\hosts:
   - Automated via PowerShell Script (Run as Administrator):
     powershell.exe -ExecutionPolicy Bypass -File .\\scripts\\Manage-HostsFile.ps1 -Add -IpAddress ${TARGET_HOST} -HostNames ${TARGET_DOMAIN}, ${localhost_alias}
   - Or quick fallback:
     Add-Content -Path "\$env:SystemRoot\\System32\\drivers\\etc\\hosts" -Value "\`n${TARGET_HOST} ${TARGET_DOMAIN} ${localhost_alias}"

2. Navigate to: https://${TARGET_DOMAIN}/
3. In the HTTP Basic Auth dialog, enter:
   Username: ${user}
   Password: ${pass}

EOF
}

# Export Dev Root CA for Windows 11 Trust Store
export_dev_ca() {
    local target_file="${1:-$(dirname "${BASH_SOURCE[0]}")/../config/dev-root-ca.crt}"
    log_step "Exporting Dev Root CA certificate to ${target_file}"

    local remote_ca="${INSTALL_DIR}/volumes/proxy/nginx/certs/live/${TARGET_DOMAIN}/chain.pem"
    local local_dir
    local_dir="$(dirname "$target_file")"
    ensure_dir "$local_dir" "${DIR_MODE_STD:-0755}"

    if remote_exec "[ -f '${remote_ca}' ]" "${DEFAULT_PROBE_TIMEOUT_SEC:-10}"; then
        # Copy from remote host
        local helper_path=""
        if [[ "${TARGET_AUTH_METHOD}" == "password" || -n "${TARGET_JUMP_PASS:-}" ]]; then
            helper_path=$(_build_askpass_helper)
        fi

        local -a scp_opts=(
            -o "StrictHostKeyChecking=no"
            -o "UserKnownHostsFile=/dev/null"
            -o "LogLevel=ERROR"
            -o "ConnectTimeout=${DEFAULT_COMMAND_TIMEOUT_SEC:-15}"
            -P "${TARGET_PORT:-${DEFAULT_SSH_PORT}}"
        )
        if [[ -n "${TARGET_SSH_KEY:-}" && -f "${TARGET_SSH_KEY}" ]]; then
            scp_opts+=(-i "${TARGET_SSH_KEY}")
        fi
        if [[ -n "${TARGET_JUMP_HOST:-}" ]]; then
            scp_opts+=(-J "${TARGET_JUMP_HOST}")
        fi

        if [[ -n "$helper_path" ]]; then
            DISPLAY="${DISPLAY:-:0}" SSH_ASKPASS="$helper_path" SSH_ASKPASS_REQUIRE="force" \
                timeout "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}s" scp "${scp_opts[@]}" "${TARGET_USER}@${TARGET_HOST}:${remote_ca}" "$target_file" < /dev/null || true
        else
            timeout "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}s" scp -o BatchMode=yes "${scp_opts[@]}" "${TARGET_USER}@${TARGET_HOST}:${remote_ca}" "$target_file" < /dev/null || true
        fi
        _cleanup_askpass_helper "$helper_path"

        log_info "Dev Root CA exported to ${target_file}"
        echo ""
        echo "To install CA in Windows 11 Root Certificate Store (Run PowerShell as Admin):"
        echo "Import-Certificate -FilePath \"$(wslpath -w "$target_file" 2>/dev/null || echo "$target_file")\" -CertStoreLocation Cert:\\LocalMachine\\Root"
        echo ""
    else
        log_warn "Remote CA certificate not found on target host. Run setup first."
    fi
}
