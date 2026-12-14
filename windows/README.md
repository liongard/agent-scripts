# Windows

Seven PowerShell scripts that install, repair or remove the Liongard Agent on Windows, plus a read-only diagnostic script. For other platforms, and for what you need before you start, see the [main README](../README.md).

## Scripts

| Script | What it does | Use it when |
|---|---|---|
| `LGAgentInstall-MSI-Simple.ps1` | Installs the agent from the MSI, or upgrades it when the MSI is newer. No Liongard API calls. | Standard installs and upgrades. |
| `LGAgentInstall-EXE-Simple.ps1` | Installs the EXE bundle (agent, Visual C++ and Npcap), or upgrades it when the bundle is newer. No Liongard API calls. | The host will run the network discovery inspector. |
| `LGAgentInstall-MSI-Advanced.ps1` | Like MSI Simple, but first matches the environment name through the Liongard API, and writes a full transcript log. | You want the environment name checked before the agent registers. |
| `LGAgentInstall-EXE-Advanced.ps1` | Like EXE Simple, plus the API environment check, a proxy check, per-component validation, a transcript log and a JSON run summary. | Network discovery hosts where you want the extra checks and logs. |
| `LGAgentCleanInstall-MSI-Simple.ps1` | Removes an old, broken, incomplete or corrupt agent install, then installs from the MSI. A healthy agent is never cleaned up, unless `$ForceReinstall = $true`; it's upgraded only when the MSI is newer. It also reinstalls an agent the platform no longer accepts (for example, one deleted in the Liongard UI). | The agent was uninstalled but is still listed, or left its service, folder, Windows Installer entries or updater task behind, or the agent was deleted in the Liongard UI but is still installed. With `$ForceReinstall = $true`: a healthy agent must be reinstalled fresh, for example when you move endpoints from another partner. |
| `LGAgentUninstall-Simple.ps1` | Removes the agent and its leftovers from the endpoint: the updater task, the EXE bundle or MSI install, processes, services, uninstall entries, orphaned Windows Installer registrations and the `LiongardInc` folders. No Liongard API calls and no settings to fill in. The agent's record stays on the platform. | Removing the agent from an endpoint. |
| `LGAgentUninstall-Advanced.ps1` | Like Uninstall Simple, plus deeper registry cleanup (per-user uninstall entries and the Windows Installer cache) and a full transcript log. It can also delete the agent's record from the Liongard platform. | Decommissioning an endpoint and its platform record. |
| `LGAgentDiag.ps1` | Read-only diagnostic. Collects what Liongard support needs into a `.zip` bundle and reports the most likely cause. Changes nothing. No settings and no tokens. See the [diagnostic README](README-Diagnostic.md). | The agent is installed but doesn't start or check in. |

Every install script checks for an existing agent first:

- **Healthy** (installed, service running, updater task present): it upgrades only when the installer is newer. Otherwise it exits `0` without changes.
- **Stale** (leftovers of an earlier install): it removes the leftovers, then installs.
- **NotInstalled:** it installs.

