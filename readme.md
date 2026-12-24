<h3>
    <p align="center">BOTS</p>
    <p>Computer-controlled players for Heroes Of Newerth.</p>
    <p>If you would like to support the development of this project and buy me a coffee, please consider one of the following options: <a href="https://github.com/sponsors/K-O-N-G-O-R">GitHub Sponsors</a>, <a href="https://www.patreon.com/newerth">Patreon</a>, <a href="https://paypal.me/MissingLinkMedia">PayPal</a>. 💚</p>
</h3>

<hr/>

<br/>

## Overview

The bots of Heroes Of Newerth are written in Lua and run on the match server. They play through the same orders a player's client sends: they move, attack, use abilities, and buy items. This repository holds their scripts, and the texts they use in the game.

A new brain, which all heroes will share, is being built to replace the scripts described below. Please open an issue before you start on a hero, so that your work is not lost.

## How The Bots Work

- **Definitions** (`source/bots/definitions/`) introduce each bot to the game: its name, its hero, its description, and the script to run.
- **Hero scripts** (`source/bots/heroes/`) hold what is particular to a hero: the lanes it prefers, the order it takes its abilities in, the items it buys, and how it uses its abilities.
- **Shared libraries** (`source/bots/`) hold what every hero does. `behaviorlib.lua` holds the behaviours, such as attacking creeps, harassing, retreating, and shopping. Each behaviour says how much it wants to act now, and `botbraincore.lua` runs the one that wants it most.
- **The team brain** (`source/bots/teambot/`) assigns the lanes, and decides when the team groups, pushes, and defends.
- **Map data** (`source/bots/metadata/`) marks the lanes and other places of each map the bots know.
- **Special bots** (`source/bots/specialized_bots/`) were made for the tutorial and for testing.
- **The unit helper** (`source/bots/aiunitcontrol/`) controls the extra units of a human player who asks for it.

## Trying A Change

This needs a match server and [PowerShell 7](https://learn.microsoft.com/en-us/powershell/scripting/install/installing-powershell). A match server prefers loose scripts in its `game/bots` folder to the ones in its resource archives, so a change can be tried without packing anything:

```powershell
# In The Context Of The Repository Root
pwsh ./scripts/Copy-Bots-To-Match-Server.ps1 -MatchServerPath <folder>
```

The folder is the one that holds the match server's `game` folder. Copy again after each change, and start a new match to see it. Mistakes in a script are reported in the match server's log, with the file and the line.

- **With COMPEL,** copy after it has started its match servers. When it synchronises at its start, it removes every file that is not part of the release, the copy included. Its `CDNSynchronisation` setting turns that off.
- **A new bot** appears in the game's menus only when the game client has its definition too, because the client lists the bots from its own files.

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

A line-up is a list of bots with `|` between them. Each is named as in its definition, and an `@` with a level after it is optional. The line-ups swap sides after every match, so that neither profits from the better side. To measure your own scripts, copy them to the match server first, as described above. Windows may ask once whether the match server may use the network.

The match server must be recent enough to know line-ups. Such a server has the setting `sv_botAutoMatchSettings`.

- **`-Map` and `-Casual`** choose another map, and Casual rules instead of Normal ones.
- **`-Parallel`** says how many matches run at the same time. Each keeps about one processor core busy, at a low priority. The default leaves room for other work on the computer.
- **`-MinuteLimit`** ends a match that takes longer, in minutes of the match. A low limit is a quick way to look at the lanes only.
- **`-StartPort`** is the first of the ports that the match servers use, two for each match that runs at the same time.
- **`-ReportPath`** is the folder for the report, which must not exist yet. Without it, the tool makes a new one in the temporary folder, and says where.

The report has three parts:

- **`Summary.txt`**, which is also printed at the end, says how often each line-up won, with the 95% interval in which its true share of wins most likely lies. It also says how well the bots farmed, and which share of the lane creeps were last hit or denied. The rest were killed by creeps or towers. All of this leaves out the matches that crashed or hung. The unfinished ones count for the farm, but not for the wins.
- **`Matches.csv`** has a row for each match. One that ended early counts for neither side: its result is `Crashed` when the match server exited, `Hung` when it stopped writing to its logs, and `Unfinished` when the match reached the limit.
- **`Bots.csv`** has a row for each bot in each match, whatever its result. The columns that end in `InFirstTen` cover the first ten minutes, or all of a match that was shorter. The gold is left out when a match has no winner, because the match server writes part of it only at the end.

A denied creep counts as a deny only. The game's own statistics count it as a creep kill too, so add the last hits and the denies before you compare the two.

The `servers` folder beside the report holds everything the match servers wrote, including the logs that say why one failed. Delete it when you no longer need it. Ctrl+C stops the run and its match servers, and keeps the report of the matches that were over. The report is written again after every match, so you can look into it on the way. A file that another program keeps locked is written after a later match instead, so close it before the run ends.

## Adding Or Improving A Hero

1. Add a definition in `source/bots/definitions/`, starting from an existing one. Its `name` must be unique, because the game ignores a second bot with the same name. Its `heroname` is the hero's name in the game's files, which can differ from the one players know.
2. Add the hero script it points at in `source/bots/heroes/`.
3. Describe the bot in `source/stringtables/interface_bots_en.str`, under the name its definition gives as `description`.
4. Play full matches with it, on both teams, and check the match server's log for mistakes. The tool for measuring the bots can do the playing.

## Contributing

Pull requests to this repository are welcome. [`agents.md`](agents.md) holds the conventions, for people and for coding agents alike. The most important one is that bots play fairly: a bot knows only what a player on its team could know.

## Repository Layout

```
scripts/    The tools for trying the bots on a match server, and for measuring how well they play
source/     What ships with the game, laid out as in the game's resources: the bots, and their string tables
```

`.pull-requests-backup/` keeps pull requests of the original repository, as saved web pages.

## Credits

This repository continues the [Heroes Of Newerth Bots](https://github.com/honteam/Heroes-of-Newerth-Bots) repository, where the game's community and its developers wrote the first bots together. Many of the bots' descriptions in the game name their authors, and so do some of the scripts.
