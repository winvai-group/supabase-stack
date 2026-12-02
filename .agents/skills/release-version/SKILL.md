---
name: release-version
description: Bumps Semantic Versioning in VERSION and updates CHANGELOG.md for stage -> main releases.
---

# Release Version Skill

Use this skill when preparing a release on `stage` prior to opening a Release PR into `main`.

## Procedure

```bash
# Preview a patch/minor/major bump
bash .agents/scripts/release-version.sh --bump patch --dry-run

# Apply SemVer bump to VERSION and CHANGELOG.md
bash .agents/scripts/release-version.sh --bump minor

# Or automate full Release PR from stage -> main
make release-pr BUMP=minor
```
