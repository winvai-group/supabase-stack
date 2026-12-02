#!/usr/bin/env bash
# ==============================================================================
# lib/deploy.sh - Target host bootstrap, synchronization, and stack deployment
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_DEPLOY_SH_LOADED:-}" ]]; then
    return 0
fi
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

# Resolve local vendor docker directory
resolve_local_vendor_dir() {
    if [[ -n "${STACK_VENDOR_DIR:-}" && -d "${STACK_VENDOR_DIR}" ]]; then
        echo "${STACK_VENDOR_DIR}"
        return 0
    fi

    local candidate
    candidate="$(dirname "${BASH_SOURCE[0]}")/../supabase-master/docker"
    if [[ -d "$candidate" ]]; then
        echo "$candidate"
        return 0
    fi

    if command -v git >/dev/null 2>&1; then
        local common_git
        common_git=$(git rev-parse --git-common-dir 2>/dev/null || true)
        if [[ -n "$common_git" && -d "$(dirname "$common_git")/supabase-master/docker" ]]; then
            echo "$(dirname "$common_git")/supabase-master/docker"
            return 0
        fi
    fi

    echo "$candidate"
}

LOCAL_DOCKER_DIR="$(resolve_local_vendor_dir)"
LOCAL_OVERLAYS_DIR="$(dirname "${BASH_SOURCE[0]}")/../overlays"

