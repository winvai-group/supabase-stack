#!/usr/bin/env bash
# ==============================================================================
# lib/constants.sh - Enterprise Standard Constants & Default Network Ports
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================
# Enforces Single Source of Truth for standard protocol ports, operational
# timeouts, network probes, file permissions, and system thresholds.
# ==============================================================================
# shellcheck disable=SC2034 # Single-source-of-truth constants consumed by sourcing modules

# Include guard
if [[ -n "${_SUPA_CONSTANTS_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_CONSTANTS_SH_LOADED=1

# IANA Well-Known & Standard Service Ports
readonly DEFAULT_SSH_PORT=22
readonly DEFAULT_HTTP_PORT=80
readonly DEFAULT_HTTPS_PORT=443

# Edge Proxy Binding & Port Conflict Guard Defaults
readonly DEFAULT_PORT_CONFLICT_POLICY="fail"
readonly DEFAULT_PROXY_BIND_ADDR="0.0.0.0"

# Supabase Internal & Infrastructure Service Ports
readonly DEFAULT_KONG_HTTP_PORT=8000
readonly DEFAULT_KONG_HTTPS_PORT=8443
readonly DEFAULT_STUDIO_PORT=3000
readonly DEFAULT_POSTGRES_PORT=5432
readonly DEFAULT_POOLER_PORT=6543
readonly DEFAULT_STORAGE_PORT=5000
readonly DEFAULT_AUTH_PORT=9999
readonly DEFAULT_REST_PORT=3001
readonly DEFAULT_REALTIME_PORT=4001 # Distinct host default (container-internal listener may share 4000 in its own namespace)
readonly DEFAULT_ANALYTICS_PORT=4000

# Auxiliary Ports
readonly DEFAULT_TEMPLATES_PORT=8088
readonly DEFAULT_VECTOR_PORT=9001
readonly DEFAULT_SMTP_PORT=587

# Model Context Protocol (MCP) Defaults
readonly DEFAULT_MCP_MODE="disabled"
readonly DEFAULT_MCP_LOCAL_PORT=8000
readonly DEFAULT_MCP_DEV_LOCAL_PORT=8000
readonly DEFAULT_MCP_STAGE_LOCAL_PORT=8001
readonly DEFAULT_MCP_PROD_LOCAL_PORT=8002

# Standard Operational Timeouts (Seconds) - single source of truth aligned with anti-hang policy
readonly DEFAULT_CONNECT_TIMEOUT_SEC=5
readonly DEFAULT_SERVER_ALIVE_INTERVAL_SEC=3
readonly DEFAULT_SERVER_ALIVE_COUNT_MAX=2
readonly DEFAULT_SSH_CHECK_TIMEOUT_SEC=15
readonly DEFAULT_PROBE_TIMEOUT_SEC=15
readonly DEFAULT_COMMAND_TIMEOUT_SEC=30
readonly DEFAULT_REMOTE_EXEC_TIMEOUT_SEC=30
readonly DEFAULT_CERT_RESTORE_TIMEOUT_SEC=45
readonly DEFAULT_OPERATION_TIMEOUT_SEC=60
readonly DEFAULT_PREFLIGHT_TIMEOUT_SEC=10
readonly DEFAULT_BACKUP_TIMEOUT_SEC=120
readonly DEFAULT_EXTENDED_TIMEOUT_SEC=300
readonly DEFAULT_START_TIMEOUT_SEC=600
readonly DEFAULT_IMAGE_STREAM_TIMEOUT_SEC=600
readonly DEFAULT_PULL_TIMEOUT_SEC=1800
readonly DEFAULT_IMAGE_PULL_TIMEOUT_SEC=1800
readonly DEFAULT_IMAGE_PULL_RETRIES=5
readonly DEFAULT_DOCKER_REGISTRY_MIRROR=""

# File & Directory Permission Modes
readonly DIR_MODE_STD="0755"
readonly DIR_MODE_SECURE="0700"
readonly DIR_MODE_RESTRICTED="0750"
readonly FILE_MODE_STD="0644"
readonly FILE_MODE_SECURE="0600"
readonly FILE_MODE_GROUP_READ="0640"

# Retry Counts & Delays
readonly DEFAULT_RETRY_COUNT=5
readonly DEFAULT_RETRY_INTERVAL_SEC=2
readonly DEFAULT_SOCKET_RESTART_DELAY_SEC=1

# Supported Target OS Policy (Ubuntu Server 24.04 & 26.04 only)
readonly SUPPORTED_OS_ID="ubuntu"
readonly SUPPORTED_OS_VERSIONS="24.04 26.04"

# Upstream Vendor Repository Sync Defaults
readonly DEFAULT_SUPABASE_UPSTREAM_REPO="git@github.com:supabase/supabase.git"
readonly DEFAULT_SUPABASE_UPSTREAM_REF=""
readonly DEFAULT_SUPABASE_UPSTREAM_DEPTH=1
readonly DEFAULT_GIT_SYNC_TIMEOUT_SEC=600

# SSL & Cryptographic Constants
readonly DEFAULT_RSA_KEY_SIZE=2048
readonly DEFAULT_DEV_CA_EXPIRY_DAYS=3650
readonly DEFAULT_DEV_CERT_EXPIRY_DAYS=365
readonly DEFAULT_CERT_CHECKEND_SEC=86400
readonly SECONDS_PER_DAY=86400

# IP, Loopback & RFC1918 Private Network Constants
readonly DEFAULT_LOOPBACK_IP="127.0.0.1"
readonly DEFAULT_ANY_IP="0.0.0.0"
readonly DEFAULT_DEV_LOCALHOST_ALIAS="dev.localhost"
readonly DEFAULT_DOCKER_BRIDGE_GATEWAY_IP="172.18.0.1"
readonly DEFAULT_RFC1918_CLASS_A="10.0.0.0/8"
readonly DEFAULT_RFC1918_CLASS_B="172.16.0.0/12"
readonly DEFAULT_RFC1918_CLASS_C="192.168.0.0/16"

# HTTP Status Codes
readonly HTTP_STATUS_OK=200
readonly HTTP_STATUS_MOVED=301
readonly HTTP_STATUS_FOUND=302
readonly HTTP_STATUS_FORBIDDEN=403
readonly HTTP_STATUS_NOT_FOUND=404

# Canonical External Vendor URLs
readonly URL_DOCKER_APT_REPO="https://download.docker.com/linux"
readonly URL_DOCKER_GPG_UBUNTU="https://download.docker.com/linux/ubuntu/gpg"
readonly URL_AWS_CLI_V2="https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip"
readonly URL_SUPABASE_UPSTREAM="${DEFAULT_SUPABASE_UPSTREAM_REPO}"
readonly URL_SUPABASE_WEB="https://github.com/supabase/supabase"
