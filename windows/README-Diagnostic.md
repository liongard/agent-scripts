# Windows diagnostic (`LGAgentDiag.ps1`)

`LGAgentDiag.ps1` collects what Liongard support needs when a Windows agent is installed but doesn't work: the service won't start, it keeps restarting, or the agent never checks in. It runs once, reads the machine's state, and saves a `.zip` bundle with a readable report. Send the `.zip` to Liongard support.

The script is **read-only**. It doesn't change, restart, repair or reinstall anything. The only things it writes are the bundle and a temporary staging folder in `%TEMP%`, which it removes when it finishes.

For the install, upgrade and uninstall scripts, see the [Windows README](README.md).

## When to use it

- The agent is installed, but it doesn't check in or shows as offline in Liongard.
- The agent service (`roaragent.exe`) won't start, or stops soon after starting.
- An install or upgrade finished without errors, but the agent still doesn't work.
- Liongard support asked you for a diagnostic bundle.

## Requirements

- Windows PowerShell 5.1. If you start it from PowerShell 7, it restarts itself in Windows PowerShell 5.1.
- Run it as **SYSTEM** (from your RMM) or as an elevated administrator. It still runs without elevation, but some checks are skipped and the bundle is less complete.
- No settings to fill in and no tokens. It works on locked-down machines too, including PowerShell Constrained Language Mode, with fewer checks.
- The connectivity check needs outbound access to test it, but nothing else depends on the network. Use `-SkipNetwork` to leave it out.

A full run usually takes one to a few minutes. The connectivity check and large agent logs take the longest.

## How to run it

From an elevated PowerShell window:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\LGAgentDiag.ps1
```

From an RMM, run the script as SYSTEM, the same way you run the other Windows scripts. Set the save folder first (see below): SYSTEM's Desktop is not a folder you can easily find.

### Options

| Option | Default | What it does |
|---|---|---|
| `-OutputDir <path>` | The Desktop (see below) | Folder to save the bundle in. Created if it doesn't exist. |
| `-SkipNetwork` | Off | Skips the outbound connectivity check. |
| `-MaxLogTailLines <n>` | `60000` | How many of the most recent lines of `agent.log` to include. |

If your RMM can't pass parameters, set the save folder in the script instead: change `$OutputLocation = 'Desktop'` near the top to a folder, for example `$OutputLocation = 'C:\Temp'`. `-OutputDir` still wins when it's given.

### Where the bundle goes

With no folder set, the script uses the first of these that exists and can be written to: the current user's Desktop, the user's profile folder, the folder the script is in, then `%TEMP%`. When the script runs as SYSTEM, the "Desktop" and profile folder are under `C:\Windows\System32\config\systemprofile`, so set `-OutputDir` or `$OutputLocation` for RMM runs.

The console shows the full path when it finishes.

## What you get

A folder named `LiongardAgent-Diag_<computer name>_<date-time>` with:

- `LiongardAgent-Diag_<computer name>_<date-time>.zip`: the bundle to send to Liongard support.
- `LiongardAgent-Diag_<computer name>_<date-time>_report.txt`: the same report that's in the bundle, so you can read it without unzipping.

The report starts with a **verdict**: the most likely cause, what the script found, what it means and how to fix it. Quick facts about the machine and agent come next, then the details of each check, then a list of every collected file with its SHA-256 hash. A file that couldn't be collected is listed too, with the reason.

If the machine can't create a `.zip`, the collected files are left in the folder with a `READ-ME-FIRST.txt`. Zip the folder yourself and send it.

## What it checks

1. Operating system, clock and time sync, FIPS and TLS settings, .NET version, machine proxy, and pending reboots.
2. Where the agent is installed, and its version.
3. The agent service (`roaragent.exe`): state, account and start type, and whether the agent processes are running.
4. The agent configuration files, including whether required values are missing.
5. The agent's registry entries and uninstall entries.
6. The code-signing check the agent service runs before it starts the agent.
7. The certificate stores the signing check depends on.
8. Whether the agent service can read its stored credential (from the event log; the credential itself is never read).
9. The `LiongardAgentLog` event log (including how often the agent restarted in the last 24 hours), plus related System and Application events.
10. The agent's log files.
11. Whether the agent process is running and checking in.
12. Application control and security software: WDAC, AppLocker, Microsoft Defender, other antivirus and known EDR services.
13. The updater scheduled task, the updater cache, and install logs from the machine's and every user's temp folders.
14. Outbound connectivity (TCP 443) to your Liongard instance, `agents.static.liongard.com`, `sqs.us-west-2.amazonaws.com`, and the certificate revocation and trust-list hosts (`ctldl.windowsupdate.com` on 443 and 80), plus DNS, the machine's WinHTTP proxy, and whether something on the network is inspecting TLS traffic. Skipped with `-SkipNetwork`.
15. The verdict.

A check that fails is recorded in the report and skipped; the script carries on with the next one. The report is saved after every check, so even a run that's stopped early leaves something to send.

### Verdicts

The report can list more than one, each with a confidence level.

| Verdict | Meaning |
|---|---|
| A | The agent's code-signing certificate chain doesn't build on this machine, because a trusted root or intermediate certificate is missing or distrusted. Common on hardened servers and domain controllers. |
| B | The certificate chain is fine, but the machine can't reach the certificate revocation servers, which the agent service checks every time it starts. |
| C | The agent service can't read its stored credential. |
| D | The agent configuration is missing required values. |
| E | The agent runs but can't check in: DNS, TLS, proxy, timeout, refused connection, a rejected credential (401/403) or a server error. |
| F | Application control (WDAC or AppLocker) or antivirus is blocking the agent. |
| G | The system clock is far enough off to break certificate and TLS checks. |
| H | No problem found on this machine. Check the agent's record and instance address in Liongard, and the connectivity results. |

## Privacy

Agent keys and secrets, credentials and personal data from asset inventory are redacted from the collected files. The bundle still holds details about the machine and its network (hostnames, IP addresses, installed security software, certificates and logs), so treat it as sensitive and send it only to Liongard support.

## Exit codes

| Code | Meaning |
|---|---|
| `0` | The run finished. Read the report for the result: a problem found on the machine doesn't change the exit code. |
| `1` | The script couldn't create its staging folder in `%TEMP%`, so nothing was collected. |
