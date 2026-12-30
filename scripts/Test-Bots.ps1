# Plays Short Matches On Match Servers Without A Client, In Which The Checks In "tests/checks" Run, And Prints Whether Each Of Them Passed

#Requires -Version 7.0

[CmdletBinding(DefaultParameterSetName = 'Checks')]
param(
    [Parameter(Mandatory)] [string] $MatchServerPath,
    # Without A Name, Every Check Runs
    [Parameter(ParameterSetName = 'Checks')] [string] $Check,
    # Plays A Scene Of A Match Instead, Which "Explain-Bot-Match.ps1" Has Written, And Compares What The Bot Decides With What It Decided Then
    [Parameter(Mandatory, ParameterSetName = 'Scene')] [string] $ScenePath,
    # How Often The Scene Is Played, Since The Same Brain Can Decide It Differently Each Time
    [Parameter(ParameterSetName = 'Scene')] [ValidateRange('Positive')] [int] $PlayCount = 5,
    # Plays The Checks In A Random Order, Which Shows Whether One Of Them Depends On Those Before It
    [Parameter(ParameterSetName = 'Checks')] [switch] $Shuffle,
    # Plays The Random Order Again That Had This Number, With As Many Checks In Each Match As Then
    [Parameter(ParameterSetName = 'Checks')] [ValidateRange('NonNegative')] [int] $Seed,
    # How Many Checks Share A Match At Most, Since Several Match Servers Can Share Many Matches, But Not One Match, And An Error In A Match Ends It For All Of Its Checks
    [Parameter(ParameterSetName = 'Checks')] [ValidateRange('Positive')] [int] $ChecksPerMatch = 50,
    # A Match Server Keeps One Processor Core Busy
    [ValidateRange('Positive')] [int] $Parallel = [Math]::Clamp([Environment]::ProcessorCount -shr 1, 1, 4),
    # Each Match Server That Runs At The Same Time Takes Two Ports From Here On, One For The Game And One For Voice, So Two Runs At The Same Time Need Different Ones
    [ValidateRange(1024, 65534)] [int] $StartPort = 25000,
    # The Longest Time That A Match May Take, By The Clock Of This Computer
    [ValidateRange('Positive')] [int] $TimeLimitSeconds = 300
)

$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'Match-Server.psm1') -Scope Local -Force
Import-Module (Join-Path $PSScriptRoot 'Match-Scenes.psm1') -Scope Local -Force

# The Check That Plays Scenes
$sceneCheckName = 'Scene_Is_Decided_As_In_Its_Match'

# The Match Of Every Check That Names None Of Its Own, Between Two Bots With The Same Hero, So That Nothing Can Be Shared Without Being Noticed
$usualSettings = 'map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5'

# Returns The Checks In The Files, With A Row For Each Match That A Check Needs
# A Check Is A Function In The Table "checks", And Each "Match" Comment Above It Holds The Settings Of A Match, As "sv_botAutoMatchSettings" Takes Them; With "Match From Its Beginning", No Other Check Comes Before It In That Match, And With "Match At Its End", Only Others Of That Kind Come After It
# A Check That Is Written In Any Other Form Is Missed Here, And Reported By "brain_check.lua"
function Get-Check {
    $files = @{}

    foreach ($file in $checkFiles) {
        $matchSettings = [ordered] @{}

        # The Empty Line That Is Added Shows A "Match" Comment At The End Of The File To Belong To No Check
        foreach ($line in @(Get-Content -LiteralPath $file.FullName) + '') {
            if ($line -match '^\s*--\s*Match(?: (?<part>From Its Beginning|At Its End))?:\s*(?<settings>\w+:.*)') {
                # Settings That Differ Only In Their Spaces Are Those Of The Same Match
                $settings = $Matches['settings'].Trim() -replace '\s+', ' '

                if ($matchSettings.Contains($settings)) {
                    throw "Two ""Match"" Comments Above One Check In ""$($file.Name)"" Name The Same Match: ""$settings"""
                }

                $matchSettings[$settings] = "$($Matches['part'])"
            }

            # Otherwise The Check Would Run In The Usual Match, And Nobody Would Notice
            elseif ($line -match '^\s*--\s*Match\b.*(?:\bmap:|:\s*$)') {
                throw "A ""Match"" Comment In ""$($file.Name)"" Is Not Written Like ""Match:"", ""Match From Its Beginning:"", Or ""Match At Its End:"" With The Settings Behind It: ""$($line.Trim())"""
            }

            elseif ($line -cmatch '^function checks\.(\w+)\(') {
                $name = $Matches[1]

                if ($files.ContainsKey($name)) {
                    throw "Two Checks Are Named ""$name"", In ""$($files[$name])"" And In ""$($file.Name)"""
                }

                $files[$name] = $file.Name

                if ($matchSettings.Count -eq 0) {
                    $matchSettings[$usualSettings] = ''
                }

                foreach ($settings in $matchSettings.Keys) {
                    [pscustomobject] @{ Name = $name; Settings = $settings; Part = $matchSettings[$settings] }
                }

                $matchSettings.Clear()
            }

            elseif ($matchSettings.Count -gt 0 -and $line -notmatch '^--') {
                throw "A ""Match"" Comment In ""$($file.Name)"" Does Not Stand Directly Above A Check: ""$(@($matchSettings.Keys)[-1])"""
            }
        }
    }
}

