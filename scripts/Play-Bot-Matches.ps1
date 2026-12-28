# Plays Matches Between Two Bot Line-Ups On Match Servers Without A Client, Several At Once And Faster Than Real Time, And Reports Who Won And How Well Each Bot Farmed

#Requires -Version 7.0

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $MatchServerPath,
    [Parameter(Mandatory)] [string] $Legion,
    [Parameter(Mandatory)] [string] $Hellbourne,
    [ValidatePattern('^\w+$')] [string] $Map = 'caldavar',
    [switch] $Casual,
    # PowerShell Keeps A Variable Named "Matches" For Itself
    [Alias('Matches')] [ValidateRange('Positive')] [int] $MatchCount = 1,
    # A Match Server Keeps One Processor Core Busy, So By Default Half Of Them Stay Free
    [ValidateRange('Positive')] [int] $Parallel = [Math]::Max(1, [Environment]::ProcessorCount -shr 1),
    [ValidateRange('Positive')] [int] $MinuteLimit = 90,
    # Each Match Server That Runs At The Same Time Takes Two Ports From Here On, One For The Game And One For Voice, So Two Runs At The Same Time Need Different Ones
    [ValidateRange(1024, 65534)] [int] $StartPort = 24000,
    [string] $ReportPath = (Join-Path ([System.IO.Path]::GetTempPath()) "bot-matches-$(Get-Date -Format 'yyyyMMdd-HHmmss')")
)

$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'Match-Server.psm1') -Scope Local -Force
Import-Module (Join-Path $PSScriptRoot 'Bot-Decisions.psm1') -Scope Local -Force

$firstTenMinutes = 10
$silenceLimitSeconds = 60
# How Many Causes Of Deaths, And Of Lost Creeps, The Report Names For Each Line-Up
$causeLimit = 3

# Returns How Many Minutes Of The Match A Game Log Covers
function Get-MatchMinutes {
    param([string] $Log)

    return [int] [regex]::Match($Log, ' time:(\d+)', 'RightToLeft').Groups[1].Value / 60000
}

# Counts An Event For The Whole Match, And For Its First Ten Minutes If It Fell Into Them
function Add-Event {
    param([object] $Counts, [string] $Name, [int] $Time)

    $Counts.$Name++

    if ($Time -le $firstTenMinutes * 60000) {
        $Counts."${Name}InFirstTen"++
    }
}

# Returns The Counts Of A Lane Before Its First Creep Has Died, With Those Of Both Teams
function New-LaneCounts {
    $counts = [pscustomobject] @{ LaneCreeps = 0; LaneCreepsInFirstTen = 0; Teams = @{} }

    foreach ($team in 1, 2) {
        $counts.Teams[$team] = [pscustomobject] @{ LastHits = 0; LastHitsInFirstTen = 0; Denies = 0; DeniesInFirstTen = 0 }
    }

    return $counts
}

