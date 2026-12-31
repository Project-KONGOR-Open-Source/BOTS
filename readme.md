<h3>
    <p align="center">BOTS</p>
    <p>Computer-controlled players for Heroes Of Newerth.</p>
    <p>If you would like to support the development of this project and buy me a coffee, please consider one of the following options: <a href="https://github.com/sponsors/K-O-N-G-O-R">GitHub Sponsors</a>, <a href="https://www.patreon.com/newerth">Patreon</a>, <a href="https://paypal.me/MissingLinkMedia">PayPal</a>. 💚</p>
</h3>

<hr/>

<br/>

## Overview

The bots of Heroes Of Newerth are written in Lua and run on the match server. They play through the same orders a player's client sends: they move, attack, use abilities, and buy items. This repository holds their scripts, and the texts they use in the game.

A new brain, which all heroes will share, is being built in `source/bots/brain/` to replace the scripts described below. Please open an issue before you start on a hero, so that your work is not lost.

The new brain counts on thinking in every step of the match, and on being told at once about every hit. So a match server on which it plays has to leave the settings `sv_botFrameDistribution` and `sv_botEventInterval` at their defaults.

## How The Bots Work

- **Definitions** (`source/bots/definitions/`) introduce each bot to the game: its name, its hero, its description, and the script to run.
- **Hero scripts** (`source/bots/heroes/`) hold what is particular to a hero: the lanes it prefers, the order it takes its abilities in, the items it buys, and how it uses its abilities.
- **Shared libraries** (`source/bots/`) hold what every hero does. `behaviorlib.lua` holds the behaviours, such as attacking creeps, harassing, retreating, and shopping. Each behaviour says how much it wants to act now, and `botbraincore.lua` runs the one that wants it most.
- **The team brain** (`source/bots/teambot/`) assigns the lanes, and decides when the team groups, pushes, and defends.
- **Map data** (`source/bots/metadata/`) marks the lanes and other places of each map the bots know.
- **Special bots** (`source/bots/specialized_bots/`) were made for the tutorial and for testing.
- **The unit helper** (`source/bots/aiunitcontrol/`) controls the extra units of a human player who asks for it.

