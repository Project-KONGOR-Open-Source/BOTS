-- Checks Of How The Brain Loads And Runs, And Of The First Things That Every Hero Does

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, GetBots, ReloadScripts = checking.Expect, checking.WaitFor, checking.Replace, checking.GetBots, checking.ReloadScripts
local ClearMap, ResetHeroes, LowerHealth, CatchErrors = checking.ClearMap, checking.ResetHeroes, checking.LowerHealth, checking.CatchErrors

local function GetEntityID(hero)
    return Testing.GetPlayerHeroIndex(hero:GetOwnerPlayerID())
end

local function WaitForHero(bot)
    return WaitFor('the hero of ' .. bot:GetName(), 30, function() return bot:GetHeroUnit() end)
end

-- Waits Until Each Of These Bots, Which Belong To One Team And Whose Heroes Stand In Their Base, Has Walked Out And Met The Front Of The Team's Creeps On Its Lane
local function WaitForLane(bots)
    local starts, arrived = {}, {}

    for _, bot in ipairs(bots) do
        starts[bot] = bot:GetHeroUnit():GetPosition()
    end

    WaitFor('every hero to walk to its lane', 180, function()
        local count = 0

        for _, bot in ipairs(bots) do
            local position = bot:GetHeroUnit():GetPosition()

            if bot.brain.lane ~= nil and Vector3.Distance2D(position, starts[bot]) > 4000 then
                arrived[bot] = arrived[bot] or Vector3.Distance2D(position, HoN.GetTeamBotBrain():GetFrontOfCreepWavePosition(bot.brain.lane)) < 1000
            end

            count = count + (arrived[bot] and 1 or 0)
        end

        return count == #bots
    end)
end

-- Returns The Items Of A Hero, With How Many Charges Each Has, As One Text
local function DescribeItems(hero)
    local descriptions = {}

    for _, item in pairs(hero:GetInventory(true)) do
        table.insert(descriptions, item:GetTypeName() .. ' ' .. item:GetCharges())
    end

    table.sort(descriptions)

    return table.concat(descriptions, ', ')
end

