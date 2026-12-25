#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/audit-secrets.sh - Pre-commit secret, IP & literal audit
# ==============================================================================
# Enforces the Zero Hardcoded Environment Data Invariant across the repository.
# Sensitive operational data (real IPs, passwords, tokens, credentials) must
# strictly exist ONLY in config/supabase-stack.conf (which is git-ignored).
# IMPORTANT: Never prints raw matched secret content to stdout/CI logs.
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

echo "=== Running Comprehensive Operational Data & Secret Audit ==="

ERRORS=0

# 1. Verify that config/supabase-stack.conf is strictly git-ignored
if (cd "$ROOT_DIR" && git ls-files --error-unmatch config/supabase-stack.conf >/dev/null 2>&1); then
    echo "[CRITICAL ERROR] config/supabase-stack.conf is tracked by git! It MUST be git-ignored."
    ERRORS=$((ERRORS + 1))
fi

# 2. Define banned sensitive patterns as "pattern-id|extended-regex"
BANNED_PATTERNS=(
    'telegram-bot-token|\b[0-9]{9,10}:[a-zA-Z0-9_-]{35}\b'
    'aws-access-key|\b(AKIA|ASIA)[0-9A-Z]{16}\b'
    'github-token|\b(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{36,}\b|\bgithub_pat_[A-Za-z0-9_]{22,}\b'
    'openai-anthropic-key|\bsk-(proj-|ant-)?[A-Za-z0-9_-]{24,}\b'
    'google-api-key|\bAIza[0-9A-Za-z_-]{35}\b'
    'stripe-live-key|\b[rs]k_live_[0-9A-Za-z]{20,}\b'
    'slack-token|\bxox[baprs]-[0-9A-Za-z-]{10,}\b'
    'bearer-token|Authorization:[[:space:]]*Bearer[[:space:]]+[A-Za-z0-9._-]{24,}'
    "private-key-header|-----BE""GIN (RSA|EC|OPENSSH|DSA|PGP|PRIVATE|ENCRYPTED PRIVATE) KEY-----"
    'jwt-secret-assignment|\bJWT_SECRET=[A-Za-z0-9_\-\.]{30,}'
    'postgres-password-assignment|\bPOSTGRES_PASSWORD=[^$[:space:]"'"'"']{10,}'
    'dashboard-password-assignment|\bDASHBOARD_PASSWORD=[^$[:space:]"'"'"']{8,}'
    'supabase-api-key-assignment|\b(ANON_KEY|SERVICE_ROLE_KEY|SUPABASE_SECRET_KEY|SUPABASE_PUBLISHABLE_KEY)=[A-Za-z0-9_\-\.]{30,}'
    'generic-secret-assignment|\b[A-Z0-9_]*(PASSWORD|SECRET)=[^$[:space:]"'"'"'<]{16,}'
)