# Returns What Is Wrong With The Files Of The Brain, Where Only "levels.lua" May Know What A Level Means
# The One Line In "brain.lua" That Hands The Level Over Is Allowed, And It Has To Be There
function Get-LevelProblem {
    $handOver = '^\s*object\.levels\.Set\(variables and variables\.nDifficulty\)\s*$'
    $handOvers = 0

    foreach ($file in Get-ChildItem -LiteralPath $brainFolder -File -Recurse -Filter '*.lua') {
        if ($file.Name -eq 'levels.lua') {
            continue
        }

        $lineNumber = 0

        foreach ($line in Get-Content -LiteralPath $file.FullName) {
            $lineNumber++

            if ($file.Name -eq 'brain.lua' -and $line -match $handOver) {
                $handOvers++
            }

            elseif ($line -match 'difficulty|\blevels\s*\.\s*Set\b|\bspreads\b|\bGetActCount\b') {
                "$($file.Name):${lineNumber}: only ""levels.lua"" may know what a level means"
            }
        }
    }

    if ($handOvers -ne 1) {
        "brain.lua hands the level over $handOvers times, and should do so once, in one line"
    }
}

# Returns Where A File Of The Brain Does More With The Journal Than To Tell It Something, Since No Bot May Go By What Is Written Down About It
function Get-JournalProblem {
    foreach ($file in Get-ChildItem -LiteralPath $brainFolder -File -Recurse -Filter '*.lua' | Where-Object Name -NotLike 'journal*.lua') {
        $lineNumber = 0

        foreach ($line in Get-Content -LiteralPath $file.FullName) {
            $lineNumber++

            if ($line -cmatch '\bjournal\b' -and $line -cnotmatch '^\s*(?:object\.journal\.\w+\(.*\)|runfile ''/bots/brain/journal\.lua'')$') {
                "$($file.Name):${lineNumber}: the brain may only tell the journal something, on a line of its own"
            }
        }
    }
}

# Returns Where A File Of The Brain Gives The Hero An Order Itself, Since "orders.lua" Has To Count Every One For Whoever Waits For An Order To Be Carried Out
function Get-OrderProblem {
    foreach ($file in Get-ChildItem -LiteralPath $brainFolder -File -Recurse -Filter '*.lua' | Where-Object Name -NE 'orders.lua') {
        $lineNumber = 0

        foreach ($line in Get-Content -LiteralPath $file.FullName) {
            $lineNumber++

            if ($line -cmatch '[:.]Order|\bobject\s*\[') {
                "$($file.Name):${lineNumber}: only ""orders.lua"" may give the hero an order"
            }
        }
    }
}

# Returns Where A File Of The Brain Uses What Any Script Of A Match Could, But No Player Can: Changing The Match With "Testing", And The Match Server With Its Commands And Settings
function Get-FairnessProblem {
    foreach ($file in Get-ChildItem -LiteralPath $brainFolder -File -Recurse -Filter '*.lua') {
        $lineNumber = 0

        foreach ($line in Get-Content -LiteralPath $file.FullName) {
            $lineNumber++

            if ($line -cmatch '\b(?:Testing|Cmd|Exec|Cvar)\b') {
                "$($file.Name):${lineNumber}: the brain may not use ""$($Matches[0])"", since no player could"
            }
        }
    }
}

# Returns Where "Explain-Bot-Match.ps1" Tells A Part Of A Match Otherwise Than The Sentences And Counts Beside Its Logs, Which Were Written By Hand From What The Brain Weighs
function Get-ExplanationProblem {
    foreach ($file in Get-ChildItem -LiteralPath $explanationsFolder -Filter '*.txt') {
        # A Time In The Name Is The One From Which On The Match Is Told, Such As "3-25" For 3:25, Or The One Of A Scene, With The Hero Behind It
        $name, $kind, $time, $hero = $file.BaseName -split '\.'
        $time = $time -replace '-', ':'
        # A Summary Can Also Count All Logs Of A Folder
        $logPath = $name -eq 'all' ? $explanationsFolder : (Join-Path $explanationsFolder "$name.bots.log")
        $expected = @(Get-Content -LiteralPath $file.FullName)

        if ($kind -eq 'scene') {
            try {
                $match = Read-BotMatch -LogPath $logPath
                # What Follows The Comments At The Beginning Is For The Match Server
                $told = @(Get-Scene -Match $match -Player (Find-Player -Match $match -Name $hero) -Time (ConvertFrom-MatchClock $time) | Where-Object { $_.StartsWith('-- ') })
            }

            catch {
                $told = @($_.Exception.Message)
            }
        }

        else {
            $options = @($time ? '-From', $time : @()) + @($kind -eq 'summary' ? '-Summary' : @())
            # The Tool Loads Its Modules Anew, Which Would Take Their Functions Away From This Script
            # It Also Colours Its Warnings
            $told = @(pwsh -NoProfile -File (Join-Path $PSScriptRoot 'Explain-Bot-Match.ps1') -LogPath $logPath @options | ForEach-Object { $_ -replace '\e\[[\d;]*m' })
        }

        # After A Line That Is Missing Or Too Many, All Others Would Differ As Well
        for ($index = 0; $index -lt [Math]::Max($expected.Count, $told.Count); $index++) {
            if ($told[$index] -cne $expected[$index]) {
                "$($file.Name):$($index + 1): expected ""$($expected[$index])"", got ""$($told[$index])"""
                break
            }
        }
    }
}

