#!/usr/bin/env bash
# ==============================================================================
# lib/verify.sh - Automated health check, security hygiene & integration gate
# ==============================================================================

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"
# shellcheck source=lib/docker_perimeter.sh
source "$(dirname "${BASH_SOURCE[0]}")/docker_perimeter.sh"

verify_stack_health() {
    log_step "Running strict verification gate for environment '${TARGET_ENV}' on ${TARGET_HOST}"

    local https_port="${TARGET_HTTPS_PORT:-${HTTPS_PORT:-${DEFAULT_HTTPS_PORT:-443}}}"
    local tpl_port="${DEFAULT_TEMPLATES_PORT:-8088}"
    local vector_port="${DEFAULT_VECTOR_PORT:-9001}"
    local analytics_port="${DEFAULT_ANALYTICS_PORT:-4000}"
    local mcp_port="${DEFAULT_KONG_HTTP_PORT:-8000}"
    local loopback_ip="${DEFAULT_LOOPBACK_IP:-127.0.0.1}"
    local any_ip="${DEFAULT_ANY_IP:-0.0.0.0}"
    local bind_addr="${TARGET_PROXY_BIND_ADDR:-${PROXY_BIND_ADDR:-${any_ip}}}"
    local probe_ip="${loopback_ip}"
    if [[ -n "$bind_addr" && "$bind_addr" != "$any_ip" ]]; then
        probe_ip="$bind_addr"
    fi
    local file_mode_sec="${FILE_MODE_SECURE:-0600}"
    local expected_stat_mode="${file_mode_sec#0}"
    local http_ok="${HTTP_STATUS_OK:-200}"
    local http_forbidden="${HTTP_STATUS_FORBIDDEN:-403}"
    local enable_s3="${ENABLE_S3_PROTOCOL:-true}"
    local enable_email="${ENABLE_CUSTOM_EMAIL:-true}"
    local remove_su="${REMOVE_SUPERUSER:-true}"
    local mcp_mode="${TARGET_MCP_MODE:-${DEFAULT_MCP_MODE}}"
    local ssl_mode="${TARGET_SSL_MODE:-self-signed}"
    local disable_ipv6="${DISABLE_IPV6:-false}"
    local compose_overrides="${COMPOSE_OVERRIDES-logs:nginx}"

    local has_logs="false"
    case ":${compose_overrides}:" in
        *:logs:*) has_logs="true" ;;
    esac

    # shellcheck disable=SC2016
    local verify_script='
set -uo pipefail
cd "'"${INSTALL_DIR}"'"
failures=0
domain="'"${TARGET_DOMAIN}"'"; https_port="'"${https_port}"'"
tpl_port="'"${tpl_port}"'"; vector_port="'"${vector_port}"'"; analytics_port="'"${analytics_port}"'"
mcp_port="'"${mcp_port}"'"; loopback="'"${loopback_ip}"'"; probe_ip="'"${probe_ip}"'"
code_ok="'"${http_ok}"'"; code_forbidden="'"${http_forbidden}"'"; expected_mode="'"${expected_stat_mode}"'"
enable_s3="'"${enable_s3}"'"; enable_email="'"${enable_email}"'"; remove_su="'"${remove_su}"'"
mcp_mode="'"${mcp_mode}"'"; ssl_mode="'"${ssl_mode}"'"; has_logs="'"${has_logs}"'"; disable_ipv6="'"${disable_ipv6}"'"

echo "=== 1. Container Health & Status ==="
docker compose ps --format "table {{.Service}}\t{{.Status}}\t{{.Ports}}" || true
ps_json=$(docker compose ps --all --format json 2>/dev/null || true)
if [ -z "$ps_json" ]; then
    echo "[FAIL] docker compose ps returned no containers" >&2
    failures=$((failures + 1))
else
    if python3 - "$ps_json" << '\''EOF_PS'\''
import json, sys
raw = sys.argv[1].strip()
items = []
if raw.startswith("["):
    items = json.loads(raw)
else:
    for line in raw.splitlines():
        line = line.strip()
        if line:
            items.append(json.loads(line))
if not items:
    print("No services found", file=sys.stderr)
    sys.exit(1)
