# What The Tools That Play Matches On Match Servers Without A Client Share: Finding, Starting, And Stopping Them, And Reading Their Logs

#Requires -Version 7.0

# A Module Does Not Take This Over From The Script That Loads It
$ErrorActionPreference = 'Stop'

# Returns The Path Of The Match Server's Program, Or Stops The Tool When The Folder Holds No Match Server
function Find-MatchServer {
    param([string] $MatchServerPath)

    $serverPath = (Resolve-Path -LiteralPath $MatchServerPath).ProviderPath
    $executablePath = Join-Path $serverPath ($IsWindows ? 'hon.exe' : 'hon')

    if (-not (Test-Path -LiteralPath $executablePath -PathType Leaf) -or -not (Test-Path -LiteralPath (Join-Path $serverPath 'game') -PathType Container)) {
        throw "No Match Server Was Found In ""$MatchServerPath"""
    }

    return $executablePath
}

# Returns The First Port From "StartPort" On That Is Free, As The One After It Is, Since Each Match Server Takes Two, One For The Game And One For Voice
function Get-NextPort {
    param([int] $StartPort, [object[]] $Servers)

    # A Match Server That Has Just Been Started Has Not Opened Its Ports Yet
    $takenPorts = @($Servers | ForEach-Object { $_.Port; $_.Port + 1 }) + [System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveUdpListeners().Port

    for ($port = $StartPort; $port -in $takenPorts -or $port + 1 -in $takenPorts; $port += 2) { }

    if ($port -ge [System.Net.IPEndPoint]::MaxPort) {
        throw "There Are Not Enough Free Ports From $StartPort On, Where ""-StartPort"" Has The Match Servers Begin"
    }

    return $port
}

# Starts A Match Server That Plays One Match By Itself, With Its Own Folder For Everything It Writes, And Puts Its Process And The Folder Of Its Logs Into "Server"
# "LimitSeconds" Is How Long The Match May Take; Some Time After That, The Server Ends By Itself, Because Nothing Else Ends It When The Tool Is Gone
function Start-MatchServer {
    param([object] $Server, [string] $ExecutablePath, [string] $UserPath, [string] $Settings, [long] $LimitSeconds, [string[]] $Commands)

    # The Folder May Hold Files Already That The Tool Has Put There For The Match
    $configurationFolder = New-Item -ItemType Directory -Path (Join-Path $UserPath 'server') -Force
    $Server.LogsPath = Join-Path $configurationFolder 'logs'
    $timeScale = 20

    # "Sleep" Counts The Clock's Time Multiplied By The Time Scale, However Fast The Match Really Runs, And The Tool Has To Be The First To End A Server
    $lifetime = ($LimitSeconds + 300) * 1000 * $timeScale

    Set-Content -LiteralPath (Join-Path $configurationFolder 'end.cfg') -Value @(
        # A Higher Number Is More Than "Sleep" Can Take
        "Sleep $([Math]::Min($lifetime, [int]::MaxValue))"
        'Quit'
    )

    # The Server Otherwise Writes Its Logs To The Disk Only When Its Buffers Are Full
    Set-Content -LiteralPath (Join-Path $configurationFolder 'bot_matches.cfg') -Value @(
        "set host_timeScale $timeScale"
        'set svr_maxFramesPerHostFrame 5'
        'set host_sleepMS 0'
        'set svr_showLongServerFrames false'
        "set sv_botAutoMatchSettings ""$Settings"""
        # A Match Server That Is Too Old To Know Line-Ups Would Play These Bots Instead
        'set sv_botAutoMatchBots ""'
        $Commands
        'set sv_botAutoMatchDelay 2000'
        # This Script Goes On At Once, While The Other One Sleeps
        'exec ~/end.cfg'
        '@flush'
        "Sleep $(1000 * $timeScale)"
        'FlushServerLogs'
        'Goto flush'
    )

    # A Voice Port That Is Not Set Would Be The First Free One Of The Range That Other Match Servers Use
    $voicePort = $Server.Port + 1
    $startCommands = "set svr_port $($Server.Port); set svr_voicePortStart $voicePort; set svr_voicePortEnd $voicePort; set svr_requireAuthentication false; set upd_checkForUpdates false"

    # "Start-Process" Can Be Interrupted After The Server Has Started And Before It Is Known Here, Which Would Leave The Server Running
    $Server.Process = [System.Diagnostics.Process]::Start([System.Diagnostics.ProcessStartInfo] @{
        FileName               = $ExecutablePath
        Arguments              = "-dedicated -noconfig -noconsole -config ""$UserPath"" -masterserver 127.0.0.1:9 -execute ""$startCommands"" -autoexec ""exec ~/bot_matches.cfg"""
        WorkingDirectory       = Split-Path $ExecutablePath
        WindowStyle            = 'Hidden'
        UseShellExecute        = $IsWindows
        RedirectStandardOutput = -not $IsWindows
    })

    try {
        $Server.Process.PriorityClass = 'BelowNormal'
    }

    catch {
        # A Server That Has Exited Already Has No Priority To Set, And The Tool Notices By Itself That It Is Gone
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

# Reads The Whole Lines Of A Log That A Match Server May Still Be Writing, As UTF-16 On Windows And UTF-8 On Linux
function Read-LogFile {
    param([string] $Path)

    $stream = [System.IO.FileStream]::new($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare] 'ReadWrite, Delete')

    try {
        $text = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::UTF8, $true).ReadToEnd()
    }

    finally {
        $stream.Dispose()
    }

    return $text.Substring(0, $text.LastIndexOf("`n") + 1)
}

# Reads The First Of The Logs In A Folder Whose Names Match, As Far As It Is Written, Or Returns Nothing When There Is None Yet
function Read-ServerLog {
    param([string] $LogsPath, [string] $Filter)

    # A Server Goes On To Its Next Match After The First, With Another Game Log; What The Bots Wrote Is In A File Of Its Own Beside It
    $file = Get-ChildItem -LiteralPath $LogsPath -File -Filter $Filter -ErrorAction Ignore | Where-Object Name -NotLike '*.bots.log' | Sort-Object Name | Select-Object -First 1

    return $file ? (Read-LogFile -Path $file.FullName) : ''
}

# Returns Each Mistake Of A Script That A Match Server's Console Log Holds, In The Order In Which They Happened
function Get-ScriptError {
    param([string] $Console)

    # The New Brain's Own Mistakes Count With Or Without A File And A Line, But The Match Server Logs Errors Without Them That Have Nothing To Do With Scripts
    foreach ($match in [regex]::Matches($Console, '(?:\] Brain Error: (?<problem>.*?)|Error: (?:\[[\d:]+\] )?(?<problem>.*\.lua:\d+: .*?)|File "(?<missing>/bots/.*?)" not found.*?)\r?\n')) {
        $match.Groups['missing'].Success ? "The Script ""$($match.Groups['missing'].Value)"" Is Missing" : $match.Groups['problem'].Value
    }
}