# Returns What The Readme Says That The Lines Of The Bots Hold, By What They Are About: Their Fields In Their Order, Each With The Names Of Its Values; "Before" And "Behind" Are Those That Any Line Can Have Around Its Own
function Get-LogDescription {
    $description = @{}
    $list = [regex]::Match((Get-Content -LiteralPath $readmePath -Raw), '(?ms)^### What The Lines Of The Log Hold\r?$(.*?)^#').Groups[1].Value

    switch -Regex ($list -split '\r?\n') {
        '^- \*\*(?:`([\w ]+)[^`]*`|(Before|Behind) .*)\*\*' {
            $fields = [System.Collections.Generic.List[object]]::new()
            $description[$Matches[1] ?? $Matches[2]] = $fields
        }

        '^  - `([^`:]+):([^`;|]*)' {
            # A Unit Of A Picture Stands Behind The Number Of Its Name
            $values = [regex]::Matches(($Matches[2] -replace '^.*=', ''), '<([^>]+)>') | ForEach-Object { $_.Groups[1].Value -replace ' ', '' }
            $fields.Add([pscustomobject] @{ Name = $Matches[1]; Values = @($values) })
        }
    }

    return $description
}

# Returns What A Line That A Bot Wrote Holds Although Its Description Does Not, If Anything; What Lines Of Another Kind Hold Is Up To Whoever Writes Them
function Get-LineProblem {
    param([string] $Line)

    if ($Line -cnotmatch '^DECISION time:\d+ player:\d+ hero:"[^"]*" (?<text>(?<subject>\w+) (?<choice>[^ #]*).*)$') {
        return
    }

    $text, $own = $Matches.text, ($logDescription["$($Matches.subject) $($Matches.choice)"] ?? $logDescription[$Matches.subject])

    # The Names Of The Heroes Are Fields That Nobody Can List
    if (-not $own -or $own.Name -contains '<type>') {
        return
    }

    $fields = @($logDescription.Before; $own; $logDescription.Behind)
    $next = 0

    foreach ($word in $text -split ' ' | Select-Object -Skip 1) {
        # Each Picture Of A Line Has The Same Fields Again
        if ($word -eq '/') {
            $next = 0
        }

        $name, $values = $word -split ':', 2

        if ($null -eq $values) {
            continue
        }

        while ($next -lt $fields.Count -and $fields[$next].Name -cne $name) {
            $next++
        }

        if ($next -eq $fields.Count) {
            return "the readme has no field ""$name"" at this place of ""$text"""
        }

        foreach ($row in $values -split '[;|]') {
            if (($row -split '[,/]').Count -gt [Math]::Max(1, $fields[$next].Values.Count)) {
                return "the readme has fewer values for the field ""$name"" than ""$row"" in ""$text"""
            }
        }
    }
}

