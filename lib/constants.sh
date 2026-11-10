#!/usr/bin/env bash
# ==============================================================================
# lib/constants.sh - Enterprise Standard Constants & Default Network Ports
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================
# Enforces Single Source of Truth for standard protocol ports, operational
# timeouts, network probes, file permissions, and system thresholds.
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_CONSTANTS_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_CONSTANTS_SH_LOADED=1

# IANA Well-Known & Standard Service Ports
readonly DEFAULT_SSH_PORT=22
readonly DEFAULT_HTTP_PORT=80
readonly DEFAULT_HTTPS_PORT=443
readonly DEFAULT_HARDENED_SSH_PORT=22222

# Supabase Internal & Infrastructure Service Ports
readonly DEFAULT_KONG_HTTP_PORT=8000
readonly DEFAULT_KONG_HTTPS_PORT=8443
readonly DEFAULT_STUDIO_PORT=3000
readonly DEFAULT_POSTGRES_PORT=5432
readonly DEFAULT_POOLER_PORT=6543
readonly DEFAULT_STORAGE_PORT=5000
readonly DEFAULT_AUTH_PORT=9999
readonly DEFAULT_REST_PORT=3001
readonly DEFAULT_REALTIME_PORT=4000
readonly DEFAULT_ANALYTICS_PORT=4000

# Observability, Monitoring & Auxiliary Ports
readonly DEFAULT_VM_PORT=8428
readonly DEFAULT_NODE_EXPORTER_PORT=9100
readonly DEFAULT_TEMPLATES_PORT=8088
readonly DEFAULT_VECTOR_PORT=9001
readonly DEFAULT_DEV_PROXY_PORT=8080

# Model Context Protocol (MCP) Defaults
readonly DEFAULT_MCP_MODE="disabled"
readonly DEFAULT_MCP_LOCAL_PORT=8000
readonly DEFAULT_MCP_DEV_LOCAL_PORT=8000
readonly DEFAULT_MCP_STAGE_LOCAL_PORT=8001
readonly DEFAULT_MCP_PROD_LOCAL_PORT=8002

# Standard Operational Timeouts (Seconds)
readonly DEFAULT_CONNECT_TIMEOUT_SEC=30
readonly DEFAULT_SERVER_ALIVE_INTERVAL_SEC=15
readonly DEFAULT_SERVER_ALIVE_COUNT_MAX=4
readonly DEFAULT_SSH_CHECK_TIMEOUT_SEC=25
readonly DEFAULT_PROBE_TIMEOUT_SEC=15
readonly DEFAULT_COMMAND_TIMEOUT_SEC=30
readonly DEFAULT_REMOTE_EXEC_TIMEOUT_SEC=30
readonly DEFAULT_CERT_RESTORE_TIMEOUT_SEC=45
readonly DEFAULT_HARDEN_TIMEOUT_SEC=60
readonly DEFAULT_PREFLIGHT_TIMEOUT_SEC=6
readonly DEFAULT_BACKUP_TIMEOUT_SEC=120
readonly DEFAULT_EXTENDED_TIMEOUT_SEC=300
readonly DEFAULT_START_TIMEOUT_SEC=600
readonly DEFAULT_IMAGE_STREAM_TIMEOUT_SEC=600
readonly DEFAULT_PULL_TIMEOUT_SEC=1800
readonly DEFAULT_IMAGE_PULL_TIMEOUT_SEC=1800
readonly DEFAULT_IMAGE_PULL_RETRIES=5
readonly DEFAULT_DOCKER_REGISTRY_MIRROR="https://dockerhub.timeweb.cloud"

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

# Fail2ban Defaults
readonly DEFAULT_FAIL2BAN_BANTIME=3600
readonly DEFAULT_FAIL2BAN_FINDTIME=600
readonly DEFAULT_FAIL2BAN_MAXRETRY=5

# SSH Daemon Configuration Limits
readonly DEFAULT_SSHD_MAX_AUTH_TRIES=3
readonly DEFAULT_SSHD_LOGIN_GRACE_TIME=30
readonly DEFAULT_SSHD_CLIENT_ALIVE_INTERVAL=300
readonly DEFAULT_SSHD_CLIENT_ALIVE_COUNT_MAX=2

# SSL & Cryptographic Constants
readonly DEFAULT_RSA_KEY_SIZE=2048
readonly DEFAULT_DEV_CA_EXPIRY_DAYS=3650
readonly DEFAULT_DEV_CERT_EXPIRY_DAYS=365
readonly DEFAULT_CERT_CHECKEND_SEC=86400
readonly SECONDS_PER_DAY=86400

# IP & Loopback Constants
readonly DEFAULT_LOOPBACK_IP="127.0.0.1"
readonly DEFAULT_ANY_IP="0.0.0.0"
readonly DEFAULT_DEV_LOCALHOST_ALIAS="dev.localhost"
readonly DEFAULT_DOCKER_BRIDGE_GATEWAY_IP="172.18.0.1"

# HTTP Status Codes
readonly HTTP_STATUS_OK=200
readonly HTTP_STATUS_MOVED=301
readonly HTTP_STATUS_FOUND=302
readonly HTTP_STATUS_FORBIDDEN=403
readonly HTTP_STATUS_NOT_FOUND=404

# Canonical External Vendor URLs
readonly URL_TELEGRAM_API="https://api.telegram.org"
readonly URL_DOCKER_APT_REPO="https://download.docker.com/linux"
readonly URL_DOCKER_GPG_UBUNTU="https://download.docker.com/linux/ubuntu/gpg"
readonly URL_DOCKER_GPG_DEBIAN="https://download.docker.com/linux/debian/gpg"
readonly URL_DOCKER_RPM_REPO="https://download.docker.com/linux/centos/docker-ce.repo"
readonly URL_AWS_CLI_V2="https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip"
readonly URL_VM_RELEASE_BASE="https://github.com/VictoriaMetrics/VictoriaMetrics/releases/download"
readonly DEFAULT_VM_VERSION="v1.107.0"
readonly URL_VM_RELEASE="https://github.com/VictoriaMetrics/VictoriaMetrics/releases/download/v1.107.0/victoria-metrics-linux-amd64-v1.107.0.tar.gz"
readonly URL_SUPABASE_UPSTREAM="https://github.com/supabase/supabase.git"
readonly URL_SUPABASE_WEB="https://github.com/supabase/supabase"

# Alerting & Resource Threshold Defaults
readonly DEFAULT_ALERT_CPU_THRESHOLD=90.0
readonly DEFAULT_ALERT_RAM_THRESHOLD=90.0
readonly DEFAULT_ALERT_DISK_THRESHOLD=85.0
readonly DEFAULT_ALERT_INTERVAL_SEC=30
readonly DEFAULT_ALERT_COOLDOWN_SEC=900
