# Forced-reinstall tests: off by default, force applies only to a Healthy agent, config errors stop the run, only the forced path resets the identity, Credential Manager cleanup disabled (#8).
# Usage: pwsh -NoProfile -File tests/Test-ForceReinstall.ps1
param([string]$RepoRoot = (Split-Path $PSScriptRoot -Parent))

$fail = 0
function Test-Case([string]$Name, [bool]$Ok) {
    if ($Ok) { Write-Output "ok    $Name" } else { Write-Output "FAIL  $Name"; $script:fail++ }
}

$defaults = @(
    @('windows/LGAgentCleanInstall-MSI-Simple.ps1', '(?m)^\$ForceReinstall\s*=\s*\$false\b'),
    @('linux/LGAgentInstall-Linux.sh',               '(?m)^FORCE_REINSTALL=false$'),
    @('macos/LGAgentInstall-macOS.sh',               '(?m)^FORCE_REINSTALL=false$')
)
foreach ($case in $defaults) {
    $text = Get-Content -LiteralPath (Join-Path $RepoRoot $case[0]) -Raw
    Test-Case "$($case[0]): force reinstall is off by default" ($text -match $case[1])
}

$script = Join-Path $RepoRoot 'windows/LGAgentCleanInstall-MSI-Simple.ps1'
$ast = [System.Management.Automation.Language.Parser]::ParseFile($script, [ref]$null, [ref]$null)
foreach ($name in 'Invoke-LGStaleCleanup', 'Remove-LGStoredCredential', 'ConvertTo-LGBool', 'Select-LGForceReinstall', 'Invoke-LGIdentityReset', 'Assert-LGNotProtected') {
    $def = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
    if (-not $def) { Write-Output "FAIL  $name not found in $script"; exit 1 }
    . ([scriptblock]::Create($def.Extent.Text))
}

# Endpoint steps are stubbed so the test runs anywhere. Exit-LG throws, so a test sees the exit code and message.
$script:LogLines = New-Object System.Collections.Generic.List[string]
$script:Calls = New-Object System.Collections.Generic.List[string]
function Write-LGLog([string]$Message) { $script:LogLines.Add($Message) }
function Exit-LG([int]$Code, [string]$Message) { throw "EXIT $Code $Message" }
function Stop-LGProcess { $script:Calls.Add('Stop-LGProcess') }
function Remove-LGStaleFolder($Products) { $script:Calls.Add('Remove-LGStaleFolder') }
$realCredential = ${function:Remove-LGStoredCredential}
function Remove-LGStoredCredential { $script:Calls.Add('Remove-LGStoredCredential') }
function Invoke-Exit([scriptblock]$Block) {   # Runs $Block; returns 'EXIT <code> <message>' when it exits, else its output.
    try { & $Block } catch { "$($_.Exception.Message)" }
}

$healthy  = [pscustomobject]@{ State = 'Healthy'; Products = @(); Service = [pscustomobject]@{ Exists = $false }; Cache = @() }
$updating = [pscustomobject]@{ State = 'Updating'; Products = @(); Service = [pscustomobject]@{ Exists = $false }; Cache = @() }
$stale    = [pscustomobject]@{ State = 'Stale'; Products = @(); Service = [pscustomobject]@{ Exists = $false }; Cache = @() }

# Invoke-LGStaleCleanup: a healthy agent is removed only with -Force.
$threw = $false
try { Invoke-LGStaleCleanup $healthy -Simple } catch { $threw = $_.Exception.Message -like "*refused for state 'Healthy'*" }
Test-Case 'Healthy agent without -Force is refused' $threw
Test-Case 'Healthy agent without -Force changes nothing' ($script:Calls.Count -eq 0)
$script:LogLines.Clear()
$threw = $false
try { Invoke-LGStaleCleanup $healthy -Simple -Force } catch { $threw = $true }
Test-Case 'Healthy agent with -Force is cleaned up' (-not $threw -and ($script:Calls -join ',') -eq 'Stop-LGProcess,Remove-LGStaleFolder,Remove-LGStoredCredential')
Test-Case 'Forced cleanup logs the removed state' (@($script:LogLines | Where-Object { $_ -like 'ForceReinstall: removing the Healthy agent*' }).Count -eq 1)
$script:LogLines.Clear()
& $realCredential
Test-Case 'Credential Manager cleanup stays disabled (#8)' (@($script:LogLines | Where-Object { $_ -like 'Credential Manager cleanup is disabled*' }).Count -eq 1)