# 1. Install system prerequisites and Docker on target
prepare_target_host() {
    local skip_deps="${1:-0}"
    local with_aws="${2:-0}"

    log_step "Preparing target host ${TARGET_USER}@${TARGET_HOST} (skip_deps=${skip_deps}, with_aws=${with_aws})"

    local url_apt_repo="${URL_DOCKER_APT_REPO:-https://download.docker.com/linux}"
    local url_rpm_repo="${URL_DOCKER_RPM_REPO:-https://download.docker.com/linux/centos/docker-ce.repo}"
    local url_aws_cli="${URL_AWS_CLI_V2:-https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip}"
    local dir_mode_std="${DIR_MODE_STD:-0755}"
    local docker_mirror="${TARGET_DOCKER_REGISTRY_MIRROR:-${DEFAULT_DOCKER_REGISTRY_MIRROR:-https://dockerhub.timeweb.cloud}}"

    local prep_script="
set -Eeuo pipefail

URL_APT_REPO='${url_apt_repo}'
URL_RPM_REPO='${url_rpm_repo}'
URL_AWS_CLI='${url_aws_cli}'
DIR_MODE='${dir_mode_std}'
DOCKER_MIRROR='${docker_mirror}'

# Prioritize IPv4 to avoid broken IPv6 routes during image pulls
if [ -f /etc/gai.conf ]; then
    grep -q 'precedence ::ffff:0:0/96 100' /etc/gai.conf 2>/dev/null || echo 'precedence ::ffff:0:0/96 100' >> /etc/gai.conf
else
    echo 'precedence ::ffff:0:0/96 100' > /etc/gai.conf
fi
sysctl -w net.ipv6.conf.all.disable_ipv6=1 -w net.ipv6.conf.default.disable_ipv6=1 >/dev/null 2>&1 || true
if [ -f /etc/sysctl.d/99-supabase-stack.conf ]; then
    grep -q 'net.ipv6.conf.all.disable_ipv6' /etc/sysctl.d/99-supabase-stack.conf || cat << 'EOF_SYSCTL' >> /etc/sysctl.d/99-supabase-stack.conf
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
net.ipv6.conf.lo.disable_ipv6 = 1
EOF_SYSCTL
fi

# Ensure reliable DNS resolution by disabling default DNS routing on interfaces lacking a default gateway
if command -v resolvectl >/dev/null 2>&1; then
    def_iface=\$(ip route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if(\$i==\"dev\") print \$(i+1)}' | head -n1)
    if [ -n \"\$def_iface\" ]; then
        for iface in \$(resolvectl --no-legend 2>/dev/null | awk '{print \$2}'); do
            if [ \"\$iface\" != \"\$def_iface\" ]; then
                resolvectl default-route \"\$iface\" no 2>/dev/null || true
            fi
        done
    fi
fi

# Auto-expand LVM logical volume if unallocated space exists in volume group
if command -v lvextend >/dev/null 2>&1; then
    lv_root=\$(df / | tail -n1 | tr -s ' ' | cut -d' ' -f1)
    case \"\$lv_root\" in
        /dev/mapper/*)
            lvextend -l +100%FREE \"\$lv_root\" -r >/dev/null 2>&1 || true
            ;;
    esac
fi

# Detect OS family
if [ -f /etc/os-release ]; then
    . /etc/os-release
    OS_ID=\"\${ID:-ubuntu}\"
    OS_CODENAME=\"\${VERSION_CODENAME:-}\"
else
    echo 'ERROR: /etc/os-release missing' >&2
    exit 1
fi

if [ '${skip_deps}' != '1' ]; then
    case \"\$OS_ID\" in
        ubuntu|debian)
            # Wait for background apt/dpkg lock to release (e.g. cloud-init / unattended-upgrades)
            for _i in \$(seq 1 120); do
                if fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1 || fuser /var/lib/apt/lists/lock >/dev/null 2>&1 || fuser /var/lib/dpkg/lock >/dev/null 2>&1; then
                    echo \"Waiting for background apt/dpkg lock to release (attempt \${_i}/120)...\"
                    sleep 5
                else
                    break
                fi
            done
            export DEBIAN_FRONTEND=noninteractive
            apt-get update -qq -y
            apt-get install -qq -y curl git openssl jq ca-certificates apt-transport-https gnupg lsb-release unzip

            if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
                echo 'Installing Docker Engine and Compose plugin...'
                install -m \"\$DIR_MODE\" -d /etc/apt/keyrings
                curl -fsSL \"\${URL_APT_REPO}/\${OS_ID}/gpg\" | gpg --dearmor --yes -o /etc/apt/keyrings/docker.gpg
                chmod a+r /etc/apt/keyrings/docker.gpg
                codename=\"\${OS_CODENAME:-\$(lsb_release -cs 2>/dev/null || echo stable)}\"
                echo \"deb [arch=\$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \${URL_APT_REPO}/\${OS_ID} \${codename} stable\" > /etc/apt/sources.list.d/docker.list
                apt-get update -y || true
                if ! apt-get install -qq -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin; then
                    echo 'Retrying docker install with LTS repository fallback...'
                    echo \"deb [arch=\$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \${URL_APT_REPO}/\${OS_ID} noble stable\" > /etc/apt/sources.list.d/docker.list
                    apt-get update -y || true
                    apt-get install -qq -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin || apt-get install -qq -y docker.io docker-compose-v2
                fi
            fi
            ;;
        centos|rhel|fedora|rocky|almalinux)
            dnf install -q -y git openssl jq ca-certificates curl dnf-plugins-core
            if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
                echo 'Installing Docker Engine and Compose plugin (RHEL/CentOS)...'
                dnf config-manager --add-repo \"\${URL_RPM_REPO}\" 2>/dev/null || true
                dnf install -q -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
            fi
            ;;
        *)
            echo \"Unsupported distribution: \$OS_ID\" >&2
            exit 1
            ;;
    esac
fi

# Optional AWS CLI v2 installation
if [ '${with_aws}' = '1' ] && ! command -v aws >/dev/null 2>&1; then
    echo 'Installing AWS CLI v2...'
    if ! command -v unzip >/dev/null 2>&1; then
        apt-get install -qq -y unzip 2>/dev/null || dnf install -q -y unzip 2>/dev/null || true
    fi
    tmp_aws=\$(mktemp -d)
    curl -fsSL \"\${URL_AWS_CLI}\" -o \"\$tmp_aws/awscliv2.zip\"
    unzip -q \"\$tmp_aws/awscliv2.zip\" -d \"\$tmp_aws\"
    \"\$tmp_aws/aws/install\" || true
    rm -rf \"\$tmp_aws\"
fi

# Configure Docker daemon defaults (registry mirror, concurrency throttling & log rotation)
install -m \"\$DIR_MODE\" -d /etc/docker
if [ ! -f /etc/docker/daemon.json ]; then
    mirror_line=''
    [ -n \"\$DOCKER_MIRROR\" ] && mirror_line=\"  \\\"registry-mirrors\\\": [\\\"\$DOCKER_MIRROR\\\"],\"
    {
        echo '{'
        [ -n \"\$mirror_line\" ] && printf '%s\n' \"\$mirror_line\"
        printf '  \"log-driver\": \"json-file\",\n  \"log-opts\": {\"max-size\": \"50m\", \"max-file\": \"3\"},\n  \"max-concurrent-downloads\": 2\n}\n'
    } > /etc/docker/daemon.json
elif [ -n \"\$DOCKER_MIRROR\" ] && ! grep -q 'registry-mirrors' /etc/docker/daemon.json 2>/dev/null; then
    if command -v jq >/dev/null 2>&1; then
        jq --arg m \"\$DOCKER_MIRROR\" '. + {\"registry-mirrors\": [\$m]}' /etc/docker/daemon.json > /etc/docker/daemon.json.tmp && mv /etc/docker/daemon.json.tmp /etc/docker/daemon.json
    fi
fi

# Start docker and configure group (avoid world-writable 0666 socket)
systemctl enable --now docker
usermod -aG docker '${TARGET_USER}' || true
chgrp docker /var/run/docker.sock 2>/dev/null || true
chmod 660 /var/run/docker.sock 2>/dev/null || true
"
    remote_sudo "$prep_script" "${DEFAULT_EXTENDED_TIMEOUT_SEC:-600}"
    # Reset local SSH ControlMaster multiplexing socket so new group membership takes effect
    rm -f /tmp/supa_ssh_"${TARGET_HOST}"_* 2>/dev/null || true
    # Configure autonomous Docker container perimeter (DOCKER-USER chain)
    configure_docker_perimeter
    log_info "Target host prerequisites, Docker, and perimeter isolation verified."
}

# 2. Synchronize project directory to target host
sync_project_files() {
    log_step "Synchronizing vendor files to ${TARGET_HOST}:${INSTALL_DIR}"

    # Ensure install dir exists and owned by TARGET_USER (excluding database data dir)
    remote_sudo "mkdir -p '${INSTALL_DIR}' && if [ -d '${INSTALL_DIR}/volumes/db/data' ]; then find '${INSTALL_DIR}' -path '${INSTALL_DIR}/volumes/db/data' -prune -o -exec chown ${TARGET_USER}:${TARGET_USER} {} +; chown -R 100:101 '${INSTALL_DIR}/volumes/db/data'; else chown -R ${TARGET_USER}:${TARGET_USER} '${INSTALL_DIR}'; fi" "${DEFAULT_OPERATION_TIMEOUT_SEC:-60}"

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

    local domain="$TARGET_DOMAIN"
    local certbot_email="$TARGET_CERTBOT_EMAIL"
    local public_url="https://${domain}"
    local api_url="https://${domain}/auth/v1"
    local site_url="https://${domain}"

    local smtp_host="${TARGET_SMTP_HOST:-${SMTP_HOST:-}}"
    local smtp_port="${TARGET_SMTP_PORT:-${SMTP_PORT:-}}"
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

    # Active compose file layer
    local compose_file="docker-compose.yml:docker-compose.logs.yml:docker-compose.nginx.yml:docker-compose.custom.yml"
    if [[ "${TARGET_MCP_MODE:-${DEFAULT_MCP_MODE}}" == "ssh-tunnel" ]]; then
        compose_file="${compose_file}:docker-compose.mcp.yml"
    fi

    local env_config_script="
cd '${INSTALL_DIR}'

is_first_install=0
if [ ! -f .env ]; then
    is_first_install=1
    if [ -f .env.example ]; then
        cp .env.example .env
    fi
fi

# Apply domain, URLs and proxy configuration
sed -i.old \
    -e 's|^SUPABASE_PUBLIC_URL=.*$|SUPABASE_PUBLIC_URL=${public_url}|' \
    -e 's|^API_EXTERNAL_URL=.*$|API_EXTERNAL_URL=${api_url}|' \
    -e 's|^SITE_URL=.*$|SITE_URL=${site_url}|' \
    -e 's|^PROXY_DOMAIN=.*$|PROXY_DOMAIN=${domain}|' \
    -e 's|^CERTBOT_EMAIL=.*$|CERTBOT_EMAIL=${certbot_email}|' \
    -e 's|^SMTP_HOST=.*$|SMTP_HOST=${smtp_host}|' \
    -e 's|^SMTP_PORT=.*$|SMTP_PORT=${smtp_port}|' \
    -e 's|^SMTP_USER=.*$|SMTP_USER=${smtp_user}|' \
    -e 's|^SMTP_PASS=.*$|SMTP_PASS=${smtp_pass}|' \
    -e 's|^SMTP_ADMIN_EMAIL=.*$|SMTP_ADMIN_EMAIL=${smtp_admin}|' \
    -e 's|^SMTP_SENDER_NAME=.*$|SMTP_SENDER_NAME=${smtp_sender}|' \
    -e 's|^ENABLE_EMAIL_AUTOCONFIRM=.*$|ENABLE_EMAIL_AUTOCONFIRM=false|' \
    -e 's|^ENABLE_EMAIL_SIGNUP=.*$|ENABLE_EMAIL_SIGNUP=true|' \
    .env
rm -f .env.old

for kv in \"USE_LOCAL_CA=${use_local_ca}\" \"COMPOSE_FILE=${compose_file}\" \"HTTP_PORT=${http_port}\" \"HTTPS_PORT=${https_port}\" \"PROXY_BIND_ADDR=${proxy_bind_addr}\"; do
    k=\${kv%%=*}
    if grep -q \"^\${k}=\" .env; then
        sed -i.old -e \"s|^\${k}=.*\$|\${kv}|\" .env && rm -f .env.old
    else
        printf '%s\n' \"\$kv\" >> .env
    fi
done

# Generate secrets using upstream generators only on fresh installation (masked console output)
if [ \"\$is_first_install\" -eq 1 ] || grep -q 'POSTGRES_PASSWORD=your-super-secret' .env 2>/dev/null; then
    echo 'Generating secrets and cryptographic keys (console output masked)...'
    sh utils/generate-keys.sh --update-env | ${REMOTE_MASK_FILTER}
    sh utils/add-new-auth-keys.sh --update-env | ${REMOTE_MASK_FILTER}
fi
"
    remote_exec "$env_config_script" "${DEFAULT_EXTENDED_TIMEOUT_SEC:-300}"

    # Configure secure Model Context Protocol (MCP) in accordance with MCP_MODE
    configure_target_mcp

    # Deploy templates and SSL
    deploy_email_templates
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
