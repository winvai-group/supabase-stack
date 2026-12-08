# Supabase Stack - Agent Development & Production Operations Guidelines

Welcome to the **Supabase Stack** project. This file establishes the operational rules, core invariants, architectural standards, and workflow principles required for all AI agents, engineers, and automated runners interacting with this codebase.

The overriding objective of this repository is to maintain an enterprise-grade, production-ready, fully automated Supabase Self-Hosting orchestration service across **Development** (local virtualized VMware Ubuntu), **Staging** (Cloud VPS via jump host), and **Production** environments while keeping upstream vendor sources strictly immutable.

---

## 1. Core System Invariants

### 1.1 Upstream Vendor Script Invariance
- The upstream vendor scripts and configuration assets located in `supabase-master/docker/*` are strictly **READ-ONLY**.
- **Under no circumstances should any file inside `supabase-master/` be edited, deleted, or patched directly.**
- All customizations, service extensions, credential masking filters, Docker Compose overlays, and lifecycle hooks MUST be implemented within dedicated project directories (`lib/`, `overlays/`, `templates/`, `config/`).

### 1.2 Zero Hardcoded Environment Data & Constants Registry
- Executable scripts (Bash, Python, PowerShell), daemons, background services, and test suites MUST NEVER contain hardcoded environment-specific data:
  - **No Hardcoded IPs**: Never hardcode public or private IP addresses of hosts, gateways, or interfaces.
  - **No Hardcoded Domains**: Never embed domain names or FQDNs into script logic or configuration defaults. In documentation (`README.md`, `README_RU.md`, `docs/`), domains must strictly be represented as `<DEV_DOMAIN>`, `<STAGE_DOMAIN>`, `<PROD_DOMAIN>`.
  - **No Hardcoded Usernames or Hostnames**: Never hardcode administrative or user accounts.
  - **No Hardcoded Network Ports ("No Magic Numbers")**: Never hardcode configurable network ports (such as SSH `22`, HTTP `80`, HTTPS `443`, Templates `8088`, Vector `9001`) as naked numbers in scripts, filter strings, socket checks, or command lines. All ports must be resolved dynamically with fallback to named constants in [`lib/constants.sh`](lib/constants.sh).
  - **Supported Target OS Policy**: Target servers MUST strictly be **Ubuntu Server 24.04** or **Ubuntu Server 26.04** (`ID="ubuntu"`, `VERSION_ID` in `24.04` / `26.04` resolved from [`lib/constants.sh`](lib/constants.sh)). Other OSes and older/unsupported Ubuntu releases must fail fast.
  - **No Hardcoded Secrets or Credentials**: Passwords, API keys, JWT tokens, and bot credentials must never be inlined in scripts or committed to version control.
- All variable parameters MUST be queried dynamically following the cascading precedence:
  $$\text{CLI Flags} \succ \text{config/supabase-stack.conf} \succ \text{Environment Variables} \succ \text{Named Constants in lib/constants.sh}$$
- Pre-flight mirror check (`./bin/supabase-stack check-urls`) must be executed to verify upstream download links before commencing deployments.

### 1.3 Anti-Hang Policy & Mandatory Explicit Timeouts
- Every command involving network operations (SSH, SCP, curl, wget, ping, socket checks, apt) MUST have an explicit, aggressive timeout:
  - CLI level: `timeout 15s <command>`
  - SSH level: `ssh -o ConnectTimeout=5 -o ServerAliveInterval=3 -o ServerAliveCountMax=2`
  - HTTP level: `curl --max-time 10 --connect-timeout 5`
  - ICMP level: `ping -c 2 -W 2`
- Interactive commands that block waiting for indefinite `stdin` are prohibited. Fast-fail within 5–8 seconds to guarantee synchronous execution.

### 1.4 Millisecond-Precision Backup Invariant
- Before modifying any system or project configuration file on remote hosts or locally, an automated backup MUST be generated using the standard format:
  ```text
  <filename>.bak.YYYYMMDD_HHMMSS_mmm
  ```

