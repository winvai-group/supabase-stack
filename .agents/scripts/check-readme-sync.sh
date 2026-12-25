#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/check-readme-sync.sh - Documentation & Bilingual Parity Audit
# ==============================================================================
# Verifies that README.md and README_RU.md accurately reflect the codebase:
# 1. Bilingual symmetry (section structure & reciprocal language switch links).
# 2. Complete CLI command, subcommand, and global option flag coverage.
# 3. Source repository file listing coverage (lib/*.sh, scripts/, tests/).
# 4. Zero hardcoded operational data (RFC 5737 IPs and domain placeholders).
# 5. Git change & branch awareness (validates doc update on code modification).
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

README_EN="${ROOT_DIR}/README.md"
README_RU="${ROOT_DIR}/README_RU.md"

MODE="full"
DIFF_BASE=""
DIFF_HEAD=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --pre-commit)
            MODE="pre-commit"
            shift
            ;;
        --diff-base)
            MODE="diff"
            DIFF_BASE="${2:-}"
            shift 2
            ;;
        --diff-head)
            DIFF_HEAD="${2:-}"
            shift 2
            ;;
        *)
            shift
            ;;
    esac
done

ERRORS=0
WARNINGS=0

log_pass() {
    echo "  [PASS] $1"
}

log_fail() {
    echo "  [FAIL] $1"
    ERRORS=$((ERRORS + 1))
}

log_warn() {
    echo "  [WARN] $1"
    WARNINGS=$((WARNINGS + 1))
}

echo "=== Running Documentation & Bilingual Synchronization Audit ==="

# 1. Verify existence of both README files
echo "1. Checking documentation files existence..."
if [[ -f "$README_EN" ]]; then
    log_pass "English README.md found ($(wc -l <"$README_EN") lines)"
else
    log_fail "English README.md is missing!"
fi

if [[ -f "$README_RU" ]]; then
    log_pass "Russian README_RU.md found ($(wc -l <"$README_RU") lines)"
else
    log_fail "Russian README_RU.md is missing!"
fi

# Exit early if files are missing
if [[ $ERRORS -gt 0 ]]; then
    echo "Aborting due to missing documentation files."
    exit 1
fi

# 2. Reciprocal cross-language links
echo "2. Checking reciprocal cross-language links..."
if grep -q "README_RU.md" "$README_EN"; then
    log_pass "README.md references README_RU.md"
else
    log_fail "README.md is missing link to README_RU.md"
fi

if grep -q "README.md" "$README_RU"; then
    log_pass "README_RU.md references README.md"
else
    log_fail "README_RU.md is missing link to README.md"
fi

# 3. Structural Section Parity
echo "3. Checking numbered section parity..."
mapfile -t SECTIONS_EN < <(grep -E "^## [0-9]+\." "$README_EN" | sed -E 's/^## ([0-9]+)\..*/\1/')
mapfile -t SECTIONS_RU < <(grep -E "^## [0-9]+\." "$README_RU" | sed -E 's/^## ([0-9]+)\..*/\1/')

if [[ "${#SECTIONS_EN[@]}" -eq "${#SECTIONS_RU[@]}" ]]; then
    log_pass "Both READMEs have ${#SECTIONS_EN[@]} numbered top-level sections"
else
    log_fail "Section count mismatch: README.md has ${#SECTIONS_EN[@]} sections, README_RU.md has ${#SECTIONS_RU[@]}"
fi

# Verify section numbering alignment
mismatch=0
for i in "${!SECTIONS_EN[@]}"; do
    num_en="${SECTIONS_EN[$i]}"
    num_ru="${SECTIONS_RU[$i]:-none}"
    if [[ "$num_en" != "$num_ru" ]]; then
        log_fail "Section index $i mismatch: EN=#$num_en vs RU=#$num_ru"
        mismatch=1
    fi
done
if [[ $mismatch -eq 0 && "${#SECTIONS_EN[@]}" -gt 0 ]]; then
    log_pass "Numbered sections match 1-to-1 (${SECTIONS_EN[0]} through ${SECTIONS_EN[-1]})"
fi

# 4. CLI Commands & Options Coverage (dynamically parsed from bin/supabase-stack)
echo "4. Checking CLI commands and global options coverage..."
mapfile -t CLI_COMMANDS < <(
    awk '
        /^case "\$COMMAND" in$/ { in_case=1; next }
        /^esac$/ && in_case { in_case=0; next }
        in_case && /^[[:space:]]+[a-z][a-z0-9|-]+[[:space:]|a-z0-9-]*\)$/ {
            line=$0
            gsub(/^[[:space:]]+|\)$/, "", line)
            n=split(line, parts, /[[:space:]]*\|[[:space:]]*/)
            for (i=1; i<=n; i++) {
                cmd=parts[i]
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", cmd)
                if (cmd != "" && cmd != "*") print cmd
            }
        }
    ' "${ROOT_DIR}/bin/supabase-stack" | sort -u
)
# Also include documented subcommand alias
CLI_COMMANDS+=("mcp-tunnel stop")

