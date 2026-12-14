<#
.SYNOPSIS
    Upgrades an older Liongard Agent in place by running the agent's own updater, without reinstalling it.

.DESCRIPTION
    Reinstalling an agent older than 5.3.0 can create a duplicate agent record in Liongard. This script
    instead starts the updater the agent already has (the \Liongard\LiongardAgentUpdater scheduled task,
    which normally runs once a day), waits for it to finish, and checks the version again.
    - Stops without changes on Windows 7 and older, and on Windows Server 2012 R2 and older.
    - Stops without changes when no agent is installed, or when it is already at $TargetVersion or newer.
    - Changes nothing itself: no download, no install, no uninstall, no files written. Output goes to the
      console (your RMM's script output).
    - After an update, notes when the agent has no MachineID (agents first installed before 5.3): reinstalling
      such an agent later may create a duplicate record.
    Exit codes: 0 updated or already current, 1 the update failed or the version did not change,
    2 skipped (unsupported Windows version, or no agent installed). Details are in the README under .LINK.

.NOTES
    Requires:     Windows PowerShell 4.0 or later (5.1 recommended), run as SYSTEM or an elevated administrator.
                  No tokens and no settings to fill in.
    Author:       Liongard Partner Support
    Last updated: 2026-12-14

.LINK
    https://github.com/liongard/agent-scripts/blob/main/windows/README.md
#>

#requires -Version 4.0

# ---- Partner configuration (optional) ----
$TargetVersion  = '5.5.0'   # Agents at this version or newer are left alone.
$TimeoutMinutes = 20        # How long to wait for the updater to finish.

$TaskFolder = '\Liongard'
$TaskName   = 'LiongardAgentUpdater'

function Write-LG([string]$Message) { Write-Output ('{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message) }

function Get-LGVersion {   # Highest DisplayVersion of the 'Liongard Agent' uninstall entries (both registry views); MSI entries before the EXE bundle's.
    $found = foreach ($view in 'Registry64', 'Registry32') {
        $root = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', $view).OpenSubKey('SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall')
        foreach ($name in @(if ($root) { $root.GetSubKeyNames() })) {
            $k = $root.OpenSubKey($name)
            if (-not $k -or [string]$k.GetValue('DisplayName') -ne 'Liongard Agent') { continue }
            $v = $null
            if ([version]::TryParse([string]$k.GetValue('DisplayVersion'), [ref]$v)) {
                New-Object psobject -Property @{ Version = $v; Bundle = ($null -ne $k.GetValue('BundleUpgradeCode')) }
            }
        }
    }
    $msi = @($found | Where-Object { -not $_.Bundle })
    $pick = if ($msi.Count) { $msi } else { @($found) }
    $pick | Sort-Object Version -Descending | Select-Object -First 1 -ExpandProperty Version
}

function Get-LGTask {   # The updater task through the Task Scheduler COM API (Get-ScheduledTask can hang). $null when it doesn't exist.
    try { $ts = New-Object -ComObject Schedule.Service; $ts.Connect(); $ts.GetFolder($TaskFolder).GetTask($TaskName) } catch { $null }
}

function Test-LGHasMachineId {   # The agent's identity value; agents first installed before 5.3 don't have it.
    foreach ($view in 'Registry32', 'Registry64') {
        $k = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', $view).OpenSubKey('SOFTWARE\Liongard\LiongardAgent\MachineID')
        if ($k -and $k.GetValue('AgentGuid')) { return $true }
    }
    $false
}

function Test-LGBusy {   # Updater task queued or running, updater process running, or a Windows Installer process working on a Liongard package.
    $task = Get-LGTask   # Missing for a few seconds mid-upgrade, while the MSI re-creates it.
    if ($task -and $task.State -in 2, 4) { return $true }   # 2 = queued, 4 = running
    if (Get-Process -Name 'LiongardAgentUpdater' -ErrorAction SilentlyContinue) { return $true }
    [bool](Get-CimInstance Win32_Process -Filter "Name = 'msiexec.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -match '(?i)liongard' })
}

# ---- 1. Run context ----
$identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
$isAdmin  = (New-Object System.Security.Principal.WindowsPrincipal($identity)).IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
if ($identity.User.Value -ne 'S-1-5-18' -and -not $isAdmin) {
    Write-LG "Run this script as SYSTEM or from an elevated administrator session (current identity: $($identity.Name))."
    exit 1
}

# ---- 2. Supported Windows version ----
# Workstations: Windows 8 (build 9200) and newer. Servers: newer than Windows Server 2012 R2 (build 9600), i.e. 2016 and newer.
$os = Get-CimInstance Win32_OperatingSystem
$build = [int]$os.BuildNumber
$isServer = [int]$os.ProductType -ne 1
Write-LG "Windows: $($os.Caption) (build $build)."
if ((-not $isServer -and $build -lt 9200) -or ($isServer -and $build -le 9600)) {
    Write-LG 'This Windows version is not supported by the Liongard Agent (Windows 7 and older, Windows Server 2012 R2 and older). No update attempted.'
    exit 2
}

# ---- 3. Installed version ----
$before = Get-LGVersion
if (-not $before) {
    Write-LG 'No Liongard Agent is installed (no "Liongard Agent" uninstall entry). Nothing to update. To install it, use LGAgentInstall-MSI-Simple.ps1.'
    exit 2
}
Write-LG "Installed agent version: $before. Target: $TargetVersion or newer."
if ($before -ge [version]$TargetVersion) {
    Write-LG 'The agent is already current. Nothing to do.'
    exit 0
}

# ---- 4. Run the updater ----
$task = Get-LGTask
if (-not $task) {
    Write-LG "The updater task $TaskFolder\$TaskName is missing, so the agent can't update itself. Run LGAgentCleanInstall-MSI-Simple.ps1 instead."
    exit 1
}
foreach ($a in @($task.Definition.Actions)) { if ($a.Type -eq 0) { Write-LG ("Updater task runs: " + ("$($a.Path) $($a.Arguments)").Trim()) } }
if ($task.State -eq 1) {
    Write-LG "Could not start the updater task: $TaskFolder\$TaskName is disabled. Enable it, or run LGAgentCleanInstall-MSI-Simple.ps1 instead."
    exit 1
}
if ($task.State -in 2, 4) {
    Write-LG 'The updater task is already running. Waiting for it to finish.'
} else {
    try { [void]$task.Run($null); Write-LG 'Started the updater task.' }
    catch { Write-LG "Could not start the updater task: $($_.Exception.Message)"; exit 1 }
}

# ---- 5. Wait until the updater and any Liongard installer are done ----
# The updater may hand off to Windows Installer and exit, so "done" means nothing has been busy for a minute in a row.
$deadline = (Get-Date).AddMinutes($TimeoutMinutes)
$idle = 0
Start-Sleep -Seconds 10
while ((Get-Date) -lt $deadline -and $idle -lt 6) {
    if (Test-LGBusy) { $idle = 0 } else { $idle++ }
    Start-Sleep -Seconds 10
}
if ($idle -lt 6) { Write-LG "The updater was still running after $TimeoutMinutes minutes. Check the version again later." }

# ---- 6. Result ----
$after = Get-LGVersion
$service = Get-Service -Name 'roaragent.exe' -ErrorAction SilentlyContinue
Write-LG "Agent service: $(if ($service) { $service.Status } else { 'not found' })."
if ($after -and $after -gt $before) {
    Write-LG "Updated the agent from $before to $after."
    if ($after -lt [version]$TargetVersion) { Write-LG "WARN: $after is still older than $TargetVersion. The updater installs the version Liongard currently offers." }
    if (-not (Test-LGHasMachineId)) { Write-LG 'NOTE: this agent has no MachineID (it was first installed before 5.3). Reinstalling it later may create a duplicate record in Liongard; update it in place with this script instead.' }
    exit 0
}
Write-LG "The agent version did not change (still $(if ($after) { $after } else { 'not found' }))."
Write-LG 'Check the updater install logs (LiongardAgent<version>*.log) in C:\ProgramData\LionGard\Cache, or run LGAgentDiag.ps1 and send the bundle to Liongard Partner Support.'
exit 1
