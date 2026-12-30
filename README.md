# Supabase Stack - Self-Hosting Deployment Service

A production-grade, modular orchestration and management service for self-hosting Supabase across local development (virtualized or bare-metal Linux), staging (Cloud VPS), and production cloud environments.

---

## Table of Contents
1. [Overview](#1-overview)
2. [Key Architecture & Features](#2-key-architecture--features)
3. [Repository Structure](#3-repository-structure)
4. [Prerequisites & Supported Systems](#4-prerequisites--supported-systems)
5. [Configuration Guide](#5-configuration-guide)
6. [Centralized Jump Host / Bastion Proxying](#6-centralized-jump-host--bastion-proxying)
7. [Automated SSH Host Key & Known Hosts Remediation](#7-automated-ssh-host-key--known-hosts-remediation)
8. [CLI Command & Working Flags Reference](#8-cli-command--working-flags-reference)
9. [Zero Terminal Secret Exposure (Masking)](#9-zero-terminal-secret-exposure-masking)
10. [Supabase Studio Access from Windows 11](#10-supabase-studio-access-from-windows-11)
11. [Studio Credentials Retrieval](#11-studio-credentials-retrieval)
12. [Multi-Host Preparation & Standalone Deployment Workflow](#12-multi-host-preparation--standalone-deployment-workflow)
    - [Standalone Deployment Topologies](#standalone-deployment-topologies)
    - [Step 1: Configuration (`config/supabase-stack.conf`)](#step-1-configuration-configsupabase-stackconf)
    - [Step 2: Pre-Flight Mirror & Network Sweep](#step-2-pre-flight-mirror--network-sweep)
    - [Step 3: Connectivity & Known Hosts Clean](#step-3-connectivity--known-hosts-clean)
    - [Step 4: Deploying Supabase Stack & Docker Perimeter (Dev, Stage, Prod)](#step-4-deploying-supabase-stack--docker-perimeter-dev-stage-prod)
    - [Step 5: Perimeter & End-to-End Verification](#step-5-perimeter--end-to-end-verification)
13. [Security & Non-Superuser Model](#13-security--non-superuser-model)
14. [Custom Email Templates](#14-custom-email-templates)
15. [S3 Protocol Endpoint (SigV4)](#15-s3-protocol-endpoint-sigv4)
16. [Local Caching & Performance Optimization](#16-local-caching--performance-optimization)
17. [Translations](#17-translations)

---

## 1. Overview

Supabase Stack is a 100% standalone, autonomous, reproducible self-hosted Supabase deployment engine built on official Supabase Docker components. It preserves strict immutability of upstream vendor files (`supabase-master/docker/*`) while providing a configuration-driven control plane with built-in Docker container perimeter isolation (`DOCKER-USER`) and host-neutral port conflict preflight (`lib/port_guard.sh`).

### Standalone Autonomous Architecture
`supabase-stack` operates cleanly on any standard Linux host (bare or pre-configured) with zero external project dependencies:
- **Autonomous Container Orchestration**: Automates Docker Engine & Compose installation, registry mirror setup, IPv4 prioritization, secret masking, SSL (Local CA / Let's Encrypt), custom email templates, non-superuser Studio, and MCP security modes.
- **Host-Firewall-Neutral `DOCKER-USER` Perimeter**: Protects published container ports (`5432`, `6543`, `8000`) from WAN access without altering host `INPUT`, UFW, firewalld, SSH, or fail2ban rules.
- **Host-Neutral Port Conflict Preflight (`lib/port_guard.sh`)**: Checks `HTTP_PORT` and `HTTPS_PORT` before starting `supabase-nginx`, failing fast with PID diagnostics by default (`PORT_CONFLICT_POLICY="fail"`) or optionally reclaiming ports from host `nginx.service` (`PORT_CONFLICT_POLICY="stop-host-nginx"`).

### Supported Environments
| Environment | Target Infrastructure | Domain Policy | TLS / SSL Certificate | API Gateway |
|:---|:---|:---|:---|:---|
| **dev** | Local Machine / VM | Configured in `supabase-stack.conf` (e.g. `<DEV_DOMAIN>`) | Self-Signed / Local CA (OpenSSL SAN) | Envoy via Nginx (443) |
| **stage** | Cloud Staging VPS | Configured in `supabase-stack.conf` (e.g. `<STAGE_DOMAIN>`) | Let's Encrypt (ACME HTTP-01) | Envoy via Nginx (443) |
| **prod** | Production Cloud VPS | Configured in `supabase-stack.conf` (e.g. `<PROD_DOMAIN>`) | Let's Encrypt (ACME HTTP-01) | Envoy via Nginx (443) |

---

## 2. Key Architecture & Features

- **Upstream Immutability**: All original files in `supabase-master/docker/*` are strictly read-only and preserved untouched. Enhancements are injected dynamically through Docker Compose overlay layers (`COMPOSE_FILE`) and modular wrapper utilities.
- **Zero Terminal Secret Exposure**: Passwords, JWT secrets, database credentials, and API keys generated during deployment and key rotation are automatically intercepted and masked in console output (`**************** [MASKED]`).
- **Complete Working Flags Implementation**: The orchestrator exposes all operational flags from upstream vendor scripts (`run.sh`, `setup.sh`, `update.sh`, `reset.sh`, `utils/*.sh`) along with specialized flags for Docker perimeter isolation, caching, certificate management, Jump Host routing, and Windows 11 host integration.
- **Autonomous Docker Perimeter Isolation (`DOCKER-USER`)**:
  - Docker's `PREROUTING` NAT rules bypass host firewalls (UFW/firewalld) for published container ports (PostgreSQL `5432`, Supavisor `6543`, Kong/Envoy `8000`).
  - `lib/docker_perimeter.sh` autonomously enables `net.ipv4.ip_forward=1`, configures `DOCKER-USER` to permit `ESTABLISHED,RELATED`, `127.0.0.1/32`, RFC1918 private subnets, and `HTTP_PORT`/`HTTPS_PORT` from WAN, and drops all other external container ingress (`-j DROP`) via the host-firewall-neutral systemd unit `supabase-docker-perimeter.service` (`/usr/local/sbin/supabase-docker-perimeter.sh`) — without ever touching host `INPUT`/`OUTPUT`, SSH, fail2ban, UFW, firewalld, or installing `ufw`-conflicting persistent netfilter packages.
- **Hardened File Security, Asymmetric Auth & Toggle Enforcement**:
  - Enforces strict `0600` permissions on `.env`, `.env.bak.*`, and TLS private keys (`privkey.pem`, `local-ca.key`), removes leftover `.old` artifacts, uses Python 3 atomic key-value updates (safe for arbitrary special characters), preserves asymmetric ES256/JWKS & email template variables in `overlays/docker-compose.custom.yml`, and honors `STACK_COMPOSE_OVERRIDES`, `STACK_ENABLE_CUSTOM_EMAIL`, `STACK_ENABLE_S3_PROTOCOL`, and `CERTBOT_EMAIL` validation.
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
- **Secure Model Context Protocol (MCP)**: Official Supabase self-hosting MCP architecture with zero WAN exposure (Envoy RBAC blocked by default), localhost loopback binding, encrypted SSH tunnel orchestration (`bin/supabase-stack mcp-tunnel`), and client configuration generator for AI agent integrations (Antigravity, Cursor, Claude Desktop).
- **Automated Documentation Synchronization & Parity**: Continuous synchronization between codebase enhancements and bilingual documentation (`README.md` and `README_RU.md`) enforced via git pre-commit hooks and automated verification tooling (`.agents/scripts/check-readme-sync.sh`).

---

## 3. Repository Structure

```text
supabase-stack/
├── bin/
│   └── supabase-stack            # Primary orchestrator CLI entrypoint
├── lib/
│   ├── common.sh                 # Shared utilities, logging, millisecond backup, timeouts
│   ├── constants.sh              # Single Source of Truth for ports, timeouts, URLs, and limits
│   ├── config.sh                 # Configuration loader and environment profile resolver
│   ├── cli.sh                    # CLI command-line parser and argument dispatcher
│   ├── known_hosts.sh            # Safe targeted known_hosts entry removal & ssh-keyscan
│   ├── ssh.sh                    # SSH / SCP wrapper facade
│   ├── ssh_auth.sh               # SSH authentication, key handling, and askpass helper
│   ├── ssh_transport.sh          # Remote command execution, transport retry, and file copy
│   ├── docker.sh                 # Docker Compose and upstream run.sh dispatcher
│   ├── docker_perimeter.sh       # Autonomous DOCKER-USER container perimeter isolation
│   ├── ssl.sh                    # OpenSSL self-signed and Let's Encrypt certificate manager
│   ├── templates.sh              # Responsive email templates and GoTrue integration
│   ├── superuser.sh              # Studio non-superuser enforcer and DB object reassigner
│   ├── mask.sh                   # Stream filter masking passwords and secrets on stdout
│   ├── mcp.sh                    # Model Context Protocol (MCP) RBAC, status & client config
│   ├── mcp_envoy.sh              # Shared Envoy MCP route locator, RBAC & status script builders
│   ├── mcp_tunnel.sh             # Secure SSH tunnel lifecycle for Studio MCP access
│   ├── port_guard.sh             # Edge proxy port conflict preflight & policy enforcement
│   ├── upstream.sh               # Upstream Docker script and utility flag dispatcher
│   ├── studio.sh                 # Studio credentials extractor and Windows 11 access helpers
│   ├── deploy.sh                 # Project synchronization, .env rendering, and stack launcher
│   ├── deploy_prep.sh            # Host OS validation, Docker engine & prerequisite setup
│   ├── verify.sh                 # End-to-end integration health & perimeter probes
│   ├── hosts.sh                  # Client /etc/hosts & Windows 11 hosts helper
│   ├── cache_certs.sh            # SSL certificate local cache manager (Stage & Prod)
│   ├── cache_images.sh           # Container image local cache manager (Dev)
│   └── preflight.sh              # Pre-flight upstream mirror and network validation
├── .githooks/                    # Compatibility pre-commit hook entrypoint
│   └── pre-commit                # Delegates to .agents/hooks/git-hooks/pre-commit
├── .github/                      # GitHub governance, templates & Actions CI/CD
│   ├── CODEOWNERS                # Validated owner routing (< 3 MB, @winvai-group)
│   ├── dependabot.yml            # Weekly updates for github-actions & pre-commit
│   ├── PULL_REQUEST_TEMPLATE.md  # Pull request checklist
│   ├── ISSUE_TEMPLATE/           # Structured bug/feature forms & security link
│   └── workflows/
│       ├── ci.yml                # Lint, zizmor, audits, dep-review, tests, split SARIF
│       ├── codeql.yml            # Advanced CodeQL analysis (actions, split SARIF)
│       ├── release.yml           # Signed v* tags, SBOM, attestations, immutable release
│       └── pin-monitor.yml       # Weekly non-Dependabot CLI pin drift monitor
├── governance/                   # Declarative GitHub Free (Public) governance manifests
│   ├── ruleset-develop.json      # Branch ruleset: develop (squash, signed, checks)
│   ├── ruleset-stage.json        # Branch ruleset: stage (merge, signed, checks)
│   ├── ruleset-main.json         # Branch ruleset: main (merge, signed, checks)
│   ├── ruleset-tags.json         # Tag ruleset: refs/tags/v* (signed, immutable)
│   ├── environment-release.json  # Environment: release (wait_timer: 15, tag policy)
│   ├── deployment-policy-tags.json # Deployment branch policy: v* tag
│   ├── actions-selected-allowlist.json # Allowed third-party Actions patterns
│   └── apply-governance.sh       # Idempotent gh api applier (dry-run default)
├── AGENTS.md                     # Antigravity agent operational guidelines & invariants
├── .agents/                      # Antigravity workspace customization catalog
│   ├── AGENTS.md                 # Rules applicable within the customization catalog
│   ├── rules/                    # Modular constraint rules (YAML frontmatter)
│   │   ├── upstream-invariance.md
│   │   ├── zero-hardcoded-config.md
│   │   ├── anti-hang-timeouts.md
│   │   ├── backup-invariant.md
│   │   ├── modular-architecture.md
│   │   ├── secret-masking.md
│   │   ├── network-routing.md
│   │   ├── studio-security.md
│   │   ├── mcp-security.md
│   │   ├── readme-sync-invariant.md
│   │   ├── multi-distro-support.md
│   │   ├── tri-branch-workflow.md
│   │   ├── github-readiness.md
│   │   ├── semver-and-tagging.md
│   │   ├── agents-evolution.md
│   │   └── lifecycle-hooks-safety.md
│   ├── skills/                   # Reusable operational & engineering workflows
│   │   ├── deploy-environment/   # Multi-tier provisioning & deployment
│   │   ├── verify-stack/         # Health probes & end-to-end integration tests
│   │   ├── manage-secrets/       # Secret generation, masking & JWT/API key rotation
│   │   ├── studio-windows-access/# Windows 11 browser integration & hosts management
│   │   ├── secure-mcp/           # Secure Model Context Protocol tunneling & config
│   │   ├── tri-branch-workflow/  # Worktree, check, PR & promotion automation
│   │   ├── release-version/      # SemVer VERSION & CHANGELOG.md bumping
│   │   └── github-readiness-audit/ # Standalone audit & GitHub Free repo bootstrap
│   ├── agents/                   # Custom specialized subagents
│   ├── hooks/                    # Git hook installer and pre-commit / pre-push gates
│   ├── hooks.json                # Enabled PreToolUse & PostToolUse event hooks
│   ├── mcp_config.json           # Workspace Model Context Protocol server definitions
│   ├── scripts/                  # Automated workflow, formatting & audit scripts
│   │   ├── lib/common.sh         # Shared logging and repo helpers
│   │   ├── lib/os_matrix_def.sh  # Ubuntu LTS matrix & SHA-256 code_tree_hash verification
│   │   ├── lib/vmware_ctl.sh     # Safe vmrun.exe lifecycle, clone-* & RAM guards
│   │   ├── run-vmware-matrix.sh  # Sequential VMware E2E runner (1 VM at a time)
│   │   ├── dev-workflow.sh       # Tri-branch orchestrator (worktree, check, PR, release)
│   │   ├── format-code.sh        # shfmt code formatter (--check / --fix)
│   │   ├── audit-magic-numbers.sh# Zero hardcoded IPs/ports audit
│   │   ├── audit-github.sh       # Governance, portable links & standalone audit
│   │   ├── audit-secrets.sh      # Zero secret and operational data audit
│   │   ├── check-readme-sync.sh  # Documentation & bilingual sync checker
│   │   ├── check-tools.sh        # Developer & CI 11-tool verifier (fails closed)
│   │   ├── release-version.sh    # SemVer & CHANGELOG.md release bumper
│   │   ├── worktree-cleanup.sh   # Safe worktree & merged branch pruner
│   │   ├── bootstrap-github.sh   # GitHub repository settings & Free-plan bootstrap
│   │   ├── configure-branch-protection.sh # Strict public-repo branch protection
│   │   ├── post-tool-audit.sh    # PostToolUse verification handler
│   │   └── pre-tool-audit.sh     # PreToolUse safety gate handler
│   └── plugins/                  # Workspace bundled plugins (supabase-stack-ops)
├── cache/                        # Local untracked storage for certs & container images
│   ├── certs/                    # Let's Encrypt archives (stage, prod)
│   └── images/                   # Exported container image archives (*.tar) & manifest
├── config/
│   ├── supabase-stack.conf.example # Tracked safe template with dummy placeholders
│   ├── vmware-lab.conf.example   # Tracked VMware E2E lab template (placeholders only)
│   ├── supabase-stack.conf       # Active configuration (gitignored)
│   ├── vmware-lab.conf           # Local VMware lab config (gitignored, chmod 600)
│   └── dev-root-ca.crt           # Exported Dev Root CA for Windows 11 trust store
├── docs/                         # Technical documentation & project specifications
│   ├── README.md                 # Documentation catalog index
│   ├── architecture.md           # System architecture, topology, and security model
│   ├── production-guide.md       # Operational runbook for production maintenance
│   ├── plan.md                   # Implementation plan & phase decomposition
│   ├── toolchain.md              # 11-tool workstation & CI verification matrix
│   ├── adr/                      # Architecture Decision Records
│   │   └── 0001-github-free-public-cicd-architecture.md
│   └── walkthrough.md            # Verification walkthrough & test reports
├── overlays/
│   └── docker-compose.custom.yml # Compose layer for email templates & dev SSL
├── scripts/                      # Client automation scripts & PowerShell modules
│   ├── Manage-HostsFile.ps1      # Windows 11 hosts file manager with backup & restore
│   ├── Start-McpTunnel.ps1       # Windows 11 secure MCP SSH tunnel orchestrator
│   └── Modules/HostsManager/     # PowerShell Script Module (PSM1 / PSD1)
├── templates/
│   └── email/                    # Responsive HTML transactional email templates
├── tests/
│   ├── test_cli.sh               # CLI parser and flag interface tests
│   ├── test_common.sh            # lib/common.sh unit tests
│   ├── test_mask.sh              # Secret masking filter tests
│   ├── test_config.sh            # Configuration loader and profile switch tests
│   ├── test_ssl.sh               # OpenSSL SAN certificate generation tests
│   ├── test_cache.sh             # SSL certificate & image cache tests
│   ├── test_hosts.sh             # lib/hosts.sh unit tests
│   ├── test_docker.sh            # lib/docker.sh unit tests
│   ├── test_docker_perimeter.sh  # Autonomous DOCKER-USER perimeter isolation tests
│   ├── test_port_guard.sh        # Edge proxy port conflict preflight & policy tests
│   ├── test_modules.sh           # Core modules unit & mock tests
│   ├── test_upstream_sync.sh     # Upstream supabase-master Git sync tests
│   ├── test_agents.sh            # Antigravity catalog & agents tests
│   ├── test_contracts.sh         # Behavioral security & contract tests
│   ├── test_security_core.bats   # Real bats-core unit tests
│   ├── test_preflight.sh         # Constants & pre-flight mirror sweep tests
│   ├── test_mcp.sh               # Model Context Protocol (MCP) unit tests
│   ├── test_ssh.sh               # Remote connectivity and jump-host tests
│   ├── test_security_remediations.sh # Security, permissions, overlay & toggle tests
│   ├── test_readme_sync.sh       # Documentation & bilingual sync unit tests
│   ├── test_vmware_matrix.sh     # VMware safety-guard & matrix attestation tests
│   ├── live_server_smoke.sh      # Opt-in live-server end-to-end smoke & perimeter suite
│   ├── coverage_analyzer.py      # Code coverage & dead-code analyzer
│   └── run_all.sh                # Test suite master runner
├── supabase-master/              # Official upstream Supabase repository (read-only)
│   └── docker/                   # Upstream compose files and utility scripts
├── supabase-stack.sh             # Convenience symlink to bin/supabase-stack
├── VERSION                       # Semantic Versioning single source of truth
├── CHANGELOG.md                  # Release changelog (Keep a Changelog)
├── LICENSE                       # Project license (MIT)
├── SECURITY.md                   # Security invariants & vulnerability reporting
├── CONTRIBUTING.md               # Tri-branch contribution workflow & standards
├── Makefile                      # Unified lint, test, audit & tri-branch targets
├── .editorconfig                 # Consistent indentation and line endings
├── .yamllint.yml                 # YAML linting configuration
├── .gitleaks.toml                # Gitleaks secret scanning allowlist & rules
├── .pre-commit-config.yaml       # Pre-commit framework hook definitions
├── .gitignore                    # Version control exclusions protecting secrets
├── .gitattributes                # Consistent LF line endings
├── README.md                     # Canonical English documentation
└── README_RU.md                  # Comprehensive Russian documentation
```

---

## 4. Prerequisites & Supported Systems

### Operating System Support
Target hosts strictly require **Ubuntu Server 24.04 LTS** or **Ubuntu Server 26.04 LTS** (`ID="ubuntu"`, `VERSION_ID` in `24.04` / `26.04`):
- **Ubuntu Server 24.04 LTS** (`noble`) with systemd, APT, and Docker Engine
- **Ubuntu Server 26.04 LTS** (`resolute`) with systemd, APT, and Docker Engine
- Other Linux distributions and non-LTS Ubuntu releases are rejected during preflight OS validation.

### Runtime Operator Prerequisites
Minimum tools needed on an operator workstation to run `bin/supabase-stack`:
- `bash` (v4.4+)
- `ssh`, `scp` (OpenSSH client)
- `curl` (v7.81+), `jq` (v1.6+)
- `openssl` (v1.1+)

### Contributor & CI Toolchain (11 Required Tools)
Developers and CI runners require all **11 tools** below. Run `make check-tools` to print installed versions and paths; it fails closed if any tool or Docker Compose v2 is missing. See [`docs/toolchain.md`](docs/toolchain.md) for full workstation vs CI installation recipes.

| Tool | Purpose | Minimum Version / Verification Command |
|:---|:---|:---|
| `shellcheck` | Shell static analysis | `v0.9+` — `shellcheck --version` |
| `shfmt` | Shell formatting (`-i 4 -ci`) | `v3.6+` — `shfmt --version` |
| `actionlint` | GitHub Actions workflow linting | `v1.6+` — `actionlint --version` |
| `yamllint` | YAML configuration & workflow linting | `v1.30+` — `yamllint --version` |
| `gitleaks` | Secret scanning (repository + history) | `v8.18+` — `gitleaks version` |
| `kcov` | Real Bash execution code coverage | `v40+` — `kcov --version` |
| `trivy` | Filesystem, IaC, misconfig & secret scanning | `v0.50+` — `trivy --version` |
| `docker` | Docker Engine + Compose v2 contract tests | `v24+ / Compose v2.20+` — `docker --version && docker compose version` |
| `gh` | GitHub CLI (PRs, branch protection, checks) | `v2.40+` — `gh --version` |
| `jq` | Structured JSON parsing (scripts, hooks, CI) | `v1.6+` — `jq --version` |
| `bats` | Bash unit testing framework (`bats-core`) | `v1.9+` — `bats --version` |

> **Supply-Chain Policy**: Never run unverified remote installer scripts (`curl ... | sudo bash`). Install from official GPG-verified APT repositories or pinned, SHA-256-verified release archives into `$HOME/.local/bin` or `/usr/local/bin`.

#### Ubuntu 24.04 / 26.04 & WSL Installation
```bash
# 1. Official Ubuntu APT packages
sudo timeout 60s apt-get update -qq
sudo timeout 180s apt-get install -y shellcheck shfmt yamllint kcov jq bats

# 2. Pinned SHA-256-verified releases (actionlint, gitleaks -> $HOME/.local/bin)
# Download both the release tarball and checksums file, verify with sha256sum -c, then extract.
# Full copy-paste commands: docs/toolchain.md

# 3. Official GPG-signed APT repositories (docker, gh, trivy)
# On WSL2, Docker is typically provided via Docker Desktop WSL integration.
# kcov requires ptrace permission in WSL/container kernels.

# 4. Verify all 11 tools and Docker Compose v2 (fails closed if any is missing)
make check-tools
```

> **Optional PowerShell Linting**: `pwsh`, `PSScriptAnalyzer`, and `Pester` can optionally lint scripts under `scripts/`. `make check-tools` reports their status without failing Linux CI runners where PowerShell is absent.

---

## 5. Configuration Guide

1. Copy the tracked template:
   ```bash
   cp config/supabase-stack.conf.example config/supabase-stack.conf
   chmod 600 config/supabase-stack.conf
   ```
2. Populate host, domain, credentials, and SMTP parameters in `config/supabase-stack.conf`:

```ini
# Global stack defaults
STACK_INSTALL_DIR="/opt/supabase-project"
STACK_COMPOSE_OVERRIDES="logs:nginx"
STACK_ENABLE_S3_PROTOCOL="true"
STACK_REMOVE_SUPERUSER="true"
STACK_ENABLE_CUSTOM_EMAIL="true"
MCP_MODE="disabled"
MCP_LOCAL_PORT=8000
DOCKER_REGISTRY_MIRROR="" # optional opt-in: "<DOCKER_REGISTRY_MIRROR>"

# Edge proxy public port binding & host port conflict policy
HTTP_PORT="80"
HTTPS_PORT="443"
PROXY_BIND_ADDR="0.0.0.0"           # Set to 127.0.0.1 if behind an external reverse proxy
PORT_CONFLICT_POLICY="fail"         # "fail" (host-neutral default) | "stop-host-nginx"

# Global SMTP Relay Configuration
SMTP_HOST="<SMTP_HOST>"
SMTP_PORT="587"
SMTP_USER="<SMTP_USER>"
SMTP_PASS="your_smtp_password"
SMTP_ADMIN_EMAIL="<SMTP_ADMIN_EMAIL>"
SMTP_SENDER_NAME="Supabase Stack"

# Centralized Jump Host / Bastion Gateway Configuration (Optional)
USE_JUMP_HOST="false"
JUMP_HOST="<JUMP_HOST_IP>"
JUMP_PORT="22"
JUMP_USER="bastion"
JUMP_AUTH_METHOD="key"              # "key" | "password" | "both"
JUMP_SSH_KEY="~/.ssh/id_ed25519"
JUMP_PASS=""

# Dev Environment (Local Machine / VMware Linux)
DEV_HOST="<DEV_HOST_IP>"
DEV_PORT="22"                       # Target SSH port (e.g. 22 or custom port if already hardened)
DEV_USER="developer"
DEV_AUTH_METHOD="password"          # "password" | "key" | "both"
DEV_PASS="<DEV_PASSWORD>"
DEV_DOMAIN="<DEV_DOMAIN>"
DEV_SSL_MODE="self-signed"
DEV_CERTBOT_EMAIL="admin@<DEV_DOMAIN>"
DEV_SUDO_PASS="<DEV_PASSWORD>"

# Stage Environment (Cloud Staging VPS)
STAGE_HOST="<STAGE_HOST_IP>"
STAGE_PORT="22"                     # Target SSH port (e.g. 22 or custom port if already hardened)
STAGE_USER="root"
STAGE_AUTH_METHOD="password"
STAGE_PASS="<STAGE_PASSWORD>"
STAGE_DOMAIN="<STAGE_DOMAIN>"
STAGE_SSL_MODE="letsencrypt"
STAGE_CERTBOT_EMAIL="admin@<STAGE_DOMAIN>"
STAGE_SUDO_PASS=""

# Prod Environment (Production Cloud VPS)
PROD_HOST="<PROD_HOST_IP>"
PROD_PORT="22"                      # Target SSH port (e.g. 22 or custom port if already hardened)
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

## 6. Centralized Jump Host / Bastion Proxying

When target environments reside in private subnets or environments where direct outbound public TCP routing is restricted, deployment and management traffic can be proxied through a centralized Jump Host (SSH Bastion).

### Centralized Template
All Jump Host parameters are defined once in `config/supabase-stack.conf`:
- `USE_JUMP_HOST`: Default routing policy (`true` for jump host, `false` for direct).
- `JUMP_HOST`: Bastion IP or FQDN.
- `JUMP_PORT`: Bastion SSH port (default: `22`).
- `JUMP_USER`: Bastion SSH username.
- `JUMP_AUTH_METHOD`: Authentication method (`key`, `password`, or `both`).
- `JUMP_SSH_KEY`: Path to private SSH key for bastion access.
- `JUMP_PASS`: Password for bastion access (handled via headless `SSH_ASKPASS`).

### Dynamic CLI Flag Activation
Jump host routing can be explicitly forced or bypassed for any command:
```bash
# Force connection routing through Jump Host
./bin/supabase-stack -e stage --jump check-connection
./bin/supabase-stack -e prod -j setup
./bin/supabase-stack -e stage --use-jump verify

# Bypass Jump Host and connect directly
./bin/supabase-stack -e stage --no-jump check-connection
./bin/supabase-stack -e prod --direct setup
```

---

## 7. Automated SSH Host Key & Known Hosts Remediation

### The Problem
When a server or VM is reinstalled or recreated, the OpenSSH server generates fresh host keys. The client workstation's `~/.ssh/known_hosts` retains the old key, causing subsequent connections to fail with `REMOTE HOST IDENTIFICATION HAS CHANGED!`.

### The Non-Destructive Automated Solution (`lib/known_hosts.sh`)
Unlike dangerous manual blanket deletions (`rm ~/.ssh/known_hosts`), Supabase Stack remediates keys non-destructively:
1. **Targeted Pruning**: Executes `ssh-keygen -R <host>` and `ssh-keygen -R [<host>]:<port>` strictly for the specified target and jump host ports. All unrelated servers remain completely intact.
2. **Millisecond-Precision Backup**: Generates an automated backup (`known_hosts.bak.YYYYMMDD_HHMMSS_mmm`) before modifying the file.
3. **Accept-New Policy**: Employs `-o StrictHostKeyChecking=accept-new` to record legitimate new keys without interactive prompts.
4. **CLI Flag & Commands**:
```bash
# Clean stale host keys for target host
./bin/supabase-stack -e dev clean-known-hosts
./bin/supabase-stack -e stage clean-known-hosts

# Clean stale keys and scan fresh host keys
./bin/supabase-stack -e prod refresh-known-hosts

# Clean known_hosts automatically as part of setup
./bin/supabase-stack -e stage setup --clean-known-hosts
```

---

## 8. CLI Command & Working Flags Reference

### Global CLI Options
Every command accepts the following global options:

| Flag | Short | Argument | Description |
|:---|:---|:---|:---|
| `--env` | `-e` | `<dev\|stage\|prod>` | Target environment profile (default: `dev`) |
| `--config` | `-c` | `<file>` | Path to custom config file (default: `config/supabase-stack.conf`) |
| `--jump`, `--use-jump` | `-j` | None | Force connection routing through centralized Jump Host bastion |
| `--no-jump`, `--direct` | | None | Bypass Jump Host and connect directly to target IP |
| `--clean-known-hosts` | | None | Safely prune stale `known_hosts` entry before executing command |
| `--update-supabase-master` | | None | Clone or fast-forward local `supabase-master/` from `git@github.com:supabase/supabase.git` |
| `--studio-credentials` | `-s` | None | Display Studio URL, login, and password (can run standalone) |
| `--help` | `-h` | None | Show usage instructions and available subcommands |
| `--version` | `-v` | None | Show version information (`v1.0.0`) |

---

### Deployment & Lifecycle Commands

#### `setup` (alias: `init`)
Bootstraps OS packages and Docker Engine, configures autonomous `DOCKER-USER` container perimeter isolation, synchronizes vendor files, configures `.env`, deploys SSL certificates, applies custom Compose overlays, starts the container stack, and reassigns database permissions.
- **Supported Flags**:
  - `--skip-deps`: Skip installing OS packages and Docker Engine (if already provisioned).
  - `--with-aws`: Install AWS CLI v2 bundle on target host.
  - `-p`, `--project-dir <dir>`: Custom installation directory on remote host (defaults to `STACK_INSTALL_DIR` or `/opt/supabase-project`).
  - `-y`, `--yes`: Assume non-interactive confirmation.
  - `-j`, `--jump`, `--use-jump`: Force Jump Host routing.
  - `--no-jump`, `--direct`: Direct connection (bypass Jump Host).
  - `--clean-known-hosts`: Safely prune stale known_hosts keys before connecting.
  - `--update-images`: Pull latest images from Docker registry and refresh local image cache.
  - `--skip-image-cache`, `--no-image-cache`: Bypass local container image cache during deployment.
  - `--force-renewal`: Force fresh Let's Encrypt SSL certificate issuance, bypassing cached certificates.

```bash
# Development setup with image caching and automatic DOCKER-USER perimeter
./bin/supabase-stack -e dev setup

# Staging setup via Jump Host
./bin/supabase-stack -e stage setup -j

# Production setup via Jump Host with clean known_hosts and forced certificate renewal
./bin/supabase-stack -e prod setup --clean-known-hosts --force-renewal -j
```

#### `start` (alias: `up`)
Starts all services using `docker compose up -d --wait --wait-timeout 300`. Accepts additional arguments passed directly to Compose.
```bash
./bin/supabase-stack -e dev start
```

#### `stop` (alias: `down`)
Stops all services using `docker compose down`. Accepts additional Compose arguments.
```bash
./bin/supabase-stack -e dev stop
```

#### `restart [service...]`
Restarts all services or specific containers. Supports `--except` to exclude specific services from restarting.
```bash
# Restart entire stack
./bin/supabase-stack -e dev restart

# Restart specific services
./bin/supabase-stack -e dev restart kong auth

# Restart all services except database and kong
./bin/supabase-stack -e dev restart --except db kong
```

#### `recreate [service...]`
Force-recreates all containers or specific services. Supports `--except`.
```bash
./bin/supabase-stack -e dev recreate
./bin/supabase-stack -e dev recreate studio
./bin/supabase-stack -e dev recreate --except db
```

#### `status` (alias: `ps`)
Displays running container status, container health, and published ports.
```bash
./bin/supabase-stack -e dev status
./bin/supabase-stack -e stage -j ps
```

#### `logs [service]`
Streams logs for the entire stack or a specific container.
```bash
./bin/supabase-stack -e dev logs
./bin/supabase-stack -e dev logs auth
./bin/supabase-stack -e stage -j logs rest
```

#### `pull`
Pulls updated container images from registry according to active compose files.
```bash
./bin/supabase-stack -e dev pull
```

#### `update [options]`
Executes upstream `update.sh` to update Supabase Stack in-place.
- **Supported Flags**:
  - `--dry-run`: Preview updates without modifying containers or configurations.
  - `--to <tag>`: Target git tag or release.
  - `--from <ref>`: Starting release reference.
  - `-y`, `--yes`: Skip confirmation prompts.
```bash
./bin/supabase-stack -e stage -j update --dry-run
./bin/supabase-stack -e prod -j update -y
```

#### `reset [-y]`
Resets stack containers and wipes persistent data volumes via upstream `reset.sh`.
- **Supported Flags**:
  - `-y`: Skip interactive confirmation prompt.
```bash
./bin/supabase-stack -e dev reset -y
```

#### `upstream-setup [args...]`
Invokes upstream `setup.sh` directly, forwarding arguments:
`-p <dir>`, `--skip-deps`, `--with-aws`, `--ref <ref>`, `--head`, `-y`.
```bash
./bin/supabase-stack -e dev upstream-setup --skip-deps -y
```

#### `--update-supabase-master` (or `update-supabase-master`)
Safely clones or fast-forwards the read-only local `supabase-master/` directory (resolved dynamically relative to the repository root) from official upstream Git (`DEFAULT_SUPABASE_UPSTREAM_REPO="git@github.com:supabase/supabase.git"`). Enforces clean-tree validation, explicit SSH/Git timeouts, and automatic remote verification without modifying upstream vendor patches.
- **Supported Options**:
  - `--ref <branch|tag>`: Track or checkout a specific upstream branch or tag (defaults to remote `HEAD` / `SUPABASE_UPSTREAM_REF`).
  - `--repo <url>`: Override upstream Git repository URL (defaults to `SUPABASE_UPSTREAM_REPO`).
  - `--dir <path>`: Override local target directory (defaults to `<repo_root>/supabase-master`).
  - `--depth <N>`: Shallow clone/fetch depth (`1` by default; `0` for full history).
```bash
./bin/supabase-stack --update-supabase-master
./bin/supabase-stack --update-supabase-master --ref master
```

---

### Cryptographic & Key Management Commands

#### `generate-keys`
Generates JWT secrets and cryptographic keys using upstream `utils/generate-keys.sh` with masked console output.
- **Supported Flags**:
  - `--update-env`: Automatically updates keys in remote `.env` file.
  - `--unmask`: Reveals raw secrets in terminal output.
```bash
./bin/supabase-stack -e dev generate-keys --update-env
```

#### `add-new-auth-keys`
Generates EC P-256 keypair and opaque API keys using upstream `utils/add-new-auth-keys.sh` with masked output.
- **Supported Flags**:
  - `--update-env`: Updates `.env` with new public/secret keypair and JWKS.
  - `--unmask`: Reveals raw generated keys in terminal output.
```bash
./bin/supabase-stack -e dev add-new-auth-keys --update-env
```

#### `rotate-new-api-keys` (alias: `rotate-keys`)
Rotates opaque API keys (`sb_publishable_`, `sb_secret_`) with masked console output.
- **Supported Flags**:
  - `--update-env`: Writes rotated keys to remote `.env`.
  - `--unmask`: Displays unmasked keys in console output.
```bash
./bin/supabase-stack -e prod -j rotate-new-api-keys --update-env
```

#### `upgrade-pg17`
Upgrades PostgreSQL container and database cluster from version 15 to 17 via upstream `utils/upgrade-pg17.sh`.
- **Supported Flags**:
  - `--yes`: Skip interactive confirmation prompt.
```bash
./bin/supabase-stack -e dev upgrade-pg17 --yes
```

#### `db-passwd`
Updates database user passwords via upstream `utils/db-passwd.sh`.
```bash
./bin/supabase-stack -e dev db-passwd
```

#### `reassign-owner`
Reassigns all relations, sequences, functions, and types in the `public` schema from `supabase_admin` to `postgres`.
```bash
./bin/supabase-stack -e dev reassign-owner
```

#### `remove-superuser`
Enforces the non-superuser security model: revokes superuser role from `postgres`, reassigns public schema ownership, and adjusts privileges.
```bash
./bin/supabase-stack -e dev remove-superuser
```

---

### Configuration, Inspection & Secrets Commands

#### `config`
Displays the list of active Compose files layered in `COMPOSE_FILE`.
- **Subcommands**:
  - `config add <name>...`: Adds one or more Compose override layers (e.g. `logs`, `nginx`, `pg17`).
  - `config remove <name>...`: Removes Compose override layers.
```bash
# View active layers
./bin/supabase-stack -e dev config

# Add override layer
./bin/supabase-stack -e dev config add pg17

# Remove override layer
./bin/supabase-stack -e dev config remove pg17
```

#### `compose-config`
Dumps the fully-resolved, merged Docker Compose configuration YAML.
```bash
./bin/supabase-stack -e dev compose-config
```

#### `secrets`
Displays database passwords, JWT secrets, and API keys with masked console output.
- **Supported Flags**:
  - `--unmask`: Displays raw unmasked secret values in the terminal.
```bash
# Masked output (safe for transcripts)
./bin/supabase-stack -e dev secrets

# Unmasked output (when explicitly authorized)
./bin/supabase-stack -e dev secrets --unmask
```

#### `inspect <service>`
Executes `docker inspect` on the target container.
```bash
./bin/supabase-stack -e dev inspect db
./bin/supabase-stack -e dev inspect kong
```

#### `printenv <service>`
Prints environment variables configured inside a running container.
```bash
./bin/supabase-stack -e dev printenv auth
```

#### `studio-credentials` (alias: `studio-creds`, flag: `-s`)
Retrieves Supabase Studio URL, HTTP Basic Auth username, and password.
```bash
./bin/supabase-stack -e dev studio-credentials
./bin/supabase-stack -e stage -j --studio-credentials
```

---

### Verification, Perimeter & Host Helpers

#### `check-urls`
Performs a pre-flight network validation sweep checking external mirrors and endpoints (Docker GPG repositories, AWS CLI v2 bundle, Supabase GitHub repository).
```bash
./bin/supabase-stack check-urls
```

#### `check-connection`
Validates SSH reachability and authentication to target host on the configured port (`DEV_PORT`, `STAGE_PORT`, or `PROD_PORT`).
```bash
./bin/supabase-stack -e dev check-connection
./bin/supabase-stack -e stage -j check-connection
```

#### `clean-known-hosts` / `refresh-known-hosts`
Safely purges stale host keys for the target server, domain, and Jump Host from client `~/.ssh/known_hosts` (with millisecond backup) and scans fresh keys.
```bash
./bin/supabase-stack -e dev clean-known-hosts
./bin/supabase-stack -e stage refresh-known-hosts
```

#### `docker-perimeter` (alias: `perimeter`)
Configures autonomous Docker container perimeter isolation on the target host via `lib/docker_perimeter.sh`: enables `net.ipv4.ip_forward=1`, configures `DOCKER-USER` to block direct WAN access to container ports (`5432`, `6543`, `8000`) while permitting `ESTABLISHED,RELATED`, `127.0.0.1/32`, RFC1918 networks, and `HTTP_PORT`/`HTTPS_PORT`, and persists rules via the dedicated systemd unit `supabase-docker-perimeter.service` (`/usr/local/sbin/supabase-docker-perimeter.sh`) without modifying host `INPUT`/`OUTPUT`, UFW, firewalld, SSH, fail2ban, or `/etc/iptables/rules.v*`.
```bash
./bin/supabase-stack -e dev docker-perimeter
./bin/supabase-stack -e stage -j perimeter
./bin/supabase-stack -e prod -j docker-perimeter
```

#### `check-perimeter`
Verifies active `DOCKER-USER` chain isolation, `FORWARD -> DOCKER-USER` link, trailing `DROP` policy, `net.ipv4.ip_forward=1`, `supabase-docker-perimeter.service` enabled & active state, and absence of conflicting netfilter persistence packages on the target host.
```bash
./bin/supabase-stack -e dev check-perimeter
./bin/supabase-stack -e stage -j check-perimeter
./bin/supabase-stack -e prod -j check-perimeter
```

#### `verify`
Runs a strict fail-closed end-to-end verification gate (exiting non-zero on any failure): container running/health state, `.env`/`.env.bak.*`/`privkey.pem` `0600` permissions & absence of `.old` artifacts, authenticated Studio HTTPS, GoTrue Auth `/health`, PostgREST `/rest/v1/` (legacy `SERVICE_ROLE_KEY` and opaque `SUPABASE_SECRET_KEY`), asymmetric JWKS `/.well-known/jwks.json`, Storage S3 SigV4 gateway `/storage/v1/s3`, Logflare analytics `/health`, Vector collector `/health`, all 10 `GOTRUE_MAILER_*` container env vars + HTTP `200` template probes, database non-superuser ownership count, Studio MCP Server isolation (WAN `403`/`401` and loopback JSON-RPC probe when enabled), `/etc/sysctl.d/99-supabase-stack.conf` persistence (`ip_forward` + `disable_ipv6`), `DOCKER-USER` perimeter isolation, and host `ufw` preservation status.
```bash
./bin/supabase-stack -e dev verify
./bin/supabase-stack -e stage -j verify
./bin/supabase-stack -e prod -j verify
```

#### `mcp-tunnel` / `mcp-tunnel-stop` / `mcp-config` / `mcp-status`
Manages secure Model Context Protocol access via encrypted SSH tunnel (`-o ExitOnForwardFailure=yes`, IPv4-validated Envoy RBAC bridge gateway detection, and automated background loopback JSON-RPC `initialize` verification) in accordance with official Supabase self-hosting standards:
```bash
# Establish secure SSH tunnel forwarding local port 8000 to remote host 127.0.0.1:8000 (foreground)
./bin/supabase-stack mcp-tunnel dev

# Establish background SSH tunnel on custom local port
./bin/supabase-stack mcp-tunnel stage --port 8000 --background

# Terminate active background SSH tunnel (alias: mcp-tunnel-stop)
./bin/supabase-stack mcp-tunnel stop stage
./bin/supabase-stack mcp-tunnel-stop stage

# Generate AI client configuration snippets (Google Antigravity read-only and read-write modes)
./bin/supabase-stack mcp-config dev

# Inspect remote MCP security posture and loopback port bindings
./bin/supabase-stack mcp-status dev
```

For Windows 11 workstations, use the dedicated PowerShell script [`scripts/Start-McpTunnel.ps1`](scripts/Start-McpTunnel.ps1):
```powershell
# Foreground tunnel to dev environment
.\scripts\Start-McpTunnel.ps1 -Environment dev

# Background tunnel to staging VPS
.\scripts\Start-McpTunnel.ps1 -Environment stage -Background

# Stop active tunnel on port 8000
.\scripts\Start-McpTunnel.ps1 -Stop -LocalPort 8000
```

#### `reboot [options]`
Gracefully reboots the target host. When `--wait` (`-w`) is specified, blocks until the host completes a kernel reboot (verified via `/proc/sys/kernel/random/boot_id`), recovers SSH connectivity, and returns its active system uptime.
- **Supported Flags**:
  - `-w`, `--wait`: Polls target host after reboot until SSH recovers with a new boot ID.
  - `--timeout <seconds>`: Maximum recovery wait timeout in seconds (default: 120s).
```bash
# Graceful reboot without blocking
./bin/supabase-stack -e dev reboot

# Graceful reboot with automated recovery polling
./bin/supabase-stack -e stage reboot --wait
./bin/supabase-stack -e prod --jump reboot --wait
```

#### `hosts [options]`
Displays or configures local domain resolution entries for `/etc/hosts` and Windows 11.
- **Supported Flags**:
  - *(no flags)*: Displays hosts entry instructions for Linux/macOS and Windows.
  - `-w`, `--windows`: Displays Windows 11 PowerShell automation commands for `Manage-HostsFile.ps1`.
  - `--apply`: Automatically adds or updates the entry in `/etc/hosts` with an automated backup copy.
```bash
# View domain mapping
./bin/supabase-stack -e dev hosts

# View Windows 11 PowerShell commands
./bin/supabase-stack -e dev hosts --windows

# Apply entry to /etc/hosts (requires sudo if non-root)
sudo ./bin/supabase-stack -e dev hosts --apply
```

#### `export-dev-ca [target_file]`
Exports the generated Dev Root CA certificate (`dev-root-ca.crt`) from the dev machine to the local workstation for import into the Windows 11 Trusted Root store.
```bash
./bin/supabase-stack -e dev export-dev-ca
```

---

### Certificate & Container Image Caching Commands

#### `backup-certs [env]`
Archives remote Let's Encrypt certificates, accounts, and DH parameters from `supabase_nginx_letsencrypt` volume to local cache `cache/certs/<env>/letsencrypt-certs.tar.gz`.
```bash
./bin/supabase-stack -e stage -j backup-certs
./bin/supabase-stack -e prod -j backup-certs
```

#### `restore-certs [env]`
Restores locally cached Let's Encrypt certificates into target host Docker volume, bypassing ACME rate limits.
```bash
./bin/supabase-stack -e stage -j restore-certs
```

#### `cert-status [env]`
Displays SSL certificate cache status, validity, domain verification, and expiration date.
```bash
./bin/supabase-stack -e stage cert-status
./bin/supabase-stack -e prod cert-status
```

#### `cache-images [force]`
Exports remote container images to local image cache `cache/images/*.tar` via SSH streaming. Pass `1` to force re-exporting existing tar archives.
```bash
./bin/supabase-stack -e dev cache-images
./bin/supabase-stack -e dev cache-images 1
```

#### `load-images`
Loads locally cached container images into the target host Docker daemon via direct SSH streaming.
```bash
./bin/supabase-stack -e dev load-images
```

#### `update-images`
Pulls latest container images from registry and updates the local image cache.
```bash
./bin/supabase-stack -e dev update-images
```

#### `image-status`
Displays container image cache file sizes, total volume, and manifest details.
```bash
./bin/supabase-stack image-status
```

---

## 9. Zero Terminal Secret Exposure (Masking)

During stack deployment (`setup`) and cryptographic key operations (`generate-keys`, `add-new-auth-keys`, `rotate-new-api-keys`), all secrets written to the console are automatically intercepted and masked:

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

The actual generated secrets are securely written to the remote `.env` file via upstream `sed` routines without altering upstream vendor sources. To inspect raw keys when explicitly authorized, use `--unmask`:
```bash
./bin/supabase-stack -e dev generate-keys --unmask
```

---

## 10. Supabase Studio Access from Windows 11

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

### 2. Install Dev Root CA (Eliminates Browser Warnings)
Export the Dev Root CA from the dev machine:
```bash
./bin/supabase-stack -e dev export-dev-ca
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

## 11. Studio Credentials Retrieval

Retrieve the target environment's Studio URL, login, and password using the global flag:
```bash
./bin/supabase-stack -e dev --studio-credentials
```
Or via the command:
```bash
./bin/supabase-stack -e dev studio-credentials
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

For the staging VPS:
```bash
./bin/supabase-stack -e stage -j --studio-credentials
```

For the production VPS:
```bash
./bin/supabase-stack -e prod -j --studio-credentials
```

---

## 12. Multi-Host Preparation & Standalone Deployment Workflow

This section covers complete, reproducible commands to prepare, deploy, and verify Supabase Stack autonomously across **Dev**, **Stage**, and **Prod** on any clean or pre-configured Linux host.

### Standalone Deployment Topologies

```
                  ┌──────────────────────────────────────────────┐
                  │          Administrator / Workstation         │
                  │              (./bin/supabase-stack)          │
                  └──────────────┬───────────────────────────────┘
                                 │
           ┌─────────────────────┼─────────────────────┐
           │ (Direct SSH)        │ (SSH via Bastion)   │ (SSH via Bastion)
           ▼                     ▼                     ▼
┌──────────────────────┐ ┌──────────────────────┐ ┌──────────────────────┐
│       DEV HOST       │ │      STAGE HOST      │ │      PROD HOST       │
│  (VMware / Linux)    │ │   (Cloud VPS #1)     │ │   (Cloud VPS #2)     │
├──────────────────────┤ ├──────────────────────┤ ├──────────────────────┤
│ • Supabase Stack     │ │ • Supabase Stack     │ │ • Supabase Stack     │
│ • Port Guard         │ │ • Port Guard         │ │ • Port Guard         │
│ • DOCKER-USER Chain  │ │ • DOCKER-USER Chain  │ │ • DOCKER-USER Chain  │
└──────────────────────┘ └──────────────────────┘ └──────────────────────┘
```

---

### Step 1: Configuration (`config/supabase-stack.conf`)

Ensure `config/supabase-stack.conf` is populated with target host parameters:
- `DEV_PORT`, `STAGE_PORT`, `PROD_PORT`: SSH port of each target host (e.g. `22` on a clean server, or a custom SSH port on an already-configured host).
- `HTTP_PORT`, `HTTPS_PORT`, `PROXY_BIND_ADDR`, `PORT_CONFLICT_POLICY`: Configure edge proxy ports and host conflict behavior (`"fail"` host-neutral default aborts before `docker compose up` with PID diagnostics; `"stop-host-nginx"` stops/disables `nginx.service` if it owns the port).
- `USE_JUMP_HOST="true"` (or pass `--jump` via CLI) if staging and production VPS require proxying through your bastion gateway.

---

### Step 2: Pre-Flight Mirror & Network Sweep

Before making any modifications, verify external mirror reachability and upstream endpoints:
```bash
./bin/supabase-stack check-urls
```

---

### Step 3: Connectivity & Known Hosts Clean

Safely purge stale keys from previous OS installations and confirm SSH authentication to all machines:

```bash
# 1. Dev Machine
./bin/supabase-stack -e dev clean-known-hosts
./bin/supabase-stack -e dev check-connection

# 2. Staging VPS (via Jump Host)
./bin/supabase-stack -e stage clean-known-hosts -j
./bin/supabase-stack -e stage check-connection -j

# 3. Production VPS (via Jump Host)
./bin/supabase-stack -e prod clean-known-hosts -j
./bin/supabase-stack -e prod check-connection -j
```

---

### Step 4: Deploying Supabase Stack & Docker Perimeter (Dev, Stage, Prod)

During `setup`, `supabase-stack` installs Docker Engine, automatically configures autonomous `DOCKER-USER` perimeter isolation (`lib/docker_perimeter.sh`), generates masked secrets, provisions SSL certificates, and enforces non-superuser database ownership:

#### A. Development Machine (`dev`)
```bash
# Deploy stack (bootstrap, DOCKER-USER perimeter, generate keys, OpenSSL SAN SSL, start containers)
./bin/supabase-stack -e dev setup

# Configure domain resolution in client /etc/hosts
sudo ./bin/supabase-stack -e dev hosts --apply

# Export Dev Root CA for Windows 11 browser trust store
./bin/supabase-stack -e dev export-dev-ca

# Retrieve Studio credentials
./bin/supabase-stack -e dev --studio-credentials
```

#### B. Staging Environment (`stage`)
```bash
# Deploy stack via Jump Host (DOCKER-USER perimeter, automated Let's Encrypt SSL, Compose overlays)
./bin/supabase-stack -e stage -j setup

# Retrieve Studio credentials
./bin/supabase-stack -e stage -j --studio-credentials

# Backup issued Let's Encrypt certificates to local cache
./bin/supabase-stack -e stage -j backup-certs
```

#### C. Production Environment (`prod`)
```bash
# Deploy production stack via Jump Host (DOCKER-USER perimeter, non-superuser model, Let's Encrypt, SMTP)
./bin/supabase-stack -e prod -j setup

# Retrieve Studio credentials
./bin/supabase-stack -e prod -j --studio-credentials

# Backup issued Let's Encrypt certificates to local cache
./bin/supabase-stack -e prod -j backup-certs
```

---

### Step 5: Perimeter & End-to-End Verification

Validate `DOCKER-USER` container isolation and run full end-to-end endpoint probes across all environments:

```bash
# Verify Dev Machine
./bin/supabase-stack -e dev check-perimeter
./bin/supabase-stack -e dev verify

# Verify Staging VPS
./bin/supabase-stack -e stage -j check-perimeter
./bin/supabase-stack -e stage -j verify

# Verify Production VPS
./bin/supabase-stack -e prod -j check-perimeter
./bin/supabase-stack -e prod -j verify
```

Each verification confirms:
1. `net.ipv4.ip_forward=1` and `DOCKER-USER` drops unsolicited WAN ingress to internal container ports (`5432`, `6543`, `8000`) while preserving host firewall (`UFW`/`firewalld`) rules untouched.
2. All Supabase containers (including `nginx` waiting on `api-gw` DNS and RFC 7919 `ffdhe2048` DH params on Dev), HTTPS reverse proxy endpoints, S3 SigV4 gateway, Logflare/Vector observability, email templates, non-superuser DB ownership, and MCP isolation are healthy (and live server smoke runs via `tests/live_server_smoke.sh` with `--expect-ufw-active`, `--test-docker-restart`, and `--test-reboot`).

---

## 13. Security & Non-Superuser Model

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

### CI/CD Supply-Chain Security & Governance (GitHub Free / Public)
Workflows enforce top-level `permissions: {}`, `ubuntu-24.04` runners, explicit `timeout-minutes`, 40-char SHA pinning (actions & `.pre-commit-config.yaml`), `persist-credentials: false`, `env:`-bound script-injection protection, split-job SARIF uploads guarded against fork PRs, `actions/dependency-review-action`, offline `zizmor` (`make zizmor`), CodeQL (`codeql.yml`), and weekly CLI pin monitoring (`pin-monitor.yml`). Declarative Rulesets and Release Environment policies live in `governance/` (preview via `make governance-dry-run`; apply via `bash governance/apply-governance.sh --apply`). Releases trigger on human-signed annotated `v*` tags, generate `SHA256SUMS` + SPDX SBOM (`<= 16 MiB`), emit artifact attestations, and publish draft-first immutable releases:
```bash
gh release verify vX.Y.Z
gh release verify-asset vX.Y.Z ./supabase-stack-vX.Y.Z.tar.gz
gh attestation verify ./supabase-stack-vX.Y.Z.tar.gz \
  --repo "winvai-group/supabase-stack" \
  --signer-workflow "winvai-group/supabase-stack/.github/workflows/release.yml" \
  --source-ref "refs/tags/vX.Y.Z" \
  --deny-self-hosted-runners
```

---

## 14. Custom Email Templates

Pre-configured responsive HTML templates are served through an internal Nginx endpoint (`http://nginx:8088/email-templates/`) and bound to GoTrue mailer settings:
- **Confirmation**: `confirmation.html`
- **Password Recovery**: `recovery.html`
- **Magic Link**: `magic_link.html`
- **User Invitation**: `invite.html`
- **Email Change**: `email_change.html`

---

## 15. S3 Protocol Endpoint (SigV4)

Supabase Storage provides an AWS S3-compatible protocol gateway at `/storage/v1/s3` with SigV4 authentication.

Example AWS CLI configuration:
```bash
aws configure set aws_access_key_id "<S3_PROTOCOL_ACCESS_KEY_ID>"
aws configure set aws_secret_access_key "<S3_PROTOCOL_ACCESS_KEY_SECRET>"
aws configure set default.region "stub"

aws --endpoint-url https://<DEV_DOMAIN>/storage/v1/s3 s3 ls
```

---

## 16. Local Caching & Performance Optimization

To protect against external rate limits and accelerate development iteration cycles, `supabase-stack` includes local caching systems for SSL certificates and container images. Both cache directories are strictly excluded from version control (`.gitignore`).

### 1. SSL Certificate Caching (Stage & Prod)
Let's Encrypt enforces a strict limit of 5 duplicate certificates per week per domain. When frequently resetting and redeploying test environments, this limit can block deployments for up to 7 days.

`supabase-stack` automatically captures and caches issued certificates, ACME accounts, renewal metadata, and DH parameters from `supabase_nginx_letsencrypt` into `cache/certs/<env>/`:

- **Automatic Restore**: During `setup`, if a valid cached certificate exists for the target domain, it is restored into the volume before Nginx boots. Nginx reuses the existing certificate, eliminating ACME requests.
- **Automatic Backup**: After successful deployment, newly issued or renewed certificates are automatically synchronized to local cache.
- **Manual Commands**:
  ```bash
  # Check certificate cache status and expiration
  ./bin/supabase-stack -e stage cert-status

  # Explicitly backup certificates from target to local cache
  ./bin/supabase-stack -e stage backup-certs -j

  # Explicitly restore cached certificates to target host volume
  ./bin/supabase-stack -e stage restore-certs -j

  # Bypass cache and force fresh certificate issuance
  ./bin/supabase-stack -e stage setup --force-renewal -j
  ```

### 2. Container Image Caching (Dev)
Downloading the full container stack (~3.5 GB) from public registries on every clean-state test cycle consumes substantial time and bandwidth.

`supabase-stack` streams container images directly over SSH between Docker and the local `cache/images/` directory:

- **Fast Dev Deployment**: When running `setup` on `dev`, images found in `cache/images/` are loaded via direct SSH streaming into the Docker daemon.
- **On-Demand Update**: Update images in the cache whenever new versions are needed:
  ```bash
  # Check image cache status and manifest
  ./bin/supabase-stack -e dev image-status

  # Save/export stack images from dev machine to local cache
  ./bin/supabase-stack -e dev cache-images

  # Load cached images onto dev machine
  ./bin/supabase-stack -e dev load-images

  # Pull latest images from registries and update local cache
  ./bin/supabase-stack -e dev update-images

  # Deploy to dev while updating images in cache
  ./bin/supabase-stack -e dev setup --update-images

  # Deploy to dev while skipping local cache
  ./bin/supabase-stack -e dev setup --skip-image-cache
  ```

---

## 17. Translations

- Russian documentation: [README_RU.md](README_RU.md)
