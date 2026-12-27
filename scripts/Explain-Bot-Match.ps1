# Tells In Plain Sentences What Bots Decided In A Match And Why, With What Died In It In Between, From The Two Logs That A Match Server Writes

#Requires -Version 7.0

[CmdletBinding(DefaultParameterSetName = 'Story')]
param(
    # The Log Of A Match, Or What The Bots Wrote Beside It; With "Summary" Also A Folder With Any Number Of Them
    [Parameter(Mandatory)] [string] $LogPath,
    # As Players Know The Hero, With Or Without Its Team, Such As "Glacius (Legion)"; Without A Name, All Bots Are Explained
    [string] $Hero,
    # Times Are Written As On The Clock Of The Match, Which Its Replay Shows As Well, Such As "12:05"
    [Parameter(ParameterSetName = 'Story')] [Parameter(ParameterSetName = 'Summary')] [string] $From,
    [Parameter(ParameterSetName = 'Story')] [Parameter(ParameterSetName = 'Summary')] [string] $To,
    # Counts What Went Wrong Instead, The Commonest First
    [Parameter(ParameterSetName = 'Summary')] [switch] $Summary
)

$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'Bot-Decisions.psm1') -Scope Local -Force

$firstTime = $From ? (ConvertFrom-MatchClock $From) : 0
# The Clock Shows A Second Until The Next One Begins
$lastTime = $To ? (ConvertFrom-MatchClock $To) + 999 : [long]::MaxValue

if (-not $Summary) {
    $match = Read-BotMatch -LogPath $LogPath
    Get-MatchStory -Match $match -Players (Find-Player -Match $match -Name $Hero) -From $firstTime -To $lastTime

    if ($match.LeftOutCount -gt 0) {
        Write-Warning "The Bots Wrote $($match.LeftOutCount) More Lines Than Fit Into The Log, Which Are Missing Here"
    }

    return
}

$folder = (Resolve-Path -LiteralPath $LogPath).ProviderPath
$logPaths = @($folder)

if (Test-Path -LiteralPath $folder -PathType Container) {
    $logPaths = @(Get-ChildItem -LiteralPath $folder -File -Recurse -Filter '*.bots.log' | Sort-Object FullName | ForEach-Object FullName)
}

if ($logPaths.Count -eq 0) {
    throw "There Is No Log Of Bots In ""$LogPath"""
}

$mistakes = foreach ($path in $logPaths) {
    # Every Match Server Writes Into Folders With The Same Names, Which Tell No Match From Another
    $match = Read-BotMatch -LogPath $path -Name ([System.IO.Path]::GetRelativePath($folder, $path) -replace '([\\/]server[\\/]logs[\\/]game_\d+)?\.bots\.log$', '')
    $writers = @(Find-Player -Match $match -Name $Hero -Optional:($logPaths.Count -gt 1))

    Get-Mistakes -Match $match -Players $writers -From $firstTime -To $lastTime
}

Get-MistakeSummary -Mistakes $mistakes
