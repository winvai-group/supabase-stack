#!/usr/bin/env bash
# ==============================================================================
# lib/templates.sh - Custom email template deployment and GoTrue integration
# ==============================================================================

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"

LOCAL_TEMPLATES_DIR="$(dirname "${BASH_SOURCE[0]}")/../templates/email"

# Idempotently apply base64-encoded JSON key-value updates to remote .env (0600, no .old artifacts)
_apply_remote_env_updates() {
    local env_file="$1"
    local payload_b64="$2"
    local file_mode_sec="${FILE_MODE_SECURE:-0600}"
    local env_dir
    env_dir="$(dirname "$env_file")"
    local py_cmd
    py_cmd="$(emit_py_env_update_cmd "$env_file" "$file_mode_sec" "ENV_PAYLOAD_B64")"

    local update_script="
set -Eeuo pipefail
ENV_FILE='${env_file}'
ENV_DIR='${env_dir}'
FILE_MODE='${file_mode_sec}'
export ENV_PAYLOAD_B64='${payload_b64}'

if [ -f \"\$ENV_FILE\" ]; then
${py_cmd}
    chmod \"\$FILE_MODE\" \"\$ENV_FILE\"
fi
rm -f \"\${ENV_FILE}.old\" \"\${ENV_DIR}/docker-compose.yml.old\"
"
    remote_exec "$update_script" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}"
}

deploy_email_templates() {
    log_step "Deploying custom email templates to ${TARGET_HOST}:${INSTALL_DIR}"

    local remote_templates_dir="${INSTALL_DIR}/volumes/proxy/nginx/templates"
    remote_sudo "mkdir -p '${remote_templates_dir}'"
    remote_sudo "chown -R ${TARGET_USER}:${TARGET_USER} '${remote_templates_dir}'"

    # Transfer templates
    remote_copy "${LOCAL_TEMPLATES_DIR}/." "${remote_templates_dir}/"

    # Create Nginx location block configuration for serving email templates internally
    local nginx_loc_conf="${INSTALL_DIR}/volumes/proxy/nginx/email-templates.conf"
    local tmp_conf
    tmp_conf=$(mktemp /tmp/supa_tpl_conf_XXXXXX)

    local templates_port="${DEFAULT_TEMPLATES_PORT:-8088}"
    cat <<EOF >"$tmp_conf"
# Custom Email Templates Internal HTTP Provider
server {
    listen ${templates_port};
    server_name localhost nginx;

    location /email-templates/ {
        alias /etc/nginx/email-templates/;
        default_type text/html;
        allow all;
    }
}
EOF

    remote_copy "$tmp_conf" "$nginx_loc_conf"
    rm -f "$tmp_conf"

    # Configure GoTrue template URLs & subjects in remote .env safely
    local base_url="http://nginx:${templates_port}/email-templates"
    local env_file="${INSTALL_DIR}/.env"
    local payload_b64
    payload_b64=$(encode_kv_json_b64 \
        "GOTRUE_MAILER_TEMPLATES_CONFIRMATION=${base_url}/confirmation.html" \
        "GOTRUE_MAILER_TEMPLATES_RECOVERY=${base_url}/recovery.html" \
        "GOTRUE_MAILER_TEMPLATES_MAGIC_LINK=${base_url}/magic_link.html" \
        "GOTRUE_MAILER_TEMPLATES_INVITE=${base_url}/invite.html" \
        "GOTRUE_MAILER_TEMPLATES_EMAIL_CHANGE=${base_url}/email_change.html" \
        "GOTRUE_MAILER_SUBJECTS_CONFIRMATION=Confirm your email address" \
        "GOTRUE_MAILER_SUBJECTS_RECOVERY=Reset your password" \
        "GOTRUE_MAILER_SUBJECTS_MAGIC_LINK=Your magic login link" \
        "GOTRUE_MAILER_SUBJECTS_INVITE=You have been invited" \
        "GOTRUE_MAILER_SUBJECTS_EMAIL_CHANGE=Confirm your new email address")

    _apply_remote_env_updates "$env_file" "$payload_b64"
    log_info "Custom email templates deployed and GoTrue environment variables updated."
}

# Disable custom email templates cleanly while preserving Nginx volume mounts
disable_email_templates() {
    log_step "Disabling custom email templates on ${TARGET_HOST}:${INSTALL_DIR} (ENABLE_CUSTOM_EMAIL=false)"

    local remote_templates_dir="${INSTALL_DIR}/volumes/proxy/nginx/templates"
    local nginx_loc_conf="${INSTALL_DIR}/volumes/proxy/nginx/email-templates.conf"
    remote_sudo "mkdir -p '${remote_templates_dir}' && chown -R ${TARGET_USER}:${TARGET_USER} '${remote_templates_dir}'"

    local tmp_conf
    tmp_conf=$(mktemp /tmp/supa_tpl_stub_XXXXXX)
    cat <<'EOF' >"$tmp_conf"
# Custom Email Templates disabled (ENABLE_CUSTOM_EMAIL=false)
EOF
    remote_copy "$tmp_conf" "$nginx_loc_conf"
    rm -f "$tmp_conf"

    local env_file="${INSTALL_DIR}/.env"
    local payload_b64
    payload_b64=$(encode_kv_json_b64 \
        "GOTRUE_MAILER_TEMPLATES_CONFIRMATION=" \
        "GOTRUE_MAILER_TEMPLATES_RECOVERY=" \
        "GOTRUE_MAILER_TEMPLATES_MAGIC_LINK=" \
        "GOTRUE_MAILER_TEMPLATES_INVITE=" \
        "GOTRUE_MAILER_TEMPLATES_EMAIL_CHANGE=" \
        "GOTRUE_MAILER_SUBJECTS_CONFIRMATION=" \
        "GOTRUE_MAILER_SUBJECTS_RECOVERY=" \
        "GOTRUE_MAILER_SUBJECTS_MAGIC_LINK=" \
        "GOTRUE_MAILER_SUBJECTS_INVITE=" \
        "GOTRUE_MAILER_SUBJECTS_EMAIL_CHANGE=")

    _apply_remote_env_updates "$env_file" "$payload_b64"
    log_info "Custom email templates stubbed and GoTrue template variables cleared."
}
