# Reads What The Match Server And The Bots Wrote About A Match Into One Model Of It, With The Clock And The Names By Which Everything That Explains A Match Speaks Of It

#Requires -Version 7.0

# A Module Does Not Take This Over From The Script That Loads It
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'Match-Server.psm1') -Scope Local -Force

$teamNames = @{ 1 = 'Legion'; 2 = 'Hellbourne' }

# What The Values Of A Field Are Called, In The Order In Which The Bots Write Them; A Field That Is Missing Here Has Only One
$valueNames = @{
    'at'           = 'X', 'Y'
    'creep'        = 'Choice', 'Unit'
    'creeps'       = 'Type', 'Health', 'Maximum', 'Worth', 'Loss', 'Landing'
    'disabled'     = 'Type', 'Disable', 'Duration'
    'doubts'       = 'Kind', 'Field', 'Reason'
    'enemies'      = 'Type', 'Distance', 'Health', 'Age'
    'errors'       = 'Delay', 'Damage', 'Worth'
    'goal'         = 'X', 'Y'
    'health'       = 'Current', 'Maximum'
    'here'         = 'Gain', 'Loss', 'Kept', 'BlockingCost'
    'here-damage'  = 'Type', 'Damage'
    'hits'         = 'Type', 'Chance', 'Movement', 'Damage', 'Healing', 'Note'
    'hurt'         = 'Type', 'Damage'
    'item'         = 'Worth', 'Healed'
    'me'           = 'X', 'Y', 'Health', 'Maximum', 'Level'
    'meeting'      = 'X', 'Y'
    'names'        = 'Type', 'Level'
    'plan'         = 'Choice', 'Unit'
    'plans'        = 'Name', 'Worth', 'Duration', 'Risk', 'Error', 'State', 'Cost'
    'refused'      = 'Type', 'Health', 'Maximum', 'Worth', 'Loss', 'Obstacle'
    'state'        = 'State', 'Reason'
    'states'       = 'Name', 'RemainingTime'
    'there'        = 'Gain', 'Loss', 'Kept', 'BlockingCost'
    'there-damage' = 'Type', 'Damage'
    'to'           = 'X', 'Y'
    'units'        = 'X', 'Y', 'Health', 'Target', 'Age'
    'way'          = 'Way', 'Off'
}

# ---------------------------------------------------------------------------
# Times And Names
# ---------------------------------------------------------------------------

# Returns A Time Of The Match As The Clock On A Player's Screen Shows It, In A Match As Well As In Its Replay
function ConvertTo-MatchClock {
    param([long] $Time)

    $seconds = [Math]::Floor($Time / 1000)
    $hours, $minutes = [Math]::Floor($seconds / 3600), ([Math]::Floor($seconds / 60) % 60)

    return $hours -gt 0 ? ('{0}:{1:00}:{2:00}' -f $hours, $minutes, ($seconds % 60)) : ('{0}:{1:00}' -f $minutes, ($seconds % 60))
}

# Returns The Milliseconds Of A Time That Is Written As On The Clock On A Player's Screen
function ConvertFrom-MatchClock {
    param([string] $Clock)

    if ($Clock -notmatch '^(?:(\d+):(?=\d+:\d))?(\d+):([0-5]\d)$') {
        throw "The Time ""$Clock"" Is Not Written As ""Minutes:Seconds"", Such As ""12:05"", Or As ""Hours:Minutes:Seconds"""
    }

    return ([long] $Matches[1] * 3600 + [long] $Matches[2] * 60 + [long] $Matches[3]) * 1000
}

# Returns Seconds With One Decimal Place, Or With Two Where A Few Steps Of The Match Decide
function Format-Seconds {
    param([double] $Milliseconds, [switch] $Exact)

    return ($Milliseconds / 1000).ToString($Exact ? '0.00' : '0.0', [System.Globalization.CultureInfo]::InvariantCulture) + ' seconds'
}

# Returns How Often Something Happened, In Words That A Sentence Can Take
function Format-Count {
    param([int] $Count)

    return $Count -eq 1 ? 'once' : $Count -eq 2 ? 'twice' : "$Count times"
}

# Returns The Parts As An Enumeration
function Join-Words {
    param([string[]] $Words, [string] $Last = 'and')

    switch (@($Words).Count) {
        0       { return '' }
        1       { return $Words[0] }
        2       { return "$($Words[0]) $Last $($Words[1])" }
        default { return "$($Words[0..($Words.Count - 2)] -join ', '), $Last $($Words[-1])" }
    }
}