bad = []
for svc in items:
    name = svc.get("Service") or svc.get("Name") or "unknown"
    state = (svc.get("State") or "").lower()
    health = (svc.get("Health") or "").lower()
    exit_code = svc.get("ExitCode", 0)
    if name == "minio-createbucket" and state == "exited" and exit_code == 0:
        continue
    if state != "running":
        bad.append(f"{name} (state={state}, exit={exit_code})")
    elif health and health != "healthy":
        bad.append(f"{name} (health={health})")
if bad:
    print("Unhealthy/stopped services: " + ", ".join(bad), file=sys.stderr)
    sys.exit(1)
EOF_PS
    then
        echo "[PASS] All stack containers are running and healthy"
    else
        echo "[FAIL] One or more containers are not running/healthy" >&2
        failures=$((failures + 1))
    fi
fi

echo ""
echo "=== 2. File Security & Artifact Hygiene ==="
if [ ! -f .env ]; then
    echo "[FAIL] .env file missing in '"${INSTALL_DIR}"'" >&2
    failures=$((failures + 1))
else
    env_mode=$(stat -c "%a" .env 2>/dev/null || echo "000")
    if [ "$env_mode" = "$expected_mode" ]; then
        echo "[PASS] .env permissions are ${env_mode}"
    else
        echo "[FAIL] .env permissions are ${env_mode} (expected ${expected_mode})" >&2
        failures=$((failures + 1))
    fi
fi

if [ -e .env.old ] || [ -e docker-compose.yml.old ]; then
    echo "[FAIL] Stale .old artifact found (.env.old or docker-compose.yml.old)" >&2
    failures=$((failures + 1))
else
    echo "[PASS] No leftover .env.old or docker-compose.yml.old artifacts"
fi

bak_bad=0
for bak in .env.bak.*; do
    [ -e "$bak" ] || continue
    bak_mode=$(stat -c "%a" "$bak" 2>/dev/null || echo "000")
    if [ "$bak_mode" != "$expected_mode" ]; then
        echo "[FAIL] Backup ${bak} has permissions ${bak_mode} (expected ${expected_mode})" >&2
        failures=$((failures + 1))
        bak_bad=1
    fi
done
[ "$bak_bad" -eq 0 ] && echo "[PASS] All .env.bak.* files have mode ${expected_mode} (or none present)"

if [ "$ssl_mode" = "self-signed" ]; then
    priv_key="volumes/proxy/nginx/certs/live/${domain}/privkey.pem"
    if [ -f "$priv_key" ]; then
        pk_mode=$(stat -c "%a" "$priv_key" 2>/dev/null || echo "000")
        if [ "$pk_mode" = "$expected_mode" ]; then
            echo "[PASS] Self-signed TLS privkey.pem mode is ${pk_mode}"
        else
            echo "[FAIL] Self-signed TLS privkey.pem mode is ${pk_mode} (expected ${expected_mode})" >&2
            failures=$((failures + 1))
        fi
    else
        echo "[FAIL] Self-signed TLS privkey.pem not found at ${priv_key}" >&2
        failures=$((failures + 1))
    fi
fi

echo ""
echo "=== 3. HTTPS & API Gateways ==="
for _ek in ANON_KEY SERVICE_ROLE_KEY SUPABASE_SECRET_KEY JWT_KEYS S3_PROTOCOL_ACCESS_KEY_ID S3_PROTOCOL_ACCESS_KEY_SECRET DASHBOARD_USERNAME DASHBOARD_PASSWORD; do
    _ev=$(grep "^${_ek}=" .env 2>/dev/null | head -n1 | cut -d= -f2- | tr -d "\r" || true)
    _ev=$(printf "%s" "$_ev" | sed -E "s/^(['\''\"])(.*)\1$/\2/")
    printf -v "env_${_ek}" "%s" "$_ev"
done
anon_key="${env_ANON_KEY}"; service_key="${env_SERVICE_ROLE_KEY}"; secret_key="${env_SUPABASE_SECRET_KEY}"
jwt_keys="${env_JWT_KEYS}"; s3_key_id="${env_S3_PROTOCOL_ACCESS_KEY_ID}"; s3_key_sec="${env_S3_PROTOCOL_ACCESS_KEY_SECRET}"
dashboard_user="${env_DASHBOARD_USERNAME}"; dashboard_pass="${env_DASHBOARD_PASSWORD}"

