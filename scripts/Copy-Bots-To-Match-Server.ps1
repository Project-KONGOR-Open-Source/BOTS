# Copies The Bots Into A Match Server's "KONGOR/extensions" Folder, Where They Take Precedence Over The Released Ones, Or Takes That Copy Away Again

#Requires -Version 7.0

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $MatchServerPath,
    # Copies The Checks And Their Bots Too, Which Are Not Part Of A Release
    [switch] $IncludeTests,
    [switch] $Remove
)

$ErrorActionPreference = 'Stop'

# On A Match Server, The Checks And Their Bots Share The Folder Of The Bots That Are Released
$sourcePaths = @(Join-Path $PSScriptRoot '..' 'source' 'bots') + ($IncludeTests ? @(Join-Path $PSScriptRoot '..' 'tests') : @())
$targetPath = Join-Path $MatchServerPath 'KONGOR' 'extensions' 'bots'
$markerPath = Join-Path $targetPath '.copied-from-bots'

if (-not (Test-Path -LiteralPath (Join-Path $MatchServerPath 'game') -PathType Container)) {
    throw "No Match Server Was Found In ""$MatchServerPath"": It Has No ""game"" Folder"
}

foreach ($sourcePath in $sourcePaths) {
    if (-not $Remove -and -not (Test-Path -LiteralPath $sourcePath -PathType Container)) {
        throw "The Folder ""$sourcePath"" Was Not Found, So There Is Nothing To Copy"
    }
}

$targetExists = Test-Path -LiteralPath $targetPath

# A Folder Without The Marker Was Put There By Somebody Else, So It Is Neither Replaced Nor Removed
if ($targetExists -and -not (Test-Path -LiteralPath $markerPath -PathType Leaf)) {
    throw "The Folder ""$targetPath"" Was Not Created By This Script, So It Was Left As It Is"
}

if ($Remove -and -not $targetExists) {
    Write-Output "There Is No Copy To Remove At ""$targetPath"""
    return
}

if ($targetExists) {
    try {
        Remove-Item -LiteralPath $targetPath -Recurse -Force
    }

    catch {
        # A File In Use Can Stop The Removal Half-Way, And Without The Marker The Rest Could Not Be Removed Later
        if (Test-Path -LiteralPath $targetPath) {
            New-Item -ItemType File -Path $markerPath -Force | Out-Null
        }

        throw
    }
}

if ($Remove) {
    Write-Output "Removed The Copy At ""$targetPath"""
    return
}

# The Marker Comes First, So That A Copy Which Was Interrupted Can Still Be Replaced Or Removed
New-Item -ItemType Directory -Path $targetPath -Force | Out-Null
New-Item -ItemType File -Path $markerPath | Out-Null

# Without "Force", A Folder That Both Of Them Have, Such As The Definitions, Would Stop The Second Copy
Get-ChildItem -LiteralPath $sourcePaths | Copy-Item -Destination $targetPath -Recurse -Force

Write-Output "Copied The Bots To ""$targetPath"""