# Returns The Words Of A Name In The Game's Files, Such As "Runes of the Blight" For "Item_RunesOfTheBlight"
function Split-Name {
    param([string] $Name)

    return ($Name -replace '^[A-Za-z]+_', '' -creplace '_', ' ' -creplace '(?<=[a-z\d])(?=[A-Z])', ' ') -creplace '\b(Of|The|And|To|In)\b', { $_.Value.ToLowerInvariant() }
}

# Returns What A Player Calls A Unit, Given Its Name In The Game's Files, With Its Level Behind A Slash If That Is Not 1
function Get-UnitName {
    param([object] $Match, [string] $Type)

    $name, $level = $Type.TrimStart('+', '-') -split '/'

    if ($Match.HeroNames[$name]) {
        return $Match.HeroNames[$name]
    }

    switch -Regex ($name) {
        '^Creep_(Legion|Hellbourne)(Melee|Ranged|Siege)(.*)$' { return "$($Matches[1]) $($Matches[3] ? "$($Matches[3].ToLowerInvariant()) " : '')$($Matches[2].ToLowerInvariant()) creep" }
        '^Building_(Legion|Hellbourne)Tower'                  { return "$($Matches[1]) $(($level -eq '2') ? 'inner ' : ($level -eq '3' -or $level -eq '4') ? 'base ' : '')tower" }
        '^Building_(Legion|Hellbourne)(.+)$'                  { return "$($Matches[1]) $((Split-Name "Building_$($Matches[2])").ToLowerInvariant())" }
        '^unseen$'                                            { return 'somebody it did not see' }
        default                                               { return Split-Name $name }
    }
}

# Returns The Name Of An Enemy Of A Player, With Its Team If The Own Team Has Such A Hero As Well
function Get-EnemyName {
    param([object] $Match, [object] $Player, [string] $Type)

    $name = Get-UnitName -Match $Match -Type $Type
    $isShared = $Match.Players.Values | Where-Object { $_.Team -eq $Player.Team -and $_.Hero -eq $Type }

    return $isShared ? "$name ($($teamNames[3 - $Player.Team]))" : $name
}

# Returns The Name Of Whoever Hurts The Hero Of A Player, Which All Creeps Of A Kind Share, And All Creatures Of A Hero
function Get-AttackerName {
    param([object] $Match, [object] $Player, [string] $Type)

    if ($Type -match '^(?:Pet|Gadget)_(.+)') {
        # The Game's Files Put The Name Of A Hero In Front Of What It Summons
        $creature = $Matches[1]
        $summoner = $Match.HeroNames.Keys | Where-Object { $creature.StartsWith("$($_ -replace '^Hero_', '')_") } | Select-Object -First 1

        return $summoner ? "the creatures of $(Get-EnemyName -Match $Match -Player $Player -Type $summoner)" : 'summoned creatures'
    }

    return $Type -match '^Hero_' ? (Get-EnemyName -Match $Match -Player $Player -Type $Type) : (Get-UnitPhrase -Match $Match -Type $Type) -replace ' creep$', ' creeps'
}

# Returns The Name Of A Unit With "the" In Front Of It, Unless It Is A Hero
function Get-UnitPhrase {
    param([object] $Match, [string] $Type)

    $name = Get-UnitName -Match $Match -Type $Type

    return $Type -match '^[+-]?(Creep|Building|Neutral)_' ? "the $name" : $name
}

# ---------------------------------------------------------------------------
# Reading
# ---------------------------------------------------------------------------

# Returns What Stands Behind A Name In The Text Of A Decision, Such As "95/550" Behind "health", Or Nothing
function Get-Field {
    param([string] $Text, [string] $Name)

    $field = [regex]::Match($Text, "(?:^| )${Name}:(\S*)")

    return $field.Success ? $field.Groups[1].Value : $null
}

# Returns One Row Of A Field With Its Values By Their Names, As The Log Has Them, So That A Damaged One Is Found Out Only By Whoever Needs It; What The Bot Left Out Is Nothing
function ConvertTo-Row {
    param([string] $Text, [string] $Name)

    # Whoever Adds A Field Has To Say What Its Values Are Called
    if (-not $valueNames.ContainsKey($Name)) {
        throw "The Values Of The Field ""$Name"" Have No Names In ""`$valueNames"""
    }

    $values, $index = ($Text -split '[,/]'), 0
    $row = [ordered] @{}

    foreach ($valueName in $valueNames[$Name]) {
        $row[$valueName] = $values[$index++]
    }

    return $row
}

