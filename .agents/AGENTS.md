# Antigravity Catalog Rules - Supabase Stack

This file defines catalog-level operational protocols and delegation rules for Antigravity autonomous agents, subagents, and skills working within the **Supabase Stack** project workspace.

---

## 1. Catalog Scope & Responsibilities

The `.agents/` catalog organizes all autonomous capabilities into cohesive packages:
- **`rules/`**: Declarative invariants and constraints that shape agent behavior across the codebase.
- **`skills/`**: Multi-step executable operational procedures (deployment, verification, key rotation, Windows integration, hardening).
- **`agents/`**: Declarations for specialized concurrent subagents (`supabase-architect`, `deployment-verifier`, `security-auditor`).
- **`hooks.json`**: Pre-tool and post-tool lifecycle handlers enforcing safety and execution audits.
- **`mcp_config.json`**: Model Context Protocol servers connecting tools and live infrastructure context.
- **`plugins/`**: Bundled extensions for cross-workspace portability.

---

## 2. Invariant Enforcement Hierarchy

When executing any task or generating code, all subagents and skills MUST strictly obey the following hierarchy:

1. **Safety & Zero Secret Leakage**:
   - Terminal masking is absolute (`**************** [MASKED]`).
   - No secret or credential from `config/supabase-stack.conf` or generated files may ever be written to git or output in logs.
2. **Upstream Vendor Source Immutability**:
   - `supabase-master/docker/*` is read-only.
   - Any proposed change modifying upstream files directly must be rejected.
3. **Zero Hardcoded Environment Data & Constants Registry**:
   - Operational variables (IPs, domains, ports, usernames, credentials) must be parsed dynamically via `lib/config.sh` or environment variables with fallback to named constants in `lib/constants.sh`.
   - Never embed naked port numbers ("magic numbers") or hardcoded domains into scripts, tests, or documentation.
   - Pinned OS versions (e.g. "Ubuntu 24.04") are prohibited in documentation and script headers.
4. **Pre-Flight Upstream Mirror Verification**:
   - Before running deployments or system modifications, verify external mirrors via `./bin/supabase-stack check-urls`.
5. **Anti-Hang Invariant & Timeouts**:
   - Every network and shell subprocess must have explicit timeouts (5s SSH connect, 10s curl, 15s subprocess).
   - Fast-fail within 5–8 seconds to ensure synchronous responsiveness.
6. **Millisecond-Precision Backups**:
   - Create `<filename>.bak.YYYYMMDD_HHMMSS_mmm` prior to editing existing configurations.
7. **Network Proxy Routing & Known Hosts Remediation**:
   - Public IP traffic can pass through the centralized jump host defined in `config/supabase-stack.conf` (`USE_JUMP_HOST`, `JUMP_HOST`) using the `--jump` CLI flag when direct egress is restricted.
   - Host key mismatches from server re-creation or OS reinstall are remediated automatically and safely via `lib/known_hosts.sh` without destructive manual host file deletion.
8. **Documentation Synchronization & Bilingual Parity**:
   - Every codebase enhancement MUST be documented synchronously in both `README.md` and `README_RU.md`.
   - Run `.agents/scripts/check-readme-sync.sh --pre-commit` prior to committing to ensure 100% doc sync and structural symmetry.

---

## 3. Subagent Delegation Protocols

When addressing complex operational tasks:
- **Architecture & Compose Overlays**: Consult or delegate to the [`supabase-architect`](file:///home/antigravity/antigtavity-projects/supabase-stack/.agents/agents/supabase-architect.md) subagent.
- **Health Checks & Integration Testing**: Delegate probe sweeps to the [`deployment-verifier`](file:///home/antigravity/antigtavity-projects/supabase-stack/.agents/agents/deployment-verifier.md) subagent.
- **Pre-Commit Auditing & Security Analysis**: Delegate security validation to the [`security-auditor`](file:///home/antigravity/antigtavity-projects/supabase-stack/.agents/agents/security-auditor.md) subagent.

---

## 4. Progressive Skill Activation

Skills are loaded into agent context on demand:
- **`deploy-environment`**: Triggered when provisioning, deploying, or restarting targets.
- **`verify-stack`**: Triggered when validating container health, SSL certificates, or API endpoints.
- **`manage-secrets`**: Triggered when generating keys, rotating JWT secrets, or configuring SMTP credentials.
- **`studio-windows-access`**: Triggered when assisting Windows 11 host configuration, hosts file edits, or Dev CA installation.
- **`server-hardening`**: Triggered when applying host firewall rules, SSH port hardening, VictoriaMetrics metrics, or Telegram watchdog bots.
- **`secure-mcp`**: Triggered when configuring, tunneling, inspecting, or connecting AI assistants to Studio Model Context Protocol (MCP) servers.
