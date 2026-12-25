#!/usr/bin/env bash
# ==============================================================================
# lib/common.sh - Shared utilities, logging, timeouts, and backup handler
# ==============================================================================

set -Eeuo pipefail

# Include guard to allow multiple safe sourcings
if [[ -n "${_SUPA_COMMON_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_COMMON_SH_LOADED=1

COMMON_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "${COMMON_LIB_DIR}/constants.sh" ]]; then
    # shellcheck source=lib/constants.sh
    source "${COMMON_LIB_DIR}/constants.sh"
fi

# ANSI color codes
readonly COLOR_RESET="\033[0m"
# shellcheck disable=SC2034 # Shared ANSI color constant consumed by sourcing modules
readonly COLOR_BOLD="\033[1m"
readonly COLOR_GREEN="\033[32m"
readonly COLOR_YELLOW="\033[33m"
readonly COLOR_RED="\033[31m"
readonly COLOR_CYAN="\033[36m"
# shellcheck disable=SC2034 # Shared ANSI color constant consumed by sourcing modules
readonly COLOR_BLUE="\033[34m"

# Timeout aliases derived from lib/constants.sh (single source of truth)
# shellcheck disable=SC2034 # Shared timeout aliases consumed by sourcing modules
{
    readonly DEFAULT_CMD_TIMEOUT="${DEFAULT_COMMAND_TIMEOUT_SEC}"
    readonly DEFAULT_NET_TIMEOUT="${DEFAULT_PROBE_TIMEOUT_SEC}"
    readonly DEFAULT_SSH_TIMEOUT="${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC}"
}

# Logging functions
log_info() {
    printf "${COLOR_GREEN}[INFO]${COLOR_RESET} %s\n" "$*"
}

log_success() {
    printf "${COLOR_GREEN}[SUCCESS]${COLOR_RESET} %s\n" "$*"
}

log_step() {
    printf "${COLOR_CYAN}===> %s${COLOR_RESET}\n" "$*"
}

log_warn() {
    printf "${COLOR_YELLOW}[WARN]${COLOR_RESET} %s\n" "$*" >&2
}

log_error() {
    printf "${COLOR_RED}[ERROR]${COLOR_RESET} %s\n" "$*" >&2
}

die() {
    log_error "$*"
    exit 1
}

# Millisecond-precision backup handler (Rule 8 compliant)
# Format: <filename>.bak.YYYYMMDD_HHMMSS_mmm
backup_file() {
    local target="$1"
    if [[ ! -f "$target" ]]; then
        return 0
    fi

    local ts
    ts=$(date +%Y%m%d_%H%M%S_%3N)
    local backup_target="${target}.bak.${ts}"

    cp -p "$target" "$backup_target"
    log_info "Created backup: ${backup_target}"
}

create_backup() {
    backup_file "$@"
}

# Run command with explicit timeout (Rule 1 compliant)
run_with_timeout() {
    local timeout_secs="$1"
    shift
    timeout "${timeout_secs}s" "$@"
}

# Ensure directory exists with given permissions
ensure_dir() {
    local dir="$1"
    local mode="${2:-0755}"
    if [[ ! -d "$dir" ]]; then
        mkdir -p "$dir"
        chmod "$mode" "$dir"
    fi
}

# Encode KEY=VALUE arguments into a base64 JSON payload for safe remote .env updates
encode_kv_json_b64() {
    python3 -c '
import base64, json, sys
data = {}
for item in sys.argv[1:]:
    k, _, v = item.partition("=")
    data[k] = v.replace("\r", "").replace("\n", "")
print(base64.b64encode(json.dumps(data).encode("utf-8")).decode("ascii"))
' "$@"
}

# Emit remote python3 command to idempotently update .env from base64 JSON env var
emit_py_env_update_cmd() {
    local target_env="$1"
    local mode_str="$2"
    local b64_var="$3"
    cat <<EOF_HELPER
python3 - "${target_env}" "${mode_str}" "${b64_var}" << 'EOF_PYTHON'
import base64, json, os, sys, tempfile

env_path = sys.argv[1]
file_mode = int(sys.argv[2], 8)
raw_b64 = os.environ.get(sys.argv[3], '')
if not raw_b64:
    sys.exit(0)
updates = json.loads(base64.b64decode(raw_b64).decode('utf-8'))

lines = []
if os.path.exists(env_path):
    with open(env_path, 'r', encoding='utf-8', errors='replace') as f:
        lines = f.read().splitlines()

seen = set()
out = []
for line in lines:
    matched = False
    for k, v in updates.items():
        if line.startswith(k + '='):
            if k not in seen:
                out.append(f'{k}={v}')
                seen.add(k)
            matched = True
            break
    if not matched:
        out.append(line)

for k, v in updates.items():
    if k not in seen:
        out.append(f'{k}={v}')

env_dir = os.path.dirname(os.path.abspath(env_path)) or '.'
fd, tmp_path = tempfile.mkstemp(dir=env_dir, prefix='.env.tmp.')
try:
    with os.fdopen(fd, 'w', encoding='utf-8') as f:
        f.write('\n'.join(out) + '\n')
    os.chmod(tmp_path, file_mode)
    os.replace(tmp_path, env_path)
    os.chmod(env_path, file_mode)
except Exception:
    if os.path.exists(tmp_path):
        os.unlink(tmp_path)
    raise
EOF_PYTHON
EOF_HELPER
}