The documentation on CODEX explains [how bots fit together](https://codex.kongor.net/docs/modding/bots/overview), [how to write one](https://codex.kongor.net/docs/modding/bots/writing-a-bot), and [how to test it](https://codex.kongor.net/docs/modding/bots/testing-bots). Its [API reference](https://codex.kongor.net/docs/modding/bots/api/conventions) describes every call that a script can use.

## Trying A Change

This needs [PowerShell 7](https://learn.microsoft.com/en-us/powershell/scripting/install/installing-powershell) and a match server, which is one of the distributions of the game. [COMPEL](https://codex.kongor.net/docs/utilities/compel), the launcher for match servers, downloads it. Whatever lies in a match server's `KONGOR/extensions` folder takes the place of the released file with the same path, and COMPEL leaves this folder alone when it synchronises. So a change can be tried without packing anything.

Each time, the command below first deletes the `KONGOR/extensions/bots` folder of its last copy, and then copies anew. `-Remove` deletes that folder too. So whatever you change in that folder is lost: keep your own scripts in the checkout, under `source/bots`, and change them only there. If a `KONGOR/extensions/bots` folder is there that the command did not create, the command changes nothing and ends with an error. Move your files from it into the checkout, and delete it.

```powershell
# In The Context Of The Repository Root
pwsh ./scripts/Copy-Bots-To-Match-Server.ps1 -MatchServerPath <folder>
```

The folder is the one that holds the match server's `game` folder. Copy again after each change, and start a new match to see it. CODEX explains how a match server [plays a match by itself](https://codex.kongor.net/docs/modding/bots/testing-bots#an-unattended-match), with the bots that you name and without a game client. Mistakes in a script are reported in the match server's log, with the file and the line.

A new bot appears in the game's menus only when the game client has its definition too, because the client lists the bots from its own files.

Take the copy away when you are done. Until then it hides the bots that the match server came with, newer ones included:

```powershell
pwsh ./scripts/Copy-Bots-To-Match-Server.ps1 -MatchServerPath <folder> -Remove
```

## Measuring How Well The Bots Play

A single match says little about which bots are better. This tool plays many matches between two line-ups, several at once and much faster than real time. Like the one above, it needs a match server and PowerShell 7, but no game client:

```powershell
# In The Context Of The Repository Root
pwsh ./scripts/Play-Bot-Matches.ps1 -MatchServerPath <folder> -Legion 'GlaciusBot@3|MagmusBot@3' -Hellbourne 'GlaciusBot@1|MagmusBot@1' -Matches 20
```

A line-up is a list of bots with `|` between them. Each is named by the `name` in its file in `source/bots/definitions/`, and an `@` with a level after it is optional. The levels go from 1, the easiest, to 5, the hardest, and a bot without one plays at 1. The scripts that are being replaced know only 1 to 3, and play at 4 and 5 about as they do at 3.

The line-ups swap sides after every match, so play an even number of matches. Otherwise one of them profits from the better side, and the tool warns you. Windows may ask once whether the match server may use the network.

To measure your own scripts, copy them to the match server first, as described above. Copy them again after `Test-Bots.ps1`, which takes the copy away, and change nothing there during a run, or the run ends with an error. Both line-ups play the same scripts, so a changed bot can meet the released one only under another name, with a definition and a hero script of its own.

The match server must be recent enough to know line-ups. Such a server has the setting `sv_botAutoMatchSettings`. If it is too old, the tool ends and says so.

- **`-Map` and `-Casual`** choose another map, and Casual rules instead of Normal ones.
- **`-Parallel`** says how many matches run at the same time. Each keeps about one processor core busy, at a low priority, and needs its own share of memory. The default leaves room for other work on the computer, but it goes by the cores alone.
- **`-MinuteLimit`** ends a match that takes longer, in minutes of the match. A low limit is a quick way to look at the lanes only.
- **`-StartPort`** is the first of the ports that the match servers use, two for each match that runs at the same time. The tool passes over ports that another program has open already, but two runs that begin at the same moment need different ones.
- **`-ReportPath`** is the folder for the report, which must not exist yet. Without it, the tool makes a new one in the temporary folder, and says where.

The report has four parts:

- **`Summary.txt`** is also printed at the end. Read its first lines before any figure: they say whether the bots came from `KONGOR/extensions/bots` or from the match server's own files, and how many errors the scripts raised. A bot does nothing at the moment of an error, and nothing at all when its script cannot be loaded, so mend these first. The lines after them say how often each line-up won, on each side and in all, with the 95% interval in which its true share of wins most likely lies. They also say how well the bots farmed, and which share of the lane creeps were last hit or denied, for each lane, for each line-up on it, and for both together. The rest were killed by creeps or towers. For bots with the new brain, they name the commonest causes of the deaths and of the lost creeps as well, which [Finding Out Why A Bot Did Something](#finding-out-why-a-bot-did-something) explains. All of this leaves out the matches that crashed or hung. The unfinished ones count for the farm, but not for the wins.
- **`Matches.csv`** has a row for each match. One that ended early counts for neither side: its result is `Crashed` when the match server exited, `Hung` when it stopped writing to its logs, and `Unfinished` when the match reached the limit. `ScriptErrors` counts the errors that scripts raised, and `FirstScriptError` is the first, with the file and the line.
- **`Bots.csv`** has a row for each bot in each match, whatever its result. The columns that end in `InFirstTen` cover the first ten minutes, or all of a match that was shorter. The gold is left out when a match has no winner, because the match server writes part of it only at the end.
- **`Lanes.csv`** has a row for each side on each lane of each match. It says how many creeps of both sides died on the lane, and how many of them the side last hit and denied. The percentage is both of these together. Creeps that belong to no lane are left out.

A denied creep counts as a deny only. The statistics that a match server stores after a match count it as a creep kill too, so add the last hits and the denies before you compare the two. During a match, `Unit:GetCreepKills()` leaves the denied creeps out.

The `servers` folder beside the report holds everything the match servers wrote, including the logs that explain why one failed. Delete it when you no longer need it, because it is far larger than the report. In 20 minutes of a match, two full teams with the new brain fill about 7 megabytes, so a night with several hundred matches fills a few gigabytes. The report is written again after every match, so you can read it while the run goes on. A file that another program keeps locked is written after a later match instead, so close it before the run ends.

Stop a run with Ctrl+C, which ends its match servers too, and keeps the report of the matches that were over. If you close the window instead, the match servers go on unseen. Each ends by itself once it has run for some minutes longer than `-MinuteLimit` says, by the clock of the computer. To be rid of them sooner, end the processes named `hon` that have `bot_matches.cfg` in their command line. All others belong to a game or to a match server of your own.

### The Gold Standard

Bots with the new brain have to take nearly every creep of a lane at the highest level. `tests/gold_standard.psd1` holds how many, and which bots play against each other to show it. This tool plays these matches and counts the creeps:

```powershell
# In The Context Of The Repository Root
pwsh ./scripts/Play-Gold-Standard.ps1 -MatchServerPath <folder> -Matches 20
```

It says which share of the creeps the bots took, how large the standard error of this share is, and how many creeps a bot last hit and denied in a match. Then it ends in one of three ways:

- **`Passed`**, with the exit code 0, when the share has reached the mark.
- **`Failed`**, with the exit code 1, when the share is below the mark by at least two standard errors, which chance alone seldom does. A mistake that keeps the tool from going on has the same exit code.
- **`Not Decided`**, with the exit code 2, when the share is below the mark by less than that. The tool then says about how many matches would decide it. It also ends like this when a match crashed, hung, or left no report, because its creeps are missing, and when not every pair of bots has played equally often on both sides.

The smallest number of matches, which is also the default, shows soon whether a change has broken a lot, but it often decides nothing, and does not notice a small loss. A share just above the mark can be chance as well, and the tool says so. To prove that the mark is reached, play ten times as many. Choose the number before you begin, and count all of the matches: whoever plays on until the tool says `Passed` proves nothing.

- **`-Matches`** has to be a multiple of the smallest number, so that all pairs of bots play equally often, and on both sides.
- **`-Parallel`** and **`-ReportPath`** work as in the tool above, but each match has a folder with a report of its own. **`-StartPort`** does too, but every match has two ports of its own, whether or not it runs at the same time as another.
- **`-CountPath`** plays nothing, and counts the matches again whose reports are in a folder. To count several runs together, move their folders into one. Every folder in it, apart from those named `servers`, has to hold the report of a match, or other folders that do.

It copies the scripts and the bots in `tests/definitions/` to the match server, and takes the copy away again, as the tool in the next section does.

## Checking The New Brain

The new brain comes with checks, which run inside short matches between bots of their own. This tool plays those matches. It needs a match server as recent as the tool above does, and PowerShell 7, but no game client:

```powershell
# In The Context Of The Repository Root
pwsh ./scripts/Test-Bots.ps1 -MatchServerPath <folder>
```

It copies the scripts and the checks to the match server, prints `PASS` or `FAIL` with a reason for each check, and takes the copy away again, also after Ctrl+C. A copy that was already there is replaced, and is gone afterwards too. At the end, it says which checks took the longest, how many passed, and once more which failed. The tool exits with 0 only when every check passed and no script made a mistake. Otherwise it keeps the match servers' logs, and says where they are, even when it was stopped after a check had failed. Run it only once at a time for each match server, and not while the tool above uses the same one. If you close its window, its match servers end by themselves too, but the copy stays until you take it away as described above.

- **`-Check`** runs a single check, by its name.
- **`-Shuffle`** runs the checks in a random order, and prints the number that belongs to it. **`-Seed`** with this number plays the same order again, as long as `-ChecksPerMatch` is the same and nobody has added or removed a check. No check may depend on those before it, so when one fails only in some orders, find out what an earlier check has left behind.
- **`-ChecksPerMatch`** is how many checks share a match at most. With fewer, a script error, which ends the match, takes fewer other checks with it, but every match takes time to start.
- **`-Parallel`** and **`-StartPort`** work as in `Play-Bot-Matches.ps1`.
- **`-TimeLimitSeconds`** ends a match that takes longer, by the clock of the computer. A check that has not reported by then has failed.
- **`-ScenePath`** plays a scene of a match again instead of the checks, as often as **`-PlayCount`** says. See [Playing A Moment Again](#playing-a-moment-again).

The checks' bots can play whole matches too, but they cannot fight yet, so no release contains them. Add `-IncludeTests` when you copy the scripts, and name the bots in `tests/definitions/` in a line-up.

### Adding A Check

A check is a function in one of the files in `tests/checks/`, or in a new one that starts in the same way. It passes when it returns, and fails when it raises an error. This is a whole file with one check:

```lua
-- Checks Of How A Hero Walks

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local WaitFor, ResetHeroes = checking.WaitFor, checking.ResetHeroes

-- Match: map:caldavar mode:bm bots1:BrainGlaciusBot@5 bots2:BrainMagmusBot@5
function checks.Hero_Leaves_Its_Base()
    local hero = ResetHeroes { player = object }
    local start = hero:GetPosition()

    WaitFor('the hero to walk', 60, function() return Vector3.Distance2D(hero:GetPosition(), start) > 1000 end)
end
```

The tool looks for checks that are written exactly like this: `function checks.`, the name, and the parentheses, at the start of a line, under a name that no other check has in any of the files. Whatever else a file puts into `checks`, such as `checks.Name = function()`, an indented function, or one made in a loop, is reported as an error, because it would never run.

Each `Match` comment above a check holds the settings of a match in which the check runs, as `sv_botAutoMatchSettings` takes them. It must stand directly above the check, with nothing but other comments in between, or the tool refuses to start. It also refuses a comment that has a mistake in the words before the settings, and two with the same settings above one check. Without one, the check runs in the usual match, which is in `Test-Bots.ps1`. Checks with the same settings share a match, up to the number that `-ChecksPerMatch` sets, and every other text costs a match of its own, so use one that is there already if you can.

The first bot of the match runs the checks one after another, in the order of the files' names, and from top to bottom in each file. Never count on that order: begin with `ResetHeroes`, and with `ClearMap` if the waves would disturb the check. A check that needs a match that has just begun, such as one that waits for the first wave, says `Match From Its Beginning:` instead of `Match:`, and then no other check comes before it. A check that spoils the match for others, such as one that fells the buildings of a base, says `Match At Its End:`, and then only others of that kind come after it.

`object` is the bot that runs the checks, and `object.checking` holds what a check is written with:

- **`Expect(what, actual, expected)`** fails the check unless the two values are equal.
- **`WaitFor(what, seconds, condition)`** lets the match go on until the condition holds, and returns what the condition returned. The check fails after that many seconds of the match. To wait for the next frame only, call `coroutine.yield()`.
- **`Replace(owner, field, value)`** gives a field of a table another value until the check is over, such as a part of the brain that the check wants to watch or to keep still.
- **`ReplaceSetting(name, value)`** does the same with a setting of the match server.
- **`ReplaceHealth(healths)`** has the forecast of this bot tell healths that the check chooses. The table `healths` has a function for each creep, which takes a time and returns the lowest and the highest health at that time, or one for both.
- **`ReplaceHero(bot, heroName)`** gives a bot a hero of another type until the check is over, and after that a new one of the type that it had before. The new hero stands in its base, at the first level, and the bot has it from the next frame on. Call `ResetHeroes` before it, so that all other heroes begin anew as well. In a team of several bots, their lanes can change with it, and stay so for the next checks of the match, so a bot of this team should be alone in it.
- **`ClearMap()`** leaves the map to a check that puts its own creeps somewhere. It lets the match begin, takes away all other creeps, keeps new waves and the creeps of the jungle from coming until the check is over, and begins a new day. Call it before the check creates anything.
- **`ResetHeroes(options)`** has every hero begin anew in its base, at the first level, unhurt, and with nothing but its starting items. It takes away whatever fights for a hero, such as a copy, a summoned unit, or a ward, every hero that nobody plays, and every item that lies on the ground. It keeps all bots still until the check is over, and returns the hero of this bot and its number for `Testing`. The table `options` can be left out. Its `player` is a bot that goes on playing, and whose hero is returned instead, its `position` is where that hero then stands, and its `items` are the names of what it carries.
- **`SpawnCreeps(descriptions)`** puts creeps on the map, each described by its `team`, its `kind`, such as `Melee`, and its `position`. They stay there until something else is ordered. It returns the creeps once the bot sees them, and their numbers for `Testing`. **`SpawnCreep(team, kind, position)`** does so with a single one.
- **`LowerHealth(unit, entityID, health)`** takes health from a unit until it has hardly more than that.
- **`WaitForLook(bot)`** lets the match go on until the bot has weighed anew where its hero is, and who could attack it there.
- **`GetBots(team)`** returns the bots of a team in the order of its line-up, each with everything that its brain knows.
- **`GetEnemyTeam()`** returns the team that this bot plays against, and **`GetHeroID(bot)`** the number of a bot's hero for `Testing`.
- **`arena`** is a place where nobody disturbs a check, on even ground away from the lanes and from the camps of the jungle.
- **`ThinkAs(bot)`** lets the check go on in the frames of another bot until it is over. The game tells a script only what the team of its bot can see, so a check of a bot on the other team needs this.
- **`ReloadScripts()`** has the match server read all scripts again.

A check may use `Testing`, which moves, kills, and creates units. The brain may not.

Some checks read files instead of playing a match. They run before all other checks, and with `-Check` only when you name them:

- **`No_Other_File_Knows_A_Level`** fails when a file of the brain other than `levels.lua` mentions the difficulty, so that only that file knows what a level means.
- **`No_Other_File_Reads_The_Journal`** fails when a file of the brain does more with the journal than to tell it something, so that no bot goes by what is written down about it.
- **`No_Other_File_Gives_An_Order`** fails when a file of the brain other than `orders.lua` gives the hero an order itself, so that whoever waits for an order to be carried out can tell whether another has come since.
- **`Brain_Uses_Neither_Testing_Nor_Commands_Nor_Settings`** fails when a file of the brain mentions `Testing`, `Cmd`, `Exec`, or `Cvar`, with which a script could change the match or the match server, as no player can.
- **`Match_Is_Explained_With_The_Reasons_Of_The_Bots`** fails when `Explain-Bot-Match.ps1` tells a match otherwise than the files in `tests/explanations/` do.
- **`Log_Is_Written_And_Read_As_Described`** fails when the brain writes a line or a field that [the list of them](#what-the-lines-of-the-log-hold) lacks, when the tools read such a field, when a field of the list is written by nobody, and when the tools do not know what a line of the list is about, or what the values of its fields are called.
- **`One_Entry_Makes_A_Subject_Known_Everywhere`** fails when [adding a subject](#having-the-bots-tell-something-new) takes more in the tools than one entry in their table. It adds an entry for the subject and one for the kind of mistake in the logs named `invented`, and looks for them in the story, in the summary, and in the scenes.

The logs named `match` in that folder come from a real match. The logs named `written` are written by hand, for the sentences that no line of that match leads to, and so are those named `damaged`, which hold what a log should not, and those named `invented`, which have a subject, a kind of mistake, and reasons that neither a bot nor the tool knows. The files beside them say what the tool has to tell about each log:

| File                             | What The Tool Has To Tell |
|:---------------------------------|:--|
| `match.story.txt`                | the whole match |
| `match.story.9-40.txt`           | the match with `-From 9:40` |
| `match.summary.txt`              | the match with `-Summary`, and with `-From` too if there is a time in the name |
| `match.scene.9-35.Magmus.txt`    | the sentences at the beginning of the scene that `-Scene 9:35 -Hero Magmus` writes, or why it writes none |
| `all.summary.8-00.txt`           | all logs in the folder together, with `-Summary -From 8:00` |

These sentences are written by hand, from what the brain weighs. When you change what the journal writes or what the tool says, work out from the code of the brain what is true, and write that there. Never copy what the tool prints, or the check proves nothing. Only when nothing but the wording of a sentence changes may you replace the phrase in all of these files, because every figure and every reason in them then stays as somebody has worked it out.

## Finding Out Why A Bot Did Something

A bot with the new brain writes down what it decides and why, and shows the last ten seconds before it died, and now and then those before it lost a creep that it meant to take. The match server puts this into a file beside the log of the match, which has the same name, but ends with `.bots.log`. It does so as long as its settings `sv_botDecisionLog` and `sv_autosaveGameLog` are on. A match server that you start yourself keeps both in the folder `HON/server/logs` of your user's home folder, or in `.HON/server/logs` on Linux, unless COMPEL has been given another folder for them. A line holds only what the bot knew itself, and nothing that the bot does later depends on it.

Keep both files side by side, and move them together. One has what the bots decided, and the other has who played, who died, and who took which creep, so the tool below needs both. If one of them is missing, it says which.

`Explain-Bot-Match.ps1` turns both logs of a match into sentences, with who killed whom in between:

```powershell
# In The Context Of The Repository Root
pwsh ./scripts/Explain-Bot-Match.ps1 -LogPath <file> -Hero Magmus -From 3:20 -To 3:45
```

- **`-LogPath`** is either of the two logs. In the report of `Play-Bot-Matches.ps1`, they are in the `servers` folder, under `server/logs` of each match.
- **`-Hero`** names the hero as players know it, with its team if both teams have it, such as `'Magmus (Legion)'`. Without it, the tool tells about all bots.
- **`-From`** and **`-To`** are times as the clock of the match shows them, in minutes and seconds. A replay of the match shows the same clock at the top of the screen, so what happened at a time can be looked up in either. The control bar of a replay counts from the start of the recording instead, which is earlier. The output begins with what was decided before `-From` and still held at that time, each with the time of its decision: what each hero wanted with the creeps, its way home, what hindered it, and how it died, if it has decided nothing since. The tool tells which place a hero had chosen, and why it stayed or went home, only if the hero had decided so shortly before, because these reasons are soon out of date. If the log ends before `-From`, the tool only says when it ends.

Each decision stands at the time at which the bot made it, with what it weighed at that time. A bot that changes its mind again and again writes only once it has settled, and the tool then says how often it had changed its mind before. Between two such lines, a bot can have wanted something for a moment that no line tells. So if a bot was changing its mind again and again at `-From`, what the last line before it tells about the creeps may no longer hold.

A bot plans several hits at once, and takes the order that brings the most in all. So the first creep of a plan is not always the one that is worth the most, and the tool names those that come after it, and those that the bot leaves out.

A bot often gives up a creep before somebody else takes it. The tool then tells what the bot had found against the creep at that moment: that its own hit would come too late, that the creep would not get weak enough, that it would cost more than it brings, that the hero could not attack, or that another creep was the better choice.

The tool also tells when a hero was stunned, silenced, disarmed, or immobilised, and for how long, and repeats this at a death that comes soon afterwards. If the hero had decided to go home, but was stunned or immobilised, the tool says for how much of the time until its death it could move at all. When a log lacks a reason, as an older one can, the tool says that the log does not tell it. When a log has a subject or a reason that the tool does not know, as one of another bot can, the tool calls it by its name in the log, and puts nothing else in its place.

The bots compare everything they could do by its worth in gold. A creep is worth the gold and the experience that it gives, and health, a walk, and a death cost what the bot could have earned otherwise. So these figures say what a bot expected, and not what it got.

### Counting What Went Wrong

`-Summary` counts the deaths and the lost creeps instead, by what caused them, the commonest first. Below each cause, it tells who killed the heroes or took the creeps, what the bots had decided before, and at which times, so that you can look at them one by one. A hero that had decided to go home, but could not move for most or all of the time left, counts apart from one that decided too late, because the two need different changes to the brain. For each cause of death, the tool also tells how many of the heroes were stunned or immobilised shortly before, whatever they had decided. `-LogPath` can also be a folder, such as the report of `Play-Bot-Matches.ps1`, and the tool then counts all matches in it together:

```powershell
# In The Context Of The Repository Root
pwsh ./scripts/Explain-Bot-Match.ps1 -LogPath <folder> -Summary
```

### Playing A Moment Again

`-Scene` writes what a bot saw at a time into a file, and `Test-Bots.ps1` puts it on the map again several times, lets the bot look at it, and counts what it decides now beside what it decided in the match. So you can change the brain, and see whether it now does better at the very moment at which it made a mistake:

```powershell
# In The Context Of The Repository Root
pwsh ./scripts/Explain-Bot-Match.ps1 -LogPath <file> -Hero Magmus -Scene 3:39 -ScenePath scene.lua
pwsh ./scripts/Test-Bots.ps1 -MatchServerPath <folder> -ScenePath scene.lua
```

A bot shows only the seconds before a mistake, so a scene is possible only for those. If there is none for a time, the tool names the times for which there is one. A scene can only be played for a hero that one of the bots in `tests/definitions/` plays. As when it runs the checks, `Test-Bots.ps1` takes away a copy of the scripts that was on the match server before.

A scene is a script like any other, and the match server runs whatever is in it. So read a scene that somebody else gives you before you play it.

A scene puts back the place, the health, the level, and the target of everybody near the hero, the hero's items and what works on it for a while, and where the creeps of its lane met. It cannot put back everything: the output says what is missing, such as what the bot remembered, what it was already doing, and cooldowns. So a bot can decide otherwise in a scene although nobody has changed the brain.

The same brain can also decide the same scene differently from one time to the next, since the blows of the creeps never fall in quite the same way. One difference therefore proves nothing. Play the scene with the unchanged brain first, then with your change, and compare how often each decision was made. If the unchanged brain is of two minds already, raise `-PlayCount`, or choose another moment.

A scene can become a check. Choose one that the brain decides in the same way every time, and play it some dozens of times to be sure. Put the file into `tests/scenes/`, and write a check like `Scene_Is_Decided_As_In_Its_Match`, which says what the bot has to decide there.

### Having The Bots Tell Something New

1. Call `object.journal.Note(subject, choice, GetReasons)` in the brain where something is decided, or `object.journal.Tell(what, GetDetails)` where something has gone otherwise than planned. The call has to stand on a line of its own. Choices that you name yourself have to stand in it, or in a variable that the same function fills before it, because `Test-Bots.ps1` looks for them there. The function that you give it returns the fields of the line as one text, and gets whatever stands behind it in the call.
2. Describe the line in [the list below](#what-the-lines-of-the-log-hold), with its choices, and with each of its fields.
3. Name the values of a field that has several in `$valueNames`, in `scripts/Match-Logs.psm1`.
4. Add the subject to the table `$subjects`, in `scripts/Match-Story.psm1`: how it is told, how long it lasts, what a death or a lost creep is blamed on meanwhile, and what a scene shows of it. If a death can be blamed on it, the choices that you name yourself have to stand in `Choices`. For something that has gone otherwise than planned, add the kind of mistake, such as `mistake death`: how it is told, and what a summary counts about it. A lost creep is blamed on a subject only if the brain also writes the word for it into the fields `plan` and `dropped`, which `GetIntention` and `FollowPlan` in `source/bots/brain/journal.lua` choose.
5. Add such lines to a log in `tests/explanations/`, and write into the files beside it what the tool has to tell about them.

A new choice about a subject that the bots tell already has to stand in the list as well, and in `Choices`, if the subject has that. `Test-Bots.ps1` reports a choice that is missing there.

The table does not serve the lines of a team's brain yet, so the tool tells those as they stand in the log.

If a bot fetched runes, it could tell so like this:

```lua
local function DescribeRune(distance, opponent, opponentDistance)
    return 'distance:' .. distance .. ' opponent:' .. opponent .. ',' .. opponentDistance
end

object.journal.Note('rune', 'fetch', DescribeRune, 900, 'Hero_Magmar', 1200)
```

The match server then writes the line below. The journal adds the health of the hero by itself, and the enemies that the bot knows of:

```
DECISION time:120000 player:0 hero:"Hero_Frosty" rune fetch distance:900 opponent:Hero_Magmar,1200 health:600/600
```

The list gets the subject `rune` with the choice `fetch`, and with the fields `distance:<distance>` and `opponent:<type>,<distance>`, `$valueNames` gets `'opponent' = 'Type', 'Distance'`, and `$subjects` gets this entry:

```powershell
rune = @{
    Tell  = {
        param($Match, $Decision)

        $opponent = Get-Row -Text $Decision.Text -Name 'opponent'

        "wants to fetch a rune $(Get-Field -Text $Decision.Text -Name 'distance') units away, before $(Get-UnitName -Match $Match -Type $opponent.Type), who has $($opponent.Distance) units to go."
    }

    Holds = { param($Decision, $Time) $Decision.Time -ge $Time - 10000 }
    Scene = 'Told'
}
```

### What The Lines Of The Log Hold

The match server begins each line with `DECISION time:<time> player:<number> hero:"<type>"`, or with `DECISION time:<time> team:<number>` for the brain of a team. What follows is what the bot wrote: what the line is about, such as `creep`, what the bot has chosen, and its reasons as fields. The list below has all of them, with the fields of a line in the order in which they stand there. `Test-Bots.ps1` compares it with what the brain writes and with what the tools read, so describe here whatever you add.

A field has a name, a colon, and its values, of which the list has the names in angle brackets. Where it has `;…`, any number of the same can follow. A field that has nothing to tell is left out, and so are its last values, while a value that is missing in the middle leaves its comma. Times are in milliseconds, places and distances in game units, and gains, losses, costs, and all that something is worth in gold, where `death` is more than any amount, and `-death` less than any. A type is a name in the game's files, and a unit is the number by which the game, or a picture, knows it.

- **Before the reasons of a decision**, if the bot had been changing its mind, and wrote only what came of it:
  - `held:<time>`: for how long it had held its choice by the time of the line
  - `changes:<count>`: how many choices came just before this one, and are told by no line
  - `within:<time>`: in how much time they came
  - `reasons:failed`: instead of the reasons, if the bot has failed to put them together, about which it also writes a line about `mistake error`
- **`creep`** is what the bot does with the creeps: `take#<unit>` or `prepare#<unit>` with its next hit, `none` if it wants none of them, `unable` if it cannot attack, or `home` if it leaves them alone to go home.
  - `creeps:<type>,<health>,<maximum>,<worth>,<loss>,<landing>;…`: the creeps that it means to hit, in their order, and then the best ones that it leaves out, with their health now and at most, what they bring, what they can cost, and in how much time the hit lands. The last value is `flying` for a creep that a shot is on its way to, and missing for one that the bot leaves out.
  - `rival:<time>`: in how much time an enemy hero could take the first creep, if one could
  - `errors:<delay>,<damage>,<worth>`: which errors the level of the bot has it make at the first creep, if any: by how much time it swings late, by how many percent its damage is higher than it believes, and by how many percent it takes the worth of the creep for too high
  - `refused:<type>,<health>,<maximum>,<worth>,<loss>,<obstacle>;…`: for `none`, which creeps it has looked at, with what speaks against each: `flying` if a shot is on its way there already, `worthless` for one of its own team if no enemy hero would lose anything by a deny, `danger`, `late`, `strong`, or `unsure`. The field is `refused:none` if no creep gets weak enough soon.
  - `by:<obstacle>`: for `unable`, what keeps it from attacking: `stunned`, `disarmed`, `immobilised`, or `unable` for anything else
- **`place`** is where the hero goes or stays: `best`, `back` if only danger keeps it away from a better place, or `nowhere` if it would survive at none.
  - `here:<gain>,<loss>,<kept>,<blocking cost>`: what its place brings, which is less than nothing far away from the creeps, and what it can cost, or `tower` at a tower that the bot does not see. The third value is `kept` if the hero is there or on its way already, and the last one is what it costs to be in the way of its own creeps.
  - `here-damage:<type>,<damage>;…`: who can hurt the hero there how much, if anybody can
  - `there:<gain>,<loss>,<kept>,<blocking cost>`: the same about the better place that it keeps away from, if there is one
  - `there-damage:<type>,<damage>;…`: who can hurt the hero at that one
- **`plan`** is which plan has the hero: `farming` if it takes the creeps on its lane, `home` if it goes home and comes back, `flee` if it runs home for its life, `item` if it uses one for its health, or `none`.
  - `plans:<name>,<worth>,<duration>,<risk>,<error>,<state>,<cost>;…`: the plans that the bot has compared, the chosen one first, with what each brings, how long it takes, how likely the hero is to die of it in percent, and by how many percent the level of the bot has it take the worth for too high. The sixth value is `kept` for the one that the hero had begun already, and `beaten` for one that the bot leaves out because it can do something better for its health. The last one is what the plan costs beside its worth, if that is anything, such as the part of a potion that would be wasted, about which the bot does not err.
  - `death:<loss>`: what it would cost the hero to die, if it could die of any of them
- **`health`** is what the bot does for its health: nothing if it is `healthy`, `stay`, `use#<type>` with an item, `home`, or `flee` if it would die wherever it stays.
  - `expected:<health>`: how much health it has once all shots in the air have landed, and its items have worked
  - `pending:<health>`: how much of that its items still give, if they do
  - `item:<worth>,<healed>`: what it is worth to use the best item, less what that costs except for the time, and how much health that gives back, if it has one to use
  - `weighed:no`: instead of all of these, if it has weighed nothing, as when it is healthy, or flees
- **`way`** is how it goes home: `straight`, or `around` the danger.
  - `cost:<loss>`: what the first part of the way can cost, or `unknown` if the bot has not weighed that, because every other way leads back
- **`hindered`** is what has kept the hero from acting, told once it is over or has changed: `stunned`, `silenced`, `disarmed`, and `immobilised`, or several of them with commas in between.
  - `held:<time>`: for how long it has
- **`lane`** is the lane that the hero goes to, by its name on the map.
- **`level`** is the level of the bot, with the largest errors that it brings.
  - `late:<time>`: by how much time the bot acts late
  - `damage:<percentage>`: by how much it is wrong about damage
  - `distance:<distance>`: by how much it is wrong about a distance
  - `judgement:<percentage>`: by how much it is wrong about what something is worth
- **`items`** is what the hero carries, each as `<type>,<charges>` without the charges if it has none, with semicolons in between, or `nothing`.
- **`heroes`** is always `named`, and tells what players call the heroes of the match.
  - `<type>:"<name>"`: one of them, with a field for each
- **`ability`** is how the hero uses an ability or an item, by its name in the game's files.
  - `way:<way>,<off>`: how it is ordered: `unit`, `position`, `line`, `unitAndLine`, `self`, or `toggle`, and `off` if that switches something off
  - `cost:<mana>`: what it costs in mana
  - `impact:<time>`: when it meets the first hero, on the clock of the game
  - `at:<x>,<y>`: the place it is used at, if it is used at one
  - `angle:<angle>`: the direction of a line that does not begin at the hero, in degrees
  - `target:<type>`: the unit it is used on, if it is used on one
  - `hits:<type>,<chance>,<movement>,<damage>,<healing>,<note>;…`: whom it is expected to meet, how likely that is in percent, how that hero is expected to go on, and how much health it then loses or gets back. The last value is `guess` for an enemy that can be a copy of the hero, and `harmed` for one of the own team that the use does more harm than good.
  - `disabled:<type>,<disable>,<duration>;…`: whom of these it disables, in which way, and for how long, in milliseconds, or 0 if nobody knows, if it disables anybody
  - `noticed:<answer>`: `yes` if the enemies see the cast from its beginning, otherwise `no`
  - `goal:<x>,<y>`: where the hero is afterwards, if the use moves it
  - `summons:yes`: if somebody comes to help
  - `later:<count>`: how many effects something else has to set off soon afterwards, if any
  - `unread:<name>;…`: what else the ability does that nobody has read, if anything
  - `doubts:<kind>,<field>,<reason>;…`: what is not known of its effects, if anything
  - `state:<state>,<reason>`: how far the use has come: `waiting`, `casting`, `done`, or `failed`, and why it has failed
- **`mistake creep#<unit>`** is a creep that the bot meant to take, and that somebody else took.
  - `of:<type>`: what kind of creep it was
  - `at:<x>,<y>`: where it died
  - `worth:<worth>`: what it was worth
  - `plan:<choice>`: what the bot meant to do when the creep died: `take` or `prepare` it with its next hit, hit it `later`, hit only an `other` one, hit `none`, or go `home`
  - `hit:<progress>`: how far its hit had come: `none`, `begun`, or `flying`
  - `dropped:<obstacle>`: why the bot had given the creep up before that, if it had: `home`, `other`, `stunned`, `disarmed`, `immobilised`, `unable`, `away`, `unknown`, `strong`, `worthless`, `danger`, `late`, or `unsure`
  - `late:<time>`: in how much time from this line on the hit would have landed, which is less than nothing if it should have landed before
  - `missing:<distance>`: how far the hero still had to walk, if it had to
  - `hits:<count>`: how often it had hit the creep before, if it had
  - `errors:<delay>,<damage>,<worth>`: as for `creep`
- **`mistake error#<part>`** is a mistake in the script of the bot itself, by the file of the brain in which it was noticed, without its ending. The bot writes the first one at once, and then now and then how many more there were, and when its hero dies. The part that has made it rests for a moment, in which nobody believes it, but it still takes in what the bot sees in every frame. So a mistake that lasts counts in every frame if it is made there, and only now and then if it is made anywhere else. The log of the match server has each different one in full, behind the words `Brain Error`, up to a limit that `brain.lua` sets.
  - `count:<count>`: how many there were since the last line about the same part
  - `problem:<text>`: what was wrong with the first of them, with underscores for spaces
- **`mistake death`** is the death of the hero.
  - `hurt:<type>,<damage>;…`: who has hurt it how much since the last picture, if anybody has
- **`pictures`** are the last seconds before a mistake, one picture for each second, the newest first, with a slash in front of each. Those that do not fit into a line go on in the next one.
  - `names:<type>/<level>;…`: the units in all pictures of the line, with a plus in front of those of the own team, a minus in front of those of the enemy, and nothing in front of others. The level is missing if it is 1.
  - `at:<time>`: the time of the picture
  - `me:<x>,<y>,<health>,<maximum>,<level>`: where the hero is, and how it is
  - `hurt:<type>,<damage>;…`: who has hurt it how much since the picture before, if anybody has
  - `plan:<choice>,<unit>`: whether it means to `take` or to `prepare` a creep, and which unit of the picture that is, if it means to hit one
  - `to:<x>,<y>`: the place that it has chosen, as seen from the hero, if it has chosen one
  - `meeting:<x>,<y>`: where the creeps of its lane meet, as seen from the hero, if it has a lane
  - `states:<name>,<remaining time>;…`: what works on the hero for a while, by its name in the game's files, if anything does
  - `first:<unit>`: instead of all from `me` on, if the picture goes on here: the number of the next unit
  - `units:<type>=<x>,<y>,<health>,<target>,<age>|…;…`: the units around the hero, which are numbered from 1 on. Those of a type stand together, behind its place in `names`, each with where it is as seen from the hero, its health, if the bot knows that, the number of its target, if it has one, where 0 is the hero, and how long ago it was seen, if it is not seen now.
- **`scene`** is written by the check that plays a scene: `begins`, or `ends` with what was decided in the match of the scene, and what in the scene itself.
  - `creep:<choice>,<unit>;<choice>,<unit>`: what the bot does with the creeps, and with which of them, by its number in the scene
  - `distance:<distance>`: how far the two places are from each other, if the bot has chosen one both times
  - `health:<choice>;<choice>`: what it does for its health
  - `missing:<type>;…`: which units could not be put on the map, if any
- **Behind the reasons of a decision**, if it has any, and behind a mistake, except for most of the lost creeps, and for `mistake error`. Lines about `hindered`, `pictures`, and `scene` have none of these:
  - `health:<current>/<maximum>`: the health of the hero
  - `enemies:<type>,<distance>,<health>,<age>;…`: the enemy heroes that the bot sees or remembers, if any, with how far away they are, their health, and how long ago each was seen, if it is not seen now
- **`DECISION_CUT`** stands in front of a line instead of `DECISION` if the line was too long for the log, so that its end is missing.
- **`DECISIONS_LEFT_OUT`** stands there if the match server had no room for some lines before this one.
  - `count:<count>`: how many lines are missing

## Adding Or Improving A Hero

1. Add a definition in `source/bots/definitions/`, starting from an existing one. Its `name` must be unique, because the game ignores a second bot with the same name. Its `heroname` is the hero's name in the game's files, which can differ from the one players know.
2. Add the hero script it points at in `source/bots/heroes/`.
3. Describe the bot in `source/stringtables/interface_bots_en.str`, under the name its definition gives as `description`.
4. Play full matches with it, on both teams, and check the match server's log for mistakes. The tool for measuring the bots can do the playing.

## Contributing

Pull requests to this repository are welcome. [`agents.md`](agents.md) holds the conventions, for people and for coding agents alike. The most important one is that bots play fairly: a bot knows only what a player on its team could know.

## Repository Layout

```
scripts/    The tools for trying the bots on a match server, for measuring how well they play, for checking the new brain, and for finding out why a bot did something
source/     What ships with the game, laid out as in the game's resources: the bots, and their string tables
tests/      The checks of the new brain, the bots they play with, and the gold standard; on a match server, they go into the same folder as "source/bots"
```

## Credits

This repository continues the [Heroes Of Newerth Bots](https://github.com/honteam/Heroes-of-Newerth-Bots) repository, where the game's community and its developers wrote the first bots together. Many of the bots' descriptions in the game name their authors, and so do some of the scripts.
