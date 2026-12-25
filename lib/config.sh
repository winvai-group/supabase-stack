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
        die "Configuration file not found: ${cfg_path}. Copy config/supabase-stack.conf.example to config/supabase-stack.conf, run 'chmod 600 config/supabase-stack.conf', and configure your hosts."
    fi

    # Verify ownership and restrictive permissions before sourcing live config files
    if [[ "$cfg_path" != *.example ]]; then
        local cur_uid file_uid file_mode
        cur_uid="$(id -u)"
        file_uid="$(stat -c '%u' "$cfg_path" 2>/dev/null || echo '')"
        file_mode="$(stat -c '%a' "$cfg_path" 2>/dev/null || echo '')"
        if [[ -n "$file_uid" && "$file_uid" != "$cur_uid" && "$cur_uid" != "0" ]]; then
            die "Insecure ownership on '${cfg_path}' (uid=${file_uid}, expected=${cur_uid}). Refusing to source."
        fi
        if [[ -n "$file_mode" && "$file_mode" != "600" && "$file_mode" != "400" ]]; then
            die "Insecure permissions '${file_mode}' on '${cfg_path}' (expected 600). Run: chmod 600 '${cfg_path}'"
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
}

# Resolve active profile variables based on environment
# shellcheck disable=SC2034 # Populates global TARGET_* and STACK_* state for sourcing callers
resolve_env() {
    local env="$1"
    TARGET_ENV="$env"

    case "$env" in
        dev)
            TARGET_HOST="${DEV_HOST:-}"
            TARGET_PORT="${DEV_PORT:-${DEFAULT_SSH_PORT}}"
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
            TARGET_PORT="${STAGE_PORT:-${DEFAULT_SSH_PORT}}"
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
            TARGET_PORT="${PROD_PORT:-${DEFAULT_SSH_PORT}}"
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
    COMPOSE_OVERRIDES="${STACK_COMPOSE_OVERRIDES-logs:nginx}"
    ENABLE_S3_PROTOCOL="${STACK_ENABLE_S3_PROTOCOL:-true}"
    REMOVE_SUPERUSER="${STACK_REMOVE_SUPERUSER:-true}"
    ENABLE_CUSTOM_EMAIL="${STACK_ENABLE_CUSTOM_EMAIL:-true}"
    TARGET_MCP_MODE="${MCP_MODE:-${DEFAULT_MCP_MODE}}"
    TARGET_MCP_LOCAL_PORT="${MCP_LOCAL_PORT:-${DEFAULT_MCP_LOCAL_PORT}}"
    TARGET_DOCKER_REGISTRY_MIRROR="${DOCKER_REGISTRY_MIRROR:-${DEFAULT_DOCKER_REGISTRY_MIRROR}}"
    SUPABASE_UPSTREAM_REPO="${SUPABASE_UPSTREAM_REPO:-${DEFAULT_SUPABASE_UPSTREAM_REPO}}"
    SUPABASE_UPSTREAM_REF="${SUPABASE_UPSTREAM_REF:-${DEFAULT_SUPABASE_UPSTREAM_REF}}"
    SUPABASE_UPSTREAM_DEPTH="${SUPABASE_UPSTREAM_DEPTH:-${DEFAULT_SUPABASE_UPSTREAM_DEPTH}}"

    # Edge proxy ports, bind address & host port-conflict policy
    HTTP_PORT="${HTTP_PORT:-${DEFAULT_HTTP_PORT}}"
    HTTPS_PORT="${HTTPS_PORT:-${DEFAULT_HTTPS_PORT}}"
    PROXY_BIND_ADDR="${PROXY_BIND_ADDR:-${DEFAULT_PROXY_BIND_ADDR}}"
    PORT_CONFLICT_POLICY="${PORT_CONFLICT_POLICY:-${DEFAULT_PORT_CONFLICT_POLICY}}"
    TARGET_HTTP_PORT="${HTTP_PORT}"
    TARGET_HTTPS_PORT="${HTTPS_PORT}"
    TARGET_PROXY_BIND_ADDR="${PROXY_BIND_ADDR}"
    TARGET_PORT_CONFLICT_POLICY="${PORT_CONFLICT_POLICY}"

    if ! [[ "${HTTP_PORT}" =~ ^[0-9]+$ ]] || ((HTTP_PORT < 1 || HTTP_PORT > 65535)); then
        die "Invalid HTTP_PORT: '${HTTP_PORT}'. Must be an integer between 1 and 65535."
    fi
    if ! [[ "${HTTPS_PORT}" =~ ^[0-9]+$ ]] || ((HTTPS_PORT < 1 || HTTPS_PORT > 65535)); then
        die "Invalid HTTPS_PORT: '${HTTPS_PORT}'. Must be an integer between 1 and 65535."
    fi
    if [[ -z "${PROXY_BIND_ADDR}" ]]; then
        die "Invalid PROXY_BIND_ADDR: value cannot be empty."
    fi
    case "${PORT_CONFLICT_POLICY}" in
        fail | stop-host-nginx) ;;
        *)
            die "Invalid PORT_CONFLICT_POLICY: '${PORT_CONFLICT_POLICY}'. Allowed values: fail, stop-host-nginx"
            ;;
    esac

    # Validate essential host settings
    if [[ -z "$TARGET_HOST" ]]; then
        die "Host is not configured for environment '${env}'. Check ${ACTIVE_CONFIG_FILE}"
    fi

    if [[ -z "$TARGET_USER" ]]; then
        die "User is not configured for environment '${env}'. Check ${ACTIVE_CONFIG_FILE}"
    fi
}

