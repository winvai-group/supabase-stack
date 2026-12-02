#!/usr/bin/env bash
# ==============================================================================
# lib/verify.sh - Automated health check and integration verification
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
    log_step "Running health verification for environment '${TARGET_ENV}' on ${TARGET_HOST}"

    local https_port="${TARGET_HTTPS_PORT:-${HTTPS_PORT:-${DEFAULT_HTTPS_PORT:-443}}}"
    local tpl_port="${DEFAULT_TEMPLATES_PORT:-8088}"
    local vector_port="${DEFAULT_VECTOR_PORT:-9001}"
    local analytics_port="${DEFAULT_ANALYTICS_PORT:-4000}"
    local mcp_port="${DEFAULT_KONG_HTTP_PORT:-8000}"
    local loopback_ip="${DEFAULT_LOOPBACK_IP:-127.0.0.1}"

    local http_ok="${HTTP_STATUS_OK:-200}"
    local http_forbidden="${HTTP_STATUS_FORBIDDEN:-403}"

    # shellcheck disable=SC2016
    local verify_script='
set -Eeuo pipefail
cd "'"${INSTALL_DIR}"'"

echo "=== 1. Container Status ==="
docker compose ps --format "table {{.Service}}\t{{.Status}}\t{{.Ports}}"

echo ""
echo "=== 2. Testing Endpoints via Nginx Reverse Proxy (HTTPS) ==="

# Read credentials for probes
anon_key=$(grep "^ANON_KEY=" .env | cut -d= -f2-)
service_key=$(grep "^SERVICE_ROLE_KEY=" .env | cut -d= -f2-)
dashboard_user=$(grep "^DASHBOARD_USERNAME=" .env | cut -d= -f2-)
dashboard_pass=$(grep "^DASHBOARD_PASSWORD=" .env | cut -d= -f2-)
domain="'"${TARGET_DOMAIN}"'"
https_port="'"${https_port}"'"
tpl_port="'"${tpl_port}"'"
vector_port="'"${vector_port}"'"
analytics_port="'"${analytics_port}"'"
mcp_port="'"${mcp_port}"'"
loopback="'"${loopback_ip}"'"
code_ok="'"${http_ok}"'"
code_forbidden="'"${http_forbidden}"'"

# 2.1 Studio via HTTPS
studio_code=$(curl -k -s -o /dev/null -w "%{http_code}" -u "${dashboard_user}:${dashboard_pass}" --resolve "${domain}:${https_port}:${loopback}" "https://${domain}:${https_port}/" || echo "FAIL")
echo "Supabase Studio (Authenticated HTTPS): HTTP ${studio_code}"

# 2.2 GoTrue Auth via HTTPS
auth_body=$(curl -k -s -H "apikey: ${anon_key}" -H "Authorization: Bearer ${anon_key}" --resolve "${domain}:${https_port}:${loopback}" "https://${domain}:${https_port}/auth/v1/health" || echo "FAIL")
if echo "$auth_body" | grep -q "GoTrue"; then
    echo "GoTrue Auth Service: OK (HTTP ${code_ok})"
else
    echo "GoTrue Auth Service: FAIL (${auth_body})"
fi

# 2.3 PostgREST OpenAPI via HTTPS
rest_code=$(curl -k -s -o /dev/null -w "%{http_code}" -H "apikey: ${service_key}" -H "Authorization: Bearer ${service_key}" --resolve "${domain}:${https_port}:${loopback}" "https://${domain}:${https_port}/rest/v1/" || echo "FAIL")
echo "PostgREST API (OpenAPI Schema): HTTP ${rest_code}"

# 2.4 S3 Protocol Endpoint
s3_code=$(curl -k -s -o /dev/null -w "%{http_code}" --resolve "${domain}:${https_port}:${loopback}" "https://${domain}:${https_port}/storage/v1/s3" || echo "FAIL")
if [ "$s3_code" = "${code_forbidden}" ] || [ "$s3_code" = "${code_ok}" ]; then
    echo "Storage S3 Protocol Endpoint (/storage/v1/s3): OK (HTTP ${s3_code} SigV4 Gate)"
