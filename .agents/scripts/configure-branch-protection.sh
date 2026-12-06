#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/configure-branch-protection.sh - Tri-Branch Protection Setup
# ==============================================================================
# Configures GitHub branch protection on main, stage, and develop.
# Gracefully handles GitHub Free plan private repositories (HTTP 403) when
# --allow-free-plan is passed, relying on local Git hooks + CI Gatekeeper.
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.agents/scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

REPO_ROOT="$(get_repo_root)"
REPO_SLUG=""
ALLOW_FREE_PLAN=0
DRY_RUN=0

usage() {
    cat <<EOF
Usage: $(basename "$0") [--repo <owner/name>] [--allow-free-plan] [--dry-run]

Options:
  --repo <owner/name>   Target GitHub repository (defaults to origin remote)
  --allow-free-plan     Exit 0 with a clear warning if GitHub returns HTTP 403
                        (Upgrade to GitHub Pro required on private repos)
  --dry-run             Preview API calls without modifying remote settings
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

resolve_repo_slug() {
    if [[ -n "$REPO_SLUG" ]]; then
        printf '%s\n' "$REPO_SLUG"
        return 0
    fi
    if command -v gh >/dev/null 2>&1; then
        local gh_repo
        gh_repo="$(timeout 10s gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null || true)"
        if [[ -n "$gh_repo" ]]; then
            printf '%s\n' "$gh_repo"
            return 0
        fi
    fi
    local remote_url
    remote_url="$(git -C "$REPO_ROOT" remote get-url origin 2>/dev/null || true)"
    if [[ "$remote_url" =~ github\.com[:/]([^/]+/[^/.]+)(\.git)?$ ]]; then
        printf '%s\n' "${BASH_REMATCH[1]}"
        return 0
    fi
    return 1
}

TARGET_REPO="$(resolve_repo_slug || true)"
if [[ -z "$TARGET_REPO" ]]; then
    if [[ "$DRY_RUN" -eq 1 ]]; then
        TARGET_REPO="<owner>/<repo>"
    else
        agent_die "Unable to determine GitHub repository slug. Pass --repo <owner/name>."
    fi
fi

agent_log_step "Configuring branch protection for ${TARGET_REPO} (main, stage, develop)"

PROTECTION_PAYLOAD='{
  "required_status_checks": {
    "strict": true,
    "contexts": ["Fast Lint & Security Audits", "Unit Tests & Coverage"]
  },
  "enforce_admins": false,
  "required_pull_request_reviews": {
    "dismiss_stale_reviews": true,
    "required_approving_review_count": 0
  },
  "restrictions": null,
  "allow_force_pushes": false,
  "allow_deletions": false
}'

for branch in main stage develop; do
    if [[ "$DRY_RUN" -eq 1 ]]; then
        agent_log_info "[DRY-RUN] PUT /repos/${TARGET_REPO}/branches/${branch}/protection"
        continue
    fi

    api_err=""
    if ! api_err="$(printf '%s' "$PROTECTION_PAYLOAD" | timeout 15s gh api --method PUT "repos/${TARGET_REPO}/branches/${branch}/protection" --input - 2>&1 >/dev/null)"; then
        if grep -qiE '(403|Upgrade to GitHub Pro|Branch protection.*not available)' <<<"$api_err"; then
            if [[ "$ALLOW_FREE_PLAN" -eq 1 ]]; then
                agent_log_warn "GitHub Free private repository limit (HTTP 403: Upgrade to GitHub Pro) on '${branch}'."
                agent_log_warn "Skipping API branch protection cleanly (--allow-free-plan)."
                agent_log_info "Governance remains enforced via local Git hooks (.agents/hooks/git-hooks/*) and CI Tri-Branch Promotion Gatekeeper."
                exit 0
            else
                agent_die "Branch protection failed on '${branch}' (HTTP 403). Re-run with --allow-free-plan or upgrade to GitHub Pro."
            fi
        else
            agent_die "Failed to protect branch '${branch}': ${api_err}"
        fi
    fi
    agent_log_success "Protected branch '${branch}' on ${TARGET_REPO}."
done

agent_log_success "Branch protection configured for all three official branches."