# Returns Where The Readme Describes The Log Of The Bots Otherwise Than The Brain Writes It, Or Than The Tools Read It
# What Goes Unnoticed Here Is A Field That Is Written Into The Wrong Line, A Value That Is Read From The Wrong Field, And A Choice That The Brain Puts Together Somewhere Else Than In The Call Of "Note", Or In The Function Around It
function Get-LogProblem {
    $readme = Get-Content -LiteralPath $readmePath -Raw
    $choicesBySubject = @{}
    $described = @($logDescription.Values | ForEach-Object { $_ })
    $texts = [System.Collections.Generic.List[string]]::new()

    # The Brain Puts The Names Of These Fields Together, Or Writes Them Into Several Lines With The Same Text, So These Texts Have To Be There
    $textsByField = @{ 'here' = 'here'; 'here-damage' = 'here', '-damage:'; 'there' = 'there'; 'there-damage' = 'there', '-damage:'; 'errors' = ' errors:' }

    # One Line Writes These Fields In Two Places, So They Take One Text More Than They Have Descriptions
    $fieldsWithTwoTexts = 'at', 'refused'

    # A Scene Is The Only Thing That A Check Writes Down For The Tools
    foreach ($file in @(Get-ChildItem -LiteralPath $brainFolder -File -Recurse -Filter '*.lua') + (Get-Item -LiteralPath (Join-Path $checksFolder 'scene.lua'))) {
        $script = Get-Content -LiteralPath $file.FullName -Raw

        # An Apostrophe In A Comment Begins No Text
        foreach ($text in [regex]::Matches($script, '--[^\n]*|(["''])((?:(?!\1)[^\\\n]|\\.)*)\1') | ForEach-Object { $_.Groups[2].Value }) {
            $texts.Add($text)

            foreach ($name in [regex]::Matches($text, '(?:^| )(-?[A-Za-z][\w-]*):(?! )') | ForEach-Object { $_.Groups[1].Value }) {
                if (-not ($described.Name -clike ($name.StartsWith('-') ? "*$name" : $name))) {
                    "$($file.Name): the readme does not describe the field ""$name"", which is written there"
                }
            }
        }

        foreach ($call in [regex]::Matches($script, '\b(Note|Tell|LogDecision)\(["'']([A-Za-z]+)(?:["''], (?<choice>(?:[^,()]|\((?:[^()]|\([^()]*\))*\))+))?')) {
            $subject = "$($call.Groups[1].Value -eq 'Tell' ? 'mistake ' : '')$($call.Groups[2].Value)"

            if (-not ($logDescription.Keys -cmatch "^$subject( |$)")) {
                "$($file.Name): the readme does not describe the lines about ""$subject"", which are written there"
            }

            if ($call.Groups[1].Value -ne 'Note') {
                continue
            }

            $choice = $call.Groups['choice'].Value

            # A Choice That Is Needed Twice Stands In A Variable
            if ($choice -match '^\w+$') {
                $choice = [regex]::Matches(($script.Substring(0, $call.Index) -replace '(?s)^.*\bfunction '), "\b$choice = .*") -join ' '
            }

            # What Something Is Compared With Is No Choice
            foreach ($word in [regex]::Matches($choice, '(?<![=~]= )(["''])(\w+)#?\1') | ForEach-Object { $_.Groups[2].Value }) {
                $choicesBySubject[$subject] += @($word)

                if ($readme -cnotmatch "(?m)^- \*\*``$subject``\*\*.*``$word[``#]") {
                    "$($file.Name): the readme does not describe the choice ""$word"" about ""$subject"", which is written there"
                }
            }
        }
    }

    # Each Kind Of Mistake Has An Entry Of Its Own
    foreach ($subject in $logDescription.Keys -cmatch '^[a-z]' -replace '^(?!mistake )(\w+) .*', '$1' | Select-Object -Unique) {
        if (-not $subjects.Contains($subject)) {
            "Match-Story.psm1: the table of the subjects lacks ""$subject"", which the readme describes"
        }
    }

    # Otherwise A Death After A New Choice Would Be Blamed On Something Else
    foreach ($subject in $subjects.Keys | Where-Object { $subjects[$_].Blame }) {
        $known, $written = @($subjects[$subject].Choices), @($choicesBySubject[$subject]) | ForEach-Object { ($_ | Sort-Object -Unique -CaseSensitive) -join ', ' }

        if ($known -cne $written) {
            "Match-Story.psm1: the choices about ""$subject"" are ""$known"" in the table of the subjects, and ""$written"" in the brain"
        }
    }

    # The Match Server Writes Some Lines Itself; A Field Of The Same Name In Another Line Has A Text Of Its Own
    foreach ($field in $logDescription.Keys -cnotlike 'DECISION*' | ForEach-Object { $logDescription[$_].Name } | Where-Object { $_ -ne '<type>' } | Group-Object -CaseSensitive) {
        $parts = $textsByField[$field.Name]
        $count = $parts ? (($parts | Where-Object { $_ -cnotin $texts }) ? 0 : $field.Count) : @($texts -cmatch "(?:^| )$($field.Name):(?! )").Count
        $neededCount = $field.Count + ($field.Name -cin $fieldsWithTwoTexts ? 1 : 0)

        if ($count -lt $neededCount) {
            "readme.md: the field ""$($field.Name)"" is described $(Format-Count $field.Count), so the brain has to write it $(Format-Count $neededCount), but writes it $(Format-Count $count)"
        }
    }

    foreach ($name in @($valueNames.Keys) + @($described | Where-Object { $_.Values.Count -gt 1 } | ForEach-Object Name) | Select-Object -Unique) {
        $names = @($described | Where-Object { $_.Name -ceq $name -and $_.Values.Count -gt 1 } | ForEach-Object { $_.Values -join ', ' } | Select-Object -Unique) -join '; '

        if ($names -ne ($valueNames[$name] -join ', ')) {
            "Match-Logs.psm1: the values of the field ""$name"" are ""$($valueNames[$name] -join ', ')"" there, and ""$names"" in the readme"
        }
    }

    $scripts = Get-Item -Path (Join-Path $PSScriptRoot 'Match-*.psm1') -Exclude 'Match-Server.psm1' | ForEach-Object { [System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref] $null, [ref] $null) }
    # What These Files Read From Anything Is The Value Of A Field, Something That Stands In One Of Their Own Tables, Or One Of The Following
    $known = @($valueNames.Values | ForEach-Object { $_ }) + $scripts.FindAll({ $args[0] -is [System.Management.Automation.Language.HashtableAst] }, $true).KeyValuePairs.Item1.Value + 'Count', 'FullName', 'Group', 'Groups', 'Keys', 'ProviderPath', 'Success', 'Sum', 'Value', 'Values'

    foreach ($script in $scripts) {
        $name = Split-Path $script.Extent.File -Leaf

        foreach ($member in $script.FindAll({ $args[0].GetType().Name -eq 'MemberExpressionAst' -and -not $args[0].Static -and $args[0].Member -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true).Member | Where-Object Value -NotIn $known) {
            "${name}:$($member.Extent.StartLineNumber): nothing has a value named ""$($member.Value)"", which is read there"
        }

        # A Function That Reads A Field For Another One Is Given Its Name
        foreach ($field in [regex]::Matches($script.Extent.Text, '-Text (?:(?!-Text )[^\n])*? -Name (?!\$Name\b)([^\s)]+)') | ForEach-Object { $_.Groups[1].Value.Trim("'") }) {
            if ($field -cnotin $described.Name) {
                "${name}: the readme does not describe the field ""$field"", which is read there"
            }
        }
    }

    foreach ($file in Get-ChildItem -LiteralPath $explanationsFolder -File -Filter '*.bots.log' | Where-Object Name -NE 'damaged.bots.log') {
        Get-Content -LiteralPath $file.FullName | ForEach-Object { Get-LineProblem $_ } | ForEach-Object { "$($file.Name): $_" }
    }
}