# Returns The Rows Behind A Name In The Text Of A Decision, Each With Its Values By Their Names
function Get-Rows {
    param([string] $Text, [string] $Name)

    foreach ($row in (Get-Field -Text $Text -Name $Name) -split ';') {
        if ($row) {
            ConvertTo-Row -Text $row -Name $Name
        }
    }
}

# Returns The Only Row Behind A Name In The Text Of A Decision, Or The First Of Them, Or Nothing
function Get-Row {
    param([string] $Text, [string] $Name)

    foreach ($row in (Get-Field -Text $Text -Name $Name) -split ';') {
        if ($row) {
            return ConvertTo-Row -Text $row -Name $Name
        }
    }
}

# Returns The Items In A Decision About Them, Each With Its Name And Its Charges
function Get-Items {
    param([string] $Choice)

    foreach ($item in $Choice -split ';') {
        if ($item -and $item -ne 'nothing') {
            $name, $charges = $item -split ','
            [pscustomobject] @{ Name = $name; Charges = $charges }
        }
    }
}

# Returns A Number That A Bot Has Written, Where The Loss Of The Hero's Life Is Written As A Word
function ConvertTo-Number {
    param([string] $Text)

    return $Text -eq 'death' ? [double]::PositiveInfinity : $Text -eq '-death' ? [double]::NegativeInfinity : [double]::Parse($Text ? $Text : '0', [System.Globalization.CultureInfo]::InvariantCulture)
}

# Returns Who Did How Much Damage, By The Names In The Game's Files, As It Stands Behind A Name In The Text Of A Decision
function Get-Damage {
    param([string] $Text, [string] $Name)

    $damages = @{}

    foreach ($row in Get-Rows -Text $Text -Name $Name) {
        $damages[$row.Type] = ConvertTo-Number $row.Damage
    }

    return $damages
}

# Returns The Paths Of The Two Logs Of A Match, Given Either Of Them
function Find-MatchLog {
    param([string] $LogPath)

    $path = (Resolve-Path -LiteralPath $LogPath).ProviderPath
    $botsLogPath = $path -match '\.bots\.log$' ? $path : $path -replace '\.log$', '.bots.log'
    $matchLogPath = $botsLogPath -replace '\.bots\.log$', '.log'

    if (-not (Test-Path -LiteralPath $botsLogPath -PathType Leaf)) {
        throw "There Is No ""$botsLogPath"" Beside The Log Of The Match, So No Bot Wrote Decisions In This Match. Only Bots With The New Brain Write Them, And Only While ""sv_botDecisionLog"" And ""sv_autosaveGameLog"" Are On"
    }

    if (-not (Test-Path -LiteralPath $matchLogPath -PathType Leaf)) {
        throw "There Is No ""$matchLogPath"" Beside The Log Of The Bots. Both Logs Of A Match Are Needed: One Has What The Bots Decided, And The Other One Who Played, Who Died, And Who Killed Them"
    }

    return [pscustomobject] @{ Bots = $botsLogPath; Match = $matchLogPath }
}

# Returns The Decisions Of A Match, In The Order In Which The Bots Made Them, Of Which A Team Brain Has Those Without A Player
function Read-Decisions {
    param([string] $Text)

    $decisions = [System.Collections.Generic.List[object]]::new()

    foreach ($line in $Text -split '\r?\n') {
        if ($line -notmatch '^(DECISION|DECISION_CUT|DECISIONS_LEFT_OUT) time:(\d+) (player|team):(\d+)(?: hero:"[^"]*")? ?(.*)$') {
            continue
        }

        $kind, $time, $writer, $number, $words = $Matches[1..5]
        $subject, $choice, $null = $words -split ' ', 3
        $duration = Get-Field -Text $words -Name 'held'

        # Whoever Shares Or Stores A Log Can Damage It, And Then A Line Has Something Else Where It Has To Have A Number
        if ($kind -eq 'DECISION' -and $duration -and $duration -notmatch '^\d+$') {
            $kind = 'DECISION_DAMAGED'
        }

        $decision = [pscustomobject] @{
            Time    = [long] $time
            Player  = $writer -eq 'player' ? [int] $number : $null
            Team    = $writer -eq 'team' ? [int] $number : $null
            # What Is Left Of A Line That The Match Server Has Cut Can Mean Something Else Than The Whole
            Subject = $kind -eq 'DECISION' ? $subject : $kind
            Choice  = $choice
            Text    = $words
        }

        # A Bot That Changes Its Mind All The Time Writes Only Once It Has Settled, And Then For How Long Its Choice Has Held; All Of The Time Before The Match Begins Is 0
        if ($kind -eq 'DECISION') {
            $decision.Time = [Math]::Max(0, $decision.Time - [long] $duration)
        }

        $decisions.Add($decision)
    }

    $decisions | Sort-Object Time -Stable
}

