# Supabase Stack Documentation Index

This directory contains technical architecture specifications, operational runbooks, implementation plans, and reference prompts for the **Supabase Stack** self-hosting project.

---

## Documentation Catalog

| Document | Language | Description |
| :--- | :--- | :--- |
| [`architecture.md`](file:///home/antigravity/antigtavity-projects/supabase-stack/docs/architecture.md) | English | System architecture, control vs. data planes, Docker Compose overlays, and security model. |
| [`production-guide.md`](file:///home/antigravity/antigtavity-projects/supabase-stack/docs/production-guide.md) | English | Operational runbook for production maintenance, key rotation, certificate caching, and hardening. |
| [`plan.md`](file:///home/antigravity/antigtavity-projects/supabase-stack/docs/plan.md) | English | Comprehensive implementation plan, phase decomposition, and requirements mapping. |
| [`walkthrough.md`](file:///home/antigravity/antigtavity-projects/supabase-stack/docs/walkthrough.md) | English | Verification walkthrough with automated test results, probe executions, and Windows 11 setup. |
| [`prompt.md`](file:///home/antigravity/antigtavity-projects/supabase-stack/docs/prompt.md) | English | Canonical system prompt specification defining role, context, invariants, targets, and criteria. |
| [`prompt_ru.md`](file:///home/antigravity/antigtavity-projects/supabase-stack/docs/prompt_ru.md) | Russian | Canonical system prompt specification in Russian. |

---

## Antigravity Agent Guidelines

For AI agents and automated assistants working in this repository:
- Consult [`../AGENTS.md`](file:///home/antigravity/antigtavity-projects/supabase-stack/AGENTS.md) at the workspace root for global invariants and operational rules.
- Consult [`.agents/AGENTS.md`](file:///home/antigravity/antigtavity-projects/supabase-stack/.agents/AGENTS.md) for catalog scope and subagent delegation workflows.
- Explore skills under [`.agents/skills/`](file:///home/antigravity/antigtavity-projects/supabase-stack/.agents/skills) and modular rules under [`.agents/rules/`](file:///home/antigravity/antigtavity-projects/supabase-stack/.agents/rules).
