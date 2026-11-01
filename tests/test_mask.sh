#!/usr/bin/env bash
# ==============================================================================
# tests/test_mask.sh - Unit tests for secret masking filter
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# shellcheck source=lib/common.sh
source "${PROJECT_ROOT}/lib/common.sh"
# shellcheck source=lib/mask.sh
source "${PROJECT_ROOT}/lib/mask.sh"

echo "=== Running Secret Masking Tests ==="

test_sample="
JWT_SECRET=supersecretjwtstring12345
ANON_KEY=eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJyb2xlIjoiYW5vbiJ9.secret
SERVICE_ROLE_KEY=eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJyb2xlIjoic2VydmljZV9yb2xlIn0.secret
SECRET_KEY_BASE=secretbasekey1234567890
REALTIME_DB_ENC_KEY=realtimekey123456
VAULT_ENC_KEY=vaultkey1234567890
PG_META_CRYPTO_KEY=cryptokey1234567890
LOGFLARE_PUBLIC_ACCESS_TOKEN=publictoken123
LOGFLARE_PRIVATE_ACCESS_TOKEN=privatetoken456
S3_PROTOCOL_ACCESS_KEY_ID=s3accessid123
S3_PROTOCOL_ACCESS_KEY_SECRET=s3secretkey456
MINIO_ROOT_PASSWORD=miniorootpass123
POSTGRES_PASSWORD=postgressecretpassword99
DASHBOARD_PASSWORD=dashboardsecretpassword88
SUPABASE_PUBLISHABLE_KEY=sb_publishable_token_12345
SUPABASE_SECRET_KEY=sb_secret_token_67890
JWT_KEYS=[{\"kty\":\"EC\",\"kid\":\"secret-kid\"}]
JWT_JWKS={\"keys\":[{\"kty\":\"EC\"}]}
SMTP_PASS=mygooglesmtppassword

New database password: randomdbpassword123
  Postgres (POSTGRES_PASSWORD): currentpgpass
  Dashboard (DASHBOARD_PASSWORD): currentdashpass
"

masked_output=$(printf '%s\n' "$test_sample" | mask_secrets_filter)

# Verify no raw secrets leaked
for leak in "supersecretjwtstring12345" "eyJhbGciOiJIUzI1NiIs" "secretbasekey1234567890" \
            "realtimekey123456" "vaultkey1234567890" "cryptokey1234567890" \
            "publictoken123" "privatetoken456" "s3accessid123" "s3secretkey456" \
            "miniorootpass123" "postgressecretpassword99" "dashboardsecretpassword88" \
            "sb_publishable_token_12345" "sb_secret_token_67890" "secret-kid" \
            "mygooglesmtppassword" "randomdbpassword123" "currentpgpass" "currentdashpass"; do
    if echo "$masked_output" | grep -q "$leak"; then
        die "Test failed: Secret leaked in masked output: $leak"
    fi
done

# Verify masked tags exist
if ! echo "$masked_output" | grep -q "POSTGRES_PASSWORD=\*\*\*\*\*\*\*\*\*\*\*\*\*\*\*\* \[MASKED\]"; then
    die "Test failed: POSTGRES_PASSWORD was not properly masked"
fi

if ! echo "$masked_output" | grep -q "DASHBOARD_PASSWORD=\*\*\*\*\*\*\*\*\*\*\*\*\*\*\*\* \[MASKED\]"; then
    die "Test failed: DASHBOARD_PASSWORD was not properly masked"
fi

if ! echo "$masked_output" | grep -q "SUPABASE_PUBLISHABLE_KEY=\*\*\*\*\*\*\*\*\*\*\*\*\*\*\*\* \[MASKED\]"; then
    die "Test failed: SUPABASE_PUBLISHABLE_KEY was not properly masked"
fi

echo "All secret masking tests passed successfully!"
