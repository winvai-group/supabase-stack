#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/dev-workflow.sh - Tri-Branch Agent Development Orchestrator
# ==============================================================================
# Supports: worktree-new, check, pr-develop, promote-stage, release-pr, worktree-prune
# Tri-branch topology: feat/* -> develop -> stage -> main
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.agents/scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

REPO_ROOT="$(get_repo_root)"

usage() {
    cat <<EOF
Usage: $(basename "$0") <command> [options]

Commands:
  worktree-new --branch <name>       Create isolated worktree from origin/develop
  check                              Run full lint, format, audit, and unit test gate
  pr-develop                         Rebase on develop, run check, push & open PR -> develop
  promote-stage                      Run check on develop & open promotion PR develop -> stage
  release-pr --bump <patch|minor|major>
                                     Bump VERSION/CHANGELOG on stage & open PR stage -> main
  worktree-prune                     Prune stale worktrees and merged non-protected branches
EOF
}

cmd_check() {
    agent_log_step "Running full Supabase Stack quality gate"

    # 1. Bash syntax validation
    mapfile -t sh_files < <(
        find "${REPO_ROOT}/bin" "${REPO_ROOT}/lib" "${REPO_ROOT}/tests" \
            "${REPO_ROOT}/.agents/scripts" "${REPO_ROOT}/.agents/hooks" "${REPO_ROOT}/.githooks" \
            "${REPO_ROOT}/governance" \
            -type f \( -name "*.sh" -o -path "*/bin/supabase-stack" -o -name "pre-commit" -o -name "pre-push" \) \
            2>/dev/null | sort
    )
    bash -n "${sh_files[@]}"
    agent_log_success "Bash syntax check (bash -n) passed (${#sh_files[@]} files)."

    # 2. ShellCheck (fail closed if missing)
    command -v shellcheck >/dev/null 2>&1 || agent_die "shellcheck is required. See docs/toolchain.md."
    printf '%s\n' "${sh_files[@]}" | xargs -P 8 -n 1 timeout 10s shellcheck -S warning -e SC1091
    agent_log_success "ShellCheck passed."

    # 3. Formatting (shfmt)
    bash "${SCRIPT_DIR}/format-code.sh" --check

    # 4. YAML lint & workflow static checks (fail closed if required tools missing)
    command -v yamllint >/dev/null 2>&1 || agent_die "yamllint is required. See docs/toolchain.md."
    yamllint -c "${REPO_ROOT}/.yamllint.yml" "${REPO_ROOT}/.github" "${REPO_ROOT}/overlays" "${REPO_ROOT}/.pre-commit-config.yaml"
    agent_log_success "yamllint passed."

    command -v actionlint >/dev/null 2>&1 || agent_die "actionlint is required. See docs/toolchain.md."
    timeout 30s actionlint
    agent_log_success "actionlint passed."

    if command -v zizmor >/dev/null 2>&1; then
        timeout 30s zizmor --offline --min-severity medium "${REPO_ROOT}/.github/workflows/"
        agent_log_success "zizmor passed."
    fi

    command -v jq >/dev/null 2>&1 || agent_die "jq is required. See docs/toolchain.md."
    for json_file in "${REPO_ROOT}/governance/"*.json; do
        jq empty "$json_file"
    done
    agent_log_success "Governance JSON validation passed."

    # 5. Audits
    bash "${SCRIPT_DIR}/audit-magic-numbers.sh"
    bash "${SCRIPT_DIR}/audit-github.sh"
    bash "${SCRIPT_DIR}/audit-secrets.sh"
    bash "${SCRIPT_DIR}/check-readme-sync.sh"

    # 6. Full unit test suite & coverage analyzer
    bash "${REPO_ROOT}/tests/run_all.sh"
    agent_log_success "All quality gates passed!"
}

cmd_worktree_new() {
    local branch=""
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --branch | -b)
                branch="${2:-}"
                shift 2
                ;;
            *)
                branch="$1"
                shift
                ;;
        esac
    done
    [[ -n "$branch" ]] || agent_die "Usage: worktree-new --branch <feat/name>"

    cd "$REPO_ROOT"
    local base_ref="develop"
    if git remote get-url origin >/dev/null 2>&1; then
        timeout 15s git fetch origin develop
        git show-ref --verify --quiet "refs/remotes/origin/develop" && base_ref="origin/develop"
    fi

    local wt_slug="${branch//\//-}"
    local wt_dir="${REPO_ROOT}/../.worktrees/${wt_slug}"
    mkdir -p "$(dirname "$wt_dir")"
    git worktree add -b "$branch" "$wt_dir" "$base_ref"
    agent_log_success "Created worktree at ${wt_dir} on branch '${branch}' (from ${base_ref})."
}

