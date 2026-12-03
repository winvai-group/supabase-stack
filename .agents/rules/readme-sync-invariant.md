---
trigger: always_on
description: "Mandatory synchronization and verification of README.md and README_RU.md after codebase changes and prior to commits."
---

# Documentation Synchronization & Bilingual Invariant Rule

1. **Mandatory Documentation Parity with Codebase**:
   - Every modification to the codebase (including new CLI commands, flags, configuration options, services, helper scripts, and architectural enhancements) MUST be documented in both `README.md` (canonical English) and `README_RU.md` (comprehensive Russian).
   - Documentation must always reflect the exact current state of the codebase. Stale or desynchronized documentation is strictly prohibited.

2. **Pre-Commit Documentation Verification**:
   - Prior to creating any git commit—especially into the `develop` or release branches—documentation synchronization MUST be verified using the automated audit tool:
     ```bash
     bash .agents/scripts/check-readme-sync.sh --pre-commit
     ```
   - If any code in `bin/`, `lib/`, `overlays/`, `config/`, `scripts/`, or `services/` is modified, the commit MUST include corresponding updates to `README.md` and `README_RU.md` unless the change is strictly internal without operational or documentation impact.
   - For changes that are strictly internal (e.g. bug fixes, internal refactoring, test adjustments, or workspace settings) with zero documentation impact, commits can be confirmed with:
     ```bash
     DOCS_INTERNAL=1 git commit -m "..."
     ```

3. **Bilingual Structural Symmetry**:
   - `README.md` and `README_RU.md` MUST maintain identical structural parity:
     - Matching numbered section hierarchy and titles.
     - Matching CLI command tables, subcommands, and flags.
     - Reciprocal language switch links in the final Translations section and header.
     - Identical code blocks, parameter names, and file paths (never translate code or variable names).

4. **Zero Hardcoded Environment Data in Documentation**:
   - In accordance with the Zero Hardcoded Environment Data Invariant, documentation must strictly use abstract placeholders:
     - Domains: `<DEV_DOMAIN>`, `<STAGE_DOMAIN>`, `<PROD_DOMAIN>`
     - Host IPs: `<DEV_HOST_IP>`, `<STAGE_HOST_IP>`, `<PROD_HOST_IP>`, `<JUMP_HOST_IP>`
     - Credentials: `<GENERATED_PASSWORD>`, `<MASKED>`
   - Real server IP addresses, actual domains, and sensitive credentials must never be documented.

5. **Automated Enforcement**:
   - The git pre-commit hook in `.githooks/pre-commit` automatically runs `.agents/scripts/check-readme-sync.sh` alongside `.agents/scripts/audit-secrets.sh` to block commits with desynchronized documentation or secret leakage.
