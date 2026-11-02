---
trigger: always_on
description: "Strict prohibition of hardcoded operational parameters (IPs, domains, ports, usernames, credentials) in executable code."
---

# Zero Hardcoded Environment Data Rule

1. **Absolute Prohibition of Hardcoded Operational Literals**:
   Executable scripts (Bash, Python, PowerShell), daemons, background services, and helper tools MUST NEVER contain hardcoded environment-specific data:
   - **No Hardcoded IPs**: Never hardcode public or private IP addresses of servers, targets, or network interfaces.
   - **No Hardcoded Domains**: Never embed domain names or FQDNs into script logic or configuration defaults.
   - **No Hardcoded Usernames & Machine Names**: Never hardcode administrative or user accounts or hostnames.
   - **No Hardcoded Ports**: Never hardcode configurable network ports (such as custom SSH port `22222`, service ports, etc.) in filter strings, socket checks, or command lines.
   - **No Hardcoded Secrets or Tokens**: Passwords, API tokens, JWT secrets, and bot credentials must never be inlined in scripts or committed to version control.

2. **Mandatory Configuration-Driven Architecture**:
   - Every variable operational parameter MUST be extracted exclusively from `config/supabase-stack.conf`, environment variables, or CLI arguments.
   - Scripts must query system state dynamically or source [`lib/config.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/config.sh) to resolve parameters.

3. **Pre-Commit Literal Audit**:
   Before committing any change, systematically audit all modified files to ensure zero hardcoded operational literals exist outside of `config/supabase-stack.conf.example` and documentation examples.
