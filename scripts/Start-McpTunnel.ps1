<#
.SYNOPSIS
    Establishes or stops a secure SSH port-forwarding tunnel for Supabase Studio MCP on Windows 11.

.DESCRIPTION
    Connects to the specified Supabase Stack target environment (dev, stage, prod) and forwards
    local TCP port 8000 to the remote host loopback interface (127.0.0.1:8000), enabling secure
    Model Context Protocol (MCP) access for AI agents (Cursor, Claude Desktop, Antigravity)
    without exposing the endpoint to the public internet.

.PARAMETER Environment
    Target deployment environment profile. Valid options: dev, stage, prod. Default: dev.

.PARAMETER ConfigFile
    Path to the supabase-stack configuration file. Defaults to ..\config\supabase-stack.conf.

.PARAMETER LocalPort
    Local TCP port to bind the tunnel forward. Default: 8000.

.PARAMETER RemotePort
    Remote destination TCP port on the target host loopback. Default: 8000.

.PARAMETER SshPort
    Override SSH port for the connection. If omitted, resolved from config file.

.PARAMETER HostName
    Override target host IP or hostname. If omitted, resolved from config file.

.PARAMETER User
    Override SSH user for authentication. If omitted, resolved from config file.

.PARAMETER IdentityFile
    Path to the private SSH key identity file for authentication.

.PARAMETER Background
    Starts the SSH tunnel as an independent background process.

.PARAMETER Stop
    Terminates any active SSH tunnel running on the specified LocalPort.

.EXAMPLE
    .\Start-McpTunnel.ps1 -Environment dev
    Starts an interactive foreground SSH tunnel for local development.

.EXAMPLE
    .\Start-McpTunnel.ps1 -Environment stage -Background
    Starts a background SSH tunnel to the staging VPS.

.EXAMPLE
    .\Start-McpTunnel.ps1 -Stop -LocalPort 8000
    Terminates the active SSH tunnel listening on local port 8000.
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Position = 0)]
    [ValidateSet('dev', 'stage', 'prod')]
    [string]$Environment = 'dev',

    [Parameter()]
    [string]$ConfigFile,

    [Parameter()]
    [ValidateRange(1024, 65535)]
    [int]$LocalPort = 8000,

    [Parameter()]
    [ValidateRange(1, 65535)]
    [int]$RemotePort = 8000,

    [Parameter()]
    [ValidateRange(1, 65535)]
    [int]$SshPort = 0,

    [Parameter()]
    [string]$HostName = '',

    [Parameter()]
    [string]$User = '',

    [Parameter()]
    [string]$IdentityFile = '',

    [Parameter()]
    [switch]$Background,

    [Parameter()]
    [switch]$Stop
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

function Get-ConfigurationValue {
    param(
        [Parameter(Mandatory)]
        [string]$ConfigPath,
        [Parameter(Mandatory)]
        [string]$Key
    )

    if (-not (Test-Path -LiteralPath $ConfigPath)) {
        return $null
    }

    $escapedKey = [regex]::Escape($Key)
    $doubleQuotedPattern = "^(?:export\s+)?${escapedKey}=`"([^`"\r\n]*)`"(?:\s+#.*|\s*)$"
    $singleQuotedPattern = "^(?:export\s+)?${escapedKey}='([^'\r\n]*)'(?:\s+#.*|\s*)$"
    $unquotedPattern = "^(?:export\s+)?${escapedKey}=([^\r\n]*)$"
    foreach ($line in Get-Content -LiteralPath $ConfigPath) {
        $trimmed = $line.Trim()
        if ($trimmed.StartsWith('#')) { continue }
        $value = $null
        if ($trimmed -match $doubleQuotedPattern) {
            $value = $Matches[1].Trim()
        }
        elseif ($trimmed -match $singleQuotedPattern) {
            $value = $Matches[1].Trim()
        }
        elseif ($trimmed -match $unquotedPattern) {
            $value = ($Matches[1] -replace '(?:^|\s+)#.*$', '').Trim()
        }
        else {
            continue
        }
        if ([string]::IsNullOrEmpty($value)) {
            return $null
        }
        return $value
    }
    return $null
}

function Test-LocalPortListening {
    param([Parameter(Mandatory)][int]$Port)
    $client = $null
    try {
        $client = [System.Net.Sockets.TcpClient]::new()
        $asyncResult = $client.BeginConnect('127.0.0.1', $Port, $null, $null)
        $success = $asyncResult.AsyncWaitHandle.WaitOne(300, $false)
        if ($success -and $client.Connected) {
            $client.EndConnect($asyncResult)
            return $true
        }
    }
    catch {
        Write-Verbose "Local port $Port is not accepting connections: $($_.Exception.Message)"
    }
    finally {
        if ($null -ne $client) {
            $client.Dispose()
        }
    }
    return $false
}

function Stop-SshPortForward {
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][int]$Port)

    Write-Verbose "Checking for active processes listening on port $Port..."
    $connections = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
    if (-not $connections) {
        Write-Host "No active listener detected on port $Port." -ForegroundColor Yellow
        return
    }

    foreach ($conn in $connections) {
        $owningProcessId = $conn.OwningProcess
        try {
            $proc = Get-Process -Id $owningProcessId -ErrorAction Stop
            if ($PSCmdlet.ShouldProcess("Process $owningProcessId ($($proc.Name)) on port $Port", "Terminate Process")) {
                Stop-Process -Id $owningProcessId -Force
                Write-Host "Successfully terminated tunnel process $owningProcessId ($($proc.Name)) on port $Port." -ForegroundColor Green
            }
        }
        catch {
            Write-Warning "Failed to terminate process $owningProcessId`: $($_.Exception.Message)"
        }
    }
}

