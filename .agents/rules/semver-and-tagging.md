---
trigger: model_decision
description: "Semantic Versioning (VERSION), Keep a Changelog maintenance, and release tagging standards."
---

# Semantic Versioning & Release Tagging Rule

1. **Single Source of Truth (`VERSION`)**:
   - The root `VERSION` file stores the active SemVer (`MAJOR.MINOR.PATCH`).
   - [`bin/supabase-stack`](../../bin/supabase-stack) dynamically reads `VERSION` at runtime.

2. **Changelog Synchronization (`CHANGELOG.md`)**:
   - Every promotion from `stage` to `main` MUST bump `VERSION` and add a dated release section in `CHANGELOG.md` using [`.agents/scripts/release-version.sh`](../scripts/release-version.sh).

3. **Human-Signed Release Tags & Immutable GitHub Releases**:
   - Release tags are created and cryptographically signed by a human on a verified `main` commit (`git tag -s vX.Y.Z -m "Release vX.Y.Z"`).
   - Pushing `refs/tags/v*` triggers `.github/workflows/release.yml` (two-job eligibility check: SemVer 2.0.0, `VERSION` parity, `origin/main` ancestry, annotated tag signature verification, green `ci.yml`/`codeql.yml` runs on `main` → `environment: release` → deterministic tarball + SPDX SBOM `<= 16 MiB` + `SHA256SUMS` + artifact attestations → draft-first immutable release).