# Reads From A Game Log Who Won, What Each Player Did, And How Many Lane Creeps Died, Whoever Killed Them
# Like The Game's Own Statistics, It Counts What A Hero's Summoned Units Kill For The Hero's Player
function Read-GameLog {
    param([string] $Log)

    $match = [pscustomobject] @{ Winner = $null; Minutes = Get-MatchMinutes -Log $Log; LaneCreeps = 0; LaneCreepsInFirstTen = 0; Lanes = [ordered] @{}; Players = [ordered] @{} }
    $denier = $null

    switch -Regex ($Log -split '\r?\n') {
        '^PLAYER_TEAM_CHANGE player:(\d+) team:(\d+)' {
            $match.Players[$Matches[1]] = [pscustomobject] @{
                Team                    = [int] $Matches[2]
                Hero                    = $null
                LastHits                = 0
                LastHitsInFirstTen      = 0
                Denies                  = 0
                DeniesInFirstTen        = 0
                NeutralCreeps           = 0
                NeutralCreepsInFirstTen = 0
                Gold                    = 0
                Experience              = 0.0
                Kills                   = 0
                Deaths                  = 0
                Assists                 = 0
            }

            continue
        }

        '^PLAYER_SELECT player:(\d+) hero:"(.*)"' {
            $match.Players[$Matches[1]].Hero = $Matches[2]
            continue
        }

        '^CREEP_DENY time:(\d+) .* player:(\d+) ' {
            Add-Event -Counts $match.Players[$Matches[2]] -Name 'Denies' -Time $Matches[1]
            $denier = $Matches[2]
            continue
        }

        '^KILL time:(\d+) x:\S+ y:\S+ z:\S+ (?:player:(\d+) )?team:\d+ target:"(Creep|Neutral)_(?:.* lane:"(\w+)")?' {
            if ($Matches[3] -eq 'Creep') {
                Add-Event -Counts $match -Name 'LaneCreeps' -Time $Matches[1]
            }

            # Only A Creep That Belongs To A Lane Has One In The Log
            if ($Matches[4]) {
                $lane = $match.Lanes[$Matches[4]] ??= New-LaneCounts
                $taker = $denier ?? $Matches[2]
                Add-Event -Counts $lane -Name 'LaneCreeps' -Time $Matches[1]

                if ($taker) {
                    Add-Event -Counts $lane.Teams[$match.Players[$taker].Team] -Name ($denier ? 'Denies' : 'LastHits') -Time $Matches[1]
                }
            }

            # The Server Writes A Denied Creep As A Kill Too, Right After The Deny
            if ($Matches[2] -and -not $denier) {
                Add-Event -Counts $match.Players[$Matches[2]] -Name ($Matches[3] -eq 'Creep' ? 'LastHits' : 'NeutralCreeps') -Time $Matches[1]
            }

            $denier = $null
            continue
        }

        '^HERO_DEATH .* player:(\d+) team:(\d+)(?: attacker:"[^"]*" owner:(\d+))?' {
            $match.Players[$Matches[1]].Deaths++

            # A Hero Can Also Fall To Its Own Team
            if ($Matches[3] -and $match.Players[$Matches[3]].Team -ne $Matches[2]) {
                $match.Players[$Matches[3]].Kills++
            }

            continue
        }

        '^HERO_SUICIDE .* player:(\d+) ' {
            $match.Players[$Matches[1]].Deaths++
            continue
        }

        '^HERO_ASSIST .* player:(\d+) ' {
            $match.Players[$Matches[1]].Assists++
            continue
        }

        '^GOLD_EARNED .* player:(\d+) .*gold:(\d+)$' {
            $match.Players[$Matches[1]].Gold += [int] $Matches[2]
            continue
        }

        '^EXP_EARNED .* player:(\d+) .*experience:([\d.]+)' {
            $match.Players[$Matches[1]].Experience += [double] $Matches[2]
            continue
        }

        '^GAME_(?:END|CONCEDE) .*winner:"(\d)"' {
            $match.Winner = [int] $Matches[1]
        }
    }

    return $match
}

# Returns The Bounds Of The 95% Wilson Interval, Between Which The Share Of Wins In The Long Run Most Likely Lies
function Get-WilsonInterval {
    param([int] $Wins, [int] $Total)

    $deviations = 1.96
    $share = $Wins / $Total
    $spread = $deviations * [Math]::Sqrt($share * (1 - $share) / $Total + $deviations * $deviations / (4 * $Total * $Total))
    $centre = $share + $deviations * $deviations / (2 * $Total)
    $scale = 1 + $deviations * $deviations / $Total

    return [Math]::Max(0.0, ($centre - $spread) / $scale), [Math]::Min(1.0, ($centre + $spread) / $scale)
}

# Returns A Part Of A Whole In Percent, Or Nothing If The Whole Is Empty
function Get-Percentage {
    param([double] $Part, [double] $Whole)

    return $Whole -gt 0 ? [Math]::Round($Part / $Whole * 100, 1) : $null
}

# Returns The Files In The Folder Whose Scripts Take The Place Of The Match Server's Own, With The Time Of Their Last Change, Or Nothing When There Are None
function Get-ExtensionState {
    # Without "Force", The File That Marks A Copy, Which Is New In Every Copy, Would Be Left Out On Linux
    return (Get-ChildItem -LiteralPath $extensionPath -File -Recurse -Force -ErrorAction Ignore | ForEach-Object { "$($_.FullName)|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)" }) -join "`n"
}