# Returns Where The Tools Do Not Go By An Entry In The Table Of The Subjects, Since Whoever Adds A Subject Should Have To Look Nowhere Else; The Entries Are About A Subject And A Kind Of Mistake That No Bot Knows, And The Files Beside Their Log Say What Is Told Without Them
function Get-SubjectProblem {
    $match = Read-BotMatch -LogPath (Join-Path $explanationsFolder 'invented.bots.log')
    $players = @(Find-Player -Match $match)
    $everything = @{ Match = $match; Players = $players; From = 0; To = [long]::MaxValue }

    # Those Files Say Nothing About What A Played Scene Tells
    if ((Get-SceneOutcome -Match $match).Sentences -cnotcontains 'It writes: dance swing') {
        'a played scene leaves out a subject that the table lacks'
    }

    $subjects.dance = @{
        Tell      = { 'dances.' }
        Holds     = { $true }
        Blame     = { 'while the bot danced' }
        BlameRank = 0
        Instead   = @{ Word = 'dance'; Intention = 'dancing'; Sentence = 'It danced instead.'; Cause = 'because the bot danced' }
        Scene     = 'Told'
    }

    $subjects['mistake stumble'] = @{
        Tell    = { 'stumbles.' }
        Heading = 'Stumbles'
        Counted = { @{ Cause = 'because the bot did not look'; Details = @{ 'What They Stumbled Over' = 'a creep' } } }
    }

    try {
        $summary = Get-MistakeSummary -Mistakes @(Get-Mistakes @everything)

        $places = @(
            @{ Name = 'the story'; Told = Get-MatchStory @everything; Expected = '0:08  Glacius (Legion) dances. [It has 590 of 600 health]' }
            @{ Name = 'the story of a lost creep'; Told = Get-MatchStory @everything; Expected = '0:22  Glacius (Legion) loses the Hellbourne melee creep, which was worth 107 gold to it, to the Legion melee creep. It danced instead.' }
            @{ Name = 'what still holds at a time'; Told = Get-MatchStory -Match $match -Players $players -From 45000 -To 45000; Expected = '0:01  Magmus (Hellbourne) dances. [It has 600 of 600 health]' }
            @{ Name = 'the causes of deaths'; Told = $summary; Expected = '    3: while the bot danced' }
            @{ Name = 'the causes of lost creeps'; Told = $summary; Expected = '    2: because the bot danced' }
            @{ Name = 'what the bots had decided before'; Told = $summary; Expected = '        What They Had Decided Before: dancing (twice)' }
            @{ Name = 'the story of a mistake'; Told = Get-MatchStory @everything; Expected = '0:18  Glacius (Legion) stumbles. [It has 600 of 600 health]' }
            @{ Name = 'the count of a mistake'; Told = $summary; Expected = 'Stumbles: 1' }
            @{ Name = 'the causes of a mistake'; Told = $summary; Expected = '    1: because the bot did not look' }
            @{ Name = 'what else is counted about a mistake'; Told = $summary; Expected = '        What They Stumbled Over: a creep (once)' }
            @{ Name = 'a mistake after a scene'; Told = Get-Scene -Match $match -Player $players[0] -Time 10000; Expected = '--     8.0 seconds later, it stumbles.' }
            @{ Name = 'a scene'; Told = Get-Scene -Match $match -Player $players[0] -Time 10000; Expected = '--     At 0:08: It dances. [It has 590 of 600 health]' }
            @{ Name = 'a played scene'; Told = (Get-SceneOutcome -Match $match).Sentences; Expected = 'It dances.' }
        )

        # An Entry Needs Only What It Has Something To Say About
        $subjects.dance = @{ Scene = 'Told' }
        $places += @{ Name = 'a scene without anything else in it'; Told = Get-Scene -Match $match -Player $players[0] -Time 10000; Expected = '-- What It Had Decided:' }

        # A Heading Can Also Come From "Counted" Alone
        $subjects['mistake stumble'].Counted = { @{ Heading = 'Falls'; Cause = 'because the bot did not look' } }
        $places += @{ Name = 'a heading that stands in no entry'; Told = Get-MistakeSummary -Mistakes @(Get-Mistakes @everything); Expected = 'Falls: 1' }
    }

    finally {
        $subjects.Remove('dance')
        $subjects.Remove('mistake stumble')
    }

    foreach ($place in $places | Where-Object { $_.Told -cnotcontains $_.Expected }) {
        "one entry in the table of the subjects is not enough for $($place.Name), which should have the line ""$($place.Expected)"""
    }
}