# Build strict TLS curl arguments (never use -k; self-signed dev validates against Dev CA)
curl_cfg_escape() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//$'\''\r'\''/}"
    s="${s//$'\''\n'\''/}"
    s="${s//$'\''\t'\''/\\t}"
    printf "%s" "$s"
}
curl_tls_args=()
if [ "$ssl_mode" = "self-signed" ]; then
    dev_ca_file="volumes/proxy/nginx/certs/live/${domain}/chain.pem"
    [ -f "$dev_ca_file" ] && curl_tls_args=(--cacert "$dev_ca_file") || { echo "[FAIL] Dev CA certificate not found at ${dev_ca_file}; refusing insecure TLS bypass" >&2; failures=$((failures + 1)); }
fi

# 3.1 Studio via HTTPS (credentials escaped & passed via curl -K - on stdin, never argv)
studio_code=$(printf "user = \"%s:%s\"\n" "$(curl_cfg_escape "$dashboard_user")" "$(curl_cfg_escape "$dashboard_pass")" | \
    curl -s --max-time 10 --connect-timeout 5 -o /dev/null -w "%{http_code}" -K - "${curl_tls_args[@]}" --resolve "${domain}:${https_port}:${probe_ip}" "https://${domain}:${https_port}/" || true)
[ -n "$studio_code" ] || studio_code="000"
[ "$studio_code" = "$code_ok" ] || [ "$studio_code" = "307" ] && echo "[PASS] Supabase Studio (HTTPS): HTTP ${studio_code}" || { echo "[FAIL] Supabase Studio (HTTPS) returned HTTP ${studio_code} (expected 200 or 307)" >&2; failures=$((failures + 1)); }

# 3.2 GoTrue Auth via HTTPS
esc_anon="$(curl_cfg_escape "$anon_key")"
auth_resp=$(printf "header = \"apikey: %s\"\nheader = \"Authorization: Bearer %s\"\n" "$esc_anon" "$esc_anon" | \
    curl -s --max-time 10 --connect-timeout 5 -w "\n%{http_code}" -K - "${curl_tls_args[@]}" --resolve "${domain}:${https_port}:${probe_ip}" "https://${domain}:${https_port}/auth/v1/health" || printf "\n000")
auth_code=$(printf "%s\n" "$auth_resp" | tail -n1)
auth_body=$(printf "%s\n" "$auth_resp" | sed "\$d")
[ "$auth_code" = "$code_ok" ] && printf "%s" "$auth_body" | grep -q "GoTrue" && echo "[PASS] GoTrue Auth (/auth/v1/health): HTTP ${auth_code}" || { echo "[FAIL] GoTrue Auth (/auth/v1/health) failed (HTTP ${auth_code})" >&2; failures=$((failures + 1)); }

# 3.3 PostgREST OpenAPI via HTTPS (legacy SERVICE_ROLE_KEY + optional sb_secret_*)
esc_svc="$(curl_cfg_escape "$service_key")"
rest_code=$(printf "header = \"apikey: %s\"\nheader = \"Authorization: Bearer %s\"\n" "$esc_svc" "$esc_svc" | \
    curl -s --max-time 10 --connect-timeout 5 -o /dev/null -w "%{http_code}" -K - "${curl_tls_args[@]}" --resolve "${domain}:${https_port}:${probe_ip}" "https://${domain}:${https_port}/rest/v1/" || true)
[ -n "$rest_code" ] || rest_code="000"
[ "$rest_code" = "$code_ok" ] && echo "[PASS] PostgREST (/rest/v1/ legacy SERVICE_ROLE_KEY): HTTP ${rest_code}" || { echo "[FAIL] PostgREST (/rest/v1/ legacy SERVICE_ROLE_KEY) returned HTTP ${rest_code}" >&2; failures=$((failures + 1)); }

if [ -n "$secret_key" ]; then
    rest_sb_code=$(printf "header = \"apikey: %s\"\n" "$(curl_cfg_escape "$secret_key")" | \
        curl -s --max-time 10 --connect-timeout 5 -o /dev/null -w "%{http_code}" -K - "${curl_tls_args[@]}" --resolve "${domain}:${https_port}:${probe_ip}" "https://${domain}:${https_port}/rest/v1/" || true)
    [ -n "$rest_sb_code" ] || rest_sb_code="000"
    [ "$rest_sb_code" = "$code_ok" ] && echo "[PASS] PostgREST (/rest/v1/ opaque SUPABASE_SECRET_KEY): HTTP ${rest_sb_code}" || { echo "[FAIL] PostgREST (/rest/v1/ opaque SUPABASE_SECRET_KEY) returned HTTP ${rest_sb_code}" >&2; failures=$((failures + 1)); }
