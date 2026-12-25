#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/audit-magic-numbers.sh - Zero Hardcoded IPs, Domains & Ports
# ==============================================================================
# Audits bin/ and lib/ (excluding lib/constants.sh) to enforce the Zero Hardcoded
# Environment Data & Constants Registry invariant.
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.agents/scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

REPO_ROOT="$(get_repo_root)"
ERRORS=0

agent_log_step "Auditing bin/, lib/, overlays/, scripts/, tests/, .agents/ for hardcoded IPs, domains and raw service ports"

mapfile -t SCAN_FILES < <(
    find "${REPO_ROOT}/bin" "${REPO_ROOT}/lib" "${REPO_ROOT}/overlays" "${REPO_ROOT}/scripts" -type f \
        \( -name '*.sh' -o -name '*.yml' -o -name '*.yaml' -o -name '*.ps1' -o -name '*.psm1' -o -path '*/bin/supabase-stack' \) 2>/dev/null | sort
)

for filepath in "${SCAN_FILES[@]}"; do
    rel_path="${filepath#"${REPO_ROOT}"/}"
    [[ "$rel_path" == "lib/constants.sh" ]] && continue

    # 1. Check for hardcoded non-loopback/non-documentation IPv4 literals
    bad_ips="$(
        grep -nE '\b([0-9]{1,3}\.){3}[0-9]{1,3}\b' "$filepath" 2>/dev/null |
            grep -vE '^[0-9]+:[[:space:]]*#' |
            grep -vE '(127\.0\.0\.1|0\.0\.0\.0|192\.0\.2\.|198\.51\.100\.|203\.0\.113\.|10\.0\.0\.0/8|172\.16\.0\.0/12|192\.168\.0\.0/16|172\.18\.0\.1|[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/)' ||
            true
    )"
    if [[ -n "$bad_ips" ]]; then
        agent_log_error "Hardcoded IPv4 literal in ${rel_path}:"
        printf '%s\n' "$bad_ips" >&2
        ERRORS=$((ERRORS + 1))
    fi

    # 2. Check for raw service ports in iptables/ss/curl/ssh flags outside ${...:-default}
    # Skip declarative Compose port mappings in overlays/ where defaults belong
    if [[ "$rel_path" != overlays/* ]]; then
        bad_ports="$(
            grep -nE '(--dport[[:space:]]+[0-9]+|:[0-9]{2,5}([^0-9.]|$))' "$filepath" 2>/dev/null |
                grep -vE '^[0-9]+:[[:space:]]*(#|local TCP port)' |
                grep -vE '(\$\{[^}]*:-?[0-9]+\}|chown[[:space:]]+-R[[:space:]]+100:101|\$\{[a-zA-Z0-9_]+:[0-9]+:[0-9]+\}|YYYYMMDD|2024-11-05|localhost:[0-9]+/)' ||
                true
        )"
        if [[ -n "$bad_ports" ]]; then
            agent_log_error "Naked hardcoded port literal in ${rel_path} (use lib/constants.sh):"
            printf '%s\n' "$bad_ports" >&2
            ERRORS=$((ERRORS + 1))
        fi
    fi
done

# 3. Widened scan on tests/ and .agents/ for non-RFC/non-loopback IPv4 literals and non-placeholder domains
mapfile -t WIDENED_FILES < <(
    find "${REPO_ROOT}/tests" "${REPO_ROOT}/.agents" -type f \
        \( -name '*.sh' -o -name '*.bats' -o -name '*.py' -o -name '*.json' -o -name '*.md' \) 2>/dev/null | sort
)
for filepath in "${WIDENED_FILES[@]}"; do
    rel_path="${filepath#"${REPO_ROOT}"/}"
    bad_ips="$(
        grep -nE '\b([0-9]{1,3}\.){3}[0-9]{1,3}\b' "$filepath" 2>/dev/null |
            grep -vE '^[0-9]+:[[:space:]]*#' |
            grep -vE '(127\.0\.0\.1|0\.0\.0\.0|192\.0\.2\.|198\.51\.100\.|203\.0\.113\.|10\.0\.0\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|192\.168\.|256\.|1\.2\.3\.300|999\.|01\.2\.3\.4|1\.2\.3\.4|8\.8\.8\.8|1\.1\.1\.1|postgres:[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)' ||
            true
    )"
    if [[ -n "$bad_ips" ]]; then
        agent_log_error "Hardcoded non-documentation IPv4 literal in ${rel_path}:"
        printf '%s\n' "$bad_ips" >&2
        ERRORS=$((ERRORS + 1))
    fi

    # Flag suspicious real-looking URLs/domains outside documentation/vendor allowlist
    bad_domains="$(
        grep -noE 'https?://[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}' "$filepath" 2>/dev/null |
            grep -viE '://(localhost|dev\.localhost|example\.(com|org|net)|[^/]*\.example|[^/]*\.local|[^/]*\.test|[^/]*\.invalid|antigravity\.google|github\.com|api\.github\.com|raw\.githubusercontent\.com|supabase\.(com|io)|download\.docker\.com|awscli\.amazonaws\.com|acme-v02\.api\.letsencrypt\.org|letsencrypt\.org|registry-1\.docker\.io|hub\.docker\.com|gcr\.io|ghcr\.io|quay\.io|public\.ecr\.aws|docker\.io|ubuntu\.com|archive\.ubuntu\.com|security\.ubuntu\.com|ports\.ubuntu\.com|googleapis\.com|microsoft\.com|learn\.microsoft\.com|json-schema\.org|shellcheck\.net|owasp\.org|keepachangelog\.com|semver\.org|spdx\.org|conventionalcommits\.org|pre-commit\.com|shields\.io|codecov\.io|aquasec\.com|trivy\.dev|gitleaks\.io)' ||
            true
    )"
    if [[ -n "$bad_domains" ]]; then
        agent_log_error "Unallowlisted hardcoded domain/URL in ${rel_path} (use .example placeholder):"
        printf '%s\n' "$bad_domains" >&2
        ERRORS=$((ERRORS + 1))
    fi
done

if [[ $ERRORS -eq 0 ]]; then
    agent_log_success "Zero hardcoded IPs, unallowlisted domains, or naked service ports found."
    exit 0
else
    agent_die "Magic number audit failed with ${ERRORS} violation(s)."
fi
