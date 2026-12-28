# What The Tools Share That Explain Why Bots Did Something: Reading What The Bots And The Match Server Wrote About A Match, And Putting It Into Sentences

#Requires -Version 7.0

# A Module Does Not Take This Over From The Script That Loads It
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'Match-Server.psm1') -Scope Local -Force

# Only These Seconds Before A Death Or A Lost Creep Count As What Led To It
$lastSeconds = 10

# A Hero That Decides To Go Home No Longer Than This Before The Deadly Blow Had No Chance To Get Away, In Milliseconds
$latestRetreat = 1000

# The Summary Counts In How Many Deaths The Hero Was Stunned Or Immobilised For At Least Half A Second Of Its Last Three, In Milliseconds
$leastHeldTime, $lastMoments = 500, 3000

# Why A Hero Stays Or Goes Home, And What A Place Brings, Is Out Of Date After This Time, In Which A New Wave Of Creeps Comes, In Milliseconds
$reasonLifetime = 30000

$teamNames = @{ 1 = 'Legion'; 2 = 'Hellbourne' }

# Why A Bot Has Lost A Creep, In A Sentence About One Creep And As A Part Of One About Many; The Sentence Takes When The Hit Of The Bot Would Have Landed, The Same Behind "and" Or "although", How Far It Still Had To Walk, And How Long Its Level Delays It
$lossReasons = @{
    level       = @{ Sentence = 'Its own hit {0}, and its level delays this one by {3}.'; Cause = 'because the level of the bot makes it swing late' }
    flying      = @{ Sentence = 'Its own shot was in the air already, and {0}.'; Cause = 'while the bot''s own shot was in the air' }
    begun       = @{ Sentence = 'Its own swing had begun, and its hit {0}.'; Cause = 'during the bot''s own swing' }
    prepare     = @{ Sentence = 'It meant to wound the creep first, and the hit that was to take it {0}.'; Cause = 'while the bot still had to wound the creep' }
    walking     = @{ Sentence = 'It still had to come {2} units closer, {1}.'; Cause = 'while the bot still had to walk to the creep' }
    waiting     = @{ Sentence = 'It had not begun its swing yet, {1}.'; Cause = 'before the bot began its swing' }
    unplanned   = @{ Sentence = 'It had not begun a swing at it, and this log does not tell whether it still meant to.'; Cause = 'before the bot began a swing at the creep, and the log does not tell whether it still meant to' }

    # What The Brain Had Found Against The Creep When The Bot Gave It Up
    home        = @{ Sentence = 'It wanted to go home, and left the creeps alone.'; Cause = 'after the bot had decided to go home' }
    late        = @{ Sentence = 'It had given this one up, because it expected the creep to be dead before its own hit could land.'; Cause = 'after the bot had seen that its own hit would come too late' }
    strong      = @{ Sentence = 'It had given this one up, because it no longer expected the creep to get weak enough soon.'; Cause = 'after the bot had seen that the creep would not get weak enough soon' }
    danger      = @{ Sentence = 'It had given this one up, because the creep would have cost more than it brings.'; Cause = 'after the bot had found that the creep cost more than it brought' }
    unsure      = @{ Sentence = 'It had given this one up, because a hit would have taken the creep too seldom to be worth what it costs.'; Cause = 'after the bot had found its own hit too unlikely to take the creep' }
    other       = @{ Sentence = 'It had given this one up, to hit another creep instead.'; Cause = 'after the bot had given the creep up for another one' }
    stunned     = @{ Sentence = 'It had given this one up, because it was stunned.'; Cause = 'after the bot had been stunned' }
    disarmed    = @{ Sentence = 'It had given this one up, because it was disarmed.'; Cause = 'after the bot had been disarmed' }
    immobilised = @{ Sentence = 'It had given this one up, because it was immobilised, and could not walk up to the creep.'; Cause = 'after the bot had been immobilised' }
    unable      = @{ Sentence = 'It had given this one up, because it could not attack.'; Cause = 'after the bot had become unable to attack' }
    away        = @{ Sentence = 'It had given this one up, because the creep was too far away, or out of its sight.'; Cause = 'after the creep had got out of the reach or the sight of the bot' }
    unknown     = @{ Sentence = 'It had given this one up, because it could not tell how the health of the creep would go on.'; Cause = 'after the bot could no longer tell how the health of the creep would go on' }
    untold      = @{ Sentence = 'It had given this one up, but this log does not tell why.'; Cause = 'after the bot had given the creep up, for a reason that the log does not tell' }
}

# Why A Hero That Had Decided To Go Home Did Not Get Away, As A Part Of A Sentence About Many Deaths
$retreatReasons = @{
    held   = 'after the bot had decided to go home, but could not move for most or all of the time left'
    late   = 'after the bot had decided too late to go home'
    caught = 'after the bot had decided to go home, but before it got there'
}

