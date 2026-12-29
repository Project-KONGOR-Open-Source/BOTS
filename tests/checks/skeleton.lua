-- Checks Of How The Brain Loads And Runs, And Of The First Things That Every Hero Does

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, GetBots, ReloadScripts = checking.Expect, checking.WaitFor, checking.Replace, checking.GetBots, checking.ReloadScripts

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
    -- Handing The Level Over Is A Part Of The Frame Too, And Is Replaced Where It Ends
    local parts = {
        { owner = object.levels, name = 'Set' },
        { owner = object.brain, name = 'Observe' },
        { owner = object.brain, name = 'Plan' },
        { owner = object.brain, name = 'Act' }
    }

    local echo = Echo
    local run, logged = {}, {}
    local failingPart, mistake

    Replace(_G, 'Echo', function(text)
        if text:find('made for this check', 1, true) then
            table.insert(logged, text)
        else
            echo(text)
        end
    end)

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
            run, logged = {}, {}
            failingPart, mistake = part, kind

            for _ = 1, 3 do
                coroutine.yield()
            end

            Expect('what ran in three frames with ' .. kind .. ' in ' .. part.name, table.concat(run, ' '), 'Set Observe Plan Act Set Observe Plan Act Set Observe Plan Act')
            Expect('how often ' .. kind .. ' in ' .. part.name .. ' was logged', #logged, 1)

            -- "Test-Bots.ps1" Knows The Brain's Mistakes By These Words
            Expect('where the words "Brain Error: " are in it', logged[1]:find('Brain Error: ', 1, true), 1)
        end
    end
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
