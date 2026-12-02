#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/release-version.sh - SemVer & CHANGELOG.md Release Bumper
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.agents/scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

REPO_ROOT="$(get_repo_root)"
VERSION_FILE="${REPO_ROOT}/VERSION"
CHANGELOG_FILE="${REPO_ROOT}/CHANGELOG.md"

BUMP_TYPE=""
EXPLICIT_VERSION=""
DRY_RUN=0

usage() {
    cat <<EOF
Usage: $(basename "$0") [--bump <patch|minor|major> | --version <X.Y.Z>] [--dry-run]

Options:
  --bump <patch|minor|major>  Increment current SemVer in VERSION
  --version <X.Y.Z>           Set an explicit SemVer
  --dry-run                   Preview changes without modifying files
  -h, --help                  Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --bump)
            BUMP_TYPE="${2:-}"
            shift 2
            ;;
        --version)
            EXPLICIT_VERSION="${2:-}"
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

[[ -f "$VERSION_FILE" ]] || agent_die "VERSION file not found: ${VERSION_FILE}"
[[ -f "$CHANGELOG_FILE" ]] || agent_die "CHANGELOG.md file not found: ${CHANGELOG_FILE}"

CURRENT_VERSION="$(tr -d '[:space:]' <"$VERSION_FILE")"
if ! [[ "$CURRENT_VERSION" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
    agent_die "Invalid current VERSION format: '${CURRENT_VERSION}'"
fi

MAJOR="${BASH_REMATCH[1]}"
MINOR="${BASH_REMATCH[2]}"
PATCH="${BASH_REMATCH[3]}"

if [[ -n "$EXPLICIT_VERSION" ]]; then
    if ! [[ "$EXPLICIT_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        agent_die "Invalid target SemVer: '${EXPLICIT_VERSION}'"
    fi
    NEW_VERSION="$EXPLICIT_VERSION"
elif [[ -n "$BUMP_TYPE" ]]; then
    case "$BUMP_TYPE" in
        patch)
            NEW_VERSION="${MAJOR}.${MINOR}.$((PATCH + 1))"
            ;;
        minor)
            NEW_VERSION="${MAJOR}.$((MINOR + 1)).0"
            ;;
        major)
            NEW_VERSION="$((MAJOR + 1)).0.0"
            ;;
        *)
            agent_die "Invalid bump type: '${BUMP_TYPE}'. Allowed: patch, minor, major."
            ;;
    esac
else
    usage
    exit "${AGENT_EXIT_USAGE}"
fi

TODAY="$(date -u '+%Y-%m-%d')"
agent_log_step "Bumping version: ${CURRENT_VERSION} -> ${NEW_VERSION} (${TODAY})"

if [[ "$DRY_RUN" -eq 1 ]]; then
    agent_log_info "[DRY-RUN] Would update VERSION to '${NEW_VERSION}' and insert '## [${NEW_VERSION}] - ${TODAY}' in CHANGELOG.md"
    exit 0
fi

printf '%s\n' "$NEW_VERSION" >"$VERSION_FILE"

python3 - "$CHANGELOG_FILE" "$NEW_VERSION" "$TODAY" <<'EOF_PY'
import sys

path, new_ver, today = sys.argv[1], sys.argv[2], sys.argv[3]
with open(path, "r", encoding="utf-8") as f:
    content = f.read()

release_header = f"## [{new_ver}] - {today}"
if release_header in content:
    sys.exit(0)

unreleased = "## [Unreleased]"
if unreleased in content:
    replacement = f"{unreleased}\n\n{release_header}\n\n### Changed\n- Release v{new_ver} promoted from `stage` to `main`.\n"
    content = content.replace(unreleased, replacement, 1)
else:
    content = f"{release_header}\n\n### Changed\n- Release v{new_ver}.\n\n" + content

with open(path, "w", encoding="utf-8") as f:
    f.write(content)
EOF_PY

agent_log_success "Updated VERSION (${NEW_VERSION}) and CHANGELOG.md."
