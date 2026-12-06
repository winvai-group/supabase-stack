---
trigger: model_decision
description: "Standards for maintaining and evolving the .agents/ catalog, hooks, skills, and automated workflow scripts."
---

# Agents Catalog Evolution Rule

1. **Cohesive Automation Scripts**:
   - All agent workflow and audit scripts reside under `.agents/scripts/` with shared logging helpers in [`.agents/scripts/lib/common.sh`](../scripts/lib/common.sh).
   - Every script must pass `bash -n`, `shellcheck`, and `shfmt -i 4 -ci`.

2. **Catalog Integrity**:
   - Every rule in `.agents/rules/` must include `trigger` and `description` YAML frontmatter (< 24 KB).
   - Every skill in `.agents/skills/<name>/SKILL.md` must include `name` and `description` YAML frontmatter.
   - Validated continuously by [`tests/test_agents.sh`](../../tests/test_agents.sh).

3. **Safe Lifecycle Hooks**:
   - `.agents/hooks.json` handlers must resolve script paths safely from both `.agents/` and repo root with fast timeouts and zero deadlock risk.
