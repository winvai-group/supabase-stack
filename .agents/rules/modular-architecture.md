---
trigger: model_decision
description: "Architectural decomposition and line limit standards for shell scripts, Python services, and PowerShell modules."
---

# Modular Decomposition & Maintainability Standards

1. **Strict Prohibition of Monoliths**:
   No single script or source file may exceed standard maintainability thresholds (~300–400 lines) or accumulate multiple unrelated responsibilities.

2. **Master Orchestrator Role**:
   The primary entrypoint script [`bin/supabase-stack`](../../bin/supabase-stack) must act strictly as a thin orchestrator (~200 lines):
   - Parsing CLI flags and subcommands.
   - Sourcing single-responsibility modules from [`lib/*.sh`](../../lib).
   - Dispatching execution to the appropriate domain function.

3. **Single Responsibility Principle (SRP)**:
   - Configuration logic resides exclusively in [`lib/config.sh`](../../lib/config.sh).
   - Non-blocking SSH & jump host logic resides in [`lib/ssh.sh`](../../lib/ssh.sh).
   - SSL certificate handling resides in [`lib/ssl.sh`](../../lib/ssl.sh).
   - Upstream wrapping resides in [`lib/upstream.sh`](../../lib/upstream.sh).
   - Health probes reside in [`lib/verify.sh`](../../lib/verify.sh).
   - Autonomous Docker container perimeter isolation (`DOCKER-USER`) resides in [`lib/docker_perimeter.sh`](../../lib/docker_perimeter.sh).
   - Edge proxy port conflict preflight resides in [`lib/port_guard.sh`](../../lib/port_guard.sh).

4. **Test Suite Decomposition**:
   - Automated tests under [`tests/`](../../tests) must remain modularized by category (`test_cli.sh`, `test_mask.sh`, `test_config.sh`, `test_ssl.sh`, `test_ssh.sh`, `test_docker_perimeter.sh`, `test_port_guard.sh`, `test_cache.sh`).
   - The master runner `tests/run_all.sh` orchestrates the test suites.

5. **PowerShell Module Packaging Standards**:
   - Every PowerShell module under `scripts/Modules/<ModuleName>/` must be packaged with both the implementation file `<ModuleName>.psm1` and a complete module manifest `<ModuleName>.psd1`.
   - All exported functions must be explicitly declared in `FunctionsToExport`. Wildcards (`'*'`) or omission of exported functions from the manifest are prohibited.

6. **Real Behavioral Testing & Coverage**:
   - New or changed functions in `lib/*.sh` must be covered by real behavioral assertions in `tests/*.sh` or `tests/*.bats` (asserting exact arguments, stdin usage, exit codes, and failure propagation).
   - Measure real Bash line execution coverage with `make coverage-kcov` (never rely on static regex reference counts or empty mock stubs).