### 1.5 Strict Modular Decomposition & Maintainability
- Monolithic scripts are strictly forbidden. No single script may exceed ~300–400 lines or accumulate multiple unrelated responsibilities.
- The master entrypoint `bin/supabase-stack` acts solely as a thin orchestrator (~200 lines) that parses arguments, sources cohesive modules from `lib/*.sh`, and dispatches commands.
- Python services under `services/` must adhere to PEP 8 modular design with cohesive subpackages.
- PowerShell scripts under `scripts/` must follow PSD1/PSM1 modular standards.

### 1.6 Real-Time Secret Masking (Zero Console Leakage)
- During deployment (`setup`) and key generation routines (`generate-keys`, `add-new-auth-keys`, `rotate-new-api-keys`), all secrets (passwords, JWT secrets, anon/service API keys) output to stdout/stderr MUST be intercepted and masked in real time using the filter pattern:
  ```text
  **************** [MASKED]
  ```
- Raw secrets must never appear in console transcripts, CI logs, or terminal outputs.

### 1.7 Network Routing Boundary, Jump Host & Known Hosts Automation
- Local sandbox and WSL environments lack direct outbound public TCP routing.
- All remote server management, deployments, and verification checks targeting external public IPs (e.g. Stage/Prod VPS) can route through the centralized jump host defined in `config/supabase-stack.conf` (`USE_JUMP_HOST`, `JUMP_HOST`, `JUMP_PORT`, `JUMP_USER`, `JUMP_PASS`) using the `--jump` CLI flag or when enabled by default. Direct routing can be enforced via `--no-jump`.
- Automated SSH `known_hosts` remediation in `lib/known_hosts.sh` safely resolves host key mismatches on server re-creation or OS reinstall via targeted host entry removal and pre-scanning, preventing command hangs and verification lockouts.

---

## 2. Supported Target Environments

| Environment Profile | Target System | Domain & SSL Policy | Key Responsibilities |
| :--- | :--- | :--- | :--- |
| **`dev`** | VMware / Local Linux Machine | `DEV_DOMAIN` (from config) / `dev.localhost`<br/>Self-signed X.509 SAN certificate | Fast local iteration, Windows 11 browser integration, Dev CA export. |
| **`stage`** | Cloud Staging VPS | `STAGE_DOMAIN`<br/>Automated Let's Encrypt (`nginx-certbot`) | Pre-production testing, external reverse proxy, multi-host monitoring. |
| **`prod`** | Cloud Production VPS | `PROD_DOMAIN`<br/>Automated Let's Encrypt | Mission-critical production services, HA, automated failover. |

---

## 3. Core Out-of-the-Box Architectural Features

1. **Observability Pipeline**:
   - Logflare Analytics (`analytics`), Vector Log Collector (`vector`), and Supabase Studio Log Explorer enabled out of the box.
2. **Edge Proxy & TLS Encryption**:
   - Nginx edge proxy with automated TLS termination. Dev environment uses SAN certificates covering hostname, IP, and localhost domains. Stage/Prod environments leverage Let's Encrypt HTTP-01 challenges.
3. **Non-Superuser Studio Security Model**:
   - Studio and Meta services connect using the unprivileged `postgres` role.
   - Public schema relations, routines, and types are reassigned from `supabase_admin` to `postgres`. Read-only credentials are configured.
4. **Custom Responsive Email Templates**:
   - Branded HTML templates for user confirmation, recovery, invitation, magic link, and email change are served via internal Nginx (`http://nginx:8088/email-templates/`) and bound to GoTrue mailer variables.
5. **Storage S3 Protocol Gateway**:
   - S3-compatible protocol gateway enabled (`/storage/v1/s3`) with SigV4 authentication.
6. **Windows 11 Studio Integration**:
   - Full support for Windows 11 developers: `hosts --windows` helper, PowerShell `Manage-HostsFile.ps1`, Dev CA certificate export, and `--studio-credentials` flag.
