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

3. **Automated Tagging & GitHub Releases**:
   - Merging a Release PR into `main` triggers `.github/workflows/release.yml` to create annotated tag `v<VERSION>` and publish a GitHub Release with notes extracted from `CHANGELOG.md`.
