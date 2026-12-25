# ==============================================================================
# HostsManager.psm1 - Windows Hosts File Management & Backup Engine
# ==============================================================================

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

function Assert-Administrator {
    [CmdletBinding()]
    param()

    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    $isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

    if (-not $isAdmin) {
        throw "Administrator privileges are required to modify the Windows hosts file. Please run PowerShell as Administrator."
    }
}

function New-HostsBackup {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [string]$SourcePath,

        [Parameter(Mandatory)]
        [string]$DestinationDirectory
    )

    if (-not (Test-Path -LiteralPath $SourcePath -PathType Leaf)) {
        throw "Source hosts file not found at '$SourcePath'."
    }

    $timestamp = (Get-Date).ToString('yyyyMMdd_HHmmss_fff')
    $backupFileName = "hosts.bak.$timestamp"
    $timestampedBackup = [System.IO.Path]::Combine($DestinationDirectory, $backupFileName)
    $standardBackup = [System.IO.Path]::Combine($DestinationDirectory, 'hosts.bak')

    if ($PSCmdlet.ShouldProcess($SourcePath, "Create backup at '$timestampedBackup'")) {
        if (-not (Test-Path -LiteralPath $DestinationDirectory -PathType Container)) {
            $null = New-Item -Path $DestinationDirectory -ItemType Directory -Force
        }
        Copy-Item -LiteralPath $SourcePath -Destination $timestampedBackup -Force
        Copy-Item -LiteralPath $SourcePath -Destination $standardBackup -Force
        Write-Verbose -Message "Timestamped backup created: $timestampedBackup"
        Write-Verbose -Message "Standard rollback backup updated: $standardBackup"
    }

    return $timestampedBackup
}

function Backup-HostsFile {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [string]$SourcePath,

        [Parameter(Mandatory)]
        [string]$DestinationDirectory
    )

    New-HostsBackup -SourcePath $SourcePath -DestinationDirectory $DestinationDirectory
}

function Find-LatestHostsBackup {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$SearchDirectory
    )

    if (-not (Test-Path -LiteralPath $SearchDirectory -PathType Container)) {
        return $null
    }

    $backups = @(Get-ChildItem -LiteralPath $SearchDirectory -Filter 'hosts.bak.*' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^hosts\.bak\.\d{8}_\d{6}_\d{3}$' } |
        Sort-Object -Property @{ Expression = 'LastWriteTime'; Descending = $true }, @{ Expression = 'Name'; Descending = $true })

    if ($backups.Count -gt 0) {
        return $backups[0].FullName
    }

    $fallbackBackup = [System.IO.Path]::Combine($SearchDirectory, 'hosts.bak')
    if (Test-Path -LiteralPath $fallbackBackup -PathType Leaf) {
        return $fallbackBackup
    }

    return $null
}

function Invoke-DnsCacheFlush {
    [CmdletBinding(SupportsShouldProcess)]
    param()

    if ($PSCmdlet.ShouldProcess('DNS Resolver Cache', 'Flush cache')) {
        try {
            if (Get-Command -Name Clear-DnsClientCache -ErrorAction SilentlyContinue) {
                Clear-DnsClientCache -ErrorAction Stop
                Write-Verbose -Message "DNS cache flushed via Clear-DnsClientCache."
                return
            }
        }
        catch {
            Write-Verbose -Message "Clear-DnsClientCache failed, falling back to ipconfig /flushdns: $_"
        }

        $ipconfig = Get-Command -Name 'ipconfig.exe' -ErrorAction SilentlyContinue
        if ($ipconfig) {
            & $ipconfig.Source /flushdns | Out-Null
            if ($LASTEXITCODE -ne 0) {
                Write-Warning -Message "ipconfig /flushdns exited with code $LASTEXITCODE."
            } else {
                Write-Verbose -Message "DNS cache flushed via ipconfig /flushdns."
            }
        }
    }
}

function Add-HostsEntry {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$IP,

        [Parameter(Mandatory)]
        [string[]]$Names,

        [Parameter(Mandatory)]
        [string]$BackupDir
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Hosts file does not exist at '$Path'."
    }

    $rawLines = Get-Content -LiteralPath $Path -Encoding UTF8
    $normalizedNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($name in $Names) {
        $null = $normalizedNames.Add($name.Trim())
    }

    $filteredLines = [System.Collections.Generic.List[string]]::new()
    foreach ($line in $rawLines) {
        $commentIndex = $line.IndexOf('#')
        $comment = ''
        $content = $line
        if ($commentIndex -ge 0) {
            $comment = ' ' + $line.Substring($commentIndex).Trim()
            $content = $line.Substring(0, $commentIndex)
        }

        $trimmed = $content.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed)) {
            $filteredLines.Add($line)
            continue
        }

        $parts = $trimmed -split '\s+'
        if ($parts.Length -lt 2) {
            $filteredLines.Add($line)
            continue
        }

        $lineIp = $parts[0]
        $remainingHosts = [System.Collections.Generic.List[string]]::new()
        for ($i = 1; $i -lt $parts.Length; $i++) {
            $hostItem = $parts[$i]
            if (-not $normalizedNames.Contains($hostItem)) {
                $remainingHosts.Add($hostItem)
            }
        }

        if ($remainingHosts.Count -gt 0) {
            $reconstructedLine = ("{0,-16} {1}{2}" -f $lineIp, ($remainingHosts -join ' '), $comment).TrimEnd()
            $filteredLines.Add($reconstructedLine)
        }
    }

    $newEntry = "{0,-16} {1}" -f $IP, ($Names -join ' ')
    $filteredLines.Add($newEntry)

    if ($PSCmdlet.ShouldProcess($Path, "Add host mapping '$newEntry'")) {
        $backupCreated = New-HostsBackup -SourcePath $Path -DestinationDirectory $BackupDir
        Write-Host "[INFO] Hosts backup created: $backupCreated" -ForegroundColor Cyan
        $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
        [System.IO.File]::WriteAllLines($Path, $filteredLines.ToArray(), $utf8NoBom)
        Write-Host "[INFO] Successfully added entry to '$Path':" -ForegroundColor Green
        Write-Host "       $newEntry" -ForegroundColor White
    }
}

