---
trigger: model_decision
description: "Network routing boundary and mandatory jump host proxying for public IP targets."
---

# Network Routing Boundary & Jump Host Rule

1. **Local Sandbox Egress Constraint**:
   The local environment (WSL / sandbox) lacks direct outbound public TCP routing. Direct connections to external public IPs from the local shell will result in connection timeouts (`closed/filtered (11)`).

2. **Designated Jump Host Requirement**:
   All remote server access, package downloads, deployment tests, and health checks targeting external public IPs (e.g. Stage VPS `95.174.95.249`) MUST be routed through the explicitly provided local VMware Ubuntu jump host:
   - Host: `192.168.59.134`
   - User: `test-2404`
   - SSH Command Flag: `-J test-2404@192.168.59.134`

3. **Immediate Diagnostic Feedback**:
   If any command fails or hangs, immediately identify whether the target is an external public IP and route the connection through the designated proxy host without stalling. Always use the SSH abstraction helper in [`lib/ssh.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/ssh.sh).
