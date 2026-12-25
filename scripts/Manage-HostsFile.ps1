<#
.SYNOPSIS
    Manages Windows hosts file entries with automated backup and rollback capabilities.

.DESCRIPTION
    Updates, removes, or restores host-to-IP mappings in the Windows hosts file
    (C:\Windows\System32\drivers\etc\hosts). Automatically creates timestamped backups
    prior to any modification and flushes the Windows DNS client resolver cache.

.PARAMETER Add
    Flag to add or update host resolution mappings for specified IP and hostnames.

.PARAMETER Remove
    Flag to cancel/remove host resolution mappings for specified hostnames.

.PARAMETER Restore
    Flag to restore the hosts file from a backup copy.

.PARAMETER IpAddress
    Target IPv4 or IPv6 address to associate with the hostnames (required for -Add).

.PARAMETER HostNames
    One or more domain names/hostnames to map or remove (e.g. <DEV_DOMAIN>, <DEV_LOCALHOST>).

.PARAMETER HostsPath
    Path to the hosts file. Defaults to $env:SystemRoot\System32\drivers\etc\hosts.

.PARAMETER BackupPath
    Specific backup file path to restore from (used with -Restore).
    If omitted with -Restore, the most recent backup in the backup directory is restored.

.PARAMETER BackupDirectory
    Directory where timestamped backups are stored. Defaults to the directory containing the hosts file.

.PARAMETER NoFlushDns
    Switch to skip automatic DNS resolver cache flushing (Clear-DnsClientCache / ipconfig /flushdns).

.EXAMPLE
    .\Manage-HostsFile.ps1 -Add -IpAddress <IP_ADDRESS> -HostNames <DEV_DOMAIN>, <DEV_LOCALHOST>
    Adds or updates mapping with automated pre-modification backup.

.EXAMPLE
    .\Manage-HostsFile.ps1 -Remove -HostNames <DEV_DOMAIN>, <DEV_LOCALHOST>
    Removes mappings for specified hostnames after creating a backup.

.EXAMPLE
    .\Manage-HostsFile.ps1 -Restore
    Restores the hosts file from the latest timestamped backup.

.EXAMPLE
    .\Manage-HostsFile.ps1 -Restore -BackupPath C:\Windows\System32\drivers\etc\hosts.bak.20261101_120000_123
    Restores the hosts file from a specific backup file.
#>

#Requires -RunAsAdministrator

[CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Add')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Add')]
    [switch]$Add,

    [Parameter(Mandatory, ParameterSetName = 'Remove')]
    [Alias('Undo', 'Cancel', 'Delete')]
    [switch]$Remove,

    [Parameter(Mandatory, ParameterSetName = 'Restore')]
    [Alias('Rollback', 'Revert')]
    [switch]$Restore,

    [Parameter(Mandatory, ParameterSetName = 'Add')]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({
        $parsed = $null
        if ([System.Net.IPAddress]::TryParse($_, [ref]$parsed)) {
            $true
        } else {
            throw "Invalid IP address format: '$_'"
        }
    })]
    [string]$IpAddress,

    [Parameter(Mandatory, ParameterSetName = 'Add')]
    [Parameter(Mandatory, ParameterSetName = 'Remove')]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({
        foreach ($name in $_) {
            if ([string]::IsNullOrWhiteSpace($name)) {
                throw "Hostname cannot be empty or whitespace."
            }
            if ($name -notmatch '^[a-zA-Z0-9.-]+$') {
                throw "Invalid hostname format: '$name'. Only alphanumeric characters, dashes, and dots are permitted."
            }
        }
        $true
    })]
    [string[]]$HostNames,

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$HostsPath = $(
        $systemRoot = [System.Environment]::GetEnvironmentVariable('SystemRoot')
        if ([string]::IsNullOrWhiteSpace($systemRoot)) {
            $systemRoot = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::Windows)
        }
        if ([string]::IsNullOrWhiteSpace($systemRoot)) {
            $systemRoot = 'C:\Windows'
        }
        [System.IO.Path]::Combine($systemRoot, 'System32', 'drivers', 'etc', 'hosts')
    ),

    [Parameter(ParameterSetName = 'Restore')]
    [ValidateNotNullOrEmpty()]
    [string]$BackupPath,

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$BackupDirectory = $(
        $systemRoot = [System.Environment]::GetEnvironmentVariable('SystemRoot')
        if ([string]::IsNullOrWhiteSpace($systemRoot)) {
            $systemRoot = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::Windows)
        }
        if ([string]::IsNullOrWhiteSpace($systemRoot)) {
            $systemRoot = 'C:\Windows'
        }
        [System.IO.Path]::Combine($systemRoot, 'System32', 'drivers', 'etc')
    ),

    [Parameter()]
    [switch]$NoFlushDns
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

$modulePath = [System.IO.Path]::Combine($PSScriptRoot, 'Modules', 'HostsManager', 'HostsManager.psd1')
if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
    $modulePath = [System.IO.Path]::Combine($PSScriptRoot, 'Modules', 'HostsManager', 'HostsManager.psm1')
}
if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
    throw "Required module not found at: '$modulePath'."
}
Import-Module -Name $modulePath -Force

try {
    Assert-Administrator

    switch ($PSCmdlet.ParameterSetName) {
        'Add' {
            Add-HostsEntry -Path $HostsPath -IP $IpAddress -Names $HostNames -BackupDir $BackupDirectory
        }
        'Remove' {
            Remove-HostsEntry -Path $HostsPath -Names $HostNames -BackupDir $BackupDirectory
        }
        'Restore' {
            Restore-HostsBackup -Path $HostsPath -BackupFile $BackupPath -BackupDir $BackupDirectory
        }
        default {
            throw "Unsupported parameter set: '$($PSCmdlet.ParameterSetName)'."
        }
    }

    if (-not $NoFlushDns) {
        Invoke-DnsCacheFlush
    }
}
catch {
    Write-Error -Message "Hosts file management error: $_"
    exit 1
}