# Returns How A Match Ended, Or Nothing While It Is Still Being Played, And Stops The Whole Run When A Bot Is Missing From It
function Get-MatchResult {
    param([object] $Server)

    # Asked Before The Log Is Read, So That Nothing That A Server Wrote Before It Exited Is Missed
    $hasExited = $Server.Process.HasExited
    $console = ''
    $Server.Log = Read-ServerLog -LogsPath $Server.LogsPath -Filter 'game_*.log'

    if (-not $Server.HasStarted) {
        $console = Read-ServerLog -LogsPath $Server.LogsPath -Filter 'Slave*.log'

        if ($console -match 'Invalid bot name: (.+?)\r?\n') {
            throw "This Match Server Has No Bot Named ""$($Matches[1])"""
        }

        if ($console -match 'Failed to find hero definition for "(.+?)"') {
            throw "This Match Server Has No Hero Named ""$($Matches[1])"", Which The ""heroname"" In A Bot's Definition Names"
        }

        if ($Server.Log -match '(?m)^GAME_START') {
            $players = (Read-GameLog -Log $Server.Log).Players.Values

            foreach ($team in 1, 2) {
                $bots = $Server.LineUps[$team - 1].Bots
                $joined = @($players | Where-Object Team -eq $team).Count

                if ($joined -ne $bots.Count) {
                    $refused = [regex]::Match($console, 'Unable to add (.+?)\r?\n').Groups[1].Value
                    $hint = $refused ? ". ""$refused"" Was Refused, Most Likely Because The ""rootlua"" In Its Definition Names No File" : $joined -eq 0 ? '. This Match Server May Be Too Old To Know Line-Ups' : ''
                    throw "Only $joined Of The $($bots.Count) Bots Of ""$($bots -join '|')"" Joined The Match$hint"
                }
            }

            $Server.HasStarted = $true
        }
    }

    if ($Server.Log -match '(?m)^GAME_END ') {
        return 'Finished'
    }

    if ($Server.Log -match '(?m)^GAME_CONCEDE ') {
        return 'Conceded'
    }

    if ($hasExited) {
        return 'Crashed'
    }

    if ((Get-MatchMinutes -Log $Server.Log) -ge $MinuteLimit) {
        return 'Unfinished'
    }

    $written = $Server.Log.Length + $console.Length

    if ($written -ne $Server.Written) {
        $Server.Written = $written
        $Server.Silence.Restart()
    }

    elseif ($Server.Silence.Elapsed.TotalSeconds -ge $silenceLimitSeconds) {
        return 'Hung'
    }
}

# Adds What The Bots Of A Match Wrote About Their Mistakes To The Report, If They Wrote Anything
function Add-MistakesToReport {
    param([object] $Server)

    $botsLog = Get-ChildItem -LiteralPath $Server.LogsPath -File -Filter 'game_*.bots.log' -ErrorAction Ignore | Sort-Object Name | Select-Object -First 1

    if (-not $botsLog) {
        return
    }

    $match = Read-BotMatch -LogPath $botsLog.FullName -Name "Match $($Server.Match)"

    foreach ($mistake in Get-Mistakes -Match $match -Players @(Find-Player -Match $match -Optional)) {
        $mistakeRows.Add([pscustomobject] @{ Match = $Server.Match; LineUp = $Server.LineUps[$mistake.Player.Team - 1].Name; Mistake = $mistake })
    }
}

