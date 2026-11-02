---
trigger: always_on
description: "Strict prohibition against modifying upstream vendor scripts and assets in supabase-master/docker/*."
---

# Upstream Vendor Script Invariance Rule

1. **Vendor Files Are Read-Only**:
   The upstream vendor files located under `supabase-master/docker/*` and `supabase-master/docker/utils/*` are cloned directly from official Supabase releases and MUST remain completely untouched.
   
2. **No Direct Patches or Edits**:
   Under no circumstances may an agent or engineer edit, patch, delete, or rename any file inside `supabase-master/`.

3. **Encapsulation of Custom Logic**:
   - All custom Docker Compose services or modifications must be defined as overrides in `overlays/docker-compose.custom.yml`.
   - All credential generation, masking filters, and environment generation must be implemented in `lib/*.sh`.
   - All custom configurations must reside in `config/` or `templates/`.
   - The master orchestrator [`bin/supabase-stack`](file:///home/antigravity/antigtavity-projects/supabase-stack/bin/supabase-stack) wraps upstream scripts via [`lib/upstream.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/upstream.sh) while preserving upstream semantics.
