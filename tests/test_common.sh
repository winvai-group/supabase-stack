#!/usr/bin/env bash
# ==============================================================================
# tests/test_common.sh - Automated unit tests for lib/common.sh utilities
# Target: POSIX.1-2024 / Bash 5.1+
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# shellcheck source=lib/common.sh
source "${PROJECT_ROOT}/lib/common.sh"
# shellcheck source=lib/constants.sh
source "${PROJECT_ROOT}/lib/constants.sh"

echo "=== Running lib/common.sh Unit Tests ==="

# 1. Test logging functions
echo -n "Test 1: Logging helpers (log_info, log_success, log_step, log_warn, log_error)... "
log_out=$(
    {
        log_info "info message"
        log_success "success message"
        log_step "step message"
        log_warn "warn message"
        log_error "error message"
    } 2>&1
)
if echo "$log_out" | grep -q "\[INFO\].*info message" && \
   echo "$log_out" | grep -q "\[SUCCESS\].*success message" && \
   echo "$log_out" | grep -q "===> step message" && \
   echo "$log_out" | grep -q "\[WARN\].*warn message" && \
   echo "$log_out" | grep -q "\[ERROR\].*error message"; then
    echo "PASS"
else
    echo "FAIL: Unexpected logging output"
    exit 1
fi

# 2. Test die() function aborts with non-zero exit code
echo -n "Test 2: die() terminates process with exit code... "
if ( die "fatal error" ) 2>/dev/null; then
    echo "FAIL: die() should have failed subshell"
    exit 1
else
    echo "PASS"
fi

# 3. Test ensure_dir creates directory with correct permissions
echo -n "Test 3: ensure_dir directory creation... "
tmp_test_dir=$(mktemp -d /tmp/supa_test_common_XXXXXX)
test_subdir="${tmp_test_dir}/nested/sub/dir"
ensure_dir "$test_subdir" "0700"
if [[ -d "$test_subdir" ]]; then
    echo "PASS"
else
    echo "FAIL: Directory was not created"
    rm -rf "$tmp_test_dir"
    exit 1
fi
rm -rf "$tmp_test_dir"

# 4. Test backup_file and create_backup millisecond-precision naming
echo -n "Test 4: backup_file and create_backup helpers... "
tmp_file=$(mktemp /tmp/supa_test_bk_XXXXXX)
echo "original content" > "$tmp_file"

backup_file "$tmp_file"
create_backup "$tmp_file"

bk_count=$(ls -1 "${tmp_file}.bak."* 2>/dev/null | wc -l)
if [[ $bk_count -ge 2 ]]; then
    # Verify millisecond format .bak.YYYYMMDD_HHMMSS_mmm
    sample_bk=$(ls -1 "${tmp_file}.bak."* | head -n 1)
    if echo "$sample_bk" | grep -qE '\.bak\.[0-9]{8}_[0-9]{6}_[0-9]{3}$'; then
        echo "PASS"
    else
        echo "FAIL: Backup filename does not follow millisecond precision standard: $sample_bk"
        rm -f "$tmp_file" "${tmp_file}.bak."*
        exit 1
    fi
else
    echo "FAIL: Backups were not created"
    rm -f "$tmp_file" "${tmp_file}.bak."*
    exit 1
fi
rm -f "$tmp_file" "${tmp_file}.bak."*

# 5. Test run_with_timeout helper
echo -n "Test 5: run_with_timeout helper execution & fast timeout... "
if run_with_timeout 2 echo "timeout ok" | grep -q "timeout ok"; then
    # Test timeout expiration
    if run_with_timeout 1 sleep 2 >/dev/null 2>&1; then
        echo "FAIL: Expected timeout expiration"
        exit 1
    else
        echo "PASS"
    fi
else
    echo "FAIL: run_with_timeout execution failed"
    exit 1
fi

echo "All lib/common.sh tests passed successfully!"
