---
name: manage-secrets
description: Handles generation, masking, and rotation of Supabase JWT secrets, API keys, database passwords, and SMTP credentials without console leakage.
---

# Manage Secrets Skill

Use this skill when generating new deployment keys, rotating JWT secrets or API keys, managing database credentials, or verifying that console output remains strictly masked.

## Principles of Secret Safety
- **Zero Console Leakage**: All keys and credentials output by upstream scripts must pass through [`lib/mask.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/mask.sh).
- **Masking Pattern**: Secrets appear in terminal output only as `**************** [MASKED]`.
- **Atomic Environment Updates**: Key rotation scripts update `.env` on target systems atomically.

## Operational Procedures

### 1. Generating Initial Keys
Generate keys during fresh setup:
```bash
./bin/supabase-stack -e <env> generate-keys --update-env
```

### 2. Rotating API Keys
Rotate anon and service_role API keys on a running stack:
```bash
./bin/supabase-stack -e <env> rotate-new-api-keys --update-env
```

### 3. Adding New Auth Keys
Add new authentication signing keys:
```bash
./bin/supabase-stack -e <env> add-new-auth-keys --update-env
```

### 4. Database Password Management
Update database password:
```bash
./bin/supabase-stack -e <env> db-passwd
```

### 5. Inspecting Studio Credentials
To safely view Studio URL and login credentials for authorized operators:
```bash
./bin/supabase-stack -e <env> studio-credentials
```