# ForceReinstall accepts only true or false.
Test-Case 'ForceReinstall $true is true' ((ConvertTo-LGBool $true 'ForceReinstall') -eq $true)
Test-Case 'ForceReinstall $false is false' ((ConvertTo-LGBool $false 'ForceReinstall') -eq $false)
Test-Case "ForceReinstall 'false' (string) is false" ((ConvertTo-LGBool 'false' 'ForceReinstall') -eq $false)
Test-Case "ForceReinstall 'True' (string) is true" ((ConvertTo-LGBool 'True' 'ForceReinstall') -eq $true)
foreach ($bad in 'yes', '1', '', 'falsey') {
    Test-Case "ForceReinstall '$bad' exits 1" ((Invoke-Exit { ConvertTo-LGBool $bad 'ForceReinstall' }) -like 'EXIT 1 Configuration value `[ForceReinstall`] must be*Nothing was changed.')
}
Test-Case 'ForceReinstall 1 (number) exits 1' ((Invoke-Exit { ConvertTo-LGBool 1 'ForceReinstall' }) -like 'EXIT 1 *ForceReinstall*')

# Select-LGForceReinstall: force applies only to a Healthy agent, and an Updating agent always stops the run.
$ForceReinstall = $true
$script:Calls.Clear()
Test-Case 'Healthy with force on: forced' ((Invoke-Exit { Select-LGForceReinstall $healthy }) -eq $true)
Test-Case 'Stale with force on: normal stale path' ((Invoke-Exit { Select-LGForceReinstall $stale }) -eq $false)
Test-Case 'Updating with force on exits 1' ((Invoke-Exit { Select-LGForceReinstall $updating }) -like 'EXIT 1 An agent update is still in progress*Nothing was changed*')
$ForceReinstall = $false
Test-Case 'Force off: healthy agent is not forced' ((Invoke-Exit { Select-LGForceReinstall $healthy }) -eq $false)
Test-Case 'Updating with force off exits 1' ((Invoke-Exit { Select-LGForceReinstall $updating }) -like 'EXIT 1 An agent update is still in progress*')
Test-Case 'The force decision changes nothing' ($script:Calls.Count -eq 0)

# Invoke-LGIdentityReset: deletes AgentGuid from the 3 places the MSI reads or heals it, on fake keys.
$script:Reg = @{}
function New-FakeKey([string]$Id, [bool]$Stuck) {
    $k = [pscustomobject]@{ Id = $Id; Stuck = $Stuck }
    $k | Add-Member ScriptMethod GetValue { param($n) $script:Reg[$this.Id] }
    $k | Add-Member ScriptMethod DeleteValue { param($n, $t) if (-not $this.Stuck) { $script:Reg.Remove($this.Id) } }
    $k | Add-Member ScriptMethod Close { }
    $k
}
$script:Stuck = ''
function Open-LGIdentityKey([string]$View, [string]$SubKey, [bool]$Writable) { $id = "$View|$SubKey"; if ($script:Reg.ContainsKey($id)) { New-FakeKey $id ($id -eq $script:Stuck) } }
$m32 = 'Registry32|SOFTWARE\Liongard\LiongardAgent\MachineID'; $m64 = 'Registry64|SOFTWARE\Liongard\LiongardAgent\MachineID'; $p64 = 'Registry64|SOFTWARE\Liongard\LiongardAgent'
$script:Reg[$m32] = '11111111-1111-1111-1111-111111111111'; $script:Reg[$m64] = '22222222-2222-2222-2222-222222222222'; $script:Reg[$p64] = '11111111-1111-1111-1111-111111111111'
$script:LogLines.Clear(); $script:LGIdentityReset = $false
$r = Invoke-Exit { Invoke-LGIdentityReset }
Test-Case 'Identity reset: AgentGuid deleted in both views and the 64-bit parent key' (-not ($r -like 'EXIT*') -and $script:Reg.Count -eq 0)
Test-Case 'Identity reset: one log line names the old identity and a new device' (@($script:LogLines | Where-Object { $_ -eq 'ForceReinstall: removed agent identity AgentGuid 11111111-1111-1111-1111-111111111111, 22222222-2222-2222-2222-222222222222. The agent will register as a new device.' }).Count -eq 1)
Test-Case 'Identity reset: the exit log reports the reset' ($script:LGIdentityReset -eq $true)
$script:LogLines.Clear()
$r = Invoke-Exit { Invoke-LGIdentityReset }
Test-Case 'Identity reset with no identity: logs none found, no exit' (-not ($r -like 'EXIT*') -and @($script:LogLines | Where-Object { $_ -like '*AgentGuid (none found). The agent will register as a new device.' }).Count -eq 1)
$script:Reg[$m32] = '33333333-3333-3333-3333-333333333333'; $script:Stuck = $m32
Test-Case 'Identity reset that cannot delete exits 1 before the install' ((Invoke-Exit { Invoke-LGIdentityReset }) -like 'EXIT 1 ForceReinstall: the agent was removed, but its identity AgentGuid could not be deleted from SOFTWARE\Liongard\LiongardAgent\MachineID (Registry32)*Not installing*')
$script:Stuck = ''; $script:Reg.Clear()

