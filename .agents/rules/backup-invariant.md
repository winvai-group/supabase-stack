---
trigger: always_on
description: "Mandatory millisecond-precision automated backup policy before any configuration modification."
---

# Millisecond-Precision Backup Invariant Rule

1. **Mandatory Automated Backups**:
   Before modifying, replacing, or patching any configuration file (either local project configurations or remote system files like `/etc/ssh/sshd_config`, `/etc/hosts`, etc.), an automated backup copy MUST be created immediately prior to the write operation.

2. **Standard Timestamp Format & Cross-Platform Uniformity**:
   Backups across all languages (Bash, PowerShell, Python) must use the strict millisecond-precision naming convention:
   ```text
   <filename>.bak.YYYYMMDD_HHMMSS_mmm
   ```
   Example in Bash: `supabase-stack.conf.bak.20261102_143000_123`  
   Example in PowerShell: `hosts.bak.20261108_231039_869` (`yyyyMMdd_HHmmss_fff`).

3. **Helper Function Reference**:
   - In shell scripts, always use the standardized helper `create_backup()` provided in [`lib/common.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/common.sh).
   - In PowerShell scripts/modules, always implement `New-HostsBackup` / `Backup-HostsFile` generating the exact millisecond format and matching regex `^\S+\.bak\.\d{8}_\d{6}_\d{3}$`.
