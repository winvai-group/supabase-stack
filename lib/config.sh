#!/usr/bin/env bash
# ==============================================================================
# lib/config.sh - Configuration loader and environment resolver
# ==============================================================================

if [[ -n "${_SUPA_CONFIG_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_CONFIG_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"

CONFIG_FILE_DEFAULT="$(dirname "${BASH_SOURCE[0]}")/../config/supabase-stack.conf"
ACTIVE_CONFIG_FILE="${ACTIVE_CONFIG_FILE:-$CONFIG_FILE_DEFAULT}"

# Load unified configuration file
load_config() {
    local cfg_path="${1:-$ACTIVE_CONFIG_FILE}"

    if [[ ! -f "$cfg_path" ]]; then
        local example_cfg="$(dirname "${BASH_SOURCE[0]}")/../config/supabase-stack.conf.example"
        if [[ -f "$example_cfg" ]]; then
            cfg_path="$example_cfg"
        else
            die "Configuration file not found: ${cfg_path}. Copy config/supabase-stack.conf.example to config/supabase-stack.conf and configure your hosts."
        fi
    fi

    # Read configuration file safely
    # shellcheck disable=SC1090
    source "$cfg_path"
    ACTIVE_CONFIG_FILE="$cfg_path"

    # Default centralized Jump Host parameters
    USE_JUMP_HOST="${USE_JUMP_HOST:-false}"
    JUMP_HOST="${JUMP_HOST:-}"
    JUMP_PORT="${JUMP_PORT:-${DEFAULT_SSH_PORT}}"
    JUMP_USER="${JUMP_USER:-}"
    JUMP_AUTH_METHOD="${JUMP_AUTH_METHOD:-key}"
    JUMP_SSH_KEY="${JUMP_SSH_KEY:-}"
    JUMP_PASS="${JUMP_PASS:-}"

    # Telegram Proxy parameters
    TELEGRAM_PROXY_URL="${TELEGRAM_PROXY_URL:-}"
    DEV_PROXY_PORT="${DEV_PROXY_PORT:-${DEFAULT_DEV_PROXY_PORT}}"
}

# Resolve active profile variables based on environment
resolve_env() {
    local env="$1"
    TARGET_ENV="$env"

    case "$env" in
        dev)
            TARGET_HOST="${DEV_HOST:-}"
            TARGET_SSH_DEFAULT_PORT="${DEV_SSH_DEFAULT_PORT:-${DEV_DEFAULT_SSH_PORT:-${DEFAULT_SSH_PORT}}}"
            TARGET_SSH_CUSTOM_PORT="${DEV_SSH_CUSTOM_PORT:-${DEV_CUSTOM_SSH_PORT:-${DEFAULT_HARDENED_SSH_PORT}}}"
            local dev_deployed="${DEV_DEPLOYED:-}"
            if [[ "$dev_deployed" =~ ^(true|1|yes)$ ]]; then
                TARGET_PORT="${TARGET_SSH_CUSTOM_PORT}"
            elif [[ "$dev_deployed" =~ ^(false|0|no)$ ]]; then
                TARGET_PORT="${TARGET_SSH_DEFAULT_PORT}"
            elif [[ -n "${DEV_PORT:-}" ]]; then
                TARGET_PORT="${DEV_PORT}"
            else
                TARGET_PORT="${TARGET_SSH_DEFAULT_PORT}"
            fi
            TARGET_DEPLOYED="${dev_deployed:-false}"
            TARGET_USER="${DEV_USER:-}"
            TARGET_AUTH_METHOD="${DEV_AUTH_METHOD:-password}"
            TARGET_PASS="${DEV_PASS:-}"
            TARGET_SSH_KEY="${DEV_SSH_KEY:-}"
            TARGET_DOMAIN="${DEV_DOMAIN:-}"
            TARGET_SSL_MODE="${DEV_SSL_MODE:-self-signed}"
            TARGET_CERTBOT_EMAIL="${DEV_CERTBOT_EMAIL:-}"
            TARGET_SUDO_PASS="${DEV_SUDO_PASS:-}"
            TARGET_SMTP_HOST="${DEV_SMTP_HOST:-${SMTP_HOST:-}}"
            TARGET_SMTP_PORT="${DEV_SMTP_PORT:-${SMTP_PORT:-}}"
            TARGET_SMTP_USER="${DEV_SMTP_USER:-${SMTP_USER:-}}"
            TARGET_SMTP_PASS="${DEV_SMTP_PASS:-${SMTP_PASS:-}}"
            TARGET_SMTP_ADMIN_EMAIL="${DEV_SMTP_ADMIN_EMAIL:-${SMTP_ADMIN_EMAIL:-}}"
            TARGET_SMTP_SENDER_NAME="${DEV_SMTP_SENDER_NAME:-${SMTP_SENDER_NAME:-}}"
            ;;
        stage)
            TARGET_HOST="${STAGE_HOST:-}"
            TARGET_SSH_DEFAULT_PORT="${STAGE_SSH_DEFAULT_PORT:-${STAGE_DEFAULT_SSH_PORT:-${DEFAULT_SSH_PORT}}}"
            TARGET_SSH_CUSTOM_PORT="${STAGE_SSH_CUSTOM_PORT:-${STAGE_CUSTOM_SSH_PORT:-${DEFAULT_HARDENED_SSH_PORT}}}"
            local stage_deployed="${STAGE_DEPLOYED:-}"
            if [[ "$stage_deployed" =~ ^(true|1|yes)$ ]]; then
                TARGET_PORT="${TARGET_SSH_CUSTOM_PORT}"
            elif [[ "$stage_deployed" =~ ^(false|0|no)$ ]]; then
                TARGET_PORT="${TARGET_SSH_DEFAULT_PORT}"
            elif [[ -n "${STAGE_PORT:-}" ]]; then
                TARGET_PORT="${STAGE_PORT}"
            else
                TARGET_PORT="${TARGET_SSH_DEFAULT_PORT}"
            fi
            TARGET_DEPLOYED="${stage_deployed:-false}"
            TARGET_USER="${STAGE_USER:-}"
            TARGET_AUTH_METHOD="${STAGE_AUTH_METHOD:-key}"
            TARGET_PASS="${STAGE_PASS:-}"
            TARGET_SSH_KEY="${STAGE_SSH_KEY:-}"
            TARGET_DOMAIN="${STAGE_DOMAIN:-}"
            TARGET_SSL_MODE="${STAGE_SSL_MODE:-letsencrypt}"
            TARGET_CERTBOT_EMAIL="${STAGE_CERTBOT_EMAIL:-}"
            TARGET_SUDO_PASS="${STAGE_SUDO_PASS:-}"
            TARGET_SMTP_HOST="${STAGE_SMTP_HOST:-${SMTP_HOST:-}}"
            TARGET_SMTP_PORT="${STAGE_SMTP_PORT:-${SMTP_PORT:-}}"
            TARGET_SMTP_USER="${STAGE_SMTP_USER:-${SMTP_USER:-}}"
            TARGET_SMTP_PASS="${STAGE_SMTP_PASS:-${SMTP_PASS:-}}"
            TARGET_SMTP_ADMIN_EMAIL="${STAGE_SMTP_ADMIN_EMAIL:-${SMTP_ADMIN_EMAIL:-}}"
            TARGET_SMTP_SENDER_NAME="${STAGE_SMTP_SENDER_NAME:-${SMTP_SENDER_NAME:-}}"
            ;;
        prod)
            TARGET_HOST="${PROD_HOST:-}"
            TARGET_SSH_DEFAULT_PORT="${PROD_SSH_DEFAULT_PORT:-${PROD_DEFAULT_SSH_PORT:-${DEFAULT_SSH_PORT}}}"
            TARGET_SSH_CUSTOM_PORT="${PROD_SSH_CUSTOM_PORT:-${PROD_CUSTOM_SSH_PORT:-${DEFAULT_HARDENED_SSH_PORT}}}"
            local prod_deployed="${PROD_DEPLOYED:-}"
            if [[ "$prod_deployed" =~ ^(true|1|yes)$ ]]; then
                TARGET_PORT="${TARGET_SSH_CUSTOM_PORT}"
            elif [[ "$prod_deployed" =~ ^(false|0|no)$ ]]; then
                TARGET_PORT="${TARGET_SSH_DEFAULT_PORT}"
            elif [[ -n "${PROD_PORT:-}" ]]; then
                TARGET_PORT="${PROD_PORT}"
            else
                TARGET_PORT="${TARGET_SSH_DEFAULT_PORT}"
            fi
            TARGET_DEPLOYED="${prod_deployed:-false}"
            TARGET_USER="${PROD_USER:-}"
            TARGET_AUTH_METHOD="${PROD_AUTH_METHOD:-key}"
            TARGET_PASS="${PROD_PASS:-}"
            TARGET_SSH_KEY="${PROD_SSH_KEY:-}"
            TARGET_DOMAIN="${PROD_DOMAIN:-}"
            TARGET_SSL_MODE="${PROD_SSL_MODE:-letsencrypt}"
            TARGET_CERTBOT_EMAIL="${PROD_CERTBOT_EMAIL:-}"
            TARGET_SUDO_PASS="${PROD_SUDO_PASS:-}"
            TARGET_SMTP_HOST="${PROD_SMTP_HOST:-${SMTP_HOST:-}}"
            TARGET_SMTP_PORT="${PROD_SMTP_PORT:-${SMTP_PORT:-}}"
            TARGET_SMTP_USER="${PROD_SMTP_USER:-${SMTP_USER:-}}"
            TARGET_SMTP_PASS="${PROD_SMTP_PASS:-${SMTP_PASS:-}}"
            TARGET_SMTP_ADMIN_EMAIL="${PROD_SMTP_ADMIN_EMAIL:-${SMTP_ADMIN_EMAIL:-}}"
            TARGET_SMTP_SENDER_NAME="${PROD_SMTP_SENDER_NAME:-${SMTP_SENDER_NAME:-}}"
            ;;
        *)
            die "Invalid environment: '${env}'. Allowed values: dev, stage, prod"
            ;;
    esac

    # Resolve Jump Host configuration
    # Precedence: CLI flag CLI_USE_JUMP (1/0) > per-env <ENV>_USE_JUMP > config USE_JUMP_HOST > default false
    local use_jump="false"
    local env_upper="${env^^}"
    local env_use_jump_var="${env_upper}_USE_JUMP"
    local env_use_jump="${!env_use_jump_var:-}"
    if [[ "${CLI_USE_JUMP:-}" == "1" ]]; then
        use_jump="true"
    elif [[ "${CLI_USE_JUMP:-}" == "0" ]]; then
        use_jump="false"
    elif [[ -n "$env_use_jump" ]]; then
        if [[ "$env_use_jump" =~ ^(true|1|yes)$ ]]; then
            use_jump="true"
        else
            use_jump="false"
        fi
    elif [[ "${USE_JUMP_HOST:-false}" == "true" ]]; then
        use_jump="true"
    fi

    # Support legacy per-env jump hosts for backward compatibility
    local legacy_env_jump_host=""
    local legacy_env_jump_pass=""
    case "$env" in
        dev)
            legacy_env_jump_host="${DEV_JUMP_HOST:-}"
            legacy_env_jump_pass="${DEV_JUMP_PASS:-}"
            ;;
        stage)
            legacy_env_jump_host="${STAGE_JUMP_HOST:-}"
            legacy_env_jump_pass="${STAGE_JUMP_PASS:-}"
            ;;
        prod)
            legacy_env_jump_host="${PROD_JUMP_HOST:-}"
            legacy_env_jump_pass="${PROD_JUMP_PASS:-}"
            ;;
    esac

    # Prevent self-jump if target host matches jump host
    local candidate_jump_host="${legacy_env_jump_host:-${JUMP_HOST:-}}"
    if [[ "$TARGET_HOST" == "$candidate_jump_host" ]]; then
        use_jump="false"
    fi

    if [[ "$use_jump" == "true" ]]; then
        TARGET_USE_JUMP="true"
        TARGET_JUMP_HOST="${legacy_env_jump_host:-${JUMP_HOST:-}}"
        TARGET_JUMP_PORT="${JUMP_PORT:-${DEFAULT_SSH_PORT}}"
        if [[ -n "${TARGET_JUMP_HOST:-}" && "${TARGET_JUMP_HOST}" == "${DEV_HOST:-}" ]]; then
            if [[ "${DEV_DEPLOYED:-}" =~ ^(true|1|yes)$ ]]; then
                TARGET_JUMP_PORT="${DEV_SSH_CUSTOM_PORT:-${DEFAULT_HARDENED_SSH_PORT}}"
            fi
        fi
        TARGET_JUMP_USER="${JUMP_USER:-}"
        TARGET_JUMP_AUTH_METHOD="${JUMP_AUTH_METHOD:-key}"
        TARGET_JUMP_SSH_KEY="${JUMP_SSH_KEY:-}"
        TARGET_JUMP_PASS="${legacy_env_jump_pass:-${JUMP_PASS:-}}"

        if [[ -n "${TARGET_JUMP_HOST}" ]]; then
            if [[ "${TARGET_JUMP_HOST}" =~ @ ]]; then
                TARGET_JUMP_SPEC="${TARGET_JUMP_HOST}"
            elif [[ -n "${TARGET_JUMP_USER}" ]]; then
                TARGET_JUMP_SPEC="${TARGET_JUMP_USER}@${TARGET_JUMP_HOST}:${TARGET_JUMP_PORT}"
            else
                TARGET_JUMP_SPEC="${TARGET_JUMP_HOST}:${TARGET_JUMP_PORT}"
            fi
        else
            TARGET_JUMP_SPEC=""
        fi
    else
        TARGET_USE_JUMP="false"
        TARGET_JUMP_HOST=""
        TARGET_JUMP_PORT=""
        TARGET_JUMP_USER=""
        TARGET_JUMP_AUTH_METHOD=""
        TARGET_JUMP_SSH_KEY=""
        TARGET_JUMP_PASS=""
        TARGET_JUMP_SPEC=""
    fi

    # Global stack parameters
    INSTALL_DIR="${STACK_INSTALL_DIR:-/opt/supabase-project}"
    COMPOSE_OVERRIDES="${STACK_COMPOSE_OVERRIDES:-logs:nginx}"
    ENABLE_S3_PROTOCOL="${STACK_ENABLE_S3_PROTOCOL:-true}"
    REMOVE_SUPERUSER="${STACK_REMOVE_SUPERUSER:-true}"
    ENABLE_CUSTOM_EMAIL="${STACK_ENABLE_CUSTOM_EMAIL:-true}"
    TARGET_MCP_MODE="${MCP_MODE:-${DEFAULT_MCP_MODE}}"
    TARGET_MCP_LOCAL_PORT="${MCP_LOCAL_PORT:-${DEFAULT_MCP_LOCAL_PORT}}"

    # Global security & hardening parameters
    TARGET_SERVER_PROFILE="${SERVER_PROFILE:-standalone}"
    TARGET_SSH_PORT="${TARGET_SSH_CUSTOM_PORT:-${DEFAULT_HARDENED_SSH_PORT}}"
    TARGET_SSH_PUBLIC_KEY="${SSH_PUBLIC_KEY:-}"
    TARGET_DOCKER_REGISTRY_MIRROR="${DOCKER_REGISTRY_MIRROR:-${DEFAULT_DOCKER_REGISTRY_MIRROR}}"

    # Global monitoring parameters
    TARGET_MONITORING_ENGINE="${MONITORING_ENGINE:-victoriametrics}"
    TARGET_VM_RETENTION="${VICTORIAMETRICS_RETENTION:-1m}"
    TARGET_VM_URL="${VICTORIA_METRICS_URL:-http://${DEFAULT_LOOPBACK_IP}:${DEFAULT_VM_PORT}}"

    # Global Telegram Watchdog & Bot parameters
    TARGET_TG_BOT_TOKEN="${TELEGRAM_BOT_TOKEN:-}"
    TARGET_TG_OWNER_ID="${TELEGRAM_OWNER_ID:-}"
    TARGET_ALERT_CPU="${ALERT_CPU_THRESHOLD:-${DEFAULT_ALERT_CPU_THRESHOLD}}"
    TARGET_ALERT_RAM="${ALERT_RAM_THRESHOLD:-${DEFAULT_ALERT_RAM_THRESHOLD}}"
    TARGET_ALERT_DISK="${ALERT_DISK_THRESHOLD:-${DEFAULT_ALERT_DISK_THRESHOLD}}"
    TARGET_ALERT_INTERVAL="${ALERT_CHECK_INTERVAL:-${DEFAULT_ALERT_INTERVAL_SEC}}"
    TARGET_ALERT_COOLDOWN="${ALERT_COOLDOWN_SEC:-${DEFAULT_ALERT_COOLDOWN_SEC}}"

    # Validate essential host settings
    if [[ -z "$TARGET_HOST" ]]; then
        die "Host is not configured for environment '${env}'. Check ${ACTIVE_CONFIG_FILE}"
    fi

    if [[ -z "$TARGET_USER" ]]; then
        die "User is not configured for environment '${env}'. Check ${ACTIVE_CONFIG_FILE}"
    fi
}

