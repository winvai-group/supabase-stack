---
name: verify-stack
description: Executes comprehensive end-to-end health checks, API endpoint verification, SSL certificate inspection, and logging pipeline validation for Supabase Stack.
---

# Verify Stack Skill

Use this skill when auditing or confirming that a deployed Supabase Stack instance is fully operational across all core services, edge proxies, and background pipelines.

## Verification Protocol

Execute the full verification engine:
```bash
./bin/supabase-stack -e <dev|stage|prod> verify
```

## Inspected Capabilities

The verification suite evaluates 6 core out-of-the-box features:

1. **Edge Proxy & TLS Encryption**:
   - Checks HTTPS connectivity on port 443.
   - Dev: Validates X.509 Subject Alternative Names (SAN) matching hostname, IP, and local domains.
   - Stage/Prod: Validates unexpired Let's Encrypt certificate validity.

2. **Supabase Studio & Non-Superuser Access**:
   - Queries Studio UI endpoint (`/`) expecting HTTP 200/302.
   - Verifies that Studio connects using the unprivileged `postgres` role.
   - Verifies public schema ownership in PostgreSQL.

3. **API & Authentication Services**:
   - PostgREST REST API: `GET /rest/v1/` expecting HTTP 200 or 401 with valid JSON response.
   - GoTrue Auth: `GET /auth/v1/health` expecting `{"version": ...}`.

4. **Storage S3 Protocol Gateway**:
   - Queries `/storage/v1/s3` verifying S3 SigV4 gateway readiness.

5. **Observability Pipeline**:
   - Queries Logflare Analytics and Vector log collector services.
   - Verifies internal Nginx custom email template distribution endpoint (`/email-templates/`).

6. **Autonomous Docker Perimeter Isolation (`DOCKER-USER`)**:
   - Verifies `net.ipv4.ip_forward=1`, `FORWARD -> DOCKER-USER` jump, HTTP/HTTPS allow rules, and trailing `DROP` policy without touching host `INPUT` rules.