-- "ResetHeroes" Gives A Hero Its Starting Items, So Only In A Match That Has Just Begun Can They Be Those That The Brain Has Bought
-- Match From Its Beginning: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Brain_Loads_For_Every_Test_Hero()
    local bots = GetBots(object:GetTeam())

    Expect('the number of bots', #bots, 5)
    Expect('what the root script has set for the hero', object.hero.isSetByRootScript, true)

    for _, bot in ipairs(bots) do
        local name = bot:GetName()
        local hero = WaitForHero(bot)

        Expect('the hero table of ' .. name, type(bot.hero), 'table')

        for _, itemName in ipairs(bot.brain.startingItems) do
            WaitFor(name .. ' to buy ' .. itemName, 30, function() return hero:FindItemInInventory(itemName)[1] end)
        end

        -- With Six Levels, The Highest Slot Comes First And The Others Follow In Order, As Far As The Game Allows Them More Than One Level
        for _ = 1, 5 do
            Testing.LevelUp(GetEntityID(hero))
        end

        WaitFor(name .. ' to learn its abilities', 30, function() return hero:GetAbilityPointsAvailable() == 0 end)

        local levels = {}

        for slot = 0, 3 do
            table.insert(levels, hero:GetAbility(slot):GetLevel())
        end

        Expect('the levels of the abilities of ' .. name, table.concat(levels, ' '), '3 2 0 1')
    end

    WaitForLane(bots)

    -- By Now, Each Of Them Has Had The Time To Buy Everything More Than Once
    for _, bot in ipairs(bots) do
        Expect('how often ' .. bot:GetName() .. ' has bought Item_MinorTotem', #bot:GetHeroUnit():FindItemInInventory('Item_MinorTotem'), 1)
    end
end

function checks.Error_In_One_Frame_Does_Not_Stop_The_Bot()
    local parts = {
        { owner = object.brain, name = 'Observe' },
        { owner = object.brain, name = 'Plan' },
        { owner = object.brain, name = 'Act' }
    }

    local run, logged = {}, CatchErrors()
    local failingPart, mistake

    for _, part in ipairs(parts) do
        local Run = part.owner[part.name]

        Replace(part.owner, part.name, function(...)
            table.insert(run, part.name)

            if part == failingPart then
                error(mistake .. ' in ' .. part.name .. ' made for this check')
            end

            Run(...)
        end)
    end

    for _, part in ipairs(parts) do
        for _, kind in ipairs { 'one mistake', 'another mistake' } do
            local loggedCount = #logged

            run, failingPart, mistake = {}, part, kind

            for _ = 1, 3 do
                coroutine.yield()
            end

            Expect('what ran in three frames with ' .. kind .. ' in ' .. part.name, table.concat(run, ' '), 'Observe Plan Act Observe Plan Act Observe Plan Act')
            Expect('how often ' .. kind .. ' in ' .. part.name .. ' was logged', #logged - loggedCount, 1)

            -- "Test-Bots.ps1" Knows The Brain's Mistakes By These Words
            Expect('where the words "Brain Error: " are in it', logged[#logged]:find('Brain Error: ', 1, true), 1)
        end
    end
end

function checks.Error_In_One_Part_Of_The_Team_Does_Not_Stop_The_Others()
    local teamBrain, logged = HoN.GetTeamBotBrain(), CatchErrors()
    local names, run, failing = {}, {}, nil

    for _, part in ipairs {
        { module = 'memory', name = 'Update' },
        { module = 'memory', name = 'UpdateUses' },
        { module = 'vision', name = 'Update' },
        { module = 'income', name = 'Update' }
    } do
        local owner, name = teamBrain[part.module], part.module .. '.' .. part.name
        local Run = owner[part.name]

        table.insert(names, name)

        Replace(owner, part.name, function()
            table.insert(run, name)

            if failing == name then
                error('a mistake in ' .. name .. ' made for this check')
            end

            Run()
        end)
    end

    local frame = table.concat(names, ' ')

    for _, name in ipairs(names) do
        local loggedCount = #logged

        run, failing = {}, name

        for _ = 1, 3 do
            coroutine.yield()
        end

        Expect('what ran in three frames with a mistake in ' .. name, table.concat(run, ' '), frame .. ' ' .. frame .. ' ' .. frame)
        Expect('how often a mistake in ' .. name .. ' was logged', #logged - loggedCount, 1)
        Expect('where the words "Brain Error: " are in it', logged[#logged]:find('Brain Error: ', 1, true), 1)
    end
end

function checks.Team_That_Fails_To_Give_Out_Its_Lanes_Tries_Again_In_The_Next_Frame()
    local teamBrain, logged = HoN.GetTeamBotBrain(), CatchErrors()
    local map, lanes = teamBrain.map, teamBrain.lanes
    local GetLanes, isUpdated, failCount = map.GetLanes, false, 0

    -- The Others Ask For The Lanes As Well
    Replace(teamBrain.vision, 'Update', function() end)
    Replace(teamBrain.income, 'Update', function() isUpdated = true end)

    Replace(map, 'GetLanes', function()
        failCount = failCount + 1
        error('a mistake in the lanes made for this check')
    end)

    WaitFor('the team to fail', 5, function() return failCount > 0 end)
    isUpdated = false

    for _ = 1, 3 do
        coroutine.yield()
    end

    Expect('how often the team has tried in four frames', failCount, 4)
    Expect('how often its mistake was logged', #logged, 1)
    Expect('whether the other parts have gone on', isUpdated, true)
    Expect('whether the heroes still have their lanes', teamBrain.lanes, lanes)

    map.GetLanes = GetLanes
    coroutine.yield()
    Expect('whether the lanes were given out anew in the next frame', teamBrain.lanes ~= lanes, true)
end

-- What A Module Does In A Frame, Of Which Each Can Fail, With What That Needs; "forecast.Look" Leaves The Bot Without Any Picture Of The Fight
-- Most Of Them Fail In Every Frame, But The Last Three Only When "danger.lua" Looks Anew, And When "health.lua" And "positioning.lua" Decide Anew, Which They Do Now And Then
local moduleParts = {
    { module = 'levels', name = 'Update' },
    { module = 'forecast', name = 'Update' },
    { module = 'forecast', name = 'Look' },
    { module = 'knowledge', name = 'Update' },
    { module = 'health', name = 'Update' },
    { module = 'danger', name = 'Update' },
    { module = 'positioning', name = 'Update' },
    { module = 'journal', name = 'Update' },
    { module = 'farming', name = 'Plan' },
    { module = 'positioning', name = 'GetPlace' },
    { module = 'health', name = 'GetPlan' },
    { module = 'deciding', name = 'Choose' },
    { module = 'health', name = 'GetWayHome' },
    { module = 'farming', name = 'Act' },
    { module = 'map', name = 'GetEnemyTowers' },
    { module = 'danger', name = 'GetQuietTime' },
    { module = 'danger', name = 'AddLosses' }
}

-- Has One Part After The Other Fail In Every Frame, And The Reasons Of Everything That The Bot Writes Down, While "Do" Looks At What The Hero Still Does, And Returns How Many Of Them Have Really Failed
-- How Many Mistakes Were Logged Would Not Tell That, Since The Bot Logs None That Another Check Has Made Before
local function FailOneByOne(Do)
    local logged, failing = CatchErrors(), nil
    local failed, failedCount = {}, 0

    local function MakeMistake()
        if not failed[failing] then
            failed[failing], failedCount = true, failedCount + 1
        end

        error('a mistake in ' .. failing .. ' made for this check')
    end

    for _, part in ipairs(moduleParts) do
        local owner, name = object[part.module], part.module .. '.' .. part.name
        local Run = owner[part.name]

        Replace(owner, part.name, function(...)
            if failing == name then
                MakeMistake()
            end

            return Run(...)
        end)
    end

    local Note = object.journal.Note

    Replace(object.journal, 'Note', function(subject, choice, GetReasons, ...)
        return Note(subject, choice, failing == 'the reasons' and MakeMistake or GetReasons, ...)
    end)

    local names = { 'the reasons' }

    for _, part in ipairs(moduleParts) do
        table.insert(names, part.module .. '.' .. part.name)
    end

    for _, name in ipairs(names) do
        local loggedCount = #logged

        Do(name, function() failing = name end)
        failing = nil

        -- A Module That Has Failed Is Not Asked Again At Once
        local endTime = HoN.GetGameTime() + object.brain.restingTime + 500

        WaitFor('the end of what ' .. name .. ' has brought about', 5, function() return HoN.GetGameTime() >= endTime end)

        -- What Is Only Asked In Some Frames Has Failed In None Of Them If The Hero Did Something Else
        Expect('how often a mistake in ' .. name .. ' was logged at most', #logged - loggedCount <= 1, true)
    end

    return failedCount
end

function checks.Hurt_Hero_Goes_Home_Whatever_Fails()
    ClearMap()

    -- Without A Tree, And With Somebody Who Always Hits The Hero Before Its Potion Heals It, It Is Best To Go Home, Which The Bot Knows Only After It Has Judged What The Hero Carries
    Replace(HoN, 'GetTreesInRadius', function() return {} end)
    Replace(object.danger, 'GetQuietTime', function() return 0 end)

    local start = object.map.GetLanePosition('middle', 5000)
    local hero, heroID = ResetHeroes { player = object, position = start }
    local well = object.health.GetWell().position

    local failedCount = FailOneByOne(function(name, Fail)
        Testing.Refresh(heroID)
        Testing.SetPosition(heroID, start.x, start.y)
        WaitFor('the hero to feel well before ' .. name .. ' fails', 5, function() return Vector3.Distance2D(hero:GetPosition(), start) < 300 and not object.health.IsGoingHome() end)

        local distance = Vector3.Distance2D(hero:GetPosition(), well)

        Fail()

        -- A Healthy Hero Asks For What One On Its Way Home Does Not
        for _ = 1, 3 do
            coroutine.yield()
        end

        LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.15)

        -- One That Turns Back Again And Again Comes A Little Nearer Too
        WaitFor('the hurt hero to go home although ' .. name .. ' fails', 10, function() return Vector3.Distance2D(hero:GetPosition(), well) < distance - 2000 end)
    end)

    -- Those Of The Modules, And The Reasons
    Expect('how many of the parts have failed', failedCount, #moduleParts + 1)
end

function checks.Hero_Goes_To_Its_Lane_Whatever_Fails()
    local former, later = object.map.GetLanePosition('middle', 2800), object.map.GetLanePosition('middle', 4500)
    local AddLosses = object.danger.AddLosses
    local meeting, safeTime = former, 0

    ClearMap()
    Replace(object.map, 'GetCreepMeeting', function() return Vector3.Create(meeting.x, meeting.y) end)
    Replace(object.danger, 'AddLosses', function(...) return object.danger.GetLook().time < safeTime and math.huge or AddLosses(...) end)

    local hero, heroID = ResetHeroes { player = object, position = former }

    FailOneByOne(function(name, Fail)
        meeting, safeTime = former, math.huge
        Testing.Refresh(heroID)
        Testing.SetPosition(heroID, former.x, former.y)
        WaitFor('the hero to flee before ' .. name .. ' fails', 5, function() return Vector3.Distance2D(hero:GetPosition(), former) < 300 and object.health.IsGoingHome() end)

        -- What The Bot Saw Before The Mistake Is Deadly Everywhere, And Nothing Of It Holds Any More
        Fail()
        meeting, safeTime = later, HoN.GetGameTime()
        coroutine.yield()
        Testing.OrderHold(heroID)
        Testing.SetPosition(heroID, former.x, former.y)
        WaitFor('the hero to walk to where the creeps meet although ' .. name .. ' fails', 10, function() return Vector3.Distance2D(hero:GetPosition(), later) < 1000 end)
    end)
end

function checks.Hero_Goes_Where_The_Creeps_Met_Last_When_The_Map_Fails()
    ClearMap()

    local start = object.map.GetLanePosition('middle', 2500)
    local hero, heroID = ResetHeroes { player = object, position = start }
    local well = object.health.GetWell().position
    local distance = Vector3.Distance2D(start, well)

    CatchErrors()
    WaitFor('the hero to know where the creeps meet', 5, function() return object.brain.destination end)
    Replace(object.map, 'GetCreepMeeting', function() error('a mistake in the map made for this check') end)
    coroutine.yield()
    Testing.OrderHold(heroID)
    Testing.SetPosition(heroID, start.x, start.y)
    WaitFor('the hero to walk to its lane although the map fails', 10, function() return Vector3.Distance2D(hero:GetPosition(), well) > distance + 800 end)
end

function checks.Mistakes_That_Are_Never_The_Same_Do_Not_Fill_The_Log()
    local logged, failCount = CatchErrors(), 0

    Replace(object.knowledge, 'Update', function()
        failCount = failCount + 1
        error('mistake number ' .. failCount .. ' made for this check')
    end)

    WaitFor('a hundred different mistakes', 30, function() return failCount >= 100 end)

    if #logged < 10 or #logged > 60 then
        error('of ' .. failCount .. ' different mistakes, ' .. #logged .. ' are in the log')
    end

    -- From Now On, This Bot Would Log No Mistake At All
    ReloadScripts()
end

function checks.Combat_Event_Is_There_For_One_Frame()
    local Observe = object.brain.Observe
    local seen = 0

    Replace(object.brain, 'Observe', function()
        for _, event in ipairs(object.brain.events) do
            if event.Type == 'Made_For_This_Check' then
                seen = seen + 1
            end
        end

        Observe()
    end)

    object:oncombatevent({ Type = 'Made_For_This_Check' })

    for _ = 1, 3 do
        coroutine.yield()
    end

    Expect('in how many frames the event was there', seen, 1)
end

function checks.Bot_Plays_On_After_A_Reload()
    local hero = WaitForHero(object)
    local entityID = GetEntityID(hero)

    -- Takes The Hero Back To Its Base, Wherever It Is, And Follows It To Its Lane
    local function StartOver(bot)
        Testing.Kill(entityID)
        coroutine.yield()
        Testing.RespawnHero(entityID)
        Testing.LevelUp(entityID)
        WaitForLane({ bot })
        Expect('the points for abilities that are left', hero:GetAbilityPointsAvailable(), 0)

        return DescribeItems(hero)
    end

    local items = StartOver(object)

    ReloadScripts()

    local bot = GetBots(hero:GetTeam())[1]

    Expect('that the script was read again', bot ~= object, true)
    Expect('the items after the scripts were read again', StartOver(bot), items)
end

-- Collects The Tables And Functions That Can Be Reached From A Table, With The Names Of The Fields That Lead To Them
local function CollectContents(owner, path, contents)
    for field, value in pairs(owner) do
        local isTable = type(value) == 'table'

        -- The Game's Own Objects Have A Metatable, And Every Bot May Hold Them
        if (isTable or type(value) == 'function') and getmetatable(value) == nil and contents[value] == nil then
            contents[value] = path .. '.' .. tostring(field)

            if isTable then
                CollectContents(value, contents[value], contents)
            end
        end
    end

    return contents
end

function checks.Both_Teams_Share_Nothing()
    local bot, enemy = GetBots(HoN.GetLegionTeam())[1], GetBots(HoN.GetHellbourneTeam())[1]

    WaitForHero(bot)
    WaitForHero(enemy)

    local contents = CollectContents(bot, 'object', {})

    for value, path in pairs(CollectContents(enemy, 'object', {})) do
        if contents[value] ~= nil then
            error('both teams have "' .. path .. '"')
        end
    end

    for name in pairs(_G) do
        if not BrainCheck.globals[name] then
            error('a script made the global "' .. tostring(name) .. '"')
        end
    end
end
