#!/usr/bin/env bash
# ==============================================================================
# lib/hosts.sh - /etc/hosts & Windows 11 hosts helper for local dev domains
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_HOSTS_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_HOSTS_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"

show_hosts() {
    local host_ip="${TARGET_HOST:-${DEV_HOST:-${DEFAULT_LOOPBACK_IP}}}"
    local domain="${TARGET_DOMAIN:-${DEV_DOMAIN:-dev.supabase.local}}"
    local localhost_alias="${DEFAULT_DEV_LOCALHOST_ALIAS:-dev.localhost}"

    echo ""
    echo "================================================================================"
    echo "                      Domain Resolution Configuration"
    echo "================================================================================"
    echo ""
    echo "1. Linux / WSL / macOS (/etc/hosts):"
    printf "   %-18s %s %s\n" "$host_ip" "$domain" "$localhost_alias"
    echo ""
    printf '%s\n' "2. Windows 11 (C:\\Windows\\System32\\drivers\\etc\\hosts):"
    printf "   %-18s %s %s\n" "$host_ip" "$domain" "$localhost_alias"
    echo ""
    echo "Quick Windows 11 Setup (Run PowerShell as Administrator):"
    printf '%s\n' "   Add-Content -Path \"\$env:SystemRoot\\System32\\drivers\\etc\\hosts\" -Value \"\`n${host_ip} ${domain} ${localhost_alias}\""
    echo ""
    echo "================================================================================"
}

show_windows_hosts() {
    local host_ip="${TARGET_HOST:-${DEV_HOST:-${DEFAULT_LOOPBACK_IP}}}"
    local domain="${TARGET_DOMAIN:-${DEV_DOMAIN:-dev.supabase.local}}"
    local localhost_alias="${DEFAULT_DEV_LOCALHOST_ALIAS:-dev.localhost}"
    local https_port="${DEFAULT_HTTPS_PORT:-443}"

    cat <<EOF

================================================================================
             Windows 11 Hosts Configuration for Supabase Studio
================================================================================
Target Host: ${host_ip}
Domain:      ${domain} (and ${localhost_alias})
Hosts File:  C:\\Windows\\System32\\drivers\\etc\\hosts

1. Automated Management via PowerShell Script (Run PowerShell as Administrator):
   - Add / Update domain mapping (with automated pre-modification backup):
     powershell.exe -ExecutionPolicy Bypass -File .\\scripts\\Manage-HostsFile.ps1 -Add -IpAddress ${host_ip} -HostNames ${domain}, ${localhost_alias}

   - Cancel / Remove domain mapping (with pre-modification backup):
     powershell.exe -ExecutionPolicy Bypass -File .\\scripts\\Manage-HostsFile.ps1 -Remove -HostNames ${domain}, ${localhost_alias}

   - Restore hosts file from latest backup:
     powershell.exe -ExecutionPolicy Bypass -File .\\scripts\\Manage-HostsFile.ps1 -Restore

2. Quick One-Line Fallback (Run PowerShell as Administrator):
   Add-Content -Path "\$env:SystemRoot\\System32\\drivers\\etc\\hosts" -Value "\`n${host_ip} ${domain} ${localhost_alias}"

3. Verification (PowerShell or Command Prompt):
   Test-NetConnection -ComputerName ${domain} -Port ${https_port}

After adding the entry, open your browser to:
   https://${domain}/
================================================================================

EOF
}

apply_hosts() {
    local host_ip="${TARGET_HOST:-${DEV_HOST:-${DEFAULT_LOOPBACK_IP}}}"
    local domain="${TARGET_DOMAIN:-${DEV_DOMAIN:-dev.supabase.local}}"
    local localhost_alias="${DEFAULT_DEV_LOCALHOST_ALIAS:-dev.localhost}"
    local hosts_file="/etc/hosts"

    if [[ ! -w "$hosts_file" && $(id -u) -ne 0 ]]; then
        log_warn "Writing to ${hosts_file} requires root privileges."
        show_hosts
        return 0
    fi

    log_step "Updating ${hosts_file} for ${domain}"
    backup_file "$hosts_file"

    local new_entry="${host_ip} ${domain} ${localhost_alias}"
    if grep -qE "[[:space:]]${domain}([[:space:]]|$)" "$hosts_file"; then
        sed -i.old -E "s|^.*[[:space:]]${domain}([[:space:]]|$).*$|${new_entry}|" "$hosts_file"
        rm -f "${hosts_file}.old"
        log_info "Updated existing entry for ${domain} in ${hosts_file}"
    else
        echo "$new_entry" >>"$hosts_file"
        log_info "Added entry '${new_entry}' to ${hosts_file}"
    fi
}
