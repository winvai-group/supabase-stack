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

# Regex pattern matching sensitive variable assignments and log lines
readonly SENSITIVE_KEY_PATTERN="[A-Za-z0-9_]*(SECRET|KEY|PASSWORD|TOKEN|PASS|JWKS)[A-Za-z0-9_]*"

# Remote inline shell filter for piped command execution on target hosts
readonly REMOTE_MASK_FILTER="sed -E \
  -e 's/^(${SENSITIVE_KEY_PATTERN})=.+$/\1=**************** [MASKED]/' \
  -e 's/(New database password: ).+$/\1**************** [MASKED]/' \
  -e 's/([[:space:]]*[A-Za-z0-9_-]+ \(${SENSITIVE_KEY_PATTERN}\): ).+$/\1**************** [MASKED]/'"

# Stream filter for local pipelines (reading from stdin, writing to stdout)
mask_secrets_filter() {
    sed -E \
        -e "s/^(${SENSITIVE_KEY_PATTERN})=.+$/\1=**************** [MASKED]/" \
        -e "s/(New database password: ).+$/\1**************** [MASKED]/" \
        -e "s/([[:space:]]*[A-Za-z0-9_-]+ \(${SENSITIVE_KEY_PATTERN}\): ).+$/\1**************** [MASKED]/"
}

# Wrap command execution on remote host with automatic output masking
remote_exec_masked() {
    local cmd="$1"
    local timeout_secs="${2:-$DEFAULT_SSH_TIMEOUT}"
    local unmask="${3:-false}"

    if [[ "$unmask" == "true" ]]; then
        remote_exec "$cmd" "$timeout_secs"
    else
        remote_exec "${cmd} | ${REMOTE_MASK_FILTER}" "$timeout_secs"
    fi
}
