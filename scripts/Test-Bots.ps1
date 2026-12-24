# Plays Short Matches On Match Servers Without A Client, In Which The Checks In "tests/bots/checks" Run, And Prints Whether Each Of Them Passed

#Requires -Version 7.0

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $MatchServerPath,
    # Without A Name, Every Check Runs
    [string] $Check,
    # A Match Server Keeps One Processor Core Busy
    [ValidateRange('Positive')] [int] $Parallel = [Math]::Clamp([Environment]::ProcessorCount -shr 1, 1, 4),
    # Each Match Server That Runs At The Same Time Takes Two Ports From Here On, One For The Game And One For Voice
    [ValidateRange(1024, 65534)] [int] $StartPort = 25000,
    # The Longest Time That A Match May Take, By The Clock Of This Computer
    [ValidateRange('Positive')] [int] $TimeLimitSeconds = 300
)

$ErrorActionPreference = 'Stop'

# The Match Of Every Check That Names None Of Its Own, Between Two Bots With The Same Hero, So That Nothing Can Be Shared Without Being Noticed
$usualSettings = 'map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5'

# Returns The Checks In The Files, With A Row For Each Match That A Check Needs
# A Check Is A Function In The Table "checks", And Each "Match" Comment Above It Holds The Settings Of A Match, As "sv_botAutoMatchSettings" Takes Them
function Get-Check {
    foreach ($file in Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot '..' 'tests' 'bots' 'checks') -File -Filter '*.lua') {
        foreach ($found in [regex]::Matches((Get-Content -LiteralPath $file.FullName -Raw), '(?m)^(?:--(?: Match: (?<settings>.+?)|.*)\r?\n)*function checks\.(?<name>\w+)\(')) {
            $matchSettings = $found.Groups['settings'].Success ? $found.Groups['settings'].Captures.Value : $usualSettings

            foreach ($settings in $matchSettings) {
                [pscustomobject] @{ Name = $found.Groups['name'].Value; File = $file.Name; Settings = $settings }
            }
        }
    }
}

# Reads The Console Log That A Match Server May Still Be Writing, As UTF-16 On Windows And UTF-8 On Linux
function Read-ConsoleLog {
    param([string] $LogsPath)

    $file = Get-ChildItem -LiteralPath $LogsPath -File -Filter 'Slave*.log' -ErrorAction Ignore | Select-Object -First 1

    if (-not $file) {
        return ''
    }

    $stream = [System.IO.FileStream]::new($file.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare] 'ReadWrite, Delete')

    try {
        return [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::UTF8, $true).ReadToEnd()
    }

    finally {
        $stream.Dispose()
    }
}

# Starts A Match Server That Plays One Match By Itself, With Its Own Folder For Everything It Writes
function Start-MatchServer {
    param([object] $Server)

    $userPath = Join-Path $serversFolder "match-$($Server.Match)"
    $configurationFolder = New-Item -ItemType Directory -Path (Join-Path $userPath 'server')
    $Server.LogsPath = Join-Path $configurationFolder 'logs'

    # "brain_check.lua" Runs This Script, Which Tells It The Checks Of This Match
    Set-Content -LiteralPath (Join-Path $configurationFolder 'chosen_checks.lua') -Value @(
        "object.chosenChecks = { '$($Server.Checks.Name -join "', '")' }"
        $Server.Checks.File | Select-Object -Unique | ForEach-Object { "runfile '/bots/checks/$_'" }
    )

    # The Server Otherwise Writes Its Log To The Disk Only When Its Buffer Is Full
    Set-Content -LiteralPath (Join-Path $configurationFolder 'bot_checks.cfg') -Value @(
        'set host_timeScale 20'
        'set svr_maxFramesPerHostFrame 5'
        'set host_sleepMS 0'
        'set svr_showLongServerFrames false'
        "set sv_botAutoMatchSettings ""$($Server.Settings)"""
        # A Match Server That Is Too Old To Know Line-Ups Would Play These Bots Instead
        'set sv_botAutoMatchBots ""'
        'set bot_checkScript ~/chosen_checks.lua'
        'set sv_botAutoMatchDelay 2000'
        '@flush'
        'Sleep 10000'
        'FlushLogs'
        'Goto flush'
    )

    # A Voice Port That Is Not Set Would Be The First Free One Of The Range That Other Match Servers Use
    $port = $StartPort + 2 * $Server.Slot
    $commands = "set svr_port $port; set svr_voicePortStart $($port + 1); set svr_voicePortEnd $($port + 1); set svr_requireAuthentication false; set upd_checkForUpdates false"

    # "Start-Process" Can Be Interrupted After The Server Has Started And Before It Is Known Here, Which Would Leave The Server Running
    $Server.Process = [System.Diagnostics.Process]::Start([System.Diagnostics.ProcessStartInfo] @{
        FileName               = $executablePath
        Arguments              = "-dedicated -noconfig -noconsole -config ""$userPath"" -masterserver 127.0.0.1:9 -execute ""$commands"" -autoexec ""exec ~/bot_checks.cfg"""
        WorkingDirectory       = $serverPath
        WindowStyle            = 'Hidden'
        UseShellExecute        = $IsWindows
        RedirectStandardOutput = -not $IsWindows
    })

    try {
        $Server.Process.PriorityClass = 'BelowNormal'
    }

    catch {
        # A Server That Has Exited Already Has No Priority To Set, And Its Checks Never Report
        if (-not $Server.Process.WaitForExit(1000)) {
            throw
        }
    }

    # On Linux The Server Writes Its Console To Standard Output Too, Which Is Read Only To Keep It Out Of The Way
    if (-not $IsWindows) {
        $Server.Process.BeginOutputReadLine()
    }
}

