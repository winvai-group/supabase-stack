---
trigger: always_on
description: "Mandatory explicit timeout policy and anti-hang guarantees for all network and subprocess commands."
---

# Anti-Hang & Timeout Invariant Rule

1. **Mandatory Explicit Timeouts on All Network Operations**:
   Every command involving network operations (SSH, SCP, curl, wget, ping, socket connections, apt, dnf) MUST be wrapped with an explicit, aggressive timeout:
   - Use `timeout <N>s <command>` (e.g. `timeout 15s ssh ...`).
   - Use protocol-level flags:
     - SSH: `ssh -o ConnectTimeout=5 -o ServerAliveInterval=3 -o ServerAliveCountMax=2`
     - Curl: `curl --max-time 10 --connect-timeout 5`
     - Ping: `ping -c 2 -W 2`
   - Never execute unbounded blocking commands, infinite loops, or interactive prompts that wait indefinitely for `stdin`.

2. **Synchronous Execution Guarantee**:
   Keep command wait timeouts configured to ensure fast-fail commands complete within 5–8 seconds to prevent unintended transitions into hanging background tasks.

3. **No Sequential Multi-Port Scans Without Parallelization**:
   Port and endpoint checks must use parallel execution or non-blocking probes with individual timeouts under 1 second per target.
