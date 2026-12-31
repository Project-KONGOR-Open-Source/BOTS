# Puts A Match Into Sentences: What The Bots Decided And Why, And What Went Wrong, One After Another Or Counted By Its Causes

#Requires -Version 7.0

# A Module Does Not Take This Over From The Script That Loads It
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'Match-Logs.psm1') -Scope Local -Force

# ---------------------------------------------------------------------------
# The Limits By Which Mistakes Are Judged
# ---------------------------------------------------------------------------

# Which Creeps Count As Lost Is Not Decided Here, But By The Brain, With The Limits In "journal_losses.lua"

# Only These Seconds Before A Death Or A Lost Creep Count As What Led To It; The Brain Has The Same Limit In "journal_pictures.lua", Where It Keeps Pictures Of As Many Seconds
$lastSeconds = 10

# A Line Tells Of A Death No Longer Before It Than This, In Milliseconds, And Of A Creep That Died No Farther From The Place That It Names Than This, In Game Units
# Both Are Chosen By Hand, And Leave Some Room: A Bot Learns Of A Death When It Next Looks Around, As Often As "sight.lua" Says, And Tells Of A Creep One Look Later
$noticeTime, $noticeDistance = 500, 150

# A Hero That Decides To Go Home No Longer Than This Before The Deadly Blow Had No Chance To Get Away, In Milliseconds; Chosen By Hand, And The Brain Has No Such Limit
$latestRetreat = 1000

# A Hero That Could Move For Less Than This Share Of The Time Between That Decision And Its Death Was Kept From Getting Away; Chosen By Hand, As What "Most Of The Time" Means, And The Brain Has No Such Limit
$leastFreeShare = 0.5

# The Summary Counts In How Many Deaths The Hero Was Stunned Or Immobilised For At Least This Much Of Its Last Moments, In Milliseconds; Chosen By Hand, And The Summary Names Both In Words
$leastHeldTime, $lastMoments = 500, 3000

# A Kind Of Attacker Has Killed A Hero If It Did At Least This Share Of The Damage Of The Last Seconds; Chosen By Hand, So That At Most Four Kinds Are Named
$leastKillerShare = 0.25

# Why A Hero Stays Or Goes Home, And What A Place Brings, Is Out Of Date After This Time, In Milliseconds; It Is The Time In Which The Game Sends A New Wave Of Creeps
$reasonLifetime = 30000

# ---------------------------------------------------------------------------
# Words For Causes
# ---------------------------------------------------------------------------

# Why A Bot Has Lost A Creep, In A Sentence About One Creep And As A Part Of One About Many; The Sentence Takes When The Hit Of The Bot Would Have Landed, The Same Behind "and" Or "although", How Far It Still Had To Walk, And How Long Its Level Delays It
$lossReasons = @{
    level       = @{ Sentence = 'Its own hit {0}, and its level delays this one by {3}.'; Cause = 'because the level of the bot makes it swing late' }
    flying      = @{ Sentence = 'Its own shot was in the air already, and {0}.'; Cause = 'while the bot''s own shot was in the air' }
    begun       = @{ Sentence = 'Its own swing had begun, and its hit {0}.'; Cause = 'during the bot''s own swing' }
    prepare     = @{ Sentence = 'It meant to wound the creep first, and the hit that was to take it {0}.'; Cause = 'while the bot still had to wound the creep' }
    walking     = @{ Sentence = 'It still had to come {2} units closer, {1}.'; Cause = 'while the bot still had to walk to the creep' }
    waiting     = @{ Sentence = 'It had not begun its swing yet, {1}.'; Cause = 'before the bot began its swing' }
    untoldHit   = @{ Sentence = 'Its own hit {0}, and this log does not tell how far it had come.'; Cause = 'before the bot''s own hit landed, and the log does not tell how far it had come' }
    unplanned   = @{ Sentence = 'It had not begun a swing at it, and this log does not tell whether it still meant to.'; Cause = 'before the bot began a swing at the creep, and the log does not tell whether it still meant to' }
    untold      = @{ Sentence = 'It had given this one up, but this log does not tell why.'; Cause = 'after the bot had given the creep up, for a reason that the log does not tell' }
}

# Why A Bot Has Given A Creep Up, By The Words That The Brain Writes Into The Field "dropped", Apart From The Reasons Above, Whose Names Are No Such Words
$obstacleReasons = @{
    late        = @{ Sentence = 'It had given this one up, because it expected the creep to be dead before its own hit could land.'; Cause = 'after the bot had seen that its own hit would come too late' }
    strong      = @{ Sentence = 'It had given this one up, because it no longer expected the creep to get weak enough soon.'; Cause = 'after the bot had seen that the creep would not get weak enough soon' }
    danger      = @{ Sentence = 'It had given this one up, because the creep would have cost more than it brings.'; Cause = 'after the bot had found that the creep cost more than it brought' }
    worthless   = @{ Sentence = 'It had given this one up, because no enemy hero would have lost anything by a deny any more.'; Cause = 'after the bot had seen that no enemy hero would lose anything by a deny' }
    unsure      = @{ Sentence = 'It had given this one up, because a hit would have taken the creep too seldom to be worth what it costs.'; Cause = 'after the bot had found its own hit too unlikely to take the creep' }
    other       = @{ Sentence = 'It had given this one up, to hit another creep instead.'; Cause = 'after the bot had given the creep up for another one' }
    stunned     = @{ Sentence = 'It had given this one up, because it was stunned.'; Cause = 'after the bot had been stunned' }
    disarmed    = @{ Sentence = 'It had given this one up, because it was disarmed.'; Cause = 'after the bot had been disarmed' }
    immobilised = @{ Sentence = 'It had given this one up, because it was immobilised, and could not walk up to the creep.'; Cause = 'after the bot had been immobilised' }
    unable      = @{ Sentence = 'It had given this one up, because it could not attack.'; Cause = 'after the bot had become unable to attack' }
    away        = @{ Sentence = 'It had given this one up, because the creep was too far away, or out of its sight.'; Cause = 'after the creep had got out of the reach or the sight of the bot' }
    unknown     = @{ Sentence = 'It had given this one up, because it could not tell how the health of the creep would go on.'; Cause = 'after the bot could no longer tell how the health of the creep would go on' }
}

# What Can Hinder A Hero, In The Order In Which A Sentence Names It
$hindranceNames = 'stunned', 'silenced', 'disarmed', 'immobilised'

# Why A Hero That Had Decided To Go Home Did Not Get Away, As A Part Of A Sentence About Many Deaths, Which Takes The Names Of What Hindered The Hero And The Tools Do Not Know
$retreatReasons = @{
    held    = 'after the bot had decided to go home, but could not move for most or all of the time left'
    unknown = 'after the bot had decided to go home, while it was hindered by something that this tool does not know: "{0}"'
    late    = 'after the bot had decided too late to go home'
    caught  = 'after the bot had decided to go home, but before it got there'
}