# What A Bot Meant To Do When It Lost A Creep
$intentions = @{
    take    = 'taking this creep next'
    prepare = 'wounding this creep first'
    later   = 'hitting another creep before this one'
    other   = 'hitting another creep'
    none    = 'taking no creep'
    home    = 'going home'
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

# Returns The Rows Behind A Name In The Text Of A Decision, Each As The List Of Its Values
function Get-Rows {
    param([string] $Text, [string] $Name)

    foreach ($row in (Get-Field -Text $Text -Name $Name) -split ';') {
        if ($row) {
            , @($row -split ',')
        }
    }
}

# Returns A Number That A Bot Has Written, Where The Loss Of The Hero's Life Is Written As A Word
function ConvertTo-Number {
    param([string] $Text)

    return $Text -eq 'death' ? [double]::PositiveInfinity : $Text -eq '-death' ? [double]::NegativeInfinity : [double]::Parse($Text ? $Text : '0', [System.Globalization.CultureInfo]::InvariantCulture)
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
                Team     = [int] $Matches[5]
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

# ---------------------------------------------------------------------------
# Sentences
# ---------------------------------------------------------------------------

# Returns What Something Is Worth, With "nothing" For Zero, And The Hero's Life For What Costs More Than Anything
function Format-Worth {
    param([double] $Worth)

    return [double]::IsInfinity($Worth) ? 'its life' : [Math]::Round($Worth) -eq 0 ? 'nothing' : "$([Math]::Round($Worth)) gold"
}

# Returns Who Does How Much Damage To The Hero Of A Player, The Most First; With "Taken" As What The Hero Has Taken From Whom
function Format-Damage {
    param([object] $Match, [object] $Player, [object] $Damages, [switch] $Taken)

    $byName = @{}
    $Damages.GetEnumerator() | ForEach-Object { $byName[(Get-AttackerName -Match $Match -Player $Player -Type $_.Name)] += $_.Value }

    $link = $Taken ? 'damage from' : 'by'

    return Join-Words -Words @($byName.GetEnumerator() | Sort-Object @{ Expression = 'Value'; Descending = $true }, Name | ForEach-Object {
        "$([Math]::Round($_.Value)) $link $($_.Name)"
        # Only The First Of Them Has To Say What Is Counted
        $link = $link -replace 'damage ', ''
    })
}

# Returns Who Did How Much Damage, By The Names In The Game's Files, As It Stands Behind A Name In The Text Of A Decision
function Get-Damage {
    param([string] $Text, [string] $Name)

    $damages = @{}

    foreach ($row in Get-Rows -Text $Text -Name $Name) {
        $damages[$row[0]] = ConvertTo-Number $row[1]
    }

    return $damages
}

# Returns The Health Of The Hero And The Enemies That It Knew Of, As The Bot Wrote It Behind Its Reasons
function Get-Knowledge {
    param([object] $Match, [object] $Player, [string] $Text)

    $health, $maximum = (Get-Field -Text $Text -Name 'health') -split '/'

    if (-not $maximum) {
        return ''
    }

    $enemies = foreach ($row in Get-Rows -Text $Text -Name 'enemies') {
        "$(Get-EnemyName -Match $Match -Player $Player -Type $row[0]) with $($row[2]) health $($row[3] ? "seen $(Format-Seconds $row[3]) ago, " : '')$($row[1]) units away"
    }

    return " [It has $health of $maximum health$($enemies ? ", and knows of $(Join-Words -Words $enemies)" : '')]"
}

# Returns How The Level Of A Bot Makes It Err At Something, Or Nothing
function Get-ErrorPhrase {
    param([string] $Text)

    $delay, $damage, $worth = (Get-Field -Text $Text -Name 'errors') -split ','

    if (-not $worth) {
        return ''
    }

    # The Log Has By How Much The Damage Is Higher Than The Bot Thinks, And The Reader Wants To Know By How Much The Bot Is Wrong
    $misjudged = [int] [Math]::Round(100 - 10000 / (100 + [int] $damage))

    $parts = @(
        # Less Than This Would Be Told As No Time At All
        [int] $delay -ge 5 ? "swing $(Format-Seconds $delay -Exact) late" : $null
        $misjudged -ne 0 ? "judge its damage $([Math]::Abs($misjudged))% too $($misjudged -gt 0 ? 'low' : 'high')" : $null
        [int] $worth -ne 0 ? "judge the worth of the creep $([Math]::Abs([int] $worth))% too $([int] $worth -gt 0 ? 'high' : 'low')" : $null
    ) | Where-Object { $_ }

    return $parts ? "Its level makes it $(Join-Words -Words $parts)." : ''
}

# Returns Whether A Unit Belongs To The Team Of A Player, By Its Name In The Game's Files
function Test-OwnUnit {
    param([object] $Player, [string] $Type)

    return $Type -match "_$($teamNames[$Player.Team])"
}

# Returns The Kind Of A Choice, Without The Creep Or The Item That It Is About
function Get-ChoiceKind {
    param([string] $Choice)

    return ($Choice -split '#')[0]
}

# Returns A Creep As A Decision Names It, With What It Brings And What It Can Cost
function Get-CreepPhrase {
    param([object] $Match, [object[]] $Creep)

    $loss = ConvertTo-Number $Creep[4]
    $cost = [double]::IsInfinity($loss) ? 'its life' : "health that is worth up to $(Format-Worth $loss)"

    return "the $(Get-UnitName -Match $Match -Type $Creep[0]) with $($Creep[1]) health (worth $(Format-Worth (ConvertTo-Number $Creep[3]))$($loss -gt 0 ? ", at the cost of $cost" : ''))"
}

# Returns Why A Bot Takes No Creep
function Get-RefusalSentence {
    param([object] $Match, [object] $Decision)

    switch (Get-Field -Text $Decision.Text -Name 'refused') {
        $null  { return 'takes no creep, but this log does not tell why.' }
        'none' { return 'takes no creep, because it sees none that gets weak enough soon.' }
    }

    $reasons = @(foreach ($creep in Get-Rows -Text $Decision.Text -Name 'refused') {
        $phrase = Get-CreepPhrase -Match $Match -Creep $creep

        switch ($creep[5]) {
            'flying' { "its shot at $phrase is in the air already" }
            'danger' { "$phrase costs more than it brings" }
            'late'   { "$phrase will be dead before its own hit can land" }
            'strong' { "$phrase does not get weak enough to be taken soon" }
            'unsure' { "its hit would take $phrase too seldom to be worth what it costs" }
        }
    })

    return "takes no creep, because $(Join-Words -Words $reasons)."
}

# Returns Why A Bot Cannot Attack Any Creep
function Get-InabilitySentence {
    param([object] $Decision)

    switch (Get-Field -Text $Decision.Text -Name 'by') {
        'stunned'     { return 'cannot attack any creep, because it is stunned.' }
        'disarmed'    { return 'cannot attack any creep, because it is disarmed.' }
        'immobilised' { return 'cannot attack any creep that gets weak enough soon, because it is immobilised, and has none of them in its reach.' }
        default       { return 'cannot attack any creep, but this log does not tell what keeps it from that.' }
    }
}

# Returns What A Decision About The Creeps Says
# The Bot Weighs Whole Orders Of Hits, So The Creeps That Come Later Are Part Of What It Has Chosen, And Not What It Has Passed Over
function Get-CreepSentence {
    param([object] $Match, [object] $Player, [object] $Decision)

    switch ($Decision.Choice) {
        'none'   { return Get-RefusalSentence -Match $Match -Decision $Decision }
        'unable' { return Get-InabilitySentence -Decision $Decision }
        'home'   { return 'leaves the creeps alone, because it wants to go home.' }
    }

    $creeps = @(Get-Rows -Text $Decision.Text -Name 'creeps')

    if ($creeps.Count -eq 0) {
        return 'has another creep in mind.'
    }

    $landing = [Math]::Max(0, [int] $creeps[0][5])
    $creep = "$(Get-CreepPhrase -Match $Match -Creep $creeps[0]) in $(Format-Seconds $landing)"
    $rival = Get-Field -Text $Decision.Text -Name 'rival'
    # The Bot Looks Ahead In Steps, So It Cannot Tell Such Times Apart
    $order = [Math]::Abs([int] $rival - $landing) -le 100 ? 'at about the same time' : [int] $rival -lt $landing ? 'first' : 'only later'

    if ((Get-ChoiceKind $Decision.Choice) -eq 'prepare') {
        "wants to hit $creep, to take it with a later hit.$($rival ? " An enemy hero could take it in $(Format-Seconds $rival)." : '')"
    }

    else {
        "$((Test-OwnUnit -Player $Player -Type $creeps[0][0]) ? 'wants to deny' : 'wants the last hit on') $creep.$($rival ? " An enemy hero could take it $order, in $(Format-Seconds $rival)." : '')"
    }

    $later = @($creeps | Select-Object -Skip 1 | Where-Object { $_[5] -and $_[5] -ne 'flying' } | ForEach-Object { "$(Get-CreepPhrase -Match $Match -Creep $_) in $(Format-Seconds $_[5])" })
    $leftOut = @($creeps | Where-Object { -not $_[5] } | ForEach-Object { Get-CreepPhrase -Match $Match -Creep $_ })
    $creeps | Where-Object { $_[5] -eq 'flying' } | ForEach-Object { "Its shot at $(Get-CreepPhrase -Match $Match -Creep $_) is in the air already." }

    if ($later) {
        "After that, it wants $(Join-Words -Words $later): in this order, it expects to earn the most in all."
    }

    if ($leftOut) {
        "It leaves out $(Join-Words -Words $leftOut)."
    }

    Get-ErrorPhrase $Decision.Text
}

# Returns What A Place Brings, And What It Can Cost, And Because Of Whom, As Parts Of A Sentence, Of Which The First Is What It Brings
function Get-PlacePhrases {
    param([object] $Match, [object] $Player, [string] $Text, [string] $Name)

    $gain, $loss, $kept, $blockingCost = (Get-Field -Text $Text -Name $Name) -split ','
    $gain = ConvertTo-Number $gain
    $damages = Get-Damage -Text $Text -Name "$Name-damage"
    $damage = $damages.Count -gt 0 ? " (damage: up to $(Format-Damage -Match $Match -Player $Player -Damages $damages))" : ''

    return @(
        $gain -gt 0 ? "brings $(Format-Worth $gain)" : 'brings nothing'
        # It Is Too Far From The Creeps
        $gain -lt 0 ? "costs time that is worth $(Format-Worth (-$gain))" : $null
        $blockingCost ? "costs $(Format-Worth (ConvertTo-Number $blockingCost)) because it is in the way of its own creeps" : $null
        $loss -eq 'tower' ? 'is at a tower that it does not see, or behind one' : $loss -eq 'death' ? "can cost its life$damage" : $loss -ne '0' ? "can cost health that is worth $(Format-Worth (ConvertTo-Number $loss))$damage" : $null
    ) | Where-Object { $_ }
}

# Returns What A Decision About The Place Of The Hero Says
function Get-PlaceSentence {
    param([object] $Match, [object] $Player, [object] $Decision)

    $parts = @((Get-Field -Text $Decision.Text -Name 'here') ? (Get-PlacePhrases -Match $Match -Player $Player -Text $Decision.Text -Name 'here') : $null)
    $here = Join-Words -Words $parts
    $there = (Get-Field -Text $Decision.Text -Name 'there') ? (Join-Words -Words @(Get-PlacePhrases -Match $Match -Player $Player -Text $Decision.Text -Name 'there')) : $null

    $isKept = ((Get-Field -Text $Decision.Text -Name 'here') -split ',')[2] -eq 'kept'

    switch ($Decision.Choice) {
        'back'    { return "stays away from a place that $there. The place $($isKept ? 'where it is, or is going already,' : 'that it takes instead') $here." }
        'best'    {
            $brought = $parts[0] -ne 'brings nothing' ? "which $here"
                : $parts.Count -eq 1 ? 'where it expects to earn nothing'
                : "where it expects to earn nothing, and which $(Join-Words -Words $parts[1..($parts.Count - 1)])"

            return "$($isKept ? 'stays at the place that it has chosen' : 'moves to another place'), $brought."
        }

        'nowhere' { return "finds no place within its reach where it would survive$($there ? ": the one that is worth most $there" : '')." }
        default   { return "chooses the place ""$($Decision.Choice)""." }
    }
}

# Returns What A Decision About The Health Of The Hero Says
function Get-HealthSentence {
    param([object] $Decision)

    $worth = Get-Field -Text $Decision.Text -Name 'worth'
    $worth = $worth ? (ConvertTo-Number $worth) : $null
    $expected = Get-Field -Text $Decision.Text -Name 'expected'
    $itemWorth, $healed = (Get-Field -Text $Decision.Text -Name 'item') -split ','

    # The Bot Goes By The Health That It Has Once Everything Has Landed That Is In The Air, And Once Its Items Have Worked
    $pending = Get-Field -Text $Decision.Text -Name 'pending'
    $current, $maximum = (Get-Field -Text $Decision.Text -Name 'health') -split '/'
    $coming = $expected -and $current ? [int] $current - ([int] $expected - [int] $pending) : 0
    # An Item Can Have More To Give Than The Hero Can Take
    $isFull = $expected -and $maximum -and [int] $expected -ge [int] $maximum
    $notes = @(
        $coming -gt 1 ? "$coming damage by shots in the air is taken off" : $null
        $pending ? "$($isFull ? 'up to ' : '')$pending of it is still to come from what it has used" : $null
    ) | Where-Object { $_ }
    $health = "$($isFull ? 'all of its' : $expected) health$($notes ? " ($(Join-Words -Words $notes))" : '')"

    switch -Regex ($Decision.Choice) {
        '^healthy$' { return 'has nearly all of its health, and thinks neither of an item nor of the way home.' }
        '^stay$'    { return "does not go home$($null -ne $worth ? ", because the trip would cost it $(Format-Worth ([Math]::Max(0, -$worth))) more than the health that it would get there is worth. It expects to have $health" : '')." }
        '^home$'    { return "wants to go home, because that is worth $(Format-Worth $worth) more than to stay with $health." }
        '^flee$'    { return 'wants to run home, because it expects to die at every place that it has looked at.' }
        '^use#(.*)' { return "wants to use its $(Split-Name $Matches[1]), which gives back $healed health and is worth $(Format-Worth (ConvertTo-Number $itemWorth)): it expects to have $health." }
        default     { return "decides ""$($Decision.Choice)"" about its health." }
    }
}

# Returns What A Decision About The Way Home Says, Of Which The Bot Weighs Only The First Part, Where Whoever Is Near Can Still Reach The Hero
function Get-WaySentence {
    param([object] $Decision)

    $way = $Decision.Choice -eq 'around' ? 'wants to go home around the danger' : 'wants to go straight home'

    switch (Get-Field -Text $Decision.Text -Name 'cost') {
        'unknown' { return "$way, because it is chased, and every other way leads back." }
        'death'   { return "$way, and expects to die on the first part of the way." }
        '0'       { return "$way, and expects to lose nothing on the first part of the way." }
        default   { return "$way, which can cost it up to $(Format-Worth (ConvertTo-Number $_)) on the first part of the way." }
    }
}

# Returns What A Bot Says About Its Level
function Get-LevelSentence {
    param([object] $Decision)

    $late, $damage, $distance, $judgement = 'late', 'damage', 'distance', 'judgement' | ForEach-Object { [double] (Get-Field -Text $Decision.Text -Name $_) }

    if ($late + $damage + $distance + $judgement -eq 0) {
        return "plays at level $($Decision.Choice), without errors made on purpose."
    }

    return "plays at level $($Decision.Choice), which makes it up to $(Format-Seconds $late) late, and wrong by up to $damage% about damage, $distance units about distances, and $judgement% about what something is worth."
}

# Returns A Choice Of Any Subject In A Few Words, As What The Bot Does
function Get-ChoicePhrase {
    param([string] $Subject, [string] $Choice)

    switch ("$Subject $(Get-ChoiceKind $Choice)") {
        'creep take'     { return 'taking a creep' }
        'creep prepare'  { return 'wounding a creep first' }
        'creep none'     { return 'taking none' }
        'creep unable'   { return 'being unable to attack' }
        'place back'     { return 'staying away from danger' }
        'place best'     { return 'taking the best place' }
        'place nowhere'  { return 'finding no place that is worth its danger' }
        'health healthy' { return 'staying' }
        'health stay'    { return 'staying' }
        'health home'    { return 'going home' }
        'health flee'    { return 'running home' }
        'health use'     { return "using its $(Split-Name ($Choice -split '#')[1])" }
        default          { return """$Choice""" }
    }
}

# Returns How Often A Bot Has Changed Its Mind Just Before It Came To A Decision, Or Nothing If All Of That Was Told
function Get-ChangePhrase {
    param([object] $Decision)

    $count = Get-Field -Text $Decision.Text -Name 'changes'

    return $count ? " Before that, it had changed its mind $(Format-Count $count) within $(Format-Seconds (Get-Field -Text $Decision.Text -Name 'within'))." : ''
}

# Returns Who Has Taken A Creep, As The Match Server Wrote It, Or Nothing If It Wrote No Such Death; A Bot Learns Of A Death Only A Moment Later
function Find-Kill {
    param([object] $Match, [object] $Decision)

    $type = Get-Field -Text $Decision.Text -Name 'of'
    # A Damaged Place Fits No Death
    $x, $y = (Get-Field -Text $Decision.Text -Name 'at') -split ',' | ForEach-Object { ($_ -as [double]) ?? [double]::NaN }

    $slot = [long] [Math]::Floor($Decision.Time / 100)

    $candidates = foreach ($candidate in $slot..($slot - 4) | ForEach-Object { $Match.KillsByTime[[long] $_] }) {
        $distance = [Math]::Abs($candidate.X - $x) + [Math]::Abs($candidate.Y - $y)

        if ($candidate -and $candidate.Target -eq $type -and $candidate.Time -le $Decision.Time -and $distance -lt 150) {
            [pscustomobject] @{ Kill = $candidate; Distance = $distance }
        }
    }

    # Creeps Of The Same Kind Can Die Side By Side In The Same Moment
    return ($candidates | Sort-Object Distance -Stable | Select-Object -First 1).Kill
}

# Returns The Death Of The Hero Of A Bot That Has Written About It, As The Match Server Wrote It, Or Nothing If It Wrote None
function Find-Death {
    param([object] $Match, [object] $Decision)

    return $Match.Kills | Where-Object { $_.Owner -eq $Decision.Player -and $_.Target -match '^Hero_' -and $_.Time -le $Decision.Time -and $_.Time -gt $Decision.Time - 500 } | Select-Object -Last 1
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

# Returns What Hindered A Hero, From When To When, And Whether It Kept The Hero From Walking
function Get-Hindrance {
    param([object] $Decision)

    $names = $Decision.Choice -split ','

    return [pscustomobject] @{
        Names           = $names
        Start           = $Decision.Time
        End             = $Decision.Time + [long] (Get-Field -Text $Decision.Text -Name 'held')
        PreventsWalking = 'stunned' -in $names -or 'immobilised' -in $names
    }
}

# Returns All That Hindered A Hero For Some Of The Time Between Two Times
function Find-Hindrance {
    param([object] $Match, [int] $PlayerNumber, [long] $From, [long] $To)

    return $Match.DecisionsBySubject["$PlayerNumber hindered"] | Where-Object { $_ } | ForEach-Object { Get-Hindrance -Decision $_ } | Where-Object { $_.Start -lt $To -and $_.End -gt $From }
}

# Returns For How Long A Hero Was Stunned Or Immobilised Between Two Times
function Get-HeldTime {
    param([object] $Match, [int] $PlayerNumber, [long] $From, [long] $To)

    return [long] (Find-Hindrance -Match $Match -PlayerNumber $PlayerNumber -From $From -To $To | Where-Object PreventsWalking | ForEach-Object { [Math]::Min($_.End, $To) - [Math]::Max($_.Start, $From) } | Measure-Object -Sum).Sum
}

# Returns When A Hero That Died Had Decided To Go Home, As That Decision, For How Much Of The Time Until Its Death It Could Move, And What Kept It From Getting Away, Or Nothing If It Had Not Decided So
function Get-Retreat {
    param([object] $Match, [int] $PlayerNumber, [long] $DeathTime)

    $start = $null
    $decision = Find-Decision -Match $Match -PlayerNumber $PlayerNumber -Subject 'health' -Time $DeathTime

    # A Hero That Runs Home Because Every Place Is Deadly Goes On Home Afterwards, Which Is The Same Way
    while ($decision -and $decision.Choice -in 'home', 'flee') {
        $start = $decision
        # Of What Was Only Counted, Nobody Knows How Long Each Choice Held
        $decision = (Get-Field -Text $start.Text -Name 'changes') ? $null : (Find-Decision -Match $Match -PlayerNumber $PlayerNumber -Subject 'health' -Time ($start.Time - 1))
    }

    if (-not $start) {
        return
    }

    $way = $Match.Decisions | Where-Object { $_.Player -eq $PlayerNumber -and $_.Subject -eq 'way' -and $_.Time -ge $start.Time -and $_.Time -le $DeathTime } | Select-Object -First 1
    $duration = $DeathTime - $start.Time
    $isDeadly = $way -and (Get-Field -Text $way.Text -Name 'cost') -eq 'death'

    # A Hero That Decides At The Very Moment Of Its Death Has No Time Left, But Can Have Been Unable To Move Before
    $isHeld = (Get-HeldTime -Match $Match -PlayerNumber $PlayerNumber -From ($duration -gt 0 ? $start.Time : $DeathTime - 1) -To $DeathTime) -gt 0
    $freeTime = $duration - (Get-HeldTime -Match $Match -PlayerNumber $PlayerNumber -From $start.Time -To $DeathTime)

    # The First Of These That Holds Is What Somebody Would Have To Change
    $reason = $isHeld -and ($duration -eq 0 -or $freeTime * 2 -lt $duration) ? 'held'
        : $isDeadly -or $duration -le $latestRetreat ? 'late'
        : 'caught'

    return [pscustomobject] @{ Start = $start; Duration = $duration; IsDeadly = $isDeadly; IsHeld = $isHeld; FreeTime = $freeTime; Reason = $reason }
}

# Returns What Has Kept A Hero From Acting As It Likes, And For How Long, Or Nothing If It Has Died Of The Same Blow
function Get-HindranceSentence {
    param([object] $Match, [object] $Player, [object] $Decision)

    $hindrance = Get-Hindrance -Decision $Decision
    # A Bot Sees Its Own Death Only A Moment Later
    $death = $Match.Kills | Where-Object { $_.Owner -eq $Player.Number -and $_.Target -match '^Hero_' -and $_.Time -ge $hindrance.Start -and $_.Time -le $hindrance.End } | Select-Object -First 1

    if ($death.Time -eq $hindrance.Start) {
        return
    }

    return "is $(Join-Words -Words $hindrance.Names) for $(Format-Seconds (($death ? $death.Time : $hindrance.End) - $hindrance.Start) -Exact)$($death ? ', until it dies' : '')."
}

# Returns What Hindered A Hero In The Last Seconds Before Its Death, As A Sentence, Or Nothing If Nothing Did
function Get-LastHindrancePhrase {
    param([object] $Match, [int] $PlayerNumber, [long] $DeathTime)

    $hindrances = @(Find-Hindrance -Match $Match -PlayerNumber $PlayerNumber -From ($DeathTime - $lastSeconds * 1000) -To $DeathTime)

    if ($hindrances.Count -eq 0) {
        return ''
    }

    $periods = [System.Collections.Generic.List[object]]::new()

    foreach ($hindrance in $hindrances) {
        # The Log Tells Each Change, And The Reader Wants To Know From When To When The Hero Was Not Free
        if ($periods.Count -gt 0 -and $periods[-1].End -eq $hindrance.Start) {
            $periods[-1].End = $hindrance.End
            $periods[-1].Names = @('stunned', 'silenced', 'disarmed', 'immobilised' | Where-Object { $_ -in $periods[-1].Names -or $_ -in $hindrance.Names })
            $periods[-1].Conjunction = 'or'
        }

        else {
            $periods.Add([pscustomobject] @{ Names = $hindrance.Names; Conjunction = 'and'; Start = $hindrance.Start; End = $hindrance.End })
        }
    }

    $phrases = foreach ($period in $periods) {
        $start = Format-Seconds ($DeathTime - $period.Start) -Exact
        "$(Join-Words -Words $period.Names -Last $period.Conjunction) $($period.End -ge $DeathTime ? "for the last $start" : "from $($start -replace ' seconds$', '') to $(Format-Seconds ($DeathTime - $period.End) -Exact) before its death")"
    }

    return " It was $(Join-Words -Words $phrases)."
}

# Returns When Something Went Wrong, Which A Bot Sees Only A Moment Later
function Get-MistakeTime {
    param([object] $Match, [object] $Decision)

    $kill = switch -Regex ($Decision.Choice) {
        '^creep#' { Find-Kill -Match $Match -Decision $Decision }
        '^death$' { Find-Death -Match $Match -Decision $Decision }
    }

    return $kill ? $kill.Time : $Decision.Time
}

# Returns What Happened To A Creep That A Bot Has Lost: Who Took It, What The Bot Meant To Do, And How Far It Was With Its Own Hit, Or Nothing If The Match Server Says That The Bot Took It Itself
function Get-Loss {
    param([object] $Match, [object] $Player, [object] $Decision)

    $text = $Decision.Text
    $kill = Find-Kill -Match $Match -Decision $Decision
    $hit = Get-Field -Text $text -Name 'hit'
    # Once Its Shot Is In The Air, A Bot Plans For The Next Creep
    $plan = $hit -eq 'flying' ? 'take' : (Get-Field -Text $text -Name 'plan')
    # The Bot Counts From The Moment At Which It Writes, And The Reader From The Death Of The Creep
    $late = [int] (Get-Field -Text $text -Name 'late') + ($kill ? $Decision.Time - $kill.Time : 0)
    $delay = [int] ((Get-Field -Text $text -Name 'errors') -split ',')[0]
    $missing = Get-Field -Text $text -Name 'missing'

    if ($kill -and $kill.Player -eq $Player.Number) {
        return
    }

    # Whoever Has A Hit On The Way Has Not Given The Creep Up, Whatever It Plans Next
    $isGivenUp = $hit -eq 'none' -and $plan -in 'home', 'other', 'none'
    $obstacle = (Get-Field -Text $text -Name 'dropped') ?? ($plan -eq 'home' ? 'home' : 'untold')

    $taker = -not $kill ? 'unknown' : $null -ne $kill.Player ? ($Match.Players[$kill.Player].Team -eq $Player.Team ? 'teammate' : $kill.IsDeny ? 'denier' : 'enemy') : $kill.Attacker -match '^Building_' ? 'tower' : 'creeps'

    # The First Of These That Holds Is What Somebody Would Have To Change
    $reason = $isGivenUp ? ($lossReasons.ContainsKey($obstacle) ? $obstacle : 'untold')
        : $hit -eq 'none' -and -not $plan ? 'unplanned'
        : $delay -gt 0 -and $late -gt 0 -and $late -le $delay ? 'level'
        : $hit -in 'flying', 'begun' ? $hit
        : $plan -eq 'prepare' ? $plan
        : $missing ? 'walking'
        : 'waiting'

    return [pscustomobject] @{ Kill = $kill; Taker = $taker; Plan = $plan; Reason = $reason; IsGivenUp = $isGivenUp; Late = $late; Delay = $delay; Missing = $missing; Hits = [int] (Get-Field -Text $text -Name 'hits') }
}

# Returns What Is Wrong When A Bot Has Lost A Creep, In A Sentence
function Get-LossSentence {
    param([object] $Match, [object] $Player, [object] $Decision)

    $loss = Get-Loss -Match $Match -Player $Player -Decision $Decision

    if (-not $loss) {
        return
    }

    $type = Get-Field -Text $Decision.Text -Name 'of'
    $creep = "the $(Get-UnitName -Match $Match -Type $type)"
    $taker = $null -ne $loss.Kill.Player ? $Match.Players[$loss.Kill.Player].Label : $loss.Kill ? (Get-UnitPhrase -Match $Match -Type $loss.Kill.Attacker) : $null
    $landing = $loss.Late -gt 0 ? "would have landed $(Format-Seconds $loss.Late -Exact) later" : $loss.Late -lt 0 ? "had been due $(Format-Seconds (-$loss.Late) -Exact) earlier" : 'was due at that moment'
    $hit = "$($loss.Late -gt 0 ? 'and' : 'although') its own hit $landing"
    $reason = $lossReasons[$loss.Reason].Sentence -f $landing, $hit, $loss.Missing, (Format-Seconds $loss.Delay -Exact)
    $order = $loss.Plan -eq 'later' ? " It meant to hit another creep before this one." : ''
    $hits = $loss.Hits -gt 0 ? " It had hit the creep $(Format-Count $loss.Hits) before." : ''

    return "loses $creep, which was worth $(Format-Worth (ConvertTo-Number (Get-Field -Text $Decision.Text -Name 'worth'))) to it$($taker ? ", to $taker$($loss.Taker -eq 'denier' ? ', who denies it' : '')" : ''). $reason$order$hits"
}

# Returns What A Bot Wrote When Something Went Otherwise Than Planned, As A Sentence, Or Nothing If It Went Well After All
function Get-MistakeSentence {
    param([object] $Match, [object] $Player, [object] $Decision)

    switch (Get-ChoiceKind $Decision.Choice) {
        'creep' {
            return Get-LossSentence -Match $Match -Player $Player -Decision $Decision
        }

        'death' {
            $damages = Get-LastDamage -Match $Match -Decision $Decision
            $deathTime = Get-MistakeTime -Match $Match -Decision $Decision
            $retreat = Get-Retreat -Match $Match -PlayerNumber $Player.Number -DeathTime $deathTime
            $damage = $damages.Count -gt 0 ? "has died. In its last $lastSeconds seconds, it took $(Format-Damage -Match $Match -Player $Player -Damages $damages -Taken)." : 'has died, and did not notice who hurt it.'

            # What Kept The Hero From Acting Is Often Half Of The Reason Why It Did Not Get Away
            $hindrance = Get-LastHindrancePhrase -Match $Match -PlayerNumber $Player.Number -DeathTime $deathTime

            if (-not $retreat) {
                return $damage + $hindrance
            }

            $since = $retreat.Duration -gt 0 ? "$(Format-Seconds $retreat.Duration -Exact) before its death" : 'at the moment of its death'
            $freeTime = "$(Format-Seconds $retreat.FreeTime -Exact) of that time"
            $outcome = $retreat.Reason -eq 'held' ? ($retreat.FreeTime -gt 0 ? ", but could move for only $freeTime" : ', but could not move any more')
                : "$($retreat.Reason -eq 'late' ? ', which was too late' : '')$($retreat.IsHeld ? ", and could move for $freeTime" : '')"

            # The Log Tells What The Hero Decided, And Not Whether It Got Anywhere
            return "$damage It decided to go home $since$($retreat.IsDeadly ? ', when it already expected to die on the way' : '')$outcome.$hindrance"
        }

        default {
            return "tells that something went wrong: $($Decision.Text -replace '^mistake ', '')"
        }
    }
}

# Adds The Pictures That A Line Of The Log Holds To Those Of The Same Player, By Their Times
function Add-Pictures {
    param([System.Collections.Generic.SortedDictionary[long, object]] $Pictures, [object] $Line)

    $names = @((Get-Field -Text $Line.Text -Name 'names') -split ';')

    foreach ($part in @($Line.Text -split ' / ' | Select-Object -Skip 1)) {
        $time = [long] (Get-Field -Text $part -Name 'at')

        if (-not $Pictures.ContainsKey($time)) {
            $Pictures[$time] = [pscustomobject] @{ Time = $time; Hero = @(); Damages = @{}; Plan = $null; Place = $null; Meeting = $null; States = @(); UnitParts = [System.Collections.Generic.List[object]]::new() }
        }

        $picture = $Pictures[$time]

        if (Get-Field -Text $part -Name 'me') {
            $picture.Hero = @((Get-Field -Text $part -Name 'me') -split ',' | ForEach-Object { [int] $_ })
            $picture.Damages = Get-Damage -Text $part -Name 'hurt'
            $picture.Plan = @((Get-Field -Text $part -Name 'plan') -split ',' | Where-Object { $_ })
            $picture.States = @(Get-Rows -Text $part -Name 'states')
            $picture.Place = @((Get-Field -Text $part -Name 'to') -split ',' | Where-Object { $_ } | ForEach-Object { [int] $_ })
            $picture.Meeting = @((Get-Field -Text $part -Name 'meeting') -split ',' | Where-Object { $_ } | ForEach-Object { [int] $_ })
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

# Returns Who Has Taken How Much Health From A Hero In The Last Seconds Before A Mistake, By The Names In The Game's Files
function Get-LastDamage {
    param([object] $Match, [object] $Decision)

    $damages = Get-Damage -Text $Decision.Text -Name 'hurt'

    foreach ($picture in (Get-Pictures -Match $Match -PlayerNumber $Decision.Player).Values) {
        if ($picture.Time -gt $Decision.Time - $lastSeconds * 1000 -and $picture.Time -le $Decision.Time) {
            foreach ($name in $picture.Damages.Keys) {
                $damages[$name] += $picture.Damages[$name]
            }
        }
    }

    return $damages
}

# Returns A Decision As A Sentence That Begins With What The Hero Does, Or Nothing If It Says Nothing To A Reader
function Get-DecisionSentence {
    param([object] $Match, [object] $Player, [object] $Decision)

    switch ($Decision.Subject) {
        'DECISION_CUT'       { return "writes a line that was too long for the log, and was cut: $($Decision.Text)" }
        'DECISION_DAMAGED'   { return "writes a line that this tool cannot read: $($Decision.Text)" }
        'DECISIONS_LEFT_OUT' { return "has written $(Get-Field -Text $Decision.Text -Name 'count') lines before this moment that had no room in the log, and are missing here." }
    }

    # A Team Brain Can Use The Same Words For Something Else
    if (-not $Player) {
        return "writes: $($Decision.Text)"
    }

    try {
        $sentence = switch ($Decision.Subject) {
            'heroes'   { return }
            'pictures' { return }
            'creep'    { (Get-CreepSentence -Match $Match -Player $Player -Decision $Decision | Where-Object { $_ }) -join ' ' }
            'place'    { Get-PlaceSentence -Match $Match -Player $Player -Decision $Decision }
            'health'   { Get-HealthSentence -Decision $Decision }
            'way'      { Get-WaySentence -Decision $Decision }
            'hindered' { Get-HindranceSentence -Match $Match -Player $Player -Decision $Decision }
            'lane'     { "goes to the $($Decision.Choice) lane." }
            'level'    { Get-LevelSentence -Decision $Decision }
            'items'    { "carries $($Decision.Choice -eq 'nothing' ? 'nothing' : (Join-Words -Words @($Decision.Choice -split ';' | ForEach-Object { $name, $charges = $_ -split ','; "$(Split-Name $name)$($charges ? " ($charges)" : '')" })))." }
            'mistake'  { Get-MistakeSentence -Match $Match -Player $Player -Decision $Decision }
            # Other Bots Write What They Like
            default    { return "writes: $($Decision.Text)" }
        }

        if ($sentence) {
            # A Dead Hero Has No Health, And Sees Nobody
            return $sentence + (Get-ChangePhrase -Decision $Decision) + ($Decision.Subject -eq 'mistake' -and $Decision.Choice -eq 'death' ? '' : (Get-Knowledge -Match $Match -Player $Player -Text $Decision.Text))
        }
    }

    # One Damaged Line Must Not Keep The Reader From All Others
    catch {
        return "writes a line that this tool cannot read: $($Decision.Text)"
    }
}

# Returns What Died In A Match As A Sentence, If It Was A Hero Or A Building, Or If One Of The Given Players Took It, And Nothing Otherwise
function Get-KillSentence {
    param([object] $Match, [object] $Kill, [int[]] $PlayerNumbers)

    $target = Get-UnitPhrase -Match $Match -Type $Kill.Target
    $attacker = $null -ne $Kill.Player ? $Match.Players[$Kill.Player].Label : $Kill.Attacker ? (Get-UnitPhrase -Match $Match -Type $Kill.Attacker) : 'nobody'

    if ($Kill.Target -match '^Hero_' -and $null -ne $Kill.Owner) {
        return "$($Match.Players[$Kill.Owner].Label) IS KILLED by $attacker."
    }

    if ($Kill.Target -match '^Building_') {
        return "T$($target.Substring(1)) falls to $attacker."
    }

    if ($null -ne $Kill.Player -and $Kill.Player -in $PlayerNumbers) {
        return $Kill.IsDeny ? "$attacker denies $target." : $Kill.Target -match '^Creep_' ? "$attacker gets the last hit on $target." : "$attacker kills $target."
    }
}

# Returns The Decisions And The Death From Before A Time That Still Tell What A Hero Does Then: What It Decided Last, What Hinders It, And How It Died, As Long As It Has Decided Nothing Since
function Find-LastingEvent {
    param([object] $Match, [object] $Player, [long] $Time)

    $death = $Match.Kills | Where-Object { $_.Owner -eq $Player.Number -and $_.Target -match '^Hero_' -and $_.Time -lt $Time } | Select-Object -Last 1
    $deathTime = $death ? $death.Time : -1
    $decisions = @{}

    foreach ($subject in 'creep', 'place', 'health', 'way') {
        $decision = Find-Decision -Match $Match -PlayerNumber $Player.Number -Subject $subject -Time ($Time - 1)

        if ($decision -and $decision.Time -gt $deathTime) {
            $decisions[$subject] = $decision
        }
    }

    if ($death -and $decisions.Count -eq 0) {
        $death
        $Match.DecisionsBySubject["$($Player.Number) mistake"] | Where-Object { $_.Choice -eq 'death' -and (Get-MistakeTime -Match $Match -Decision $_) -eq $deathTime }
    }

    # A Way Is Only Taken Until The Hero No Longer Wants To Go Home
    if ($decisions.health.Choice -notin 'home', 'flee') {
        $decisions.Remove('way')
    }

    # That A Hero Has Nearly All Of Its Health Gives No Reason For Anything
    foreach ($subject in 'health', 'place') {
        if ($decisions[$subject].Choice -eq 'healthy' -or $decisions[$subject].Time -lt $Time - $reasonLifetime) {
            $decisions.Remove($subject)
        }
    }

    $decisions.Values
    $Match.DecisionsBySubject["$($Player.Number) hindered"] | Where-Object { $_ -and $_.Time -lt $Time -and (Get-Hindrance -Decision $_).End -gt $Time }
}

# Returns The Lines That Tell What Bots Decided, And What Died, In The Order In Which It Happened, With What Began Before And Still Lasts At The Beginning; With "WithTeams" Also What The Team Brains Wrote
function Get-MatchStory {
    param([object] $Match, [object[]] $Players, [long] $From, [long] $To, [switch] $WithTeams)

    $logEnd = Get-LogEnd -Match $Match -Time $From

    if ($logEnd) {
        return $logEnd
    }

    $byNumber = @{}
    $Players | ForEach-Object { $byNumber[$_.Number] = $_ }

    $lasting = [System.Collections.Generic.HashSet[object]]::new([object[]] @($Players | ForEach-Object { Find-LastingEvent -Match $Match -Player $_ -Time $From }))

    # In Each Step Of The Match, The Bots Decide Before Anybody Dies, And See Only After It Who Has Died
    $decided, $died, $noticed = 0, 1, 2

    $lines = @(
        foreach ($decision in $Match.Decisions) {
            $time = $decision.Subject -eq 'mistake' ? (Get-MistakeTime -Match $Match -Decision $decision) : $decision.Time
            $player = $null -ne $decision.Player ? $byNumber[$decision.Player] : $null
            $writer = $player ? $player.Label : $null -ne $decision.Team -and $WithTeams ? "The team brain of the $($teamNames[$decision.Team])" : $null

            if ($writer -and ($time -ge $From -or $lasting.Contains($decision)) -and $time -le $To) {
                $sentence = Get-DecisionSentence -Match $Match -Player $player -Decision $decision

                [pscustomobject] @{ Time = $time; Order = $decision.Subject -eq 'mistake' ? $noticed : $decided; Text = $sentence ? "$writer $sentence" : $null }
            }
        }

        foreach ($kill in $Match.Kills) {
            if (($kill.Time -ge $From -or $lasting.Contains($kill)) -and $kill.Time -le $To) {
                [pscustomobject] @{ Time = $kill.Time; Order = $died; Text = Get-KillSentence -Match $Match -Kill $kill -PlayerNumbers $byNumber.Keys }
            }
        }
    )

    $lines | Where-Object Text | Sort-Object Time, Order -Stable | ForEach-Object { "$(ConvertTo-MatchClock $_.Time)  $($_.Text)" }
}

# ---------------------------------------------------------------------------
# What Went Wrong, And How Often
# ---------------------------------------------------------------------------

# Returns What Kind Of Attacker A Unit Is, By Its Name In The Game's Files
function Get-AttackerKind {
    param([string] $Type)

    switch -Regex ($Type) {
        '^Hero_'         { return 'heroes' }
        '^Building_'     { return 'a tower' }
        '^Creep_'        { return 'lane creeps' }
        '^Neutral_'      { return 'neutral creeps' }
        '^(Pet|Gadget)_' { return 'summoned creatures' }
        '^unseen$'       { return 'somebody the bot did not see' }
        default          { return 'something else' }
    }
}

# Returns Who Did Most Of The Damage Of The Last Seconds, In Which A Kind Of Attacker Counts That Did At Least A Quarter Of It
function Get-KillerPhrase {
    param([object] $Damages)

    $byKind = @{}
    $Damages.GetEnumerator() | ForEach-Object { $byKind[(Get-AttackerKind $_.Name)] += $_.Value }
    $total = ($byKind.Values | Measure-Object -Sum).Sum

    return $total -gt 0 ? (Join-Words -Words @($byKind.Keys | Where-Object { $byKind[$_] * 4 -ge $total } | Sort-Object)) : 'something the bot did not notice'
}

# Returns A Mistake As A Row, With Its Kind, What Caused It, Who Killed The Hero Or Took The Creep, What The Bot Had Decided Before, When It Was, And Whose It Was, Or Nothing If It Went Well After All, Or At Another Time
function Get-Mistake {
    param([object] $Match, [object] $Player, [object] $Decision, [long] $From, [long] $To)

    $time = Get-MistakeTime -Match $Match -Decision $Decision

    if ($time -lt $From -or $time -gt $To) {
        return
    }

    $kind = Get-ChoiceKind $Decision.Choice
    $loss = $kind -eq 'creep' ? (Get-Loss -Match $Match -Player $Player -Decision $Decision) : $null

    # The Bot Took The Creep Itself After All
    if ($kind -eq 'creep' -and -not $loss) {
        return
    }

    $row = [pscustomobject] @{ Kind = $kind; Cause = $null; By = $null; WasHeld = $false; Before = $null; Late = $null; Time = $time; Player = $Player; Match = $Match; Decision = $Decision }

    switch ($kind) {
        'creep' {
            $row.Kind = $loss.Taker -eq 'teammate' ? 'teammate' : 'creep'
            $row.Cause = $lossReasons[$loss.Reason].Cause
            $row.By = @{ enemy = 'an enemy hero'; denier = 'an enemy hero with a deny'; teammate = 'a teammate'; tower = 'a tower'; creeps = 'other creeps'; unknown = 'somebody that the log does not tell' }[$loss.Taker]
            # A Hit That Was Given Up, Or May Have Been, Would Not Have Come At All
            $row.Late = $loss.IsGivenUp -or $loss.Reason -eq 'unplanned' ? $null : [Math]::Max(0, $loss.Late)
            $row.Before = $intentions["$($loss.Plan)"] ?? 'something that the log does not tell'
        }

        'death' {
            $retreat = Get-Retreat -Match $Match -PlayerNumber $Player.Number -DeathTime $time
            $creepChoice, $placeChoice = 'creep', 'place' | ForEach-Object { "$((Find-Decision -Match $Match -PlayerNumber $Player.Number -Subject $_ -Time $time).Choice)" }

            $row.Cause = $retreat ? $retreatReasons[$retreat.Reason]
                : $creepChoice -match '#' ? 'while the bot went for a creep'
                : $creepChoice -eq 'unable' ? 'while the bot could not attack'
                : $placeChoice -in 'back', 'nowhere' ? 'while the bot kept away from danger'
                : 'while the bot waited for creeps'

            $row.By = Get-KillerPhrase -Damages (Get-LastDamage -Match $Match -Decision $Decision)
            $row.WasHeld = (Get-HeldTime -Match $Match -PlayerNumber $Player.Number -From ($time - $lastMoments) -To $time) -ge $leastHeldTime

            if ($retreat) {
                $health, $maximum = (Get-Field -Text $retreat.Start.Text -Name 'health') -split '/'
                $share = $maximum ? [int] $health / [int] $maximum : 1
                $row.Before = "$(Get-ChoicePhrase -Subject 'health' -Choice $retreat.Start.Choice) with $($share -lt 0.25 ? 'less than a quarter' : $share -lt 0.5 ? 'a quarter to a half' : 'more than half') of their health left"
            }

            else {
                $row.Before = 'not to go home'
            }
        }

        default {
            $row.Cause = $kind
            $row.Before = 'something that this tool does not know'
        }
    }

    return $row
}

# Returns A Row For Each Mistake Of The Given Players
function Get-Mistakes {
    param([object] $Match, [object[]] $Players, [long] $From = 0, [long] $To = [long]::MaxValue)

    $byNumber = @{}
    $Players | ForEach-Object { $byNumber[$_.Number] = $_ }

    foreach ($decision in $Match.Decisions | Where-Object { $_.Subject -eq 'mistake' -and $byNumber.ContainsKey($_.Player) }) {
        $player = $byNumber[$decision.Player]

        try {
            Get-Mistake -Match $Match -Player $player -Decision $decision -From $From -To $To
        }

        catch {
            $name = $Match.Name ? " Of ""$($Match.Name)""" : ''
            Write-Warning "$($player.Label) Wrote A Line At $(ConvertTo-MatchClock $decision.Time)$name That This Tool Cannot Read, So It Is Not Counted: ""$($decision.Text)"""
        }
    }
}

# Returns How Often Each Phrase Occurs, The Commonest First
function Join-Counts {
    param([string[]] $Phrases)

    return ($Phrases | Group-Object | Sort-Object @{ Expression = 'Count'; Descending = $true }, Name | ForEach-Object { "$($_.Name) ($(Format-Count $_.Count))" }) -join ', '
}

# Returns The Lines That Tell What Went Wrong, The Commonest Cause First, Each With How Often It Happened, Who Did It, What The Bots Had Decided Before, And When It Was
function Get-MistakeSummary {
    param([object[]] $Mistakes, [int] $CauseLimit = [int]::MaxValue, [int] $TimeLimit = 12, [switch] $Short)

    $matchCount = @($Mistakes.Match.Name | Select-Object -Unique).Count
    $headings = [ordered] @{ death = 'Deaths'; creep = 'Creeps That The Bots Had Planned For And Did Not Get'; other = 'Other Mistakes' }

    foreach ($kind in $headings.Keys) {
        $rows = @($Mistakes | Where-Object { $_ -and ($headings.Contains($_.Kind) ? $_.Kind -eq $kind : $kind -eq 'other' -and $_.Kind -ne 'teammate') })

        if ($rows.Count -eq 0) {
            if ($kind -in 'death', 'creep') {
                "$($headings[$kind]): None"
            }

            continue
        }

        "$($headings[$kind]): $($rows.Count)"
        $causes = @($rows | Group-Object Cause | Sort-Object @{ Expression = 'Count'; Descending = $true }, Name)

        foreach ($cause in $causes | Select-Object -First $CauseLimit) {
            $lates = @($cause.Group.Late | Where-Object { $null -ne $_ } | Sort-Object)
            $middle = $lates.Count -gt 0 ? $lates[$lates.Count -shr 1] : 0
            "    $($cause.Count): $($cause.Name)$($middle -gt 0 ? " (half of the bots' own hits would have landed at least $(Format-Seconds $middle -Exact) after the creep died)" : '')"

            if ($Short) {
                continue
            }

            if ($kind -ne 'other') {
                "        $($kind -eq 'death' ? 'Killed' : 'Taken') By: $(Join-Counts $cause.Group.By)"
            }

            if ($kind -eq 'death') {
                "        Stunned Or Immobilised For At Least Half A Second Of Their Last Three Seconds: $(@($cause.Group | Where-Object WasHeld).Count) of $($cause.Count)"
            }

            "        What They Had Decided Before: $(Join-Counts $cause.Group.Before)"

            $times = $cause.Group | Select-Object -First $TimeLimit | Group-Object { "$($matchCount -gt 1 ? "$($_.Match.Name), " : '')$($_.Player.Label)" } | ForEach-Object { "$($_.Name) At $(($_.Group | ForEach-Object { ConvertTo-MatchClock $_.Time }) -join ', ')" }
            "        When: $($times -join '; ')$($cause.Count -gt $TimeLimit ? "; And $($cause.Count - $TimeLimit) More" : '')"
        }

        if ($causes.Count -gt $CauseLimit) {
            "    $(($causes | Select-Object -Skip $CauseLimit | Measure-Object Count -Sum).Sum): for other reasons"
        }
    }

    $teammateCount = @($Mistakes | Where-Object { $_ -and $_.Kind -eq 'teammate' }).Count

    if ($teammateCount -gt 0) {
        "Creeps That A Teammate Took Instead: $teammateCount"
    }
}

# ---------------------------------------------------------------------------
# Scenes
# ---------------------------------------------------------------------------

# Returns The Units Of A Picture, Each With Its Number, Its Side, Its Name And Level, Where It Is From The Hero, And What Else The Picture Tells
function Get-PictureUnits {
    param([object] $Picture)

    $number = 0

    foreach ($part in $Picture.UnitParts) {
        foreach ($group in $part.Text -split ';' | Where-Object { $_ }) {
            $index, $entries = $group -split '=', 2
            $name, $level = $part.Names[[int] $index - 1] -split '/'

            foreach ($entry in $entries -split '\|') {
                $x, $y, $health, $target, $age = $entry -split ','
                $number++

                [pscustomobject] @{
                    Number = $number
                    Side   = $name.StartsWith('+') ? 'own' : $name.StartsWith('-') ? 'enemy' : 'neutral'
                    Name   = $name.TrimStart('+', '-')
                    Level  = $level ? [int] $level : 1
                    X      = [int] $x
                    Y      = [int] $y
                    Health = $health
                    Target = $target
                    Age    = $age
                }
            }
        }
    }
}

# Returns The Times Of The Pictures Of A Player As Spans Without A Gap
function Get-PictureSpans {
    param([object] $Match, [object] $Player)

    $first, $last = $null, $null

    foreach ($time in @((Get-Pictures -Match $Match -PlayerNumber $Player.Number).Keys) + [long]::MaxValue) {
        if ($null -ne $first -and $time - $last -ge 2000) {
            "$(ConvertTo-MatchClock $first) to $(ConvertTo-MatchClock $last)"
            $first = $null
        }

        $first ??= $time
        $last = $time
    }
}

# Returns The Picture Of A Player At A Time, Or Of The Last Second Before It That Has One
function Find-Picture {
    param([object] $Match, [object] $Player, [long] $Time)

    $found = (Get-Pictures -Match $Match -PlayerNumber $Player.Number).Values | Where-Object { $_.Hero -and $_.Time -le $Time + 999 -and $_.Time -gt $Time - $lastSeconds * 1000 } | Select-Object -Last 1

    if (-not $found) {
        $spans = @(Get-PictureSpans -Match $Match -Player $Player)
        throw "$($Player.Label) Has No Picture Of $(ConvertTo-MatchClock $Time). A Bot Shows Pictures Of The Seconds Before It Dies, And Now And Then Before It Loses A Creep$($spans ? "; Those Of This Bot Are From $(Join-Words -Words $spans)" : '')"
    }

    return $found
}

# Returns Whether A Bot Was Changing Its Mind About A Subject All The Time At A Moment, Of Which The Log Has Only How Often It Did So
function Test-Swaying {
    param([object] $Match, [object] $Player, [string] $Subject, [long] $Time)

    $next = $Match.DecisionsBySubject["$($Player.Number) $Subject"] | Where-Object Time -GT $Time | Select-Object -First 1
    $duration = $next ? (Get-Field -Text $next.Text -Name 'within') : $null

    return $duration -and $next.Time - [long] $duration -le $Time
}

# Returns What A Bot Does With A Creep Of A Scene, Which Has A Number There
function Get-SceneCreepPhrase {
    param([object] $Match, [string] $Choice, [string] $Type, [string] $Number)

    $creep = "the $(Get-UnitName -Match $Match -Type $Type) with the number $Number"

    switch ($Choice) {
        'take'    { return "taking $creep" }
        'prepare' { return "wounding $creep, to take it with a later hit" }
        default   { return 'taking no creep' }
    }
}

# Returns A Word From A Log If It Can Stand In A Script Without Doing Anything There, Since A Scene Is Run By Whoever Plays It, And Its Log Can Come From Anybody
function Get-ScriptWord {
    param([string] $Word)

    if ($Word -cnotmatch '^[A-Za-z0-9_]*\z') {
        throw "The Log Has ""$Word"" Where A Scene Needs A Name Or A Number, So No Scene Is Written"
    }

    return $Word
}

# Returns A Picture As A Script That Holds Everything Which "tests/bots/scene.lua" Needs To Put It On The Map, With What The Bot Decided Then As Comments At Its Beginning
function Get-Scene {
    param([object] $Match, [object] $Player, [long] $Time)

    $picture = Find-Picture -Match $Match -Player $Player -Time $Time
    $units = @(Get-PictureUnits -Picture $picture)
    $x, $y, $health, $maximum, $level = $picture.Hero
    $decisions = @{}

    foreach ($subject in 'creep', 'place', 'health', 'way', 'level', 'lane', 'items') {
        $decisions[$subject] = Find-Decision -Match $Match -PlayerNumber $Player.Number -Subject $subject -Time $picture.Time
    }

    $plan, $target = $picture.Plan ? $picture.Plan : 'none', $null
    $targetName = $target ? $units[[int] $target - 1].Name : $null
    # A Bot That Goes Home Or Cannot Attack Takes No Creep Either
    $toldPlan = "$($decisions.creep.Choice)" -match '#' ? (Get-ChoiceKind $decisions.creep.Choice) : 'none'
    $toldName = Get-Rows -Text "$($decisions.creep.Text)" -Name 'creeps' | Select-Object -First 1 | ForEach-Object { $_[0] }
    $isPlanTold = $decisions.creep -and $plan -eq $toldPlan -and "$toldName" -eq "$targetName"

    "-- $($Player.Label) At $(ConvertTo-MatchClock $picture.Time)"
    '-- What Happened Then:'

    $mistakes = @(foreach ($mistake in $Match.DecisionsBySubject["$($Player.Number) mistake"]) {
        $duration = (Get-MistakeTime -Match $Match -Decision $mistake) - $picture.Time

        if ($duration -ge 0 -and $duration -le $lastSeconds * 1000) {
            $sentence = Get-MistakeSentence -Match $Match -Player $Player -Decision $mistake
            $sentence ? "--     $(Format-Seconds $duration) later, it $sentence" : $null
        }
    }) | Where-Object { $_ }

    $mistakes ? $mistakes : "--     Nothing went wrong for it in the next $lastSeconds seconds."

    '-- What It Had Decided:'

    if (-not $isPlanTold) {
        # The Picture Has The Plan, But Not What Spoke For It
        "--     At $(ConvertTo-MatchClock $picture.Time): It was set on $(Get-SceneCreepPhrase -Match $Match -Choice $plan -Type "$targetName" -Number $target). The log does not say why, because it wanted this only for a moment, or was changing its mind."
    }

    foreach ($subject in 'creep', 'place', 'health', 'way') {
        # As In The Story, What A Hero Decided Long Ago About Its Place Or Its Health Gives No Reason Any More
        if ($subject -in 'place', 'health' -and $decisions[$subject].Time -lt $picture.Time - $reasonLifetime) {
            continue
        }

        if ($decisions[$subject] -and ($subject -ne 'creep' -or $isPlanTold) -and ($subject -ne 'way' -or $decisions.health.Choice -in 'home', 'flee')) {
            $sentence = Get-DecisionSentence -Match $Match -Player $Player -Decision $decisions[$subject]
            $isSwaying = $subject -ne 'creep' -and (Test-Swaying -Match $Match -Player $Player -Subject $subject -Time $picture.Time)

            "--     At $(ConvertTo-MatchClock $decisions[$subject].Time): It $sentence$($isSwaying ? ' It was changing its mind about this in the second of the scene, so it can have decided otherwise by then.' : '')"
        }
    }

    ''
    'local object = getfenv(0).object'
    ''
    'object.scene = {'
    "    map = '$(Get-ScriptWord $Match.Map)',"
    "    time = $($picture.Time),"
    "    team = $($Player.Team),"
    "    botLevel = $(Get-ScriptWord ($decisions.level.Choice ?? 5)),"
    "    lane = '$(Get-ScriptWord $decisions.lane.Choice)',"

    if ($picture.Meeting) {
        "    meeting = { x = $($x + $picture.Meeting[0]), y = $($y + $picture.Meeting[1]) },"
    }

    "    hero = { name = '$(Get-ScriptWord $Player.Hero)', level = $level, x = $x, y = $y, health = $health, maximum = $maximum },"
    "    heroNames = { $((@($Player.Hero) + $units.Name | Where-Object { $_ -match '^Hero_' -and (Get-UnitName -Match $Match -Type $_) -notmatch '\\' } | Select-Object -Unique | ForEach-Object { "$(Get-ScriptWord $_) = '$((Get-UnitName -Match $Match -Type $_) -replace "'", "\'")'" }) -join ', ') },"
    "    items = { $(($decisions.items.Choice -split ';' | Where-Object { $_ -and $_ -ne 'nothing' } | ForEach-Object { $name, $charges = $_ -split ',' | ForEach-Object { Get-ScriptWord $_ }; "{ name = '$name'$($charges ? ", charges = $charges" : '') }" }) -join ', ') },"
    "    states = { $(($picture.States | ForEach-Object { "{ name = '$(Get-ScriptWord $_[0])', remainingTime = $(Get-ScriptWord $_[1]) }" }) -join ', ') },"
    "    decided = { health = '$(("$($decisions.health.Choice)" -split '#' | ForEach-Object { Get-ScriptWord $_ }) -join '#')'$($picture.Plan ? ", creep = '$(Get-ScriptWord $picture.Plan[0])', target = $(Get-ScriptWord $picture.Plan[1])" : ", creep = 'none'")$($picture.Place ? ", x = $($x + $picture.Place[0]), y = $($y + $picture.Place[1])" : '') },"
    '    units = {'

    ($units | ForEach-Object {
        "        { name = '$(Get-ScriptWord $_.Name)', side = '$($_.Side)', level = $($_.Level), x = $($x + $_.X), y = $($y + $_.Y)$($_.Health ? ", health = $(Get-ScriptWord $_.Health)" : '')$($_.Target ? ", target = $(Get-ScriptWord $_.Target)" : '')$($_.Age ? ", age = $(Get-ScriptWord $_.Age)" : '') }"
    }) -join ",`n"

    '    }'
    '}'
}

# Returns What A Scene Does Not Restore, As Lines, Given The Text Of Its File, So That Nobody Takes It For More Than It Is
function Get-SceneLimits {
    param([string] $Text)

    'What It Remembered: Whom It Had Seen Elsewhere, How The Others Had Moved, And When They Had Struck'
    'The Plan That It Was Following: It Makes A New One'
    'Cooldowns, Swings That Had Begun, And Shots That Were In The Air'
    'The Mana, The Abilities, The Effects On Anybody Else, And What The Other Heroes Carried'

    if ($Text -match 'botLevel = [1-4],') {
        'The Errors Of Its Level, Which Are Drawn Anew'
    }

    foreach ($unit in [regex]::Matches($Text, "name = '(\w+)', side = '\w+', .*age = (\d+)")) {
        "That It Had Not Seen The $(Split-Name $unit.Groups[1].Value) For $((Format-Seconds $unit.Groups[2].Value) -replace '^(\S+) s', '$1 S'), Which Now Stands Where It Was Seen Last"
    }
}

# Returns The Settings Of A Match In Which A Scene Can Be Played, Given The Text Of Its File And The Folder With The Definitions Of The Checks' Bots
# The Scene's Hero Needs Another Bot On Its Side, And One On The Other, To Which The Other Heroes Belong
function Get-SceneSettings {
    param([string] $Text, [string] $DefinitionsPath)

    if ($Text -notmatch "(?s)map = '(?<map>\w+)',.*?team = (?<team>[12]),.*?botLevel = (?<level>[1-5]),.*?hero = \{ name = '(?<hero>\w+)'") {
        throw 'This File Holds No Scene As "Explain-Bot-Match.ps1" Writes It With "-Scene"'
    }

    $scene = $Matches
    $definition = Get-ChildItem -LiteralPath $DefinitionsPath -File -Filter '*.bot' | Where-Object { (Get-Content -LiteralPath $_.FullName -Raw) -match "heroname=""$($scene.hero)""" } | Select-Object -First 1

    if (-not $definition) {
        throw "No Bot In ""tests/bots/definitions"" Plays ""$($scene.hero)"", So The Scene Has Nobody To Decide In It"
    }

    $bot = [regex]::Match((Get-Content -LiteralPath $definition.FullName -Raw), '\sname="([^"]+)"').Groups[1].Value
    $owner = 'BrainGlaciusBot@5'
    $lineUps = @("$bot@$($scene.level)|$owner", $owner)

    return "map:$($scene.map) mode:bm allowduplicate:true bots1:$($lineUps[[int] $scene.team - 1]) bots2:$($lineUps[2 - [int] $scene.team])"
}

# Returns What A Bot Decided When A Scene Was Played, And What It Had Decided In The Match Of The Scene, Given The Text Of The Scene's File And The Match In Which It Was Played
function Get-SceneOutcome {
    param([string] $Text, [object] $Match)

    $names = @([regex]::Matches($Text, "\{ name = '(\w+)', side") | ForEach-Object { $_.Groups[1].Value })

    # The Bots Name Only The Heroes Of The Match, And Not Those That Belong To The Scene
    [regex]::Matches($Text, "(Hero_\w+) = '((?:[^'\\]|\\')*)'") | ForEach-Object { $Match.HeroNames[$_.Groups[1].Value] = $_.Groups[2].Value -replace "\\'", "'" }

    $begin = $Match.Decisions | Where-Object { $_.Subject -eq 'scene' -and $_.Choice -eq 'begins' } | Select-Object -Last 1
    $end = $Match.Decisions | Where-Object { $_.Subject -eq 'scene' -and $_.Choice -eq 'ends' } | Select-Object -Last 1
    $player = $Match.Players[$end.Player]

    $formerCreep, $creep = (Get-Field -Text $end.Text -Name 'creep') -split ';' | ForEach-Object {
        $choice, $number = $_ -split ','
        Get-SceneCreepPhrase -Match $Match -Choice $choice -Type ($number ? $names[[int] $number - 1] : '') -Number $number
    }

    $formerHealth, $health = (Get-Field -Text $end.Text -Name 'health') -split ';' | ForEach-Object { Get-ChoicePhrase -Subject 'health' -Choice $_ }

    $sentences = foreach ($decision in $Match.Decisions.GetRange($Match.Decisions.IndexOf($begin), $Match.Decisions.IndexOf($end) - $Match.Decisions.IndexOf($begin))) {
        if ($decision.Player -eq $player.Number -and $decision.Subject -in 'creep', 'place', 'health', 'way') {
            "It $(Get-DecisionSentence -Match $Match -Player $player -Decision $decision)"
        }
    }

    return [pscustomobject] @{
        FormerCreep  = $formerCreep
        Creep        = $creep
        FormerHealth = $formerHealth
        Health       = $health
        Distance     = Get-Field -Text $end.Text -Name 'distance'
        Sentences    = $sentences
        Missing      = @((Get-Field -Text $end.Text -Name 'missing') -split ';' | Where-Object { $_ } | ForEach-Object { Get-UnitName -Match $Match -Type $_ })
    }
}

# Returns The Lines That Compare What A Bot Decided In A Scene Then With What It Decides Now, Given The Text Of The Scene's File And What Came Out Each Time It Was Played
function Get-SceneComparison {
    param([string] $Text, [object[]] $Outcomes)

    [regex]::Matches($Text, '(?m)^-- (.*?)\r?$') | ForEach-Object { $_.Groups[1].Value }
    "What It Decides Now, In The First Half Of A Second, Played $($Outcomes.Count) Times:"

    foreach ($subject in 'Creep', 'Health') {
        $former = $Outcomes[0]."Former$subject"
        $groups = @($Outcomes | Group-Object $subject | Sort-Object @{ Expression = 'Count'; Descending = $true }, Name)
        $common = $subject -eq 'Creep' ? $groups[0].Group[0] : $common

        "    $($subject -eq 'Creep' ? 'The Creeps' : 'Its Health') (Then: $former):"
        $groups | ForEach-Object { "        $($_.Count) of $($Outcomes.Count) times: $($_.Name)$($_.Name -eq $former ? ', as then' : '')" }
    }

    $distances = @($Outcomes.Distance | Where-Object { $_ } | ForEach-Object { [int] $_ } | Sort-Object)
    $range = "$($distances[0])$($distances[0] -ne $distances[-1] ? " to $($distances[-1])" : '')"
    "    Its Place: $($distances ? "$range units away from where it wanted to stand then" : 'not known, because it has none now, or had none then')"
    'What It Said In A Play Of The Commonest Kind:'
    $common.Sentences | ForEach-Object { "    $_" }
    'What This Scene Could Not Restore:'
    $Outcomes.Missing | Select-Object -Unique | ForEach-Object { "    The $_, Which Could Not Be Put There" }
    Get-SceneLimits -Text $Text | ForEach-Object { "    $_" }
    'One Difference Proves Nothing, Because The Same Brain Can Decide The Same Scene Differently. Play It With The Unchanged Brain As Well, And Compare How Often It Makes Each Decision.'
}
