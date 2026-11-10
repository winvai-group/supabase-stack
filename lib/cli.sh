#!/usr/bin/env bash
# ==============================================================================
# lib/cli.sh - CLI argument parsing, usage rendering & command dispatch helpers
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_CLI_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_CLI_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/known_hosts.sh
source "$(dirname "${BASH_SOURCE[0]}")/known_hosts.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"
# shellcheck source=lib/hosts.sh
source "$(dirname "${BASH_SOURCE[0]}")/hosts.sh"
# shellcheck source=lib/harden.sh
source "$(dirname "${BASH_SOURCE[0]}")/harden.sh"
# shellcheck source=lib/deploy.sh
source "$(dirname "${BASH_SOURCE[0]}")/deploy.sh"

print_usage() {
    cat <<EOF
Supabase Stack Orchestrator v${VERSION:-1.1.0}

Usage: $(basename "$0") [options] <command> [args...]

Global Options:
  -e, --env <dev|stage|prod>   Target environment (default: dev)
  -c, --config <file>          Custom config file (default: config/supabase-stack.conf)
  -j, --jump, --use-jump       Route operations via centralized Jump Host (bastion)
  --no-jump, --direct          Force direct SSH connection (bypass Jump Host)
  --clean-known-hosts          Safely prune stale known_hosts keys before execution
  -s, --studio-credentials    Show Supabase Studio URL, login and password
  -h, --help                   Show this help message and exit
  -v, --version                Show version information and exit

Deployment & Lifecycle Commands:
  harden                       Harden target host (standalone firewall, custom SSH port, access user, VM)
  setup [options]              Bootstrap target host, sync files, and start stack
                               Flags: --harden, --skip-deps, --with-aws, -p|--project-dir <dir>, -y|--yes,
                                      -j|--jump, --no-jump, --clean-known-hosts,
                                      --update-images, --skip-image-cache, --force-renewal
  start | up                   Start the stack (docker compose up -d --wait)
  stop | down                  Stop the stack (docker compose down)
  restart [svc...]             Restart the stack or specific services (--except supported)
  recreate [svc...]            Force-recreate the stack or services (--except supported)
  status | ps                  Show running service status
  logs [service]               Follow logs for stack or specific service
  pull                         Pull container images
  update [options]             Update stack via upstream update.sh (--dry-run, --to, --from, -y)
  reset [-y]                   Reset stack data and containers via upstream reset.sh (-y)

Cryptographic & Key Management Commands:
  generate-keys [--update-env] Generate secrets & JWT keys with masked console output
  add-new-auth-keys [--update-env] Generate EC keypair & opaque keys with masked output
  rotate-new-api-keys [--update-env] Rotate opaque API keys with masked console output
  upgrade-pg17 [--yes]         Upgrade PostgreSQL from 15 to 17 via upstream upgrade-pg17.sh
  db-passwd                    Update database passwords via upstream db-passwd.sh
  reassign-owner               Reassign public schema objects from supabase_admin to postgres

Configuration & Inspection:
  config                       Show active COMPOSE_FILE list
  config add <name>...         Add compose override (e.g., logs, nginx, pg17)
  config remove <name>...      Remove compose override
  compose-config               Dump fully-resolved docker compose config
  secrets                      Display database passwords, JWT, and API keys
  inspect <service>            Run docker inspect on container
  printenv <service>           Print environment variables of container
  studio-credentials           Print Supabase Studio URL, username, and password

Verification & Helpers:
  check-urls                   Check accessibility of external upstream mirrors & APIs
  check-connection             Test SSH connectivity to the target host
  clean-known-hosts            Safely remove stale host keys for target & jump hosts
  refresh-known-hosts          Prune stale keys and scan fresh host keys into known_hosts
  verify                       Run end-to-end service health checks
  security-check               Inspect security hardening and active ports
  reboot [--wait|-w]           Gracefully reboot target host (with optional recovery wait)
  tg-bot <command>             Manage Telegram bot (start|stop|status|test)
  remove-superuser             Enforce non-superuser model & reassign DB objects
  hosts [options]              Display or apply domain hosts entry (--windows, --apply)
  export-dev-ca                Export Dev Root CA certificate for Windows 11 trust store

Model Context Protocol (MCP) Commands:
  mcp-tunnel [env] [--port <p>] [-d]  Establish secure SSH tunnel to Studio MCP server
  mcp-tunnel stop [env]               Terminate active background MCP SSH tunnel (alias: mcp-tunnel-stop)
  mcp-config [env] [--port <p>]       Generate AI client config snippets (Google Antigravity)
  mcp-status [env]                    Inspect active MCP security mode and loopback bindings

Certificate & Image Caching (Untracked):
  backup-certs                 Back up remote SSL certificates to local cache
  restore-certs                Restore cached SSL certificates to target volume
  cert-status                  Display SSL certificate cache status
  cache-images                 Save target container images to local image cache
  load-images                  Load locally cached container images to target host
  update-images                Pull latest images from registry and refresh local cache
  image-status                 Display container image cache details & manifest

EOF
}