fi

# 3.4 Asymmetric JWKS endpoint
if [ -n "$jwt_keys" ] && [ "$jwt_keys" != "[]" ]; then
    jwks_resp=$(curl -s --max-time 10 --connect-timeout 5 -w "\n%{http_code}" "${curl_tls_args[@]}" --resolve "${domain}:${https_port}:${probe_ip}" "https://${domain}:${https_port}/auth/v1/.well-known/jwks.json" || printf "\n000")
    jwks_code=$(printf "%s\n" "$jwks_resp" | tail -n1)
    jwks_body=$(printf "%s\n" "$jwks_resp" | sed "\$d")
    if [ "$jwks_code" = "$code_ok" ] && python3 -c "import json,sys; d=json.loads(sys.argv[1]); keys=d.get(\"keys\",[]); sys.exit(0 if any(k.get(\"kty\")==\"EC\" for k in keys) else 1)" "$jwks_body" 2>/dev/null; then
        echo "[PASS] Asymmetric JWKS (/.well-known/jwks.json): HTTP ${jwks_code} with EC public key"
    else
        echo "[FAIL] Asymmetric JWKS (/.well-known/jwks.json) invalid or missing EC key (HTTP ${jwks_code})" >&2; failures=$((failures + 1))
    fi
fi

# 3.5 S3 Protocol Endpoint
if [ "$enable_s3" = "true" ]; then
    if [ -z "$s3_key_id" ] || [ -z "$s3_key_sec" ]; then
        echo "[FAIL] ENABLE_S3_PROTOCOL=true but S3_PROTOCOL_ACCESS_KEY_ID/SECRET missing in .env" >&2; failures=$((failures + 1))
    else
        s3_code=$(curl -s --max-time 10 --connect-timeout 5 -o /dev/null -w "%{http_code}" "${curl_tls_args[@]}" --resolve "${domain}:${https_port}:${probe_ip}" "https://${domain}:${https_port}/storage/v1/s3" || true)
        [ -n "$s3_code" ] || s3_code="000"
        if [ "$s3_code" = "$code_forbidden" ] || [ "$s3_code" = "$code_ok" ]; then
            echo "[PASS] Storage S3 Protocol (/storage/v1/s3): HTTP ${s3_code} SigV4 gate"
        else
            echo "[FAIL] Storage S3 Protocol (/storage/v1/s3) returned HTTP ${s3_code} (expected ${code_forbidden})" >&2; failures=$((failures + 1))
        fi
    fi
else
    if [ -z "$s3_key_id" ] && [ -z "$s3_key_sec" ]; then
        echo "[PASS] Storage S3 Protocol disabled (ENABLE_S3_PROTOCOL=false, credentials cleared)"
    else
        echo "[FAIL] ENABLE_S3_PROTOCOL=false but S3 credentials remain populated in .env" >&2; failures=$((failures + 1))
    fi
fi

echo ""
echo "=== 4. Observability & Log Pipeline ==="
if [ "$has_logs" = "true" ]; then
    logflare_res=$(docker compose exec -T analytics curl -s --max-time 5 -o /dev/null -w "%{http_code}" "http://localhost:${analytics_port}/health" 2>/dev/null || echo "000")
    if [ "$logflare_res" = "$code_ok" ]; then
        echo "[PASS] Logflare Analytics (/health): HTTP ${logflare_res}"
    else
        echo "[FAIL] Logflare Analytics (/health) returned HTTP ${logflare_res}" >&2; failures=$((failures + 1))
    fi
    if docker compose exec -T vector wget -q -T 5 -O /dev/null --spider "http://${loopback}:${vector_port}/health" 2>/dev/null; then
        echo "[PASS] Vector Collector (/health): HTTP ${code_ok}"
    else
        echo "[FAIL] Vector Collector (/health) probe failed" >&2; failures=$((failures + 1))
    fi
else
    echo "[INFO] Observability check skipped (logs not in COMPOSE_OVERRIDES)"
fi

