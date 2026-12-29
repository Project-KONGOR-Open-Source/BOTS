# Writes A Moment Of A Match As A Scene, Which "Test-Bots.ps1" Puts On The Map Again, And Compares What The Bots Decide There With What They Decided Then

#Requires -Version 7.0

# A Module Does Not Take This Over From The Script That Loads It
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'Match-Story.psm1') -Scope Local -Force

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
        'none'    { return 'taking no creep' }
        default   { return """$Choice""$($Number ? " for $creep" : '')" }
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
    $hero = $picture.Hero
    $decisions = @{}

    foreach ($name in $subjects.Keys | Where-Object { $subjects[$_].Scene }) {
        $decisions[$name] = Find-Decision -Match $Match -PlayerNumber $Player.Number -Subject $name -Time $picture.Time
    }

    $plan, $target = ($picture.Plan.Choice ?? 'none'), $picture.Plan.Unit
    $targetName = $target ? $units[[int] $target - 1].Name : $null
    # A Bot That Goes Home Or Cannot Attack Takes No Creep Either
    $toldPlan = "$($decisions.creep.Choice)" -match '#' ? (Get-ChoiceKind $decisions.creep.Choice) : 'none'
    $toldName = (Get-Row -Text "$($decisions.creep.Text)" -Name 'creeps').Type
    $isPlanTold = $decisions.creep -and $plan -eq $toldPlan -and "$toldName" -eq "$targetName"

    "-- $($Player.Label) At $(ConvertTo-MatchClock $picture.Time)"
    '-- What Happened Then:'

    $mistakes = @(foreach ($mistake in $Match.DecisionsBySubject["$($Player.Number) mistake"]) {
        $duration = (Get-MistakeTime -Match $Match -Decision $mistake) - $picture.Time

        if ($duration -ge 0 -and $duration -le $lastSeconds * 1000) {
            $tell = (Find-Subject -Decision $mistake).Tell
            $sentence = $tell ? (& $tell -Match $Match -Player $Player -Decision $mistake) : "writes: $($mistake.Text)"
            $sentence ? "--     $(Format-Seconds $duration) later, it $sentence" : $null
        }
    }) | Where-Object { $_ }

    $mistakes ? $mistakes : "--     Nothing went wrong for it in the next $lastSeconds seconds."

    '-- What It Had Decided:'

    if (-not $isPlanTold) {
        # The Picture Has The Plan, But Not What Spoke For It
        "--     At $(ConvertTo-MatchClock $picture.Time): It was set on $(Get-SceneCreepPhrase -Match $Match -Choice $plan -Type "$targetName" -Number $target). The log does not say why, because it wanted this only for a moment, or was changing its mind."
    }

    $lasting = @(
        foreach ($name in $subjects.Keys | Where-Object { $subjects[$_].Scene -eq 'Told' -or ($subjects[$_].Scene -eq 'Compared' -and $isPlanTold) }) {
            # As In The Story, What A Hero Decided Long Ago About Its Place Or Its Health Gives No Reason Any More
            if ($decisions[$name] -and $subjects[$name].Holds -and (& $subjects[$name].Holds -Decision $decisions[$name] -Time $picture.Time -Latest $decisions)) {
                $decisions[$name]
            }
        }

        Find-UnknownDecision -Match $Match -Player $Player -Time $picture.Time
    )

    foreach ($decision in $lasting) {
        $sentence = Get-DecisionSentence -Match $Match -Player $Player -Decision $decision
        $isSwaying = $subjects[$decision.Subject].Scene -ne 'Compared' -and (Test-Swaying -Match $Match -Player $Player -Subject $decision.Subject -Time $picture.Time)

        "--     At $(ConvertTo-MatchClock $decision.Time): It $sentence$($isSwaying ? ' It was changing its mind about this in the second of the scene, so it can have decided otherwise by then.' : '')"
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
        "    meeting = { x = $($hero.X + $picture.Meeting.X), y = $($hero.Y + $picture.Meeting.Y) },"
    }

    "    hero = { name = '$(Get-ScriptWord $Player.Hero)', level = $($hero.Level), x = $($hero.X), y = $($hero.Y), health = $($hero.Health), maximum = $($hero.Maximum) },"
    "    heroNames = { $((@($Player.Hero) + $units.Name | Where-Object { $_ -match '^Hero_' -and (Get-UnitName -Match $Match -Type $_) -notmatch '\\' } | Select-Object -Unique | ForEach-Object { "$(Get-ScriptWord $_) = '$((Get-UnitName -Match $Match -Type $_) -replace "'", "\'")'" }) -join ', ') },"
    "    items = { $((Get-Items $decisions.items.Choice | ForEach-Object { "{ name = '$(Get-ScriptWord $_.Name)'$($_.Charges ? ", charges = $(Get-ScriptWord $_.Charges)" : '') }" }) -join ', ') },"
    "    states = { $(($picture.States | ForEach-Object { "{ name = '$(Get-ScriptWord $_.Name)', remainingTime = $(Get-ScriptWord $_.RemainingTime) }" }) -join ', ') },"
    "    decided = { health = '$(("$($decisions.health.Choice)" -split '#' | ForEach-Object { Get-ScriptWord $_ }) -join '#')'$($picture.Plan ? ", creep = '$(Get-ScriptWord $picture.Plan.Choice)', target = $(Get-ScriptWord $picture.Plan.Unit)" : ", creep = 'none'")$($picture.Place ? ", x = $($hero.X + $picture.Place.X), y = $($hero.Y + $picture.Place.Y)" : '') },"
    '    units = {'

    ($units | ForEach-Object {
        "        { name = '$(Get-ScriptWord $_.Name)', side = '$($_.Side)', level = $($_.Level), x = $($hero.X + $_.X), y = $($hero.Y + $_.Y)$($_.Health ? ", health = $(Get-ScriptWord $_.Health)" : '')$($_.Target ? ", target = $(Get-ScriptWord $_.Target)" : '')$($_.Age ? ", age = $(Get-ScriptWord $_.Age)" : '') }"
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

    $formerCreep, $creep = Get-Rows -Text $end.Text -Name 'creep' | ForEach-Object {
        Get-SceneCreepPhrase -Match $Match -Choice $_.Choice -Type ($_.Unit ? $names[[int] $_.Unit - 1] : '') -Number $_.Unit
    }

    $formerHealth, $health = (Get-Field -Text $end.Text -Name 'health') -split ';' | ForEach-Object { Get-HealthPhrase $_ }

    $sentences = foreach ($decision in $Match.Decisions.GetRange($Match.Decisions.IndexOf($begin), $Match.Decisions.IndexOf($end) - $Match.Decisions.IndexOf($begin))) {
        if ($decision.Player -eq $player.Number -and ($subjects[$decision.Subject].Scene -in 'Told', 'Compared' -or (Test-UnknownSubject $decision.Subject))) {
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

# Whoever Loads This Module Also Gets What It Loads Itself
Export-ModuleMember -Function * -Variable subjects, valueNames
