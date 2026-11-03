---
name: deploy-environment
description: Provisions, synchronizes, deploys, and restarts self-hosted Supabase Stack instances across dev, stage, and prod environments using bin/supabase-stack.
---

# Deploy Environment Skill

Use this skill when provisioning new host machines, deploying updates, or restarting running instances across local development (`dev`), cloud staging (`stage`), or cloud production (`prod`).

## Prerequisites
1. Ensure `config/supabase-stack.conf` exists and contains target host credentials, domains, and SSH parameters.
2. For `stage` and `prod`, verify jump host connectivity if configured (`STAGE_JUMP_HOST` / `PROD_JUMP_HOST`).
3. Verify target SSH key or password authentication is functioning.

## Deployment Workflow

### 1. Pre-Deployment Validation
Run non-destructive checks to ensure target host reachability:
```bash
./bin/supabase-stack -e <dev|stage|prod> test-ssh
```

### 2. Bootstrap & Remote Synchronization
Bootstrap remote machine prerequisites (Docker, Docker Compose, UFW, disk checks) and synchronize project files:
```bash
./bin/supabase-stack -e <env> setup
```
> [!NOTE]
> During `setup`, all generated secrets (passwords, JWT keys) are automatically masked in the terminal via `lib/mask.sh`.

### 3. Service Lifecycle Management
Control services using the wrapped upstream commands:
```bash
# Start all containers
./bin/supabase-stack -e <env> start

# Stop all containers
./bin/supabase-stack -e <env> stop

# Restart containers (optional: --except <service>)
./bin/supabase-stack -e <env> restart

# Recreate containers with latest configurations
./bin/supabase-stack -e <env> recreate
```

### 4. Post-Deployment Verification
Immediately verify deployed endpoints and container health:
```bash
./bin/supabase-stack -e <env> verify
```
