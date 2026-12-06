# Security Policy

## Supported Versions

Only the latest release on the `main` branch and active integration on `stage` / `develop` are supported with security updates.

## Core Security Invariants

1. **Zero Secret Leakage**:
   - Real credentials, private keys, and environment configurations MUST reside strictly in git-ignored files (`config/supabase-stack.conf`, `config/.secret_signatures`, `.env`).
   - Setup and key rotation console outputs are masked in real time (`**************** [MASKED]`) via [`lib/mask.sh`](lib/mask.sh).
2. **Autonomous Docker Perimeter Isolation (`DOCKER-USER`)**:
   - [`lib/docker_perimeter.sh`](lib/docker_perimeter.sh) restricts external container ingress solely to `HTTP_PORT` and `HTTPS_PORT`, dropping direct external access to internal ports (`5432`, `6543`, `8000`) while remaining neutral to host firewalls (`INPUT`, UFW, firewalld).
3. **Non-Superuser Studio Model**:
   - Supabase Studio and Postgres-Meta operate under the standard `postgres` role rather than `supabase_admin`, enforced via [`lib/superuser.sh`](lib/superuser.sh).
4. **Model Context Protocol (MCP) Isolation**:
   - Disabled out-of-the-box (`MCP_MODE="disabled"`, Envoy RBAC `DENY`). Opt-in `ssh-tunnel` mode binds `api-gw` strictly to `127.0.0.1` and blocks public `/mcp` traffic.
5. **Least-Privilege Docker Socket**:
   - Target deployment grants Docker access via `docker` group membership (`0660`), never world-writable permissions.

## Reporting a Vulnerability

If you discover a security vulnerability in **Supabase Stack**:

1. **Do NOT open a public GitHub issue.**
2. Report it privately using GitHub Security Advisories (**Security -> Advisories -> Report a vulnerability**) or contact the repository maintainers directly.
3. Include reproduction steps, affected component/script, and potential impact. We aim to acknowledge reports within 48 hours.
