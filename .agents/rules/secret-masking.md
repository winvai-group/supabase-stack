---
trigger: always_on
description: "Zero terminal secret exposure policy and real-time masking invariant for deployment and key generation."
---

# Real-Time Secret Masking Invariant Rule

1. **Zero Secret Leakage in Terminal & Logs**:
   Console outputs, execution logs, and stdout/stderr transcripts must never display raw credentials, unmasked JWT secrets, passwords, or API keys.

2. **Real-Time Masking Stream Filter**:
   During operational commands that output secrets (such as `bin/supabase-stack setup`, `secrets`, `printenv`, `compose-config`, `inspect`, `generate-keys`, `add-new-auth-keys`, `rotate-new-api-keys`), both `stdout` and `stderr` (`2>&1`) must pass through the real-time masking filter provided in [`lib/mask.sh`](../../lib/mask.sh).

3. **Masking Format**:
   All sensitive fields (including `JWT_SECRET`, `ANON_KEY`, `SERVICE_ROLE_KEY`, `POSTGRES_PASSWORD`, `DASHBOARD_PASSWORD`, `SUPABASE_SECRET_KEY`, `SUPABASE_PUBLISHABLE_KEY`) must be masked with the uniform pattern:
   ```text
   KEY=**************** [MASKED]
   ```

4. **Upstream Script Integrity**:
   Masking must be achieved via stream redirection and filtering wrappers without altering or patching upstream vendor scripts.
