# ==============================================================================
# HostsManager.psd1 - Module manifest for HostsManager
# ==============================================================================

@{
    RootModule = 'HostsManager.psm1'
    ModuleVersion = '1.0.0'
    GUID = 'd2e8b0d2-4911-4712-9c3f-7e0e2d8e5b41'
    Author = 'Supabase Stack Team'
    CompanyName = 'Supabase Stack'
    Copyright = '(c) Supabase Stack. All rights reserved.'
    Description = 'Windows Hosts File Management & Backup Engine with millisecond precision backups and DNS cache flushing.'
    PowerShellVersion = '5.1'

    FunctionsToExport = @(
        'Add-HostsEntry',
        'Remove-HostsEntry',
        'Restore-HostsBackup',
        'New-HostsBackup',
        'Backup-HostsFile',
        'Find-LatestHostsBackup',
        'Invoke-DnsCacheFlush',
        'Assert-Administrator'
    )

    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()

    PrivateData = @{
        PSData = @{
            Tags = @('hosts', 'dns', 'windows', 'networking', 'backup')
            ProjectUri = 'https://github.com/supabase/supabase'
        }
    }
}
