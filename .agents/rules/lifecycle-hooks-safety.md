---
trigger: always_on
description: "Lifecycle hooks execution safety, working directory resolution, and anti-deadlock resilience."
---

# Lifecycle Hooks Safety

1. **CWD Resilience**: Command hooks run from `.agents/`, not the repo root. Resolve both `./scripts/<name>.sh` and `./.agents/scripts/<name>.sh`.
2. **Explicit Interpreter**: Invoke via `bash <script>` (never `./<script>`) to avoid permission failures on WSL/DrvFs.
3. **Fail-Closed Validation**: `pre-tool-audit.sh` reads JSON from `stdin` and fails closed on missing parser or malformed JSON; verify hooks in CI (`bash tests/test_agents.sh`) before committing `"enabled": true` in `hooks.json`.