# Returns What The Checks Of A Match Reported, And What Else Went Wrong In It, Or Nothing While The Match Has To Go On
function Get-MatchResult {
    param([object] $Server)

    # Asked Before The Log Is Read, So That Nothing That A Server Wrote Before It Exited Is Missed
    $hasExited = $Server.Process.HasExited
    $console = Read-ServerLog -LogsPath $Server.LogsPath -Filter 'Slave*.log'

    $reports = foreach ($name in $Server.Checks) {
        $report = [regex]::Match($console, "BOT CHECK (?<duration>\d+) (?:(?<passed>PASS) $name|FAIL ${name}: (?<reason>.*?))\r?\n")

        [pscustomobject] @{
            Name        = $name
            HasReported = $report.Success
            HasPassed   = $report.Groups['passed'].Success
            Reason      = $report.Success ? $report.Groups['reason'].Value : 'It Never Reported'
            # In Seconds Of The Match
            Duration    = $report.Success ? [int] $report.Groups['duration'].Value / 1000 : 0
        }
    }

    $problems = @(
        Get-ScriptError -Console $console
        [regex]::Matches($console, 'Invalid bot name: (.*?)\r?\n') | ForEach-Object { "This Match Server Has No Bot Named ""$($_.Groups[1].Value)""" }
    )

    if (-not $problems -and $reports.HasReported -contains $false) {
        if ($hasExited) {
            $problems = @("The Match Server Exited With The Code $($Server.Process.ExitCode)")
        }

        elseif ($Server.Clock.Elapsed.TotalSeconds -ge $TimeLimitSeconds) {
            $problems = @("The Match Reached Its Limit Of $TimeLimitSeconds Seconds, Which ""-TimeLimitSeconds"" Sets")
        }

        else {
            return
        }
    }

    return [pscustomobject] @{ Reports = $reports; Problems = @($problems | Select-Object -Unique) }
}

$executablePath = Find-MatchServer -MatchServerPath $MatchServerPath
$checksFolder = Join-Path $PSScriptRoot '..' 'tests' 'checks'
$checkFiles = Get-ChildItem -LiteralPath $checksFolder -File -Recurse -Filter '*.lua'
$brainFolder = Join-Path $PSScriptRoot '..' 'source' 'bots' 'brain'
$explanationsFolder = Join-Path $PSScriptRoot '..' 'tests' 'explanations'
$readmePath = Join-Path $PSScriptRoot '..' 'readme.md'
$checks = @(Get-Check)
$chosenChecks = @($Check ? ($checks | Where-Object Name -eq $Check) : $checks)

if ($ScenePath) {
    $scene = Get-Content -LiteralPath $ScenePath -Raw
    $Check = $sceneCheckName
    $chosenChecks = @([pscustomobject] @{ Name = $sceneCheckName; Settings = Get-SceneSettings -Text $scene -DefinitionsPath (Join-Path $PSScriptRoot '..' 'tests' 'definitions'); Part = '' })
}