# Load optional unversioned signatures config if present (e.g. config/.secret_signatures)
SIGNATURES_FILE="${ROOT_DIR}/config/.secret_signatures"
if [[ -f "$SIGNATURES_FILE" ]]; then
    sig_idx=0
    while IFS= read -r sig || [[ -n "$sig" ]]; do
        [[ -z "$sig" || "$sig" =~ ^[[:space:]]*# ]] && continue
        sig_idx=$((sig_idx + 1))
        BANNED_PATTERNS+=("custom-sig-${sig_idx}|${sig}")
    done <"$SIGNATURES_FILE"
fi

# Redact-only match reporter: prints <file>:<line> [pattern-id] (content redacted)
report_redacted_matches() {
    local rel_file="$1"
    local pattern_id="$2"
    local regex="$3"
    local full_path="${ROOT_DIR}/${rel_file}"
    local line_nums=""
    line_nums="$(grep -En "$regex" "$full_path" 2>/dev/null | grep -vE '(\*\*\*\*\*\*\*\*\*\*\*\*\*\*\*\* \[MASKED\]|POSTGRES_PASSWORD=your-super-secret)' | cut -d: -f1 | head -n 5 || true)"
    if [[ -n "$line_nums" ]]; then
        local ln
        while IFS= read -r ln; do
            [[ -z "$ln" ]] && continue
            echo "[ERROR] ${rel_file}:${ln} [${pattern_id}] (content redacted)"
        done <<<"$line_nums"
        ERRORS=$((ERRORS + 1))
    fi
}

# 3. Scan tracked AND untracked non-ignored files (excluding binary assets & cache)
while IFS= read -r file; do
    [[ -z "$file" ]] && continue
    if [[ ! -f "$ROOT_DIR/$file" ]] || [[ "$file" == cache/* ]] || [[ "$file" == *.tar ]] || [[ "$file" == *.tar.gz ]] || [[ "$file" == *.png ]] || [[ "$file" == *.jpg ]]; then
        continue
    fi

    # Skip self-definition lines only for regex declarations inside audit-secrets.sh?
    # No: zero self-exclusion invariant — patterns must not trigger on themselves.
    for entry in "${BANNED_PATTERNS[@]}"; do
        pattern_id="${entry%%|*}"
        pattern_re="${entry#*|}"

        # In tests/, allow ONLY explicit synthetic mock variable assignments
        if [[ "$file" == tests/* ]]; then
            case "$pattern_id" in
                jwt-secret-assignment | postgres-password-assignment | dashboard-password-assignment | supabase-api-key-assignment | generic-secret-assignment)
                    # Only skip lines explicitly containing mock/test/dummy/fake placeholders
                    local_lines="$(grep -En "$pattern_re" "$ROOT_DIR/$file" 2>/dev/null | grep -viE '(mock|dummy|fake|test|example|placeholder|your-super-secret|MASKED)' | cut -d: -f1 | head -n 5 || true)"
                    if [[ -n "$local_lines" ]]; then
                        while IFS= read -r ln; do
                            [[ -z "$ln" ]] && continue
                            echo "[ERROR] ${file}:${ln} [${pattern_id}] (content redacted)"
                        done <<<"$local_lines"
                        ERRORS=$((ERRORS + 1))
                    fi
                    continue
                    ;;
            esac
        fi

        # For .example files, allow explicit placeholder values on assignment rules
        if [[ "$file" == *.example ]]; then
            case "$pattern_id" in
                postgres-password-assignment | dashboard-password-assignment | generic-secret-assignment)
                    local_lines="$(grep -En "$pattern_re" "$ROOT_DIR/$file" 2>/dev/null | grep -viE '(placeholder|example|here|changeme|your-super-secret|MASKED|<.*>)' | cut -d: -f1 | head -n 5 || true)"
                    if [[ -n "$local_lines" ]]; then
                        while IFS= read -r ln; do
                            [[ -z "$ln" ]] && continue
                            echo "[ERROR] ${file}:${ln} [${pattern_id}] (content redacted)"
                        done <<<"$local_lines"
                        ERRORS=$((ERRORS + 1))
                    fi
                    continue
                    ;;
            esac
        fi

        report_redacted_matches "$file" "$pattern_id" "$pattern_re"
    done

    # Check for unmasked real IP addresses outside RFC 5737, loopback, private CIDRs
    if [[ "$file" != *.example && "$file" != tests/* ]]; then
        matches="$(grep -noE '\b([0-9]{1,3}\.){3}[0-9]{1,3}\b' "$ROOT_DIR/$file" 2>/dev/null |
            grep -vE ':(127\.0\.0\.1|0\.0\.0\.0|192\.0\.2\.|198\.51\.100\.|203\.0\.113\.|10\.0\.0\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|192\.168\.)' |
            cut -d: -f1 | sort -u | head -n 5 || true)"
        if [[ -n "$matches" ]]; then
            while IFS= read -r ln; do
                [[ -z "$ln" ]] && continue
                echo "[ERROR] ${file}:${ln} [non-rfc-ip] (content redacted)"
            done <<<"$matches"
            ERRORS=$((ERRORS + 1))
        fi
    fi

done < <(cd "$ROOT_DIR" && git ls-files --cached --others --exclude-standard | sort -u)

echo "--- Audit Results ---"
if [[ $ERRORS -eq 0 ]]; then
    echo "[SUCCESS] Zero hardcoded operational literals or secrets detected in repository."
    exit 0
else
    echo "[FAIL] $ERRORS violation group(s) found (matched content redacted). Fix before committing."
    exit 1
fi
