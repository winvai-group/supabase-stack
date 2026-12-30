#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/configure-branch-protection.sh - Declarative Rulesets Wrapper
# ==============================================================================
# Applies GitHub Repository Rulesets (protect-develop, protect-stage,
# protect-main, protect-release-tags) and Release Environment policies from
# governance/*.json via governance/apply-governance.sh (dry-run by default).
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.agents/scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

REPO_ROOT="$(get_repo_root)"
REPO_SLUG=""
APPLY=0

usage() {
    cat <<EOF
Usage: $(basename "$0") [--repo <owner/name>] [--apply | --dry-run]

Options:
  --repo <owner/name>   Target GitHub repository (defaults to origin remote)
  --apply               Mutate remote GitHub rulesets and environment (requires admin rights)
  --dry-run             Preview governance API operations and payloads (default)
  -h, --help            Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --repo)
            REPO_SLUG="${2:-}"
            shift 2
            ;;
        --apply)
            APPLY=1
            shift
            ;;
        --dry-run)
            APPLY=0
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

args=()
[[ -n "$REPO_SLUG" ]] && args+=(--repo "$REPO_SLUG")
[[ "$APPLY" -eq 1 ]] && args+=(--apply)

bash "${REPO_ROOT}/governance/apply-governance.sh" "${args[@]}"

if [[ "$APPLY" -eq 0 ]]; then
    for manifest in ruleset-develop.json ruleset-stage.json ruleset-main.json ruleset-tags.json environment-release.json deployment-policy-tags.json; do
        printf '\n--- governance/%s ---\n' "$manifest"
        cat "${REPO_ROOT}/governance/${manifest}"
    done
fi
