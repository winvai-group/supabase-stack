#!/usr/bin/env bash
# ==============================================================================
# services/supabase-exporter.sh - Supabase Stack & Security Metric Exporter
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# Output: Prometheus Textfile Format (/var/lib/node_exporter/textfile_collector/supabase.prom)
# ==============================================================================

set -Eeuo pipefail

# Singleton execution protection
exec 200>/tmp/supabase-exporter.lock
flock -n 200 || exit 0

OUTPUT_DIR="/var/lib/node_exporter/textfile_collector"
TEMP_FILE="${OUTPUT_DIR}/supabase.prom.$$.tmp"
FINAL_FILE="${OUTPUT_DIR}/supabase.prom"
DEFAULT_METRIC_FILE_MODE="0644"

mkdir -p "$OUTPUT_DIR"

{
    echo "# HELP supabase_container_status Status of Supabase Stack containers (1=running, 0=stopped)"
    echo "# TYPE supabase_container_status gauge"

    # Known Supabase stack services
    known_services=(
        "supabase-nginx:nginx"
        "supabase-kong:kong"
        "supabase-envoy:envoy"
        "supabase-auth:auth"
        "supabase-rest:rest"
        "supabase-realtime:realtime"
        "supabase-storage:storage"
        "supabase-imgproxy:imgproxy"
        "supabase-meta:meta"
        "supabase-studio:studio"
        "supabase-db:db"
        "supabase-analytics:analytics"
        "supabase-vector:vector"
        "supabase-pooler:pooler"
    )

    if command -v docker >/dev/null 2>&1 && docker ps -a >/dev/null 2>&1; then
        running_c="$(docker ps --format '{{.Names}}' 2>/dev/null || true)"
        all_c="$(docker ps -a --format '{{.Names}}' 2>/dev/null || true)"

        for entry in "${known_services[@]}"; do
            c_name="${entry%%:*}"
            s_name="${entry#*:}"

            if echo "$running_c" | grep -qw "$c_name"; then
                echo "supabase_container_status{container=\"${c_name}\",service=\"${s_name}\"} 1"
            elif echo "$all_c" | grep -qw "$c_name"; then
                echo "supabase_container_status{container=\"${c_name}\",service=\"${s_name}\"} 0"
            fi
        done
    fi

    # Fail2ban Metrics
    echo "# HELP fail2ban_banned_ips_total Number of currently banned IPs by Fail2ban"
    echo "# TYPE fail2ban_banned_ips_total gauge"
    banned_count=0
    if command -v fail2ban-client >/dev/null 2>&1; then
        jail_list="$(fail2ban-client status 2>/dev/null | grep -i 'Jail list:' | sed -E 's/.*Jail list:[[:space:]]*//' | tr ',' ' ' || true)"
        for jail in $jail_list; do
            curr_b="$(fail2ban-client status "$jail" 2>/dev/null | grep -i 'Currently banned:' | awk -F':' '{print $2}' | tr -d ' \t' || true)"
            if [[ "$curr_b" =~ ^[0-9]+$ ]]; then
                banned_count=$((banned_count + curr_b))
            fi
        done
    fi
    echo "fail2ban_banned_ips_total ${banned_count}"

    # Reboot Required Metric
    echo "# HELP node_reboot_required Flag indicating a system reboot is required (1=yes, 0=no)"
    echo "# TYPE node_reboot_required gauge"
    if [ -f /var/run/reboot-required ]; then
        echo "node_reboot_required 1"
    else
        echo "node_reboot_required 0"
    fi

    # Active SSH Sessions
    echo "# HELP node_ssh_active_sessions Number of active SSH sessions"
    echo "# TYPE node_ssh_active_sessions gauge"
    ssh_sessions=0
    if command -v ps >/dev/null 2>&1; then
        ssh_sessions="$(ps -eo args 2>/dev/null | { grep -c -E '^sshd: [a-zA-Z0-9_\.\-]+ \[priv\]' || true; })"
    fi
    if ! [[ "$ssh_sessions" =~ ^[0-9]+$ ]]; then
        ssh_sessions=0
    fi
    echo "node_ssh_active_sessions ${ssh_sessions}"

} > "$TEMP_FILE"

mv -f "$TEMP_FILE" "$FINAL_FILE"
chmod "$DEFAULT_METRIC_FILE_MODE" "$FINAL_FILE" 2>/dev/null || true
