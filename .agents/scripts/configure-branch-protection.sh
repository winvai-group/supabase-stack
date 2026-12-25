#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/configure-branch-protection.sh - Public Repo Branch Protection
# ==============================================================================
# Configures strict GitHub branch protection on main, stage, and develop for a
# PUBLIC repository (solo maintainer profile: required_approving_review_count=0;
# change to 1 once a second maintainer joins).
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.agents/scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

REPO_ROOT="$(get_repo_root)"
REPO_SLUG=""
DRY_RUN=0

usage() {
    cat <<EOF
Usage: $(basename "$0") [--repo <owner/name>] [--dry-run]

Options:
  --repo <owner/name>   Target GitHub repository (defaults to origin remote)
  --dry-run             Preview API endpoint and protection payload without modifying GitHub
  -h, --help            Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --repo)
            REPO_SLUG="${2:-}"
            shift 2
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

agent_log_step "Configuring strict public-repo branch protection for ${TARGET_REPO} (main, stage, develop)"

# Solo maintainer profile: required_approving_review_count is 0.
# Switch required_approving_review_count to 1 once a second maintainer joins.
PROTECTION_PAYLOAD='{
  "required_status_checks": {
    "strict": true,
    "contexts": [
      "Fast Lint & Security Audits",
      "Unit Tests & Coverage",
      "Security Scan (Trivy)",
      "Tri-Branch Promotion Gatekeeper"
    ]
  },
  "enforce_admins": true,
  "required_pull_request_reviews": {
    "dismiss_stale_reviews": true,
    "required_approving_review_count": 0
  },
  "restrictions": null,
  "allow_force_pushes": false,
  "allow_deletions": false,
  "required_conversation_resolution": true
}'

for branch in main stage develop; do
    if [[ "$DRY_RUN" -eq 1 ]]; then
        agent_log_info "[DRY-RUN] PUT /repos/${TARGET_REPO}/branches/${branch}/protection"
        printf '%s\n' "$PROTECTION_PAYLOAD"
        continue
    fi

    api_err=""
    if ! api_err="$(printf '%s' "$PROTECTION_PAYLOAD" | timeout 15s gh api --method PUT "repos/${TARGET_REPO}/branches/${branch}/protection" --input - 2>&1 >/dev/null)"; then
        agent_die "Failed to protect branch '${branch}' on '${TARGET_REPO}': ${api_err}"
    fi
    agent_log_success "Protected branch '${branch}' on ${TARGET_REPO}."
done

agent_log_success "Strict branch protection configured for all three official branches."
