# Plays The Matches Of The Gold Standard, Which "tests/bots/gold_standard.psd1" Describes, And Tells Whether The Bots Take As Many Creeps As It Asks For
# It Exits With 0 When They Have Passed, With 1 When They Have Failed Or When The Tool Itself Could Not Go On, And With 2 When The Matches Do Not Decide It

#Requires -Version 7.0

[CmdletBinding(DefaultParameterSetName = 'Play')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Play')] [string] $MatchServerPath,
    # A Few Matches Show Whether A Change Has Broken Something, But Only Many Of Them Prove That The Mark Is Reached
    # PowerShell Keeps A Variable Named "Matches" For Itself
    [Parameter(ParameterSetName = 'Play')] [Alias('Matches')] [ValidateRange('Positive')] [int] $MatchCount = 20,
    # A Match Server Keeps One Processor Core Busy, So By Default Half Of Them Stay Free
    [Parameter(ParameterSetName = 'Play')] [ValidateRange('Positive')] [int] $Parallel = [Math]::Max(1, [Environment]::ProcessorCount -shr 1),
    # Every Match Takes Two Ports Of Its Own From Here On, One For The Game And One For Voice, So Two Runs At The Same Time Need Different Ones
    [Parameter(ParameterSetName = 'Play')] [ValidateRange(1024, 65534)] [int] $StartPort = 24000,
    [Parameter(ParameterSetName = 'Play')] [string] $ReportPath = (Join-Path ([System.IO.Path]::GetTempPath()) "gold-standard-$(Get-Date -Format 'yyyyMMdd-HHmmss')"),
    # Counts The Matches Of An Earlier Run Again Instead, Or Of Several Runs Whose Reports Are In One Folder
    [Parameter(Mandatory, ParameterSetName = 'Count')] [string] $CountPath
)

$ErrorActionPreference = 'Stop'

$standard = Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot '..' 'tests' 'bots' 'gold_standard.psd1')
$countedMinutes = 10
# Every Pair Of Bots Plays On Both Sides
$smallestCount = 2 * $standard.Pairs.Count
$expectedCount = $CountPath ? 0 : $MatchCount

# Returns Each Match In The Reports Of A Folder, With What Its Bots Took On The Lane Of The Gold Standard
function Read-Match {
    param([string] $Path)

    foreach ($file in Get-ChildItem -LiteralPath $Path -File -Recurse -Filter 'Matches.csv' | Sort-Object FullName) {
        $bots = @(Import-Csv -LiteralPath (Join-Path $file.DirectoryName 'Bots.csv'))
        $lanes = @(Import-Csv -LiteralPath (Join-Path $file.DirectoryName 'Lanes.csv') | Where-Object Lane -eq $standard.Lane)

        foreach ($match in Import-Csv -LiteralPath $file.FullName) {
            $matchBots = @($bots | Where-Object Match -eq $match.Match)
            # Both Sides Have A Row For The Lane, With The Same Creeps
            $sides = @($lanes | Where-Object Match -eq $match.Match)

            [pscustomobject] @{
                IsPlayed     = $match.Result -notin 'Crashed', 'Hung'
                Pair         = ($matchBots.Bot | Sort-Object) -join ' '
                Legion       = @($matchBots | Where-Object Team -eq 'Legion').Bot -join ' '
                Creeps       = $sides ? [int] $sides[0].LaneCreepsInFirstTen : 0
                LastHits     = [int] ($sides | Measure-Object LastHitsInFirstTen -Sum).Sum
                Denies       = [int] ($sides | Measure-Object DeniesInFirstTen -Sum).Sum
                Deaths       = [int] ($matchBots | Measure-Object Deaths -Sum).Sum
                ScriptErrors = [int] $match.ScriptErrors
            }
        }
    }
}

# Returns The Name Of Each Folder That Is For The Report Of A Match, But Has None
function Get-FolderWithoutReport {
    param([string] $Path)

    if (Test-Path -LiteralPath (Join-Path $Path 'Matches.csv')) {
        return
    }

    # What The Match Servers Wrote Is No Report
    $folders = @(Get-ChildItem -LiteralPath $Path -Directory | Where-Object Name -ne 'servers')

    if ($folders.Count -eq 0) {
        return Split-Path -Leaf $Path
    }

    $folders | ForEach-Object { Get-FolderWithoutReport -Path $_.FullName }
}

