---
trigger: model_decision
description: "Ubuntu Server 24.04 and 26.04 target host OS validation and APT package management standards."
---

# Ubuntu Server 24.04 & 26.04 Target OS Standards

1. **Supported Target Operating Systems**:
   All provisioning and target-host preparation logic strictly supports **Ubuntu Server 24.04 LTS** and **Ubuntu Server 26.04 LTS** only (`SUPPORTED_OS_ID="ubuntu"`, `SUPPORTED_OS_VERSIONS="24.04 26.04"` in `lib/constants.sh`).

2. **Mandatory `/etc/os-release` Enforcement**:
   `lib/deploy.sh` (`prepare_target_host`) MUST source `/etc/os-release` and fail fast on any non-Ubuntu OS or any `VERSION_ID` other than `24.04` or `26.04` — even when `--skip-deps` is passed.

3. **APT Package Manager Operations**:
   - Use `DEBIAN_FRONTEND=noninteractive apt-get` exclusively; do not add fallback branches for non-Ubuntu distributions.
   - Wait cleanly for background `apt`/`dpkg` locks (`cloud-init`, `unattended-upgrades`) and enforce network timeouts on repository queries.
