---
name: studio-windows-access
description: Configures Windows 11 host access to Supabase Studio, including Dev CA certificate installation and automated PowerShell hosts file management.
---

# Studio Windows 11 Access Skill

Use this skill when configuring a Windows 11 developer machine to access the local development Supabase Studio instance running on a VMware Ubuntu virtual machine.

## Workflow Overview

1. **Retrieve Studio Credentials**:
   Extract target Studio URL, username, and password:
   ```bash
   ./bin/supabase-stack -e dev studio-credentials
   ```

2. **Configure Windows Hosts File**:
   View required hosts mapping:
   ```bash
   ./bin/supabase-stack -e dev hosts --windows
   ```

   Automate hosts configuration using the included PowerShell module in an elevated PowerShell session:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Action Add -IP "<DEV_HOST_IP>" -Hostname "dev.supabase.local"
   ```

3. **Install Dev CA Certificate in Windows**:
   Export the Root CA certificate:
   ```bash
   ./bin/supabase-stack export-dev-ca
   ```
   Install `dev-root-ca.crt` into the Windows **Trusted Root Certification Authorities** store using PowerShell:
   ```powershell
   Import-Certificate -FilePath .\config\dev-root-ca.crt -CertStoreLocation Cert:\LocalMachine\Root
   ```

4. **Verify Browser Access**:
   Open a browser on Windows 11 and navigate to:
   ```text
   https://dev.supabase.local/
   ```
   Verify that the connection shows a valid, trusted SSL padlock without security warnings.