# Returns The Players Of A Match, And What Died In It, As The Match Server Wrote It
function Read-MatchEvents {
    param([string] $Text)

    $players = @{}
    $kills = [System.Collections.Generic.List[object]]::new()
    $map, $denier = $null, $null

    switch -Regex ($Text -split '\r?\n') {
        '^INFO_MAP name:"([^"]*)"' {
            $map = $Matches[1]
            continue
        }

        '^PLAYER_TEAM_CHANGE player:(\d+) team:(\d+)' {
            $players[[int] $Matches[1]] = [pscustomobject] @{ Number = [int] $Matches[1]; Team = [int] $Matches[2]; Hero = $null; Label = $null }
            continue
        }

        '^PLAYER_SELECT player:(\d+) hero:"(.*)"' {
            $players[[int] $Matches[1]].Hero = $Matches[2]
            continue
        }

        # The Server Writes A Denied Creep As A Kill Too, Right After The Deny
        '^CREEP_DENY .* player:(\d+) ' {
            $denier = [int] $Matches[1]
            continue
        }

        '^KILL time:(\d+) x:(\S+) y:(\S+) z:\S+ (?:player:(\d+) )?team:(\d+) target:"([^"]*)" attacker:"([^"]*)"(?: owner:(\d+))?' {
            $kills.Add([pscustomobject] @{
                Time     = [long] $Matches[1]
                X        = [double] $Matches[2]
                Y        = [double] $Matches[3]
                Player   = $Matches[4] ? [int] $Matches[4] : $denier
                # The Number Of The Team That The Creeps Of The Jungle Belong To Is Higher Than Any Integer Of The Usual Size
                Team     = [long] $Matches[5]
                Target   = $Matches[6]
                Attacker = $Matches[7]
                Owner    = $Matches[8] ? [int] $Matches[8] : $null
                IsDeny   = $null -ne $denier
            })

            $denier = $null
            continue
        }

        # The Kill That Follows Tells The Same Again, But Not When A Hero Has Ended Its Own Life
        '^HERO_SUICIDE time:(\d+) x:(\S+) y:(\S+) .*?player:(\d+) team:(\d+)' {
            $kills.Add([pscustomobject] @{ Time = [long] $Matches[1]; X = [double] $Matches[2]; Y = [double] $Matches[3]; Player = $null; Team = [int] $Matches[5]; Target = $players[[int] $Matches[4]].Hero; Attacker = ''; Owner = [int] $Matches[4]; IsDeny = $false })
        }
    }

    return [pscustomobject] @{ Map = $map; Players = $players; Kills = $kills }
}

# Reads Everything That Is Known About A Match, Given Either Of Its Two Logs, And A Name By Which A Summary Of Several Matches Tells Them Apart
function Read-BotMatch {
    param([string] $LogPath, [string] $Name)

    $paths = Find-MatchLog -LogPath $LogPath
    # Lua Ends A Comment At A Carriage Return, And Would Run What Stands Behind It In A Scene
    $botsText, $matchText = $paths.Bots, $paths.Match | ForEach-Object { (Read-LogFile -Path $_) -replace '\r(?!\n)', ' ' }
    $decisions = [System.Collections.Generic.List[object]]::new([object[]] @(Read-Decisions -Text $botsText))
    $events = Read-MatchEvents -Text $matchText
    # The Match Server Closes Both Logs When The Match Is Over
    $end = [long] ($botsText, $matchText | ForEach-Object { [long] [regex]::Match($_, '(?m)^\w+ time:(\d+)', 'RightToLeft').Groups[1].Value } | Measure-Object -Maximum).Maximum
    $heroNames = @{}

    foreach ($decision in $decisions) {
        if ($decision.Subject -eq 'heroes') {
            foreach ($hero in [regex]::Matches($decision.Text, '(\w+):"([^"]+)"')) {
                $heroNames[$hero.Groups[1].Value] = $hero.Groups[2].Value
            }
        }
    }

    $match = [pscustomobject] @{ Name = $Name; Map = $events.Map; HeroNames = $heroNames; Players = $events.Players; End = $end; Kills = $events.Kills; Decisions = $decisions; KillsByTime = @{}; PicturesByPlayer = @{}; DecisionsBySubject = @{} }

    foreach ($decision in $decisions) {
        if ($null -ne $decision.Player) {
            ($match.DecisionsBySubject["$($decision.Player) $($decision.Subject)"] ??= [System.Collections.Generic.List[object]]::new()).Add($decision)
        }
    }

    foreach ($kill in $match.Kills) {
        ($match.KillsByTime[[long] [Math]::Floor($kill.Time / 100)] ??= [System.Collections.Generic.List[object]]::new()).Add($kill)
    }

    # Two Players Of A Team Can Have The Same Hero In A Match Of Bots
    foreach ($player in $match.Players.Values) {
        $twins = @($match.Players.Values | Where-Object { $_.Team -eq $player.Team -and $_.Hero -eq $player.Hero })
        $player.Label = "$(Get-UnitName -Match $match -Type $player.Hero) ($($teamNames[$player.Team])$($twins.Count -gt 1 ? ", Player $($player.Number)" : ''))"
    }

    return $match
}

