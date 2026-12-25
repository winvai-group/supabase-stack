# Supabase Stack — Agent Guidelines

Public self-hosted Supabase orchestration engine targeting **Ubuntu Server 24.04 & 26.04 LTS** across `dev`, `stage`, and `prod`. Keep upstream vendor sources read-only.

## Hard Invariants

1. **Upstream immutability**: `supabase-master/` is strictly READ-ONLY. Put customizations in `lib/`, `overlays/`, `templates/`, `config/`.
2. **Zero hardcoded env data**: No real IPs, domains, usernames, secrets, third-party registry mirrors, or naked configurable ports. Precedence: `CLI > config/supabase-stack.conf > ENV > lib/constants.sh`.
3. **Explicit timeouts**: Every network/blocking command uses explicit timeouts (`timeout <N>s`; SSH `5/3/2`; `curl --connect-timeout 5 --max-time 10`; `ping -c 2 -W 2`).
4. **Millisecond backups**: Before editing any config, create `<file>.bak.YYYYMMDD_HHMMSS_mmm` via `create_backup()` (`lib/common.sh`) or `New-HostsBackup` (PowerShell).
5. **Secret masking & no argv secrets**: Mask stdout + stderr (`2>&1`) as `**************** [MASKED]`. Never pass secrets via CLI `argv` or log raw matches.
6. **Fail-closed security**: No auto-TOFU on SSH host key mismatch (explicit `clean-known-hosts` only); no `-k` TLS bypass; no `|| true` hiding security errors; no `--no-verify` / bypass env vars.
7. **Autonomous perimeter**: `lib/docker_perimeter.sh` manages owned `SUPABASE-PERIMETER` sub-chain jumped from `DOCKER-USER` (never flushes `DOCKER-USER`, keeps host firewall/UFW/SSH untouched).
8. **Docs & language**: English only except `README_RU.md`. Use portable relative links (no `file://`). Update `README.md` and `README_RU.md` in the **same PR** as code changes.
9. **Modular code & real tests**: Keep scripts ~300–400 lines. Verify with `make test` and real `make coverage-kcov`.
10. **Canonical hooks & MCP**: Git hooks live in `.agents/hooks/git-hooks/` (`make hooks`). `.agents/mcp_config.json` ships disabled by default.

## Pointer Table (Load On Demand)

| Task | Rule / Skill / File | Command |
| :--- | :--- | :--- |
| Toolchain & quality gates | [`docs/toolchain.md`](docs/toolchain.md) | `make check-tools && make lint && make test` |
| Deploy / restart targets | [`.agents/skills/deploy-environment/SKILL.md`](.agents/skills/deploy-environment/SKILL.md) | `bin/supabase-stack -e <env> setup` |
| Verify stack & TLS | [`.agents/skills/verify-stack/SKILL.md`](.agents/skills/verify-stack/SKILL.md) | `bin/supabase-stack -e <env> verify` |
| Secrets & key rotation | [`.agents/skills/manage-secrets/SKILL.md`](.agents/skills/manage-secrets/SKILL.md) | `bash .agents/scripts/audit-secrets.sh` |
| MCP tunnel & security | [`.agents/rules/mcp-security.md`](.agents/rules/mcp-security.md) | `bin/supabase-stack mcp-status <env>` |
| Windows 11 Studio access | [`.agents/skills/studio-windows-access/SKILL.md`](.agents/skills/studio-windows-access/SKILL.md) | `bin/supabase-stack -e dev hosts --windows` |
| Tri-branch PR workflow | [`.agents/rules/tri-branch-workflow.md`](.agents/rules/tri-branch-workflow.md) | `make pr-develop` / `make promote-stage` |
| Public GitHub governance | [`.agents/rules/github-readiness.md`](.agents/rules/github-readiness.md) | `bash .agents/scripts/audit-github.sh` |
| Hook safety & anti-deadlock | [`.agents/rules/lifecycle-hooks-safety.md`](.agents/rules/lifecycle-hooks-safety.md) | `bash tests/test_agents.sh` |

## `.agents/` Layout

- `rules/` (16 rule files), `skills/` (8 skill packs), `agents/` (3 subagents)
- `hooks.json` (`PreToolUse` & `PostToolUse` hooks), `hooks/git-hooks/` (canonical Git hooks)
- `mcp_config.json` (disabled default) + `mcp_config.example.json` (opt-in template)
- `scripts/` (audits, checks, GitHub governance, workflow helpers)
- `plugins/supabase-stack-ops/plugin.json`