# Without force, the identity stays protected: cleanup refuses it and never calls the reset.
$Protected = @([regex]::Match((Get-Content -LiteralPath $script -Raw), '(?m)^\$Protected\s*=\s*(.+?)\s*#').Groups[1].Value -split ',' | ForEach-Object { $_.Trim().Trim("'") })
foreach ($path in 'HKLM:\SOFTWARE\WOW6432Node\Liongard\LiongardAgent\MachineID', 'HKEY_LOCAL_MACHINE\SOFTWARE\Liongard\LiongardAgent', 'HKLM\SOFTWARE') {
    $threw = $false; try { Assert-LGNotProtected $path } catch { $threw = $_.Exception.Message -like 'Refusing to modify protected Liongard identity path*' }
    Test-Case "Cleanup still refuses identity path $path" $threw
}
$cleanupText = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Invoke-LGStaleCleanup' }, $true).Extent.Text
Test-Case 'Stale cleanup never resets the identity' ($cleanupText -notmatch 'Invoke-LGIdentityReset|AgentGuid')

# The main flow decides (and can exit) before the download and before any cleanup.
$main = Get-Content -LiteralPath $script -Raw
$main = $main.Substring($main.IndexOf('# ---- Main ----'))
$at = { param($pattern) [regex]::Match($main, $pattern).Index }
Test-Case 'Main: the config check runs before the state check' ((& $at 'ConvertTo-LGBool \$ForceReinstall') -gt 0 -and (& $at 'ConvertTo-LGBool \$ForceReinstall') -lt (& $at 'Get-LGState'))
Test-Case 'Main: the config check runs before the legacy cleanup' ((& $at 'ConvertTo-LGBool \$ForceReinstall') -lt (& $at 'Invoke-LiongardLegacyCleanup'))
Test-Case 'Main: the force decision runs before the download' ((& $at 'Select-LGForceReinstall') -gt 0 -and (& $at 'Select-LGForceReinstall') -lt (& $at 'Invoke-WebRequest'))
Test-Case 'Main: the download runs before any cleanup' ((& $at 'Invoke-WebRequest') -lt (& $at 'Invoke-LGStaleCleanup'))
$forceBlock = [regex]::Match($main, '(?s)if \(\$force\) \{.*?\n\}').Value
Test-Case 'Main: the identity reset runs once, only in the forced block, after the removal' ([regex]::Matches($main, 'Invoke-LGIdentityReset').Count -eq 1 -and $forceBlock -match '(?s)Invoke-LGStaleCleanup[^\n]*-Force\s*\n\s*Invoke-LGIdentityReset')
Test-Case 'Main: the identity reset runs before msiexec' ((& $at 'Invoke-LGIdentityReset') -lt (& $at 'Start-Process msiexec'))