# Returns The Only Row Behind A Name In The Text Of A Picture, Whose Values Are Whole Numbers, Or Nothing
function Get-NumberRow {
    param([string] $Text, [string] $Name)

    $row = Get-Row -Text $Text -Name $Name

    if (-not $row) {
        return
    }

    # Nobody Can Change A Table While Going Through It
    foreach ($valueName in @($row.Keys)) {
        $row[$valueName] = [int] $row[$valueName]
    }

    return $row
}

# Adds The Pictures That A Line Of The Log Holds To Those Of The Same Player, By Their Times
function Add-Pictures {
    param([System.Collections.Generic.SortedDictionary[long, object]] $Pictures, [object] $Line)

    $names = @(Get-Rows -Text $Line.Text -Name 'names')

    foreach ($part in @($Line.Text -split ' / ' | Select-Object -Skip 1)) {
        $time = [long] (Get-Field -Text $part -Name 'at')

        if (-not $Pictures.ContainsKey($time)) {
            $Pictures[$time] = [pscustomobject] @{ Time = $time; Hero = $null; Damages = @{}; Plan = $null; Place = $null; Meeting = $null; States = @(); UnitParts = [System.Collections.Generic.List[object]]::new() }
        }

        $picture = $Pictures[$time]

        if (Get-Field -Text $part -Name 'me') {
            $picture.Hero = Get-NumberRow -Text $part -Name 'me'
            $picture.Damages = Get-Damage -Text $part -Name 'hurt'
            $picture.Plan = Get-Row -Text $part -Name 'plan'
            $picture.States = @(Get-Rows -Text $part -Name 'states')
            $picture.Place = Get-NumberRow -Text $part -Name 'to'
            $picture.Meeting = Get-NumberRow -Text $part -Name 'meeting'
        }

        $picture.UnitParts.Add([pscustomobject] @{ Names = $names; Text = Get-Field -Text $part -Name 'units' })
    }
}

# Returns The Pictures That A Player Has Shown, By Their Times, Each With How The Hero Was, Who Has Hurt It Since The Picture Before, What It Was About To Do, And The Parts That List The Units, With The Names That Each Part Calls By Numbers
function Get-Pictures {
    param([object] $Match, [int] $PlayerNumber)

    if ($Match.PicturesByPlayer.ContainsKey($PlayerNumber)) {
        return $Match.PicturesByPlayer[$PlayerNumber]
    }

    $pictures = [System.Collections.Generic.SortedDictionary[long, object]]::new()

    foreach ($line in $Match.Decisions | Where-Object { $_.Subject -eq 'pictures' -and $_.Player -eq $PlayerNumber }) {
        try {
            Add-Pictures -Pictures $pictures -Line $line
        }

        catch {
            Write-Warning "The Log Of The Bots Has Pictures At $(ConvertTo-MatchClock $line.Time) That This Tool Cannot Read, So They Are Left Out"
        }
    }

    $Match.PicturesByPlayer[$PlayerNumber] = $pictures

    return $pictures
}

