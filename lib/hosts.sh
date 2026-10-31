#!/usr/bin/env bash
# ==============================================================================
# lib/hosts.sh - /etc/hosts helper for local development domains
# ==============================================================================

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"

show_hosts() {
    local host_ip="$DEV_HOST"
    local domain="$DEV_DOMAIN"

    echo ""
    echo "Add the following line to your local /etc/hosts (or C:\\Windows\\System32\\drivers\\etc\\hosts):"
    echo ""
    printf "%-18s %s dev.localhost\n" "$host_ip" "$domain"
    echo ""
}

apply_hosts() {
    local host_ip="$DEV_HOST"
    local domain="$DEV_DOMAIN"
    local hosts_file="/etc/hosts"

    if [[ ! -w "$hosts_file" && $(id -u) -ne 0 ]]; then
        log_warn "Writing to ${hosts_file} requires root privileges."
        show_hosts
        return 0
    fi

    log_step "Updating ${hosts_file} for ${domain}"
    backup_file "$hosts_file"

    local new_entry="${host_ip} ${domain} dev.localhost"
    if grep -qE "[[:space:]]${domain}([[:space:]]|$)" "$hosts_file"; then
        sed -i.old -E "s|^.*[[:space:]]${domain}([[:space:]]|$).*$|${new_entry}|" "$hosts_file"
        rm -f "${hosts_file}.old"
        log_info "Updated existing entry for ${domain} in ${hosts_file}"
    else
        echo "$new_entry" >> "$hosts_file"
        log_info "Added entry '${new_entry}' to ${hosts_file}"
    fi
}
