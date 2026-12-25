#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/check-tools.sh - Verify Developer & CI Toolchain (11 Tools)
# ==============================================================================
# Checks all 11 required tools for supabase-stack development and CI:
#   Tools: shellcheck, shfmt, actionlint, yamllint, gitleaks, kcov, trivy,
#          docker (+ Compose v2), gh, jq, bats
# Also reports optional PowerShell linting availability (pwsh, PSScriptAnalyzer,
# Pester) without failing Linux environments where PowerShell is absent.
# Fails closed (exit 1) if any required tool is missing.
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.agents/scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

REQUIRED_TOOLS=(
    shellcheck
    shfmt
    actionlint
    yamllint
    gitleaks
    kcov
    trivy
    docker
    gh
    jq
    bats
)

MISSING_TOOLS=()

get_tool_version() {
    local tool="$1"
    local raw=""
    case "$tool" in
        shellcheck)
            raw="$(timeout 5s shellcheck --version 2>/dev/null | awk '/^version:/ {print $2; exit}' || true)"
            ;;
        shfmt)
            raw="$(timeout 5s shfmt --version 2>/dev/null | head -n 1 || true)"
            ;;
        actionlint)
            raw="$(timeout 5s actionlint --version 2>/dev/null | head -n 1 || true)"
            ;;
        yamllint)
            raw="$(timeout 5s yamllint --version 2>/dev/null | head -n 1 || true)"
            ;;
        gitleaks)
            raw="$(timeout 5s gitleaks version 2>/dev/null | head -n 1 || true)"
            ;;
        kcov)
            raw="$(timeout 5s kcov --version 2>/dev/null | head -n 1 || true)"
            ;;
        trivy)
            raw="$(timeout 5s trivy --version 2>/dev/null | awk '/^Version:/ {print $2; exit}' || true)"
            ;;
        docker)
            raw="$(timeout 5s docker --version 2>/dev/null | sed -E 's/^Docker version ([^,]+).*/\1/' | head -n 1 || true)"
            ;;
        gh)
            raw="$(timeout 5s gh --version 2>/dev/null | awk 'NR==1 {print $3}' || true)"
            ;;
        jq)
            raw="$(timeout 5s jq --version 2>/dev/null | head -n 1 || true)"
            ;;
        bats)
            raw="$(timeout 5s bats --version 2>/dev/null | head -n 1 || true)"
            ;;
    esac
    printf '%s' "${raw:-unknown}"
}

agent_log_step "Checking required developer & CI toolchain (${#REQUIRED_TOOLS[@]} tools)"
printf '%-14s %-10s %-28s %s\n' "TOOL" "STATUS" "VERSION" "PATH"
printf '%-14s %-10s %-28s %s\n' "----" "------" "-------" "----"

for tool in "${REQUIRED_TOOLS[@]}"; do
    if tool_path="$(command -v "$tool" 2>/dev/null)"; then
        ver="$(get_tool_version "$tool")"
        printf '%-14s %-10s %-28s %s\n' "$tool" "OK" "${ver:0:28}" "$tool_path"
    else
        printf '%-14s %-10s %-28s %s\n' "$tool" "MISSING" "-" "-"
        MISSING_TOOLS+=("$tool")
    fi
done

echo ""
agent_log_info "Checking Docker Compose v2 plugin and runtime environment..."
if command -v docker >/dev/null 2>&1; then
    if compose_ver="$(timeout 5s docker compose version 2>/dev/null)"; then
        agent_log_success "Docker Compose v2: ${compose_ver}"
    else
        agent_log_error "Docker Compose v2 plugin ('docker compose') is unavailable."
        MISSING_TOOLS+=("docker-compose-v2")
    fi
    if timeout 5s docker info >/dev/null 2>&1; then
        daemon_os="$(timeout 5s docker info --format '{{.ServerVersion}} ({{.OperatingSystem}})' 2>/dev/null || echo 'reachable')"
        agent_log_success "Docker daemon: ${daemon_os}"
    else
        agent_log_warn "Docker daemon is not currently reachable (ensure Docker Engine or Docker Desktop WSL integration is running)."
    fi
fi

kernel_rel="$(uname -r 2>/dev/null || echo '')"
if [[ "${kernel_rel,,}" == *microsoft* || "${kernel_rel,,}" == *wsl* ]]; then
    agent_log_info "Environment note: WSL detected (${kernel_rel})."
    agent_log_info "  - Docker uses Docker Desktop WSL integration or native dockerd inside WSL."
    agent_log_info "  - kcov requires ptrace permission in the WSL/container kernel."
fi

echo ""
agent_log_info "Optional PowerShell linting toolchain:"
if command -v pwsh >/dev/null 2>&1; then
    pwsh_ver="$(timeout 5s pwsh -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' 2>/dev/null || echo 'unknown')"
    agent_log_success "pwsh: ${pwsh_ver} ($(command -v pwsh))"
    for ps_mod in PSScriptAnalyzer Pester; do
        if timeout 10s pwsh -NoProfile -Command "if (Get-Module -ListAvailable -Name ${ps_mod}) { exit 0 } else { exit 1 }" >/dev/null 2>&1; then
            agent_log_success "  PowerShell module ${ps_mod}: installed"
        else
            agent_log_warn "  PowerShell module ${ps_mod}: not installed (optional)"
        fi
    done
else
    agent_log_info "  pwsh: not installed (optional on Linux CI; PSScriptAnalyzer/Pester skipped)"
fi

echo ""
if [[ ${#MISSING_TOOLS[@]} -gt 0 ]]; then
    agent_log_error "Missing required toolchain component(s): ${MISSING_TOOLS[*]}"
    echo "Install missing tools using verified APT repositories or pinned SHA-256-verified releases." >&2
    echo "Never run unverified 'curl ... | sudo bash' installers." >&2
    echo "See docs/toolchain.md and README.md section 4 for Ubuntu 24.04/26.04 and WSL commands." >&2
    exit 1
fi

agent_log_success "All ${#REQUIRED_TOOLS[@]} required tools and Docker Compose v2 are installed and verified."
