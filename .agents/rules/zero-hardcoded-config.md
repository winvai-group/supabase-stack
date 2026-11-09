---
trigger: always_on
description: "Strict prohibition of hardcoded operational parameters (IPs, domains, ports, magic numbers, credentials) and requirement for constants registry."
---

# Zero Hardcoded Environment Data & Constants Rule

1. **Absolute Prohibition of Hardcoded Operational Literals**:
   Executable scripts (Bash, Python, PowerShell), daemons, background services, test suites, and helper tools MUST NEVER contain hardcoded environment-specific data:
   - **No Hardcoded IPs**: Never hardcode public or private IP addresses of servers, targets, or network interfaces.
   - **No Hardcoded Domains**: Never embed domain names or FQDNs into script logic or configuration defaults. In documentation (`README.md`, `README_RU.md`, `docs/`), domains must strictly be represented as `<DEV_DOMAIN>`, `<STAGE_DOMAIN>`, `<PROD_DOMAIN>`.
   - **No Hardcoded Usernames & Machine Names**: Never hardcode administrative or user accounts or hostnames.
   - **No Hardcoded Ports ("No Magic Numbers")**: Never hardcode configurable network ports (such as SSH `22`, custom SSH `22222`, HTTP `80`, HTTPS `443`, TSDB `8428`, Exporter `9100`, Templates `8088`, Vector `9001`) as naked numbers in scripts, filter strings, socket checks, or command lines. All ports must be resolved dynamically with fallback to named constants in [`lib/constants.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/constants.sh).
   - **No Pinned OS Distribution Versions**: Do not pin specific Linux distribution versions (e.g. "Ubuntu 24.04", "Ubuntu 26.04") in documentation, test titles, or script headers. Describe generic requirements (modern Linux with systemd & Docker Engine).
   - **No Hardcoded Secrets or Tokens**: Passwords, API tokens, JWT secrets, and bot credentials must never be inlined in scripts or committed to version control.

2. **Mandatory Configuration-Driven Architecture & 4-Tier Precedence**:
   - Every variable operational parameter MUST follow the cascading precedence:
     $$\text{CLI Flags} \succ \text{config/supabase-stack.conf} \succ \text{Environment Variables} \succ \text{Default Named Constants in lib/constants.sh}$$
   - Scripts must query system state dynamically or source [`lib/config.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/config.sh) to resolve parameters.
   - Diverse domain naming conventions must be documented in `config/supabase-stack.conf.example` comments.

3. **Pre-Commit Literal Audit**:
   Before committing any change, systematically audit all modified files using [`.agents/scripts/audit-secrets.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/.agents/scripts/audit-secrets.sh) to ensure zero hardcoded operational literals exist outside of `config/supabase-stack.conf.example` and documentation examples.

4. **Audit Tooling and Signature Separation Invariant**:
   - Audit scripts, linters, and pre-commit checks (such as `audit-secrets.sh`) MUST NEVER embed concrete operational literals, server IP addresses, passwords, or tokens in regular expression arrays or scan rules.
   - Scanning rules must use generic entropy and pattern heuristics (e.g. JWT format, Bot API token formats, private key headers).
   - Project-specific sensitive signatures must reside exclusively in unversioned, git-ignored configuration files (`config/.secret_signatures`).
   - Audit scripts MUST NEVER exclude themselves from security scanning.
