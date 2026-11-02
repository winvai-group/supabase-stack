---
trigger: model_decision
description: "Non-superuser Studio access model and public schema ownership security standards."
---

# Supabase Studio Non-Superuser Security Model

1. **Least-Privilege Studio Access**:
   By default, Supabase Studio connects using the unprivileged `postgres` role rather than the superuser role `supabase_admin`.

2. **Public Schema Ownership Reassignment**:
   - In PostgreSQL, all relations (tables, views, sequences), routines (functions, procedures), and types in the `public` schema MUST have their ownership reassigned from `supabase_admin` to `postgres`.
   - The ownership migration must be automated and idempotent via [`lib/superuser.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/superuser.sh) during deployment.

3. **Read-Only Role Configuration**:
   - A dedicated read-only role (`supabase_read_only_user`) with restricted schema permissions must be configured for analytics and external read-only dashboards.
   - Studio's SQL editor and Table Editor must operate strictly within these secured privilege boundaries.