# Adds The Rows Of A Match That Is Over To The Report
function Add-MatchToReport {
    param([object] $Server, [string] $Result)

    $log = Read-GameLog -Log $Server.Log
    $players = @($log.Players.Values)
    $scriptErrors = @(Get-ScriptError -Console (Read-ServerLog -LogsPath $Server.LogsPath -Filter 'Slave*.log'))

    $matchRows.Add([pscustomobject] @{
        Match                     = $Server.Match
        Result                    = $Result
        Winner                    = $log.Winner ? $Server.LineUps[$log.Winner - 1].Name : $null
        Minutes                   = [Math]::Round($log.Minutes, 2)
        Legion                    = $Server.LineUps[0].Name
        Hellbourne                = $Server.LineUps[1].Name
        LaneCreeps                = $log.LaneCreeps
        LaneCreepsTaken           = [int] ($players | Measure-Object { $_.LastHits + $_.Denies } -Sum).Sum
        LaneCreepsInFirstTen      = $log.LaneCreepsInFirstTen
        LaneCreepsTakenInFirstTen = [int] ($players | Measure-Object { $_.LastHitsInFirstTen + $_.DeniesInFirstTen } -Sum).Sum
        ScriptErrors              = $scriptErrors.Count
        FirstScriptError          = $scriptErrors[0]
    })

    if ($log.Minutes -eq 0) {
        return
    }

    Add-MistakesToReport -Server $Server
    $earlyMinutes = [Math]::Min([double] $firstTenMinutes, $log.Minutes)

    foreach ($team in 1, 2) {
        $lineUp = $Server.LineUps[$team - 1]
        $teamPlayers = @($players | Where-Object Team -eq $team)

        # The Bots Of A Team Join In The Order Of Its Line-Up
        for ($index = 0; $index -lt $teamPlayers.Count; $index++) {
            $player = $teamPlayers[$index]

            $botRows.Add([pscustomobject] @{
                Match                            = $Server.Match
                Result                           = $Result
                LineUp                           = $lineUp.Name
                Team                             = $team -eq 1 ? 'Legion' : 'Hellbourne'
                Bot                              = $lineUp.Bots[$index]
                Hero                             = $player.Hero
                LastHitsPerMinute                = [Math]::Round($player.LastHits / $log.Minutes, 2)
                DeniesPerMinute                  = [Math]::Round($player.Denies / $log.Minutes, 2)
                NeutralCreepsPerMinute           = [Math]::Round($player.NeutralCreeps / $log.Minutes, 2)
                LastHitsPerMinuteInFirstTen      = [Math]::Round($player.LastHitsInFirstTen / $earlyMinutes, 2)
                DeniesPerMinuteInFirstTen        = [Math]::Round($player.DeniesInFirstTen / $earlyMinutes, 2)
                NeutralCreepsPerMinuteInFirstTen = [Math]::Round($player.NeutralCreepsInFirstTen / $earlyMinutes, 2)
                # The Server Writes The Gold That Every Player Gets Over Time Only When The Match Ends
                Gold                             = $log.Winner ? $player.Gold : $null
                Experience                       = [Math]::Round($player.Experience)
                Kills                            = $player.Kills
                Deaths                           = $player.Deaths
                Assists                          = $player.Assists
            })
        }

        foreach ($lane in $log.Lanes.Keys) {
            $laneCounts = $log.Lanes[$lane]
            $taken = $laneCounts.Teams[$team]

            $laneRows.Add([pscustomobject] @{
                Match                     = $Server.Match
                Result                    = $Result
                LineUp                    = $lineUp.Name
                Team                      = $team -eq 1 ? 'Legion' : 'Hellbourne'
                Lane                      = $lane
                LaneCreeps                = $laneCounts.LaneCreeps
                LastHits                  = $taken.LastHits
                Denies                    = $taken.Denies
                TakenPercentage           = Get-Percentage -Part ($taken.LastHits + $taken.Denies) -Whole $laneCounts.LaneCreeps
                LaneCreepsInFirstTen      = $laneCounts.LaneCreepsInFirstTen
                LastHitsInFirstTen        = $taken.LastHitsInFirstTen
                DeniesInFirstTen          = $taken.DeniesInFirstTen
                TakenPercentageInFirstTen = Get-Percentage -Part ($taken.LastHitsInFirstTen + $taken.DeniesInFirstTen) -Whole $laneCounts.LaneCreepsInFirstTen
            })
        }
    }
}

