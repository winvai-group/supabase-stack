---
trigger: model_decision
description: "Architectural decomposition and line limit standards for shell scripts, Python services, and PowerShell modules."
---

# Modular Decomposition & Maintainability Standards

1. **Strict Prohibition of Monoliths**:
   No single script or source file may exceed standard maintainability thresholds (~300–400 lines) or accumulate multiple unrelated responsibilities.

2. **Master Orchestrator Role**:
   The primary entrypoint script [`bin/supabase-stack`](file:///home/antigravity/antigtavity-projects/supabase-stack/bin/supabase-stack) must act strictly as a thin orchestrator (~200 lines):
   - Parsing CLI flags and subcommands.
   - Sourcing single-responsibility modules from [`lib/*.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib).
   - Dispatching execution to the appropriate domain function.

3. **Single Responsibility Principle (SRP)**:
   - Configuration logic resides exclusively in [`lib/config.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/config.sh).
   - Non-blocking SSH & jump host logic resides in [`lib/ssh.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/ssh.sh).
   - SSL certificate handling resides in [`lib/ssl.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/ssl.sh).
   - Upstream wrapping resides in [`lib/upstream.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/upstream.sh).
   - Health probes reside in [`lib/verify.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/verify.sh).
   - Hardening & monitoring reside in [`lib/harden.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/harden.sh) and its sub-modules.

4. **Test Suite Decomposition**:
   - Automated tests under [`tests/`](file:///home/antigravity/antigtavity-projects/supabase-stack/tests) must remain modularized by category (`test_cli.sh`, `test_mask.sh`, `test_config.sh`, `test_ssl.sh`, `test_ssh.sh`, `test_harden.sh`, `test_cache.sh`).
   - The master runner `tests/run_all.sh` orchestrates the test suites.