# What The Hero Does By Each Plan, As A Part Of A Sentence
$planPhrases = @{
    farming = 'to take the creeps on its lane'
    home    = 'to go home and to come back healthy'
    flee    = 'to run home for its life'
    item    = 'to use an item for its health'
}

# What A Bot Meant To Do With The Creeps When It Lost One
$intentions = @{
    take    = 'taking this creep next'
    prepare = 'wounding this creep first'
    later   = 'hitting another creep before this one'
    other   = 'hitting another creep'
    none    = 'taking no creep'
}

# A Creep That A Teammate Has Taken Is Not Lost To The Team, So It Is Only Counted
$teammateHeading = 'Creeps That A Teammate Took Instead'

# ---------------------------------------------------------------------------
# The Subjects Of The Log
# ---------------------------------------------------------------------------

# All That The Tools Know About What A Line Of The Log Is About, In The Order In Which A Scene Tells It, So That Whoever Adds A Subject Has To Look Nowhere Else; An Entry Needs Only What It Has Something To Say About
# Each Kind Of Mistake Is A Subject Of Its Own, Named As Its Lines Begin, Such As "mistake death"; It Can Have "Tell", "HappenedAt", "Heading", And "Counted", And The Other Keys Have No Effect There, Because They Are About What A Bot Decides
# Tell: Returns The Line As A Sentence That Begins With What The Hero Does, Or Nothing If It Has Nothing To Say To A Reader; Without This, The Line Is Told As The Bot Wrote It
# HappenedAt: Returns When That Was Of Which The Line Tells, If The Bot Has Noticed It Only Later
# Holds: Returns Whether The Last Decision Before A Time Still Tells Then What The Hero Does; Without This, A Decision Is Over At Once; "$Latest" Has The Last Ones About Other Subjects, But Only About Those With "Holds" Since The Hero Last Died, And In A Scene Only About Those With "Scene"
# Unrepeated: The Choice That Is Not Worth Telling Again At A Later Time, Although It Holds
# Ends: Returns When Something Is Over That Ends By Itself, Whatever The Hero Decides
# Choices: All That The Hero Can Choose, Without What Stands Behind A "#"; A Death After Any Other Choice Is Blamed On That Choice By Its Name, Since "Blame" Does Not Know It; Without This, "Blame" Is Asked About Every Choice
# Blame: Returns What A Death Is Blamed On When This Was The Last Decision Since The Hero's Death Before It, As A Part Of A Sentence About Many Deaths, Or Nothing; It Can Be Asked Long After The Decision, So One That Can Be Over By Then, Such As A Fight, Has To Compare Its Own Time With "$Time", When The Hero Died
# BlameRank: Which Blame Counts If Several Speak, The Lowest First, And Those Without This Last
# Instead: What The Bot Did Instead Of Taking A Creep That It Has Lost: The Word For It In The Fields "plan" And "dropped", What The Bot Meant To Do, And The Reason For The Loss As In "$lossReasons"; Only The Brain Can Write That Word, In "GetIntention" And "FollowPlan" In "journal_losses.lua"
# Heading: Under Which Heading A Summary Counts A Kind Of Mistake
# Counted: Returns What A Summary Counts About Such A Mistake, Or Nothing If It Went Well After All: Its "Heading", If That Is Another One Than The Entry Has, Its "Cause", As A Part Of A Sentence About Many, How Often It Happened, As "Number", If The Line Tells Of More Than One, How Much Too "Late" The Hit Of The Bot Would Have Landed, If It Was About One, And The "Details" That Stand Below The Cause, By Their Names, Each As A Text, Or As Whether It Was So
# Scene: "Told" If A Scene Tells The Decision That Held Then, By "Holds", "Compared" If It Does So Only When The Picture Has The Same, And "Restored" If The Scene Puts It Back Without A Word; The Last Two Need More In "Get-Scene", Which Compares Only The Plan For The Creeps, And Puts Back Only The Level, The Lane, And The Items
$subjects = [ordered] @{
    creep    = @{
        Tell      = { param($Match, $Player, $Decision) (Get-CreepSentence -Match $Match -Player $Player -Decision $Decision | Where-Object { $_ }) -join ' ' }
        Holds     = { $true }
        Choices   = 'take', 'prepare', 'none', 'unable', 'home'
        Blame     = { param($Decision) $Decision.Choice -match '#' ? 'while the bot went for a creep' : $Decision.Choice -eq 'unable' ? 'while the bot could not attack' : $null }
        BlameRank = 2
        Scene     = 'Compared'
    }

    place    = @{
        Tell      = { param($Match, $Player, $Decision) Get-PlaceSentence -Match $Match -Player $Player -Decision $Decision }
        Holds     = { param($Decision, $Time) $Decision.Time -ge $Time - $reasonLifetime }
        Choices   = 'best', 'back', 'nowhere'
        Blame     = { param($Decision) $Decision.Choice -in 'back', 'nowhere' ? 'while the bot kept away from danger' : $null }
        BlameRank = 3
        Scene     = 'Told'
    }

    plan     = @{
        Tell  = { param($Decision) Get-PlanSentence -Decision $Decision }
        # What A Plan Brings Changes All The Time, But Which One Has The Hero Holds Until The Next Line
        Holds = { param($Decision, $Time) $Decision.Time -ge $Time - $reasonLifetime }
        Scene = 'Told'
    }

    health   = @{
        Tell       = { param($Decision) Get-HealthSentence -Decision $Decision }
        Holds      = { param($Decision, $Time) $Decision.Time -ge $Time - $reasonLifetime }
        # That A Hero Has Nearly All Of Its Health Gives No Reason For Anything
        Unrepeated = 'healthy'
        Choices    = 'healthy', 'stay', 'use', 'home', 'flee'
        Blame      = { param($Match, $Player, $Time) $retreat = Get-Retreat -Match $Match -PlayerNumber $Player.Number -DeathTime $Time; $retreatReasons["$($retreat.Reason)"] -f ($retreat.UnknownNames -join '", "') }
        BlameRank  = 1
        Instead    = @{ Word = 'home'; Intention = 'going home'; Sentence = 'It wanted to go home, and left the creeps alone.'; Cause = 'after the bot had decided to go home' }
        Scene      = 'Told'
    }

    way      = @{
        Tell  = { param($Decision) Get-WaySentence -Decision $Decision }
        # A Way Is Only Taken Until The Hero No Longer Wants To Go Home
        Holds = { param($Latest) $Latest.health.Choice -in 'home', 'flee' }
        Scene = 'Told'
    }

    hindered = @{
        Tell = { param($Match, $Player, $Decision) Get-HindranceSentence -Match $Match -Player $Player -Decision $Decision }
        Ends = { param($Decision) (Get-Hindrance -Decision $Decision).End }
    }

    level    = @{
        Tell  = { param($Decision) Get-LevelSentence -Decision $Decision }
        Scene = 'Restored'
    }

    lane     = @{
        Tell  = { param($Decision) "goes to the $($Decision.Choice) lane." }
        Scene = 'Restored'
    }

    items    = @{
        Tell  = { param($Decision) Get-ItemsSentence -Decision $Decision }
        Scene = 'Restored'
    }

    'mistake death' = @{
        Tell       = { param($Match, $Player, $Decision) Get-DeathSentence -Match $Match -Player $Player -Decision $Decision }
        HappenedAt = { param($Match, $Decision) (Find-Death -Match $Match -Decision $Decision).Time ?? $Decision.Time }
        Heading    = 'Deaths'
        Counted    = { param($Match, $Player, $Decision) Get-CountedDeath -Match $Match -Player $Player -Decision $Decision }
    }

    'mistake creep' = @{
        Tell       = { param($Match, $Player, $Decision) Get-LossSentence -Match $Match -Player $Player -Decision $Decision }
        HappenedAt = { param($Match, $Decision) (Find-Kill -Match $Match -Decision $Decision).Time ?? $Decision.Time }
        Heading    = 'Creeps That The Bots Had Planned For And Did Not Get'
        Counted    = { param($Match, $Player, $Decision) Get-CountedLoss -Match $Match -Player $Player -Decision $Decision }
    }

    'mistake error' = @{
        Tell    = { param($Decision) Get-FailureSentence -Decision $Decision }
        Heading = 'Failures Of The Brain Itself'
        Counted = { param($Decision) Get-CountedFailure -Decision $Decision }
    }

    # A Kind Of Mistake Without An Entry Of Its Own Is Told And Counted By This One
    mistake  = @{
        Tell    = { param($Decision) "tells that something went wrong: $($Decision.Text -replace '^mistake ', '')" }
        Heading = 'Other Mistakes'
        Counted = { param($Decision) @{ Cause = Get-ChoiceKind $Decision.Choice; Details = @{ 'What They Had Decided Before' = 'something that this tool does not know' } } }
    }

    # These Are For The Tools, And Say Nothing To A Reader
    heroes   = @{ Tell = { } }
    pictures = @{ Tell = { } }

    # As Long As Nothing Says How It Is Told, It Is Told As It Stands In The Log
    ability  = @{ }

    # What A Played Scene Has Led To Is Told By "Match-Scenes.psm1"
    scene    = @{ }
}

