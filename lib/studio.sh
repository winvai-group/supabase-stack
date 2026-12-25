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
printf '%s\n%s\n' \"\$dashboard_user\" \"\$dashboard_pass\"
"

    local raw_output
    if ! raw_output=$(remote_exec "$creds_script" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}"); then
        die "Failed to retrieve Studio credentials from ${TARGET_HOST}"
    fi

    local user pass
    # Read username from second-to-last line and password from final line so '|' in passwords is preserved
    user=$(printf '%s\n' "$raw_output" | tail -n2 | head -n1)
    pass=$(printf '%s\n' "$raw_output" | tail -n1)

    if [[ -z "$pass" ]]; then
        die "DASHBOARD_PASSWORD is empty in ${TARGET_HOST}:${INSTALL_DIR}/.env"
    fi

    local localhost_alias="${DEFAULT_DEV_LOCALHOST_ALIAS:-dev.localhost}"
    local https_port="${TARGET_HTTPS_PORT:-${HTTPS_PORT:-${DEFAULT_HTTPS_PORT:-443}}}"
    local port_suffix=""
    if [[ "$https_port" != "${DEFAULT_HTTPS_PORT:-443}" ]]; then
        port_suffix=":${https_port}"
    fi

    cat <<EOF

================================================================================
                    Supabase Studio Access & Credentials
================================================================================
Environment:    ${TARGET_ENV}
Target Host:    ${TARGET_HOST} (Port: ${https_port} / HTTPS)
Studio URL:     https://${TARGET_DOMAIN}${port_suffix}/
EOF

    if [[ "$TARGET_ENV" == "dev" ]]; then
        cat <<EOF
Direct IP URL:  https://${TARGET_HOST}${port_suffix}/ (Subject to SAN certificate)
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

2. Navigate to: https://${TARGET_DOMAIN}${port_suffix}/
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
        if remote_fetch "${remote_ca}" "$target_file" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}"; then
            log_info "Dev Root CA exported to ${target_file}"
            echo ""
            echo "To install CA in Windows 11 Root Certificate Store (Run PowerShell as Admin):"
            echo "Import-Certificate -FilePath \"$(wslpath -w "$target_file" 2>/dev/null || echo "$target_file")\" -CertStoreLocation Cert:\\LocalMachine\\Root"
            echo ""
        else
            log_warn "Failed to fetch remote CA certificate from ${TARGET_HOST}."
        fi
    else
        log_warn "Remote CA certificate not found on target host. Run setup first."
    fi
}