# Linux: the real config check under bash.
$bash = Get-Command bash -ErrorAction SilentlyContinue
if (-not $bash) {
    Write-Output 'FAIL  Linux cases need bash on PATH'; $fail++
}
else {
    $linux = Join-Path $RepoRoot 'linux/LGAgentInstall-Linux.sh'
    $harness = @'
src="$1"
eval "$(sed -n '/^assert_config_value() {/,/^}/p;/^validate_config() {/,/^}/p' "$src")"
log_info() { echo "INFO $*"; }; log_error() { echo "ERROR $*"; }; log_warn() { :; }; log_step() { :; }; log_ok() { :; }
INSTANCE_PREFIX=us9 API_TOKEN_KEY=k API_TOKEN_SECRET=s AGENT_TOKEN_KEY=a AGENT_TOKEN_SECRET=b INCLUDE_ENVIRONMENT_VALUE=false MINIMUM_REMOTE_DELETION_SCORE=50
validate_config; echo "validated"
'@
    function Invoke-Linux([string]$Value) {
        $env:FORCE_REINSTALL = $Value
        $out = & $bash.Source -c $harness 'harness' $linux 2>&1
        $code = $LASTEXITCODE
        Remove-Item env:FORCE_REINSTALL -ErrorAction SilentlyContinue
        [pscustomobject]@{ Text = ($out -join "`n"); Code = $code }
    }
    foreach ($value in 'false', 'true') {
        $r = Invoke-Linux $value
        Test-Case "Linux: FORCE_REINSTALL=$value passes the config check" ($r.Code -eq 0 -and $r.Text -match 'validated')
    }
    foreach ($value in 'yes', 'TRUE', '1') {
        $r = Invoke-Linux $value
        Test-Case "Linux: FORCE_REINSTALL=$value exits 2 (configuration error)" ($r.Code -eq 2 -and $r.Text -match 'FORCE_REINSTALL must be true or false')
    }

    # reset_agent_identity on a temp identity file and config path.
    $resetHarness = @'
src="$1" dir="$2" case="$3"
eval "$(sed -n '/^reset_agent_identity() {/,/^}/p' "$src")"
log_info() { echo "INFO $*"; }; log_error() { echo "ERROR $*"; }
AGENT_IDENTITY_FILE="$dir/.machine-guid" AGENT_CONFIG_PATH="$dir/.config"
printf 'aaaa-old-guid\n' > "$AGENT_IDENTITY_FILE"
[ "$case" = config ] && : > "$AGENT_CONFIG_PATH"
reset_agent_identity; echo "returned"; [ -e "$AGENT_IDENTITY_FILE" ] && echo "identity present" || echo "identity gone"
'@
    function Invoke-LinuxReset([string]$Case) {
        $dir = Join-Path ([IO.Path]::GetTempPath()) ("lgfr-" + [guid]::NewGuid()); New-Item -ItemType Directory -Path $dir | Out-Null
        $out = & $bash.Source -c $resetHarness 'harness' $linux $dir $Case 2>&1; $code = $LASTEXITCODE
        $left = Test-Path -LiteralPath (Join-Path $dir '.machine-guid'); Remove-Item -Recurse -Force -LiteralPath $dir
        [pscustomobject]@{ Text = ($out -join "`n"); Code = $code; Left = $left }
    }
    $r = Invoke-LinuxReset 'ok'
    Test-Case 'Linux: identity reset deletes .machine-guid' ($r.Code -eq 0 -and -not $r.Left -and $r.Text -match 'identity gone')
    Test-Case 'Linux: identity reset logs the old identity and a new device' ($r.Text -match 'INFO FORCE_REINSTALL: removed agent identity aaaa-old-guid \(.*\.machine-guid\)\. The agent will register as a new device\.')
    $r = Invoke-LinuxReset 'config'
    Test-Case 'Linux: a config left after the removal exits 8 and keeps the identity' ($r.Code -eq 8 -and $r.Left -and $r.Text -match 'would reuse the old identity. Not installing')
    $linuxText = Get-Content -LiteralPath $linux -Raw
    $calls = [regex]::Matches($linuxText, '(?m)^\s+reset_agent_identity\s*$')
    Test-Case 'Linux: the identity reset runs once, only under force_reinstall, after the removal' ($calls.Count -eq 1 -and $linuxText -match '(?s)log_ok "\$\{_INSTALL_STATE\} Liongard Agent install removed\."\s*\n\s*if \[\[ "\$\{force_reinstall\}" == true \]\]; then\s*\n\s*reset_agent_identity\s*\n\s*fi')
}