# Returns The Entry Of The Table For What A Line Is About, Or Nothing If It Lacks That
function Find-Subject {
    param([object] $Decision)

    return ($Decision.Subject -eq 'mistake' ? $subjects["mistake $(Get-ChoiceKind $Decision.Choice)"] : $null) ?? $subjects[$Decision.Subject]
}

# Returns Whether A Line Has A Subject That The Table Lacks, Which One That Is Empty, Cut, Left Out, Or Damaged Has Not
function Test-UnknownSubject {
    param([string] $Subject)

    return $Subject -and $Subject -cnotlike 'DECISION*' -and -not $subjects.Contains($Subject)
}

# Returns The Last Decision Of A Hero About Each Subject That The Table Lacks, So That It Is Named Wherever It Could Matter: As Long As Other Reasons Hold, And Until The Hero Dies, Since Nobody Knows When It Is Over
function Find-UnknownDecision {
    param([object] $Match, [object] $Player, [long] $Time)

    $death = Find-LastDeath -Match $Match -Player $Player -Time $Time
    $firstTime = [Math]::Max($Time - $reasonLifetime, $death ? $death.Time + 1 : 0)

    foreach ($key in $Match.DecisionsBySubject.Keys | Sort-Object) {
        $number, $subject = $key -split ' ', 2

        if ([int] $number -eq $Player.Number -and (Test-UnknownSubject $subject)) {
            Find-Decision -Match $Match -PlayerNumber $Player.Number -Subject $subject -Time $Time | Where-Object Time -GE $firstTime
        }
    }
}

# Returns The Last Decision Of A Hero About Each Subject Of Which The Table Has The "Choices", If The Hero Has Chosen Something Else, And Has Not Died Since
function Find-UnknownChoice {
    param([object] $Match, [object] $Player, [long] $Time)

    $death = Find-LastDeath -Match $Match -Player $Player -Time $Time
    $deathTime = $death ? $death.Time : -1

    foreach ($name in $subjects.Keys | Where-Object { $subjects[$_].Choices }) {
        Find-Decision -Match $Match -PlayerNumber $Player.Number -Subject $name -Time $Time | Where-Object { $_.Time -gt $deathTime -and (Get-ChoiceKind $_.Choice) -cnotin $subjects[$name].Choices }
    }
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

# Returns The Health Of The Hero And The Enemies That It Knew Of, As The Bot Wrote It Behind Its Reasons
function Get-Knowledge {
    param([object] $Match, [object] $Player, [string] $Text)

    $health = Get-Row -Text $Text -Name 'health'

    if (-not $health.Maximum) {
        return ''
    }

    $enemies = foreach ($enemy in Get-Rows -Text $Text -Name 'enemies') {
        "$(Get-EnemyName -Match $Match -Player $Player -Type $enemy.Type) with $($enemy.Health) health $($enemy.Age ? "seen $(Format-Seconds $enemy.Age) ago, " : '')$($enemy.Distance) units away"
    }

    return " [It has $($health.Current) of $($health.Maximum) health$($enemies ? ", and knows of $(Join-Words -Words $enemies)" : '')]"
}

# Returns How The Level Of A Bot Makes It Err At Something, Or Nothing
function Get-ErrorPhrase {
    param([string] $Text)

    $errors = Get-Row -Text $Text -Name 'errors'

    if (-not $errors.Worth) {
        return ''
    }

    # The Log Has By How Much The Damage Is Higher Than The Bot Thinks, And The Reader Wants To Know By How Much The Bot Is Wrong
    $misjudged = [int] [Math]::Round(100 - 10000 / (100 + [int] $errors.Damage))

    $parts = @(
        # Less Than This Would Be Told As No Time At All
        [int] $errors.Delay -ge 5 ? "swing $(Format-Seconds $errors.Delay -Exact) late" : $null
        $misjudged -ne 0 ? "judge its damage $([Math]::Abs($misjudged))% too $($misjudged -gt 0 ? 'low' : 'high')" : $null
        [int] $errors.Worth -ne 0 ? "judge the worth of the creep $([Math]::Abs([int] $errors.Worth))% too $([int] $errors.Worth -gt 0 ? 'high' : 'low')" : $null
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
    param([object] $Match, [object] $Creep)

    $loss = ConvertTo-Number $Creep.Loss
    $cost = [double]::IsInfinity($loss) ? 'its life' : "health that is worth up to $(Format-Worth $loss)"

    return "the $(Get-UnitName -Match $Match -Type $Creep.Type) with $($Creep.Health) health (worth $(Format-Worth (ConvertTo-Number $Creep.Worth))$($loss -gt 0 ? ", at the cost of $cost" : ''))"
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

        switch ($creep.Obstacle) {
            'flying'    { "its shot at $phrase is in the air already" }
            'worthless' { "no enemy hero would lose anything by a deny of $phrase" }
            'danger'    { "$phrase costs more than it brings" }
            'late'      { "$phrase will be dead before its own hit can land" }
            'strong'    { "$phrase does not get weak enough to be taken soon" }
            'unsure'    { "its hit would take $phrase too seldom to be worth what it costs" }
            default     { "$phrase has something against it that this tool does not know (""$_"")" }
        }
    })

    return "takes no creep, because $(Join-Words -Words $reasons)."
}