No script modifies the agent identity key `HKLM\SOFTWARE\WOW6432Node\Liongard`, so a reinstalled agent registers as the same agent. The one exception is a [forced reinstall](#forced-reinstall-clean-install-only), which registers a new device.

### Forced reinstall (Clean install only)

A healthy agent keeps its registration: by default no install script removes or re-registers it. To reinstall a healthy agent fresh, for example to move endpoints from another partner, set `$ForceReinstall = $true` in `LGAgentCleanInstall-MSI-Simple.ps1` with the agent install token to register with. For a healthy agent the script downloads the MSI (if the download fails, it exits `1` and the agent is untouched), logs a WARN that the agent registers as a new device, removes the agent with the same steps as the Stale cleanup (`$CleanupPreviousAgents` still picks the full or the MSI Simple cleanup), deletes the agent identity (the `AgentGuid` value under `SOFTWARE\Liongard\LiongardAgent\MachineID` in both registry views, and under `SOFTWARE\Liongard\LiongardAgent` in the 64-bit view) and logs the old value, installs fresh with the token in the script and validates the service and updater task.

An agent still mid-update after the 2-minute wait stops the run with exit `1`, as without force. `$ForceReinstall` accepts only `$true` or `$false` (the strings `'true'` and `'false'` from an RMM variable work too); any other value stops the script with exit `1`. The installer then creates a new MachineGuid, so the agent always registers as a new device with a new ID, even with a token for the same partner. The old record stays in the platform, offline, in whichever tenant owns it; the script never deletes it, so remove it in the Liongard UI. If the identity can't be deleted, the script exits `1` without installing. Credential Manager cleanup stays disabled ([#8](https://github.com/liongard/agent-scripts/issues/8)). Every run with `$ForceReinstall = $true` reinstalls the agent, so set it back to `$false` after the reinstall.

## Requirements

- Windows PowerShell 5.1, 64-bit. Uninstall Simple also works from 32-bit PowerShell.
- Run as **SYSTEM** or an elevated administrator. The scripts stop if they aren't. No script removes the agent's Credential Manager entries for now: that cleanup is disabled until the dev team confirms that a fresh install always issues new credentials ([#8](https://github.com/liongard/agent-scripts/issues/8)).
- HTTPS access to `agents.static.liongard.com` for the installer, and to your instance (`<prefix>.app.liongard.com`) for the API calls of the Advanced scripts and of Uninstall Advanced with `$RemoveAgentFromPlatform = $true`. Uninstall Simple needs no network access.
- An agent install token for every install script. An API token for the Advanced scripts, and for Uninstall Advanced when `$RemoveAgentFromPlatform = $true`. Uninstall Simple needs no token.

## Settings

Set these in the configuration block at the top of the script. A script stops with an error if a required value is still blank or a `REPLACE_WITH_*` placeholder.

### Required

| Setting | Scripts | Notes |
|---|---|---|
| `$InstancePrefix` | MSI and EXE Simple and Advanced. Uninstall Advanced only when `$RemoveAgentFromPlatform = $true` | Your instance prefix, for example `us1` or `eu1`. |
| `$LiongardUrl` | Clean install | Your instance address, for example `us9.app.liongard.com`. The short form `us9` also works. |
| `$AgentTokenKey`, `$AgentTokenSecret` | All install scripts | Agent install token. |
| `$ApiTokenKey`, `$ApiTokenSecret` | MSI and EXE Advanced. Uninstall Advanced only when `$RemoveAgentFromPlatform = $true` | Liongard API token. |
| `$Environment` | All install scripts, unless `$IncludeEnvironmentValue = $false` | The Simple and Clean install scripts pass it to the installer exactly as written, so it must match the name in Liongard. The Advanced scripts look it up and correct casing or punctuation. If the environment doesn't exist, the agent is installed without one. See [Missing environment](#missing-environment). |

### Optional

| Setting | Scripts | Default | What it does |
|---|---|---|---|
| `$AgentDescription` | All install scripts | `""` | Agent description, passed to the installer when set. |
| `$IncludeEnvironmentValue` | All install scripts | `$true` | `$false` registers the agent without an environment, and `$Environment` isn't needed. |
| `$CreateEnvironmentIfMissing` | MSI and EXE Advanced | `$false` | `$true` creates the environment in Liongard when it doesn't exist, using `$Environment` as written. Only an exact name match (ignoring case) counts as existing. The API token must be allowed to create environments. If creating fails, the agent is installed without an environment. |
| `$Folder` | All install scripts | `$env:ProgramData` | Parent of the working folder. See [Logs and files](#logs-and-files). |
| `$InstallerUrl` | All install scripts | The `-lts` MSI or EXE on `agents.static.liongard.com` | Installer download address. |
| `$EnableNetworkDiscovery` | EXE Simple and Advanced | `$false` | `$true` turns on network discovery in `network_discovery.yml` after the install, or when the agent is already up to date. |
| `$InstallNpcap` | EXE Simple and Advanced | `$true` | Passed to the bundle as `InstallNpcap=1` or `0`. |
| `$EulaAccepted` | EXE Simple and Advanced | `$true` | Passed to the bundle as `EulaAccepted=1` or `0`. |
| `$SuppressRestart` | EXE Simple and Advanced | `$true` | Adds `/norestart`. |
| `$PassiveMode` | EXE Simple and Advanced | `$false` | `$true` runs the bundle with `/passive` (progress UI) instead of `/quiet`. |
| `$ProxyUrl` | EXE Simple and Advanced | `""` | Proxy for the installer, for example `http://proxy:8080`. Credentials in it are masked in the logs. |
| `$ClearProxyEnvironmentForInstaller` | EXE Simple and Advanced | `$true` | Removes inherited `HTTP_PROXY`, `HTTPS_PROXY`, `ALL_PROXY` and `NO_PROXY` from the installer's environment. `$ProxyUrl`, if set, is applied again. |
| `$AutoUpdate` | EXE Simple and Advanced | `$null` | `$true` or `$false` passes `AUTOUPDATE=1` or `0`. `$null` leaves it out. |
| `$InstallerFileName` | EXE Advanced | `LiongardAgent-lts.exe` | Name of the downloaded bundle. A file name only, with no folder. |
| `$AutoUpdateArgumentName` | EXE Advanced | `AUTOUPDATE` | Property name used for `$AutoUpdate`. |
| `$InstallerLogPath` | EXE Advanced | `""` | Deprecated and ignored. Installer logs always go to the working folder. |
| `$CleanupPreviousAgents` | Clean install | `$true` | Removes broken, incomplete or corrupt installs before installing. `$false` makes the script behave like MSI Simple. |
| `$ForceReinstall` | Clean install | `$false` | `$true` also removes a healthy agent and installs it fresh as a new device with the token in the script, on every run. See [Forced reinstall](#forced-reinstall-clean-install-only). |
| `$RemoveAgentFromPlatform` | Uninstall Advanced | `$false` | `$true` also deletes the agent's record from Liongard after the local uninstall succeeds, but only when exactly one record matches. See [How remote deletion picks the agent](#how-remote-deletion-picks-the-agent). |
| `$Environment` | Uninstall Advanced | `""` | The environment the agent is registered in, used only to pick the record to delete. Leave it blank for an agent with no environment. |
| `$MinimumRemoteDeletionScore` | Uninstall Advanced | `50` | Deprecated and ignored. A warning is logged if it's changed. |
| `$LogFolder` | Uninstall Simple and Advanced | `$env:ProgramData` | Same as `$Folder`, for the uninstall scripts. Uninstall Simple only writes its log there if `LiongardDeploy` already exists; see [Logs and files](#logs-and-files). |

### Missing environment

If `$Environment` names an environment that doesn't exist in Liongard, the installer fails. The scripts handle that so the agent still installs:

- **MSI and EXE Advanced** look the name up through the API first:
  - No match (including a name too short to match loosely): the agent is installed without an environment.
  - With `$CreateEnvironmentIfMissing = $true`: only an exact match counts. A missing environment is created and used; if creating fails, the agent is installed without an environment.
  - The name matches more than one environment: the script stops (exit `1`). Set `$Environment` to the exact name.
  - The API call fails: the script continues with the name as written, and retries as described for the Simple scripts below. It doesn't create an environment in this case.
- **MSI Simple, EXE Simple and Clean install** don't call the API. If the install fails and the installer log says the environment doesn't exist, they install once more without an environment. Any other failure is reported as before. The second attempt writes its own `AgentInstall_<timestamp>.log`, redacted like the first.

Whenever the agent is installed without an environment, the script logs a WARN before the install and again at the end: `Environment '<name>' was not found in Liongard. The agent was installed without an environment; assign it in Liongard.` Assign the agent to its environment in Liongard afterwards. EXE Advanced finishes with `SuccessWithWarnings` and records the outcome in the JSON summary (`environmentOmitted`, `environmentCreated`, `retriedWithoutEnvironment`).

The installer's exact error text for a missing environment isn't confirmed yet. The scripts look for a line like "environment ... does not exist" in the installer log; the pattern will be tightened once the real message is known.

## How remote deletion picks the agent

With `$RemoveAgentFromPlatform = $true`, Uninstall Advanced deletes a record only when exactly one agent matches both of these:

- **Environment:** the agent's environment has the same name as `$Environment` (not case-sensitive). When `$Environment` is blank, only agents with no environment match.
- **Hostname:** the agent's Hostname, Name or FQDN is the same as one of this computer's names: `$env:COMPUTERNAME`, the DNS host name or the FQDN. The whole name must match (not case-sensitive); a partial or prefix match doesn't count.

`$env:COMPUTERNAME` is the NetBIOS name, which Windows cuts to 15 characters. The install scripts register the agent under `$env:COMPUTERNAME`, so a computer with a longer name is still matched by its 15-character name. The script doesn't make other shortened names.

The machine ID and MAC addresses aren't used. If no agent matches, or more than one does, nothing is deleted: the script logs a warning and lists every candidate with its ID, names, environment and why it did or didn't match. If the agent lookup fails, nothing is deleted.

## Running through an RMM or MDM

- **Run as SYSTEM.** Not as the logged-on user.
- **Use 64-bit Windows PowerShell 5.1.** Some RMMs start 32-bit PowerShell by default. The scripts read both registry views, but 64-bit is the tested setup.
- **Passing values with RMM variables:** set the value in the configuration block from the variable your RMM provides. For example, if your RMM exposes a site variable as an environment variable:

  ```powershell
  $Environment = $env:LiongardEnvironment
  ```

  Use your RMM's secure or secret variable type for tokens. Native support for `LIONGARD_*` environment variables is planned in [#10](https://github.com/liongard/agent-scripts/issues/10).
- **Timeouts:** allow several minutes. The script downloads the installer, may clean up an earlier install, and then waits for the service to start. The EXE bundle with Npcap takes longer than the MSI. If your RMM stops a script early, the run may end before validation, and the RMM won't see the real exit code.
- **Check the exit code**, not just the RMM's "completed" status. See [Exit codes](#exit-codes).

### Notes for specific tools

- **NinjaOne:** set the script to run as **System**. Script variables are passed to the script as environment variables, so you can read them with `$env:<name>`.
- **Datto RMM:** components run as SYSTEM. Component variables are passed to the script as environment variables (`$env:<name>`).
- **ConnectWise Automate:** PowerShell may start as 32-bit. Run the script with `%windir%\sysnative\WindowsPowerShell\v1.0\powershell.exe` to get 64-bit PowerShell.
- **Microsoft Intune** (platform scripts): set **Run this script using the logged on credentials** to **No** (runs as SYSTEM), and **Run script in 64 bit PowerShell Host** to **Yes**. Intune doesn't pass parameters to platform scripts, so fill in the values in the configuration block before you upload.
- **N-able, ConnectWise Asio, Kaseya:** follow the general guidance above: run as SYSTEM in 64-bit PowerShell, and pass values through the configuration block.

## Exit codes

Current behavior. Standard exit codes across all scripts are planned in [#11](https://github.com/liongard/agent-scripts/issues/11).

| Script | `0` | Non-zero |
|---|---|---|
| MSI Simple | Installed and validated, or already up to date. msiexec `3010` counts as success. | msiexec's own code when msiexec fails. `1` for any other failure. |
| EXE Simple | Installed and validated, or already up to date. Installer `3010` counts as success. | The installer's own code when it fails. `1` for any other failure. |
| MSI Advanced | Installed and validated, or already up to date. msiexec `3010` counts as success. | msiexec's own code when msiexec fails. `1` for any other failure, including an environment name that matches more than one environment. |
| EXE Advanced | Installed and validated, or already up to date. Installer `3010` counts as success. | `1` for any failure. The installer's code is in the log and the JSON summary. |
| Clean install | Installed and validated, or already up to date (with `$ForceReinstall = $true`, removed and installed fresh). msiexec `3010` and `1641` count as success and log a reboot WARN. | `1618`: another Windows Installer operation was running; run again later. msiexec's own code when msiexec fails. `1` for any other failure, including a failed MSI download (nothing removed), a `$ForceReinstall` value other than `$true` or `$false` (nothing changed), an agent identity that `$ForceReinstall` couldn't delete (agent removed, not installed), and an agent still mid-update. Cleanup problems are logged as WARN and don't change the exit code. |
| Uninstall Simple | The agent was removed and nothing is left, or no agent was installed. | `1` when anything is still detected afterwards (the script lists it), the script isn't elevated, or the script fails. |
| Uninstall Advanced | The agent is no longer detected, or no agent was installed. Problems with the optional platform removal are logged as warnings. | `1` when the agent is still detected afterwards, or the script fails. |

## Logs and files

### Working folder

Every script except Uninstall Simple works in a `LiongardDeploy` subfolder of `$Folder` (`$LogFolder` for Uninstall Advanced). With the default, that's `C:\ProgramData\LiongardDeploy`. The scripts never change the permissions of `$Folder` itself, and they never touch `C:\ProgramData\Liongard`, which belongs to the agent.

On every run, before anything is written, each script:

- Stops if `$Folder` or `LiongardDeploy` is a file or a reparse point (symlink, junction or mount point), if `LiongardDeploy` contains a reparse point, or if `LiongardDeploy` already exists and isn't owned by SYSTEM or Administrators.
- Turns off inheritance on `LiongardDeploy`, removes every existing permission entry, grants Full Control only to SYSTEM and Administrators, and sets the owner to Administrators.

Uninstall Simple never creates or changes `LiongardDeploy`. It writes its log there only when the folder already exists (an install script created it), isn't a reparse point, and is owned by SYSTEM or Administrators. Otherwise it says so in one line and writes to the console only.

Installers are downloaded to `LiongardDeploy\Deploy\<guid>\` and deleted at the end of the run, whether it succeeds or fails.

The scripts also clean up the old `C:\Liongard` folder. They delete only agent installers and the scripts' own logs and summaries from its top level, and they remove the folder only if it's then empty.

### Log files

All logs are written to `LiongardDeploy`. Log names carry a timestamp, and the scripts keep the 5 most recent runs of each log type. Every run ends by printing the full path of each log it wrote.

| Script | Files |
|---|---|
| All install scripts | `AgentInstall_<timestamp>.log` (installer log; the EXE bundle also writes `AgentInstall_<timestamp>_*.log` per package), `StaleUninstall_<ProductCode>_<timestamp>.log` |
| MSI Advanced | `LGAgentScript_<timestamp>.log` (transcript) |
| EXE Advanced | `LGAgentScript_EXE_<timestamp>.log` (transcript), `LGAgentSummary_<timestamp>.json` |
| Uninstall Simple and Advanced | `LGAgentUninstall_<timestamp>.log`. Both scripts share the name, so the 5 most recent uninstall runs are kept. |

The script output itself goes to the console, so your RMM's script output shows the same steps.

After the installer exits, the scripts redact the installer logs in place, whether the install succeeded or failed. They mask the access key and secret, any `ACCESSKEY` or `ACCESSSECRET` property, and proxy credentials (`user:****@host`). If a log can't be redacted, the script deletes it and says so. Logs can still contain other sensitive details, so check them before you share them.

## Troubleshooting

| Message or symptom | What to do |
|---|---|
| `Configuration value [<name>] must be set` or `must be provided` | A required setting is still blank or a `REPLACE_WITH_*` placeholder. Fill it in. |
| `InstancePrefix '<value>' contains a placeholder character` | Replace the prefix with your real one, for example `us1`. |
| `Run this script as SYSTEM or from an elevated administrator session` | Your RMM ran the script as a user. Set it to run as SYSTEM. |
| `The existing deploy folder [...] is owned by ...` | The folder was created by another account. As an administrator, delete it (`rmdir /s /q "C:\ProgramData\LiongardDeploy"`) and run the script again. |
| `... is a reparse point` or `... is a file, not a folder` | `$Folder` or `LiongardDeploy` is a link or a file. Remove it, or set `$Folder` to a different local folder. |
| `Folder [...] must be an absolute local path` or `is inside the agent's own folder` | Set `$Folder` to a local path such as `C:\ProgramData`, outside `C:\ProgramData\Liongard`. |
| Installer download failed | Check HTTPS access to `agents.static.liongard.com` from the endpoint. For a proxy, set `$ProxyUrl` (EXE scripts). |
| `Environment '<name>' was not found in Liongard. The agent was installed without an environment` | The agent is installed. Assign it to its environment in Liongard, and fix `$Environment` for future installs. See [Missing environment](#missing-environment). |
| `Environment '<name>' ... matches more than one Liongard environment` (Advanced) | Set `$Environment` to the exact name of the environment in Liongard. |
| `Could not check environment '<name>' in Liongard` (Advanced) | The environment API call failed (check the API token and access to your instance). The script continued with the name as written. |
| `Unable to create Liongard environment` (Advanced) | The API token may not be allowed to create environments. Create the environment in Liongard, or use a token that can. The agent was installed without an environment. |
| `Remote agent deletion skipped: <n> agent records match this environment and hostname` (Uninstall Advanced) | Nothing was deleted from Liongard. Check the candidates listed above the warning. Set `$Environment` to the agent's environment (or blank for none), or delete the record in Liongard yourself. |
| Exit code `1618` | Another Windows Installer operation was running. Run the script again later. |
| `An agent update is still in progress after waiting 2 minutes` (Clean install) | The agent updates itself once a day, around midnight local time. Nothing was changed. Run the script again later. |
| Exit code `1638` (EXE) | A newer agent is already installed. The bundle doesn't downgrade. |
| `Post-install validation failed` | The installer finished, but the `roaragent.exe` service isn't running or the updater task is missing. Check `AgentInstall_<timestamp>.log`, then run the Clean install script. |
| `No log file written: [...] can't be used because ...` (Uninstall Simple) | Not an error. The log folder doesn't exist yet or can't be trusted, so the output went only to the console (your RMM's script output). |
| `The Liongard Agent is still detected` (Uninstall Simple) | The lines after it list what's left. Run the script again after a restart; if something remains, run `LGAgentUninstall-Advanced.ps1`, which also cleans per-user entries and the Windows Installer cache. |
| An agent that keeps failing to install or upgrade | Run `LGAgentCleanInstall-MSI-Simple.ps1`, which removes broken installs before installing. |
| The agent is installed, but doesn't start or check in | Run `LGAgentDiag.ps1` and send the bundle to Liongard Partner Support. See the [diagnostic README](README-Diagnostic.md). |
| The RMM reports success, but the agent isn't installed | Check that your RMM records the script's exit code, and read the log paths printed at the end of the run. |

For anything else, contact Liongard Partner Support with the logs from `LiongardDeploy`.