# Returns Which Share Of The Creeps On Each Lane The Given Rows Took Together, As One Line
function Get-LaneLine {
    param([object[]] $Rows, [string] $Suffix, [string] $Title)

    $lanes = foreach ($lane in $Rows | Group-Object Lane) {
        # Both Sides Have A Row For Each Lane Of A Match, With The Same Creeps
        $creeps = ($lane.Group | Sort-Object Match -Unique | Measure-Object "LaneCreeps$Suffix" -Sum).Sum
        $lastHits, $denies = 'LastHits', 'Denies' | ForEach-Object { ($lane.Group | Measure-Object "$_$Suffix" -Sum).Sum }

        if ($creeps -gt 0) {
            "$(Get-Percentage -Part ($lastHits + $denies) -Whole $creeps)% On ""$($lane.Name)"" ($(Get-Percentage -Part $lastHits -Whole $creeps)% Last Hit, $(Get-Percentage -Part $denies -Whole $creeps)% Denied)"
        }
    }

    if ($lanes) {
        "    Creeps Taken On Each Lane In The ${Title}: $($lanes -join ', ')"
    }
}

# Returns The Readable Part Of The Report, As Lines
function Get-Summary {
    "Bot Matches On ""$Map"" With $($Casual ? 'Casual' : 'Normal') Rules"
    $extensionState ? 'The Bots Came From "KONGOR/extensions/bots", And From The Match Server''s Own Files For Whatever Is Not There' : 'The Bots Came From The Match Server''s Own Files, Because There Were None In "KONGOR/extensions/bots"'
    ''
    "Matches: $(('Finished', 'Conceded', 'Crashed', 'Hung', 'Unfinished' | ForEach-Object { "$(@($matchRows | Where-Object Result -eq $_).Count) $_" }) -join ', ')"

    $brokenMatches = @($matchRows | Where-Object ScriptErrors -gt 0 | Sort-Object Match)
    $scriptErrorCount = ($matchRows | Measure-Object ScriptErrors -Sum).Sum
    "Script Errors: $($brokenMatches ? "$scriptErrorCount, In $($brokenMatches.Count) Of $($matchRows.Count) Matches. The First, In Match $($brokenMatches[0].Match): $($brokenMatches[0].FirstScriptError)" : 'None')"

    'Crashed And Hung Matches Are Left Out Of All Figures Below, And Unfinished Ones Count For The Farm But Not For The Wins'

    # A Server That Failed Says Nothing About The Bots, But A Match That Reached The Limit Shows How They Farm
    $playedMatches = @($matchRows | Where-Object Result -notin 'Crashed', 'Hung')
    $wonMatches = @($matchRows | Where-Object Winner)
    $firstTenTitle = @($playedMatches | Where-Object Minutes -lt $firstTenMinutes) ? 'First Ten Minutes (All Of A Shorter Match)' : 'First Ten Minutes'

    foreach ($lineUp in $lineUps) {
        ''
        "$($lineUp.Name) Line-Up, On $($lineUp.FirstTeam) In Match 1: $($lineUp.Bots -join '|')"

        if ($wonMatches) {
            $wins = @($wonMatches | Where-Object Winner -eq $lineUp.Name).Count
            $low, $high = Get-WilsonInterval -Wins $wins -Total $wonMatches.Count | ForEach-Object { [Math]::Round($_ * 100) }

            $sides = foreach ($side in 'Legion', 'Hellbourne') {
                $sideMatches = @($wonMatches | Where-Object $side -eq $lineUp.Name)
                "$(@($sideMatches | Where-Object Winner -eq $lineUp.Name).Count) Of $($sideMatches.Count) As $side"
            }

            "    Won $wins Of $($wonMatches.Count) Matches ($($sides -join ' And ')), Which Is $([Math]::Round($wins / $wonMatches.Count * 100))%, With A 95% Interval From $low% To $high%"
        }

        $rows = @($botRows | Where-Object { $_.LineUp -eq $lineUp.Name -and $_.Match -in $playedMatches.Match })

        if ($rows) {
            foreach ($period in @{ Title = 'Whole Match'; Suffix = '' }, @{ Title = $firstTenTitle; Suffix = 'InFirstTen' }) {
                $lastHits, $denies, $neutralCreeps = 'LastHitsPerMinute', 'DeniesPerMinute', 'NeutralCreepsPerMinute' | ForEach-Object { [Math]::Round(($rows | Measure-Object "$_$($period.Suffix)" -Average).Average, 2) }
                "    Each Bot, In A Minute Of The $($period.Title): $lastHits Last Hits, $denies Denies, And $neutralCreeps Neutral Creeps"
                Get-LaneLine -Rows @($laneRows | Where-Object { $_.LineUp -eq $lineUp.Name -and $_.Match -in $playedMatches.Match }) -Suffix $period.Suffix -Title $period.Title
            }
        }

        # Only Bots With The New Brain Write Down What Went Otherwise Than They Had Planned
        $mistakes = @($mistakeRows | Where-Object { $_.LineUp -eq $lineUp.Name -and $_.Match -in $playedMatches.Match } | ForEach-Object Mistake)

        if ($mistakes) {
            Get-MistakeSummary -Mistakes $mistakes -CauseLimit $causeLimit -Short | ForEach-Object { "    $_" }
            '    "Explain-Bot-Match.ps1" Tells More About Each Of Them'
        }
    }

    $sums = $playedMatches | Measure-Object LaneCreeps, LaneCreepsTaken, LaneCreepsInFirstTen, LaneCreepsTakenInFirstTen -Sum

    if ($sums -and $sums[0].Sum -gt 0) {
        ''
        "Lane Creeps That Were Last Hit Or Denied: $([Math]::Round($sums[1].Sum / $sums[0].Sum * 100, 1))% In The Whole Match, And $([Math]::Round($sums[3].Sum / $sums[2].Sum * 100, 1))% In The $firstTenTitle"
        $playedLaneRows = @($laneRows | Where-Object Match -in $playedMatches.Match)

        if (-not $playedLaneRows) {
            '    Warning: The Logs Name No Lane For Any Of These Creeps, So All Figures For Single Lanes Are Missing. This Match Server May Be Too Old To Write Them'
        }

        Get-LaneLine -Rows $playedLaneRows -Suffix '' -Title 'Whole Match'
        Get-LaneLine -Rows $playedLaneRows -Suffix 'InFirstTen' -Title $firstTenTitle
    }
}