parse_global_cli_args() {
    CLI_ARGS=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -e|--env)
                TARGET_ENV="$2"
                shift 2
                ;;
            -c|--config)
                CUSTOM_CONFIG="$2"
                shift 2
                ;;
            -j|--jump|--use-jump)
                export CLI_USE_JUMP=1
                shift
                ;;
            --no-jump|--direct)
                export CLI_USE_JUMP=0
                shift
                ;;
            --clean-known-hosts)
                CLEAN_KNOWN_HOSTS_FLAG=1
                shift
                ;;
            -s|--studio-credentials|--studio-creds)
                SHOW_STUDIO_CREDS_FLAG=1
                shift
                ;;
            -h|--help)
                print_usage
                exit 0
                ;;
            -v|--version)
                echo "supabase-stack v${VERSION:-1.1.0}"
                exit 0
                ;;
            *)
                break
                ;;
        esac
    done
    CLI_ARGS=("$@")
}

cmd_check_connection() {
    log_step "Testing connection to ${TARGET_USER}@${TARGET_HOST}:${TARGET_PORT} (Environment: ${TARGET_ENV})"
    if remote_exec "uname -a" "${DEFAULT_SSH_CHECK_TIMEOUT_SEC:-15}"; then
        log_info "Connection successful!"
        return 0
    fi

    local default_p="${TARGET_SSH_DEFAULT_PORT:-${DEFAULT_SSH_PORT}}"
    local custom_p="${TARGET_SSH_CUSTOM_PORT:-${DEFAULT_HARDENED_SSH_PORT}}"
    if [[ "$TARGET_PORT" != "$default_p" ]]; then
        log_info "Connection to port ${TARGET_PORT} failed. Probing default SSH port ${default_p}..."
        local saved_p="$TARGET_PORT"
        TARGET_PORT="$default_p"
        if remote_exec "uname -a" "${DEFAULT_SSH_CHECK_TIMEOUT_SEC:-15}"; then
            log_warn "Host is listening on default SSH port ${default_p}, but configured port is ${saved_p}."
            log_info "Run './bin/supabase-stack -e ${TARGET_ENV} harden' to migrate to custom port, or update ${ACTIVE_CONFIG_FILE}."
            TARGET_PORT="$saved_p"
            return 0
        fi
        TARGET_PORT="$saved_p"
    elif [[ "$TARGET_PORT" != "$custom_p" ]]; then
        log_info "Connection to port ${TARGET_PORT} failed. Probing custom hardened SSH port ${custom_p}..."
        local saved_p="$TARGET_PORT"
        TARGET_PORT="$custom_p"
        if remote_exec "uname -a" "${DEFAULT_SSH_CHECK_TIMEOUT_SEC:-15}"; then
            log_warn "Host is already hardened and listening on custom port ${custom_p}, but configured port is ${saved_p}."
            log_info "Update ${ACTIVE_CONFIG_FILE} or use -p ${custom_p}."
            TARGET_PORT="$saved_p"
            return 0
        fi
        TARGET_PORT="$saved_p"
    fi
    die "Connection failed to ${TARGET_HOST}:${TARGET_PORT}"
}

