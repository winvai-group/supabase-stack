#!/usr/bin/env bash
# ==============================================================================
# lib/deploy.sh - Target host bootstrap, synchronization, and stack deployment
# ==============================================================================

# Include guard
[[ -n "${_SUPA_DEPLOY_SH_LOADED:-}" ]] && return 0
_SUPA_DEPLOY_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"
# shellcheck source=lib/ssl.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssl.sh"
# shellcheck source=lib/templates.sh
source "$(dirname "${BASH_SOURCE[0]}")/templates.sh"
# shellcheck source=lib/superuser.sh
source "$(dirname "${BASH_SOURCE[0]}")/superuser.sh"
# shellcheck source=lib/mcp.sh
source "$(dirname "${BASH_SOURCE[0]}")/mcp.sh"
# shellcheck source=lib/mask.sh
source "$(dirname "${BASH_SOURCE[0]}")/mask.sh"
# shellcheck source=lib/cache_certs.sh
source "$(dirname "${BASH_SOURCE[0]}")/cache_certs.sh"
# shellcheck source=lib/cache_images.sh
source "$(dirname "${BASH_SOURCE[0]}")/cache_images.sh"
# shellcheck source=lib/docker_perimeter.sh
source "$(dirname "${BASH_SOURCE[0]}")/docker_perimeter.sh"
# shellcheck source=lib/port_guard.sh
source "$(dirname "${BASH_SOURCE[0]}")/port_guard.sh"
# shellcheck source=lib/deploy_prep.sh
source "$(dirname "${BASH_SOURCE[0]}")/deploy_prep.sh"

LOCAL_DOCKER_DIR="$(resolve_local_vendor_dir)"
LOCAL_OVERLAYS_DIR="$(dirname "${BASH_SOURCE[0]}")/../overlays"

# 1. Host prerequisite preparation (prepare_target_host) is in lib/deploy_prep.sh

# 2. Synchronize project directory to target host
sync_project_files() {
    log_step "Synchronizing vendor files to ${TARGET_HOST}:${INSTALL_DIR}"

    # Ensure install dir exists and owned by TARGET_USER (preserving database data dir ownership dynamically)
    remote_sudo "set -Eeuo pipefail; mkdir -p '${INSTALL_DIR}'; if [ -d '${INSTALL_DIR}/volumes/db/data' ]; then db_owner=\$(stat -c '%u:%g' '${INSTALL_DIR}/volumes/db/data'); find '${INSTALL_DIR}' -path '${INSTALL_DIR}/volumes/db/data' -prune -o -exec chown '${TARGET_USER}:${TARGET_USER}' {} +; chown -R \"\$db_owner\" '${INSTALL_DIR}/volumes/db/data'; else chown -R '${TARGET_USER}:${TARGET_USER}' '${INSTALL_DIR}'; fi" "${DEFAULT_OPERATION_TIMEOUT_SEC:-60}"

    # Transfer upstream files from local copy
    log_info "Transferring upstream Supabase docker files..."
    remote_copy "${LOCAL_DOCKER_DIR}/." "${INSTALL_DIR}/" "${DEFAULT_BACKUP_TIMEOUT_SEC:-120}"

    # Transfer custom compose override
    log_info "Transferring custom compose overlays..."
    remote_copy "${LOCAL_OVERLAYS_DIR}/docker-compose.custom.yml" "${INSTALL_DIR}/docker-compose.custom.yml" "${DEFAULT_OPERATION_TIMEOUT_SEC:-60}"
    if [[ -f "${LOCAL_OVERLAYS_DIR}/docker-compose.mcp.yml" ]]; then
        remote_copy "${LOCAL_OVERLAYS_DIR}/docker-compose.mcp.yml" "${INSTALL_DIR}/docker-compose.mcp.yml" "${DEFAULT_OPERATION_TIMEOUT_SEC:-60}"
    fi

    # Ensure execution permissions on scripts
    remote_exec "chmod +x '${INSTALL_DIR}'/*.sh '${INSTALL_DIR}'/utils/*.sh 2>/dev/null || true" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}"
}