# Writes The Whole Report Again, And Returns A Message For Each File That Could Not Be Written, Such As One That Is Open In A Spreadsheet
function Write-Report {
    $files = [ordered] @{
        'Matches.csv' = $matchRows | Sort-Object Match | ConvertTo-Csv
        'Bots.csv'    = $botRows | Sort-Object Match -Stable | ConvertTo-Csv
        'Lanes.csv'   = $laneRows | Sort-Object Match -Stable | ConvertTo-Csv
        'Summary.txt' = Get-Summary
    }

    foreach ($name in $files.Keys) {
        try {
            Set-Content -LiteralPath (Join-Path $reportFolder $name) -Value $files[$name]
        }

        catch {
            """$name"" Could Not Be Written: $($_.Exception.Message)"
        }
    }
}

foreach ($lineUp in $Legion, $Hellbourne) {
    if ($lineUp -notmatch "^[\w'-]+(@[1-5])?(\|[\w'-]+(@[1-5])?)*$") {
        throw "The Line-Up ""$lineUp"" Is Not Written As ""Bot@Level|Bot@Level"", Without Spaces, And With Levels From 1 To 5"
    }
}

$executablePath = Find-MatchServer -MatchServerPath $MatchServerPath
$extensionPath = Join-Path $MatchServerPath 'KONGOR' 'extensions' 'bots'

# A Folder That Exists Already Is Refused Here, So That No Old Log Is Taken For A New One
$reportFolder = (New-Item -ItemType Directory -Path $ReportPath).FullName

$lineUps = @(
    [pscustomobject] @{ Name = 'First'; FirstTeam = 'Legion'; Bots = $Legion -split '\|' }
    [pscustomobject] @{ Name = 'Second'; FirstTeam = 'Hellbourne'; Bots = $Hellbourne -split '\|' }
)

$matchRows = [System.Collections.Generic.List[object]]::new()
$botRows = [System.Collections.Generic.List[object]]::new()
$laneRows = [System.Collections.Generic.List[object]]::new()
$mistakeRows = [System.Collections.Generic.List[object]]::new()
$servers = [System.Collections.Generic.List[object]]::new()
$nextMatch = 1
$problems = @()
$culture = [System.Globalization.CultureInfo]::CurrentCulture

Write-Output "The Report And The Servers' Files Go To ""$reportFolder"""

# A Single Match Is Only A Look At How The Bots Play
if ($MatchCount -gt 1 -and $MatchCount % 2 -eq 1) {
    Write-Warning 'The Number Of Matches Is Odd, So One Line-Up Plays Once More Than The Other On The Better Side'
}

try {
    # Otherwise A Decimal Comma Would Get Into The Report On Computers Set To Some Regions
    [System.Globalization.CultureInfo]::CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture
    # The Region Also Decides The Order Of The Files, So Every State Has To Be Taken In The Same One
    $extensionState = Get-ExtensionState

    while ($nextMatch -le $MatchCount -or $servers.Count -gt 0) {
        while ($nextMatch -le $MatchCount -and $servers.Count -lt $Parallel) {
            $server = [pscustomobject] @{
                Match      = $nextMatch
                Port       = Get-NextPort -StartPort $StartPort -Servers $servers
                # The Line-Ups Swap Sides After Every Match, So That Neither Profits From The Better Side
                LineUps    = $nextMatch % 2 -eq 1 ? $lineUps : $lineUps[1, 0]
                Process    = $null
                LogsPath   = $null
                Log        = ''
                HasStarted = $false
                Written    = 0
                Silence    = [System.Diagnostics.Stopwatch]::StartNew()
            }

            $settings = "map:$Map mode:bm allowduplicate:true bots1:$($server.LineUps[0].Bots -join '|') bots2:$($server.LineUps[1].Bots -join '|')"

            if ($Casual) {
                $settings += ' casual:true'
            }

            $servers.Add($server)
            # A Match Runs Faster Than The Clock Even On A Slow Computer, So It Never Takes Longer Than Its Minutes
            Start-MatchServer -Server $server -ExecutablePath $executablePath -UserPath (Join-Path $reportFolder 'servers' "match-$nextMatch") -Settings $settings -LimitSeconds ($MinuteLimit * 60)
            $nextMatch++
        }

        Start-Sleep -Seconds 1
        $currentState = Get-ExtensionState

        # Every Match Loads The Scripts Anew, So From Here On The Matches Would Be Played By Other Bots
        if ($currentState -cne $extensionState) {
            throw "The Bots In ""$extensionPath"" $(-not $extensionState ? 'Appeared' : -not $currentState ? 'Disappeared' : 'Changed') During The Run, So The Run Has Ended. The Report In ""$reportFolder"" Holds The Matches That Were Over Before"
        }

        foreach ($server in @($servers)) {
            $result = Get-MatchResult -Server $server

            if (-not $result) {
                continue
            }

            Stop-MatchServer -Server $server
            $servers.Remove($server) | Out-Null

            # The Report Is Written Again After Every Match, So That An Interrupted Run Keeps The Matches It Has Played
            Add-MatchToReport -Server $server -Result $result
            $problems = @(Write-Report)
            $problems | ForEach-Object { Write-Warning "$_ It Will Be Tried Again" }

            $row = $matchRows[-1]
            Write-Output "Match $($row.Match) Of ${MatchCount}: $($row.Winner ? "$($row.Winner) Line-Up Won As $($row.Winner -eq $row.Legion ? 'Legion' : 'Hellbourne')" : $row.Result) After $([Math]::Round($row.Minutes)) Minutes"
        }
    }
}

finally {
    foreach ($server in $servers) {
        Stop-MatchServer -Server $server
    }

    # The Last Chance For A File That Could Not Be Written After The Last Match
    if ($problems) {
        $problems = @(Write-Report)
    }

    [System.Globalization.CultureInfo]::CurrentCulture = $culture
}

Write-Output '' (Get-Summary)

if (-not ($matchRows | Where-Object Result -notin 'Crashed', 'Hung')) {
    throw "No Match Could Be Counted, Because Every Match Server Exited Or Stopped Writing Its Logs. The Logs In ""$(Join-Path $reportFolder 'servers')"" May Say Why"
}

if ($problems) {
    throw "The Report Is Not Complete: $($problems -join ' ')"
}
