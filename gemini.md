### Rules For Bots

 - the scripts that came with the original repository are older than these rules, and are being replaced; the rules hold for everything new

 - a bot uses only what a player on its team could see or could look up; it never acts on the position, orders, or belongings of a unit its team cannot see

 - a bot never gets extra gold, extra experience, extra vision, or an artificial delay; its level only changes how exact its play and its judgement are

 - only the difficulty settings know what a level means; hero scripts, behaviours, and plans never ask which level a bot has
   - RIGHT: swingTime = swingTime + object.levels.GetDelay('swing', creep)
   - WRONG: if level == 1 then swingTime = swingTime + 200 end

 - nothing in "source/bots/brain" uses "Testing", "Cmd", "Exec", or "Cvar", because no player can change the match or the match server

 - the brain keeps nothing about a match in a global table, because every bot of a match shares the global tables, those of the enemy team too

 - the brain only tells the journal what it decides and why; it never reads the journal, and never decides otherwise because of it

 - read what an ability, an item, or a unit does from the game wherever the bot API offers it, rather than copying the numbers into a script, so that a balance change needs no change here

 - everything under "source" ships with the game, laid out as in the game's resources; nothing else belongs there, and the checks and their bots are under "tests"

### Syntax And Formatting

 - scripts run on Lua 5.1, inside the match server; there is no package manager, and no library outside this repository can be used

 - always declare variables and functions with "local", unless they are shared on purpose
   - RIGHT: local nearestCreep = FindNearestCreep(position)
   - WRONG: nearestCreep = FindNearestCreep(position)

 - in new scripts, use camelCase for variables, PascalCase for functions, and no type prefixes
   - RIGHT: local attackRange = GetAttackRange(hero)
   - WRONG: local nAttackRange = getAttackRange(unitHero)

 - existing scripts keep their type prefixes, which are "s" for a string, "b" for a boolean, "t" for a table, "n" for a number, "func" for a function, "unit" for a unit, "vec" for a vector, "abil" for an ability, "item" for an item, "bot" for a bot brain, "tbot" for a team brain, "node" and "link" for map metadata, and "idef" for an item definition

 - always name files under "source" in lower case, with underscores between the words of new ones, and refer to them in exactly that way, because file names are case-sensitive on Linux
   - RIGHT: bots/heroes/witch_slayer.lua
   - WRONG: bots/heroes/WitchSlayer.lua

 - always use uppercase for acronyms and initialisms in PascalCase, but only use uppercase for acronyms and initialisms in camelCase if it is not at the start of a symbol name
   - RIGHT: UserID, GetGUID, HTMLParser, userGUID, accountID, httpStatusCode
   - WRONG: UserId, GetGuid, HtmlParser, userGuid, accountId, hTTPStatusCode

 - always use full words for symbols, never use abbreviations or single-letter names like "x", "y", "z", etc.; the coordinates of a vector are the exception
   - RIGHT: for index, creep in ipairs(creeps) do
   - WRONG: for i, c in ipairs(creeps) do

 - always use four spaces for indentation in new files, and always terminate files with a newline character; existing scripts keep their tabs

 - always keep vertical white-space usage consistent; if there is any already-existing code in the proximity, inspect it and use the same vertical white-space usage conventions

 - always keep syntax and formatting styles consistent with those of already-existing code; if there is any already-existing code in the proximity, inspect it and use the same syntax and formatting styles

 - don't add comments for obvious code; only add comments when they add value by explaining why something is done a certain way or providing context that isn't immediately clear from the code itself

 - when adding code comments use StartCase, but not if that would change the letter case for acronyms, initialisms, symbol names, etc.
   - COMMENT: -- This Is A Sample Comment Explaining The Purpose Of The "target" Variable In The Attack Behaviour

 - always enclose references to symbol names, branch names, etc. in double quotation marks

 - when writing comments, never split sentences across multiple lines; it is OK to have multiple sentences per line, but it is not OK to have a sentence spanning multiple lines

 - in comments, use "TRUE", "FALSE", and "NIL" when referring to the boolean and nil literals, to clearly distinguish them from their natural-language meanings

 - always keep any and all code and comments in British English, and never use American English

 - never create any meta comments that relate to the inference session
   - WRONG: "This Change Fixes Bugs 2, 3, And 5 Discovered During The Analysis Phase"

 - never create comments with technical details which can cause a risk of drift
   - RIGHT: "Time The Swing So That It Lands When The Creep Is Low Enough"
   - WRONG: "Wait 250 Milliseconds"

### Code Generation

 - always ensure that the generated code is syntactically correct and adheres to best practices for the target programming language
   - if necessary and possible, check relevant online sources or documentation to verify compliance with the latest standards

 - always ensure that the generated code is efficient and optimised for performance, avoiding unnecessary computations or memory usage, unless readability and maintainability are significantly compromised
   - every bot thinks many times a second, and a match server runs up to ten of them, so avoid creating tables and searching for units more often than needed

 - always keep the generated code consistent with the existing codebase in terms of style, conventions, and architecture
   - if necessary and possible, inspect the existing codebase to identify relevant patterns and practices to follow

 - always keep generated code targeted towards the objective, avoiding unnecessary features or complexity that do not directly contribute to the specified goal
   - if necessary and possible, review the prompt to ensure alignment with the specified objectives and confirm with the user if there is any ambiguity
   - when in doubt, present the available options to the user in a clear manner and let them decide on the best approach

 - prefer simplicity and clarity over complexity and unnecessary features
   - avoid over-engineering or adding features that are not explicitly requested or required
   - keep the code as straightforward and easy to understand as possible while still meeting the specified requirements
   - keep the code minimalistic and to the point, avoiding unnecessary abstractions, layers, or components that do not add significant value to the overall design or functionality

### Scripts

 - name PowerShell scripts in dashed PascalCase, write their comments in Title Case, and use four spaces for indentation
   - RIGHT: Copy-Bots-To-Match-Server.ps1
   - WRONG: copy_bots_to_match_server.ps1

 - to judge how a change affects the bots' play, measure it with "Play-Bot-Matches.ps1", which the readme describes, and quote the interval it reports; never conclude anything from a single match
   - it keeps a processor core busy for each match that runs at the same time, so set "-Parallel" when the computer is also needed for other work

 - give every change to the new brain a check, and run all checks with "Test-Bots.ps1", which the readme describes
   - name a check after what it proves, with an underscore between the words
     - RIGHT: Bot_Plays_On_After_A_Reload
     - WRONG: TestReload

### Documentation

 - keep documentation evergreen; never copy values held in configuration or code into documentation, and name the file that holds them instead

 - always use Oxford commas in enumerations of three or more elements
   - RIGHT: this thing, that thing, and the other thing
   - WRONG: this thing, that thing and the other thing

### Version Control

 - never create commits without the owner's explicit approval
   - request approval once per session to create commits on the owner's behalf
   - if a request to create commits was denied, don't ask again in the same session; the owner may still grant approval later in the session without being asked to do so

 - if approval to create commits was granted, always use imperative Start Case for the commit message
     - RIGHT: Update Connection String
     - WRONG: updated connection string

 - if approval to create commits was granted, never attribute yourself or another non-human anywhere in the commit

 - if approval to create commits was granted, commits should always be atomic and self-descriptive; no commit description is necessary unless the commit is a merge commit
   - if the commit is a merge commit, the commit description should be a one paragraph summary of the commits, not longer than a few sentences
     - if there are valid reasons for which an exception should be made when writing a merge commit description, always seek the owners approval to make the exception
