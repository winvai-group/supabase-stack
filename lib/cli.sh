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
# shellcheck source=lib/docker_perimeter.sh
source "$(dirname "${BASH_SOURCE[0]}")/docker_perimeter.sh"
# shellcheck source=lib/deploy.sh
source "$(dirname "${BASH_SOURCE[0]}")/deploy.sh"

_resolve_cli_version() {
    if [[ -n "${VERSION:-}" ]]; then
        printf '%s' "$VERSION"
        return 0
    fi
    local vf
    vf="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/VERSION"
    if [[ -f "$vf" ]]; then
        tr -d '[:space:]' <"$vf"
        return 0
    fi
    printf '1.0.0'
}

print_usage() {
    cat <<EOF
Supabase Stack Orchestrator v$(_resolve_cli_version)

Usage: $(basename "$0") [options] <command> [args...]

Global Options:
  -e, --env <dev|stage|prod>   Target environment (default: dev)
  -c, --config <file>          Custom config file (default: config/supabase-stack.conf)
  -j, --jump, --use-jump       Route operations via centralized Jump Host (bastion)
  --no-jump, --direct          Force direct SSH connection (bypass Jump Host)
  --clean-known-hosts          Safely prune stale known_hosts keys before execution
  --update-supabase-master     Clone or update local supabase-master from official upstream Git
  -s, --studio-credentials    Show Supabase Studio URL, login and password
  -h, --help                   Show this help message and exit
  -v, --version                Show version information and exit

Deployment & Lifecycle Commands:
  setup | init [options]       Bootstrap target host, Docker perimeter, sync files, and start stack
                               Flags: --skip-deps, --with-aws, -p|--project-dir <dir>, -y|--yes,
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
  rotate-new-api-keys | rotate-keys [--update-env] Rotate opaque API keys with masked console output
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
  studio-credentials | studio-creds Print Supabase Studio URL, username, and password

Verification, Perimeter & Helpers:
  check-urls                   Check accessibility of external upstream mirrors & APIs
  update-supabase-master       Clone or update local supabase-master from official upstream Git
  check-connection             Test SSH connectivity to the target host
  clean-known-hosts            Safely remove stale host keys for target & jump hosts
  refresh-known-hosts          Prune stale keys and scan fresh host keys into known_hosts
  docker-perimeter | perimeter Configure autonomous DOCKER-USER container perimeter isolation
  check-perimeter              Verify DOCKER-USER chain isolation and IPv4 forwarding
  verify                       Run end-to-end service health & perimeter checks
  reboot [--wait|-w]           Gracefully reboot target host (with optional recovery wait)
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

# shellcheck disable=SC2034 # Sets CLI_* / *_FLAG globals consumed by bin/supabase-stack
parse_global_cli_args() {
    CLI_ARGS=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -e | --env)
                TARGET_ENV="$2"
                shift 2
                ;;
            -c | --config)
                CUSTOM_CONFIG="$2"
                shift 2
                ;;
            -j | --jump | --use-jump)
                export CLI_USE_JUMP=1
                shift
                ;;
            --no-jump | --direct)
                export CLI_USE_JUMP=0
                shift
                ;;
            --clean-known-hosts)
                CLEAN_KNOWN_HOSTS_FLAG=1
                shift
                ;;
            --update-supabase-master)
                UPDATE_SUPABASE_MASTER_FLAG=1
                shift
                ;;
            -s | --studio-credentials | --studio-creds)
                SHOW_STUDIO_CREDS_FLAG=1
                shift
                ;;
            -h | --help)
                print_usage
                exit 0
                ;;
            -v | --version)
                echo "supabase-stack v$(_resolve_cli_version)"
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
    die "Connection failed to ${TARGET_HOST}:${TARGET_PORT}"
}

cmd_setup() {
    local skip_deps=0
    local with_aws=0
    local custom_dir=""

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --skip-deps)
                skip_deps=1
                shift
                ;;
            --with-aws)
                with_aws=1
                shift
                ;;
            -j | --jump | --use-jump)
                export CLI_USE_JUMP=1
                resolve_env "$TARGET_ENV"
                shift
                ;;
            --no-jump | --direct)
                export CLI_USE_JUMP=0
                resolve_env "$TARGET_ENV"
                shift
                ;;
            --clean-known-hosts)
                # shellcheck disable=SC2034 # Global flag inspected by callers
                CLEAN_KNOWN_HOSTS_FLAG=1
                ssh_auto_remediate_known_hosts
                shift
                ;;
            -p | --project-dir)
                custom_dir="$2"
                shift 2
                ;;
            -y | --yes)
                # Accepted for non-interactive CLI compatibility (setup is already non-interactive)
                shift
                ;;
            --update-images)
                export UPDATE_IMAGES=1
                shift
                ;;
            --skip-image-cache | --no-image-cache)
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
        # shellcheck disable=SC2034 # Shared install directory consumed by sourced deploy/sync modules
        INSTALL_DIR="$custom_dir"
    fi

    validate_certbot_email "${TARGET_SSL_MODE:-}" "${TARGET_CERTBOT_EMAIL:-}"
    build_compose_file_list "$(resolve_local_vendor_dir)" "${COMPOSE_OVERRIDES-logs:nginx}" "${TARGET_MCP_MODE:-${DEFAULT_MCP_MODE}}" >/dev/null

    prepare_target_host "$skip_deps" "$with_aws"
    sync_project_files
    configure_target_env
    start_target_stack
}

cmd_reboot() {
    local wait_flag=0
    local timeout_sec=120
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -w | --wait)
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
        --windows | -w)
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