# Returns The Standard Error Of The Share Of Creeps That Was Taken, Or Nothing When There Are Too Few Matches To Tell It
# Two Matches Of The Same Bots With The Sides Swapped Count As One Outcome, Since What One Side Has Ahead Of The Other Is Not Chance
function Get-ShareError {
    param([object[]] $PlayedMatches, [double] $Share)

    $differences = @(foreach ($pair in $PlayedMatches | Group-Object Pair) {
        $sides = @($pair.Group | Group-Object Legion)

        for ($index = 0; $index -lt ($sides | Measure-Object Count -Maximum).Maximum; $index++) {
            $outcome = @($sides | ForEach-Object { $_.Group | Select-Object -Skip $index -First 1 })
            ($outcome | Measure-Object { $_.LastHits + $_.Denies - $Share * $_.Creeps } -Sum).Sum
        }
    })

    if ($differences.Count -gt 1) {
        $squares = ($differences | Measure-Object { $_ * $_ } -Sum).Sum

        return [Math]::Sqrt($squares * $differences.Count / ($differences.Count - 1)) / ($PlayedMatches | Measure-Object Creeps -Sum).Sum
    }
}

# Returns A Number As Every Computer Writes It, Whatever Its Region
function Format-Number {
    param([double] $Number, [int] $Decimals)

    return $Number.ToString("F$Decimals", [cultureinfo]::InvariantCulture)
}

if (-not $CountPath) {
    # Otherwise Some Pairs Would Count For More Than Others, Or One Side For More Than The Other
    if ($MatchCount % $smallestCount -ne 0) {
        throw "The Number Of Matches Has To Be A Multiple Of $smallestCount, So That All Pairs Of Bots Play Equally Often, And On Both Sides"
    }

    $copyScript = Join-Path $PSScriptRoot 'Copy-Bots-To-Match-Server.ps1'

    # A Folder That Exists Already Is Refused Here, So That No Old Report Is Counted As Well
    $CountPath = (New-Item -ItemType Directory -Path $ReportPath).FullName
    Write-Output "The Reports And The Servers' Files Go To ""$CountPath"""

    # A Folder That Somebody Else Put There Ends The Run Here, Before Anything Has To Be Taken Away Again
    & $copyScript -MatchServerPath $MatchServerPath -Remove | Out-Null

    try {
        & $copyScript -MatchServerPath $MatchServerPath -IncludeTests | Out-Null

        # How Much The Bots Take Is Told Only At The End, Since A Run That Is Stopped When It Looks Good Would Prove Nothing
        1..$MatchCount | ForEach-Object -ThrottleLimit $Parallel -Parallel {
            $ErrorActionPreference = 'Stop'
            $pairs = $using:standard.Pairs
            $bots = $pairs[(($_ - 1) -shr 1) % $pairs.Count]
            $legion, $hellbourne = $_ % 2 -eq 1 ? $bots : $bots[1, 0]
            $title = "Match $_ Of ${using:MatchCount}, With ""$legion"" As Legion And ""$hellbourne"" As Hellbourne"

            try {
                & (Join-Path $using:PSScriptRoot 'Play-Bot-Matches.ps1') -MatchServerPath $using:MatchServerPath -Legion $legion -Hellbourne $hellbourne -Map $using:standard.Map -MinuteLimit $using:countedMinutes -Parallel 1 -StartPort ($using:StartPort + 2 * ($_ - 1)) -ReportPath (Join-Path $using:CountPath "match-$($_.ToString('0000'))") | Out-Null
                "$title, Is Over"
            }

            catch {
                "$title, Failed: $($_.Exception.Message)"
            }
        }
    }

    finally {
        & $copyScript -MatchServerPath $MatchServerPath -Remove | Out-Null
    }
}

$allMatches = @(Read-Match -Path $CountPath)
$playedMatches = @($allMatches | Where-Object IsPlayed)
$emptyFolders = @(Get-FolderWithoutReport -Path $CountPath)
$lostCount = [Math]::Max($allMatches.Count + $emptyFolders.Count, $expectedCount) - $playedMatches.Count
$creepCount, $lastHitCount, $denyCount, $deathCount, $errorCount = 'Creeps', 'LastHits', 'Denies', 'Deaths', 'ScriptErrors' | ForEach-Object { ($playedMatches | Measure-Object $_ -Sum).Sum }