# Resolve Configuration
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectRoot = Split-Path -Parent $scriptDir

if (-not $ConfigFile) {
    $ConfigFile = Join-Path $projectRoot 'config\supabase-stack.conf'
    if (-not (Test-Path -LiteralPath $ConfigFile)) {
        $ConfigFile = Join-Path $projectRoot 'config\supabase-stack.conf.example'
    }
}

# Process Stop Action
if ($Stop) {
    Stop-SshPortForward -Port $LocalPort
    return
}

# Resolve Connection Parameters
$envUpper = $Environment.ToUpperInvariant()

$targetHost = $HostName
if (-not $targetHost) {
    $targetHost = Get-ConfigurationValue -ConfigPath $ConfigFile -Key "${envUpper}_HOST"
}
if (-not $targetHost) {
    throw "Target host for environment '$Environment' could not be resolved from $ConfigFile."
}

$targetUser = $User
if (-not $targetUser) {
    $targetUser = Get-ConfigurationValue -ConfigPath $ConfigFile -Key "${envUpper}_USER"
}
if (-not $targetUser) {
    $targetUser = [System.Environment]::UserName
}

$resolvedSshPort = $SshPort
if ($resolvedSshPort -le 0) {
    $isDeployed = Get-ConfigurationValue -ConfigPath $ConfigFile -Key "${envUpper}_DEPLOYED"
    if ($isDeployed -match '^(true|1|yes)$') {
        $portStr = Get-ConfigurationValue -ConfigPath $ConfigFile -Key "${envUpper}_SSH_CUSTOM_PORT"
        if (-not $portStr) { $portStr = '22222' }
        $resolvedSshPort = [int]$portStr
    }
    else {
        $portStr = Get-ConfigurationValue -ConfigPath $ConfigFile -Key "${envUpper}_PORT"
        if (-not $portStr) { $portStr = '22' }
        $resolvedSshPort = [int]$portStr
    }
}

$targetKey = $IdentityFile
if (-not $targetKey) {
    $targetKey = Get-ConfigurationValue -ConfigPath $ConfigFile -Key "${envUpper}_SSH_KEY"
}

# Check if port is already occupied
if (Test-LocalPortListening -Port $LocalPort) {
    throw "Local port $LocalPort is already in use. Run with -Stop -LocalPort $LocalPort to clear it, or specify a different -LocalPort."
}

Write-Host "==============================================================================" -ForegroundColor Cyan
Write-Host " Supabase Stack - Secure MCP SSH Tunnel (Windows 11)" -ForegroundColor Cyan
Write-Host " Environment: $Environment | Target: ${targetUser}@${targetHost}:${resolvedSshPort}" -ForegroundColor Cyan
Write-Host " Routing: http://127.0.0.1:${LocalPort} -> Remote 127.0.0.1:${RemotePort}" -ForegroundColor Cyan
Write-Host "==============================================================================" -ForegroundColor Cyan

# Build SSH arguments
$sshArgs = @(
    '-N',
    '-L', "${LocalPort}:127.0.0.1:${RemotePort}",
    '-p', "$resolvedSshPort",
    '-o', 'ExitOnForwardFailure=yes',
    '-o', 'ServerAliveInterval=15',
    '-o', 'ServerAliveCountMax=4',
    '-o', 'ConnectTimeout=15'
)

if ($targetKey) {
    $homeDir = if (-not [string]::IsNullOrWhiteSpace($HOME)) { $HOME } else { [System.Environment]::GetFolderPath('UserProfile') }
    if ($targetKey -eq '~') {
        $targetKey = $homeDir
    }
    elseif ($targetKey -match '^~[\\/]') {
        $targetKey = Join-Path $homeDir ($targetKey.Substring(2))
    }
    if (Test-Path -LiteralPath $targetKey) {
        $sshArgs += @('-i', $targetKey)
    }
}

$sshArgs += "${targetUser}@${targetHost}"

if ($PSCmdlet.ShouldProcess("${targetUser}@${targetHost} (LocalPort: $LocalPort)", "Start SSH Tunnel")) {
    if ($Background) {
        $procInfo = New-Object System.Diagnostics.ProcessStartInfo
        $procInfo.FileName = 'ssh'
        if ($null -ne $procInfo.PSObject.Properties['ArgumentList']) {
            foreach ($arg in $sshArgs) {
                $null = $procInfo.ArgumentList.Add($arg)
            }
        }
        else {
            $quotedArgs = foreach ($arg in $sshArgs) {
                if ($arg -match '[\s"]') {
                    '"' + ($arg -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
                }
                else {
                    $arg
                }
            }
            $procInfo.Arguments = ($quotedArgs -join ' ')
        }
        $procInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
        $procInfo.CreateNoWindow = $true
        $procInfo.UseShellExecute = $false

        $proc = [System.Diagnostics.Process]::Start($procInfo)
        if ($null -eq $proc) {
            throw "Failed to launch background ssh process."
        }
        Start-Sleep -Milliseconds 800

        if (Test-LocalPortListening -Port $LocalPort) {
            Write-Host "SSH Tunnel successfully started in background (PID: $($proc.Id)) on port $LocalPort." -ForegroundColor Green
            Write-Host "To stop the tunnel, run: .\scripts\Start-McpTunnel.ps1 -Stop -LocalPort $LocalPort" -ForegroundColor Cyan
        }
        else {
            Write-Warning "SSH Tunnel process started, but port $LocalPort is not yet listening. Check target reachability."
        }
    }
    else {
        Write-Host "Starting foreground tunnel. Press Ctrl+C to terminate." -ForegroundColor Yellow
        & ssh @sshArgs
    }
}
