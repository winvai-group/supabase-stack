#!/usr/bin/env bash
# ==============================================================================
# lib/constants.sh - Enterprise Standard Constants & Default Network Ports
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# ==============================================================================
# Enforces Single Source of Truth for standard protocol ports, operational
# timeouts, network probes, and system thresholds across Supabase Stack.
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

# Standard Operational Timeouts (Seconds)
readonly DEFAULT_CONNECT_TIMEOUT_SEC=5
readonly DEFAULT_COMMAND_TIMEOUT_SEC=15
readonly DEFAULT_PROBE_TIMEOUT_SEC=10
readonly DEFAULT_REMOTE_EXEC_TIMEOUT_SEC=30
readonly DEFAULT_HARDEN_TIMEOUT_SEC=60
readonly DEFAULT_PREFLIGHT_TIMEOUT_SEC=6

# Alerting & Resource Threshold Defaults
readonly DEFAULT_ALERT_CPU_THRESHOLD=90.0
readonly DEFAULT_ALERT_RAM_THRESHOLD=90.0
readonly DEFAULT_ALERT_DISK_THRESHOLD=85.0
readonly DEFAULT_ALERT_INTERVAL_SEC=30
readonly DEFAULT_ALERT_COOLDOWN_SEC=900
