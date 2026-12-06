#!/usr/bin/env bash
# ==============================================================================
# lib/port_guard.sh - Edge Proxy Port Conflict Preflight & Policy Enforcement
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================
# Inspects target HTTP/HTTPS listener sockets before starting supabase-nginx.
# Strictly host-neutral by default (PORT_CONFLICT_POLICY="fail"): aborts with
# actionable PID/process diagnostics on external conflicts while permitting
# idempotent re-runs when supabase-nginx already owns the target ports.
# Supports opt-in "stop-host-nginx" policy exclusively for systemd nginx.service.
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_PORT_GUARD_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_PORT_GUARD_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"

# Inspect target host for non-Supabase listeners on HTTP_PORT / HTTPS_PORT.
# Outputs one line per conflicting socket:
#   CONFLICT|<port>|<process>|<pid>|<nginx_service_state>
inspect_port_conflicts() {
    local http_port="${1:-${TARGET_HTTP_PORT:-${HTTP_PORT:-${DEFAULT_HTTP_PORT}}}}"
    local https_port="${2:-${TARGET_HTTPS_PORT:-${HTTPS_PORT:-${DEFAULT_HTTPS_PORT}}}}"
    local bind_addr="${3:-${TARGET_PROXY_BIND_ADDR:-${PROXY_BIND_ADDR:-${DEFAULT_PROXY_BIND_ADDR}}}}"
    local any_ip="${DEFAULT_ANY_IP:-0.0.0.0}"

    local inspect_script
    inspect_script="
set -Eeuo pipefail
HTTP_P='${http_port}'
HTTPS_P='${https_port}'
BIND_ADDR='${bind_addr}'
ANY_IP='${any_ip}'

# Detect ports already mapped to running supabase-nginx container (idempotent re-runs)
nginx_cid=''
nginx_mapped_ports=' '
if command -v docker >/dev/null 2>&1; then
    nginx_cid=\$(docker ps -q --filter 'name=^supabase-nginx\$' 2>/dev/null | head -n1 || true)
    if [ -n \"\$nginx_cid\" ]; then
        mapped=\$(docker port \"\$nginx_cid\" 2>/dev/null | sed -nE 's|.*:([0-9]+)\$|\\1|p' | sort -u | tr '\n' ' ' || true)
        nginx_mapped_ports=\" \${mapped}\"
    fi
fi

nginx_svc_state='inactive'
if command -v systemctl >/dev/null 2>&1; then
    if systemctl is-active --quiet nginx.service 2>/dev/null; then
        nginx_svc_state='active'
    fi
fi

ss_out=''
sock_tool='ss'
if command -v ss >/dev/null 2>&1; then
    ss_out=\$(ss -tulpn 2>/dev/null || true)
elif command -v netstat >/dev/null 2>&1; then
    sock_tool='netstat'
    ss_out=\$(netstat -tulpn 2>/dev/null || true)
fi

if [ -z \"\$ss_out\" ]; then
    exit 0
fi

for target_port in \"\$HTTP_P\" \"\$HTTPS_P\"; do
    # Match lines where local address column ends with :<target_port>
    matches=\$(printf '%s\n' \"\$ss_out\" | awk -v p=\"\$target_port\" -v b=\"\$BIND_ADDR\" -v any=\"\$ANY_IP\" -v tool=\"\$sock_tool\" '
        \$1 ~ /^(tcp|udp)/ {
            local_addr = (tool == \"netstat\") ? \$4 : \$5
            if (local_addr == \"\" || local_addr !~ (\":\" p \"\$\")) next
            host_part = local_addr
            sub(\":\" p \"\$\", \"\", host_part)
            gsub(/^\\[|\\]\$/, \"\", host_part)
            sub(/%.*\$/, \"\", host_part)
            # Conflict if either target bind_addr or listener is wildcard, or host_part matches bind_addr
            if (b == any || b == \"::\" || host_part == any || host_part == \"*\" || host_part == \"::\" || host_part == \"\" || host_part == b) {
                print \$0
            }
        }
    ' || true)

    [ -z \"\$matches\" ] && continue

    # Ignore docker-proxy if supabase-nginx already owns this port
    case \"\$nginx_mapped_ports\" in
        *\" \${target_port} \"*)
            non_docker=\$(printf '%s\n' \"\$matches\" | grep -vE 'docker-proxy|rootlesskit' || true)
            if [ -z \"\$non_docker\" ]; then
                continue
            fi
            matches=\"\$non_docker\"
            ;;
    esac

    # Extract first external process name and PID from ss users:(('proc',pid=123,...)) or netstat <pid>/<proc>
    first_line=\$(printf '%s\n' \"\$matches\" | head -n1)
    if [ \"\$sock_tool\" = 'netstat' ]; then
        pid_prog=\$(printf '%s\n' \"\$first_line\" | awk '{print \$NF}')
        pid_num=\$(printf '%s\n' \"\$pid_prog\" | sed -nE 's|^([0-9]+)/.*|\\1|p')
        proc_name=\$(printf '%s\n' \"\$pid_prog\" | sed -nE 's|^[0-9]+/([^:[:space:]]+).*|\\1|p')
    else
        proc_name=\$(printf '%s\n' \"\$first_line\" | sed -nE 's/.*users:\\(\\(\"([^\"]+)\".*/\\1/p' | head -n1)
        pid_num=\$(printf '%s\n' \"\$first_line\" | sed -nE 's/.*pid=([0-9]+).*/\\1/p' | head -n1)
    fi
    [ -z \"\$proc_name\" ] && proc_name='unknown'
    [ -z \"\$pid_num\" ] && pid_num='0'

    printf 'CONFLICT|%s|%s|%s|%s\n' \"\$target_port\" \"\$proc_name\" \"\$pid_num\" \"\$nginx_svc_state\"
    if [ \"\$HTTP_P\" = \"\$HTTPS_P\" ]; then
        break
    fi
done
"

    remote_sudo "$inspect_script" "${DEFAULT_COMMAND_TIMEOUT_SEC:-30}"
}

# Enforce PORT_CONFLICT_POLICY before starting supabase-nginx.
# Aborts on any external conflict when policy is "fail" (default), or stops and
# disables host nginx.service when policy is "stop-host-nginx" and nginx owns
# all conflicting ports.
check_and_resolve_port_conflicts() {
    local http_port="${TARGET_HTTP_PORT:-${HTTP_PORT:-${DEFAULT_HTTP_PORT}}}"
    local https_port="${TARGET_HTTPS_PORT:-${HTTPS_PORT:-${DEFAULT_HTTPS_PORT}}}"
    local bind_addr="${TARGET_PROXY_BIND_ADDR:-${PROXY_BIND_ADDR:-${DEFAULT_PROXY_BIND_ADDR}}}"
    local policy="${TARGET_PORT_CONFLICT_POLICY:-${PORT_CONFLICT_POLICY:-${DEFAULT_PORT_CONFLICT_POLICY}}}"
    local delay_sec="${DEFAULT_SOCKET_RESTART_DELAY_SEC:-1}"

    log_step "Checking target host port availability (${bind_addr}:${http_port}, ${bind_addr}:${https_port}; policy=${policy})"

    local raw_conflicts
    raw_conflicts=$(inspect_port_conflicts "$http_port" "$https_port" "$bind_addr" || true)

    local -a conflicts=()
    local line
    while IFS= read -r line; do
        [[ "$line" == CONFLICT\|* ]] && conflicts+=("$line")
    done <<<"$raw_conflicts"

    if [[ ${#conflicts[@]} -eq 0 ]]; then
        log_info "Target proxy ports ${http_port}/${https_port} are clear for supabase-nginx."
        return 0
    fi

    local all_host_nginx=1
    local diag_lines=""
    local c_port c_proc c_pid c_svc
    for line in "${conflicts[@]}"; do
        IFS='|' read -r _ c_port c_proc c_pid c_svc <<<"$line"
        diag_lines+="  - Port ${c_port} (${bind_addr}) is occupied by process '${c_proc}' (PID ${c_pid}, nginx.service=${c_svc})"$'\n'
        if [[ "$c_proc" != "nginx" || "$c_svc" != "active" ]]; then
            all_host_nginx=0
        fi
    done

    if [[ "$policy" == "stop-host-nginx" && "$all_host_nginx" -eq 1 ]]; then
        log_warn "Host nginx.service occupies port(s) ${http_port}/${https_port}. Applying PORT_CONFLICT_POLICY='stop-host-nginx'..."
        remote_sudo "systemctl disable --now nginx.service 2>/dev/null || { systemctl stop nginx.service || true; systemctl disable nginx.service || true; }" "${DEFAULT_COMMAND_TIMEOUT_SEC:-30}"
        sleep "$delay_sec"

        local remaining_raw
        remaining_raw=$(inspect_port_conflicts "$http_port" "$https_port" "$bind_addr" || true)
        if grep -q '^CONFLICT|' <<<"$remaining_raw"; then
            log_error "Ports remain occupied after stopping nginx.service:"
            printf '%s\n' "$remaining_raw" | grep '^CONFLICT|' >&2
            die "Failed to clear ports ${http_port}/${https_port} after disabling nginx.service."
        fi
        log_success "Host nginx.service stopped and disabled; ports ${http_port}/${https_port} are now free."
        return 0
    fi

    log_error "Port conflict detected on ${TARGET_HOST:-target}:"
    printf '%s' "$diag_lines" >&2
    if [[ "$policy" == "stop-host-nginx" && "$all_host_nginx" -eq 0 ]]; then
        log_error "PORT_CONFLICT_POLICY='stop-host-nginx' will NOT terminate non-nginx processes."
    fi
    cat >&2 <<EOF

Remediation options:
  1. Stop and disable the conflicting host service on ${TARGET_HOST:-target} (e.g. 'sudo systemctl disable --now <service>').
  2. If host nginx.service owns the port and you want Supabase Stack to take over ports ${http_port}/${https_port},
     set PORT_CONFLICT_POLICY="stop-host-nginx" in config/supabase-stack.conf.
  3. To run alongside an existing reverse proxy, set custom HTTP_PORT / HTTPS_PORT / PROXY_BIND_ADDR
     in config/supabase-stack.conf (e.g. PROXY_BIND_ADDR="127.0.0.1" or HTTP_PORT="8080" HTTPS_PORT="8443").
EOF
    die "Aborting deployment before 'docker compose up' due to port conflict (policy=${policy})."
}
