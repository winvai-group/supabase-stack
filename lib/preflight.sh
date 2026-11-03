#!/usr/bin/env bash
# ==============================================================================
# lib/preflight.sh - Pre-Flight Network, Mirror & URL Validation Engine
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================
# Centralizes external download URLs, vendor mirrors, and APIs.
# Validates availability before deployment to prevent broken mid-flight states.
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_PREFLIGHT_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_PREFLIGHT_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"

# Default Upstream & Vendor Mirror Catalog
readonly URL_DOCKER_GPG_DEBIAN="https://download.docker.com/linux/debian/gpg"
readonly URL_DOCKER_GPG_UBUNTU="https://download.docker.com/linux/ubuntu/gpg"
readonly URL_DOCKER_RPM_REPO="https://download.docker.com/linux/centos/docker-ce.repo"
readonly URL_AWS_CLI_V2="https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip"
readonly URL_VM_RELEASE="https://github.com/VictoriaMetrics/VictoriaMetrics/releases/download/v1.107.0/victoria-metrics-linux-amd64-v1.107.0.tar.gz"
readonly URL_TELEGRAM_API="https://api.telegram.org"
readonly URL_SUPABASE_UPSTREAM="https://github.com/supabase/supabase.git"

# Validate a single URL via HTTP HEAD / GET
# Arguments:
#   $1 - URL
#   $2 - Resource label
#   $3 - Optional: expected HTTP codes pattern (default: "200|301|302|404")
validate_external_url() {
    local url="$1"
    local label="$2"
    local expected_pattern="${3:-^(200|301|302|404)$}"
    local timeout="${DEFAULT_PREFLIGHT_TIMEOUT_SEC:-6}"
    local conn_timeout="${DEFAULT_CONNECT_TIMEOUT_SEC:-5}"

    local http_code
    http_code=$(curl -k -s -o /dev/null -w "%{http_code}" -I -L \
        -A "supabase-stack-preflight/1.0 (Linux; x86_64)" \
        --connect-timeout "$conn_timeout" \
        --max-time "$timeout" \
        "$url" 2>/dev/null || echo "TIMEOUT")

    if [[ -z "$http_code" || "$http_code" == "000" ]]; then
        http_code="TIMEOUT"
    fi

    if [[ "$http_code" =~ $expected_pattern ]]; then
        printf "  %-32s %-48s [ %b%s%b ]\n" "$label" "$url" "$COLOR_GREEN" "HTTP $http_code" "$COLOR_RESET"
        return 0
    elif [[ "$http_code" == "TIMEOUT" ]]; then
        printf "  %-32s %-48s [ %b%s%b ]\n" "$label" "$url" "$COLOR_RED" "TIMEOUT" "$COLOR_RESET"
        return 1
    else
        printf "  %-32s %-48s [ %b%s%b ]\n" "$label" "$url" "$COLOR_YELLOW" "HTTP $http_code" "$COLOR_RESET"
        return 1
    fi
}

# Master pre-flight sweep for external links
preflight_check_urls() {
    local fail_on_error="${1:-false}"
    local failures=0

    echo "================================================================================"
    echo "                   Pre-Flight External Link & Mirror Check"
    echo "================================================================================"

    validate_external_url "$URL_DOCKER_GPG_UBUNTU" "Docker CE GPG (Ubuntu)" || failures=$((failures + 1))
    validate_external_url "$URL_DOCKER_GPG_DEBIAN" "Docker CE GPG (Debian)" || failures=$((failures + 1))
    validate_external_url "$URL_DOCKER_RPM_REPO" "Docker CE Repo (RHEL/CentOS)" || failures=$((failures + 1))
    validate_external_url "$URL_AWS_CLI_V2" "AWS CLI v2 Bundle" || failures=$((failures + 1))
    validate_external_url "$URL_VM_RELEASE" "VictoriaMetrics Release" || failures=$((failures + 1))
    validate_external_url "$URL_TELEGRAM_API" "Telegram Bot API" || failures=$((failures + 1))
    validate_external_url "https://github.com/supabase/supabase" "Supabase Upstream Repo" || failures=$((failures + 1))

    echo "================================================================================"
    if [[ $failures -eq 0 ]]; then
        log_success "All external upstream mirrors and endpoints are reachable."
        return 0
    else
        log_warn "$failures external resource(s) were unreachable or timed out."
        if [[ "$fail_on_error" == "true" ]]; then
            die "Pre-flight validation failed. Check network connection or proxy settings before continuing."
        fi
        return 1
    fi
}
