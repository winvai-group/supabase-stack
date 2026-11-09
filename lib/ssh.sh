#!/usr/bin/env bash
# ==============================================================================
# lib/ssh.sh - Remote SSH/SCP execution facade (sources auth & transport modules)
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_SSH_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_SSH_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/known_hosts.sh
source "$(dirname "${BASH_SOURCE[0]}")/known_hosts.sh"
# shellcheck source=lib/ssh_auth.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh_auth.sh"
# shellcheck source=lib/ssh_transport.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh_transport.sh"