cmd_setup() {
    local skip_deps=0
    local with_aws=0
    local custom_dir=""
    local assume_yes=0
    local do_harden=0

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --harden)
                do_harden=1
                shift
                ;;
            --skip-deps)
                skip_deps=1
                shift
                ;;
            --with-aws)
                with_aws=1
                shift
                ;;
            -j|--jump|--use-jump)
                export CLI_USE_JUMP=1
                resolve_env "$TARGET_ENV"
                shift
                ;;
            --no-jump|--direct)
                export CLI_USE_JUMP=0
                resolve_env "$TARGET_ENV"
                shift
                ;;
            --clean-known-hosts)
                CLEAN_KNOWN_HOSTS_FLAG=1
                ssh_auto_remediate_known_hosts
                shift
                ;;
            -p|--project-dir)
                custom_dir="$2"
                shift 2
                ;;
            -y|--yes)
                assume_yes=1
                shift
                ;;
            --update-images)
                export UPDATE_IMAGES=1
                shift
                ;;
            --skip-image-cache|--no-image-cache)
                export SKIP_IMAGE_CACHE=1
                shift
                ;;
            --force-renewal)
                export FORCE_CERT_RENEWAL=1
                shift
                ;;
            *)
                break
                ;;
        esac
    done

    if [[ -n "$custom_dir" ]]; then
        INSTALL_DIR="$custom_dir"
    fi

    if [[ "$do_harden" -eq 1 ]]; then
        harden_target_host "$TARGET_ENV"
    fi

    prepare_target_host "$skip_deps" "$with_aws"
    sync_project_files
    configure_target_env
    start_target_stack
    update_config_deployed_flag "$TARGET_ENV" "true"
}

cmd_security_check() {
    local target_host="${TARGET_HOST:-localhost}"
    local target_env="${TARGET_ENV:-dev}"
    log_step "Running security check on ${target_host} (Environment: ${target_env})"
    local default_ssh_p="${TARGET_SSH_DEFAULT_PORT:-${DEFAULT_SSH_PORT}}"
    local custom_ssh_p="${TARGET_SSH_CUSTOM_PORT:-${DEFAULT_HARDENED_SSH_PORT}}"
    local http_p="${HTTP_PORT:-${DEFAULT_HTTP_PORT}}"
    local https_p="${HTTPS_PORT:-${DEFAULT_HTTPS_PORT}}"
    local check_script="
set -Eeuo pipefail
echo '=== 1. Active Listening Ports ==='
ss -tuln | grep -E ':('${http_p}'|'${https_p}'|'${custom_ssh_p}'|'${default_ssh_p}')\b' || true

echo ''
echo '=== 2. Firewall Perimeter Policy ==='
iptables -L INPUT -n --line-numbers 2>/dev/null | head -n 12 || true

echo ''
echo '=== 3. Interactive User Accounts ==='
grep -E ':(1[0-9]{3}):' /etc/passwd || true

echo ''
echo '=== 4. VictoriaMetrics & Security Daemons ==='
systemctl is-active victoria-metrics node_exporter supabase-exporter.timer supabase-watchdog || true
"
    remote_sudo "$check_script" "${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}"
}

cmd_reboot() {
    local wait_flag=0
    local timeout_sec=120
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -w|--wait)
                wait_flag=1
                shift
                ;;
            --timeout)
                timeout_sec="$2"
                shift 2
                ;;
            *)
                break
                ;;
        esac
    done
    execute_target_reboot "$wait_flag" "$timeout_sec"
}

cmd_hosts() {
    case "${1:-}" in
        --windows|-w)
            show_windows_hosts
            ;;
        --apply)
            apply_hosts
            ;;
        *)
            show_hosts
            ;;
    esac
}