function Stop-MatchServer {
    param([object] $Server)

    if ($Server.Process) {
        $Server.Process.Kill()
        $Server.Process.WaitForExit()
    }
}

# Returns What The Checks Of A Match Reported, And What Else Went Wrong In It, Or Nothing While The Match Has To Go On
# The Last Line Of The Log May Be Half Written, So Only Lines With Their Line Ending Count
function Get-MatchResult {
    param([object] $Server)

    # Asked Before The Log Is Read, So That Nothing That A Server Wrote Before It Exited Is Missed
    $hasExited = $Server.Process.HasExited
    $console = Read-ConsoleLog -LogsPath $Server.LogsPath

    $reports = foreach ($name in $Server.Checks.Name) {
        $report = [regex]::Match($console, "BOT CHECK (?:(?<passed>PASS) $name|FAIL ${name}: (?<reason>.*?))\r?\n")

        [pscustomobject] @{
            Name        = $name
            HasReported = $report.Success
            HasPassed   = $report.Groups['passed'].Success
            Reason      = $report.Success ? $report.Groups['reason'].Value : 'It Never Reported'
        }
    }

    $problems = @(
        [regex]::Matches($console, 'Error: (?:\[[\d:]+\] )?(.*\.lua:\d+: .*?)\r?\n') | ForEach-Object { $_.Groups[1].Value }
        [regex]::Matches($console, 'File "(/bots/.*?)" not found') | ForEach-Object { "The Script ""$($_.Groups[1].Value)"" Is Missing" }
        [regex]::Matches($console, 'Invalid bot name: (.*?)\r?\n') | ForEach-Object { "This Match Server Has No Bot Named ""$($_.Groups[1].Value)""" }
    )

    if (-not $problems -and $reports.HasReported -contains $false) {
        if ($hasExited) {
            $problems = @("The Match Server Exited With The Code $($Server.Process.ExitCode)")
        }

        elseif ($Server.Clock.Elapsed.TotalSeconds -ge $TimeLimitSeconds) {
            $problems = @("The Match Reached Its Limit Of $TimeLimitSeconds Seconds")
        }

        else {
            return
        }
    }

    return [pscustomobject] @{ Reports = $reports; Problems = @($problems | Select-Object -Unique) }
}

$serverPath = (Resolve-Path -LiteralPath $MatchServerPath).ProviderPath
$executablePath = Join-Path $serverPath ($IsWindows ? 'hon.exe' : 'hon')

if (-not (Test-Path -LiteralPath $executablePath -PathType Leaf) -or -not (Test-Path -LiteralPath (Join-Path $serverPath 'game') -PathType Container)) {
    throw "No Match Server Was Found In ""$MatchServerPath"""
}

$checks = @(Get-Check)

if ($Check) {
    $checks = @($checks | Where-Object Name -eq $Check)

    if (-not $checks) {
        throw "There Is No Check Named ""$Check"" In ""tests/bots/checks"""
    }
}

# The Checks That Need The Same Match Run In It One After Another
$groups = @($checks | Group-Object Settings)
$copyScript = Join-Path $PSScriptRoot 'Copy-Bots-To-Match-Server.ps1'
$serversFolder = Join-Path ([System.IO.Path]::GetTempPath()) "bot-checks-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
$servers = [System.Collections.Generic.List[object]]::new()
$nextMatch = 1
$failures = 0

# A Folder That Somebody Else Put There Ends The Run Here, Before Anything Has To Be Taken Away Again
& $copyScript -MatchServerPath $serverPath -Remove | Out-Null

try {
    & $copyScript -MatchServerPath $serverPath -IncludeTests | Out-Null

    while ($nextMatch -le $groups.Count -or $servers.Count -gt 0) {
        while ($nextMatch -le $groups.Count -and $servers.Count -lt $Parallel) {
            $server = [pscustomobject] @{
                Match    = $nextMatch
                Slot     = 0..($Parallel - 1) | Where-Object { $_ -notin $servers.Slot } | Select-Object -First 1
                Settings = $groups[$nextMatch - 1].Name
                Checks   = $groups[$nextMatch - 1].Group
                Process  = $null
                LogsPath = $null
                Clock    = [System.Diagnostics.Stopwatch]::StartNew()
            }

            $servers.Add($server)
            Start-MatchServer -Server $server
            $nextMatch++
        }

        Start-Sleep -Milliseconds 500

        foreach ($server in @($servers)) {
            $result = Get-MatchResult -Server $server

            if (-not $result) {
                continue
            }

            Stop-MatchServer -Server $server
            $servers.Remove($server) | Out-Null

            $failures += $result.Problems.Count + @($result.Reports | Where-Object HasPassed -eq $false).Count

            Write-Output $server.Settings
            $result.Reports | ForEach-Object { $_.HasPassed ? "    PASS $($_.Name)" : "    FAIL $($_.Name): $($_.Reason)" }
            $result.Problems | ForEach-Object { "    ERROR $_" }
        }
    }
}

finally {
    foreach ($server in $servers) {
        Stop-MatchServer -Server $server
    }

    & $copyScript -MatchServerPath $serverPath -Remove | Out-Null

    # The Logs Are Only Of Use When They Can Say Why Something Failed
    if ($failures -eq 0 -and (Test-Path -LiteralPath $serversFolder)) {
        Remove-Item -LiteralPath $serversFolder -Recurse
    }
}

if ($failures -gt 0) {
    Write-Output '' "The Logs Of The Match Servers Were Kept In ""$serversFolder"""
    exit 1
}
