# Implementation Plan: Supabase Stack Self-Hosting Deployment Service

## Goal Description
Build a production-grade, modular deployment and management service for self-hosting Supabase across **Dev** (local virtualized Linux machine), **Stage** (VPS Linux), and **Prod** (cloud VPS).

The service will:
1. Preserve upstream files in `supabase-master/docker/*` completely untouched, wrapping their native scripts (`run.sh`, `setup.sh`, `reset.sh`, `update.sh`, `utils/*`).
2. Provide a single unified configuration file (`config/supabase-stack.conf` with a safe tracked template `config/supabase-stack.conf.example`) for all environments (domains, IPs, SSH credentials, SMTP, feature toggles).
3. Implement all 5 required out-of-the-box capabilities:
   - **Logflare (analytics) + Vector (log pipeline) + Logs Explorer** in Supabase Studio.
   - **HTTPS + Nginx reverse proxy**: Let's Encrypt for stage/prod; cryptographically secure self-signed/local-CA certificate for dev.
   - **Remove superuser access from Studio** (switching Studio/Meta to `postgres` role and reassigning public schema ownership).
   - **Custom responsive HTML email templates** (confirmation, recovery, invite, magic link, email change) served to GoTrue.
   - **S3 protocol endpoint** (`/storage/v1/s3`) with SigV4 keys and AWS S3 CLI compatibility.
4. Enforce Ubuntu Server 24.04 & 26.04 LTS target host compatibility.
5. Provide a modular CLI entrypoint (`bin/supabase-stack`) exposing all upstream commands and flags (`start`, `stop`, `restart`, `recreate`, `status`, `logs`, `inspect`, `printenv`, `pull`, `config`, `compose-config`, `secrets`, `setup`, `update`, `reset`, `verify`, `hosts`).
6. Strictly enforce zero hardcoded operational data, safe explicit timeouts, millisecond-precision backups (`YYYYMMDD_HHMMSS_mmm`), and English-only files except `README_RU.md`.

---

## User Decisions & Confirmed Parameters

> Note: This document is the original architecture plan. Current implementation comprises 27 modular scripts under `lib/` (including `constants.sh`, `known_hosts.sh`, `ssh_auth.sh`, `ssh_transport.sh`, `docker_perimeter.sh`, `port_guard.sh`, `mask.sh`, `mcp.sh`, `mcp_envoy.sh`, `mcp_tunnel.sh`, `deploy_prep.sh`, `cache_certs.sh`, `cache_images.sh`, `preflight.sh`, `studio.sh`, `upstream.sh`, and `cli.sh`).
> All key parameters are centrally loaded from `config/supabase-stack.conf`:
> 1. **Dev Domain**: Configured via `DEV_DOMAIN` in `config/supabase-stack.conf`.
> 2. **Installation Directory**: `/opt/supabase-project` on target systems (official recommended directory structure).
> 3. **Jump Host for VPS Routing**: Configured via centralized `USE_JUMP_HOST`, `JUMP_HOST`, `JUMP_PORT`, `JUMP_USER` (with optional password via scoped env `SSH_ASKPASS`).
> 4. **VMware Dev Host**: Configured via `DEV_HOST`, `DEV_USER`, and `DEV_PASS`.
> 5. **SMTP Credentials**: Configured via `SMTP_*` in `config/supabase-stack.conf`.

---

## Architecture & Component Design

```mermaid
flowchart TD
    subgraph "Control Plane (Local CLI Orchestrator)"
        CLI["bin/supabase-stack"]
        CFG["config/supabase-stack.conf<br/>(Gitignored Real Config)"]
        EX_CFG["config/supabase-stack.conf.example<br/>(Tracked Safe Template)"]
        LIB_COMMON["lib/common.sh<br/>(Logging, Timeouts, Backup ms)"]
        LIB_CONFIG["lib/config.sh<br/>(Profile Parser & Validator)"]
        LIB_SSH["lib/ssh.sh<br/>(Safe SSH/SCP, Jump Host, Askpass)"]
        LIB_DEPLOY["lib/deploy.sh<br/>(Setup & Sync Remote Host)"]
        LIB_DOCKER["lib/docker.sh<br/>(Proxy to upstream run.sh)"]
        LIB_SSL["lib/ssl.sh<br/>(OpenSSL Self-Signed / Certbot)"]
        LIB_TEMPLATES["lib/templates.sh<br/>(Email Templates Provider)"]
        LIB_SUPERUSER["lib/superuser.sh<br/>(Studio Non-Superuser Enforcer)"]
        LIB_VERIFY["lib/verify.sh<br/>(Health Probes & Integration Test)"]
    end

    subgraph "Vendor Upstream (Read-Only)"
        VENDOR["supabase-master/docker/*<br/>(run.sh, setup.sh, update.sh, etc.)"]
    end

    subgraph "Target Environments"
        DEV["Dev Environment (DEV_HOST)<br/>HTTPS + Self-Signed + Nginx + Logs + S3"]
        STAGE["Stage Environment (STAGE_HOST)<br/>HTTPS + Let's Encrypt + Nginx + Logs + S3"]
        PROD["Prod Environment (Cloud VPS)<br/>Identical to Stage"]
    end

    CLI --> LIB_CONFIG
    CLI --> LIB_COMMON
    CLI --> LIB_SSH
    CLI --> LIB_DOCKER
    CLI --> LIB_DEPLOY
    CLI --> LIB_VERIFY
    LIB_CONFIG --> CFG
    LIB_DEPLOY --> VENDOR
    LIB_DEPLOY --> DEV
    LIB_DEPLOY --> STAGE
    LIB_DEPLOY --> PROD
```

