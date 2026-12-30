#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/bootstrap-github.sh - Public GitHub Governance Bootstrap
# ==============================================================================
# Delegates to declarative governance/apply-governance.sh (dry-run by default;
# pass --apply to mutate remote GitHub state).
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.agents/scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

REPO_ROOT="$(get_repo_root)"
REPO_SLUG=""
APPLY=0
SKIP_SECRETS=0

usage() {
    cat <<EOF
Usage: $(basename "$0") [--repo <owner/name>] [--apply | --dry-run] [--skip-secrets]

Options:
  --repo <owner/name>   Target public GitHub repository (defaults to origin remote)
  --apply               Mutate remote GitHub state (requires Administration: write)
  --dry-run             Preview operations without modifying GitHub state (default)
  --skip-secrets        Skip repository-level secret/variable hints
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
        --skip-secrets)
            SKIP_SECRETS=1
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

if [[ "$SKIP_SECRETS" -eq 0 ]]; then
    agent_log_info "Store sensitive credentials strictly in GitHub Environment/Repository secrets (never in Git or logs)."
    agent_log_info "CodeQL uses advanced .github/workflows/codeql.yml — do NOT enable conflicting Default CodeQL setup."
    agent_log_info "Verify published releases via: gh release verify vX.Y.Z && gh attestation verify <asset> --repo <owner/repo> --deny-self-hosted-runners"
fi
