#!/usr/bin/env bash
# ==============================================================================
# .agents/scripts/audit-secrets.sh - Pre-commit secret, IP & literal audit
# ==============================================================================
# Enforces the Zero Hardcoded Environment Data Invariant across the repository.
# Sensitive operational data (real IPs, passwords, tokens, credentials) must
# strictly exist ONLY in config/supabase-stack.conf (which is git-ignored).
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

# 2. Define banned sensitive strings (generic patterns, credentials, tokens)
BANNED_REGEXES=(
    # Telegram Bot Token formats (e.g. 123456789:AA... or 9287516920:...)
    "\b[0-9]{9,10}:[a-zA-Z0-9_-]{35}\b"
    # Raw long JWT secrets or password assignments in code/templates
    "JWT_SECRET=[a-zA-Z0-9_\-\.]{30,}"
    "POSTGRES_PASSWORD=[a-zA-Z0-9_]{10,}"
    "DASHBOARD_PASSWORD=[a-zA-Z0-9_]{8,}"
    # Private cryptographic key blocks
    "-----BEGIN (RSA|EC|OPENSSH|DSA|PGP|PRIVATE) KEY-----"
    # Raw sensitive API keys
    "(ANON_KEY|SERVICE_ROLE_KEY|SUPABASE_SECRET_KEY|SUPABASE_PUBLISHABLE_KEY)=[a-zA-Z0-9_\-\.]{30,}"
)

# Load optional unversioned signatures config if present (e.g. config/.secret_signatures)
SIGNATURES_FILE="${ROOT_DIR}/config/.secret_signatures"
if [[ -f "$SIGNATURES_FILE" ]]; then
    while IFS= read -r sig || [[ -n "$sig" ]]; do
        [[ -z "$sig" || "$sig" =~ ^[[:space:]]*# ]] && continue
        BANNED_REGEXES+=("$sig")
    done < "$SIGNATURES_FILE"
fi

# 3. Scan all tracked files in git (excluding binary files, cache, and supabase-master)
while IFS= read -r file; do
    # Skip binary files, cache, or deleted files
    if [[ ! -f "$ROOT_DIR/$file" ]] || [[ "$file" == cache/* ]] || [[ "$file" == *.tar ]] || [[ "$file" == *.tar.gz ]]; then
        continue
    fi

    # Check against each banned pattern
    for pattern in "${BANNED_REGEXES[@]}"; do
        # In tests directory, mock fixture credentials are intentionally tested for masking
        if [[ "$file" == tests/* ]] && [[ "$pattern" == *"JWT_SECRET"* || "$pattern" == *"POSTGRES_PASSWORD"* || "$pattern" == *"DASHBOARD_PASSWORD"* || "$pattern" == *"ANON_KEY"* ]]; then
            continue
        fi

        if grep -E -n "$pattern" "$ROOT_DIR/$file" >/dev/null 2>&1; then
            echo "[ERROR] Hardcoded prohibited pattern '$pattern' found in tracked file: $file"
            grep -E -n "$pattern" "$ROOT_DIR/$file" | head -n 3
            ERRORS=$((ERRORS + 1))
        fi
    done

    # Check for unmasked real IP addresses outside of RFC 5737 and allowed networks
    # RFC 5737 doc ranges: 192.0.2.x, 198.51.100.x, 203.0.113.x
    # Allowed local ranges: 127.0.0.1, 0.0.0.0, CIDR masks
    if [[ "$file" != *.example* && "$file" != tests/* ]]; then
        # Check for suspicious non-RFC IPs (excluding 127.0.0.1, 0.0.0.0, CIDRs)
        matches=$(grep -oE '\b([0-9]{1,3}\.){3}[0-9]{1,3}\b' "$ROOT_DIR/$file" 2>/dev/null | grep -vE '^(127\.0\.0\.1|0\.0\.0\.0|192\.0\.2\.|198\.51\.100\.|203\.0\.113\.|10\.0\.0\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|192\.168\.)' || true)
        if [[ -n "$matches" ]]; then
            echo "[WARNING/ERROR] Unrecognized IP addresses found in $file:"
            echo "$matches" | head -n 5
            ERRORS=$((ERRORS + 1))
        fi
    fi

done < <(cd "$ROOT_DIR" && git ls-files)

echo "--- Audit Results ---"
if [[ $ERRORS -eq 0 ]]; then
    echo "[SUCCESS] Zero hardcoded operational literals or secrets detected in tracked codebase."
    exit 0
else
    echo "[FAIL] $ERRORS violations found. Please fix or template before committing."
    exit 1
fi
