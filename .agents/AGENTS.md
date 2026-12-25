# Antigravity Catalog Rules — Supabase Stack

Catalog-level protocol for autonomous agents, subagents, and skills in this public repository.

## Enforcement Order

1. **Zero Secret Leakage & Session Isolation**: Mask stdout/stderr (`**************** [MASKED]`). Separate untrusted-content tasks (logs, PR comments, external docs) from secret-bearing or push-capable sessions. `.agents/mcp_config.json` ships disabled by default.
2. **Upstream Immutability**: Never edit `supabase-master/`.
3. **Constants & Target OS**: Resolve ports/timeouts/defaults from `lib/constants.sh`. Target hosts strictly run **Ubuntu Server 24.04 or 26.04 LTS** (`SUPPORTED_OS_ID="ubuntu"`, `SUPPORTED_OS_VERSIONS="24.04 26.04"`).
4. **Fail-Closed Network Safety**: Explicit timeouts (`5/3/2` SSH, `5/10` curl, `15s` CLI). Host key mismatches fail closed; refresh `known_hosts` only via explicit opt-in (`clean-known-hosts` / `refresh-known-hosts`).
5. **Backups & Same-PR Docs**: Create `<file>.bak.YYYYMMDD_HHMMSS_mmm` before config edits. Update `README.md` and `README_RU.md` in the same PR as code changes; never use `DOCS_INTERNAL=1` or `--no-verify`.
6. **Subagents**: Delegate architecture to [`supabase-architect`](agents/supabase-architect.md), verification to [`deployment-verifier`](agents/deployment-verifier.md), security audits to [`security-auditor`](agents/security-auditor.md).