7. **Autonomous Docker Perimeter Isolation (`DOCKER-USER`) & Port Conflict Guard**:
   - [`lib/docker_perimeter.sh`](lib/docker_perimeter.sh) isolates published container ports (PostgreSQL `5432`, Supavisor `6543`, Kong/Envoy `8000`) from WAN access via `DOCKER-USER` (enabling `net.ipv4.ip_forward=1` and persisting rules via the host-firewall-neutral systemd oneshot unit `supabase-docker-perimeter.service` invoking `/usr/local/sbin/supabase-docker-perimeter.sh`, never installing `iptables-persistent`/`netfilter-persistent`) while remaining strictly neutral to host firewalls (`INPUT`, `OUTPUT`, UFW, firewalld, SSH, fail2ban).
   - [`lib/port_guard.sh`](lib/port_guard.sh) checks target `HTTP_PORT` / `HTTPS_PORT` availability before `docker compose up`, honoring `PORT_CONFLICT_POLICY` (`"fail"` host-neutral default or opt-in `"stop-host-nginx"`).
8. **100% Standalone Autonomy**:
   - Designed as a self-contained, autonomous Supabase deployment engine that runs cleanly on any standard Linux host (bare or pre-hardened) with zero dependencies on external orchestration or monitoring projects.

---

## 4. Documentation & Linguistic Standards

- **English Mandatory**: All code, shell scripts, Python services, PowerShell modules, commit messages, and primary documentation (`README.md`, `docs/*`, `.agents/*`) MUST be written in professional English.
- **Russian Exclusively Permitted**: Russian is permitted ONLY in `README_RU.md` and chat explanations to the user.
- **Portable Relative Links**: Always use portable relative repository Markdown links when referencing files and code symbols (e.g. [`bin/supabase-stack`](bin/supabase-stack)), never machine-specific absolute `file://` URIs.
- **Mandatory Documentation Synchronization**: Every modification to the codebase (CLI commands, flags, configuration options, scripts, or operational workflows) MUST immediately be documented in both [`README.md`](README.md) and [`README_RU.md`](README_RU.md). Documentation must always accurately reflect the codebase.
- **Pre-Commit Documentation Verification**: Prior to creating any git commit—especially into `develop`—documentation synchronization and secret hygiene MUST be verified using:
  ```bash
  bash .agents/scripts/check-readme-sync.sh --pre-commit
  ```

---

## 5. Agent Customization Directory Layout

This project implements the official Antigravity customization structure under [`.agents/`](.agents):

```text
.agents/
├── AGENTS.md                 # Rules applicable within the agent customization catalog
├── rules/                    # Modular constraint rules (YAML frontmatter)
│   ├── upstream-invariance.md
│   ├── zero-hardcoded-config.md
│   ├── anti-hang-timeouts.md
│   ├── backup-invariant.md
│   ├── modular-architecture.md
│   ├── secret-masking.md
│   ├── network-routing.md
│   ├── studio-security.md
│   ├── mcp-security.md
│   ├── readme-sync-invariant.md
│   ├── multi-distro-support.md
│   ├── tri-branch-workflow.md
│   └── lifecycle-hooks-safety.md
├── skills/                   # Reusable engineering and operational workflows
│   ├── deploy-environment/   # Multi-tier provisioning & deployment
│   ├── verify-stack/         # Health probes & end-to-end integration tests
│   ├── manage-secrets/       # Secret generation, masking & JWT/API key rotation
│   ├── studio-windows-access/# Windows 11 browser integration & hosts management
│   └── secure-mcp/           # Secure Model Context Protocol tunneling & config
├── agents/                   # Custom specialized subagents
│   ├── supabase-architect.md # Systems topology & Compose overlays advisor
│   ├── deployment-verifier.md# Endpoint verification & health probe executor
│   └── security-auditor.md   # Security, secret masking & compliance auditor
├── hooks.json                # PreToolUse, PostToolUse and Stop lifecycle event hooks
├── mcp_config.json           # Workspace Model Context Protocol server definitions
├── scripts/                  # Automated helper & audit scripts
│   ├── audit-secrets.sh
│   ├── check-readme-sync.sh
│   ├── post-tool-audit.sh
│   └── pre-tool-audit.sh
└── plugins/                  # Workspace bundled plugins
    └── supabase-stack-ops/
        └── plugin.json
```
