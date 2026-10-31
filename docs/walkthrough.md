# Walkthrough: Supabase Stack Self-Hosting Deployment Service

The **Supabase Stack** self-hosting deployment service has been built, tested, and validated. The system provides automated provisioning and lifecycle management across local development (VMware Ubuntu 26.04), cloud staging (VPS Ubuntu 24.04), and production cloud environments while keeping upstream vendor sources 100% immutable.

---

## 1. Key Accomplishments

### Architecture & Immutability
- Preserved all upstream vendor sources in `supabase-master/docker/*` completely untouched.
- Decomposed orchestrator logic into modular, single-responsibility libraries (< 200 lines each) in [`lib/`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib):
  - [`lib/common.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/common.sh): Strict error traps, colorized logging, millisecond-precision backups (`YYYYMMDD_HHMMSS_mmm`), explicit network timeouts.
  - [`lib/config.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/config.sh): Configuration loader and environment profile resolver (`dev`, `stage`, `prod`).
  - [`lib/ssh.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/ssh.sh): Non-blocking SSH/SCP abstraction with ephemeral `SSH_ASKPASS` and jump-host proxying (`-J test-2404@192.168.59.134`).
  - [`lib/docker.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/docker.sh): Upstream `run.sh` proxy forwarding all native commands and flags (`start`, `stop`, `restart`, `recreate`, `--except`, `status`, `logs`, `inspect`, `printenv`, `pull`, `config`, `compose-config`, `secrets`).
  - [`lib/ssl.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/ssl.sh): OpenSSL self-signed certificate generation with Subject Alternative Names (SAN) for dev, and automated Let's Encrypt for stage/prod.
  - [`lib/templates.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/templates.sh): Responsive email templates deployment and GoTrue internal HTTP provider integration.
  - [`lib/superuser.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/superuser.sh): Non-superuser access enforcer and public schema ownership reassigner.
  - [`lib/deploy.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/deploy.sh): Remote machine bootstrapper with automated IPv4 prioritization and online LVM disk expansion.
  - [`lib/verify.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/verify.sh): End-to-end service integration and health probe engine.
  - [`lib/hosts.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/hosts.sh): Developer workstation `/etc/hosts` helper.

