#!/usr/bin/env bash
# ==============================================================================
# lib/mask.sh - Secret masking filter to prevent sensitive leakage to terminal
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_MASK_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_MASK_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

# Regex pattern matching sensitive variable names
readonly SENSITIVE_KEY_PATTERN="[A-Za-z0-9_]*(SECRET|KEY|PASSWORD|TOKEN|PASS|JWKS)[A-Za-z0-9_]*"

# Remote inline shell filter for piped command execution on target hosts.
# Covers:
#   - ENV / export assignments (with optional leading whitespace)
#   - JSON / YAML key-value pairs
#   - Authorization: Bearer <token> headers
#   - Database DSNs (postgres://user:pass@host)
#   - PEM private key blocks
#   - Upstream generator summary lines
readonly REMOTE_MASK_FILTER="sed -E \
  -e 's/^([[:space:]]*(export[[:space:]]+)?${SENSITIVE_KEY_PATTERN}[[:space:]]*=).+$/\1**************** [MASKED]/' \
  -e 's/(\"[A-Za-z0-9_]*(SECRET|KEY|PASSWORD|TOKEN|PASS|JWKS)[A-Za-z0-9_]*\"[[:space:]]*:[[:space:]]*\")[^\"]+(\")/\1**************** [MASKED]\3/gi' \
  -e 's/^([[:space:]]*[A-Za-z0-9_]*(SECRET|KEY|PASSWORD|TOKEN|PASS|JWKS)[A-Za-z0-9_]*[[:space:]]*:[[:space:]]*).+$/\1**************** [MASKED]/I' \
  -e 's/(Authorization[\x27\"]?[[:space:]]*:[[:space:]]*[\x27\"]?[[:space:]]*Bearer[[:space:]]+)[^[:space:]\"'\'']+/\1**************** [MASKED]/gi' \
  -e 's#((postgres(ql)?|mysql|redis|amqps?)://[^:/@[:space:]]+:)[^@[:space:]]+@#\1**************** [MASKED]@#gi' \
  -e '/-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----/,/-----END [A-Z0-9 ]*PRIVATE KEY-----/c\**************** [MASKED PRIVATE KEY]' \
  -e 's/(New database password: ).+$/\1**************** [MASKED]/' \
  -e 's/([[:space:]]*[A-Za-z0-9_-]+ \(${SENSITIVE_KEY_PATTERN}\): ).+$/\1**************** [MASKED]/'"

# Stream filter for local pipelines (reading from stdin, writing to stdout)
mask_secrets_filter() {
    sed -E \
        -e "s/^([[:space:]]*(export[[:space:]]+)?${SENSITIVE_KEY_PATTERN}[[:space:]]*=).+$/\1**************** [MASKED]/" \
        -e "s/(\"[A-Za-z0-9_]*(SECRET|KEY|PASSWORD|TOKEN|PASS|JWKS)[A-Za-z0-9_]*\"[[:space:]]*:[[:space:]]*\")[^\"]+(\")/\1**************** [MASKED]\3/gi" \
        -e "s/^([[:space:]]*[A-Za-z0-9_]*(SECRET|KEY|PASSWORD|TOKEN|PASS|JWKS)[A-Za-z0-9_]*[[:space:]]*:[[:space:]]*).+$/\1**************** [MASKED]/I" \
        -e "s/(Authorization[\"']?[[:space:]]*:[[:space:]]*[\"']?[[:space:]]*Bearer[[:space:]]+)[^[:space:]\"']+/\\1**************** [MASKED]/gi" \
        -e "s#((postgres(ql)?|mysql|redis|amqps?)://[^:/@[:space:]]+:)[^@[:space:]]+@#\1**************** [MASKED]@#gi" \
        -e "/-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----/,/-----END [A-Z0-9 ]*PRIVATE KEY-----/c\\**************** [MASKED PRIVATE KEY]" \
        -e "s/(New database password: ).+$/\1**************** [MASKED]/" \
        -e "s/([[:space:]]*[A-Za-z0-9_-]+ \(${SENSITIVE_KEY_PATTERN}\): ).+$/\1**************** [MASKED]/"
}

# Wrap command execution on remote host with automatic output masking (pipefail-safe)
remote_exec_masked() {
    local cmd="$1"
    local timeout_secs="${2:-$DEFAULT_SSH_TIMEOUT}"
    local unmask="${3:-false}"

    if [[ "$unmask" == "true" ]]; then
        remote_exec "$cmd" "$timeout_secs"
    else
        local masked_script
        masked_script="set -o pipefail
{
${cmd}
} 2>&1 | ${REMOTE_MASK_FILTER}"
        local b64_pipe
        b64_pipe=$(printf '%s' "$masked_script" | base64 | tr -d '\r\n')
        remote_exec "bash -o pipefail -c \"\$(printf '%s' '${b64_pipe}' | base64 -d)\"" "$timeout_secs"
    fi
}