echo ""
echo "=== 5. Custom Email Templates End-to-End ==="
if [ "$enable_email" = "true" ]; then
    auth_env=$(docker compose exec -T auth printenv 2>/dev/null || docker inspect supabase-auth --format "{{range .Config.Env}}{{println .}}{{end}}" 2>/dev/null || true)
    missing_env=0
    for var_name in \
        GOTRUE_MAILER_TEMPLATES_CONFIRMATION GOTRUE_MAILER_TEMPLATES_RECOVERY \
        GOTRUE_MAILER_TEMPLATES_MAGIC_LINK GOTRUE_MAILER_TEMPLATES_INVITE GOTRUE_MAILER_TEMPLATES_EMAIL_CHANGE \
        GOTRUE_MAILER_SUBJECTS_CONFIRMATION GOTRUE_MAILER_SUBJECTS_RECOVERY \
        GOTRUE_MAILER_SUBJECTS_MAGIC_LINK GOTRUE_MAILER_SUBJECTS_INVITE GOTRUE_MAILER_SUBJECTS_EMAIL_CHANGE; do
        val=$(printf "%s\n" "$auth_env" | grep "^${var_name}=" | cut -d= -f2- || true)
        if [ -z "$val" ]; then
            echo "[FAIL] supabase-auth missing or empty env var: ${var_name}" >&2; failures=$((failures + 1)); missing_env=1
        fi
    done
    [ "$missing_env" -eq 0 ] && echo "[PASS] All 10 GOTRUE_MAILER_TEMPLATES_* and SUBJECTS_* vars present in supabase-auth"

    tpl_bad=0
    for tpl_file in confirmation.html recovery.html magic_link.html invite.html email_change.html; do
        tpl_ok=0
        if [ "$has_logs" = "true" ]; then
            tcode=$(docker compose exec -T analytics curl -s --max-time 5 -o /dev/null -w "%{http_code}" "http://nginx:${tpl_port}/email-templates/${tpl_file}" 2>/dev/null || echo "000")
            [ "$tcode" = "$code_ok" ] && tpl_ok=1
        elif docker compose exec -T auth wget -q -T 5 -O /dev/null --spider "http://nginx:${tpl_port}/email-templates/${tpl_file}" 2>/dev/null; then
            tpl_ok=1
        fi
        if [ "$tpl_ok" -ne 1 ]; then
            echo "[FAIL] Email template unreachable inside Docker network: ${tpl_file}" >&2; failures=$((failures + 1)); tpl_bad=1
        fi
    done
    [ "$tpl_bad" -eq 0 ] && echo "[PASS] All 5 email templates return HTTP ${code_ok} inside Docker network"
else
    echo "[INFO] Custom email templates disabled (ENABLE_CUSTOM_EMAIL=false)"
fi

echo ""
echo "=== 6. Database Non-Superuser Ownership Check ==="
if [ "$remove_su" = "true" ]; then
    admin_owned=$(docker compose exec -T db psql -U supabase_admin -d postgres -tAc "
SELECT count(*) FROM pg_class c
WHERE c.relnamespace = '\''public'\''::regnamespace
AND c.relowner = '\''supabase_admin'\''::regrole
AND c.relkind IN ('\''r'\'','\''v'\'','\''S'\'','\''m'\'','\''p'\'')
AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.classid = '\''pg_class'\''::regclass AND d.objid = c.oid AND d.deptype = '\''e'\'');
" 2>/dev/null | tr -d "[:space:]" || echo "ERR")
    if [ "$admin_owned" = "0" ]; then
        echo "[PASS] Non-superuser model verified (0 public objects owned by supabase_admin)"
    else
        echo "[FAIL] Non-superuser check failed (public objects owned by supabase_admin: ${admin_owned})" >&2; failures=$((failures + 1))
    fi
else
    echo "[INFO] Non-superuser check skipped (REMOVE_SUPERUSER=false)"
fi

echo ""
echo "=== 7. Supabase Studio MCP Security Perimeter (/mcp) ==="
mcp_payload="{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2025-06-18\",\"capabilities\":{},\"clientInfo\":{\"name\":\"verify\",\"version\":\"1.0\"}}}"
wan_res=$(curl -s --max-time 10 --connect-timeout 5 -o /dev/null -w "%{http_code}" -X POST \
    "${curl_tls_args[@]}" \
    -H "Content-Type: application/json" -H "Accept: application/json, text/event-stream" \
    -H "MCP-Protocol-Version: 2025-06-18" -d "$mcp_payload" \
    --resolve "${domain}:${https_port}:${probe_ip}" "https://${domain}:${https_port}/mcp" || true)