### Unified Configuration & Git Hygiene
- Created [`config/supabase-stack.conf.example`](file:///home/antigravity/antigtavity-projects/supabase-stack/config/supabase-stack.conf.example) with safe documentation placeholders.
- Created active [`config/supabase-stack.conf`](file:///home/antigravity/antigtavity-projects/supabase-stack/config/supabase-stack.conf) (gitignored) containing user-specified host IPs, domains, and Google SMTP credentials.
- Configured [`.gitignore`](file:///home/antigravity/antigtavity-projects/supabase-stack/.gitignore) and [`.gitattributes`](file:///home/antigravity/antigtavity-projects/supabase-stack/.gitattributes) to prevent credential leakage.

### Out-of-the-Box Features
1. **Studio Non-Superuser Access**: Studio and Meta run with the non-superuser `postgres` role; database relations in `public` schema are reassigned from `supabase_admin` to `postgres` (0 objects owned by `supabase_admin`).
2. **Observability**: Logflare analytics, Vector log pipeline, and Studio Logs Explorer fully active.
3. **HTTPS & Nginx**: TLS termination with HTTP/2 and dashboard basic authentication configured out of the box.
4. **Custom Email Templates**: 5 responsive HTML templates (`confirmation`, `recovery`, `magic_link`, `invite`, `email_change`) served to GoTrue via internal HTTP.
5. **S3 Protocol Endpoint**: S3-compatible protocol gateway running at `/storage/v1/s3` with SigV4 support.

---

## 2. Validation & Verification Results

### Automated Unit & Integration Tests
Executed [`tests/run_all.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/tests/run_all.sh):
```text
==========================================================
 Starting Supabase Stack Automated Test Suite
==========================================================
=== Running CLI Interface Tests ===
Test 1: --help output... PASS
Test 2: --version output... PASS
Test 3: Unknown command error handling... PASS
All CLI tests passed successfully!

=== Running Configuration Tests ===
Test 1: Load active configuration... PASS
Test 2: Resolve 'dev' profile... PASS
Test 3: Resolve 'stage' profile... PASS
Test 4: Reject invalid environment... PASS
All configuration tests passed successfully!

=== Running SSL Certificate Generation Tests ===
Test 1: Generate self-signed SAN certificate... PASS
Test 2: Verify Subject Alternative Names (SAN)... PASS
Test 3: Verify Root CA and certificate validity... PASS
All SSL certificate tests passed successfully!

=== Running SSH Connectivity Tests ===
Testing Dev environment connection...
===> Testing connection to local@192.168.59.141 (Environment: dev)
[INFO] Connection successful!
Testing Stage VPS environment connection via Jump Host...
===> Testing connection to stage-user@95.174.95.249 (Environment: stage)
[INFO] Connection successful!
All SSH connectivity tests passed successfully!

==========================================================
 ALL TESTS PASSED SUCCESSFULLY! 
==========================================================
```

### Live Stack Health Verification: Dev (`supabase-stack -e dev verify`)
Ran automated integration probe on the live VMware Dev environment:
```text
=== 1. Container Status ===
SERVICE     STATUS                   PORTS
realtime    Up 2 hours (healthy)   
analytics   Up 2 hours (healthy)   
auth        Up 2 hours (healthy)   
db          Up 2 hours (healthy)   5432/tcp
functions   Up 2 hours (healthy)   
api-gw      Up 2 hours (healthy)   10000/tcp
imgproxy    Up 2 hours (healthy)   8080/tcp
meta        Up 2 hours (healthy)   8080/tcp
nginx       Up 2 hours             0.0.0.0:80->80/tcp, 0.0.0.0:443->443/tcp
supavisor   Up 2 hours (healthy)   0.0.0.0:5432->5432/tcp, 0.0.0.0:6543->6543/tcp
rest        Up 2 hours (healthy)   3000/tcp
storage     Up 2 hours (healthy)   5000/tcp
studio      Up 2 hours (healthy)   3000/tcp
vector      Up 2 hours (healthy)   

=== 2. Testing Endpoints via Nginx Reverse Proxy (HTTPS) ===
Supabase Studio (Authenticated HTTPS): HTTP 307
GoTrue Auth Service: OK (HTTP 200)
PostgREST API (OpenAPI Schema): HTTP 200
Storage S3 Protocol Endpoint (/storage/v1/s3): OK (HTTP 403 SigV4 Gate)

=== 3. Observability & Log Pipeline ===
Logflare Analytics (/health): HTTP 200
Vector Collector (/health): HTTP 200

=== 4. Custom Email Templates Provider ===
Custom Email Templates Provider: OK (Internal HTTP 8088 reachable)

=== 5. Database Non-Superuser Ownership Check ===
Objects in public schema owned by supabase_admin: 0
SUCCESS: Non-superuser model verified! Studio operates without superuser privileges.
```

### Live Stack Health Verification: Stage VPS (`supabase-stack -e stage verify`)
Ran automated integration probe on the cloud VPS Stage environment (`95.174.95.249`) via jump host:
```text
===> Running health verification for environment 'stage' on 95.174.95.249
=== 1. Container Status ===
SERVICE     STATUS                    PORTS
realtime    Up 25 minutes (healthy)   
analytics   Up 25 minutes (healthy)   
auth        Up 25 minutes (healthy)   
db          Up 25 minutes (healthy)   5432/tcp
functions   Up 25 minutes (healthy)   
api-gw      Up 25 minutes (healthy)   10000/tcp
imgproxy    Up 25 minutes (healthy)   8080/tcp
meta        Up 25 minutes (healthy)   8080/tcp
nginx       Up 2 minutes              0.0.0.0:80->80/tcp, 0.0.0.0:443->443/tcp
supavisor   Up 25 minutes (healthy)   0.0.0.0:5432->5432/tcp, 0.0.0.0:6543->6543/tcp
rest        Up 25 minutes (healthy)   3000/tcp
storage     Up 25 minutes (healthy)   5000/tcp
studio      Up 25 minutes (healthy)   3000/tcp
vector      Up 25 minutes (healthy)   

=== 2. Testing Endpoints via Nginx Reverse Proxy (HTTPS) ===
Supabase Studio (Authenticated HTTPS): HTTP 307
GoTrue Auth Service: OK (HTTP 200)
PostgREST API (OpenAPI Schema): HTTP 200
Storage S3 Protocol Endpoint (/storage/v1/s3): OK (HTTP 403 SigV4 Gate)

=== 3. Observability & Log Pipeline ===
Logflare Analytics (/health): HTTP 200
Vector Collector (/health): HTTP 200

=== 4. Custom Email Templates Provider ===
Custom Email Templates Provider: OK (Internal HTTP 8088 reachable)

=== 5. Database Non-Superuser Ownership Check ===
Objects in public schema owned by supabase_admin: 0
SUCCESS: Non-superuser model verified! Studio operates without superuser privileges.

=== 6. Supabase Studio MCP Server (/mcp) ===
Studio MCP Server: OK (Initialized successfully over HTTPS)
```

> [!TIP]
> **Stage Let's Encrypt Production SSL Verified**:
> Ingress on ports 80 and 443 was opened in the cloud security group. The stack successfully requested and received a genuine **Let's Encrypt production certificate** (`issuer: Let's Encrypt / YE2`) for `stage.winvai.ru` expiring in 90 days.
> - Certificate path: `/etc/letsencrypt/live/stage.winvai.ru/fullchain.pem`
> - Auto-renewal: Active via `jonasal/nginx-certbot` daemon loop.
> - Trusted HTTPS: Verified with standard root trust store (`curl -sI https://stage.winvai.ru/`).

### Supabase Studio MCP Server Integration (`/mcp`)
The Stage stack exposes the native Supabase Model Context Protocol (MCP) server over HTTPS for AI coding assistants and IDEs:
- **Server Endpoint**: `https://stage.winvai.ru/mcp?features=docs%2Cdatabase%2Cdebugging%2Cdevelopment`
- **Protocol**: JSON-RPC 2.0 / SSE stream transport
- **Available Tools Tested & Verified**:
  - `list_tables`: Verified query against public schema.
  - `list_extensions`: Verified 78 PostgreSQL extensions listed.
  - `get_project_url`: Verified returning `https://stage.winvai.ru`.
  - `get_publishable_keys`: Verified returning `sb_publishable_...` key.
  - `query_logs`: Verified custom read-only BigQuery SQL querying Logflare/Vector pipeline (`edge_logs`).
  - `execute_sql`: Verified executing raw SQL query against PostgreSQL 17.
- **Architectural Enhancements**:
  - Unblocked Envoy reverse-proxy RBAC filter for `/mcp` and `/api/mcp` routes.
  - Assigned password to `supabase_read_only_user` role in PostgreSQL matching `POSTGRES_PASSWORD` as required by Studio MCP read-only operations.

---

## 3. Bilingual Documentation
- Canonical English documentation: [`README.md`](file:///home/antigravity/antigtavity-projects/supabase-stack/README.md)
- Complete Russian documentation with table of contents: [`README_RU.md`](file:///home/antigravity/antigtavity-projects/supabase-stack/README_RU.md)
