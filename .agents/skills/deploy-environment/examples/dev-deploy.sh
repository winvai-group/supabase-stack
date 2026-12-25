#!/usr/bin/env bash
# Example: Deploying local development environment
set -Eeuo pipefail

ENV="dev"
./bin/supabase-stack -e "$ENV" check-connection
./bin/supabase-stack -e "$ENV" setup
./bin/supabase-stack -e "$ENV" start
./bin/supabase-stack -e "$ENV" verify
./bin/supabase-stack -e "$ENV" studio-credentials