cmd_pr_develop() {
    command -v gh >/dev/null 2>&1 || agent_die "gh CLI is required."
    cd "$REPO_ROOT"
    local current_branch
    current_branch="$(git branch --show-current)"
    [[ -n "$current_branch" ]] || agent_die "Not on a named branch."
    if [[ "$current_branch" == "develop" || "$current_branch" == "stage" || "$current_branch" == "main" ]]; then
        agent_die "Refusing pr-develop from protected branch '${current_branch}'."
    fi

    if [[ -n "$(git status --porcelain)" ]]; then
        agent_die "Working tree is not clean. Commit or stash changes before running pr-develop."
    fi

    if git remote get-url origin >/dev/null 2>&1; then
        timeout 15s git fetch origin develop
        git rebase origin/develop
    fi

    cmd_check
    timeout 30s git push -u origin "$current_branch"
    if ! timeout 15s gh pr create --base develop --head "$current_branch" --fill; then
        agent_die "Failed to create PR into 'develop' for branch '${current_branch}'."
    fi
    agent_log_success "PR to 'develop' ready for '${current_branch}'."
}

cmd_promote_stage() {
    command -v gh >/dev/null 2>&1 || agent_die "gh CLI is required."
    cd "$REPO_ROOT"
    local current_branch
    current_branch="$(git branch --show-current)"
    [[ "$current_branch" == "develop" ]] || agent_die "promote-stage must run from 'develop' (current: '${current_branch}')."

    cmd_check
    timeout 30s git push origin develop
    if ! timeout 15s gh pr create --base stage --head develop \
        --title "chore(release): promote develop to stage" \
        --body "Automated promotion from verified \`develop\` state into \`stage\`."; then
        agent_die "Failed to create promotion PR 'develop' -> 'stage'."
    fi
    agent_log_success "Promotion PR 'develop' -> 'stage' ready."
}

cmd_release_pr() {
    command -v gh >/dev/null 2>&1 || agent_die "gh CLI is required."
    local bump="patch"
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --bump)
                bump="${2:-patch}"
                shift 2
                ;;
            *)
                agent_die "Unknown release-pr option: '$1'"
                ;;
        esac
    done

    cd "$REPO_ROOT"
    local current_branch
    current_branch="$(git branch --show-current)"
    [[ "$current_branch" == "stage" ]] || agent_die "release-pr must run from 'stage' (current: '${current_branch}')."

    if [[ -n "$(git status --porcelain)" ]]; then
        agent_die "Working tree is not clean. Commit or stash changes before running release-pr."
    fi

    local next_ver
    bash "${SCRIPT_DIR}/release-version.sh" --bump "$bump"
    next_ver="$(tr -d '[:space:]' <"${REPO_ROOT}/VERSION")"
    local release_branch="release/v${next_ver}"

    git checkout -b "$release_branch"
    git add VERSION CHANGELOG.md
    git commit -m "chore(release): prepare v${next_ver}"
    cmd_check
    timeout 30s git push -u origin "$release_branch"
    if ! timeout 15s gh pr create --base main --head "$release_branch" \
        --title "release: v${next_ver}" \
        --body "Release PR \`${release_branch}\` -> \`main\` for **v${next_ver}**."; then
        agent_die "Failed to create release PR '${release_branch}' -> 'main'."
    fi
    agent_log_success "Release PR '${release_branch}' -> 'main' created for v${next_ver}."
}

COMMAND="${1:-}"
if [[ -z "$COMMAND" || "$COMMAND" == "-h" || "$COMMAND" == "--help" ]]; then
    usage
    exit 0
fi
shift

case "$COMMAND" in
    worktree-new) cmd_worktree_new "$@" ;;
    check) cmd_check "$@" ;;
    pr-develop) cmd_pr_develop "$@" ;;
    promote-stage) cmd_promote_stage "$@" ;;
    release-pr) cmd_release_pr "$@" ;;
    worktree-prune) bash "${SCRIPT_DIR}/worktree-cleanup.sh" --prune "$@" ;;
    *) agent_die "Unknown command: '${COMMAND}'. Run '$(basename "$0") --help' for usage." ;;
esac
