# Walkthrough: Supabase Stack Self-Hosting Deployment Service

The **Supabase Stack** self-hosting deployment service has been built, tested, enhanced, and validated across freshly reset environments. The service provides automated provisioning and lifecycle management across local development (VMware Ubuntu 26.04), cloud staging (VPS Ubuntu 24.04), and production cloud environments while keeping upstream vendor sources 100% immutable.

---

## 1. Key Accomplishments

### Architecture & Immutability
- Preserved all upstream vendor sources in `supabase-master/docker/*` completely untouched.
- Modular, single-responsibility libraries (< 300 lines each) in [`lib/`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib):
  - [`lib/common.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/common.sh): Strict error traps, colorized logging, millisecond-precision backups (`YYYYMMDD_HHMMSS_mmm`), explicit network timeouts.
  - [`lib/config.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/config.sh): Configuration loader and environment profile resolver (`dev`, `stage`, `prod`).
  - [`lib/ssh.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/ssh.sh): Non-blocking SSH/SCP abstraction with ephemeral `SSH_ASKPASS`, Base64-encoded sudo execution, and jump-host proxying (`-J test-2404@192.168.59.134`).
  - [`lib/docker.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/docker.sh): Docker Compose abstraction and container inspection.
  - [`lib/ssl.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/ssl.sh): OpenSSL self-signed certificate generation with Subject Alternative Names (SAN) for dev, and automated Let's Encrypt for stage/prod.
  - [`lib/templates.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/templates.sh): Responsive email templates deployment and GoTrue internal HTTP provider integration.
  - [`lib/superuser.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/superuser.sh): Non-superuser access enforcer and public schema ownership reassigner.
  - [`lib/mask.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/mask.sh): Real-time secret masking filter replacing passwords, tokens, and keys with `**************** [MASKED]`.
  - [`lib/upstream.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/upstream.sh): Upstream Docker script and utility flag dispatcher (`setup.sh`, `run.sh`, `update.sh`, `reset.sh`, `generate-keys.sh`, `add-new-auth-keys.sh`, `rotate-new-api-keys.sh`, `upgrade-pg17.sh`, `db-passwd.sh`, `reassign-owner.sh`).
  - [`lib/studio.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/studio.sh): Studio credentials extractor and Windows 11 browser access helpers.
  - [`lib/deploy.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/deploy.sh): Remote machine bootstrapper with automated IPv4 prioritization, DNS optimization, and online LVM disk expansion.
  - [`lib/verify.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/verify.sh): End-to-end service integration and health probe engine.
  - [`lib/hosts.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/hosts.sh): Developer workstation `/etc/hosts` & Windows 11 `hosts` helper.

### Zero Secret Exposure (Masking)
During `setup`, `generate-keys`, `add-new-auth-keys`, and `rotate-new-api-keys`, all credentials output to the terminal are intercepted and masked:
```text
JWT_SECRET=**************** [MASKED]
ANON_KEY=**************** [MASKED]
SERVICE_ROLE_KEY=**************** [MASKED]
POSTGRES_PASSWORD=**************** [MASKED]
DASHBOARD_PASSWORD=**************** [MASKED]
SUPABASE_PUBLISHABLE_KEY=**************** [MASKED]
SUPABASE_SECRET_KEY=**************** [MASKED]
```

### Windows 11 Studio Integration & Credentials Retrieval
- Added global CLI flag `-s, --studio-credentials` (and command `studio-credentials`) returning the target environment's Studio URL, username, and password.
- Added `hosts --windows` printing exact `C:\Windows\System32\drivers\etc\hosts` mapping and an automated PowerShell one-liner.
- Added `export-dev-ca` exporting the Dev Root CA certificate for one-click installation into the Windows 11 Trusted Root store.

---

## 2. Validation & Verification Results

### Automated Test Suite (`tests/run_all.sh`)
```text
==========================================================
 Starting Supabase Stack Automated Test Suite
==========================================================
=== Running CLI Interface Tests ===
Test 1: --help output... PASS
Test 2: --version output... PASS
Test 3: Unknown command error handling... PASS
Test 4: hosts --windows output... PASS
Test 5: Upstream commands documented in help... PASS
All CLI tests passed successfully!

=== Running Secret Masking Tests ===
All secret masking tests passed successfully!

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
```text
=== 1. Container Status ===
SERVICE     STATUS                    PORTS
realtime    Up 13 minutes (healthy)   
analytics   Up 13 minutes (healthy)   
auth        Up 12 minutes (healthy)   
db          Up 13 minutes (healthy)   5432/tcp
functions   Up 12 minutes (healthy)   
api-gw      Up 12 minutes (healthy)   10000/tcp
imgproxy    Up 13 minutes (healthy)   8080/tcp
meta        Up 13 minutes (healthy)   8080/tcp
nginx       Up 12 minutes             0.0.0.0:80->80/tcp, 0.0.0.0:443->443/tcp
supavisor   Up 13 minutes (healthy)   0.0.0.0:5432->5432/tcp, 0.0.0.0:6543->6543/tcp
rest        Up 13 minutes (healthy)   3000/tcp
storage     Up 13 minutes (healthy)   5000/tcp
studio      Up 12 minutes (healthy)   3000/tcp
vector      Up 12 minutes (healthy)   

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

### Live Stack Health Verification: Stage VPS (`supabase-stack -e stage verify`)
```text
=== 1. Container Status ===
SERVICE     STATUS                        PORTS
realtime    Up 2 minutes (healthy)        
analytics   Up 2 minutes (healthy)        
auth        Up About a minute (healthy)   
db          Up 2 minutes (healthy)        5432/tcp
functions   Up About a minute (healthy)   
api-gw      Up 2 minutes (healthy)        10000/tcp
imgproxy    Up 2 minutes (healthy)        8080/tcp
meta        Up 2 minutes (healthy)        8080/tcp
nginx       Up About a minute             0.0.0.0:80->80/tcp, 0.0.0.0:443->443/tcp
supavisor   Up 2 minutes (healthy)        0.0.0.0:5432->5432/tcp, 0.0.0.0:6543->6543/tcp
rest        Up 2 minutes (healthy)        3000/tcp
storage     Up 2 minutes (healthy)        5000/tcp
studio      Up 2 minutes (healthy)        3000/tcp
vector      Up 2 minutes (healthy)        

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

### Studio Credentials Output Test
Dev:
```bash
$ ./supabase-stack.sh -e dev --studio-credentials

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

Stage:
```bash
$ ./supabase-stack.sh -e stage --studio-credentials

================================================================================
                    Supabase Studio Access & Credentials
================================================================================
Environment:    stage
Target Host:    95.174.95.249 (Port: 443 / HTTPS)
Studio URL:     https://stage.winvai.ru/
Username:       supabase
Password:       8559fdc2d915f7db13302b7e9d1c589c
================================================================================
```

---

## 3. Bilingual Documentation
- Canonical English documentation: [`README.md`](file:///home/antigravity/antigtavity-projects/supabase-stack/README.md)
- Complete Russian documentation with table of contents: [`README_RU.md`](file:///home/antigravity/antigtavity-projects/supabase-stack/README_RU.md)
- Canonical English agent prompt: [`prompt.md`](file:///home/antigravity/antigtavity-projects/supabase-stack/prompt.md)
- Russian agent prompt: [`prompt_ru.md`](file:///home/antigravity/antigtavity-projects/supabase-stack/prompt_ru.md)
