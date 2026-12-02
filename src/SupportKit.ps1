#Requires -Version 5.1
<#
.SYNOPSIS
  Read-only Windows support-triage checks that return OK/Warn/Fail results suitable for a ticket.
#>

function New-Check {
    param([string]$Name, [ValidateSet('OK','Warn','Fail','Info')][string]$Status, [string]$Detail)
    [pscustomobject]@{ Name = $Name; Status = $Status; Detail = $Detail }
}

function Get-StatusFromPercent {
    <# Pure threshold logic (unit-tested). Direction 'Free' = low is bad; 'Used' = high is bad. #>
    param([double]$Percent, [double]$Warn, [double]$Fail, [ValidateSet('Free','Used')][string]$Direction)
    if ($Direction -eq 'Free') {
        if ($Percent -lt $Fail) { return 'Fail' }
        if ($Percent -lt $Warn) { return 'Warn' }
        return 'OK'
    }
    if ($Percent -ge $Fail) { return 'Fail' }
    if ($Percent -ge $Warn) { return 'Warn' }
    'OK'
}

function Get-OverallStatus {
    param([object[]]$Checks)
    $s = @($Checks | ForEach-Object { $_.Status })
    if ($s -contains 'Fail') { return 'Fail' }
    if ($s -contains 'Warn') { return 'Warn' }
    'OK'
}

function Get-DiskCheck {
    [CmdletBinding()] param([int]$WarnPercentFree = 15, [int]$FailPercentFree = 5)
    foreach ($d in Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3') {
        if (-not $d.Size) { continue }
        $pct = [math]::Round(($d.FreeSpace / $d.Size) * 100, 1)
        $st = Get-StatusFromPercent $pct $WarnPercentFree $FailPercentFree 'Free'
        New-Check "Disk $($d.DeviceID)" $st ("{0}% free ({1} of {2} GB)" -f $pct, [math]::Round($d.FreeSpace/1GB,1), [math]::Round($d.Size/1GB,1))
    }
}

function Get-MemoryCheck {
    [CmdletBinding()] param([int]$WarnPercentUsed = 85, [int]$FailPercentUsed = 95)
    $os = Get-CimInstance Win32_OperatingSystem
    $used = [math]::Round((1 - ($os.FreePhysicalMemory / $os.TotalVisibleMemorySize)) * 100, 1)
    New-Check 'Memory' (Get-StatusFromPercent $used $WarnPercentUsed $FailPercentUsed 'Used') ("{0}% in use of {1} GB" -f $used, [math]::Round($os.TotalVisibleMemorySize/1MB,1))
}

function Get-UptimeCheck {
    [CmdletBinding()] param([int]$WarnDays = 30)
    $os = Get-CimInstance Win32_OperatingSystem
    $days = [math]::Round(((Get-Date) - $os.LastBootUpTime).TotalDays, 1)
    New-Check 'Uptime' $(if ($days -ge $WarnDays) { 'Warn' } else { 'OK' }) "$days days since last boot"
}


function Get-EventCheck {
    [CmdletBinding()] param([int]$Hours = 24, [int]$WarnCount = 10)
    $ev = @()
    try {
        $ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Level = 1,2; StartTime = (Get-Date).AddHours(-$Hours) } -ErrorAction Stop)
    } catch {
        if ($_.FullyQualifiedErrorId -notlike '*NoMatchingEventsFound*') {
            return New-Check 'System events' 'Info' "Could not read System log: $($_.Exception.Message)"
        }
    }
    $st = if ($ev.Count -ge $WarnCount) { 'Warn' } else { 'OK' }
    $top = ($ev | Group-Object ProviderName | Sort-Object Count -Descending | Select-Object -First 3 | ForEach-Object { "$($_.Name) x$($_.Count)" }) -join '; '
    New-Check "Critical/Error events (last ${Hours}h)" $st ("{0} found{1}" -f $ev.Count, $(if ($top) { " - top: $top" } else { '' }))
}

function Get-CrashCheck {
    [CmdletBinding()] param([int]$Days = 30)
    $dumps = @()
    foreach ($p in "$env:SystemRoot\Minidump", "$env:SystemRoot\MEMORY.DMP") {
        if (Test-Path $p) { $dumps += @(Get-ChildItem $p -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt (Get-Date).AddDays(-$Days) }) }
    }
    New-Check "Crash dumps (last ${Days}d)" $(if ($dumps.Count -gt 0) { 'Warn' } else { 'OK' }) "$($dumps.Count) dump file(s) found"
}

function Get-ServiceCheck {
    [CmdletBinding()] param()
    $bad = @(Get-CimInstance Win32_Service -Filter "StartMode='Auto' AND State<>'Running'" -ErrorAction SilentlyContinue |
             Where-Object { $_.ExitCode -ne 0 -and $_.ExitCode -ne 1077 })
    $names = ($bad | Select-Object -First 5 -ExpandProperty Name) -join ', '
    New-Check 'Auto-start services stopped with error' $(if ($bad.Count -gt 0) { 'Warn' } else { 'OK' }) ("{0}{1}" -f $bad.Count, $(if ($names) { " - $names" } else { '' }))
}

function Get-PendingRebootCheck {
    [CmdletBinding()] param()
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
    $pending = [bool]($keys | Where-Object { Test-Path $_ })
    New-Check 'Pending reboot' $(if ($pending) { 'Warn' } else { 'OK' }) $(if ($pending) { 'A reboot is pending' } else { 'None' })
}

function Get-NetworkCheck {
    [CmdletBinding()] param([string]$DnsName = 'www.microsoft.com', [string]$PingTarget = '1.1.1.1')
    $dns  = try { [void][System.Net.Dns]::GetHostAddresses($DnsName); $true } catch { $false }
    $ping = try { Test-Connection -ComputerName $PingTarget -Count 1 -Quiet -ErrorAction Stop } catch { $false }
    $st = if ($dns -and $ping) { 'OK' } elseif ($ping -and -not $dns) { 'Fail' } else { 'Warn' }
    $detail = "Ping $PingTarget=$ping; DNS $DnsName=$dns"
    if ($ping -and -not $dns) { $detail += ' (internet reachable but name resolution failing: check DNS settings)' }
    New-Check 'Network' $st $detail
}

function Get-SystemHealth {
    [CmdletBinding()] param()
    $os = Get-CimInstance Win32_OperatingSystem
    $checks = @(Get-UptimeCheck) + @(Get-DiskCheck) + @(Get-MemoryCheck) + @(Get-EventCheck) + @(Get-CrashCheck) +
              @(Get-ServiceCheck) + @(Get-PendingRebootCheck) + @(Get-NetworkCheck)
    [pscustomobject]@{
        Computer = $env:COMPUTERNAME; OS = "$($os.Caption) $($os.Version)"
        Collected = (Get-Date).ToString('s'); Overall = (Get-OverallStatus $checks); Checks = $checks
    }
}

function ConvertTo-HealthMarkdown {
    [CmdletBinding()] param([Parameter(Mandatory, ValueFromPipeline)]$Report)
    process {
        $lines = @("# Health report: $($Report.Computer)", '', "- OS: $($Report.OS)", "- Collected: $($Report.Collected)", "- **Overall: $($Report.Overall)**", '', '| Check | Status | Detail |', '|---|---|---|')
        foreach ($c in $Report.Checks) { $lines += "| $($c.Name) | $($c.Status) | $($c.Detail -replace '\|','/') |" }
        $lines -join "`n"
    }
}
