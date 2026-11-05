---
trigger: model_decision
description: "Network routing boundary and mandatory jump host proxying for public IP targets."
---

# Network Routing Boundary & Jump Host Rule

1. **Local Sandbox Egress Constraint**:
   The local environment (WSL / sandbox) lacks direct outbound public TCP routing. Direct connections to external public IPs from the local shell will result in connection timeouts (`closed/filtered (11)`).

2. **Centralized Jump Host Configuration & Dynamic CLI Activation**:
   When remote server targets (e.g. Stage or Prod VPS) reside behind restricted networks, firewalls, or egress boundaries, routing through a Jump Host (bastion) is supported as an optional mode:
   - Configure centralized Jump Host parameters once in `config/supabase-stack.conf`:
     ```ini
     USE_JUMP_HOST="false"        # Default mode (direct or jump)
     JUMP_HOST="<JUMP_HOST_IP>"
     JUMP_PORT="22"
     JUMP_USER="bastion"
     JUMP_AUTH_METHOD="password"  # password or key
     JUMP_SSH_KEY=""
     JUMP_PASS="<JUMP_PASSWORD>"
     ```
   - Control routing per execution via CLI flags:
     - Use `-j`, `--jump`, or `--use-jump` to route through the Jump Host.
     - Use `--no-jump` or `--direct` to force direct connection.
   - Backward compatibility: Legacy per-environment overrides (`DEV_JUMP_*`, `STAGE_JUMP_*`, `PROD_JUMP_*`) remain supported if explicitly specified.

3. **Immediate Diagnostic Feedback & Known Hosts Safety**:
   If any command fails or hangs, immediately identify whether the target is an external public IP and route the connection through the designated proxy host without stalling. Always use the SSH abstraction helper in [`lib/ssh.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/ssh.sh).
   If a host key mismatch occurs due to OS reinstallation or server re-creation, automated remediation in [`lib/known_hosts.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/known_hosts.sh) safely updates the host key without manual intervention or destructive host file wipes.
