# Supabase Stack - Self-Hosting Deployment Service

A production-grade, modular orchestration and management service for self-hosting Supabase across local development (VMware Ubuntu 26.04), staging (VPS Ubuntu 24.04), and production cloud environments.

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
| **dev** | Local VMware (Ubuntu 26.04) | `dev.supabase.local` | Self-Signed / Local CA (OpenSSL SAN) | Envoy (8000) via Nginx (443) |
| **stage** | Cloud VPS (Ubuntu 24.04) | `stage.winvai.ru` | Let's Encrypt (ACME HTTP-01) | Envoy (8000) via Nginx (443) |
| **prod** | Production Cloud VPS | `prod.winvai.ru` | Let's Encrypt (ACME HTTP-01) | Envoy (8000) via Nginx (443) |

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
│   └── hosts.sh                  # Client /etc/hosts & Windows 11 hosts helper
├── config/
│   ├── supabase-stack.conf.example # Tracked safe template with dummy placeholders
│   ├── supabase-stack.conf       # Active configuration (gitignored)
│   └── dev-root-ca.crt           # Exported Dev Root CA for Windows 11 trust store
├── overlays/
│   └── docker-compose.custom.yml # Compose layer for email templates & dev SSL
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
│   └── run_all.sh                # Test suite master runner
├── supabase-master/              # Official upstream Supabase repository (read-only)
│   └── docker/                   # Upstream compose files and utility scripts
├── supabase-stack.sh             # Convenience symlink to bin/supabase-stack
├── prompt.md                     # Canonical English agent instruction specification
├── prompt_ru.md                  # Russian agent instruction specification
├── .gitignore                    # Version control exclusions protecting secrets
├── .gitattributes                # Consistent LF line endings
├── README.md                     # Canonical English documentation
└── README_RU.md                  # Comprehensive Russian documentation
```

---

## Prerequisites & Supported Systems

### Operating System Support
- **Debian / Ubuntu**: Debian 11+, Ubuntu 22.04 LTS, Ubuntu 24.04 LTS, Ubuntu 26.04.
- **RHEL / Fedora**: RHEL 8+, CentOS Stream 9, Rocky Linux 9, AlmaLinux 9, Fedora 39+.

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

# SMTP Settings (Google SMTP)
SMTP_HOST="smtp.gmail.com"
SMTP_PORT="587"
SMTP_USER="winvairu@gmail.com"
SMTP_PASS="asjvvuudiyydinuz"
SMTP_ADMIN_EMAIL="winvairu@gmail.com"
SMTP_SENDER_NAME="Supabase Stack"

# Dev (Local VMware Machine)
DEV_HOST="192.168.59.141"
DEV_PORT="22"
DEV_USER="local"
DEV_AUTH_METHOD="password"
DEV_PASS="Local.Com,"
DEV_DOMAIN="dev.supabase.local"
DEV_SSL_MODE="self-signed"

# Stage (Cloud VPS via Jump Host)
STAGE_HOST="95.174.95.249"
STAGE_PORT="22"
STAGE_USER="stage-user"
STAGE_AUTH_METHOD="key"
STAGE_SSH_KEY="~/.ssh/id_ed25519"
STAGE_JUMP_HOST="test-2404@192.168.59.134"
STAGE_JUMP_PASS="Test.Com,"
STAGE_DOMAIN="stage.winvai.ru"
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
powershell.exe -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Add -IpAddress 192.168.59.141 -HostNames dev.supabase.local, dev.localhost
```

**Cancel / Remove domain mapping (with pre-modification backup):**
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Remove -HostNames dev.supabase.local, dev.localhost
```

**Restore hosts file from latest backup:**
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Restore
```

*Quick One-Line Fallback:*
```powershell
Add-Content -Path "$env:SystemRoot\System32\drivers\etc\hosts" -Value "`n192.168.59.141 dev.supabase.local dev.localhost"
```

Verify connection:
```powershell
Test-NetConnection -ComputerName dev.supabase.local -Port 443
```

### 2. Install Dev Root CA (Optional - Eliminates Browser Warnings)
Export the Dev Root CA from the dev machine:
```bash
./supabase-stack.sh -e dev export-dev-ca
```

Install into the Windows 11 Trusted Root Certification Authorities store (PowerShell as Administrator):
```powershell
Import-Certificate -FilePath "\\wsl.localhost\Ubuntu-26.04\home\antigravity\.gemini\antigravity\worktrees\supabase-stack\mask_secrets_supabase_flags\config\dev-root-ca.crt" -CertStoreLocation Cert:\LocalMachine\Root
```

### 3. Open Studio in Browser
Navigate to:
```text
https://dev.supabase.local/
```
*(Or navigate to `https://192.168.59.141/` directly)*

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
Target Host:    192.168.59.141 (Port: 443 / HTTPS)
Studio URL:     https://dev.supabase.local/
Direct IP URL:  https://192.168.59.141/ (Subject to SAN certificate)
Username:       supabase
Password:       adbc1f4b227f69f824b87e261d35c061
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

aws --endpoint-url https://dev.supabase.local/storage/v1/s3 s3 ls
```

---

## Verification & Testing

Execute the automated test suite covering CLI parsing, secret masking, configuration loading, SSL generation, and SSH connectivity:
```bash
./tests/run_all.sh
```

---

## Translations

- Russian documentation: [README_RU.md](README_RU.md)
- Agent Prompt (Canonical English): [prompt.md](prompt.md)
- Agent Prompt (Russian): [prompt_ru.md](prompt_ru.md)