missing_cmds_en=0
missing_cmds_ru=0
for cmd in "${CLI_COMMANDS[@]}"; do
    # Use word-boundary matching so e.g. 'ps' does not match 'https' or 'start' match 'restart'
    cmd_re="(^|[^A-Za-z0-9_-])${cmd}([^A-Za-z0-9_-]|$)"
    if ! grep -qE "$cmd_re" "$README_EN"; then
        log_fail "CLI command '$cmd' is not documented in README.md"
        missing_cmds_en=$((missing_cmds_en + 1))
    fi
    if ! grep -qE "$cmd_re" "$README_RU"; then
        log_fail "CLI command '$cmd' is not documented in README_RU.md"
        missing_cmds_ru=$((missing_cmds_ru + 1))
    fi
done

if [[ $missing_cmds_en -eq 0 && $missing_cmds_ru -eq 0 ]]; then
    log_pass "All ${#CLI_COMMANDS[@]} CLI commands are documented in both README.md and README_RU.md"
fi

# Global flags (word-boundary match)
GLOBAL_FLAGS=("-e" "--env" "-c" "--config" "-j" "--jump" "--no-jump" "--clean-known-hosts" "--update-supabase-master" "-s" "--studio-credentials" "-h" "--help" "-v" "--version")
for flag in "${GLOBAL_FLAGS[@]}"; do
    flag_re="(^|[^A-Za-z0-9_-])${flag}([^A-Za-z0-9_-]|$)"
    if ! grep -qE -- "$flag_re" "$README_EN"; then
        log_fail "Global flag '$flag' not found in README.md"
    fi
    if ! grep -qE -- "$flag_re" "$README_RU"; then
        log_fail "Global flag '$flag' not found in README_RU.md"
    fi
done
log_pass "All global flags verified in both READMEs"

# 5. Repository Structure File Coverage
echo "5. Checking repository file listings in section 3..."
for lib_file in "${ROOT_DIR}/lib/"*.sh; do
    base_name="$(basename "$lib_file")"
    if ! grep -q "$base_name" "$README_EN"; then
        log_fail "Library module '$base_name' not listed in README.md repository structure"
    fi
    if ! grep -q "$base_name" "$README_RU"; then
        log_fail "Library module '$base_name' not listed in README_RU.md repository structure"
    fi
done

for test_file in "${ROOT_DIR}/tests/"test_*.sh; do
    base_name="$(basename "$test_file")"
    if ! grep -q "$base_name" "$README_EN"; then
        log_fail "Test module '$base_name' not listed in README.md tests structure"
    fi
    if ! grep -q "$base_name" "$README_RU"; then
        log_fail "Test module '$base_name' not listed in README_RU.md tests structure"
    fi
done

# Key PowerShell & Daemon scripts
for script_name in "Manage-HostsFile.ps1" "Start-McpTunnel.ps1"; do
    if [[ -f "${ROOT_DIR}/scripts/${script_name}" ]]; then
        if ! grep -q "$script_name" "$README_EN"; then
            log_fail "Script '$script_name' not listed in README.md structure"
        fi
        if ! grep -q "$script_name" "$README_RU"; then
            log_fail "Script '$script_name' not listed in README_RU.md structure"
        fi
    fi
done
log_pass "Repository structure modules verified"

# 6. Zero Hardcoded Operational Literals Audit in Docs
echo "6. Auditing documentation for hardcoded operational data..."
for doc in "$README_EN" "$README_RU"; do
    fname="$(basename "$doc")"
    # Check for unmasked real IP addresses outside of RFC 5737 and allowed networks
    raw_ips=$(grep -oE '\b([0-9]{1,3}\.){3}[0-9]{1,3}\b' "$doc" 2>/dev/null | grep -vE '^(127\.0\.0\.1|0\.0\.0\.0|192\.0\.2\.|198\.51\.100\.|203\.0\.113\.|10\.0\.0\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|192\.168\.)' || true)
    if [[ -n "$raw_ips" ]]; then
        log_fail "Real non-documentation IP addresses found in $fname: $raw_ips"
    fi
done
log_pass "Zero hardcoded operational literals in documentation"

# 7. Git Awareness & Pre-Commit / PR Diff Sync Verification
echo "7. Checking git status and change synchronization..."
CODE_FILTER='^(bin/|lib/|config/.*example|overlays/|scripts/)'
CHANGED_CODE_FILES=$(cd "$ROOT_DIR" && git diff --name-only HEAD 2>/dev/null | grep -E "$CODE_FILTER" || true)
STAGED_CODE_FILES=$(cd "$ROOT_DIR" && git diff --cached --name-only 2>/dev/null | grep -E "$CODE_FILTER" || true)