---

## Proposed Changes

### Component 1: Unified Configuration & Git Hygiene
- **`config/supabase-stack.conf.example`** [NEW]: Comprehensive, clean configuration template with placeholders and clear documentation for all parameters (target hosts, users, ports, domains, SSL modes, SMTP, secrets, feature flags).
- **`config/supabase-stack.conf`** [NEW]: Active configuration populated with target environment specifications (ignored by Git).
- **`.gitignore`** [NEW / MODIFY]: Ensure `config/*.conf` (except `*.example`), `.env*` (except `*.example`), keys, certs, and backup files are strictly excluded from version control.
- **`.gitattributes`** [NEW]: Normalizes line endings (`eol=lf`).

### Component 2: Modular Control Plane CLI & Libraries
- **`bin/supabase-stack`** [NEW]: Main CLI runner (< 150 lines), parses commands (`init`, `setup`, `deploy`, `run`, `update`, `reset`, `verify`, `hosts`, `status`, `logs`, `secrets`), validates arguments, and dispatches to submodules.
- **`lib/common.sh`** [NEW]: Strict error handling (`set -Eeuo pipefail`), colorized logging, millisecond timestamp backup function (`backup_file`), explicit network timeout enforcement.
- **`lib/config.sh`** [NEW]: Reads unified configuration file, validates required fields for the selected environment (`--env dev|stage|prod`), exports operational variables dynamically.
- **`lib/ssh.sh`** [NEW]: Safe wrapper around `ssh` and `scp`, handling `SSH_ASKPASS` for password-authenticated hosts, `-J` jump host proxies for public VPS access, strict timeouts (`ConnectTimeout=5`).
- **`lib/docker.sh`** [NEW]: Transparent wrapper passing all upstream `run.sh` commands (`start`, `stop`, `restart`, `recreate`, `status`, `logs`, `inspect`, `printenv`, `pull`, `config`, `compose-config`, `secrets`) locally or over SSH.
- **`lib/ssl.sh`** [NEW]: Generates high-strength OpenSSL self-signed certificate authority and SAN certificates for Dev domain; prepares ACME webroot and Let's Encrypt parameters for Stage/Prod.
- **`lib/templates.sh`** [NEW]: Injects custom responsive email templates into the Nginx internal webroot and configures GoTrue `GOTRUE_MAILER_TEMPLATES_*` and `GOTRUE_MAILER_SUBJECTS_*`.
- **`lib/superuser.sh`** [NEW]: Non-interactively executes public schema ownership reassignment to `postgres` user and verifies Studio read/write credentials.
- **`lib/verify.sh`** [NEW]: Automated end-to-end health verification for all stack services (Studio, Envoy API Gateway, PostgREST, GoTrue Auth, Realtime, Storage/S3, Meta, Vector, Logflare).
- **`lib/hosts.sh`** [NEW]: Generates and safely applies `/etc/hosts` mapping for local dev domains with millisecond backup.

### Component 3: Overlays & Custom Service Assets
- **`overlays/docker-compose.custom.yml`** [NEW]: Compose override layered via `COMPOSE_FILE` adding internal static routing for custom email templates and dev SSL mounts without altering upstream compose files.
- **`templates/email/`** [NEW]: Modern, responsive HTML email templates:
  - `confirmation.html`
  - `recovery.html`
  - `magic_link.html`
  - `invite.html`
  - `email_change.html`

### Component 4: Test Suite
- **`tests/test_config.sh`** [NEW]: Validates configuration parsing, environment profile switching, and error reporting for missing variables.
- **`tests/test_ssl.sh`** [NEW]: Tests self-signed SSL certificate generation with SAN extensions.
- **`tests/test_ssh.sh`** [NEW]: Validates non-blocking SSH connectivity to VMware Dev and Stage VPS via jump host with explicit timeouts.
- **`tests/test_cli.sh`** [NEW]: Validates CLI argument parsing and help output.

### Component 5: Bilingual Documentation
- **`README.md`** [NEW]: Comprehensive English documentation: architecture, quickstart, CLI reference, configuration reference, security practices, and troubleshooting.
- **`README_RU.md`** [NEW]: Full Russian translation with clickable table of contents, step-by-step setup guide, and operational instructions.

---

## Verification Plan

### Automated Tests
1. **Config & Syntax Tests**:
   ```bash
   bash tests/test_config.sh
   bash tests/test_cli.sh
   bash tests/test_ssl.sh
   ```
2. **Connectivity & Pre-flight Probes**:
   ```bash
   bash bin/supabase-stack check-connection --env dev
   bash bin/supabase-stack check-connection --env stage
   ```
3. **Deployment & Stack Verification**:
   ```bash
   # Deploy and bootstrap VMware Dev
   bash bin/supabase-stack setup --env dev --yes
   bash bin/supabase-stack run --env dev start
   bash bin/supabase-stack verify --env dev

   # Deploy and bootstrap Stage VPS
   bash bin/supabase-stack setup --env stage --yes
   bash bin/supabase-stack run --env stage start
   bash bin/supabase-stack verify --env stage
   ```

### Manual Verification
- Access Supabase Studio over HTTPS in the browser (`https://<DEV_DOMAIN>` and `https://<STAGE_DOMAIN>`).
- Confirm Studio operates without superuser access (create a test table and verify ownership is `postgres`).
- Verify Logs Explorer displays live ingestion from Vector and Logflare.
- Trigger a test auth signup and inspect the custom HTML email received via Google SMTP.
- Perform S3 protocol bucket operations using AWS CLI (`aws --endpoint-url https://<domain>/storage/v1/s3 s3 ls`).
