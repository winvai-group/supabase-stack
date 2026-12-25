---
trigger: always_on
description: "Mandatory synchronization and verification of README.md and README_RU.md in the same PR."
---

# Bilingual Documentation Parity

1. **Same-PR Parity**: Every change in `bin/`, `lib/`, `overlays/`, `config/`, or `scripts/` MUST update both `README.md` (English) and `README_RU.md` (Russian) in the **same PR**. Never bypass with `DOCS_INTERNAL=1` or `--no-verify`.
2. **Structural Symmetry**: Keep matching numbered sections, CLI tables, code blocks, and reciprocal language links. Use abstract placeholders (`<DEV_DOMAIN>`, `<DEV_HOST_IP>`, `<MASKED>`).
3. **Verification**: Run `bash .agents/scripts/check-readme-sync.sh --pre-commit`. Canonical hook: `.agents/hooks/git-hooks/pre-commit` (`make hooks`).
