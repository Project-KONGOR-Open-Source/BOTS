# Tells In Plain Sentences What Bots Decided In A Match And Why, With What Died In It In Between, From The Two Logs That A Match Server Writes

#Requires -Version 7.0

[CmdletBinding(DefaultParameterSetName = 'Story')]
param(
    # The Log Of A Match, Or What The Bots Wrote Beside It; With "Summary" Also A Folder With Any Number Of Them
    [Parameter(Mandatory)] [string] $LogPath,
    # As Players Know The Hero, With Or Without Its Team, Such As "Glacius (Legion)"; Without A Name, All Bots Are Explained
    [string] $Hero,
    # Times Are Written As On The Clock Of The Match, Which Its Replay Shows As Well, Such As "12:05"; What Began Before "From" And Still Lasts Then Is Told Too
    [Parameter(ParameterSetName = 'Story')] [Parameter(ParameterSetName = 'Summary')] [string] $From,
    [Parameter(ParameterSetName = 'Story')] [Parameter(ParameterSetName = 'Summary')] [string] $To,
    # Counts What Went Wrong Instead, The Commonest First
    [Parameter(ParameterSetName = 'Summary')] [switch] $Summary,
    # Writes What The Hero Saw At This Time As A File Instead, Which "Test-Bots.ps1" Puts On The Map Again
    [Parameter(Mandatory, ParameterSetName = 'Scene')] [string] $Scene,
    [Parameter(ParameterSetName = 'Scene')] [string] $ScenePath
)

$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'Bot-Decisions.psm1') -Scope Local -Force

$firstTime = $From ? (ConvertFrom-MatchClock $From) : 0
# The Clock Shows A Second Until The Next One Begins
$lastTime = $To ? (ConvertFrom-MatchClock $To) + 999 : [long]::MaxValue

if ($firstTime -gt $lastTime) {
    throw """-From $From"" Is Later Than ""-To $To"""
}

$folder = (Resolve-Path -LiteralPath $LogPath).ProviderPath
$isFolder = Test-Path -LiteralPath $folder -PathType Container

if ($isFolder -and -not $Summary) {
    throw """$LogPath"" Is A Folder, And Only A Summary Can Tell Of All The Logs In It: Add ""-Summary"", Or Name The Log Of One Match"
}

if ($Scene) {
    $match = Read-BotMatch -LogPath $LogPath
    $players = @(Find-Player -Match $match -Name $Hero)

    if ($players.Count -ne 1) {
        throw "A Scene Is What One Bot Saw, So ""-Hero"" Has To Name One Of $(Join-Words -Words $players.Label -Last 'Or')"
    }

    $lines = Get-Scene -Match $match -Player $players[0] -Time (ConvertFrom-MatchClock $Scene)
    $path = $ScenePath ? $ScenePath : "$(($players[0].Label -replace '\W+', '_').Trim('_'))_$($Scene -replace ':', '_').lua".ToLowerInvariant()
    # A Scene Can Become A Check, And The Files Of The Checks End Their Lines In The Same Way On Every System
    Set-Content -LiteralPath $path -Value "$($lines -join "`n")`n" -NoNewline

    $lines | Where-Object { $_.StartsWith('-- ') } | ForEach-Object { $_.Substring(3) }
    'What The Scene Does Not Restore:'
    Get-SceneLimits -Text ($lines -join "`n") | ForEach-Object { "    $_" }
    "The Scene Is In ""$((Resolve-Path -LiteralPath $path).ProviderPath)"", And ""Test-Bots.ps1 -ScenePath"" Plays It"

    return
}

if (-not $Summary) {
    $match = Read-BotMatch -LogPath $LogPath
    Get-MatchStory -Match $match -Players @(Find-Player -Match $match -Name $Hero) -From $firstTime -To $lastTime -WithTeams:(-not $Hero)
    Get-LogGap -Match $match | Write-Warning

    return
}

$logPaths = @($folder)

if ($isFolder) {
    $logPaths = @(Get-ChildItem -LiteralPath $folder -File -Recurse -Filter '*.bots.log' | Sort-Object FullName | ForEach-Object FullName)
}

if ($logPaths.Count -eq 0) {
    throw "There Is No Log Of Bots In ""$LogPath"""
}

$heroCount = 0
$logEnds = [System.Collections.Generic.List[string]]::new()

$mistakes = foreach ($path in $logPaths) {
    # Every Match Server Writes Into Folders With The Same Names, Which Tell No Match From Another
    $match = Read-BotMatch -LogPath $path -Name ($path -eq $folder ? '' : [System.IO.Path]::GetRelativePath($folder, $path) -replace '([\\/]server[\\/]logs[\\/]game_\d+)?\.bots\.log$', '')
    $writers = @(Find-Player -Match $match -Name $Hero -Optional:($logPaths.Count -gt 1))
    $heroCount += $writers.Count
    $logEnd = Get-LogEnd -Match $match -Time $firstTime

    if ($logEnd) {
        $logEnds.Add($logEnd)
        continue
    }

    Get-LogGap -Match $match | Write-Warning
    Get-Mistakes -Match $match -Players $writers -From $firstTime -To $lastTime
}

if ($heroCount -eq 0) {
    $name = $Hero ? " Named ""$Hero""" : ''
    throw "No Bot$name Wrote Decisions In Any Of The $($logPaths.Count) Matches In ""$LogPath"""
}

$logEnds

# Where No Log Goes On Until Then, Nobody Knows Whether Anything Went Wrong
if ($logEnds.Count -lt $logPaths.Count) {
    Get-MistakeSummary -Mistakes $mistakes
}
