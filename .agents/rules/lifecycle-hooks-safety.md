---
trigger: always_on
description: "Lifecycle hooks execution safety, working directory resolution, and anti-deadlock resilience in Antigravity."
---

# Antigravity Lifecycle Hooks Safety & Anti-Deadlock Invariant

1. **Working Directory Awareness in Hooks**:
   - According to Antigravity specification, the execution working directory for command hooks is set to the directory containing `hooks.json` (i.e. `.agents/`), NOT the project root.
   - Hook commands MUST NEVER assume CWD is the repository root. Paths must be resilient to execution both from `.agents/` and from the repository root:
     ```bash
     if [ -f ./scripts/<name>.sh ]; then bash ./scripts/<name>.sh; elif [ -f ./.agents/scripts/<name>.sh ]; then bash ./.agents/scripts/<name>.sh; else echo '{"decision": "allow"}'; fi
     ```

2. **Explicit Interpreter Execution (`bash <script>`)**:
   - Hooks must invoke shell scripts explicitly via `bash <script>` rather than `./<script>`.
   - On Windows/WSL DrvFs filesystems without metadata, files created without executable bits fail with status 126 or 127 if invoked directly with `./`. Explicit interpreter invocation prevents execution permissions failures.

3. **Zero Deadlock Guarantee (Never Break Tool Execution)**:
   - A failing hook exits with a non-zero status (e.g. 127) and fatally halts all matching agent tools (`write_file`, `run_command`), deadlocking the workspace.
   - If a hook script is absent or cannot be resolved, the hook command MUST fallback to allow execution gracefully:
     ```json
     "command": "test -f ./scripts/pre-tool-audit.sh && bash ./scripts/pre-tool-audit.sh || exit 0"
     ```
   - Agents MUST NEVER commit `"enabled": true` in `hooks.json` without independently verifying that the hook command executes cleanly without errors.