# macOS: lg_remove_agent and its helpers copy LGAgentUninstall-macOS.sh. Only the variable names differ.
$macInstall = @(Get-Content -LiteralPath (Join-Path $RepoRoot 'macos/LGAgentInstall-macOS.sh') |
    ForEach-Object { $_.Replace('AGENT_LABELS', 'LABELS').Replace('AGENT_RECEIPTS', 'RECEIPTS').Replace('$pkg_uninstall', '$PKG_UNINSTALL') })
$macUninstall = @(Get-Content -LiteralPath (Join-Path $RepoRoot 'macos/LGAgentUninstall-macOS.sh'))
function Get-Span([string[]]$Lines, [string]$Begin, [string]$End, [int]$After = 0) {
    $b = @(0..($Lines.Count - 1) | Where-Object { $Lines[$_] -match $Begin })[0]
    if ($null -eq $b) { return @() }
    $e = @($b..($Lines.Count - 1) | Where-Object { $Lines[$_] -match $End })[0] + $After
    @($Lines[$b..$e])
}
$spans = @(
    @('LABELS', '^LABELS=', '^LABELS='),
    @('RECEIPTS', '^RECEIPTS=', '^RECEIPTS='),
    @('writable_by_others', '^writable_by_others\(\) \{', '^\}'),
    @('agent_leftovers', '^agent_leftovers\(\) \{', '^\}'),
    @('removal steps', '^  if \[ -e "\$PKG_UNINSTALL" \]', 'pkgutil --forget', 2)
)
foreach ($span in $spans) {
    $after = if ($span.Count -gt 3) { $span[3] } else { 0 }
    $a = Get-Span $macUninstall $span[1] $span[2] $after
    $b = Get-Span $macInstall $span[1] $span[2] $after
    $same = $a.Count -gt 0 -and ($a -join "`n") -ceq ($b -join "`n")
    Test-Case "macOS: $($span[0]) in LGAgentInstall-macOS.sh matches LGAgentUninstall-macOS.sh" $same
    if (-not $same) {
        $i = @(0..[Math]::Max($a.Count, $b.Count) | Where-Object { $a[$_] -cne $b[$_] })[0]
        Write-Output "        uninstall: $($a[$i])"
        Write-Output "        install:   $($b[$i])"
    }
}

# macOS: lg_reset_identity on a temp identity file, and only the forced block calls it.
if ($bash) {
    $macPath = Join-Path $RepoRoot 'macos/LGAgentInstall-macOS.sh'
    $macHarness = @'
src="$1" dir="$2"
eval "$(sed -n '/^lg_reset_identity() {/,/^}/p' "$src")"
log_info() { echo "INFO $*"; }; log_error() { echo "ERROR $*"; }
IDENTITY_FILE="$dir/.machine-guid"; printf 'bbbb-old-guid\n' > "$IDENTITY_FILE"
lg_reset_identity; [ -e "$IDENTITY_FILE" ] && echo "identity present" || echo "identity gone"
'@
    $dir = Join-Path ([IO.Path]::GetTempPath()) ("lgfr-" + [guid]::NewGuid()); New-Item -ItemType Directory -Path $dir | Out-Null
    $out = (& $bash.Source -c $macHarness 'harness' $macPath $dir 2>&1) -join "`n"; $code = $LASTEXITCODE
    Remove-Item -Recurse -Force -LiteralPath $dir
    Test-Case 'macOS: identity reset deletes .machine-guid' ($code -eq 0 -and $out -match 'identity gone')
    Test-Case 'macOS: identity reset logs the old identity and a new device' ($out -match 'INFO FORCE_REINSTALL: removed agent identity bbbb-old-guid \(.*\.machine-guid\)\. The agent will register as a new device\.')
    $macText = Get-Content -LiteralPath $macPath -Raw
    Test-Case 'macOS: the identity reset runs once, only in the FORCED block, after the removal' ([regex]::Matches($macText, '(?m)^\s+lg_reset_identity\s*$').Count -eq 1 -and $macText -match '(?s)if \[ "\$FORCED" = "1" \]\s*\nthen\s*\n\s*lg_remove_agent\s*\n\s*lg_reset_identity\s*\nfi')
    Test-Case 'macOS: the removal steps never touch the identity' ((Get-Span (Get-Content -LiteralPath $macPath) '^lg_remove_agent\(\) \{' '^\}') -join "`n" -notmatch 'IDENTITY_FILE')
}

exit $fail
