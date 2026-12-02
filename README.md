# SupportKit

Read-only **PowerShell** triage toolkit for Windows L1/L2 support. One command runs the checks a technician normally does by hand, returns an **OK / Warn / Fail** result for each, and renders a Markdown table that can be pasted into a ticket.

## Checks

| Check | Source | Flags |
|---|---|---|
| Uptime | `Win32_OperatingSystem` | 30+ days since last boot |
| Disk space | `Win32_LogicalDisk` | under 15% free (Warn), under 5% (Fail) |
| Memory | `Win32_OperatingSystem` | 85%+ used (Warn), 95%+ (Fail) |
| Critical/Error events | `Get-WinEvent` System log, last 24h | 10+ events; shows the top 3 providers |
| Crash dumps | `Minidump` / `MEMORY.DMP` | any dump in the last 30 days (BSOD evidence) |
| Failed services | `Win32_Service` | auto-start services stopped with an error |
| Pending reboot | Windows Update / CBS registry keys | reboot pending |
| Network | ping + DNS | DNS failing while the internet is reachable |

Every check only **reads** system state; nothing is changed.

## Use

```powershell
. .\src\SupportKit.ps1
Get-SystemHealth                              # object with Overall + Checks
Get-SystemHealth | ConvertTo-HealthMarkdown   # paste into a ticket
```

If scripts are blocked by the execution policy, run it in a process-scoped bypass:
`powershell -NoProfile -ExecutionPolicy Bypass -File yourscript.ps1`

## Tests

Pester 3.x syntax (the version bundled with Windows PowerShell 5.1):

```powershell
Invoke-Pester -Path .\tests
```

8 tests cover the threshold logic, overall-status roll-up, and that the live disk/memory/uptime checks return valid results.

## Known limits

- Windows only. Tested on Windows 11 with Windows PowerShell 5.1.
- The event, crash, service, reboot and network checks are exercised by running them, not by unit tests; only the threshold and roll-up logic is unit tested.
- Thresholds are sensible defaults, not tuned to any environment. They are parameters on each function.
- No remote (multi-machine) mode yet.
