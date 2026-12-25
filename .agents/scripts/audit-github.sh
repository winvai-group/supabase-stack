#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/audit-github.sh - GitHub Governance & Standalone Hygiene Audit
# ==============================================================================
# Verifies:
# 1. Presence of required root governance & repository hygiene files.
# 2. Presence and YAML validity of .github/workflows/{ci,release}.yml.
# 3. Zero machine-specific file:// or user-home URIs in repository docs/scripts.
# 4. Zero cross-project references to external tools or projects anywhere in repo.
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.agents/scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

REPO_ROOT="$(get_repo_root)"
ERRORS=0

agent_log_step "Running GitHub Readiness & Standalone Identity Audit"

# 1. Required root governance files
REQUIRED_ROOT_FILES=(
    "VERSION"
    "CHANGELOG.md"
    "LICENSE"
    "SECURITY.md"
    "CONTRIBUTING.md"
    "Makefile"
    ".editorconfig"
    ".yamllint.yml"
    ".gitleaks.toml"
    ".pre-commit-config.yaml"
    ".github/workflows/ci.yml"
    ".github/workflows/release.yml"
)

for req in "${REQUIRED_ROOT_FILES[@]}"; do
    if [[ ! -f "${REPO_ROOT}/${req}" ]]; then
        agent_log_error "Missing required governance/CI file: ${req}"
        ERRORS=$((ERRORS + 1))
    fi
done

# 2. Validate VERSION SemVer format
if [[ -f "${REPO_ROOT}/VERSION" ]]; then
    ver="$(tr -d '[:space:]' <"${REPO_ROOT}/VERSION")"
    if ! [[ "$ver" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[a-zA-Z0-9.-]+)?$ ]]; then
        agent_log_error "Invalid SemVer in VERSION: '${ver}'"
        ERRORS=$((ERRORS + 1))
    fi
fi

# 3. Validate YAML files with PyYAML if available (use yaml.compose to allow Compose tags like !override)
if command -v python3 >/dev/null 2>&1 && python3 -c "import yaml" >/dev/null 2>&1; then
    while IFS= read -r yml_file; do
        if ! python3 -c "import sys, yaml; yaml.compose(open(sys.argv[1]))" "$yml_file" >/dev/null 2>&1; then
            agent_log_error "Invalid YAML syntax: ${yml_file#"${REPO_ROOT}"/}"
            ERRORS=$((ERRORS + 1))
        fi
    done < <(find "${REPO_ROOT}/.github" "${REPO_ROOT}/overlays" -maxdepth 4 -type f \( -name "*.yml" -o -name "*.yaml" \) 2>/dev/null)
fi

# 4. Build external-reference & machine-path regexes via concatenation so this
#    audit script scans itself without self-matching literals.
ext_pat='my-''server|server-''monitoring|linux-''hardening|Victoria''Metrics|Node ''Exporter|watch''dog|monitoring_''sec|telegram_''sec|telegram_''deploy|users_''sec|sshd_''sec|firewall_''sec|harden\.''sh'
path_pat='/home/''antigravity|file:///''home/'

# Collect all repository text files (excluding .git, supabase-master, cache, volumes)
while IFS= read -r file; do
    [[ -f "$file" ]] || continue
    rel="${file#"${REPO_ROOT}"/}"
    case "$rel" in
        .git | .git/* | supabase-master | supabase-master/* | cache/* | volumes/* | coverage | coverage/* | *.tar | *.tar.gz | *.png | *.jpg | *.svg)
            continue
            ;;
    esac

    if grep -qE "$ext_pat" "$file" 2>/dev/null; then
        agent_log_error "External project reference found in ${rel}:"
        grep -nE "$ext_pat" "$file" | head -n 5 >&2
        ERRORS=$((ERRORS + 1))
    fi

    if grep -qE "$path_pat" "$file" 2>/dev/null; then
        agent_log_error "Hardcoded machine-specific path found in ${rel}:"
        grep -nE "$path_pat" "$file" | head -n 5 >&2
        ERRORS=$((ERRORS + 1))
    fi
done < <(find "${REPO_ROOT}" -type f \
    -not -path "${REPO_ROOT}/.git/*" \
    -not -path "${REPO_ROOT}/supabase-master/*" \
    -not -path "${REPO_ROOT}/cache/*" \
    -not -path "${REPO_ROOT}/volumes/*" \
    -not -path "${REPO_ROOT}/coverage/*" 2>/dev/null | sort)

if [[ $ERRORS -eq 0 ]]; then
    agent_log_success "GitHub readiness, governance files, portable links, and standalone identity verified."
    exit 0
else
    agent_die "GitHub & standalone audit failed with ${ERRORS} violation(s)."
fi
