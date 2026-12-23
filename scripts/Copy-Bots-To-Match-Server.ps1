# Copies The Bots Into A Match Server's "game/bots" Folder, Where They Take Precedence Over The Released Ones, Or Takes That Copy Away Again

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $MatchServerPath,
    [switch] $Remove
)

$ErrorActionPreference = 'Stop'

$sourcePath = Join-Path $PSScriptRoot '..' 'source' 'bots'
$gamePath = Join-Path $MatchServerPath 'game'
$targetPath = Join-Path $gamePath 'bots'
$markerPath = Join-Path $targetPath '.copied-from-bots'

if (-not (Test-Path -LiteralPath $gamePath -PathType Container)) {
    throw "No Match Server Was Found In ""$MatchServerPath"": It Has No ""game"" Folder"
}

$targetExists = Test-Path -LiteralPath $targetPath

# A Folder Without The Marker Was Put There By Somebody Else, So It Is Neither Replaced Nor Removed
if ($targetExists -and -not (Test-Path -LiteralPath $markerPath -PathType Leaf)) {
    throw "The Folder ""$targetPath"" Was Not Created By This Script, So It Was Left As It Is"
}

if ($Remove -and -not $targetExists) {
    Write-Output "There Is No Copy To Remove From ""$gamePath"""
    return
}

if ($targetExists) {
    Remove-Item -LiteralPath $targetPath -Recurse -Force
}

if ($Remove) {
    Write-Output "Removed The Copy From ""$gamePath"""
    return
}

# The Marker Comes First, So That A Copy Which Was Interrupted Can Still Be Replaced Or Removed
New-Item -ItemType Directory -Path $targetPath | Out-Null
New-Item -ItemType File -Path $markerPath | Out-Null

Copy-Item -Path (Join-Path $sourcePath '*') -Destination $targetPath -Recurse

Write-Output "Copied The Bots To ""$targetPath"""
