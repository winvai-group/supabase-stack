---
trigger: model_decision
description: "Model Context Protocol (MCP) security architecture, out-of-the-box defaults, and loopback SSH tunneling standards."
---

# Supabase Stack Model Context Protocol (MCP) Security Invariant

## 1. Out-of-the-Box Default Invariant ("Disabled by Default")
- The default state of MCP across all environments MUST strictly be `MCP_MODE="disabled"` in configuration templates (`config/supabase-stack.conf.example`).
- When disabled, Envoy reverse proxy enforces strict RBAC denial (`deny_all`), returning `403 Forbidden` on `/mcp`.
- The database role `supabase_read_only_user` MUST have its password cleared (`PASSWORD NULL`) when MCP is disabled.

## 2. Absolute Prohibition of Direct WAN/Public Network Exposure
- Under no circumstances may `/mcp` be exposed directly to the public internet, LAN, or WAN over plain HTTP or HTTPS without authentication.
- Upstream Supabase Studio lacks built-in PAT/JWT authentication for MCP endpoints. Exposing this path externally allows unauthenticated arbitrary SQL execution and data exfiltration.
- Edge reverse proxies (Nginx/Envoy) MUST reject all external ingress to `/mcp` with `403 Forbidden` (`RBAC: access denied`).

## 3. Official Standard: Loopback SSH Tunneling
- The ONLY authorized pattern for connecting AI assistants (Google Antigravity, Cursor, Claude Desktop) to self-hosted Supabase Studio MCP is **encrypted SSH tunneling to localhost loopback**.
- On the target host, `api-gw` (Envoy) is bound to `127.0.0.1:8000`.
- Envoy RBAC policy `allow_local` permits traffic strictly from `127.0.0.1` and the internal Docker bridge gateway IP.
- Clients connect via local loopback endpoints (`http://127.0.0.1:<PORT>/mcp`).

## 4. Environment Port Segregation & Non-Superuser Role
- To prevent port collisions when tunneling to multiple environments concurrently:
  - **DEV**: `127.0.0.1:8000` (default)
  - **STAGE**: `127.0.0.1:8001` (default)
  - **PROD**: `127.0.0.1:8002` (default)
- Database connections from MCP MUST authenticate strictly as the unprivileged `supabase_read_only_user` with read-only transaction limits, NEVER as superusers (`supabase_admin` or `postgres`).

## 5. Lifecycle Management & Ephemeral Credential Safety
- SSH tunnel operations (`mcp-tunnel`, `mcp-tunnel stop`, `mcp-tunnel-stop`) must support ephemeral AskPass helpers for password-authenticated hosts.
- AskPass temporary files must be removed immediately upon daemon fork (`-d`) or trapped on interruption (`Ctrl+C` / `SIGINT`).