# These Checks Read Files Instead Of Playing A Match, Since A Script In A Match Cannot List A Folder
$fileChecks = [ordered] @{
    No_Other_File_Knows_A_Level                          = 'Get-LevelProblem'
    No_Other_File_Reads_The_Journal                      = 'Get-JournalProblem'
    No_Other_File_Gives_An_Order                         = 'Get-OrderProblem'
    Brain_Uses_Neither_Testing_Nor_Commands_Nor_Settings = 'Get-FairnessProblem'
    Match_Is_Explained_With_The_Reasons_Of_The_Bots      = 'Get-ExplanationProblem'
    Log_Is_Written_And_Read_As_Described                 = 'Get-LogProblem'
    One_Entry_Makes_A_Subject_Known_Everywhere           = 'Get-SubjectProblem'
}
$chosenFileChecks = @($fileChecks.Keys | Where-Object { -not $Check -or $_ -eq $Check })

if (-not $chosenChecks -and -not $chosenFileChecks) {
    throw $Check ? "There Is No Check Named ""$Check"" In ""tests/checks""" : 'There Is No Check In "tests/checks"'
}

if ($PSBoundParameters.ContainsKey('Seed')) {
    $Shuffle = $true
}

elseif ($Shuffle) {
    $Seed = Get-Random -Maximum 1000000
}

if ($Shuffle) {
    $random = [System.Random]::new($Seed)
    $chosenChecks = @($chosenChecks | Sort-Object { $random.Next() })
}

# The Checks That Need The Same Match Run In It One After Another, But A Match Has Only One Beginning, And What Spoils It For Others Comes Last
$groups = @(foreach ($group in $chosenChecks | Group-Object Settings) {
    $openers = @($group.Group | Where-Object Part -eq 'From Its Beginning')
    $others = @($group.Group | Where-Object Part -ne 'From Its Beginning' | Sort-Object { $_.Part -eq 'At Its End' } -Stable)

    while ($openers.Count + $others.Count -gt 0) {
        $matchChecks = @($openers | Select-Object -First 1)
        $matchChecks += @($others | Select-Object -First ($ChecksPerMatch - $matchChecks.Count))
        $openers = @($openers | Select-Object -Skip 1)
        $others = @($others | Where-Object { $_ -notin $matchChecks })

        [pscustomobject] @{ Settings = $group.Name; Checks = @($matchChecks.Name) }
    }
})

if (@($groups | ForEach-Object Checks).Count -ne $chosenChecks.Count) {
    throw 'Not Every Chosen Check Has Got A Match, Which Is A Mistake Of This Tool'
}

if ($ScenePath) {
    $groups = $groups * $PlayCount
}

# A Long Match That Begins Last Would Keep One Match Server Busy While The Others Have Nothing Left To Do
$groups = @($groups | Sort-Object { $_.Checks.Count } -Descending -Stable)

# Less Than A Match Has Otherwise Before Its First Wave, And Enough To Prepare A Check
$preMatchSeconds = 20

$copyScript = Join-Path $PSScriptRoot 'Copy-Bots-To-Match-Server.ps1'
# Two Runs Can Start In The Same Second, But Not In The Same Process
$serversFolder = Join-Path ([System.IO.Path]::GetTempPath()) "bot-checks-$(Get-Date -Format 'yyyyMMdd-HHmmss')-$PID"
$servers = [System.Collections.Generic.List[object]]::new()
$outcomes = [System.Collections.Generic.List[object]]::new()
$allReports = [System.Collections.Generic.List[object]]::new()
$logDescription = Get-LogDescription
$failures = [System.Collections.Generic.List[string]]::new()
$filePassCount = 0
$nextMatch = 1

if ($chosenFileChecks) {
    Write-Output 'The Files'
}

foreach ($name in $chosenFileChecks) {
    $problems = @(& $fileChecks[$name] | ForEach-Object { "    FAIL ${name}: $_" })
    $problems | ForEach-Object { $failures.Add($_) }
    $filePassCount += $problems.Count -eq 0 ? 1 : 0
    $problems.Count -eq 0 ? "    PASS $name" : $problems
}

# Only A Check Of The Files Was Asked For, So No Match Server Has To Be Touched
if ($groups.Count -eq 0) {
    exit ($failures.Count -gt 0 ? 1 : 0)
}

if ($Shuffle) {
    Write-Output "The Order Is Random, And ""-Seed $Seed -ChecksPerMatch $ChecksPerMatch"" Plays It Again"
}

# A Folder That Somebody Else Put There Ends The Run Here, Before Anything Has To Be Taken Away Again
& $copyScript -MatchServerPath $MatchServerPath -Remove | Out-Null

