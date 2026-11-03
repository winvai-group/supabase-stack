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
    cat <<EOF > "$tmp_conf"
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

    # Configure GoTrue template URLs in remote .env
    local base_url="http://nginx:${templates_port}/email-templates"
    local env_file="${INSTALL_DIR}/.env"

    local update_script="
        sed -i.old \
            -e 's|^GOTRUE_MAILER_TEMPLATES_CONFIRMATION=.*$|GOTRUE_MAILER_TEMPLATES_CONFIRMATION=${base_url}/confirmation.html|' \
            -e 's|^GOTRUE_MAILER_TEMPLATES_RECOVERY=.*$|GOTRUE_MAILER_TEMPLATES_RECOVERY=${base_url}/recovery.html|' \
            -e 's|^GOTRUE_MAILER_TEMPLATES_MAGIC_LINK=.*$|GOTRUE_MAILER_TEMPLATES_MAGIC_LINK=${base_url}/magic_link.html|' \
            -e 's|^GOTRUE_MAILER_TEMPLATES_INVITE=.*$|GOTRUE_MAILER_TEMPLATES_INVITE=${base_url}/invite.html|' \
            -e 's|^GOTRUE_MAILER_TEMPLATES_EMAIL_CHANGE=.*$|GOTRUE_MAILER_TEMPLATES_EMAIL_CHANGE=${base_url}/email_change.html|' \
            '${env_file}' 2>/dev/null || true

        # Append if not present
        grep -q '^GOTRUE_MAILER_TEMPLATES_CONFIRMATION=' '${env_file}' || cat << 'ENV_APPEND' >> '${env_file}'

# Custom Email Templates
GOTRUE_MAILER_TEMPLATES_CONFIRMATION=${base_url}/confirmation.html
GOTRUE_MAILER_TEMPLATES_RECOVERY=${base_url}/recovery.html
GOTRUE_MAILER_TEMPLATES_MAGIC_LINK=${base_url}/magic_link.html
GOTRUE_MAILER_TEMPLATES_INVITE=${base_url}/invite.html
GOTRUE_MAILER_TEMPLATES_EMAIL_CHANGE=${base_url}/email_change.html
GOTRUE_MAILER_SUBJECTS_CONFIRMATION=Confirm your email address
GOTRUE_MAILER_SUBJECTS_RECOVERY=Reset your password
GOTRUE_MAILER_SUBJECTS_MAGIC_LINK=Your magic login link
GOTRUE_MAILER_SUBJECTS_INVITE=You have been invited
GOTRUE_MAILER_SUBJECTS_EMAIL_CHANGE=Confirm your new email address
ENV_APPEND
    "
    remote_exec "$update_script" "${DEFAULT_COMMAND_TIMEOUT_SEC:-15}"
    log_info "Custom email templates deployed and GoTrue environment variables updated."
}