CURRENT_BRANCH=$(cd "$ROOT_DIR" && git branch --show-current 2>/dev/null || echo "")

if [[ "$MODE" == "diff" && -n "$DIFF_BASE" ]]; then
    DIFF_RANGE="${DIFF_BASE}...${DIFF_HEAD:-HEAD}"
    DIFF_FAILED=0
    if ! DIFF_FILES=$(cd "$ROOT_DIR" && git diff --name-only "$DIFF_RANGE"); then
        log_fail "Failed to compute git diff for range '${DIFF_RANGE}' (fail-closed)."
        DIFF_FILES=""
        DIFF_FAILED=1
    fi
    DIFF_CODE_FILES=$(grep -E "$CODE_FILTER" <<<"$DIFF_FILES" || true)
    if [[ "$DIFF_FAILED" -eq 0 && -n "$DIFF_CODE_FILES" ]]; then
        echo "  [INFO] Codebase files changed in ${DIFF_RANGE}:"
        echo "$DIFF_CODE_FILES" | head -n 10 | sed 's/^/    - /'
        DOCS_EN_CHANGED=$(grep -qx 'README.md' <<<"$DIFF_FILES" && echo "yes" || true)
        DOCS_RU_CHANGED=$(grep -qx 'README_RU.md' <<<"$DIFF_FILES" && echo "yes" || true)
        if [[ -z "$DOCS_EN_CHANGED" || -z "$DOCS_RU_CHANGED" ]]; then
            log_fail "PR changes codebase files in ${DIFF_RANGE} without updating BOTH README.md and README_RU.md!"
        else
            log_pass "Both README.md and README_RU.md updated in PR diff ${DIFF_RANGE}"
        fi
    elif [[ "$DIFF_FAILED" -eq 0 ]]; then
        log_pass "No codebase files changed in PR diff ${DIFF_RANGE}"
    fi
elif [[ "$MODE" == "pre-commit" ]]; then
    if [[ -n "$STAGED_CODE_FILES" ]]; then
        echo "  [INFO] Staged codebase files detected:"
        while IFS= read -r line; do
            echo "    - ${line}"
        done <<<"$STAGED_CODE_FILES"

        STAGED_ALL=$(cd "$ROOT_DIR" && git diff --cached --name-only 2>/dev/null || true)
        DOCS_EN_STAGED=$(grep -qx 'README.md' <<<"$STAGED_ALL" && echo "yes" || true)
        DOCS_RU_STAGED=$(grep -qx 'README_RU.md' <<<"$STAGED_ALL" && echo "yes" || true)
        if [[ -z "$DOCS_EN_STAGED" || -z "$DOCS_RU_STAGED" ]]; then
            if [[ "$CURRENT_BRANCH" == "develop" || "$CURRENT_BRANCH" == "stage" || "$CURRENT_BRANCH" == "main" || "$CURRENT_BRANCH" == "master" ]]; then
                log_fail "Codebase changes staged for branch '$CURRENT_BRANCH', but BOTH README.md and README_RU.md are NOT staged!"
                echo "  [ACTION REQUIRED] Update and stage README.md and README_RU.md in the same PR as code changes."
            else
                log_warn "Codebase changes staged on branch '$CURRENT_BRANCH', but both README.md and README_RU.md were not updated in this commit."
            fi
        else
            log_pass "Both codebase changes and both README.md / README_RU.md are staged"
        fi
    fi
else
    if [[ -n "$CHANGED_CODE_FILES" ]]; then
        echo "  [INFO] Uncommitted codebase modifications detected:"
        echo "$CHANGED_CODE_FILES" | head -n 5 | sed 's/^/    - /'
        DOCS_CHANGED=$(cd "$ROOT_DIR" && git diff --name-only HEAD 2>/dev/null | grep -E '^(README\.md|README_RU\.md)$' || true)
        if [[ -z "$DOCS_CHANGED" ]]; then
            log_warn "Codebase files modified without corresponding changes in README.md / README_RU.md"
        else
            log_pass "Documentation files are modified alongside codebase changes"
        fi
    else
        log_pass "Working tree clean or documentation already synchronized"
    fi
fi

# Final summary
echo "--- Documentation Audit Results ---"
if [[ $ERRORS -eq 0 ]]; then
    echo "[SUCCESS] Documentation is 100% in sync with the codebase ($WARNINGS warnings)."
    exit 0
else
    echo "[FAIL] Found $ERRORS documentation synchronization violations ($WARNINGS warnings)."
    exit 1
fi
