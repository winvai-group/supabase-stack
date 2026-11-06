# Supabase Stack - Self-Hosting Deployment Service

A production-grade, modular orchestration and management service for self-hosting Supabase across local development (virtualized or bare-metal Linux), staging (Cloud VPS), and production cloud environments.

---

## Table of Contents
1. [Overview](#overview)
2. [Key Architecture & Features](#key-architecture--features)
3. [Repository Structure](#repository-structure)
4. [Prerequisites & Supported Systems](#prerequisites--supported-systems)
5. [Configuration Guide](#configuration-guide)
6. [Centralized Jump Host / Bastion Proxying](#centralized-jump-host--bastion-proxying)
7. [Automated SSH Host Key & Known Hosts Remediation](#automated-ssh-host-key--known-hosts-remediation)
8. [CLI Command & Upstream Flags Reference](#cli-command--upstream-flags-reference)
9. [Zero Terminal Secret Exposure (Masking)](#zero-terminal-secret-exposure-masking)
10. [Supabase Studio Access from Windows 11](#supabase-studio-access-from-windows-11)
11. [Studio Credentials Retrieval](#studio-credentials-retrieval)
12. [Step-by-Step Manual Server Preparation & Deployment Guide](#step-by-step-manual-server-preparation--deployment-guide)
    - [Phase 1: Operating System & Container Runtime Setup](#phase-1-operating-system--container-runtime-setup)
    - [Phase 2: Security & Perimeter Hardening (Standalone 3-Port Firewall)](#phase-2-security--perimeter-hardening-standalone-3-port-firewall)
    - [Phase 3: Directory Structure & Vendor Sources Setup](#phase-3-directory-structure--vendor-sources-setup)
    - [Phase 4: SSL/TLS Certificate Generation (Dev, Stage, Prod)](#phase-4-ssltls-certificate-generation-dev-stage-prod)
    - [Phase 5: Environment Variables & Secret Configuration (.env)](#phase-5-environment-variables--secret-configuration-env)
    - [Phase 6: Stack Startup & Container Orchestration](#phase-6-stack-startup--container-orchestration)
    - [Phase 7: Database Schema Ownership Reassignment](#phase-7-database-schema-ownership-reassignment)
    - [Phase 8: Monitoring & Watchdog Daemons Setup](#phase-8-monitoring--watchdog-daemons-setup)
13. [Automated CLI Deployment & Verification (Dev, Stage, Prod)](#automated-cli-deployment--verification-dev-stage-prod)
14. [Security & Non-Superuser Model](#security--non-superuser-model)
15. [Custom Email Templates](#custom-email-templates)
16. [S3 Protocol Endpoint](#s3-protocol-endpoint)
17. [Local Caching & Performance Optimization](#local-caching--performance-optimization)
18. [Verification & Testing](#verification--testing)
19. [Translations](#translations)

---

## Overview

Supabase Stack delivers an automated, reproducible deployment framework built on official Supabase self-hosted Docker components. It maintains complete immutability of upstream vendor files (`supabase-master/docker/*`) while providing a configuration-driven control plane for multi-environment lifecycles.

### Supported Environments
| Environment | Target Infrastructure | Domain | TLS / SSL Certificate | API Gateway |
|:---|:---|:---|:---|:---|
| **dev** | Local Machine / VM | Configured in `supabase-stack.conf` (e.g. `<DEV_DOMAIN>`) | Self-Signed / Local CA (OpenSSL SAN) | Envoy (8000) via Nginx (443) |
| **stage** | Cloud Staging VPS | Configured in `supabase-stack.conf` | Let's Encrypt (ACME HTTP-01) | Envoy (8000) via Nginx (443) |
| **prod** | Production Cloud VPS | Configured in `supabase-stack.conf` | Let's Encrypt (ACME HTTP-01) | Envoy (8000) via Nginx (443) |

---

## Key Architecture & Features

- **Upstream Immutability**: All original files in `supabase-master/docker/*` are preserved untouched. Enhancements are injected dynamically through Docker Compose overlay layers (`COMPOSE_FILE`) and modular wrapper utilities.
- **Zero Terminal Secret Exposure**: Passwords, JWT secrets, database credentials, and API keys generated during deployment and key rotation are automatically masked in console output (`**************** [MASKED]`).
- **Complete Upstream Flag Support**: The orchestrator surfaces all operational flags from upstream scripts:
  - `run.sh`: `start`, `stop`, `restart`, `recreate`, `status`, `logs`, `inspect`, `printenv`, `pull`, `config`, `compose-config`, `secrets`.
  - `setup.sh`: `--skip-deps`, `--with-aws`, `-p|--project-dir`, `--ref`, `--head`, `-y|--yes`.
  - `update.sh`: `--dry-run`, `--to`, `--from`, `-y|--yes`.
  - `reset.sh`: `-y`.
  - `utils/generate-keys.sh`: `--update-env`, `--unmask`.
  - `utils/add-new-auth-keys.sh`: `--update-env`, `--unmask`.
  - `utils/rotate-new-api-keys.sh`: `--update-env`, `--unmask`.
  - `utils/upgrade-pg17.sh`: `--yes`.
  - `utils/db-passwd.sh`, `utils/reassign-owner.sh`.
- **Local SSL Certificate Caching (Stage & Prod)**: Automated local caching of Let's Encrypt certificates, accounts, and DH parameters (gitignored in `cache/certs/`) to prevent ACME rate limit exhaustion (`too many certificates issued`) during frequent redeployments.
- **Local Container Image Caching (Dev)**: Automated caching and streaming of stack container image tarballs (gitignored in `cache/images/`) directly over SSH to accelerate repeated clean-state dev testing, with on-demand refresh (`--update-images`).
- **Windows 11 Studio Integration**: Built-in helpers to configure Windows 11 host resolution (`C:\Windows\System32\drivers\etc\hosts`) and export the Dev Root CA for instant browser trust.
- **Studio Credentials CLI**: One-click command and flag (`-s, --studio-credentials`) to display Studio URL, username, and password.
- **Unified Configuration**: A single configuration file (`config/supabase-stack.conf`) configures all environments, domains, SSH connections, jump hosts, and SMTP settings.
- **Integrated Observability**: Logflare analytics, Vector log collection, and Supabase Studio Logs Explorer enabled out-of-the-box.
- **Enterprise HTTPS**: Nginx reverse proxy with automated Let's Encrypt certificates on stage/prod, and cryptographically secure OpenSSL SAN certificates on dev.
- **Zero-Superuser Studio Security**: Reassigns public schema ownership to the standard `postgres` role and removes superuser permissions from Studio/Meta.
- **Custom Email Templates**: Pre-configured responsive HTML templates for sign-up, password recovery, magic links, user invitations, and email changes.
- **S3 Protocol Gateway**: Full SigV4 AWS S3 protocol compatibility for bucket and object operations at `/storage/v1/s3`.
- **Native MCP Server Support**: Supabase Studio Model Context Protocol (`/mcp`) endpoint exposed over HTTPS for AI agent integrations (Antigravity, Cursor, Windsurf) with automated Envoy RBAC unblocking and read-only role authentication.

---

## Repository Structure

```text
supabase-stack/
├── bin/
│   └── supabase-stack            # Primary orchestrator CLI entrypoint (< 300 lines)
├── lib/
│   ├── common.sh                 # Shared utilities, logging, millisecond backup, timeouts
│   ├── config.sh                 # Configuration loader and environment profile resolver
│   ├── ssh.sh                    # SSH / SCP wrapper with askpass and jump-host support
│   ├── docker.sh                 # Docker Compose and upstream run.sh dispatcher
│   ├── ssl.sh                    # OpenSSL self-signed and Let's Encrypt certificate manager
│   ├── templates.sh              # Responsive email templates and GoTrue integration
│   ├── superuser.sh              # Studio non-superuser enforcer and DB object reassigner
│   ├── mask.sh                   # Stream filter masking passwords and secrets on stdout
│   ├── upstream.sh               # Upstream Docker script and utility flag dispatcher
│   ├── studio.sh                 # Studio credentials extractor and Windows 11 access helpers
│   ├── deploy.sh                 # Host bootstrap, synchronization, and stack launcher
│   ├── verify.sh                 # End-to-end integration health probes
│   ├── hosts.sh                  # Client /etc/hosts & Windows 11 hosts helper
│   ├── cache_certs.sh            # SSL certificate local cache manager (Stage & Prod)
│   ├── cache_images.sh           # Container image local cache manager (Dev)
│   ├── harden.sh                 # Host security hardening orchestrator
│   ├── sshd_sec.sh               # SSH daemon hardening and port 22222 migration
│   ├── firewall_sec.sh           # Standalone 3-port firewall & DOCKER-USER isolation
│   ├── monitoring_sec.sh         # VictoriaMetrics monitoring setup
│   ├── telegram_sec.sh           # Multi-host Telegram watchdog bot installer
│   └── users_sec.sh              # Non-superuser administration policy enforcer
├── AGENTS.md                     # Antigravity agent operational guidelines & invariants
├── .agents/                      # Antigravity workspace customization catalog
│   ├── AGENTS.md                 # Rules applicable within the customization catalog
│   ├── rules/                    # Modular constraint rules (always_on / model_decision)
│   │   ├── upstream-invariance.md
│   │   ├── zero-hardcoded-config.md
│   │   ├── anti-hang-timeouts.md
│   │   ├── backup-invariant.md
│   │   ├── modular-architecture.md
│   │   ├── secret-masking.md
│   │   ├── network-routing.md
│   │   ├── studio-security.md
│   │   └── multi-distro-support.md
│   ├── skills/                   # Reusable operational & engineering workflows
│   │   ├── deploy-environment/   # Multi-tier provisioning & deployment
│   │   ├── verify-stack/         # Health probes & endpoint verification
│   │   ├── manage-secrets/       # Secret generation, masking & key rotation
│   │   ├── studio-windows-access/# Windows 11 browser integration & hosts management
│   │   └── server-hardening/     # Standalone security hardening & monitoring
│   ├── agents/                   # Custom specialized subagents
│   │   ├── supabase-architect.md # Systems topology & Compose overlays advisor
│   │   ├── deployment-verifier.md# Endpoint verification & health probe executor
│   │   └── security-auditor.md   # Security, secret masking & compliance auditor
│   ├── hooks.json                # PreToolUse and PostToolUse lifecycle event hooks
│   ├── mcp_config.json           # Workspace Model Context Protocol server definitions
│   ├── scripts/                  # Automated helper & audit scripts
│   │   ├── audit-secrets.sh
│   │   ├── pre-tool-audit.sh
│   │   └── post-tool-audit.sh
│   └── plugins/                  # Workspace bundled plugins
│       └── supabase-stack-ops/
│           └── plugin.json
├── cache/                        # Local untracked storage for certs & container images
│   ├── certs/                    # Let's Encrypt archives (stage, prod)
│   └── images/                   # Exported container image archives (*.tar) & manifest
├── config/
│   ├── supabase-stack.conf.example # Tracked safe template with dummy placeholders
│   ├── supabase-stack.conf       # Active configuration (gitignored)
│   └── dev-root-ca.crt           # Exported Dev Root CA for Windows 11 trust store
├── docs/                         # Technical documentation & project specifications
│   ├── README.md                 # Documentation catalog index
│   ├── architecture.md           # System architecture, topology, and security model
│   ├── production-guide.md       # Operational runbook for production maintenance
│   ├── plan.md                   # Implementation plan & phase decomposition
│   └── walkthrough.md            # Verification walkthrough & test reports
├── overlays/
│   └── docker-compose.custom.yml # Compose layer for email templates & dev SSL
├── scripts/                      # Client automation scripts & PowerShell modules
│   ├── Manage-HostsFile.ps1      # Windows 11 hosts file manager with backup & restore
│   └── Modules/HostsManager/     # PowerShell Script Module (PSM1 / PSD1)
├── services/                     # Background services & daemons
│   ├── supabase-exporter.sh      # Supabase Docker container Prometheus metrics exporter
│   ├── supabase-watchdog.py      # Host resource & container health watchdog daemon
│   ├── supabase-tg-bot.py        # Multi-host Telegram interactive bot
│   └── tg_bot/                   # Modular Telegram bot package
├── templates/
│   └── email/                    # Responsive HTML transactional email templates
│       ├── confirmation.html
│       ├── recovery.html
│       ├── magic_link.html
│       ├── invite.html
│       └── email_change.html
├── tests/
│   ├── test_cli.sh               # CLI parser and flag interface tests
│   ├── test_mask.sh              # Secret masking filter tests
│   ├── test_config.sh            # Configuration loader and profile switch tests
│   ├── test_ssl.sh               # OpenSSL SAN certificate generation tests
│   ├── test_ssh.sh               # Remote connectivity and jump-host tests
│   ├── test_cache.sh             # SSL certificate & image cache tests
│   ├── test_harden.sh            # Security hardening & monitoring unit tests
│   └── run_all.sh                # Test suite master runner
├── supabase-master/              # Official upstream Supabase repository (read-only)
│   └── docker/                   # Upstream compose files and utility scripts
├── supabase-stack.sh             # Convenience symlink to bin/supabase-stack
├── .gitignore                    # Version control exclusions protecting secrets
├── .gitattributes                # Consistent LF line endings
├── README.md                     # Canonical English documentation
└── README_RU.md                  # Comprehensive Russian documentation
```

---

## Prerequisites & Supported Systems

### Operating System Support
Any modern Linux distribution with systemd and Docker Engine support:
- **Debian / Ubuntu and derivatives**: Debian 11+, Ubuntu LTS releases, etc.
- **RHEL / Fedora and derivatives**: RHEL 8+, CentOS Stream, Rocky Linux, AlmaLinux, Fedora, etc.
- **Other distributions**: Any distribution compatible with Docker Engine and systemd.

### Local Machine Dependencies
- `bash` (v4.4+)
- `ssh`, `scp` (OpenSSH client)
- `curl`, `jq`
- `openssl` (v1.1+)

---

## Configuration Guide

1. Copy the tracked template:
   ```bash
   cp config/supabase-stack.conf.example config/supabase-stack.conf
   ```
2. Populate host, domain, and credential parameters in `config/supabase-stack.conf`:

```ini
# Global stack defaults
STACK_INSTALL_DIR="/opt/supabase-project"
STACK_COMPOSE_OVERRIDES="logs:nginx"
STACK_ENABLE_S3_PROTOCOL="true"
STACK_REMOVE_SUPERUSER="true"
STACK_ENABLE_CUSTOM_EMAIL="true"

# Security & Hardening profile
SERVER_PROFILE="standalone"
SSH_PUBLIC_KEY="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5... user@workstation"

# 24/7 Monitoring Suite & Telegram Watchdog
MONITORING_ENGINE="victoriametrics"
VICTORIAMETRICS_RETENTION="1m"
VICTORIA_METRICS_URL="http://127.0.0.1:8428"
TELEGRAM_BOT_TOKEN="123456789:ABCdefGHIjklMNOpqrsTUVwxyz"
TELEGRAM_OWNER_ID="123456789"
ALERT_CPU_THRESHOLD="90.0"
ALERT_RAM_THRESHOLD="90.0"
ALERT_DISK_THRESHOLD="85.0"
TELEGRAM_BOT_RUNNER="dev"

# Global SMTP Relay Configuration
SMTP_HOST="<SMTP_HOST>"
SMTP_PORT="587"
SMTP_USER="<SMTP_USER>"
SMTP_PASS="your_smtp_password"
SMTP_ADMIN_EMAIL="<SMTP_ADMIN_EMAIL>"
SMTP_SENDER_NAME="Supabase Stack"

# ------------------------------------------------------------------------------
# Centralized Jump Host / Bastion Gateway Configuration (Optional)
# ------------------------------------------------------------------------------
# Single centralized template shared across dev, stage, and prod environments.
# Activated via CLI flag '--jump' (or '--use-jump'), or by setting USE_JUMP_HOST="true".
# When disabled (or with '--no-jump'), direct connections are used.
USE_JUMP_HOST="false"
JUMP_HOST="<JUMP_HOST_IP>"
JUMP_PORT="22"
JUMP_USER="bastion"
JUMP_AUTH_METHOD="key"              # "key" | "password" | "both"
JUMP_SSH_KEY="~/.ssh/id_ed25519"
JUMP_PASS=""

# ------------------------------------------------------------------------------
# Target Environment Profiles
# ------------------------------------------------------------------------------
# Dev (Local Machine / VMware)
DEV_HOST="<DEV_HOST_IP>"
DEV_SSH_DEFAULT_PORT="22"
DEV_SSH_CUSTOM_PORT="22222"
DEV_DEPLOYED="false"
DEV_USER="developer"
DEV_AUTH_METHOD="password"          # "password" | "key" | "both"
DEV_PASS="<DEV_PASSWORD>"
DEV_DOMAIN="<DEV_DOMAIN>"
DEV_SSL_MODE="self-signed"
DEV_CERTBOT_EMAIL="admin@<DEV_DOMAIN>"
DEV_SUDO_PASS="<DEV_PASSWORD>"

# Stage (Cloud Staging VPS)
STAGE_HOST="<STAGE_HOST_IP>"
STAGE_SSH_DEFAULT_PORT="22"
STAGE_SSH_CUSTOM_PORT="22222"
STAGE_DEPLOYED="false"
STAGE_USER="root"
STAGE_AUTH_METHOD="password"
STAGE_PASS="<STAGE_PASSWORD>"
STAGE_DOMAIN="<STAGE_DOMAIN>"
STAGE_SSL_MODE="letsencrypt"
STAGE_CERTBOT_EMAIL="admin@<STAGE_DOMAIN>"
STAGE_SUDO_PASS=""

# Prod (Production Cloud VPS)
PROD_HOST="<PROD_HOST_IP>"
PROD_SSH_DEFAULT_PORT="22"
PROD_SSH_CUSTOM_PORT="22222"
PROD_DEPLOYED="false"
PROD_USER="deployer"
PROD_AUTH_METHOD="key"
PROD_PASS=""
PROD_SSH_KEY="~/.ssh/id_ed25519"
PROD_DOMAIN="<PROD_DOMAIN>"
PROD_SSL_MODE="letsencrypt"
PROD_CERTBOT_EMAIL="admin@<PROD_DOMAIN>"
PROD_SUDO_PASS=""
```

---

## Centralized Jump Host / Bastion Proxying

When target environments reside in private subnets, behind corporate firewalls, or in environments where direct outbound TCP egress is restricted, deployment and management traffic can be proxied through a centralized Jump Host (SSH Bastion).

### Centralized Template
Rather than duplicating bastion IP, port, and credentials across every environment section, all Jump Host parameters are defined once under Section 6 of `config/supabase-stack.conf`:
- `USE_JUMP_HOST`: Sets the default routing behavior (`true` for jump host, `false` for direct).
- `JUMP_HOST`: Bastion IP or FQDN.
- `JUMP_PORT`: Bastion SSH port (default: `22`).
- `JUMP_USER`: Bastion SSH username.
- `JUMP_AUTH_METHOD`: Authentication method (`key`, `password`, or `both`).
- `JUMP_SSH_KEY`: Path to private SSH key for bastion access.
- `JUMP_PASS`: Password for bastion access (handled via headless `SSH_ASKPASS`).

### Dynamic CLI Flag Activation
Jump host routing can be explicitly enabled or disabled for any command on any environment (`dev`, `stage`, `prod`):

```bash
# Explicitly enable Jump Host routing for a specific command
./bin/supabase-stack -e stage --jump check-connection
./bin/supabase-stack -e prod --jump setup
./bin/supabase-stack -e stage -j verify

# Explicitly bypass Jump Host routing and connect directly
./bin/supabase-stack -e stage --no-jump check-connection
./bin/supabase-stack -e prod --direct setup
```

---

## Automated SSH Host Key & Known Hosts Remediation

### The Problem
When a virtual machine or VPS is reinstalled, destroyed and recreated, or reset to a fresh OS image, the OpenSSH server generates a brand new cryptographic host keypair (`/etc/ssh/ssh_host_*_key`).

Even if the IP address or domain name remains identical, the client workstation's `~/.ssh/known_hosts` file still holds the fingerprint of the previous installation. Consequently, any subsequent connection attempt fails immediately with OpenSSH's security warning:
```text
@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
@    WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!     @
@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
IT IS POSSIBLE THAT SOMEONE IS DOING SOMETHING NASTY!
Host key verification failed.
```

### Why Manual Blanket Deletion is Harmful
A common workaround is manually deleting the entire known hosts file (`rm ~/.ssh/known_hosts`). **This is dangerous and strongly discouraged**:
- It wipes verified fingerprints for all other servers, workstations, and production machines.
- It destroys trusted host keys for third-party git hosts (GitHub, GitLab, Bitbucket), exposing future connections to genuine man-in-the-middle risks.

### The Automated, Safe Solution (`lib/known_hosts.sh`)
Supabase Stack automates host key remediation safely, non-destructively, and transparently:
1. **Targeted Entry Removal**: Uses `ssh-keygen -R <host>` and `ssh-keygen -R [<host>]:<port>` to prune *only* the specific entries matching the reinstalled server and its port. All other known hosts remain untouched.
2. **Millisecond-Precision Backup**: Before modifying `known_hosts`, an automated timestamped backup is generated (e.g. `known_hosts.bak.YYYYMMDD_HHMMSS_mmm`).
3. **Accept-New Policy**: Connections use `-o StrictHostKeyChecking=accept-new` to automatically record newly encountered legitimate host keys without requiring interactive stdin prompts.
4. **Automatic Connection Error Interception**: If an SSH or SCP command fails due to a host key mismatch, the runner intercepts the error in real-time, extracts the conflicting host specification, purges the stale entry, fetches the new public key via non-blocking `ssh-keyscan`, and automatically retries the operation synchronously.
5. **Jump Host Support**: Remediation handles both target servers and the centralized Jump Host bastion.

### Dedicated CLI Commands
You can also inspect and remediate host keys explicitly:

```bash
# Safely remove existing known_hosts entry for the target host without affecting other hosts
./bin/supabase-stack -e dev clean-known-hosts
./bin/supabase-stack -e stage clean-known-hosts
./bin/supabase-stack -e prod clean-known-hosts

# Safely refresh host keys via targeted removal and fresh keyscan
./bin/supabase-stack -e dev refresh-known-hosts
./bin/supabase-stack -e stage refresh-known-hosts
./bin/supabase-stack -e prod refresh-known-hosts

# Clean known_hosts automatically before running setup
./bin/supabase-stack -e stage setup --clean-known-hosts
```

---

## CLI Command & Upstream Flags Reference

### Global CLI Options
All commands support the following global options:

| Flag | Short | Description |
|:---|:---|:---|
| `--env <dev\|stage\|prod>` | `-e` | Target environment profile (default: `dev`) |
| `--config <file>` | `-c` | Path to custom configuration file (default: `config/supabase-stack.conf`) |
| `--jump` / `--use-jump` | `-j` | Force connection routing through centralized Jump Host bastion |
| `--no-jump` / `--direct` | | Bypass Jump Host and connect directly to target IP |
| `--clean-known-hosts` | | Safely prune stale `known_hosts` entry before executing command |
| `--studio-credentials` | `-s` | Display Studio URL, HTTP Basic Auth credentials, and access guide |
| `--help` | `-h` | Display usage instructions and available subcommands |
| `--version` | `-v` | Display orchestrator version |

### Deployment & Lifecycle
| Command | Description | Supported Flags |
|:---|:---|:---|
| `setup` | Prepares target, syncs files, sets `.env`, and starts stack | `--skip-deps`, `--with-aws`, `-p\|--project-dir <dir>`, `-y\|--yes`, `--jump`, `--no-jump`, `--clean-known-hosts`, `--force-renewal`, `--update-images`, `--skip-image-cache` |
| `start` / `up` | Starts all services (`docker compose up -d --wait`) | None |
| `stop` / `down` | Stops the stack (`docker compose down`) | None |
| `restart` | Restarts the stack or specific services | `[services...]`, `--except <svc>...` |
| `recreate` | Force-recreates services | `[services...]`, `--except <svc>...` |
| `status` / `ps` | Displays running containers and ports | None |
| `logs` | Follows service logs | `[service]` |
| `pull` | Pulls all container images | None |
| `update` | Updates deployment in-place using upstream `update.sh` | `--dry-run`, `--to <tag>`, `--from <ref>`, `-y\|--yes` |
| `reset` | Wipes data and containers via upstream `reset.sh` | `-y` |

### Security Hardening, Monitoring & Known Hosts
| Command | Description | Supported Flags |
|:---|:---|:---|
| `harden` | Migrates SSH to port 22222, applies 3-port firewall, sets `DOCKER-USER` isolation | None |
| `setup-monitoring` | Deploys VictoriaMetrics TSDB & Supabase container metrics exporter | None |
| `setup-tg-bot` | Deploys autonomous multi-host Telegram watchdog alert bot | None |
| `clean-known-hosts` | Safely removes target host from client `~/.ssh/known_hosts` | None |
| `refresh-known-hosts` | Prunes target host and fetches fresh host keys via `ssh-keyscan` | None |
| `check-urls` | Verifies external upstream download links and mirror availability | None |

### Cryptographic Keys & Upstream Utilities
| Command | Description | Supported Flags |
|:---|:---|:---|
| `generate-keys` | Generates secrets and legacy symmetric keys | `--update-env`, `--unmask` |
| `add-new-auth-keys` | Generates EC P-256 keypair and opaque API keys | `--update-env`, `--unmask` |
| `rotate-new-api-keys` | Rotates opaque API keys (`sb_publishable_`, `sb_secret_`) | `--update-env`, `--unmask` |
| `upgrade-pg17` | Upgrades PostgreSQL from 15 to 17 in-place | `--yes` |
| `db-passwd` | Changes PostgreSQL database passwords | Interactive / `.env` driven |
| `reassign-owner` | Reassigns `public` schema ownership to `postgres` role | None |

### Studio & Access Helpers
| Command | Description | Supported Flags |
|:---|:---|:---|
| `-s, --studio-credentials` | Displays Studio URL, username, and password | Global flag |
| `studio-credentials` | Displays Studio credentials and access instructions | Subcommand |
| `hosts` | Displays domain resolution mapping | `--windows` / `-w`, `--apply` |
| `export-dev-ca` | Exports Dev Root CA for Windows 11 certificate store | `[target_file]` |
| `verify` | Runs end-to-end integration health checks | None |
| `check-connection` | Validates SSH reachability and authentication | None |

### Local Caching & Performance Optimization
| Command | Description | Supported Flags |
|:---|:---|:---|
| `backup-certs` | Backs up remote SSL certificates to local cache | `[env]` |
| `restore-certs` | Restores cached SSL certificates to target volume | `[env]` |
| `cert-status` | Displays SSL certificate cache status and expiration | `[env]` |
| `cache-images` | Saves target container images to local image cache | `[--force]` |
| `load-images` | Loads locally cached container images to target host | None |
| `update-images` | Pulls latest images from registry and refreshes local cache | None |
| `image-status` | Displays container image cache details & manifest | None |

---

## Zero Terminal Secret Exposure (Masking)

During stack deployment (`setup`) and key generation (`generate-keys`, `add-new-auth-keys`, `rotate-new-api-keys`), all secrets written to the console are automatically intercepted and masked:

```text
===> Configuring target environment variables (.env)
Generating secrets and cryptographic keys (console output masked)...

JWT_SECRET=**************** [MASKED]
ANON_KEY=**************** [MASKED]
SERVICE_ROLE_KEY=**************** [MASKED]
SECRET_KEY_BASE=**************** [MASKED]
REALTIME_DB_ENC_KEY=**************** [MASKED]
VAULT_ENC_KEY=**************** [MASKED]
PG_META_CRYPTO_KEY=**************** [MASKED]
LOGFLARE_PUBLIC_ACCESS_TOKEN=**************** [MASKED]
LOGFLARE_PRIVATE_ACCESS_TOKEN=**************** [MASKED]
S3_PROTOCOL_ACCESS_KEY_ID=**************** [MASKED]
S3_PROTOCOL_ACCESS_KEY_SECRET=**************** [MASKED]
MINIO_ROOT_PASSWORD=**************** [MASKED]
POSTGRES_PASSWORD=**************** [MASKED]
DASHBOARD_PASSWORD=**************** [MASKED]

SUPABASE_PUBLISHABLE_KEY=**************** [MASKED]
SUPABASE_SECRET_KEY=**************** [MASKED]
JWT_KEYS=**************** [MASKED]
JWT_JWKS=**************** [MASKED]
```

The actual generated secrets are securely written to the remote `.env` file via upstream `sed` routines without modifying upstream vendor scripts. To inspect raw keys when explicitly authorized, use `--unmask`:
```bash
./supabase-stack.sh -e dev generate-keys --unmask
```

---

## Supabase Studio Access from Windows 11

### 1. Configure Host Resolution
Configure the Windows 11 `hosts` file (`C:\Windows\System32\drivers\etc\hosts`) using the dedicated PowerShell script `scripts/Manage-HostsFile.ps1` which automatically creates timestamped backups prior to any modifications and flushes the DNS client cache.

Run PowerShell as **Administrator**:

**Add / Update domain mapping (with automated pre-modification backup):**
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Add -IpAddress <DEV_HOST_IP> -HostNames <DEV_DOMAIN>, <DEV_LOCALHOST>
```

**Cancel / Remove domain mapping (with pre-modification backup):**
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Remove -HostNames <DEV_DOMAIN>, <DEV_LOCALHOST>
```

**Restore hosts file from latest backup:**
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Restore
```

*Quick One-Line Fallback:*
```powershell
Add-Content -Path "$env:SystemRoot\System32\drivers\etc\hosts" -Value "`n<DEV_HOST_IP> <DEV_DOMAIN> <DEV_LOCALHOST>"
```

Verify connection:
```powershell
Test-NetConnection -ComputerName <DEV_DOMAIN> -Port 443
```

### 2. Install Dev Root CA (Optional - Eliminates Browser Warnings)
Export the Dev Root CA from the dev machine:
```bash
./supabase-stack.sh -e dev export-dev-ca
```

Install into the Windows 11 Trusted Root Certification Authorities store (PowerShell as Administrator):
```powershell
Import-Certificate -FilePath ".\config\dev-root-ca.crt" -CertStoreLocation Cert:\LocalMachine\Root
```

### 3. Open Studio in Browser
Navigate to:
```text
https://<DEV_DOMAIN>/
```
*(Or navigate to `https://<DEV_HOST_IP>/` directly)*

When prompted by the HTTP Basic Auth dialog, enter the credentials retrieved in the next section.

---

## Studio Credentials Retrieval

Retrieve the target environment's Studio URL, login, and password using the global flag:
```bash
./supabase-stack.sh -e dev --studio-credentials
```
Or via the command:
```bash
./supabase-stack.sh -e dev studio-credentials
```

Output:
```text
================================================================================
                    Supabase Studio Access & Credentials
================================================================================
Environment:    dev
Target Host:    <DEV_HOST_IP> (Port: 443 / HTTPS)
Studio URL:     https://<DEV_DOMAIN>/
Direct IP URL:  https://<DEV_HOST_IP>/ (Subject to SAN certificate)
Username:       supabase
Password:       <GENERATED_STUDIO_PASSWORD>
================================================================================
```

For the stage VPS:
```bash
./bin/supabase-stack -e stage --studio-credentials
```

For the prod VPS:
```bash
./bin/supabase-stack -e prod --studio-credentials
```

---

## Step-by-Step Manual Server Preparation & Deployment Guide

This section provides complete, reproducible, manual instructions to prepare the operating system, harden security perimeters, configure SSL/TLS certificates, populate environment variables, and launch the Supabase Stack manually on **any** target machine (`dev`, `stage`, or `prod`) without relying on automated runner scripts.

All three environments receive equal priority and follow the exact same architectural standards.

---

### Phase 1: Operating System & Container Runtime Setup

Applicable to **Dev**, **Stage**, and **Prod** servers.

#### 1. Update Packages & Install Base Utilities
**For Debian / Ubuntu systems:**
```bash
sudo apt-get update -y && sudo apt-get upgrade -y
sudo apt-get install -y curl wget git openssl jq tar iptables ufw coreutils
```

**For RHEL / CentOS / Rocky Linux / Fedora systems:**
```bash
sudo dnf update -y
sudo dnf install -y curl wget git openssl jq tar iptables ufw coreutils
```

#### 2. Install Docker Engine & Docker Compose Plugin
```bash
# Remove outdated packages
sudo apt-get remove -y docker docker-engine docker.io containerd runc 2>/dev/null || true

# Install official Docker repository and packages
curl -fsSL https://get.docker.com | sudo sh

# Enable and start Docker daemon
sudo systemctl enable --now docker

# Add your user to the docker group (avoids needing sudo for docker commands)
sudo usermod -aG docker "$USER"
newgrp docker
```

---

### Phase 2: Security & Perimeter Hardening (Standalone 3-Port Firewall)

Enforces the standalone perimeter policy across **Dev**, **Stage**, and **Prod**:

#### 1. Create Dedicated Automation User
```bash
# Dev: developer | Stage: stage-user | Prod: deployer
TARGET_USER="deployer"

sudo useradd -m -s /bin/bash "$TARGET_USER"
sudo usermod -aG docker,sudo "$TARGET_USER" 2>/dev/null || sudo usermod -aG docker,wheel "$TARGET_USER"

# Install authorized public SSH key
sudo mkdir -p "/home/$TARGET_USER/.ssh"
echo "ssh-ed25519 AAAAC3NzaC... your_workstation_key" | sudo tee -a "/home/$TARGET_USER/.ssh/authorized_keys"
sudo chmod 700 "/home/$TARGET_USER/.ssh"
sudo chmod 600 "/home/$TARGET_USER/.ssh/authorized_keys"
sudo chown -R "$TARGET_USER:$TARGET_USER" "/home/$TARGET_USER/.ssh"
```

#### 2. Migrate SSH Daemon to Hardened Port 22222
```bash
# Create drop-in configuration for SSH daemon
sudo mkdir -p /etc/ssh/sshd_config.d
sudo tee /etc/ssh/sshd_config.d/99-hardened.conf << 'EOF'
Port 22222
PermitRootLogin prohibit-password
PasswordAuthentication no
PubkeyAuthentication yes
MaxAuthTries 5
ClientAliveInterval 300
ClientAliveCountMax 2
EOF

# Validate syntax and restart SSH daemon
sudo sshd -t && sudo systemctl restart ssh || sudo systemctl restart sshd
```

#### 3. Configure Standalone 3-Port Firewall Perimeter
Only three network ports are permitted publicly: SSH (`22222`), HTTP (`80`), and HTTPS (`443`). All others are rejected.

```bash
# Allow essential ports
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow 22222/tcp comment 'Hardened SSH'
sudo ufw allow 80/tcp comment 'HTTP (ACME challenge & HTTPS redirect)'
sudo ufw allow 443/tcp comment 'HTTPS (Nginx Edge Proxy)'

# Enable firewall
sudo ufw --force enable
```

#### 4. Critical `DOCKER-USER` Isolation Chain
> [!IMPORTANT]
> By default, Docker manipulates `iptables` rules directly, routing incoming traffic to exposed container ports (such as PostgreSQL `5432`, Kong `8000`, Studio `3000`) before UFW or OS firewall rules can inspect them. The `DOCKER-USER` chain must be configured to enforce perimeter isolation:

```bash
# Ensure DOCKER-USER chain filters incoming external packets
sudo iptables -I DOCKER-USER -i lo -j ACCEPT
sudo iptables -A DOCKER-USER -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
# Drop direct external connections to internal Docker containers
sudo iptables -A DOCKER-USER -j RETURN
```

---

### Phase 3: Directory Structure & Vendor Sources Setup

```bash
# Create project root directory
sudo mkdir -p /opt/supabase-project
sudo chown -R "$USER:$USER" /opt/supabase-project
cd /opt/supabase-project

# Copy or clone supabase-stack assets into /opt/supabase-project
# NOTE: Upstream files in supabase-master/docker/* are strictly read-only!
mkdir -p overlays volumes/db/data volumes/storage volumes/nginx/ssl cache/certs cache/images
```

---

### Phase 4: SSL/TLS Certificate Generation (Dev, Stage, Prod)

#### Option A: Dev Environment (Local Machine / VMware) - Self-Signed OpenSSL SAN
```bash
TARGET_IP="<DEV_HOST_IP>"
TARGET_DOMAIN="<DEV_DOMAIN>"

# 1. Generate Dev Root CA
openssl genrsa -out dev-root-ca.key 4096
openssl req -x509 -new -nodes -key dev-root-ca.key -sha256 -days 3650 \
  -subj "/C=US/ST=DevState/L=DevCity/O=SupabaseDev/CN=Supabase Dev Root CA" \
  -out dev-root-ca.crt

# 2. Generate Server Key & CSR with Subject Alternative Names (SAN)
openssl genrsa -out server.key 2048
cat > san.cnf << EOF
[req]
distinguished_name = req_distinguished_name
req_extensions = v3_req
prompt = no
[req_distinguished_name]
CN = ${TARGET_DOMAIN}
[v3_req]
keyUsage = keyEncipherment, dataEncipherment
extendedKeyUsage = serverAuth
subjectAltName = @alt_names
[alt_names]
DNS.1 = ${TARGET_DOMAIN}
DNS.2 = dev.localhost
DNS.3 = localhost
IP.1 = ${TARGET_IP}
IP.2 = 127.0.0.1
EOF

openssl req -new -key server.key -out server.csr -config san.cnf
openssl x509 -req -in server.csr -CA dev-root-ca.crt -CAkey dev-root-ca.key \
  -CAcreateserial -out server.crt -days 825 -sha256 -extfile san.cnf -extensions v3_req

# Move certificates to Nginx volume
mv server.crt volumes/nginx/ssl/
mv server.key volumes/nginx/ssl/
```

#### Option B: Stage & Prod Environments - Automated Let's Encrypt
```bash
TARGET_DOMAIN="<STAGE_DOMAIN_OR_PROD_DOMAIN>"
ADMIN_EMAIL="admin@<STAGE_DOMAIN_OR_PROD_DOMAIN>"

# 1. Generate Diffie-Hellman parameters (improves forward secrecy)
openssl dhparam -out volumes/nginx/ssl/dhparam.pem 2048

# 2. Let's Encrypt certificates are acquired automatically by the Nginx-Certbot container
# upon launching the stack, using HTTP-01 challenge on port 80.
```

---

### Phase 5: Environment Variables & Secret Configuration (`.env`)

Generate cryptographically strong secrets and configure `/opt/supabase-project/docker/.env`:

```bash
cd /opt/supabase-project/docker
cp .env.example .env

# Generate secure cryptographic random strings
POSTGRES_PASS=$(openssl rand -base64 32 | tr -dc 'a-zA-Z0-9' | head -c 32)
JWT_SECRET=$(openssl rand -base64 32 | tr -dc 'a-zA-Z0-9' | head -c 40)
DASHBOARD_PASS=$(openssl rand -base64 24 | tr -dc 'a-zA-Z0-9' | head -c 24)
VAULT_KEY=$(openssl rand -hex 16)
PG_META_KEY=$(openssl rand -hex 16)
SECRET_BASE=$(openssl rand -base64 32 | tr -dc 'a-zA-Z0-9' | head -c 64)

# Set passwords and secrets in .env
sed -i "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=${POSTGRES_PASS}|" .env
sed -i "s|^JWT_SECRET=.*|JWT_SECRET=${JWT_SECRET}|" .env
sed -i "s|^DASHBOARD_PASSWORD=.*|DASHBOARD_PASSWORD=${DASHBOARD_PASS}|" .env
sed -i "s|^VAULT_ENC_KEY=.*|VAULT_ENC_KEY=${VAULT_KEY}|" .env
sed -i "s|^PG_META_CRYPTO_KEY=.*|PG_META_CRYPTO_KEY=${PG_META_KEY}|" .env
sed -i "s|^SECRET_KEY_BASE=.*|SECRET_KEY_BASE=${SECRET_BASE}|" .env

# Configure Non-Superuser Studio & Meta settings
sed -i "s|^POSTGRES_USER_READ_WRITE=.*|POSTGRES_USER_READ_WRITE=postgres|" .env
sed -i "s|^PG_META_DB_USER=.*|PG_META_DB_USER=postgres|" .env

# Configure Public Domain & URLs
DOMAIN="<TARGET_DOMAIN>"
sed -i "s|^API_EXTERNAL_URL=.*|API_EXTERNAL_URL=https://${DOMAIN}:443|" .env
sed -i "s|^SUPABASE_PUBLIC_URL=.*|SUPABASE_PUBLIC_URL=https://${DOMAIN}|" .env
sed -i "s|^SITE_URL=.*|SITE_URL=https://${DOMAIN}|" .env

# Configure SMTP Relay
sed -i "s|^SMTP_ADMIN_EMAIL=.*|SMTP_ADMIN_EMAIL=admin@${DOMAIN}|" .env
sed -i "s|^SMTP_HOST=.*|SMTP_HOST=<SMTP_HOST>|" .env
sed -i "s|^SMTP_PORT=.*|SMTP_PORT=587|" .env
sed -i "s|^SMTP_USER=.*|SMTP_USER=<SMTP_USER>|" .env
sed -i "s|^SMTP_PASS=.*|SMTP_PASS=<SMTP_PASS>|" .env
```

---

### Phase 6: Stack Startup & Container Orchestration

Launch the full Supabase Stack with custom Compose overlays:

```bash
cd /opt/supabase-project/docker

# Run Docker Compose with overlay
docker compose \
  -f docker-compose.yml \
  -f ../overlays/docker-compose.custom.yml \
  up -d --wait

# Verify container health
docker compose ps
```

---

### Phase 7: Database Schema Ownership Reassignment

Enforce the **Non-Superuser Model** by migrating schema ownership in PostgreSQL:

```bash
# Execute object reassignment SQL inside the PostgreSQL container
docker compose exec -T db psql -U supabase_admin -d postgres << 'EOF'
-- Reassign public schema ownership to 'postgres'
ALTER SCHEMA public OWNER TO postgres;

-- Reassign all tables in public schema
DO $$
DECLARE
    r RECORD;
BEGIN
    FOR r IN (SELECT tablename FROM pg_tables WHERE schemaname = 'public') LOOP
        EXECUTE 'ALTER TABLE public.' || quote_ident(r.tablename) || ' OWNER TO postgres';
    END LOOP;
END $$;

-- Reassign all views, routines, and sequences
DO $$
DECLARE
    r RECORD;
BEGIN
    FOR r IN (SELECT sequence_name FROM information_schema.sequences WHERE sequence_schema = 'public') LOOP
        EXECUTE 'ALTER SEQUENCE public.' || quote_ident(r.sequence_name) || ' OWNER TO postgres';
    END LOOP;
END $$;
EOF

# Verify that supabase_admin owns 0 objects in public schema
docker compose exec -T db psql -U supabase_admin -d postgres -t -c \
  "SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public' AND table_owner = 'supabase_admin';"
# Expected output: 0
```

---

### Phase 8: Monitoring & Watchdog Daemons Setup

```bash
# Deploy VictoriaMetrics monitoring container
docker run -d \
  --name victoriametrics \
  --restart unless-stopped \
  -p 127.0.0.1:8428:8428 \
  -v /opt/supabase-project/volumes/victoriametrics:/victoria-metrics-data \
  victoriametrics/victoria-metrics:v1.96.0 \
  -retentionPeriod=1m

# Start autonomous watchdog service
sudo cp services/supabase-watchdog.py /opt/supabase-project/services/
sudo tee /etc/systemd/system/supabase-watchdog.service << 'EOF'
[Unit]
Description=Supabase Stack Resource & Container Watchdog
After=docker.service

[Service]
Type=simple
ExecStart=/usr/bin/python3 /opt/supabase-project/services/supabase-watchdog.py
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now supabase-watchdog
```

---

## Automated CLI Deployment & Verification (Dev, Stage, Prod)

The orchestrator `bin/supabase-stack` automates all phases above with a single unified command per environment.

### 1. Pre-Flight Verification
Verify external mirrors and upstream asset URLs before starting:
```bash
./bin/supabase-stack check-urls
```

### 2. Development Environment (`dev`)
```bash
# Validate connectivity
./bin/supabase-stack -e dev check-connection

# Deploy stack (bootstrap, generate keys, apply overlays, start services)
./bin/supabase-stack -e dev setup

# Run end-to-end integration health checks
./bin/supabase-stack -e dev verify

# Retrieve Studio credentials & access URL
./bin/supabase-stack -e dev --studio-credentials

# Export Dev Root CA for Windows 11 browser trust
./bin/supabase-stack -e dev export-dev-ca
```

### 3. Staging Environment (`stage`)
```bash
# Validate connectivity (with optional Jump Host)
./bin/supabase-stack -e stage check-connection --jump

# Apply standalone security hardening (SSH migration to port 22222, 3-port firewall)
./bin/supabase-stack -e stage harden --jump

# Deploy stack (with Jump Host routing & automated Let's Encrypt)
./bin/supabase-stack -e stage setup --jump

# Run end-to-end integration health checks
./bin/supabase-stack -e stage verify --jump

# Retrieve Studio credentials
./bin/supabase-stack -e stage --studio-credentials
```

### 4. Production Environment (`prod`)
```bash
# Validate connectivity (with optional Jump Host)
./bin/supabase-stack -e prod check-connection --jump

# Apply standalone security hardening (port 22222, 3-port firewall, DOCKER-USER isolation)
./bin/supabase-stack -e prod harden --jump

# Deploy production stack (with Let's Encrypt SSL, non-superuser Studio, SMTP relay)
./bin/supabase-stack -e prod setup --jump

# Run end-to-end integration health checks
./bin/supabase-stack -e prod verify --jump

# Retrieve Studio credentials
./bin/supabase-stack -e prod --studio-credentials

# Backup Let's Encrypt certificates locally
./bin/supabase-stack -e prod backup-certs
```

---

## Security & Non-Superuser Model

In accordance with official Supabase security standards:
1. Supabase Studio and Postgres-Meta connect using the standard `postgres` user role instead of `supabase_admin`:
   - `POSTGRES_USER_READ_WRITE=postgres`
   - `PG_META_DB_USER=postgres`
2. All objects in the `public` schema (tables, views, sequences, functions, types) are reassigned from `supabase_admin` to `postgres`.
3. The verification suite confirms that `supabase_admin` owns exactly `0` objects in `public`:
   ```text
   Objects in public schema owned by supabase_admin: 0
   SUCCESS: Non-superuser model verified! Studio operates without superuser privileges.
   ```

---

## Custom Email Templates

Pre-configured responsive HTML templates are served through an internal Nginx endpoint (`http://nginx:8088/email-templates/`) and bound to GoTrue mailer settings:
- **Confirmation**: `confirmation.html`
- **Password Recovery**: `recovery.html`
- **Magic Link**: `magic_link.html`
- **User Invitation**: `invite.html`
- **Email Change**: `email_change.html`

---

## S3 Protocol Endpoint

Supabase Storage provides an AWS S3-compatible protocol gateway at `/storage/v1/s3` with SigV4 authentication.

Example AWS CLI configuration:
```bash
aws configure set aws_access_key_id "<S3_PROTOCOL_ACCESS_KEY_ID>"
aws configure set aws_secret_access_key "<S3_PROTOCOL_ACCESS_KEY_SECRET>"
aws configure set default.region "stub"

aws --endpoint-url https://<DEV_DOMAIN>/storage/v1/s3 s3 ls
```

---

## Verification & Testing

Execute the automated test suite covering CLI parsing, secret masking, configuration loading, SSL generation, and SSH connectivity:
```bash
./tests/run_all.sh
```

---

## Local Caching & Performance Optimization

To protect against external rate limits and accelerate development iteration cycles, `supabase-stack` includes local caching systems for SSL certificates and container images. Both cache directories are strictly excluded from version control (`.gitignore`).

### 1. SSL Certificate Caching (Stage & Prod)
Let's Encrypt enforces a strict limit of 5 duplicate certificates per week per domain. When frequently resetting and redeploying test environments, this limit can block deployments for up to 7 days.

`supabase-stack` automatically captures and caches issued certificates, ACME accounts, renewal metadata, and DH parameters from `supabase_nginx_letsencrypt` into `cache/certs/<env>/`:

- **Automatic Restore**: During `setup`, if a valid cached certificate exists for the target domain, it is restored into the volume before Nginx boots. Nginx reuses the existing certificate, eliminating ACME requests.
- **Automatic Backup**: After successful deployment, newly issued or renewed certificates are automatically synchronized to local cache.
- **Manual Commands**:
  ```bash
  # Check certificate cache status and expiration
  ./supabase-stack.sh -e stage cert-status

  # Explicitly backup certificates from target to local cache
  ./supabase-stack.sh -e stage backup-certs

  # Explicitly restore cached certificates to target host volume
  ./supabase-stack.sh -e stage restore-certs

  # Bypass cache and force fresh certificate issuance
  ./supabase-stack.sh -e stage setup --force-renewal
  ```

### 2. Container Image Caching (Dev)
Downloading the full 14-container stack (~3.5 GB) from public registries on every clean-state test cycle consumes substantial time and bandwidth.

`supabase-stack` streams container images directly over SSH between Docker and the local `cache/images/` directory:

- **Fast Dev Deployment**: When running `setup` on `dev`, images found in `cache/images/` are loaded via direct SSH streaming into the Docker daemon. Transferring over local virtual networks takes seconds rather than minutes.
- **On-Demand Update**: Update images in the cache whenever new versions are needed:
  ```bash
  # Check image cache status and manifest
  ./supabase-stack.sh -e dev image-status

  # Save/export stack images from dev machine to local cache
  ./supabase-stack.sh -e dev cache-images

  # Load cached images onto dev machine
  ./supabase-stack.sh -e dev load-images

  # Pull latest images from registries and update local cache
  ./supabase-stack.sh -e dev update-images

  # Deploy to dev while updating images in cache
  ./supabase-stack.sh -e dev setup --update-images

  # Deploy to dev while skipping local cache
  ./supabase-stack.sh -e dev setup --skip-image-cache
  ```

---

## Translations

- Russian documentation: [README_RU.md](README_RU.md)