try {
    & $copyScript -MatchServerPath $MatchServerPath -IncludeTests | Out-Null

    while ($nextMatch -le $groups.Count -or $servers.Count -gt 0) {
        while ($nextMatch -le $groups.Count -and $servers.Count -lt $Parallel) {
            $server = [pscustomobject] @{
                Port     = Get-NextPort -StartPort $StartPort -Servers $servers
                Settings = $groups[$nextMatch - 1].Settings
                Checks   = $groups[$nextMatch - 1].Checks
                Process  = $null
                LogsPath = $null
                Clock    = [System.Diagnostics.Stopwatch]::StartNew()
            }

            $userPath = Join-Path $serversFolder "match-$nextMatch"
            $scriptFolder = New-Item -ItemType Directory -Path (Join-Path $userPath 'server')

            # "brain_check.lua" Runs This Script; Every File Is Loaded In Every Match, So That No Check That Was Missed In One Goes Unnoticed
            Set-Content -LiteralPath (Join-Path $scriptFolder 'chosen_checks.lua') -Value @(
                "object.foundChecks = { $(($checks.Name | Select-Object -Unique | ForEach-Object { "$_ = true" }) -join ', ') }"
                "object.chosenChecks = { '$($server.Checks -join "', '")' }"
                $ScenePath ? $scene : $null
                $checkFiles.FullName | ForEach-Object { "runfile '/bots/checks/$([System.IO.Path]::GetRelativePath($checksFolder, $_).Replace('\', '/'))'" }
            )

            $servers.Add($server)
            Start-MatchServer -Server $server -ExecutablePath $executablePath -UserPath $userPath -Settings $server.Settings -LimitSeconds $TimeLimitSeconds -Commands @(
                'set bot_checkScript ~/chosen_checks.lua'
                # Only The Checks That See A Match Begin Need Some Time Before That, And All Others Would Wait For It
                "set sv_preMatchTime $(1000 * $preMatchSeconds)"
            )
            $nextMatch++
        }

        Start-Sleep -Milliseconds 500

        foreach ($server in @($servers)) {
            $result = Get-MatchResult -Server $server

            if (-not $result) {
                continue
            }

            Stop-MatchServer -Server $server
            $servers.Remove($server) | Out-Null
            $botsLog = Get-ChildItem -LiteralPath $server.LogsPath -Filter '*.bots.log' -ErrorAction Ignore

            $lines = @(
                $result.Reports | ForEach-Object { $_.HasPassed ? "    PASS $($_.Name)" : "    FAIL $($_.Name): $($_.Reason)" }
                $result.Problems | ForEach-Object { "    ERROR $_" }
                # One Line Shows What Is Wrong With All Others Like It
                $botsLog | Get-Content | ForEach-Object { Get-LineProblem $_ } | Select-Object -First 1 | ForEach-Object { "    ERROR A Bot Wrote Something That Is Not Described: $_" }
            )
            $newFailures = @($lines | Where-Object { $_ -notlike '    PASS *' })
            $newFailures | ForEach-Object { $failures.Add($_) }
            $result.Reports | ForEach-Object { $allReports.Add($_) }

            if ($ScenePath -and $newFailures.Count -eq 0) {
                if (-not $botsLog) {
                    throw 'This Match Server Did Not Write What The Bots Decided, So There Is Nothing To Compare. It Writes That Only While "sv_botDecisionLog" And "sv_autosaveGameLog" Are On, And An Old One Cannot'
                }

                $outcomes.Add((Get-SceneOutcome -Text $scene -Match (Read-BotMatch -LogPath $botsLog.FullName)))
                continue
            }

            Write-Output $server.Settings
            $lines
        }
    }

    if ($outcomes.Count -gt 0) {
        Get-SceneComparison -Text $scene -Outcomes $outcomes
    }

    elseif ($allReports.Count -gt 10) {
        Write-Output '' 'The Checks That Took The Longest, In Seconds Of The Match'
        $allReports | Sort-Object Duration -Descending -Top 10 | ForEach-Object { "    $($_.Duration.ToString('0.0', [cultureinfo]::InvariantCulture)) $($_.Name)" }
    }
}

catch {
    # The Logs May Say Why The Tool Itself Could Not Go On; Ctrl+C Does Not Run This Block
    $failures.Add("    ERROR $($_.Exception.Message)")
    throw
}

finally {
    foreach ($server in $servers) {
        Stop-MatchServer -Server $server
    }

    & $copyScript -MatchServerPath $MatchServerPath -Remove | Out-Null

    # The Logs Are Only Of Use When They Can Say Why Something Failed
    if ($failures.Count -eq 0 -and (Test-Path -LiteralPath $serversFolder)) {
        Remove-Item -LiteralPath $serversFolder -Recurse
    }

    # After Ctrl+C, "Write-Output" Would Print Nothing
    elseif (Test-Path -LiteralPath $serversFolder) {
        Write-Host "`nThe Logs Of The Match Servers Were Kept In ""$serversFolder"""
    }
}

if (-not $ScenePath) {
    $passCount = $filePassCount + @($allReports | Where-Object HasPassed).Count
    $errorCount = @($failures -like '    ERROR *').Count
    $order = $Shuffle ? ", In The Order Of ""-Seed $Seed -ChecksPerMatch $ChecksPerMatch""" : ''

    Write-Output '' "$passCount Passed, $($failures.Count - $errorCount) Failed, $errorCount Errors$order"
    $failures
}

if ($failures.Count -gt 0) {
    exit 1
}
