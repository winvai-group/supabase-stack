# Supabase Stack - Self-Hosting Deployment Service

A production-grade, modular orchestration and management service for self-hosting Supabase across local development (virtualized or bare-metal Linux), staging (Cloud VPS), and production cloud environments.

---

## Table of Contents
1. [Overview](#overview)
2. [Key Architecture & Features](#key-architecture--features)
3. [Repository Structure](#repository-structure)
4. [Prerequisites & Supported Systems](#prerequisites--supported-systems)
5. [Configuration Guide](#configuration-guide)
6. [CLI Command & Upstream Flags Reference](#cli-command--upstream-flags-reference)
7. [Zero Terminal Secret Exposure (Masking)](#zero-terminal-secret-exposure-masking)
8. [Supabase Studio Access from Windows 11](#supabase-studio-access-from-windows-11)
9. [Studio Credentials Retrieval](#studio-credentials-retrieval)
10. [Environment Lifecycle & Deployment](#environment-lifecycle--deployment)
11. [Security & Non-Superuser Model](#security--non-superuser-model)
12. [Custom Email Templates](#custom-email-templates)
13. [S3 Protocol Endpoint](#s3-protocol-endpoint)
14. [Verification & Testing](#verification--testing)
15. [Translations](#translations)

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
│   ├── walkthrough.md            # Verification walkthrough & test reports
│   ├── prompt.md                 # Canonical English agent instruction specification
│   └── prompt_ru.md              # Russian agent instruction specification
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
├── .gitignore                    # Version control exclusions
└── .gitattributes                # Enforce LF line endings
├── prompt_ru.md                  # Russian agent instruction specification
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

# SMTP Settings (Example)
SMTP_HOST="smtp.example.com"
SMTP_PORT="587"
SMTP_USER="smtp-user@example.com"
SMTP_PASS="your_smtp_password"
SMTP_ADMIN_EMAIL="admin@example.com"
SMTP_SENDER_NAME="Supabase Stack"

# Dev (Local Machine / VMware)
DEV_HOST="<DEV_HOST_IP>"
DEV_PORT="22"
DEV_USER="developer"
DEV_AUTH_METHOD="password"
DEV_PASS="<DEV_PASSWORD>"
DEV_DOMAIN="<DEV_DOMAIN>"
DEV_SSL_MODE="self-signed"

# Stage (Cloud VPS)
STAGE_HOST="<STAGE_HOST_IP>"
STAGE_PORT="22"
STAGE_USER="root"
STAGE_AUTH_METHOD="password"
STAGE_PASS="<STAGE_PASSWORD>"
STAGE_SSH_KEY=""
STAGE_JUMP_HOST=""
STAGE_DOMAIN="stage.example.com"
STAGE_SSL_MODE="letsencrypt"
```

---

## CLI Command & Upstream Flags Reference

All commands accept `-e, --env <dev|stage|prod>` (defaults to `dev`) and `-c, --config <file>`.

### Deployment & Lifecycle
| Command | Description | Supported Flags |
|:---|:---|:---|
| `setup` | Prepares target, syncs files, sets `.env`, and starts stack | `--skip-deps`, `--with-aws`, `-p\|--project-dir <dir>`, `-y\|--yes` |
| `start` / `up` | Starts all services (`docker compose up -d --wait`) | None |
| `stop` / `down` | Stops the stack (`docker compose down`) | None |
| `restart` | Restarts the stack or specific services | `[services...]`, `--except <svc>...` |
| `recreate` | Force-recreates services | `[services...]`, `--except <svc>...` |
| `status` / `ps` | Displays running containers and ports | None |
| `logs` | Follows service logs | `[service]` |
| `pull` | Pulls all container images | None |
| `update` | Updates deployment in-place using upstream `update.sh` | `--dry-run`, `--to <tag>`, `--from <ref>`, `-y\|--yes` |
| `reset` | Wipes data and containers via upstream `reset.sh` | `-y` |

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
powershell.exe -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Add -IpAddress <DEV_HOST_IP> -HostNames <DEV_DOMAIN>, dev.localhost
```

**Cancel / Remove domain mapping (with pre-modification backup):**
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Remove -HostNames <DEV_DOMAIN>, dev.localhost
```

**Restore hosts file from latest backup:**
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Restore
```

*Quick One-Line Fallback:*
```powershell
Add-Content -Path "$env:SystemRoot\System32\drivers\etc\hosts" -Value "`n<DEV_HOST_IP> <DEV_DOMAIN> dev.localhost"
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
./supabase-stack.sh -e stage --studio-credentials
```

---

## Environment Lifecycle & Deployment

### Bootstrapping Dev
```bash
./supabase-stack.sh -e dev setup
```

### Bootstrapping Stage
```bash
./supabase-stack.sh -e stage setup
```

### Verification Probes
Run end-to-end integration probes validating all endpoints over HTTPS:
```bash
./supabase-stack.sh -e dev verify
./supabase-stack.sh -e stage verify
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
- Agent Prompt (Canonical English): [prompt.md](prompt.md)
- Agent Prompt (Russian): [prompt_ru.md](prompt_ru.md)