# Update active configuration file with deployed status flag
update_config_deployed_flag() {
    local env="$1"
    local status="${2:-true}"
    local cfg_file="${ACTIVE_CONFIG_FILE}"

    if [[ ! -f "$cfg_file" ]]; then
        return 0
    fi

    local real_cfg
    real_cfg="$(readlink -f "$cfg_file")"

    local env_var=""
    case "$env" in
        dev) env_var="DEV_DEPLOYED" ;;
        stage) env_var="STAGE_DEPLOYED" ;;
        prod) env_var="PROD_DEPLOYED" ;;
        *) return 0 ;;
    esac

    (
        flock -x 200
        backup_file "$real_cfg"

        if grep -q "^${env_var}=" "$real_cfg"; then
            sed -i -e "s|^${env_var}=.*$|${env_var}=\"${status}\"|" "$real_cfg"
        else
            echo "${env_var}=\"${status}\"" >> "$real_cfg"
        fi
        log_info "Updated ${env_var}=\"${status}\" in ${real_cfg}."

        # If dev host was hardened and is acting as central jump host, update JUMP_PORT
        if [[ "$env" == "dev" && "$status" =~ ^(true|1|yes)$ ]]; then
            if grep -q "^JUMP_HOST=\"${DEV_HOST}\"" "$real_cfg"; then
                local new_jump_p="${DEV_SSH_CUSTOM_PORT:-${DEFAULT_HARDENED_SSH_PORT}}"
                if grep -q "^JUMP_PORT=" "$real_cfg"; then
                    sed -i -e "s|^JUMP_PORT=.*$|JUMP_PORT=\"${new_jump_p}\"|" "$real_cfg"
                fi
                log_info "Updated central JUMP_PORT=\"${new_jump_p}\" in ${real_cfg}."
            fi
        fi
    ) 200>"/tmp/supa_cfg.lock"
}

# Backward compatibility alias for legacy callers
update_config_ssh_port() {
    local env="$1"
    local new_port="${2:-}"
    update_config_deployed_flag "$env" "true"
}