else
    echo "Storage S3 Protocol Endpoint: FAIL (HTTP ${s3_code})"
fi

echo ""
echo "=== 3. Observability & Log Pipeline ==="

# 3.1 Logflare Analytics
logflare_res=$(docker compose exec -T analytics curl -s -o /dev/null -w "%{http_code}" "http://localhost:${analytics_port}/health" || echo "FAIL")
echo "Logflare Analytics (/health): HTTP ${logflare_res}"

# 3.2 Vector Log Pipeline
vector_res=$(docker compose exec -T vector wget -q -O /dev/null --spider "http://${loopback}:${vector_port}/health" && echo "${code_ok}" || echo "FAIL")
echo "Vector Collector (/health): HTTP ${vector_res}"

echo ""
echo "=== 4. Custom Email Templates Provider ==="
tpl_check=$(docker compose exec -T analytics curl -s "http://nginx:${tpl_port}/email-templates/confirmation.html" | grep -c "Supabase" || echo "0")
if [ "${tpl_check}" -gt 0 ]; then
    echo "Custom Email Templates Provider: OK (Internal HTTP ${tpl_port} reachable)"
else
    echo "Custom Email Templates Provider: FAIL"
fi

echo ""
echo "=== 5. Database Non-Superuser Ownership Check ==="
admin_owned=$(docker compose exec -T db psql -U supabase_admin -d postgres -tAc "
SELECT count(*) FROM pg_class c
WHERE c.relnamespace = '\''public'\''::regnamespace
AND c.relowner = '\''supabase_admin'\''::regrole;
")
echo "Objects in public schema owned by supabase_admin: ${admin_owned}"

if [ "${admin_owned}" -eq 0 ]; then
    echo "SUCCESS: Non-superuser model verified! Studio operates without superuser privileges."
else
    echo "WARNING: ${admin_owned} objects are still owned by supabase_admin."
fi

echo ""
echo "=== 6. Supabase Studio MCP Server Security & Access (/mcp) ==="
mcp_payload="{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2024-11-05\",\"capabilities\":{},\"clientInfo\":{\"name\":\"test\",\"version\":\"1.0\"}}}"

# 1. External WAN Access Check (must be rejected/blocked)
wan_res=$(curl -k -s -o /dev/null -w "%{http_code}" -X POST -H "Content-Type: application/json" -H "Accept: application/json, text/event-stream" -d "$mcp_payload" --resolve "${domain}:${https_port}:${loopback}" "https://${domain}:${https_port}/mcp" || echo "FAIL")
if [ "$wan_res" = "403" ] || [ "$wan_res" = "401" ] || [ "$wan_res" = "FAIL" ] || [ "$wan_res" = "000" ]; then
    echo "Studio MCP External WAN Security: OK (Blocked / HTTP ${wan_res} Forbidden as expected)"
else
    echo "Studio MCP External WAN Security: WARNING (Unexpected response HTTP ${wan_res} on public interface)"
fi

# 2. Local Loopback Probe (if ssh-tunnel mode is active on host)
if ss -tulpn 2>/dev/null | grep -q "${loopback}:${mcp_port}"; then
    local_res=$(curl -s -X POST -H "Content-Type: application/json" -H "Accept: application/json, text/event-stream" -d "$mcp_payload" "http://${loopback}:${mcp_port}/mcp" 2>/dev/null || echo "FAIL")
    if echo "$local_res" | grep -q "supabase"; then
        echo "Studio MCP Local Loopback: OK (Initialized successfully over ${loopback}:${mcp_port})"
    else
        echo "Studio MCP Local Loopback: NOTICE (Local endpoint listening; initialization response: ${local_res:0:80})"
    fi
else
    echo "Studio MCP Local Loopback: OK (Port ${mcp_port} not bound to host, MCP disabled out-of-the-box)"
fi
'
    remote_exec "$verify_script" "${DEFAULT_OPERATION_TIMEOUT_SEC:-60}"

    echo ""
    echo "=== 7. Docker Perimeter Isolation (DOCKER-USER) ==="
    verify_docker_perimeter
}
