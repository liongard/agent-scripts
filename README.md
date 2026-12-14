# Liongard Agent Deployment Scripts

Scripts that install, upgrade and remove the Liongard Agent on Windows, Linux and macOS endpoints through your RMM or MDM. Each script is one self-contained file: paste it into your RMM or MDM, fill in the configuration block at the top, and deploy.

## Which script do I use?

| Platform | Situation | Script | Docs |
|---|---|---|---|
| Windows | Standard install or upgrade | `LGAgentInstall-MSI-Simple.ps1` | [Windows](windows/README.md) |
| Windows | Host will run the network discovery inspector (needs Npcap and Visual C++) | `LGAgentInstall-EXE-Simple.ps1` | [Windows](windows/README.md) |
| Windows | You want the environment name checked through the Liongard API and a full transcript log | `LGAgentInstall-MSI-Advanced.ps1` or `LGAgentInstall-EXE-Advanced.ps1` | [Windows](windows/README.md) |
| Windows | Agent is old, broken, partly uninstalled or corrupt | `LGAgentCleanInstall-MSI-Simple.ps1` | [Windows](windows/README.md) |
| Windows | Reinstall a healthy agent fresh, for example to move it from another partner | `LGAgentCleanInstall-MSI-Simple.ps1` with `$ForceReinstall = $true` | [Windows](windows/README.md#forced-reinstall-clean-install-only) |
| Windows | Remove the agent from the endpoint | `LGAgentUninstall-Simple.ps1` | [Windows](windows/README.md) |
| Windows | Remove the agent and also delete its record from the Liongard platform | `LGAgentUninstall-Advanced.ps1` | [Windows](windows/README.md) |
| Windows | Agent is installed but doesn't start or check in, and you want a diagnostic bundle for Liongard support (read-only) | `LGAgentDiag.ps1` | [Windows diagnostic](windows/README-Diagnostic.md) |
| Linux | Install (x64 or arm64; `.deb`, `.rpm`, `.run` or `.sh`) | `LGAgentInstall-Linux.sh` | [Linux](linux/README.md) |
| Linux | Reinstall a healthy agent fresh, for example to move it from another partner | `LGAgentInstall-Linux.sh` with `FORCE_REINSTALL=true` | [Linux](linux/README.md#forced-reinstall) |
| Linux | Remove the agent from the endpoint | `LGAgentUninstall-Linux.sh` | [Linux](linux/README.md) |
| macOS | Install or upgrade (Intel or Apple Silicon) | `LGAgentInstall-macOS.sh` | [macOS](macos/README.md) |
| macOS | Reinstall an installed agent fresh, for example to move it from another partner | `LGAgentInstall-macOS.sh` with `FORCE_REINSTALL=true` | [macOS](macos/README.md#forced-reinstall) |
| macOS | Remove the agent from the Mac | `LGAgentUninstall-macOS.sh` | [macOS](macos/README.md) |

- **Forced reinstall:** the agent always registers as a new device, even with a token for the same partner. The old record stays in the platform, offline, in whichever tenant owns it; remove it in the Liongard UI. Every run with force on removes and reinstalls the agent, so turn it off after the reinstall.
- **Simple or Advanced (Windows):** Simple scripts make no Liongard API calls and need only an agent install token (Uninstall Simple needs none). Advanced scripts also need an API token, which they use to match the environment name before installing, or, for Uninstall Advanced, to delete the agent's platform record.
- **MSI or EXE (Windows):** the EXE bundle adds Visual C++ and Npcap, which the network discovery inspector needs. Otherwise use the MSI.

## Before you start

You need:

- **Your Liongard instance:** its prefix or address, for example `us1` or `us1.app.liongard.com`.
- **An agent install token** (key and secret). Every install script needs one.
- **An API token** (key and secret) for the Windows Advanced scripts, the Linux script, and `LGAgentUninstall-Advanced.ps1` when it also removes the agent from the platform. The Simple uninstall scripts need no token.
- **The environment name**, if you assign agents to an environment. It must match the name in Liongard. If it doesn't exist there, the scripts install the agent without an environment and log a WARN, so you can assign it in Liongard afterwards.

Keep tokens in your RMM's or MDM's secure variables or script fields. Don't save them in a copy of the script that other people can read.

## Get the scripts

- **Release (recommended):** download the script from the [latest release](https://github.com/liongard/agent-scripts/releases/latest). Each release attaches every script and a `SHA256SUMS` file.
- **From the folder:** open the script in its folder on GitHub and download it, or copy its contents. This is the current `main`, which can be newer than the latest release.
- **Raw link:** `https://raw.githubusercontent.com/liongard/agent-scripts/main/<folder>/<script>`, for example `https://raw.githubusercontent.com/liongard/agent-scripts/main/windows/LGAgentInstall-MSI-Simple.ps1`.

To check a release download, put the script and `SHA256SUMS` in the same folder and run `sha256sum -c --ignore-missing SHA256SUMS` (Linux) or `shasum -a 256 -c --ignore-missing SHA256SUMS` (macOS). On Windows, run `(Get-FileHash .\<script>.ps1 -Algorithm SHA256).Hash` in PowerShell and compare the result with the script's line in `SHA256SUMS`.

Paste the whole file into your RMM or MDM, and change only the configuration block at the top. Each script's header explains what it does and links to its platform README.

## Security

To report a vulnerability, email **security.ops@liongard.com**. Don't open a GitHub issue. See [SECURITY.md](SECURITY.md).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## Support and license

- **Support:** Liongard Partner Support.
- Licensed under Apache-2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