# Returns The Units Of A Picture, Each With Its Number, Its Side, Its Name And Level, Where It Is From The Hero, And What Else The Picture Tells
function Get-PictureUnits {
    param([object] $Picture)

    $number = 0

    foreach ($part in $Picture.UnitParts) {
        foreach ($group in $part.Text -split ';' | Where-Object { $_ }) {
            $index, $entries = $group -split '=', 2
            $name = $part.Names[[int] $index - 1]

            foreach ($entry in $entries -split '\|') {
                $unit = ConvertTo-Row -Text $entry -Name 'units'
                $number++

                [pscustomobject] @{
                    Number = $number
                    Side   = $name.Type.StartsWith('+') ? 'own' : $name.Type.StartsWith('-') ? 'enemy' : 'neutral'
                    Name   = $name.Type.TrimStart('+', '-')
                    Level  = $name.Level ? [int] $name.Level : 1
                    X      = [int] $unit.X
                    Y      = [int] $unit.Y
                    Health = $unit.Health
                    Target = $unit.Target
                    Age    = $unit.Age
                }
            }
        }
    }
}

# Returns That The Log Of A Match Ends Before A Time, In A Sentence, Or Nothing If It Goes On Until Then; Whether The Match Went On, The Log Cannot Tell
function Get-LogEnd {
    param([object] $Match, [long] $Time)

    if ($Time -gt $Match.End) {
        $name = $Match.Name ? "the match ""$($Match.Name)""" : 'this match'

        return "The log of $name ends at $(ConvertTo-MatchClock $Match.End), so it tells nothing about $(ConvertTo-MatchClock $Time)."
    }
}

# Returns What Is Missing In What The Bots Wrote About A Match, In A Sentence, Or Nothing If All Of It Is There
function Get-LogGap {
    param([object] $Match)

    $leftOutCount = ($Match.Decisions | Where-Object Subject -EQ 'DECISIONS_LEFT_OUT' | ForEach-Object { (Get-Field -Text $_.Text -Name 'count') -as [int] } | Measure-Object -Sum).Sum
    $cutCount = @($Match.Decisions | Where-Object Subject -EQ 'DECISION_CUT').Count
    $gaps = @($leftOutCount ? "$leftOutCount Lines That Had No Room" : $null; $cutCount ? "The Ends Of $cutCount Lines That Were Too Long" : $null) | Where-Object { $_ }

    $name = $Match.Name ? " Of ""$($Match.Name)""" : ''

    if ($gaps) {
        return "The Log Of The Bots$name Lacks $(Join-Words -Words $gaps), So Something Can Be Missing Here"
    }
}

# Returns The Players Whom A Name Means, Which Can Be The Hero's Name As Players Know It Or As In The Game's Files, The Name With The Team Behind It, As The Tool Writes It, Or The Number Of The Player; Without A Name, All Players Who Wrote Anything
# With "Optional", A Match Without Such A Player Is No Mistake, Since Not Every One Of Several Matches Has Every Hero, Or A Bot That Writes
function Find-Player {
    param([object] $Match, [string] $Name, [switch] $Optional)

    $numbers = @($Match.Decisions.Player | Where-Object { $null -ne $_ } | Sort-Object -Unique)
    $writers = @($Match.Players.Values | Sort-Object Number | Where-Object Number -In $numbers)

    if ($writers.Count -eq 0 -and -not $Optional) {
        throw $numbers ? 'The Log Of This Match Does Not Tell Who Played In It, So Nobody Knows Whose Decisions The Log Of The Bots Has' : 'No Bot Wrote Decisions In This Match'
    }

    if (-not $Name) {
        return $writers
    }

    $players = @($writers | Where-Object { $Name -in $_.Label, $_.Hero, "$($_.Number)", (Get-UnitName -Match $Match -Type $_.Hero), ($_.Hero -replace '^Hero_', '') })

    if (-not $players -and -not $Optional) {
        $labels = Join-Words -Words @($writers | ForEach-Object { "'$($_.Label)'" })
        throw "No Bot Named ""$Name"" Wrote Decisions In This Match, But Only $labels"
    }

    return $players
}

# Returns The Last Decision Of A Bot About A Subject Until A Time
function Find-Decision {
    param([object] $Match, [int] $PlayerNumber, [string] $Subject, [long] $Time)

    if (-not $Match.DecisionsBySubject.ContainsKey("$PlayerNumber $Subject")) {
        return
    }

    $decisions = $Match.DecisionsBySubject["$PlayerNumber $Subject"]

    for ($index = $decisions.Count - 1; $index -ge 0; $index--) {
        if ($decisions[$index].Time -le $Time) {
            return $decisions[$index]
        }
    }
}

# Whoever Loads This Module Also Gets What It Loads Itself
Export-ModuleMember -Function * -Variable teamNames, valueNames
