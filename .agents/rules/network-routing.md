---
trigger: model_decision
description: "Network routing boundary and mandatory jump host proxying for public IP targets."
---

# Network Routing Boundary & Jump Host Rule

1. **Local Sandbox Egress Constraint**:
   The local environment (WSL / sandbox) lacks direct outbound public TCP routing. Direct connections to external public IPs from the local shell will result in connection timeouts (`closed/filtered (11)`).

2. **Designated Jump Host Requirement**:
   When remote server targets (e.g. Stage or Prod VPS) reside behind restricted networks or egress boundaries, access MUST be routed through the configured jump host defined in `config/supabase-stack.conf` (`STAGE_JUMP_HOST` / `PROD_JUMP_HOST`) using `-J <jump_host>`:
   - Configure `STAGE_JUMP_HOST="<jump_user>@<jump_host>:<port>"` in `config/supabase-stack.conf`.
   - Configure `STAGE_JUMP_PASS="<password>"` if the jump host requires password authentication.
   - Leave empty if direct SSH routing is available.

3. **Immediate Diagnostic Feedback**:
   If any command fails or hangs, immediately identify whether the target is an external public IP and route the connection through the designated proxy host without stalling. Always use the SSH abstraction helper in [`lib/ssh.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/ssh.sh).
