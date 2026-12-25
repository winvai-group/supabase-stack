#!/usr/bin/env bash
# ==============================================================================
# tests/test_upstream_sync.sh - Unit tests for --update-supabase-master sync
# Target: Ubuntu Server 24.04 / 26.04 (Bash 5.1+)
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# shellcheck source=lib/common.sh
source "${PROJECT_ROOT}/lib/common.sh"
# shellcheck source=lib/constants.sh
source "${PROJECT_ROOT}/lib/constants.sh"
# shellcheck source=lib/upstream.sh
source "${PROJECT_ROOT}/lib/upstream.sh"

echo "=== Running Upstream Repository Sync (--update-supabase-master) Tests ==="

# 1. Verify default upstream constant and dynamic resolution
echo -n "Test 1: Upstream constant & dynamic path resolution... "
resolved_default="$(resolve_supabase_master_dir)"
if [[ "${DEFAULT_SUPABASE_UPSTREAM_REPO}" == "git@github.com:supabase/supabase.git" &&
    "${resolved_default}" == */supabase-master ]]; then
    echo "PASS"
else
    echo "FAIL (REPO=${DEFAULT_SUPABASE_UPSTREAM_REPO}, PATH=${resolved_default})"
    exit 1
fi

TMP_ROOT="$(mktemp -d /tmp/supa_upstream_test_XXXXXX)"
trap 'rm -rf "$TMP_ROOT"' EXIT

# Set up local bare upstream repo + work commit
UPSTREAM_BARE="${TMP_ROOT}/upstream.git"
SEED_DIR="${TMP_ROOT}/seed"
git init -q --bare -b master "${UPSTREAM_BARE}"
git clone -q "${UPSTREAM_BARE}" "${SEED_DIR}" >/dev/null 2>&1
git -C "${SEED_DIR}" config user.name "Test"
git -C "${SEED_DIR}" config user.email "test@example.invalid"
git -C "${SEED_DIR}" config commit.gpgsign false
mkdir -p "${SEED_DIR}/docker"
echo "v1" >"${SEED_DIR}/docker/VERSION_TEST"
git -C "${SEED_DIR}" add .
git -C "${SEED_DIR}" commit -q -m "initial upstream"
git -C "${SEED_DIR}" push -q -u origin master >/dev/null 2>&1
COMMIT_1="$(git -C "${SEED_DIR}" rev-parse --short HEAD)"

TARGET_DIR="${TMP_ROOT}/supabase-master"

# 2. Test fresh clone into missing directory
echo -n "Test 2: Fresh clone via update_supabase_master... "
if update_supabase_master --dir "${TARGET_DIR}" --repo "file://${UPSTREAM_BARE}" --depth 0 >/dev/null 2>&1 &&
    [[ -d "${TARGET_DIR}/.git" && "$(cat "${TARGET_DIR}/docker/VERSION_TEST")" == "v1" ]]; then
    echo "PASS"
else
    echo "FAIL"
    exit 1
fi

# 3. Test fast-forward update when upstream advances
echo -n "Test 3: Fast-forward update after new upstream commit... "
echo "v2" >"${SEED_DIR}/docker/VERSION_TEST"
git -C "${SEED_DIR}" add .
git -C "${SEED_DIR}" commit -q -m "upstream update v2"
git -C "${SEED_DIR}" push -q origin master >/dev/null 2>&1
COMMIT_2="$(git -C "${SEED_DIR}" rev-parse --short HEAD)"

update_rc=0
update_supabase_master --dir "${TARGET_DIR}" --repo "file://${UPSTREAM_BARE}" --depth 0 >/dev/null 2>&1 || update_rc=$?
head_short="$(git -C "${TARGET_DIR}" rev-parse --short HEAD)"
ver_test="$(cat "${TARGET_DIR}/docker/VERSION_TEST")"
if [[ "$update_rc" -eq 0 && "$head_short" == "${COMMIT_2}" && "${COMMIT_1}" != "${COMMIT_2}" && "$ver_test" == "v2" ]]; then
    echo "PASS"
else
    echo "FAIL"
    exit 1
fi

# 4. Test remote mismatch remediation & dirty-tree rejection
echo -n "Test 4: Reject update when local upstream tree is dirty... "
echo "dirty" >"${TARGET_DIR}/docker/VERSION_TEST"
if (update_supabase_master --dir "${TARGET_DIR}" --repo "file://${UPSTREAM_BARE}" --depth 0 >/dev/null 2>&1); then
    echo "FAIL (should reject dirty upstream tree)"
    exit 1
else
    echo "PASS"
fi
git -C "${TARGET_DIR}" checkout -q -- docker/VERSION_TEST

# 5. Test migrating non-Git directory cleanly
echo -n "Test 5: Initialize Git-tracked clone over non-Git directory... "
NON_GIT_DIR="${TMP_ROOT}/supabase-master-legacy"
mkdir -p "${NON_GIT_DIR}/docker"
echo "legacy" >"${NON_GIT_DIR}/docker/LEGACY"
if update_supabase_master --dir "${NON_GIT_DIR}" --repo "file://${UPSTREAM_BARE}" --depth 0 >/dev/null 2>&1 &&
    [[ -d "${NON_GIT_DIR}/.git" && ! -f "${NON_GIT_DIR}/docker/LEGACY" && "$(cat "${NON_GIT_DIR}/docker/VERSION_TEST")" == "v2" ]]; then
    echo "PASS"
else
    echo "FAIL"
    exit 1
fi

# 6. Test CLI --help mentions --update-supabase-master
echo -n "Test 6: CLI --help documents --update-supabase-master... "
help_out="$("${PROJECT_ROOT}/bin/supabase-stack" --help)"
if grep -q -- "--update-supabase-master" <<<"$help_out"; then
    echo "PASS"
else
    echo "FAIL"
    exit 1
fi

echo "All upstream repository sync unit tests passed successfully!"
