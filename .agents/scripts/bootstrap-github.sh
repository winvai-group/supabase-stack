#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/bootstrap-github.sh - GitHub Repository & Governance Bootstrap
# ==============================================================================
# Automates repository merge settings, branch protection (with --allow-free-plan),
# and optional repository-level secrets/variables (compatible with GitHub Free).
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.agents/scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

REPO_ROOT="$(get_repo_root)"
REPO_SLUG=""
ALLOW_FREE_PLAN=0
SKIP_SECRETS=0
DRY_RUN=0

usage() {
    cat <<EOF
Usage: $(basename "$0") [--repo <owner/name>] [--allow-free-plan] [--skip-secrets] [--dry-run]

Options:
  --repo <owner/name>   Target GitHub repository (defaults to origin remote)
  --allow-free-plan     Gracefully handle GitHub Free private repo API limits (HTTP 403)
  --skip-secrets        Skip repository-level secret/variable prompts (workstation-driven deploys)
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
        --allow-free-plan)
            ALLOW_FREE_PLAN=1
            shift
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

agent_log_step "Bootstrapping GitHub repository settings for ${REPO_SLUG}"

if [[ "$DRY_RUN" -eq 1 ]]; then
    agent_log_info "[DRY-RUN] PATCH /repos/${REPO_SLUG} (delete_branch_on_merge=true, allow_squash_merge=true, allow_merge_commit=true)"
else
    timeout 15s gh api --method PATCH "repos/${REPO_SLUG}" \
        -f delete_branch_on_merge=true \
        -f allow_squash_merge=true \
        -f allow_merge_commit=true >/dev/null
    agent_log_success "Configured repository merge policies (delete_branch_on_merge=true, squash & merge commits enabled)."
fi

bp_args=(--repo "$REPO_SLUG")
[[ "$ALLOW_FREE_PLAN" -eq 1 ]] && bp_args+=(--allow-free-plan)
[[ "$DRY_RUN" -eq 1 ]] && bp_args+=(--dry-run)

bash "${SCRIPT_DIR}/configure-branch-protection.sh" "${bp_args[@]}"

if [[ "$SKIP_SECRETS" -eq 0 ]]; then
    agent_log_info "GitHub Free Plan Note: Use repository-level secrets/variables (STAGE_*, PROD_*)"
    agent_log_info "rather than protected GitHub Environments (which require GitHub Pro on private repos)."
    agent_log_info "Example: gh secret set STAGE_HOST --repo ${REPO_SLUG}   (or pass --skip-secrets for workstation-only deploys)."
fi

agent_log_success "GitHub repository bootstrap complete for ${REPO_SLUG}."
