# Supabase Stack System Architecture

This document provides a comprehensive technical overview of the **Supabase Stack** self-hosting deployment architecture, detailing the control plane, data plane, security boundaries, and multi-tier environment specifications.

---

## 1. System Topology & Architectural Layers

The architecture is cleanly decoupled into two distinct planes:
1. **Control Plane (Orchestrator)**: Local command-line interface (`bin/supabase-stack`) that prepares configurations, generates cryptographically strong keys, orchestrates remote machines via non-blocking SSH, intercepts and masks credentials, and executes automated verification sweeps.
2. **Data Plane (Target Environments)**: Running instances on remote or local virtualized machines hosting Docker Compose containers for all core Supabase services, edge proxies, and logging pipelines.

```mermaid
flowchart TD
    subgraph "Control Plane (Workstation / CI Runner)"
        CLI["bin/supabase-stack"]
        CFG["config/supabase-stack.conf"]
        LIB["lib/*.sh (Modular Libraries)"]
        AGENTS[".agents/ (Rules, Skills, Subagents)"]
    end

    subgraph "Jump Machine (Optional Bastion / Egress Gateway)"
        JUMP["STAGE_JUMP_HOST<br/>(Jump / Bastion Gateway)"]
    end

    subgraph "Dev Target (Local VM / Dedicated Host)"
        DEV_PROXY["Nginx Edge Proxy (SSL SAN: 443)"]
        DEV_KONG["Kong API Gateway (8000)"]
        DEV_STUDIO["Supabase Studio (3000)"]
        DEV_PG["PostgreSQL 17 (5432)"]
        DEV_SERVICES["GoTrue / PostgREST / Realtime / Storage"]
        DEV_OBS["Vector -> Logflare"]
    end

    subgraph "Stage Target (Cloud Staging VPS)"
        STAGE_PROXY["Nginx Edge Proxy (Let's Encrypt: 443)"]
        STAGE_KONG["Kong API Gateway"]
        STAGE_STUDIO["Supabase Studio"]
        STAGE_PG["PostgreSQL 17"]
        STAGE_SERVICES["GoTrue / PostgREST / Realtime / Storage"]
        STAGE_OBS["Vector -> Logflare"]
        STAGE_HARDEN["UFW (3 Ports) + DOCKER-USER Isolation"]
        STAGE_MON["VictoriaMetrics + Watchdog TG Bot"]
    end

    CLI -->|Direct Subnet / Host| DEV_PROXY
    CLI -.->|Optional Jump Proxy| JUMP
    JUMP -.->|SSH| STAGE_PROXY
    CLI -->|Direct SSH / Proxy| STAGE_PROXY
```

---

## 2. Upstream Invariance & Custom Overlays

To guarantee seamless upgrades from upstream releases while preventing maintainability drift:
- All official scripts in `supabase-master/docker/*` are treated as **strictly read-only**.
- All project-specific service configurations and custom extensions are merged via `overlays/docker-compose.custom.yml`.
- The orchestrator dynamically builds the compose command using:
  ```bash
  docker compose -f docker-compose.yml -f docker-compose.custom.yml ...
  ```

### Custom Overlay Services
- **Nginx Reverse Proxy & TLS Termination**: Handles public traffic on ports 80/443, routing traffic to Kong, Studio, and email template endpoints.
- **Logflare Analytics & Vector Pipeline**: Vector collects container and syslog data, forwarding structured events to Logflare for Studio's Log Explorer.
- **Internal Email Templates Provider**: Nginx serves responsive HTML email templates internally to GoTrue on `http://nginx:8088/email-templates/`.
- **VictoriaMetrics & Exporters**: Prometheus-compatible metrics collector gathering host and container stats.

---

## 3. Security Architecture & Invariants

### 3.1 Non-Superuser Studio Model
In accordance with official Supabase production security recommendations:
- Supabase Studio and Meta services connect exclusively via the `postgres` role.
- All database objects in the `public` schema (tables, views, routines, sequences, types) are reassigned from `supabase_admin` to `postgres`.
- A restricted `supabase_read_only_user` role is provisioned for external read-only queries and analytics.

### 3.2 Real-Time Secret Masking
During deployment (`setup`) and key generation (`generate-keys`, `rotate-new-api-keys`), secrets are intercepted by a stream filter in `lib/mask.sh`:
```text
JWT_SECRET=**************** [MASKED]
ANON_KEY=**************** [MASKED]
SERVICE_ROLE_KEY=**************** [MASKED]
POSTGRES_PASSWORD=**************** [MASKED]
```

### 3.3 Standalone Perimeter Hardening
- **Port Minimization**: Only 3 ports are permitted publicly: SSH (`22222`), HTTP (`80`), HTTPS (`443`).
- **`DOCKER-USER` Isolation**: An iptables rule chain prevents Docker from publishing internal container ports (e.g. `5432`, `8000`, `3000`) directly to external network interfaces.
- **Fail2ban**: Automated IP banning on repeated SSH or HTTP authentication failures.

---

## 4. Multi-Tier Environments

### 4.1 Development (`dev`)
- **Host**: Local virtual machine or workstation (`DEV_HOST` in `config/supabase-stack.conf`).
- **Domain**: Configured via `DEV_DOMAIN` in `config/supabase-stack.conf` (e.g. `<DEV_DOMAIN>`) / `dev.localhost`.
- **TLS Mode**: Custom X.509 Root CA and SAN leaf certificates covering target IP, hostname, and domains.
- **Windows 11 Integration**: PowerShell hosts file updater (`Manage-HostsFile.ps1`) and Dev Root CA export (`export-dev-ca`).

### 4.2 Staging (`stage`)
- **Host**: Cloud staging VPS (`STAGE_HOST` in `config/supabase-stack.conf`).
- **Routing**: Direct SSH or via jump host (`STAGE_JUMP_HOST` in `config/supabase-stack.conf`).
- **Domain**: `STAGE_DOMAIN` in `config/supabase-stack.conf`.
- **TLS Mode**: Automated Let's Encrypt certificates via `nginx-certbot`.
- **Monitoring**: VictoriaMetrics collector and interactive Telegram watchdog bot.

### 4.3 Production (`prod`)
- **Host**: Cloud production VPS (`PROD_HOST` in `config/supabase-stack.conf`).
- **Domain**: `PROD_DOMAIN` in `config/supabase-stack.conf`.
- **TLS Mode**: Automated Let's Encrypt certificates.
- **Email Relay**: Configured SMTP relay (`SMTP_*` in `config/supabase-stack.conf`).