# 3. Render target .env configuration with secret masking
configure_target_env() {
    log_step "Configuring target environment variables (.env)"

    validate_certbot_email "${TARGET_SSL_MODE}" "${TARGET_CERTBOT_EMAIL}"

    local domain="$TARGET_DOMAIN"
    local certbot_email="$TARGET_CERTBOT_EMAIL"
    local public_url="https://${domain}"
    local api_url="https://${domain}/auth/v1"
    local site_url="https://${domain}"

    local smtp_host="${TARGET_SMTP_HOST:-${SMTP_HOST:-}}"
    local smtp_port="${TARGET_SMTP_PORT:-${SMTP_PORT:-${DEFAULT_SMTP_PORT}}}"
    local smtp_user="${TARGET_SMTP_USER:-${SMTP_USER:-}}"
    local smtp_pass="${TARGET_SMTP_PASS:-${SMTP_PASS:-}}"
    local smtp_admin="${TARGET_SMTP_ADMIN_EMAIL:-${SMTP_ADMIN_EMAIL:-}}"
    local smtp_sender="${TARGET_SMTP_SENDER_NAME:-${SMTP_SENDER_NAME:-}}"

    local use_local_ca="0"
    if [[ "$TARGET_SSL_MODE" == "self-signed" ]]; then
        use_local_ca="1"
    fi
    local http_port="${TARGET_HTTP_PORT:-${HTTP_PORT:-${DEFAULT_HTTP_PORT}}}"
    local https_port="${TARGET_HTTPS_PORT:-${HTTPS_PORT:-${DEFAULT_HTTPS_PORT}}}"
    local proxy_bind_addr="${TARGET_PROXY_BIND_ADDR:-${PROXY_BIND_ADDR:-${DEFAULT_PROXY_BIND_ADDR}}}"
    local file_mode_sec="${FILE_MODE_SECURE:-0600}"

    # Active compose file layer resolved dynamically from COMPOSE_OVERRIDES and MCP_MODE
    local compose_file
    compose_file="$(build_compose_file_list "${LOCAL_DOCKER_DIR}" "${COMPOSE_OVERRIDES-logs:nginx}" "${TARGET_MCP_MODE:-${DEFAULT_MCP_MODE}}")"

    local payload_b64
    payload_b64=$(encode_kv_json_b64 \
        "SUPABASE_PUBLIC_URL=${public_url}" \
        "API_EXTERNAL_URL=${api_url}" \
        "SITE_URL=${site_url}" \
        "PROXY_DOMAIN=${domain}" \
        "CERTBOT_EMAIL=${certbot_email}" \
        "SMTP_HOST=${smtp_host}" \
        "SMTP_PORT=${smtp_port}" \
        "SMTP_USER=${smtp_user}" \
        "SMTP_PASS=${smtp_pass}" \
        "SMTP_ADMIN_EMAIL=${smtp_admin}" \
        "SMTP_SENDER_NAME=${smtp_sender}" \
        "ENABLE_EMAIL_AUTOCONFIRM=false" \
        "ENABLE_EMAIL_SIGNUP=true" \
        "USE_LOCAL_CA=${use_local_ca}" \
        "COMPOSE_FILE=${compose_file}" \
        "HTTP_PORT=${http_port}" \
        "HTTPS_PORT=${https_port}" \
        "PROXY_BIND_ADDR=${proxy_bind_addr}")

    local post_keygen_b64=""
    if [[ "${ENABLE_S3_PROTOCOL:-true}" != "true" ]]; then
        post_keygen_b64=$(encode_kv_json_b64 \
            "S3_PROTOCOL_ACCESS_KEY_ID=" \
            "S3_PROTOCOL_ACCESS_KEY_SECRET=")
    fi

    local py_cmd
    py_cmd="$(emit_py_env_update_cmd ".env" "${file_mode_sec}" "ENV_UPDATE_B64")"

    local env_config_script="
set -Eeuo pipefail
cd '${INSTALL_DIR}'
FILE_MODE='${file_mode_sec}'

is_first_install=0
if [ ! -f .env ]; then
    is_first_install=1
    if [ -f .env.example ]; then
        cp .env.example .env
        chmod \"\$FILE_MODE\" .env
    fi
else
    bak_file=\".env.bak.\$(date +%Y%m%d_%H%M%S_%3N)\"
    (umask 077 && cp -p .env \"\$bak_file\")
    chmod \"\$FILE_MODE\" \"\$bak_file\"
    chmod \"\$FILE_MODE\" .env
fi

if [ -f .env ]; then
    export ENV_UPDATE_B64='${payload_b64}'
${py_cmd}
    chmod \"\$FILE_MODE\" .env
fi
rm -f .env.old docker-compose.yml.old

# Generate secrets using upstream generators only on fresh installation (mask both stdout & stderr)
if [ \"\$is_first_install\" -eq 1 ] || grep -q 'POSTGRES_PASSWORD=your-super-secret' .env 2>/dev/null; then
    echo 'Generating secrets and cryptographic keys (console output masked)...'
    sh utils/generate-keys.sh --update-env 2>&1 | ${REMOTE_MASK_FILTER}
    sh utils/add-new-auth-keys.sh --update-env 2>&1 | ${REMOTE_MASK_FILTER}
fi

if [ -f .env ]; then
    export ENV_UPDATE_B64='${post_keygen_b64}'
    if [ '${ENABLE_S3_PROTOCOL:-true}' = 'true' ]; then
        cur_s3_id=\$(grep '^S3_PROTOCOL_ACCESS_KEY_ID=' .env 2>/dev/null | head -n1 | cut -d= -f2- | tr -d '\r' || true)
        cur_s3_sec=\$(grep '^S3_PROTOCOL_ACCESS_KEY_SECRET=' .env 2>/dev/null | head -n1 | cut -d= -f2- | tr -d '\r' || true)
        if [ -z \"\$cur_s3_id\" ] || [ -z \"\$cur_s3_sec\" ]; then
            new_s3_id=\"\${cur_s3_id:-\$(openssl rand -hex 16)}\"
            new_s3_sec=\"\${cur_s3_sec:-\$(openssl rand -hex 32)}\"
            export ENV_UPDATE_B64=\$(NEW_S3_ID=\"\$new_s3_id\" NEW_S3_SEC=\"\$new_s3_sec\" python3 -c 'import base64,json,os; print(base64.b64encode(json.dumps({\"S3_PROTOCOL_ACCESS_KEY_ID\":os.environ[\"NEW_S3_ID\"],\"S3_PROTOCOL_ACCESS_KEY_SECRET\":os.environ[\"NEW_S3_SEC\"]}).encode()).decode())')
        fi
    fi
    if [ -n \"\$ENV_UPDATE_B64\" ]; then
${py_cmd}
    fi
    chmod \"\$FILE_MODE\" .env
fi
rm -f .env.old docker-compose.yml.old
"
    remote_exec "$env_config_script" "${DEFAULT_EXTENDED_TIMEOUT_SEC:-300}"

    # Configure Studio MCP Envoy RBAC before compose up; DB role is applied in start_target_stack once db is healthy
    configure_target_mcp --defer-db-role

    # Deploy or disable email templates according to ENABLE_CUSTOM_EMAIL
    if [[ "${ENABLE_CUSTOM_EMAIL:-true}" == "true" ]]; then
        deploy_email_templates
    else
        disable_email_templates
    fi
    deploy_ssl_to_target
    log_info "Target .env and auxiliary services configured."
}

# 4. Pull and start stack
start_target_stack() {
    log_step "Preparing container images and starting Supabase Stack on ${TARGET_HOST}"

    # Preflight port conflict check before image pull / docker compose up
    check_and_resolve_port_conflicts || return 1

    # Load local image cache archives for dev environment if available
    if [[ "${TARGET_ENV}" == "dev" && "${SKIP_IMAGE_CACHE:-0}" != "1" && "${UPDATE_IMAGES:-0}" != "1" ]]; then
        local img_cache_dir
        img_cache_dir="$(get_image_cache_dir)"
        if find "$img_cache_dir" -maxdepth 1 -name "*.tar" -size +0c 2>/dev/null | grep -q .; then
            log_info "Loading container images from local cache to accelerate deployment..."
            load_image_cache || true
        fi
    fi

    # Ensure all required stack images are present locally (sequential, resilient pulls with retries)
    local force_pull=0
    if [[ "${UPDATE_IMAGES:-0}" == "1" ]]; then
        force_pull=1
    fi
    ensure_stack_images_ready "$force_pull"

    # Persist any newly pulled images on dev to local image cache for subsequent instant boots
    if [[ "${TARGET_ENV}" == "dev" && "${SKIP_IMAGE_CACHE:-0}" != "1" ]]; then
        save_image_cache 0 || true
    fi

    remote_exec_live "cd '${INSTALL_DIR}' && docker compose up -d --wait --wait-timeout 300" "${DEFAULT_START_TIMEOUT_SEC:-600}"

    # Reload nginx when self-signed Dev SSL certificates were rotated/updated so RAM matches disk
    if [[ "${SUPA_SSL_CERT_UPDATED:-0}" == "1" ]]; then
        remote_exec "cd '${INSTALL_DIR}' && if docker compose ps --status running --services 2>/dev/null | grep -qx nginx; then docker compose exec -T nginx nginx -t && docker compose exec -T nginx nginx -s reload; fi" "${DEFAULT_COMMAND_TIMEOUT_SEC:-30}"
        export SUPA_SSL_CERT_UPDATED=0
    fi

    # Refresh Docker perimeter after compose creates supabase_default so IPv4/IPv6 bridge subnets are allowlisted
    if ! remote_sudo "if [ -x /usr/local/sbin/supabase-docker-perimeter.sh ]; then /usr/local/sbin/supabase-docker-perimeter.sh; else exit 2; fi" "${DEFAULT_COMMAND_TIMEOUT_SEC:-30}"; then
        configure_docker_perimeter
    fi

    if [[ "$REMOVE_SUPERUSER" == "true" ]]; then
        enforce_remove_superuser
    else
        configure_studio_mcp_db_role
    fi

    # Cache active certificates locally on stage/prod to prevent ACME rate limits
    if [[ "$TARGET_SSL_MODE" != "self-signed" ]]; then
        backup_certs "${TARGET_ENV}" >/dev/null 2>&1 || true
    fi

    log_info "Supabase Stack started successfully on ${TARGET_HOST}!"
}