function Remove-HostsEntry {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string[]]$Names,

        [Parameter(Mandatory)]
        [string]$BackupDir
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Hosts file does not exist at '$Path'."
    }

    $rawLines = Get-Content -LiteralPath $Path -Encoding UTF8
    $normalizedNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($name in $Names) {
        $null = $normalizedNames.Add($name.Trim())
    }

    $filteredLines = [System.Collections.Generic.List[string]]::new()
    $removedCount = 0

    foreach ($line in $rawLines) {
        $commentIndex = $line.IndexOf('#')
        $comment = ''
        $content = $line
        if ($commentIndex -ge 0) {
            $comment = ' ' + $line.Substring($commentIndex).Trim()
            $content = $line.Substring(0, $commentIndex)
        }

        $trimmed = $content.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed)) {
            $filteredLines.Add($line)
            continue
        }

        $parts = $trimmed -split '\s+'
        if ($parts.Length -lt 2) {
            $filteredLines.Add($line)
            continue
        }

        $lineIp = $parts[0]
        $remainingHosts = [System.Collections.Generic.List[string]]::new()
        $lineHadMatch = $false

        for ($i = 1; $i -lt $parts.Length; $i++) {
            $hostItem = $parts[$i]
            if ($normalizedNames.Contains($hostItem)) {
                $lineHadMatch = $true
                $removedCount++
            } else {
                $remainingHosts.Add($hostItem)
            }
        }

        if ($remainingHosts.Count -gt 0) {
            $reconstructedLine = ("{0,-16} {1}{2}" -f $lineIp, ($remainingHosts -join ' '), $comment).TrimEnd()
            $filteredLines.Add($reconstructedLine)
        } elseif (-not $lineHadMatch) {
            $filteredLines.Add($line)
        }
    }

    if ($removedCount -eq 0) {
        Write-Host "[INFO] No matching hostnames found to remove in '$Path'." -ForegroundColor Yellow
        return
    }

    if ($PSCmdlet.ShouldProcess($Path, "Remove mapping for hostnames: $($Names -join ', ')")) {
        $backupCreated = New-HostsBackup -SourcePath $Path -DestinationDirectory $BackupDir
        Write-Host "[INFO] Hosts backup created: $backupCreated" -ForegroundColor Cyan
        $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
        [System.IO.File]::WriteAllLines($Path, $filteredLines.ToArray(), $utf8NoBom)
        Write-Host "[INFO] Successfully removed mappings for: $($Names -join ', ') from '$Path'" -ForegroundColor Green
    }
}

function Restore-HostsBackup {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter()]
        [string]$BackupFile,

        [Parameter(Mandatory)]
        [string]$BackupDir
    )

    $resolvedBackup = $BackupFile
    if ([string]::IsNullOrWhiteSpace($resolvedBackup)) {
        $resolvedBackup = Find-LatestHostsBackup -SearchDirectory $BackupDir
        if ([string]::IsNullOrWhiteSpace($resolvedBackup)) {
            throw "No valid hosts backup (hosts.bak.YYYYMMDD_HHMMSS_mmm) found in directory '$BackupDir'."
        }
    } else {
        if (-not (Test-Path -LiteralPath $resolvedBackup -PathType Leaf)) {
            $candidate = [System.IO.Path]::Combine($BackupDir, $resolvedBackup)
            if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                $resolvedBackup = $candidate
            }
        }
        $backupName = Split-Path -Leaf $resolvedBackup
        if ($backupName -notmatch '^hosts\.bak\.\d{8}_\d{6}_\d{3}$' -and $backupName -ne 'hosts.bak') {
            Write-Verbose -Message "Restoring from custom backup file: $backupName"
        }
    }

    if (-not (Test-Path -LiteralPath $resolvedBackup -PathType Leaf)) {
        throw "Specified backup file not found at '$resolvedBackup'."
    }

    if ($PSCmdlet.ShouldProcess($Path, "Restore hosts file from '$resolvedBackup'")) {
        if (Test-Path -LiteralPath $Path -PathType Leaf) {
            if (-not (Test-Path -LiteralPath $BackupDir -PathType Container)) {
                $null = New-Item -Path $BackupDir -ItemType Directory -Force
            }
            $timestamp = (Get-Date).ToString('yyyyMMdd_HHmmss_fff')
            $preRestoreBackup = [System.IO.Path]::Combine($BackupDir, "hosts.bak.pre_restore_$timestamp")
            Copy-Item -LiteralPath $Path -Destination $preRestoreBackup -Force
            Write-Verbose -Message "Safety snapshot of current hosts saved to '$preRestoreBackup'."
        }
        Copy-Item -LiteralPath $resolvedBackup -Destination $Path -Force
        Write-Host "[INFO] Successfully restored hosts file from:" -ForegroundColor Green
        Write-Host "       $resolvedBackup" -ForegroundColor White
    }
}

Export-ModuleMember -Function @(
    'Assert-Administrator',
    'New-HostsBackup',
    'Backup-HostsFile',
    'Find-LatestHostsBackup',
    'Invoke-DnsCacheFlush',
    'Add-HostsEntry',
    'Remove-HostsEntry',
    'Restore-HostsBackup'
)