# Matches Of Which None Can Be Counted Leave The Outcome Open, But A Folder Without Any Match Is A Mistake
if (-not $playedMatches -and ($allMatches -or $expectedCount -gt 0)) {
    Write-Output "Not Decided, Since All $lostCount Matches Crashed, Hung, Or Left No Report"
    exit 2
}

if (-not $creepCount) {
    throw "No Match With Creeps On ""$($standard.Lane)"" Was Found In ""$CountPath"""
}

$knownPairs = $standard.Pairs | ForEach-Object { ($_ | Sort-Object) -join ' ' }
$strangers = @($playedMatches.Pair | Where-Object { $_ -notin $knownPairs } | Select-Object -Unique)

if ($strangers) {
    throw "The Gold Standard Says Nothing About Matches Between These Bots: $($strangers -join ', ')"
}

$share = ($lastHitCount + $denyCount) / $creepCount
$shareError = Get-ShareError -PlayedMatches $playedMatches -Share $share
$errorText = $null -ne $shareError ? ", With A Standard Error Of $(Format-Number (100 * $shareError) 2)" : ''
$botCount = 2 * $playedMatches.Count
$isReached = 100 * $share -ge $standard.Mark

Write-Output @(
    ''
    "$creepCount Creeps Died On ""$($standard.Lane)"" In The First $countedMinutes Minutes Of $($playedMatches.Count) Matches"
    "    The Bots Took $($lastHitCount + $denyCount) Of Them, Which Is $(Format-Number (100 * $share) 2)%$errorText"
    "    They Last Hit $(Format-Number (100 * $lastHitCount / $creepCount) 2)%, And Denied $(Format-Number (100 * $denyCount / $creepCount) 2)%"
    "    Each Bot, In Each Match: $(Format-Number ($lastHitCount / $botCount) 1) Last Hits, $(Format-Number ($denyCount / $botCount) 1) Denies, And $(Format-Number ($deathCount / $botCount) 2) Deaths"
    "    Script Errors: $($errorCount -gt 0 ? "$errorCount, In $(@($playedMatches | Where-Object ScriptErrors -gt 0).Count) Matches" : 'None')"
    ''
)

if ($lostCount -gt 0) {
    Write-Output "Not Decided, Since $lostCount Of The Matches Crashed, Hung, Or Left No Report"

    if ($emptyFolders) {
        Write-Output "There Is No Report In $($emptyFolders -join ', ')"
    }

    exit 2
}

# How Often Each Pair Has Played With Each Of Its Bots As Legion
$orderCounts = foreach ($pair in $standard.Pairs) {
    foreach ($bot in $pair) {
        @($playedMatches | Where-Object { $_.Pair -eq (($pair | Sort-Object) -join ' ') -and $_.Legion -eq $bot }).Count
    }
}

if (@($orderCounts | Select-Object -Unique).Count -gt 1) {
    Write-Output 'Not Decided, Since Not All Pairs Of Bots Have Played Equally Often On Both Sides'
    exit 2
}

# Both Are In Percent, And Chance Alone Seldom Moves The Share By More Than Two Standard Errors
$distance = [Math]::Abs(100 * $share - $standard.Mark)
$chance = $null -ne $shareError ? 200 * $shareError : [double]::PositiveInfinity

if ($isReached) {
    Write-Output "Passed: The Mark Is $($standard.Mark)%"

    if ($distance -lt $chance) {
        Write-Output 'The Share Is So Close To The Mark That This Can Be Chance, Which Only More Matches Make Less Likely'
    }

    exit 0
}

if ($distance -lt $chance) {
    Write-Output "Not Decided: The Mark Is $($standard.Mark)%, And The Share Is So Little Below It That This Can Be Chance"

    if ($null -ne $shareError) {
        # The Standard Error Shrinks With The Square Root Of The Number Of Matches
        $neededCount = $smallestCount * [Math]::Ceiling($playedMatches.Count * [Math]::Pow($chance / $distance, 2) / $smallestCount)
        # Close To The Mark, The Number Would Grow Without End
        $largestCount = [Math]::Max(20 * $smallestCount, $playedMatches.Count)
        Write-Output "If The Share Stays As It Is, $($neededCount -gt $largestCount ? "More Than $largestCount" : "About $neededCount") Matches In All Would Decide It"
    }

    exit 2
}

Write-Output "Failed: The Mark Is $($standard.Mark)%"
exit 1
