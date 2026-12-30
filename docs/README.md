# Supabase Stack Documentation Index

This directory contains technical architecture specifications, operational runbooks, implementation plans, and walkthrough guides for the **Supabase Stack** self-hosting project.

---

## Documentation Catalog

| Document | Language | Description |
| :--- | :--- | :--- |
| [`architecture.md`](architecture.md) | English | System architecture, control vs. data planes, Docker Compose overlays, and security model. |
| [`production-guide.md`](production-guide.md) | English | Operational runbook for production maintenance, key rotation, certificate caching, and hardening. |
| [`plan.md`](plan.md) | English | Comprehensive implementation plan, phase decomposition, and requirements mapping. |
| [`toolchain.md`](toolchain.md) | English | Developer & CI 11-tool installation guide, verification matrix, and WSL/CI notes. |
| [`adr/0001-github-free-public-cicd-architecture.md`](adr/0001-github-free-public-cicd-architecture.md) | English | ADR documenting GitHub Free (Public) CI/CD, supply-chain attestations, and Rulesets governance. |
| [`walkthrough.md`](walkthrough.md) | English | Verification walkthrough with automated test results, probe executions, and Windows 11 setup. |

---

## Antigravity Agent Guidelines

For AI agents and automated assistants working in this repository:
- Consult [`../AGENTS.md`](../AGENTS.md) at the workspace root for global invariants and operational rules.
- Consult [`../.agents/AGENTS.md`](../.agents/AGENTS.md) for catalog scope and subagent delegation workflows.
- Explore skills under [`../.agents/skills/`](../.agents/skills) and modular rules under [`../.agents/rules/`](../.agents/rules).
