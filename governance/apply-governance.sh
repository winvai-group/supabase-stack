#!/usr/bin/env bash
# ==============================================================================
# governance/apply-governance.sh - Declarative GitHub Governance Applier
# ==============================================================================
# Idempotently applies GitHub Free (Public) repository settings, Actions
# hardening policies, Rulesets, and Release Environment protection from JSON
# manifests in this directory.
#
# Dry-run by default: pass --apply to mutate remote GitHub state (requires
# Administration: write). Performs read-back verification after applying.
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

REPO_SLUG=""
APPLY=0

usage() {
    cat <<EOF
Usage: $(basename "$0") [--repo <owner/name>] [--apply]

Options:
  --repo <owner/name>   Target public GitHub repository (defaults to origin remote)
  --apply               Mutate remote GitHub settings (default: dry-run preview)
  -h, --help            Show this help message
EOF
}

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

log_step() {
    echo "===> $*"
}

log_info() {
    echo "[INFO] $*"
}

log_ok() {
    echo "[PASS] $*"
}

log_warn() {
    echo "[WARN] $*" >&2
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --repo)
            [[ -n "${2:-}" ]] || die "Missing value for --repo"
            REPO_SLUG="$2"
            shift 2
            ;;
        --apply)
            APPLY=1
            shift
            ;;
        -h | --help)
            usage
            exit 0
            ;;
        *)
            die "Unknown argument: '$1'"
            ;;
    esac
done

command -v jq >/dev/null 2>&1 || die "jq is required."
command -v gh >/dev/null 2>&1 || {
    if [[ "$APPLY" -eq 1 ]]; then
        die "GitHub CLI (gh) is required for --apply."
    fi
}

resolve_repo_slug() {
    if [[ -n "$REPO_SLUG" ]]; then
        printf '%s\n' "$REPO_SLUG"
        return 0
    fi
    local remote_url
    remote_url="$(git -C "$REPO_ROOT" remote get-url origin 2>/dev/null || true)"
    if [[ "$remote_url" =~ github\.com[:/]([^/]+/[^/.]+)(\.git)?$ ]]; then
        printf '%s\n' "${BASH_REMATCH[1]}"
        return 0
    fi
    if [[ "$APPLY" -eq 0 ]]; then
        printf '%s\n' "<owner>/<repo>"
        return 0
    fi
    die "Unable to determine GitHub repository slug. Pass --repo <owner/name>."
}

validate_manifests() {
    local files=(
        "ruleset-develop.json"
        "ruleset-stage.json"
        "ruleset-main.json"
        "ruleset-tags.json"
        "environment-release.json"
        "deployment-policy-tags.json"
        "actions-selected-allowlist.json"
    )
    local f
    for f in "${files[@]}"; do
        [[ -f "${SCRIPT_DIR}/${f}" ]] || die "Missing manifest: governance/${f}"
        jq empty "${SCRIPT_DIR}/${f}" || die "Invalid JSON in governance/${f}"
    done
    log_ok "Validated all 7 governance JSON manifests."
}

api_call() {
    local method="$1"
    local endpoint="$2"
    local payload_file="${3:-}"
    if [[ "$APPLY" -eq 0 ]]; then
        if [[ -n "$payload_file" ]]; then
            log_info "[DRY-RUN] ${method} ${endpoint} < ${payload_file#"${REPO_ROOT}"/}"
        else
            log_info "[DRY-RUN] ${method} ${endpoint}"
        fi
        return 0
    fi
    if [[ -n "$payload_file" ]]; then
        timeout 15s gh api --method "$method" "$endpoint" --input "$payload_file" >/dev/null
    else
        timeout 15s gh api --method "$method" "$endpoint" >/dev/null
    fi
}

api_call_inline() {
    local method="$1"
    local endpoint="$2"
    local json_body="$3"
    if [[ "$APPLY" -eq 0 ]]; then
        log_info "[DRY-RUN] ${method} ${endpoint} body=${json_body}"
        return 0
    fi
    printf '%s' "$json_body" | timeout 15s gh api --method "$method" "$endpoint" --input - >/dev/null
}

apply_ruleset() {
    local slug="$1"
    local file="$2"
    local name
    name="$(jq -r '.name' "$file")"
    if [[ "$APPLY" -eq 0 ]]; then
        log_info "[DRY-RUN] Upsert ruleset '${name}' via POST/PUT /repos/${slug}/rulesets < governance/$(basename "$file")"
        return 0
    fi
    local existing_id
    existing_id="$(timeout 15s gh api "repos/${slug}/rulesets" --jq ".[] | select(.name == \"${name}\") | .id" | head -n 1 || true)"
    if [[ -n "$existing_id" ]]; then
        timeout 15s gh api --method PUT "repos/${slug}/rulesets/${existing_id}" --input "$file" >/dev/null
        log_ok "Updated ruleset '${name}' (id=${existing_id})."
    else
        timeout 15s gh api --method POST "repos/${slug}/rulesets" --input "$file" >/dev/null
        log_ok "Created ruleset '${name}'."
    fi
}

apply_deployment_policy() {
    local slug="$1"
    local env_name="$2"
    local file="$3"
    local policy_name policy_type
    policy_name="$(jq -r '.name' "$file")"
    policy_type="$(jq -r '.type' "$file")"
    if [[ "$APPLY" -eq 0 ]]; then
        log_info "[DRY-RUN] Ensure deployment policy '${policy_name}' (${policy_type}) on environment '${env_name}' via POST /repos/${slug}/environments/${env_name}/deployment-branch-policies"
        return 0
    fi
    local exists
    exists="$(timeout 15s gh api "repos/${slug}/environments/${env_name}/deployment-branch-policies" \
        --jq ".branch_policies[]? | select(.name == \"${policy_name}\" and .type == \"${policy_type}\") | .id" | head -n 1 || true)"
    if [[ -n "$exists" ]]; then
        log_ok "Deployment policy '${policy_name}' (${policy_type}) already present on '${env_name}'."
    else
        timeout 15s gh api --method POST "repos/${slug}/environments/${env_name}/deployment-branch-policies" --input "$file" >/dev/null
        log_ok "Created deployment policy '${policy_name}' (${policy_type}) on '${env_name}'."
    fi
}

