#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/bootstrap-github.sh - Public GitHub Governance Bootstrap
# ==============================================================================
# Enforces strict public-repository merge settings, branch protection, and
# security scanning features (Secret Scanning, Push Protection, Dependabot).
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.agents/scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

REPO_ROOT="$(get_repo_root)"
REPO_SLUG=""
SKIP_SECRETS=0
DRY_RUN=0

usage() {
    cat <<EOF
Usage: $(basename "$0") [--repo <owner/name>] [--skip-secrets] [--dry-run]

Options:
  --repo <owner/name>   Target public GitHub repository (defaults to origin remote)
  --skip-secrets        Skip repository-level secret/variable hints (workstation-driven deploys)
  --dry-run             Preview operations without modifying GitHub state
  -h, --help            Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --repo)
            REPO_SLUG="${2:-}"
            shift 2
            ;;
        --skip-secrets)
            SKIP_SECRETS=1
            shift
            ;;
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        -h | --help)
            usage
            exit 0
            ;;
        *)
            agent_die "Unknown argument: '$1'"
            ;;
    esac
done

if [[ "$DRY_RUN" -eq 0 ]]; then
    command -v gh >/dev/null 2>&1 || agent_die "GitHub CLI (gh) is required."
    timeout 10s gh auth status >/dev/null 2>&1 || agent_die "gh CLI is not authenticated. Run 'gh auth login'."
fi

if [[ -z "$REPO_SLUG" ]]; then
    if [[ "$DRY_RUN" -eq 0 ]]; then
        REPO_SLUG="$(timeout 10s gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null || true)"
    fi
    if [[ -z "$REPO_SLUG" ]]; then
        remote_url="$(git -C "$REPO_ROOT" remote get-url origin 2>/dev/null || true)"
        if [[ "$remote_url" =~ github\.com[:/]([^/]+/[^/.]+)(\.git)?$ ]]; then
            REPO_SLUG="${BASH_REMATCH[1]}"
        elif [[ "$DRY_RUN" -eq 1 ]]; then
            REPO_SLUG="<owner>/<repo>"
        else
            agent_die "Could not resolve repository slug. Pass --repo <owner/name>."
        fi
    fi
fi

agent_log_step "Bootstrapping public GitHub repository settings for ${REPO_SLUG}"

if [[ "$DRY_RUN" -eq 1 ]]; then
    agent_log_info "[DRY-RUN] PATCH /repos/${REPO_SLUG} (delete_branch_on_merge=true, allow_squash_merge=true, allow_merge_commit=true, secret_scanning=enabled, secret_scanning_push_protection=enabled)"
    agent_log_info "[DRY-RUN] PUT /repos/${REPO_SLUG}/vulnerability-alerts (enable Dependabot alerts)"
else
    timeout 15s gh api --method PATCH "repos/${REPO_SLUG}" \
        -f delete_branch_on_merge=true \
        -f allow_squash_merge=true \
        -f allow_merge_commit=true >/dev/null
    timeout 15s gh api --method PATCH "repos/${REPO_SLUG}" \
        --input - <<'EOF_JSON' >/dev/null
{
  "security_and_analysis": {
    "secret_scanning": { "status": "enabled" },
    "secret_scanning_push_protection": { "status": "enabled" }
  }
}
EOF_JSON
    timeout 15s gh api --method PUT "repos/${REPO_SLUG}/vulnerability-alerts" >/dev/null
    agent_log_success "Configured merge policies, Secret Scanning, Push Protection, and Dependabot alerts."
fi

bp_args=(--repo "$REPO_SLUG")
[[ "$DRY_RUN" -eq 1 ]] && bp_args+=(--dry-run)

bash "${SCRIPT_DIR}/configure-branch-protection.sh" "${bp_args[@]}"

if [[ "$SKIP_SECRETS" -eq 0 ]]; then
    agent_log_info "Store deployment credentials in GitHub Environment/Repository secrets (never in code or logs)."
    agent_log_info "Enable Code Scanning (SARIF) under Settings -> Code security -> Code scanning."
fi

agent_log_success "Public GitHub repository bootstrap complete for ${REPO_SLUG}."
