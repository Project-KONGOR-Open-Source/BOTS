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

## Adding Or Improving A Hero

1. Add a definition in `source/bots/definitions/`, starting from an existing one. Its `name` must be unique, because the game ignores a second bot with the same name. Its `heroname` is the hero's name in the game's files, which can differ from the one players know.
2. Add the hero script it points at in `source/bots/heroes/`.
3. Describe the bot in `source/stringtables/interface_bots_en.str`, under the name its definition gives as `description`.
4. Play full matches with it, on both teams, and check the match server's log for mistakes.

## Contributing

Pull requests to this repository are welcome. [`agents.md`](agents.md) holds the conventions, for people and for coding agents alike. The most important one is that bots play fairly: a bot knows only what a player on its team could know.

## Repository Layout

```
scripts/    The tool for trying the bots on a match server
source/     What ships with the game, laid out as in the game's resources: the bots, and their string tables
```

`.pull-requests-backup/` keeps pull requests of the original repository, as saved web pages.

## Credits

This repository continues the [Heroes Of Newerth Bots](https://github.com/honteam/Heroes-of-Newerth-Bots) repository, where the game's community and its developers wrote the first bots together. Many of the bots' descriptions in the game name their authors, and so do some of the scripts.
