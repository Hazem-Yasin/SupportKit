$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $here '..\src\SupportKit.ps1')

Describe 'Get-StatusFromPercent' {
    It 'flags low free space' {
        Get-StatusFromPercent 4  15 5 'Free' | Should Be 'Fail'
        Get-StatusFromPercent 10 15 5 'Free' | Should Be 'Warn'
        Get-StatusFromPercent 50 15 5 'Free' | Should Be 'OK'
    }
    It 'flags high memory use' {
        Get-StatusFromPercent 96 85 95 'Used' | Should Be 'Fail'
        Get-StatusFromPercent 90 85 95 'Used' | Should Be 'Warn'
        Get-StatusFromPercent 40 85 95 'Used' | Should Be 'OK'
    }
    It 'treats the threshold itself correctly' {
        Get-StatusFromPercent 15 15 5 'Free' | Should Be 'OK'
        Get-StatusFromPercent 85 85 95 'Used' | Should Be 'Warn'
    }
}

Describe 'Get-OverallStatus' {
    It 'is Fail if any check fails' {
        Get-OverallStatus @((New-Check 'a' 'OK' ''), (New-Check 'b' 'Fail' '')) | Should Be 'Fail'
    }
    It 'is Warn when no failures but a warning exists' {
        Get-OverallStatus @((New-Check 'a' 'OK' ''), (New-Check 'b' 'Warn' '')) | Should Be 'Warn'
    }
    It 'ignores Info checks' {
        Get-OverallStatus @((New-Check 'a' 'OK' ''), (New-Check 'b' 'Info' '')) | Should Be 'OK'
    }
}

Describe 'Live read-only checks' {
    It 'disk check returns one result per fixed disk with a valid status' {
        $r = @(Get-DiskCheck)
        $r.Count | Should BeGreaterThan 0
        ($r | Where-Object { @('OK','Warn','Fail') -notcontains $_.Status }).Count | Should Be 0
    }
    It 'memory and uptime checks return a status' {
        @('OK','Warn','Fail') -contains (Get-MemoryCheck).Status | Should Be $true
        @('OK','Warn')        -contains (Get-UptimeCheck).Status | Should Be $true
    }
}