[ -n "$wan_res" ] || wan_res="000"
if [ "$wan_res" = "403" ] || [ "$wan_res" = "401" ]; then
    echo "[PASS] Studio MCP External WAN access blocked (HTTP ${wan_res})"
else
    echo "[FAIL] Studio MCP External WAN access returned unexpected HTTP ${wan_res} (expected 403 or 401)" >&2; failures=$((failures + 1))
fi

if [ "$mcp_mode" = "ssh-tunnel" ]; then
    if ss -tulpn 2>/dev/null | grep -qE "(^|[[:space:]])${loopback}:${mcp_port}([[:space:]]|$)"; then
        local_resp=$(curl -s --max-time 5 --connect-timeout 3 -w "\n%{http_code}" -X POST \
            -H "Content-Type: application/json" -H "Accept: application/json, text/event-stream" \
            -H "MCP-Protocol-Version: 2025-06-18" -d "$mcp_payload" "http://${loopback}:${mcp_port}/mcp" 2>/dev/null || printf "\n000")
        local_code=$(printf "%s\n" "$local_resp" | tail -n1)
        local_body=$(printf "%s\n" "$local_resp" | sed "\$d")
        if [ "$local_code" = "$code_ok" ] && printf "%s" "$local_body" | grep -qi "supabase"; then
            echo "[PASS] Studio MCP Loopback (${loopback}:${mcp_port}): HTTP ${local_code} initialized"
        else
            echo "[FAIL] Studio MCP Loopback (${loopback}:${mcp_port}) failed (HTTP ${local_code})" >&2; failures=$((failures + 1))
        fi
    else
        echo "[FAIL] MCP_MODE=ssh-tunnel but ${loopback}:${mcp_port} is not listening" >&2; failures=$((failures + 1))
    fi
else
    if ss -tulpn 2>/dev/null | grep -qE ":${mcp_port}([[:space:]]|$)"; then
        echo "[FAIL] MCP_MODE=disabled but port ${mcp_port} is bound on host" >&2; failures=$((failures + 1))
    else
        echo "[PASS] Studio MCP disabled and port ${mcp_port} is not bound on host"
    fi
fi

echo ""
echo "=== 8. Sysctl Persistence ==="
sysctl_file="/etc/sysctl.d/99-supabase-stack.conf"
if [ -f "$sysctl_file" ] &&
   grep -qE "^net\.ipv4\.ip_forward[[:space:]]*=[[:space:]]*1" "$sysctl_file"; then
    if [ "$disable_ipv6" = "true" ] && ! grep -qE "^net\.ipv6\.conf\.all\.disable_ipv6[[:space:]]*=[[:space:]]*1" "$sysctl_file"; then
        echo "[FAIL] DISABLE_IPV6=true but missing disable_ipv6=1 in ${sysctl_file}" >&2; failures=$((failures + 1))
    else
        echo "[PASS] Sysctl persistence verified in ${sysctl_file}"
    fi
else
    echo "[FAIL] Missing or incomplete sysctl persistence in ${sysctl_file} (expected ip_forward=1)" >&2; failures=$((failures + 1))
fi

if [ "$failures" -gt 0 ]; then
    echo "Verification summary: ${failures} check(s) FAILED." >&2
    exit 1
fi
echo "Verification summary: all remote stack checks PASSED."
'

    local gate_failures=0
    if ! remote_exec "$verify_script" "${DEFAULT_OPERATION_TIMEOUT_SEC:-60}"; then
        gate_failures=$((gate_failures + 1))
    fi

    echo ""
    echo "=== 9. Docker Perimeter Isolation (DOCKER-USER) & Host Firewall Neutrality ==="
    if ! verify_docker_perimeter; then
        gate_failures=$((gate_failures + 1))
    fi

    # Report host UFW status non-destructively if installed
    local ufw_cmd="
if command -v ufw >/dev/null 2>&1; then
    echo 'Host UFW status (supabase-stack keeps ufw untouched):'
    ufw status || true
fi
"
    remote_sudo "$ufw_cmd" "${DEFAULT_COMMAND_TIMEOUT_SEC:-30}" || true

    if [[ "$gate_failures" -gt 0 ]]; then
        log_error "Verification gate failed (${gate_failures} section(s) failed) for '${TARGET_ENV}' on ${TARGET_HOST}."
        return 1
    fi

    log_success "All verification gate checks passed for '${TARGET_ENV}' on ${TARGET_HOST}!"
    return 0
}