# Returns Why A Bot Cannot Attack Any Creep
function Get-InabilitySentence {
    param([object] $Decision)

    switch ((Get-Field -Text $Decision.Text -Name 'by') ?? 'unable') {
        'stunned'     { return 'cannot attack any creep, because it is stunned.' }
        'disarmed'    { return 'cannot attack any creep, because it is disarmed.' }
        'immobilised' { return 'cannot attack any creep that gets weak enough soon, because it is immobilised, and has none of them in its reach.' }
        'unable'      { return 'cannot attack any creep, but this log does not tell what keeps it from that.' }
        default       { return "cannot attack any creep, for a reason that this tool does not know: ""$_""." }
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

    $kind = Get-ChoiceKind $Decision.Choice
    $creeps = @(Get-Rows -Text $Decision.Text -Name 'creeps')

    if ($creeps.Count -eq 0) {
        return $kind -in 'take', 'prepare' ? 'has another creep in mind.' : "decides ""$($Decision.Choice)"" about the creeps."
    }

    $landing = [Math]::Max(0, [int] $creeps[0].Landing)
    $creep = "$(Get-CreepPhrase -Match $Match -Creep $creeps[0]) in $(Format-Seconds $landing)"
    $rival = Get-Field -Text $Decision.Text -Name 'rival'
    # The Bot Looks Ahead In Steps, So It Cannot Tell Such Times Apart
    $order = [Math]::Abs([int] $rival - $landing) -le 100 ? 'at about the same time' : [int] $rival -lt $landing ? 'first' : 'only later'

    if ($kind -eq 'prepare') {
        "wants to hit $creep, to take it with a later hit.$($rival ? " An enemy hero could take it in $(Format-Seconds $rival)." : '')"
    }

    elseif ($kind -ne 'take') {
        "wants to ""$kind"" $creep.$($rival ? " An enemy hero could take it in $(Format-Seconds $rival)." : '')"
    }

    else {
        "$((Test-OwnUnit -Player $Player -Type $creeps[0].Type) ? 'wants to deny' : 'wants the last hit on') $creep.$($rival ? " An enemy hero could take it $order, in $(Format-Seconds $rival)." : '')"
    }

    $later = @($creeps | Select-Object -Skip 1 | Where-Object { $_.Landing -and $_.Landing -ne 'flying' } | ForEach-Object { "$(Get-CreepPhrase -Match $Match -Creep $_) in $(Format-Seconds $_.Landing)" })
    $leftOut = @($creeps | Where-Object { -not $_.Landing } | ForEach-Object { Get-CreepPhrase -Match $Match -Creep $_ })
    $creeps | Where-Object Landing -EQ 'flying' | ForEach-Object { "Its shot at $(Get-CreepPhrase -Match $Match -Creep $_) is in the air already." }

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
    param([object] $Match, [object] $Player, [object] $Place, [object] $Damages)

    $gain = ConvertTo-Number $Place.Gain
    $loss = $Place.Loss
    $damage = $Damages.Count -gt 0 ? " (damage: up to $(Format-Damage -Match $Match -Player $Player -Damages $Damages))" : ''

    return @(
        $gain -gt 0 ? "brings $(Format-Worth $gain)" : 'brings nothing'
        # It Is Too Far From The Creeps
        $gain -lt 0 ? "costs time that is worth $(Format-Worth (-$gain))" : $null
        $Place.BlockingCost ? "costs $(Format-Worth (ConvertTo-Number $Place.BlockingCost)) because it is in the way of its own creeps" : $null
        $loss -eq 'tower' ? 'is at a tower that it does not see, or behind one' : $loss -eq 'death' ? "can cost its life$damage" : $loss -ne '0' ? "can cost health that is worth $(Format-Worth (ConvertTo-Number $loss))$damage" : $null
    ) | Where-Object { $_ }
}

# Returns What A Decision About The Place Of The Hero Says
function Get-PlaceSentence {
    param([object] $Match, [object] $Player, [object] $Decision)

    $chosen, $tempting = (Get-Row -Text $Decision.Text -Name 'here'), (Get-Row -Text $Decision.Text -Name 'there')
    $parts = @($chosen ? (Get-PlacePhrases -Match $Match -Player $Player -Place $chosen -Damages (Get-Damage -Text $Decision.Text -Name 'here-damage')) : $null)
    $here = Join-Words -Words $parts
    $there = $tempting ? (Join-Words -Words @(Get-PlacePhrases -Match $Match -Player $Player -Place $tempting -Damages (Get-Damage -Text $Decision.Text -Name 'there-damage'))) : $null

    $isKept = $chosen.Kept -eq 'kept'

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

# Returns What The Hero Does By A Plan, As A Part Of A Sentence
function Get-PlanName {
    param([string] $Name)

    return $planPhrases[$Name] ?? "to follow its plan ""$Name"""
}

# Returns A Plan As A Sentence Names It, With What It Brings In How Much Time, And How Wrong The Bot Is About That, If It Is
function Get-PlanPhrase {
    param([object] $Plan)

    $mistake = ConvertTo-Number $Plan.Error
    $notes = @(
        "$(Format-Worth (ConvertTo-Number $Plan.Worth)) in $(Format-Seconds (ConvertTo-Number $Plan.Duration))"
        $mistake -ne 0 ? "which it takes for $([Math]::Abs($mistake)) percent too $($mistake -gt 0 ? 'much' : 'little')" : $null
        $Plan.Cost ? "at a cost of $(Format-Worth (ConvertTo-Number $Plan.Cost))" : $null
        (ConvertTo-Number $Plan.Risk) -gt 0 ? "with a risk of $($Plan.Risk) percent to die" : $null
        $Plan.State -eq 'beaten' ? 'but not the best for its health' : $null
    ) | Where-Object { $_ }

    return "$(Get-PlanName -Name $Plan.Name) ($($notes -join ', '))"
}

# Returns What A Decision Between The Plans Says
function Get-PlanSentence {
    param([object] $Decision)

    $chosen, $others = @(Get-Rows -Text $Decision.Text -Name 'plans').Where({ $_.Name -eq $Decision.Choice }, 'Split')

    if ($Decision.Choice -eq 'none') {
        return "finds nothing worth doing$($others ? ", neither $(Join-Words -Words @($others | ForEach-Object { Get-PlanPhrase -Plan $_ }) -Last 'nor')" : '')."
    }

    $death = Get-Field -Text $Decision.Text -Name 'death'
    $choice = $chosen ? (Get-PlanPhrase -Plan $chosen[0]) : (Get-PlanName -Name $Decision.Choice)

    return "decides $choice$($others ? ", and not $(Join-Words -Words @($others | ForEach-Object { Get-PlanPhrase -Plan $_ }) -Last 'or')" : '').$($death ? " Its death would cost it $(Format-Worth (ConvertTo-Number $death))." : '')"
}

# Returns What A Decision About The Health Of The Hero Says
function Get-HealthSentence {
    param([object] $Decision)

    $expected = Get-Field -Text $Decision.Text -Name 'expected'
    $item = Get-Row -Text $Decision.Text -Name 'item'

    # The Bot Goes By The Health That It Has Once Everything Has Landed That Is In The Air, And Once Its Items Have Worked
    $pending = Get-Field -Text $Decision.Text -Name 'pending'
    $health = Get-Row -Text $Decision.Text -Name 'health'
    $coming = $expected -and $health.Current ? [int] $health.Current - ([int] $expected - [int] $pending) : 0
    # An Item Can Have More To Give Than The Hero Can Take
    $isFull = $expected -and $health.Maximum -and [int] $expected -ge [int] $health.Maximum
    $notes = @(
        $coming -gt 1 ? "$coming damage by shots in the air is taken off" : $null
        $pending ? "$($isFull ? 'up to ' : '')$pending of it is still to come from what it has used" : $null
    ) | Where-Object { $_ }
    $expectation = $expected ? " It expects to have $($isFull ? 'all of its' : $expected) health$($notes ? " ($(Join-Words -Words $notes))" : '')." : ''

    switch -Regex ($Decision.Choice) {
        '^healthy$' { return 'has nearly all of its health, and thinks neither of an item nor of the way home.' }
        '^stay$'    { return "does not go home.$expectation" }
        '^home$'    { return "wants to go home.$expectation" }
        '^flee$'    { return 'wants to run home, because it expects to die at every place that it has looked at.' }
        '^use#(.*)' { return "wants to use its $(Split-Name $Matches[1]), which gives back $($item.Healed) health and is worth $(Format-Worth (ConvertTo-Number $item.Worth)).$expectation" }
        default     { return "decides ""$($Decision.Choice)"" about its health." }
    }
}

# Returns What A Decision About The Way Home Says, Of Which The Bot Weighs Only The First Part, Where Whoever Is Near Can Still Reach The Hero
function Get-WaySentence {
    param([object] $Decision)

    $way = switch ($Decision.Choice) {
        'around'   { 'wants to go home around the danger' }
        'straight' { 'wants to go straight home' }
        default    { "wants to go home by the way ""$_""" }
    }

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

    $late = [double] (Get-Field -Text $Decision.Text -Name 'late')
    $damage = [double] (Get-Field -Text $Decision.Text -Name 'damage')
    $distance = [double] (Get-Field -Text $Decision.Text -Name 'distance')
    $judgement = [double] (Get-Field -Text $Decision.Text -Name 'judgement')

    if ($late + $damage + $distance + $judgement -eq 0) {
        return "plays at level $($Decision.Choice), without errors made on purpose."
    }

    return "plays at level $($Decision.Choice), which makes it up to $(Format-Seconds $late) late, and wrong by up to $damage% about damage, $distance units about distances, and $judgement% about what something is worth."
}

# Returns What A Hero Carries, As A Sentence
function Get-ItemsSentence {
    param([object] $Decision)

    return "carries $($Decision.Choice -eq 'nothing' ? 'nothing' : (Join-Words -Words @(Get-Items $Decision.Choice | ForEach-Object { "$(Split-Name $_.Name)$($_.Charges ? " ($($_.Charges))" : '')" })))."
}

# Returns A Choice Of A Bot About Its Health In A Few Words, As What The Bot Does
function Get-HealthPhrase {
    param([string] $Choice)

    switch -Regex ($Choice) {
        '^(healthy|stay)$' { return 'staying' }
        '^home$'           { return 'going home' }
        '^flee$'           { return 'running home' }
        '^use#(.*)'        { return "using its $(Split-Name $Matches[1])" }
        default            { return """$Choice""" }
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
    $place = Get-Row -Text $Decision.Text -Name 'at'
    # A Damaged Place Fits No Death
    $x, $y = $place.X, $place.Y | ForEach-Object { ($_ -as [double]) ?? [double]::NaN }

    $slot = [long] [Math]::Floor($Decision.Time / 100)

    $candidates = foreach ($candidate in $slot..($slot - $noticeTime / 100 + 1) | ForEach-Object { $Match.KillsByTime[[long] $_] }) {
        $distance = [Math]::Abs($candidate.X - $x) + [Math]::Abs($candidate.Y - $y)

        if ($candidate -and $candidate.Target -eq $type -and $candidate.Time -le $Decision.Time -and $distance -lt $noticeDistance) {
            [pscustomobject] @{ Kill = $candidate; Distance = $distance }
        }
    }

    # Creeps Of The Same Kind Can Die Side By Side In The Same Moment
    return ($candidates | Sort-Object Distance -Stable | Select-Object -First 1).Kill
}

# Returns The Death Of The Hero Of A Bot That Has Written About It, As The Match Server Wrote It, Or Nothing If It Wrote None
function Find-Death {
    param([object] $Match, [object] $Decision)

    return $Match.Kills | Where-Object { $_.Owner -eq $Decision.Player -and $_.Target -match '^Hero_' -and $_.Time -le $Decision.Time -and $_.Time -gt $Decision.Time - $noticeTime } | Select-Object -Last 1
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
        # Nobody Knows Whether These Do
        UnknownNames    = @($names | Where-Object { $_ -notin $hindranceNames })
    }
}

# Returns All That Hindered A Hero For Some Of The Time Between Two Times
function Find-Hindrance {
    param([object] $Match, [int] $PlayerNumber, [long] $From, [long] $To)

    return $Match.DecisionsBySubject["$PlayerNumber hindered"] | Where-Object { $_ } | ForEach-Object { Get-Hindrance -Decision $_ } | Where-Object { $_.Start -lt $To -and $_.End -gt $From }
}

# Returns For How Long A Hero Was Stunned Or Immobilised Between Two Times; With "WithUnknown" Also For How Long It Was Hindered By Something That The Tools Do Not Know
function Get-HeldTime {
    param([object] $Match, [int] $PlayerNumber, [long] $From, [long] $To, [switch] $WithUnknown)

    return [long] (Find-Hindrance -Match $Match -PlayerNumber $PlayerNumber -From $From -To $To | Where-Object { $_.PreventsWalking -or ($WithUnknown -and $_.UnknownNames) } | ForEach-Object { [Math]::Min($_.End, $To) - [Math]::Max($_.Start, $From) } | Measure-Object -Sum).Sum
}

# Returns When A Hero That Died Had Decided To Go Home, As That Decision, For How Much Of The Time Until Its Death It Could Move, And What Kept It From Getting Away, Or Nothing If It Had Not Decided So
function Get-Retreat {
    param([object] $Match, [int] $PlayerNumber, [long] $DeathTime)

    $start = $null
    $decision = Find-Decision -Match $Match -PlayerNumber $PlayerNumber -Subject 'health' -Time $DeathTime
    $lastDeath = Find-LastDeath -Match $Match -Player $Match.Players[$PlayerNumber] -Time $DeathTime
    $lastDeathTime = $lastDeath ? $lastDeath.Time : -1

    # A Hero That Runs Home Because Every Place Is Deadly Goes On Home Afterwards, Which Is The Same Way
    while ($decision -and $decision.Time -gt $lastDeathTime -and $decision.Choice -in 'home', 'flee') {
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
    $period = @{ Match = $Match; PlayerNumber = $PlayerNumber; From = $duration -gt 0 ? $start.Time : $DeathTime - 1; To = $DeathTime }
    $isHeld = (Get-HeldTime @period) -gt 0
    $freeTime = $duration - (Get-HeldTime -Match $Match -PlayerNumber $PlayerNumber -From $start.Time -To $DeathTime)
    $unknownNames = @((Find-Hindrance @period).UnknownNames | Select-Object -Unique)

    # The First Of These That Holds Is What Somebody Would Have To Change
    $reason = $isHeld -and ($duration -eq 0 -or $freeTime -lt $duration * $leastFreeShare) ? 'held'
        : $unknownNames -and ($duration -eq 0 -or $duration - (Get-HeldTime @period -WithUnknown) -lt $duration * $leastFreeShare) ? 'unknown'
        : $isDeadly -or $duration -le $latestRetreat ? 'late'
        : 'caught'

    return [pscustomobject] @{ Start = $start; Duration = $duration; IsDeadly = $isDeadly; IsHeld = $isHeld; FreeTime = $freeTime; Reason = $reason; UnknownNames = $unknownNames }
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
            $names = @($periods[-1].Names) + $hindrance.Names | Select-Object -Unique
            $periods[-1].Names = @($hindranceNames | Where-Object { $_ -in $names }) + @($names | Where-Object { $_ -notin $hindranceNames })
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

    $happenedAt = (Find-Subject -Decision $Decision).HappenedAt

    return $happenedAt ? (& $happenedAt -Match $Match -Decision $Decision) : $Decision.Time
}

# Returns What The Table Of The Subjects Says About What A Bot Did Instead Of Taking A Creep, Given The Word For It In The Log, Or Nothing If That Was Something About The Creeps
function Find-Instead {
    param([string] $Word)

    return $subjects.Values.Instead | Where-Object Word -EQ $Word
}

# Returns The Words For Why A Bot Has Lost A Creep, Which Name What Stands In The Log If The Tools Do Not Know It
function Get-LossReason {
    param([object] $Loss)

    if ($Loss.Reason -eq 'unknownHit') {
        return @{
            Sentence = "Its own hit {0}, and had come as far as ""$($Loss.Hit)"", which this tool does not know."
            Cause    = "while the bot's own hit had come as far as ""$($Loss.Hit)"", which this tool does not know"
        }
    }

    if ($Loss.Reason -ne 'givenUp') {
        return $lossReasons[$Loss.Reason]
    }

    $word = $Loss.Obstacle ?? $Loss.Plan

    return $obstacleReasons["$($Loss.Obstacle)"] ?? (Find-Instead $word) ?? @{
        Sentence = "It had given this one up, for a reason that this tool does not know: ""$word""."
        Cause    = "after the bot had given the creep up, for a reason that this tool does not know: ""$word"""
    }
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
    $delay = [int] (Get-Row -Text $text -Name 'errors').Delay
    $missing = Get-Field -Text $text -Name 'missing'

    if ($kill -and $kill.Player -eq $Player.Number) {
        return
    }

    # Whoever Has A Hit On The Way Has Not Given The Creep Up, Whatever It Plans Next
    $isGivenUp = $hit -eq 'none' -and $plan -and $plan -notin 'take', 'prepare', 'later'
    $obstacle = Get-Field -Text $text -Name 'dropped'

    $taker = -not $kill ? 'unknown' : $null -ne $kill.Player ? ($Match.Players[$kill.Player].Team -eq $Player.Team ? 'teammate' : $kill.IsDeny ? 'denier' : 'enemy') : $kill.Attacker -match '^Building_' ? 'tower' : 'creeps'

    # The First Of These That Holds Is What Somebody Would Have To Change
    $reason = $isGivenUp ? (-not $obstacle -and $plan -in 'other', 'none' ? 'untold' : 'givenUp')
        : $hit -eq 'none' -and -not $plan ? 'unplanned'
        : $delay -gt 0 -and $late -gt 0 -and $late -le $delay ? 'level'
        : $hit -in 'flying', 'begun' ? $hit
        : $plan -eq 'prepare' ? $plan
        : $missing ? 'walking'
        : $hit -eq 'none' ? 'waiting'
        : $hit ? 'unknownHit'
        : 'untoldHit'

    return [pscustomobject] @{ Kill = $kill; Taker = $taker; Plan = $plan; Hit = $hit; Obstacle = $obstacle; Reason = $reason; IsGivenUp = $isGivenUp; Late = $late; Delay = $delay; Missing = $missing; Hits = [int] (Get-Field -Text $text -Name 'hits') }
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
    $reason = (Get-LossReason $loss).Sentence -f $landing, $hit, $loss.Missing, (Format-Seconds $loss.Delay -Exact)
    $order = $loss.Plan -eq 'later' ? " It meant to hit another creep before this one." : ''
    $hits = $loss.Hits -gt 0 ? " It had hit the creep $(Format-Count $loss.Hits) before." : ''

    return "loses $creep, which was worth $(Format-Worth (ConvertTo-Number (Get-Field -Text $Decision.Text -Name 'worth'))) to it$($taker ? ", to $taker$($loss.Taker -eq 'denier' ? ', who denies it' : '')" : ''). $reason$order$hits"
}

# Returns How A Hero Has Died, In A Sentence
function Get-DeathSentence {
    param([object] $Match, [object] $Player, [object] $Decision)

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

# Returns What Was Wrong When A Part Of The Brain Has Failed, Which The Bot Writes As A Single Word
function Get-ProblemPhrase {
    param([object] $Decision)

    return (Get-Field -Text $Decision.Text -Name 'problem') -replace '_', ' '
}

# Returns How Often A Part Of The Brain Has Failed Since The Bot Told That Last, In A Sentence
function Get-FailureSentence {
    param([object] $Decision)

    $count = [int] (Get-Field -Text $Decision.Text -Name 'count')

    return "makes $($count -eq 1 ? 'a mistake' : "$count mistakes") in the part ""$(($Decision.Choice -split '#')[1])"" of its own script: ""$(Get-ProblemPhrase $Decision)""."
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

    # Without Them, Most Sentences Would Say Something Wrong
    if ((Get-Field -Text $Decision.Text -Name 'reasons') -eq 'failed') {
        return "writes ""$($Decision.Subject) $($Decision.Choice)"", and has failed to put its reasons together."
    }

    $tell = (Find-Subject -Decision $Decision).Tell

    # Other Bots Write What They Like, And A Team Brain Can Use The Same Words For Something Else
    if (-not $tell -or -not $Player) {
        return "writes: $($Decision.Text)"
    }

    try {
        $sentence = & $tell -Match $Match -Player $Player -Decision $Decision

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

# Returns The Last Death Of A Hero Before A Time
function Find-LastDeath {
    param([object] $Match, [object] $Player, [long] $Time)

    return $Match.Kills | Where-Object { $_.Owner -eq $Player.Number -and $_.Target -match '^Hero_' -and $_.Time -lt $Time } | Select-Object -Last 1
}

# Returns The Decisions And The Death From Before A Time That Still Tell What A Hero Does Then: What It Decided Last, What Hinders It, And How It Died, As Long As It Has Decided Nothing Since
function Find-LastingEvent {
    param([object] $Match, [object] $Player, [long] $Time)

    $death = Find-LastDeath -Match $Match -Player $Player -Time $Time
    $deathTime = $death ? $death.Time : -1
    $latest = @{}

    foreach ($name in $subjects.Keys | Where-Object { $subjects[$_].Holds }) {
        $decision = Find-Decision -Match $Match -PlayerNumber $Player.Number -Subject $name -Time ($Time - 1)

        if ($decision -and $decision.Time -gt $deathTime) {
            $latest[$name] = $decision
        }
    }

    if ($death -and $latest.Count -eq 0) {
        $death
        $Match.DecisionsBySubject["$($Player.Number) mistake"] | Where-Object { $_.Choice -eq 'death' -and (Get-MistakeTime -Match $Match -Decision $_) -eq $deathTime }
    }

    foreach ($name in $latest.Keys) {
        if ($latest[$name].Choice -ne $subjects[$name].Unrepeated -and (& $subjects[$name].Holds -Decision $latest[$name] -Time $Time -Latest $latest)) {
            $latest[$name]
        }
    }

    foreach ($name in $subjects.Keys | Where-Object { $subjects[$_].Ends }) {
        $Match.DecisionsBySubject["$($Player.Number) $name"] | Where-Object { $_ -and $_.Time -lt $Time -and (& $subjects[$name].Ends -Decision $_) -gt $Time }
    }

    # These Do Not Show That The Hero Is Alive Again, So Its Death Is Told Beside Them
    Find-UnknownDecision -Match $Match -Player $Player -Time $Time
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
            $happenedAt = (Find-Subject -Decision $decision).HappenedAt
            $time = $happenedAt ? (& $happenedAt -Match $Match -Decision $decision) : $decision.Time
            $player = $null -ne $decision.Player ? $byNumber[$decision.Player] : $null
            $writer = $player ? $player.Label : $null -ne $decision.Team -and $WithTeams ? "The team brain of the $($teamNames[$decision.Team])" : $null

            if ($writer -and ($time -ge $From -or $lasting.Contains($decision)) -and $time -le $To) {
                $sentence = Get-DecisionSentence -Match $Match -Player $player -Decision $decision

                [pscustomobject] @{ Time = $time; Order = $happenedAt ? $noticed : $decided; Text = $sentence ? "$writer $sentence" : $null }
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

# Returns Who Did Most Of The Damage Of The Last Seconds, By The Kinds Of Attackers
function Get-KillerPhrase {
    param([object] $Damages)

    $byKind = @{}
    $Damages.GetEnumerator() | ForEach-Object { $byKind[(Get-AttackerKind $_.Name)] += $_.Value }
    $total = ($byKind.Values | Measure-Object -Sum).Sum

    return $total -gt 0 ? (Join-Words -Words @($byKind.Keys | Where-Object { $byKind[$_] -ge $total * $leastKillerShare } | Sort-Object)) : 'something the bot did not notice'
}

# Returns What The Death Of A Hero Is Blamed On, As A Part Of A Sentence About Many Deaths: What Speaks First Of All That The Bot Had Decided Last In This Life Of The Hero, With What The Table Of The Subjects Lacks Beside It, Because Nobody Knows Which Of Them Counts For More
function Get-DeathCause {
    param([object] $Match, [object] $Player, [long] $Time)

    $lastDeath = Find-LastDeath -Match $Match -Player $Player -Time $Time
    $lastDeathTime = $lastDeath ? $lastDeath.Time : -1
    $unknownChoices = @(Find-UnknownChoice -Match $Match -Player $Player -Time $Time)

    $causes = @(
        foreach ($name in $subjects.Keys | Where-Object { $subjects[$_].Blame } | Sort-Object { $subjects[$_].BlameRank ?? [int]::MaxValue } -Stable) {
            $decision = Find-Decision -Match $Match -PlayerNumber $Player.Number -Subject $name -Time $Time
            $cause = $decision -and $decision.Time -gt $lastDeathTime -and $decision -notin $unknownChoices ? (& $subjects[$name].Blame -Match $Match -Player $Player -Decision $decision -Time $Time) : $null

            if ($cause) {
                $cause
                break
            }
        }

        $unknownChoices | ForEach-Object { "after the decision ""$(Get-ChoiceKind $_.Choice)"" about ""$($_.Subject)"", which this tool does not know" }
        Find-UnknownDecision -Match $Match -Player $Player -Time $Time | ForEach-Object { "after a decision about ""$($_.Subject)"", which this tool does not know" }
    )

    return $causes ? $causes -join ', and ' : 'while the bot waited for creeps'
}

# Returns What A Summary Counts About A Lost Creep, Or Nothing If The Bot Took It Itself After All
function Get-CountedLoss {
    param([object] $Match, [object] $Player, [object] $Decision)

    $loss = Get-Loss -Match $Match -Player $Player -Decision $Decision

    if (-not $loss) {
        return
    }

    return @{
        Heading = $loss.Taker -eq 'teammate' ? $teammateHeading : $null
        Cause   = (Get-LossReason $loss).Cause
        # A Hit That Was Given Up, Or May Have Been, Would Not Have Come At All
        Late    = $loss.IsGivenUp -or $loss.Reason -eq 'unplanned' ? $null : [Math]::Max(0, $loss.Late)
        Details = [ordered] @{
            'Taken By'                     = @{ enemy = 'an enemy hero'; denier = 'an enemy hero with a deny'; teammate = 'a teammate'; tower = 'a tower'; creeps = 'other creeps'; unknown = 'somebody that the log does not tell' }[$loss.Taker]
            'What They Had Decided Before' = $intentions["$($loss.Plan)"] ?? (Find-Instead $loss.Plan).Intention ?? ($loss.Plan ? "something that this tool does not know: ""$($loss.Plan)""" : 'something that the log does not tell')
        }
    }
}

# Returns What A Summary Counts About The Death Of A Hero
function Get-CountedDeath {
    param([object] $Match, [object] $Player, [object] $Decision)

    $time = Get-MistakeTime -Match $Match -Decision $Decision
    $retreat = Get-Retreat -Match $Match -PlayerNumber $Player.Number -DeathTime $time
    $unknownChoice = Find-UnknownChoice -Match $Match -Player $Player -Time $time | Where-Object Subject -EQ 'health'
    $before = $unknownChoice ? "something that this tool does not know: ""$(Get-ChoiceKind $unknownChoice.Choice)""" : 'not to go home'

    if ($retreat) {
        $health = Get-Row -Text $retreat.Start.Text -Name 'health'
        $share = $health.Maximum ? [int] $health.Current / [int] $health.Maximum : 1
        $before = "$(Get-HealthPhrase $retreat.Start.Choice) with $($share -lt 0.25 ? 'less than a quarter' : $share -lt 0.5 ? 'a quarter to a half' : 'more than half') of their health left"
    }

    return @{
        Cause   = Get-DeathCause -Match $Match -Player $Player -Time $time
        Details = [ordered] @{
            'Killed By' = Get-KillerPhrase -Damages (Get-LastDamage -Match $Match -Decision $Decision)
            'Stunned Or Immobilised For At Least Half A Second Of Their Last Three Seconds' = (Get-HeldTime -Match $Match -PlayerNumber $Player.Number -From ($time - $lastMoments) -To $time) -ge $leastHeldTime
            'What They Had Decided Before' = $before
        }
    }
}

# Returns What A Summary Counts About Failures Of A Part Of The Brain
function Get-CountedFailure {
    param([object] $Decision)

    return @{
        Cause  = "in the part ""$(($Decision.Choice -split '#')[1])"": ""$(Get-ProblemPhrase $Decision)"""
        Number = [int] (Get-Field -Text $Decision.Text -Name 'count')
    }
}

# Returns A Mistake As A Row, With What A Summary Counts About It, When It Was, And Whose It Was, Or Nothing If It Went Well After All, Or At Another Time
function Get-Mistake {
    param([object] $Match, [object] $Player, [object] $Decision, [long] $From, [long] $To)

    $time = Get-MistakeTime -Match $Match -Decision $Decision

    if ($time -lt $From -or $time -gt $To) {
        return
    }

    $subject = Find-Subject -Decision $Decision
    $counted = & ($subject.Counted ?? $subjects.mistake.Counted) -Match $Match -Player $Player -Decision $Decision

    if ($counted) {
        return [pscustomobject] @{ Heading = $counted.Heading ?? $subject.Heading ?? $subjects.mistake.Heading; Cause = $counted.Cause; Number = $counted.Number ?? 1; Late = $counted.Late; Details = $counted.Details; Time = $time; Player = $Player; Match = $Match }
    }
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

# Returns The Lines That Tell What Went Wrong, The Commonest Cause First, Each With How Often It Happened, What Else Is Counted About It, And When It Was
function Get-MistakeSummary {
    param([object[]] $Mistakes, [int] $CauseLimit = [int]::MaxValue, [int] $TimeLimit = 12, [switch] $Short)

    $matchCount = @($Mistakes.Match.Name | Select-Object -Unique).Count

    foreach ($heading in @($subjects.Values.Heading; $Mistakes.Heading) | Where-Object { $_ -and $_ -ne $teammateHeading } | Select-Object -Unique) {
        $rows = @($Mistakes | Where-Object { $_ -and $_.Heading -eq $heading })

        if ($rows.Count -eq 0) {
            if ($heading -ne $subjects.mistake.Heading) {
                "${heading}: None"
            }

            continue
        }

        "${heading}: $(($rows | Measure-Object Number -Sum).Sum)"
        $causes = @($rows | Group-Object Cause | Sort-Object @{ Expression = { ($_.Group | Measure-Object Number -Sum).Sum }; Descending = $true }, Name)

        foreach ($cause in $causes | Select-Object -First $CauseLimit) {
            $lates = @($cause.Group.Late | Where-Object { $null -ne $_ } | Sort-Object)
            $middle = $lates.Count -gt 0 ? $lates[$lates.Count -shr 1] : 0
            "    $(($cause.Group | Measure-Object Number -Sum).Sum): $($cause.Name)$($middle -gt 0 ? " (half of the bots' own hits would have landed at least $(Format-Seconds $middle -Exact) after the creep died)" : '')"

            if ($Short) {
                continue
            }

            foreach ($name in $cause.Group.Details.Keys | Select-Object -Unique) {
                $details = @($cause.Group | ForEach-Object { $_.Details[$name] } | Where-Object { $null -ne $_ })
                "        ${name}: $($details[0] -is [bool] ? "$(@($details -eq $true).Count) of $($cause.Count)" : (Join-Counts $details))"
            }

            $times = $cause.Group | Select-Object -First $TimeLimit | Group-Object { "$($matchCount -gt 1 ? "$($_.Match.Name), " : '')$($_.Player.Label)" } | ForEach-Object { "$($_.Name) At $(($_.Group | ForEach-Object { ConvertTo-MatchClock $_.Time }) -join ', ')" }
            "        When: $($times -join '; ')$($cause.Count -gt $TimeLimit ? "; And $($cause.Count - $TimeLimit) More" : '')"
        }

        if ($causes.Count -gt $CauseLimit) {
            "    $((($causes | Select-Object -Skip $CauseLimit).Group | Measure-Object Number -Sum).Sum): for other reasons"
        }
    }

    $teammateCount = @($Mistakes | Where-Object { $_ -and $_.Heading -eq $teammateHeading }).Count

    if ($teammateCount -gt 0) {
        "${teammateHeading}: $teammateCount"
    }
}

# Whoever Loads This Module Also Gets What It Loads Itself
Export-ModuleMember -Function * -Variable lastSeconds, subjects, valueNames
