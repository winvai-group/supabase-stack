---
name: secure-mcp
description: "Configures, tunnels, inspects, and safely connects AI clients (Google Antigravity, Cursor, Claude) to self-hosted Supabase Studio Model Context Protocol (MCP) servers."
---

# Secure MCP Operations Runbook

This skill guides engineers and agents in managing Model Context Protocol (MCP) connections safely following official Supabase self-hosting standards.

## 1. Inspect Active MCP Security Status
Verify whether the target host has MCP enabled or disabled:
```bash
./bin/supabase-stack mcp-status <dev|stage|prod>
```
Expected statuses:
- **`DISABLED`**: Envoy RBAC `deny_all` is enforced; external and local access blocked.
- **`ACTIVE (ssh-tunnel)`**: Envoy RBAC `allow_local` allows loopback `127.0.0.1` and Docker gateway.

## 2. Enable Secure MCP Mode
In `config/supabase-stack.conf`, set:
```bash
MCP_MODE="ssh-tunnel"
```
Apply the configuration and restart the gateway:
```bash
./bin/supabase-stack -e <env> restart api-gw
```

## 3. SSH Tunnel Lifecycle

### Start Foreground Tunnel (interactive)
```bash
./bin/supabase-stack mcp-tunnel <dev|stage|prod>
```

### Start Background Daemon Tunnel
```bash
./bin/supabase-stack mcp-tunnel <dev|stage|prod> -d
```
Default port routing:
- `dev`   -> `http://127.0.0.1:8000`
- `stage` -> `http://127.0.0.1:8001`
- `prod`  -> `http://127.0.0.1:8002`

### Stop Background Tunnel
```bash
./bin/supabase-stack mcp-tunnel stop <dev|stage|prod>
# Or via alias:
./bin/supabase-stack mcp-tunnel-stop <dev|stage|prod>
```

## 4. AI Client Configuration (Google Antigravity)
Generate copy-pasteable JSON configuration:
```bash
./bin/supabase-stack mcp-config <dev|stage|prod>
```
The output provides two variants for `.agents/mcp_config.json`:
1. **Read-Only Mode** (`read_only=true`): Safe mode hiding DDL tools (`apply_migration`) and enforcing PostgreSQL read-only transactions.
2. **Read-Write Mode**: Full access mode permitting schema migrations and table alterations.

## 5. Verification Probes (JSON-RPC Protocol)
To verify endpoint responsiveness over the active tunnel:
```bash
# Handshake Initialize:
curl --max-time 5 -s -i -X POST "http://127.0.0.1:8000/mcp?read_only=true" \
  -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  -d '{"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "test", "version": "1.0.0"}}}'

# List Available Tools:
curl --max-time 5 -s -X POST "http://127.0.0.1:8000/mcp?read_only=true" \
  -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  -d '{"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}}'
```
