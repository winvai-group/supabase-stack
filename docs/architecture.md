# Supabase Stack System Architecture

This document provides a comprehensive technical overview of the **Supabase Stack** autonomous self-hosting deployment architecture, detailing the three-module infrastructure ecosystem, control plane, data plane, and security boundaries.

---

## 1. Three-Module Infrastructure Ecosystem

The infrastructure is decomposed into three independent, autonomous, and interoperable modules that work in any combination (all three together, any pair, or standalone on a clean Linux server):

1. **Host Hardening & Provisioning (`my-server-2`)**: CIS OS hardening, user management, SSH port/key migration, host firewalls (UFW/firewalld), DoH (`dnscrypt-proxy`), and security auditing.
2. **Self-Hosted Supabase Engine (`supabase-stack`)**: Container orchestration, Docker Engine & Compose provisioning, real-time secret masking, SSL (Local CA / Let's Encrypt), custom email templates, non-superuser Studio, MCP isolation, and **autonomous Docker container perimeter isolation (`DOCKER-USER`)**.
3. **Infrastructure Monitoring (`server-monitoring`)**: VictoriaMetrics TSDB, Prometheus Node Exporter, container/security metric exporters, and autonomous Telegram watchdog/bot.

---

## 2. System Topology & Architectural Layers

The `supabase-stack` architecture is cleanly decoupled into two distinct planes:
1. **Control Plane (Orchestrator)**: Local command-line interface (`bin/supabase-stack`) that prepares configurations, generates cryptographically strong keys, orchestrates remote machines via non-blocking SSH, manages centralized Jump Host routing, automatically remediates SSH `known_hosts` discrepancies on server re-creation, intercepts and masks credentials, and executes automated verification sweeps.
2. **Data Plane (Target Environments)**: Running instances across local development (virtualized or bare-metal Linux), cloud staging, and cloud production environments hosting Docker Compose containers for all core Supabase services, edge proxies, and logging pipelines.

```mermaid
flowchart TD
    subgraph "Control Plane (Workstation / CI Runner)"
        CLI["bin/supabase-stack"]
        CFG["config/supabase-stack.conf"]
        LIB["lib/*.sh (Modular Libraries)"]
        KH["lib/known_hosts.sh (Auto-Remediation)"]
        AGENTS[".agents/ (Rules, Skills, Subagents)"]
    end

    subgraph "Jump Host (Centralized Optional Bastion)"
        JUMP["JUMP_HOST / Bastion Gateway<br/>(Activated via --jump)"]
    end

    subgraph "Dev Target (Local VM / Dedicated Host)"
        DEV_PROXY["Nginx Edge Proxy (SSL SAN: 443)"]
        DEV_KONG["Kong API Gateway (8000)"]
        DEV_STUDIO["Supabase Studio (3000)"]
        DEV_PG["PostgreSQL 17 (5432)"]
        DEV_SERVICES["GoTrue / PostgREST / Realtime / Storage"]
        DEV_OBS["Vector -> Logflare"]
        DEV_PERIM["DOCKER-USER Perimeter Isolation"]
    end

    subgraph "Stage Target (Cloud Staging VPS)"
        STAGE_PROXY["Nginx Edge Proxy (Let's Encrypt: 443)"]
        STAGE_KONG["Kong API Gateway"]
        STAGE_STUDIO["Supabase Studio"]
        STAGE_PG["PostgreSQL 17"]
        STAGE_SERVICES["GoTrue / PostgREST / Realtime / Storage"]
        STAGE_OBS["Vector -> Logflare"]
        STAGE_PERIM["DOCKER-USER Perimeter Isolation"]
    end

    subgraph "Prod Target (Cloud Production VPS)"
        PROD_PROXY["Nginx Edge Proxy (Let's Encrypt: 443)"]
        PROD_KONG["Kong API Gateway"]
        PROD_STUDIO["Supabase Studio"]
        PROD_PG["PostgreSQL 17"]
        PROD_SERVICES["GoTrue / PostgREST / Realtime / Storage"]
        PROD_OBS["Vector -> Logflare"]
        PROD_PERIM["DOCKER-USER Perimeter Isolation"]
        PROD_SMTP["SMTP Relay (GoTrue)"]
    end

    CLI -->|Direct Connection| DEV_PROXY
    CLI -->|Direct Connection| STAGE_PROXY
    CLI -->|Direct Connection| PROD_PROXY

    CLI -.->|--jump| JUMP
    JUMP -.->|ProxyJump SSH| STAGE_PROXY
    JUMP -.->|ProxyJump SSH| PROD_PROXY
    JUMP -.->|ProxyJump SSH| DEV_PROXY
```

---

## 3. Upstream Invariance & Custom Overlays

To guarantee seamless upgrades from upstream releases while preventing maintainability drift:
- All official scripts in `supabase-master/docker/*` are treated as **strictly read-only**.
- All project-specific service configurations and custom extensions are merged via `overlays/docker-compose.custom.yml` and `overlays/docker-compose.mcp.yml`.
- The orchestrator dynamically builds the compose command using:
  ```bash
  docker compose -f docker-compose.yml -f docker-compose.custom.yml ...
  ```

### Custom Overlay Services
- **Nginx Reverse Proxy & TLS Termination**: Handles public traffic on ports 80/443, routing traffic to Kong, Studio, and email template endpoints.
- **Logflare Analytics & Vector Pipeline**: Vector collects container and syslog data, forwarding structured events to Logflare for Studio's Log Explorer.
- **Internal Email Templates Provider**: Nginx serves responsive HTML email templates internally to GoTrue on `http://nginx:8088/email-templates/`.

---

## 4. Security Architecture & Invariants

### 4.1 Autonomous Docker Perimeter Isolation (`DOCKER-USER`)
Docker's `PREROUTING` NAT rules bypass host firewalls (UFW/firewalld) for published container ports (PostgreSQL `5432`, Supavisor `6543`, Kong/Envoy `8000`). `lib/docker_perimeter.sh` autonomously secures container ingress:
- Enables `net.ipv4.ip_forward=1` in `/etc/sysctl.d/99-supabase-stack.conf`.
- Links `FORWARD` to `DOCKER-USER` and allows `ESTABLISHED,RELATED`, `127.0.0.1/32`, and RFC1918 private networks (`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`).
- Allows external WAN traffic strictly to `HTTP_PORT` (default `80`) and `HTTPS_PORT` (default `443` TCP/UDP), dropping all other external container ingress (`-j DROP`).
- Strictly neutral to host firewalls: never modifies `INPUT`, SSH, fail2ban, UFW, or firewalld.

### 4.2 Non-Superuser Studio Model
In accordance with official Supabase production security recommendations:
- Supabase Studio and Meta services connect exclusively via the `postgres` role.
- All database objects in the `public` schema (tables, views, routines, sequences, types) are reassigned from `supabase_admin` to `postgres`.
- A restricted `supabase_read_only_user` role is provisioned for external read-only queries and analytics.

### 4.3 Real-Time Secret Masking
During deployment (`setup`) and key generation (`generate-keys`, `rotate-new-api-keys`), secrets are intercepted by a stream filter in `lib/mask.sh`:
```text
JWT_SECRET=**************** [MASKED]
ANON_KEY=**************** [MASKED]
SERVICE_ROLE_KEY=**************** [MASKED]
POSTGRES_PASSWORD=**************** [MASKED]
```

---

## 5. Multi-Tier Environments

All three target environments (`dev`, `stage`, and `prod`) receive equal architectural consideration and full lifecycle support:

### 5.1 Development (`dev`)
- **Host**: Local virtual machine or workstation (`DEV_HOST` in `config/supabase-stack.conf`).
- **Domain**: Configured via `DEV_DOMAIN` in `config/supabase-stack.conf` (e.g. `<DEV_DOMAIN>`) / `dev.localhost`.
- **TLS Mode**: Custom X.509 Root CA and SAN leaf certificates covering target IP, hostname, and domains.
- **Windows 11 Integration**: Automated PowerShell hosts file manager (`scripts/Manage-HostsFile.ps1`) and Dev Root CA export (`export-dev-ca`).
- **Optimization**: Local container image caching (`cache/images/`) for rapid offline and clean-state redeployments.

### 5.2 Staging (`stage`)
- **Host**: Cloud staging VPS (`STAGE_HOST` in `config/supabase-stack.conf`).
- **Routing**: Direct SSH or via centralized jump host (`--jump`).
- **Domain**: `STAGE_DOMAIN` in `config/supabase-stack.conf`.
- **TLS Mode**: Automated Let's Encrypt certificates via `nginx-certbot` HTTP-01 challenge.
- **Certificate Caching**: Local caching (`cache/certs/stage/`) to prevent ACME rate limits (`too many certificates issued`).
- **Perimeter Isolation**: Autonomous `DOCKER-USER` netfilter chain protecting published container ports.

### 5.3 Production (`prod`)
- **Host**: Cloud production VPS (`PROD_HOST` in `config/supabase-stack.conf`).
- **Routing**: Direct SSH or via centralized jump host (`--jump`).
- **Domain**: `PROD_DOMAIN` in `config/supabase-stack.conf`.
- **TLS Mode**: Automated Let's Encrypt certificates via `nginx-certbot` HTTP-01 challenge with strict HSTS.
- **Certificate Caching**: Local caching (`cache/certs/prod/`) to prevent ACME rate limits on disaster recovery.
- **Perimeter Isolation**: Autonomous `DOCKER-USER` netfilter chain protecting published container ports.
- **Email Relay**: Configured production SMTP relay (`SMTP_*` in `config/supabase-stack.conf`) with TLS authentication for transactional emails (signups, password recovery, magic links).