apply_secret_scanning() {
    local slug="$1"
    local body='{"security_and_analysis":{"secret_scanning":{"status":"enabled"},"secret_scanning_push_protection":{"status":"enabled"}}}'
    if [[ "$APPLY" -eq 0 ]]; then
        log_info "[DRY-RUN] PATCH /repos/${slug} body=${body}"
        return 0
    fi
    local err=""
    if err="$(printf '%s' "$body" | timeout 15s gh api --method PATCH "repos/${slug}" --input - 2>&1 >/dev/null)"; then
        log_ok "Enabled secret scanning and push protection."
    elif grep -qE '403|422|Forbidden|Unprocessable' <<<"$err"; then
        log_warn "API returned 403/422 for security_and_analysis on '${slug}'. Enable manually in GitHub UI: Settings -> Advanced Security / Code security -> Secret scanning & Push protection."
    else
        die "Failed to configure secret scanning on '${slug}': ${err}"
    fi
}

read_back_verify() {
    local slug="$1"
    log_step "Read-back verification for ${slug}"
    timeout 15s gh api "repos/${slug}" \
        --jq '{visibility, default_branch, delete_branch_on_merge, allow_squash_merge, allow_merge_commit, allow_rebase_merge}'
    timeout 15s gh api "repos/${slug}/actions/permissions"
    timeout 15s gh api "repos/${slug}/actions/permissions/workflow"
    timeout 15s gh api "repos/${slug}/actions/permissions/fork-pr-contributor-approval"
    timeout 15s gh api "repos/${slug}/actions/oidc/customization/sub"
    timeout 15s gh api "repos/${slug}/immutable-releases"
    timeout 15s gh api "repos/${slug}/private-vulnerability-reporting"
    timeout 15s gh api "repos/${slug}/rulesets" --jq '[.[] | {id, name, target, enforcement}]'
    timeout 15s gh api "repos/${slug}/environments/release" \
        --jq '{wait_timer: ([.protection_rules[]? | select(.type == "wait_timer") | .wait_timer] | first), deployment_branch_policy}'
    timeout 15s gh api "repos/${slug}/environments/release/deployment-branch-policies" --jq '[.branch_policies[]? | {name, type}]'
    log_ok "Read-back verification complete."
}

main() {
    local slug
    slug="$(resolve_repo_slug)"
    validate_manifests

    if [[ "$APPLY" -eq 1 ]]; then
        timeout 10s gh auth status >/dev/null 2>&1 || die "gh CLI is not authenticated. Run 'gh auth login'."
        log_step "Applying declarative GitHub Free (Public) governance to ${slug}"
    else
        log_step "DRY-RUN preview of declarative GitHub Free (Public) governance for ${slug}"
        log_info "No remote state will be modified. Re-run with --apply after human review."
    fi

    # 1. Repository merge & branch hygiene
    api_call_inline "PATCH" "repos/${slug}" \
        '{"delete_branch_on_merge":true,"allow_squash_merge":true,"allow_merge_commit":true,"allow_rebase_merge":false}'

    # 2. Actions permissions & SHA pinning enforcement
    api_call_inline "PUT" "repos/${slug}/actions/permissions" \
        '{"enabled":true,"allowed_actions":"selected","sha_pinning_required":true}'
    api_call "PUT" "repos/${slug}/actions/permissions/selected-actions" "${SCRIPT_DIR}/actions-selected-allowlist.json"
    api_call_inline "PUT" "repos/${slug}/actions/permissions/workflow" \
        '{"default_workflow_permissions":"read","can_approve_pull_request_reviews":false}'
    api_call_inline "PUT" "repos/${slug}/actions/permissions/fork-pr-contributor-approval" \
        '{"approval_policy":"all_external_contributors"}'
    api_call_inline "PUT" "repos/${slug}/actions/oidc/customization/sub" \
        '{"use_default":true,"use_immutable_subject":true}'

    # 3. Repository security features (public GitHub Free)
    api_call "PUT" "repos/${slug}/immutable-releases"
    api_call "PUT" "repos/${slug}/private-vulnerability-reporting"
    api_call "PUT" "repos/${slug}/vulnerability-alerts"
    api_call "PUT" "repos/${slug}/automated-security-fixes"
    apply_secret_scanning "$slug"

    # 4. Branch & Tag Rulesets
    apply_ruleset "$slug" "${SCRIPT_DIR}/ruleset-develop.json"
    apply_ruleset "$slug" "${SCRIPT_DIR}/ruleset-stage.json"
    apply_ruleset "$slug" "${SCRIPT_DIR}/ruleset-main.json"
    apply_ruleset "$slug" "${SCRIPT_DIR}/ruleset-tags.json"

    # 5. Release Environment & tag deployment policy
    api_call "PUT" "repos/${slug}/environments/release" "${SCRIPT_DIR}/environment-release.json"
    apply_deployment_policy "$slug" "release" "${SCRIPT_DIR}/deployment-policy-tags.json"

    if [[ "$APPLY" -eq 1 ]]; then
        read_back_verify "$slug"
        log_ok "Governance applied and verified for ${slug}."
    else
        log_ok "Dry-run completed. Execute 'bash governance/apply-governance.sh --repo ${slug} --apply' to apply."
    fi
}

main
