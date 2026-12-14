# Tests

These tests check the scripts' masking of keys, secrets and proxy credentials, and that the shared blocks are identical in every Windows script that has them. They load the functions straight from the scripts in `windows/` (and `linux/` for the forced-reinstall tests), so they always test the code as it is. They need PowerShell 7 (`pwsh`), and `Test-ForceReinstall.ps1` also needs `bash`. They run on macOS or Linux, and on Windows with bash on `PATH`. All keys, secrets and passwords in the tests are fake.

| File | What it tests |
|---|---|
| `Test-ForceReinstall.ps1` | The force-reinstall setting is off in the published Windows Clean install, Linux and macOS scripts. Loads the force functions from `LGAgentCleanInstall-MSI-Simple.ps1` with the endpoint steps stubbed: force applies only to a Healthy agent, a value other than true or false exits `1` before any change (the string `'false'` counts as false), an Updating agent with force exits `1`, the decision runs before the download, a healthy agent is cleaned up only with `-Force`, and Credential Manager cleanup stays disabled (#8). Identity: the forced path deletes `AgentGuid` from both registry views (fake keys), logs the old value and exits `1` if it can't; the reset runs once, only in the forced block, after the removal and before msiexec; the stale cleanup never touches the identity and still refuses identity paths. Runs the `FORCE_REINSTALL` check and `reset_agent_identity` from `LGAgentInstall-Linux.sh`, and `lg_reset_identity` from `LGAgentInstall-macOS.sh`, under bash on temp files, and checks each runs only on the forced path, so it needs `bash` on `PATH`. |
| `Test-LogRedaction.ps1` | The shared `Hide-LiongardSecretText` and `Protect-LiongardInstallerLog` in every Windows script that has the deploy-folder shared block. Covers installer-log lines with `ProxyUrl=` values (raw `@` included), access key and secret properties and literal secrets, and redacts real UTF-16 and UTF-8 log files in place. |
| `Test-ProxyMasking.ps1` | `Hide-ProxyCredential`, `Mask-ProxyValue` and `Hide-LiongardLogSecret` in `LGAgentInstall-EXE-Advanced.ps1`. Covers every proxy scheme, multi-entry values, URL-encoded and raw `@` in passwords, and text that must stay unchanged. |
| `Test-SharedBlocks.ps1` | The "Liongard deploy-folder functions" block must be in exactly six Windows scripts (all except Uninstall Simple), and the "Liongard install-state functions" block in exactly MSI Advanced, EXE Advanced and Uninstall Advanced, once each, with the same text in every copy (only line endings are normalized). It also fails if a script on an Expected list is not there (renamed or deleted). On a mismatch it compares each copy with the majority copy, so it names the scripts that differ, and prints the first differing line (untrimmed) and the groups of identical copies. If you add, rename or remove a Windows script, update the Expected lists at the top of the file. |

## Run them locally

From the repo root:

```
pwsh -NoProfile -File tests/Run-Tests.ps1
```

To run one file, for example against a modified copy of a script:

```
pwsh -NoProfile -File tests/Test-ProxyMasking.ps1 -Script ./windows/LGAgentInstall-EXE-Advanced.ps1
```

Each file prints one `ok` or `FAIL` line per case and exits with the number of failures. `Run-Tests.ps1` exits `1` if any file fails.

## CI

The `tests` job in `.github/workflows/lint.yml` runs `tests/Run-Tests.ps1` on every push and pull request. Unlike the lint jobs, it's blocking, so a failing test fails the check. `Run-Tests.ps1` includes `Test-SharedBlocks.ps1`, and the blocking `shared-blocks` job runs it separately as well, so a shared-block mismatch shows up as its own failed check.

## Adding a test

Add a `tests/Test-<Name>.ps1` file that exits `0` when every case passes and non-zero otherwise. `Run-Tests.ps1` picks it up automatically.
