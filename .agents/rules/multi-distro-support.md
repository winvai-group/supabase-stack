---
trigger: model_decision
description: "Multi-distribution Linux support and package manager abstraction standards."
---

# Multi-Distribution Linux Support Standards

1. **Dual Family Compatibility**:
   All provisioning and system-level installation logic MUST support both major Linux enterprise distribution families:
   - **Debian Family**: Debian, Ubuntu (using `apt`, `dpkg`).
   - **RHEL Family**: RHEL, CentOS, Fedora, Rocky Linux, AlmaLinux (using `dnf`, `rpm`).

2. **Dynamic Distribution Detection**:
   Scripts must detect the operating distribution dynamically via `/etc/os-release` (`ID`, `ID_LIKE`) rather than assuming hardcoded package managers or paths.

3. **Package Manager Operations**:
   - Every package installation command must include non-interactive flags (e.g. `DEBIAN_FRONTEND=noninteractive apt-get install -y` or `dnf install -y`).
   - Network timeouts must be enforced on repository queries and metadata synchronization.

4. **OS-Agnostic Documentation & Script Headers**:
   - Script headers and guides MUST specify generic compatibility: `# Target: Linux (POSIX.1-2024 / Bash 5.1+)`.
   - Documentation must describe capability requirements (Linux kernel, systemd, Docker Engine) rather than assuming specific vendor versions or release years.
