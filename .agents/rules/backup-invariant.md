---
trigger: always_on
description: "Mandatory millisecond-precision automated backup policy before any configuration modification."
---

# Millisecond-Precision Backup Invariant Rule

1. **Mandatory Automated Backups**:
   Before modifying, replacing, or patching any configuration file (either local project configurations or remote system files like `/etc/ssh/sshd_config`, `/etc/hosts`, etc.), an automated backup copy MUST be created immediately prior to the write operation.

2. **Standard Timestamp Format**:
   Backups must use the strict millisecond-precision naming convention:
   ```text
   <filename>.bak.YYYYMMDD_HHMMSS_mmm
   ```
   Example: `supabase-stack.conf.bak.20261102_143000_123`

3. **Helper Function Reference**:
   In shell scripts, always use the standardized helper `create_backup()` provided in [`lib/common.sh`](file:///home/antigravity/antigtavity-projects/supabase-stack/lib/common.sh).
