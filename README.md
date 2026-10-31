# Supabase Stack - Self-Hosting Deployment Service

A production-grade, modular orchestration and management service for self-hosting Supabase across local development (VMware Ubuntu 26.04), staging (VPS Ubuntu 24.04), and production cloud environments.

---

## Table of Contents
1. [Overview](#overview)
2. [Key Architecture & Features](#key-architecture--features)
3. [Repository Structure](#repository-structure)
4. [Prerequisites & Supported Systems](#prerequisites--supported-systems)
5. [Configuration Guide](#configuration-guide)
6. [CLI Command Reference](#cli-command-reference)
7. [Environment Lifecycle & Deployment](#environment-lifecycle--deployment)
8. [Security & Non-Superuser Model](#security--non-superuser-model)
9. [Custom Email Templates](#custom-email-templates)
10. [S3 Protocol Endpoint](#s3-protocol-endpoint)
11. [Verification & Testing](#verification--testing)
12. [Troubleshooting & FAQ](#troubleshooting--faq)
13. [Translations](#translations)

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

- **Upstream Immutability**: All original files in `supabase-master/docker/*` are preserved untouched. Enhancements are injected dynamically through Docker Compose overlay layers (`COMPOSE_FILE`).
- **Unified Configuration**: A single configuration file (`config/supabase-stack.conf`) configures all environments, domains, SSH connections, jump hosts, and SMTP settings.
- **Full Upstream CLI Compatibility**: Every native flag and subcommand from upstream `run.sh`, `setup.sh`, `update.sh`, and `reset.sh` is accessible via `supabase-stack`.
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
│   └── supabase-stack            # Primary orchestrator CLI entrypoint (< 150 lines)
├── lib/
│   ├── common.sh                 # Shared utilities, logging, millisecond backup, timeouts
│   ├── config.sh                 # Configuration loader and environment profile resolver
│   ├── ssh.sh                    # SSH / SCP wrapper with askpass and jump-host support
│   ├── docker.sh                 # Docker Compose and upstream run.sh dispatcher
│   ├── ssl.sh                    # OpenSSL self-signed and Let's Encrypt certificate manager
│   ├── templates.sh              # Responsive email templates and GoTrue integration
│   ├── superuser.sh              # Studio non-superuser enforcer and DB object reassigner
│   ├── deploy.sh                 # Host bootstrap, synchronization, and stack launcher
│   ├── verify.sh                 # End-to-end integration health probes
│   └── hosts.sh                  # Client /etc/hosts manager for local dev domains
├── config/
│   ├── supabase-stack.conf.example # Tracked safe template with dummy placeholders
│   └── supabase-stack.conf       # Active configuration (gitignored)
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
│   ├── test_cli.sh               # CLI parser and help tests
│   ├── test_config.sh            # Configuration loader and profile switch tests
│   ├── test_ssl.sh               # OpenSSL SAN certificate generation tests
│   ├── test_ssh.sh               # Remote connectivity and jump-host tests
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
2. Populate the required host, domain, and credential fields:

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

## CLI Command Reference

All commands support `--env <dev|stage|prod>` (defaults to `dev`).

| Command | Description |
|:---|:---|
| `./supabase-stack.sh setup` | Bootstraps target host, installs Docker, syncs files, and starts stack |
| `./supabase-stack.sh start` | Starts all services (`docker compose up -d --wait`) |
| `./supabase-stack.sh stop` | Stops the stack (`docker compose down`) |
| `./supabase-stack.sh restart [svc...]` | Restarts the stack (supports `--except <svc>...`) |
| `./supabase-stack.sh recreate [svc...]` | Force-recreates services (supports `--except <svc>...`) |
| `./supabase-stack.sh status` | Displays container status (`docker compose ps`) |
| `./supabase-stack.sh logs [svc]` | Follows live container logs |
| `./supabase-stack.sh pull` | Pulls latest Docker images |
| `./supabase-stack.sh secrets` | Displays database passwords, JWT secrets, and API keys |
| `./supabase-stack.sh verify` | Runs automated health probes across all 10+ stack services |
| `./supabase-stack.sh remove-superuser` | Reassigns public schema objects from `supabase_admin` to `postgres` |
| `./supabase-stack.sh hosts [--apply]` | Shows or applies `/etc/hosts` mapping for local dev domains |
| `./supabase-stack.sh check-connection` | Validates SSH reachability and authentication to target environment |

---

## Security & Non-Superuser Model

In accordance with official Supabase security standards:
1. Supabase Studio and Postgres-Meta connect using the `postgres` user role instead of `supabase_admin`:
   - `POSTGRES_USER_READ_WRITE=postgres`
   - `PG_META_DB_USER=postgres`
2. All objects in the `public` schema (tables, views, sequences, functions, types) are reassigned from `supabase_admin` to `postgres`.
3. The automated test suite verifies that `supabase_admin` owns exactly `0` objects in the `public` schema.

---

## S3 Protocol Endpoint

Supabase Storage provides an S3-compatible protocol endpoint routed through `/storage/v1/s3`.

To use the AWS CLI with your self-hosted instance:
```bash
# Configure AWS CLI profile
aws configure set aws_access_key_id "<S3_PROTOCOL_ACCESS_KEY_ID>"
aws configure set aws_secret_access_key "<S3_PROTOCOL_ACCESS_KEY_SECRET>"
aws configure set default.region "stub"

# List buckets
aws --endpoint-url https://dev.supabase.local/storage/v1/s3 s3 ls
```

Credentials can be viewed at any time using:
```bash
./supabase-stack.sh -e dev secrets
```

---

## Translations

- Russian documentation: [README_RU.md](README_RU.md)