# Resolve local upstream Supabase docker directory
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
        common_git=$(git -C "$(dirname "${BASH_SOURCE[0]}")/.." rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)
        if [[ -n "$common_git" && -d "$(dirname "$common_git")/supabase-master/docker" ]]; then
            echo "$(dirname "$common_git")/supabase-master/docker"
            return 0
        fi
    fi

    echo "$candidate"
}

# Build colon-separated COMPOSE_FILE value from COMPOSE_OVERRIDES and MCP_MODE,
# validating each referenced compose file exists in the local vendor directory.
build_compose_file_list() {
    local docker_dir="${1:-$(resolve_local_vendor_dir)}"
    local overrides="${2-${COMPOSE_OVERRIDES-logs:nginx}}"
    local mcp_mode="${3:-${TARGET_MCP_MODE:-${DEFAULT_MCP_MODE}}}"

    if [[ ! -f "${docker_dir}/docker-compose.yml" ]]; then
        die "Base compose file not found: ${docker_dir}/docker-compose.yml"
    fi

    local -a files=("docker-compose.yml")
    local -a tokens=()
    if [[ -n "$overrides" ]]; then
        IFS=':' read -ra tokens <<<"$overrides"
        local tok fname
        for tok in "${tokens[@]}"; do
            [[ -z "$tok" ]] && continue
            [[ "$tok" == "custom" || "$tok" == "mcp" ]] && continue
            fname="docker-compose.${tok}.yml"
            if [[ ! -f "${docker_dir}/${fname}" ]]; then
                die "Compose override '${tok}' not found: ${docker_dir}/${fname}"
            fi
            local already=0 existing
            for existing in "${files[@]}"; do
                [[ "$existing" == "$fname" ]] && already=1 && break
            done
            [[ "$already" -eq 0 ]] && files+=("$fname")
        done
    fi

    files+=("docker-compose.custom.yml")
    if [[ "$mcp_mode" == "ssh-tunnel" ]]; then
        files+=("docker-compose.mcp.yml")
    fi

    local IFS=':'
    echo "${files[*]}"
}

# Validate CERTBOT_EMAIL when SSL mode is letsencrypt (reject empty or placeholder emails)
validate_certbot_email() {
    local ssl_mode="${1:-${TARGET_SSL_MODE:-}}"
    local email="${2:-${TARGET_CERTBOT_EMAIL:-}}"

    if [[ "$ssl_mode" != "letsencrypt" ]]; then
        return 0
    fi

    if [[ -z "$email" || "$email" != *@* ]]; then
        die "Invalid CERTBOT_EMAIL '${email}' for letsencrypt SSL mode. Set a valid contact email in ${ACTIVE_CONFIG_FILE}."
    fi

    local email_domain="${email##*@}"
    email_domain="${email_domain,,}"
    case "$email_domain" in
        example.com | example.org | example.net | dev.local | localhost | *.local | *.localhost)
            die "Invalid CERTBOT_EMAIL '${email}' for letsencrypt SSL mode (placeholder domain '${email_domain}' is rejected by Let's Encrypt). Set a real email in ${ACTIVE_CONFIG_FILE}."
            ;;
    esac
}
