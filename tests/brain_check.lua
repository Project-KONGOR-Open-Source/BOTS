-- The Root Script Of The Checks' Bots, Which Runs The Brain, And In The First Bot Of A Match The Checks That "Test-Bots.ps1" Has Chosen For It

local object = getfenv(0).object
local playerID = object:GetPlayerID()

-- What The Bots Of A Match Share With Its Checks, And What Outlasts A Script That Is Read Again; "globals" Has The Names Of All Globals From Before The First Brain
if BrainCheck == nil then
    BrainCheck = { playerID = playerID, thinkerID = playerID, bots = {}, acts = {}, replaced = {}, globals = {} }

    for name in pairs(_G) do
        BrainCheck.globals[name] = true
    end
end

BrainCheck.bots[playerID] = object

-- One Bot Has Something Particular To Its Hero, As A Hero's Root Script Sets It, And The Others Have Nothing
if playerID == BrainCheck.playerID then
    object.hero = { isSetByRootScript = true }
end

runfile '/bots/brain/brain.lua'

-- "Test-Bots.ps1" Makes This Setting, Which Names The Script That Loads The Checks Of The Match; In Any Other Match, The Checks' Bots Only Play
local checkScript = Cvar.GetCvar('bot_checkScript')

-- A Brain That Did Not Load Has Its Mistake In The Log, And Leaves Nothing To Check
if checkScript == nil or object.onthink == nil then
    return
end

-- What The Bot Does While No Check Holds It Back
BrainCheck.acts[playerID] = object.brain.Act

local think = object.onthink

function object:onthink(variables)
    think(self, variables)

    if playerID == BrainCheck.thinkerID and BrainCheck.RunChecks ~= nil then
        BrainCheck.RunChecks()
    end
end

if playerID ~= BrainCheck.playerID then
    return
end

-----------------------------------------------------------------------------
-- What The Checks Are Written With
-----------------------------------------------------------------------------

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, heroes, gadgets, alive = 0x01, 0x04, 0x10, 0x20

-- Longer Than Any Hero Needs From One Swing To The Next, In Milliseconds
local longestSwingInterval = 2000

-- Even Ground Without Trees, Away From The Lanes And From The Camps Of The Jungle, With Room To The East, Where Nobody Disturbs A Check
local arena = Vector3.Create(11700, 6300)

local function Expect(what, actual, expected)
    if actual ~= expected then
        error(what .. ': expected ' .. tostring(expected) .. ', got ' .. tostring(actual), 2)
    end
end

-- Lets The Match Go On Until The Condition Holds, And Returns What It Returned; The Check Fails After The Given Seconds Of Game Time
local function WaitFor(what, seconds, condition)
    local deadline = HoN.GetGameTime() + seconds * 1000
    local result = condition()

    while not result do
        if HoN.GetGameTime() >= deadline then
            error('waited ' .. seconds .. ' seconds for ' .. what, 2)
        end

        coroutine.yield()
        result = condition()
    end

    return result
end

-- Gives A Field Of A Table Another Value Until The Check Is Over, Whether Or Not It Passes
local function Replace(owner, field, value)
    local formerValue = rawget(owner, field)

    table.insert(BrainCheck.replaced, function() owner[field] = formerValue end)
    owner[field] = value
end

-- Keeps The Mistakes Of The Brain That A Check Makes On Purpose, By The Words "made for this check", Out Of The Log Of The Match Server Until The Check Is Over, And Returns The List Into Which They Go Instead
local function CatchErrors()
    local echo, logged = Echo, {}

    Replace(_G, 'Echo', function(text)
        if text:find('made for this check', 1, true) then
            table.insert(logged, text)
        else
            echo(text)
        end
    end)

    table.insert(BrainCheck.replaced, function() BrainCheck.restingEnd = HoN.GetGameTime() + object.brain.restingTime end)

    return logged
end

-- Notes Until The Check Is Over What Anybody Asks Of Units That Are Gone, About Which The Match Server Only Warns, And Returns The List Into Which The Names Of These Questions Go; Any Unit That Is Still There Will Do To Find Them
local function CatchLostQuestions(unit)
    local questions, asked = getmetatable(unit).__index, {}

    for name, Ask in pairs(questions) do
        if name ~= 'IsValid' and type(Ask) == 'function' then
            Replace(questions, name, function(subject, ...)
                if subject ~= nil and not subject:IsValid() then
                    table.insert(asked, name)
                end

                return Ask(subject, ...)
            end)
        end
    end

    return asked
end

-- Gives A Setting Of The Match Server Another Value Until The Check Is Over, Whether Or Not It Passes
local function ReplaceSetting(name, value)
    local setting = Cvar.GetCvar(name)
    local formerValue = setting:GetString()

    table.insert(BrainCheck.replaced, function() setting:Set(formerValue) end)
    setting:Set(value)
end

-- Has The Forecast Of This Bot Tell Healths That The Check Chooses: "healths" Has A Function For Each Creep, Which Takes A Time And The Future That The Bot Asks About, If Any, And Returns The Lowest And The Highest Health, Or One For Both
local function ReplaceHealth(healths)
    local forecast = object.forecast
    local GetHealth, GetFallTime = forecast.GetHealth, forecast.GetFallTime

    Replace(forecast, 'GetHealth', function(creep, time, future)
        if healths[creep] == nil then
            return GetHealth(creep, time, future)
        end

        local lowest, highest = healths[creep](time, future)

        return lowest, highest or lowest
    end)

    Replace(forecast, 'GetFallTime', function(creep, health, isHighest, future)
        if healths[creep] == nil then
            return GetFallTime(creep, health, isHighest, future)
        end

        local start, horizon = HoN.GetGameTime(), object.sight.horizon

        local function HasFallen(time)
            local lowest, highest = forecast.GetHealth(creep, time, future)

            return (isHighest and highest or lowest) <= health
        end

        if not HasFallen(start) and not HasFallen(start + horizon) then
            return nil
        end

        for time = start, start + horizon, object.attack.stepLength do
            if HasFallen(time) then
                return time
            end
        end
    end)
end

-- Leaves The Map To A Check That Puts Its Own Creeps Somewhere, With No Other Creeps And No New Waves Until It Is Over
local function ClearMap()
    -- In A Match That Begins While No Waves Come, None Ever Comes, Not Even For The Checks After This One
    WaitFor('the match to begin', 180, function() return HoN.GetMatchTime() > 0 end)
    ReplaceSetting('sv_spawnCreeps', 'false')
    ReplaceSetting('g_spawnNeutrals', 'false')
    Testing.KillCreeps()
    Testing.KillNeutrals()

    -- Units See Less Far At Night, Which Would Otherwise Fall At Another Moment With Each Check That Is Added
    Testing.SetTimeOfDawn(HoN.GetMatchTime())
    coroutine.yield()
end

-- Returns The Bots Of A Team, In The Order Of Its Line-Up
local function GetBots(team)
    local bots = {}

    for _, bot in pairs(BrainCheck.bots) do
        if bot:GetTeam() == team then
            table.insert(bots, bot)
        end
    end

    table.sort(bots, function(first, second) return first:GetPlayerID() < second:GetPlayerID() end)

    return bots
end

local function GetEnemyTeam()
    return object:GetTeam() == HoN.GetLegionTeam() and HoN.GetHellbourneTeam() or HoN.GetLegionTeam()
end

-- Waits Until A Bot Has Weighed Anew Where Its Hero Is, And Who Could Attack It There
local function WaitForLook(bot)
    local lookCount = bot.danger.GetLookCount()

    WaitFor(bot:GetName() .. ' to look around', 5, function() return bot.danger.GetLookCount() > lookCount end)
end

-- Returns The Number By Which "Testing" Knows The Hero Of A Bot
local function GetHeroID(bot)
    return Testing.GetPlayerHeroIndex(bot:GetPlayerID())
end

-- Puts A New Hero Of This Type Into The Base Of A Bot, In The Place Of The One That It Has
local function ExchangeHero(bot, heroName)
    local playerID, formerID = bot:GetPlayerID(), GetHeroID(bot)
    local heroID = Testing.SpawnUnit(heroName, playerID, bot:GetTeam(), arena.x, arena.y)

    Testing.SetPlayerHero(playerID, heroID)
    Testing.RespawnHero(heroID)
    Testing.Delete(formerID)
end

-- Gives A Bot Another Hero Until The Check Is Over, Whether Or Not It Passes; After That, It Has A New One Of The Type That It Had Before
local function ReplaceHero(bot, heroName)
    local formerName = bot:GetHeroUnit():GetTypeName()

    table.insert(BrainCheck.replaced, function() ExchangeHero(bot, formerName) end)
    ExchangeHero(bot, heroName)
end

-- Takes Away Whatever Fights For A Hero, Such As A Copy, A Summoned Unit, Or A Ward, And Every Hero That Nobody Plays, Which Would Go On Fighting When The Hero Has Died; Until The Check Is Over, No Bot Gives Its Hero An Order Any More
local function DeleteFollowers(bots)
    local isHeroID, isTypeOfPlayers, lookCount = {}, {}, 0

    for _, bot in ipairs(bots) do
        local hasLooked = false

        isHeroID[GetHeroID(bot)] = true

        -- "Testing" Does Not Tell Whom Something Belongs To, And The Game Shows All That A Team Has Only To The Bots Of That Team
        Replace(bot.brain, 'Act', function()
            if hasLooked then
                return
            end

            for _, unit in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, units + heroes + gadgets + alive)) do
                -- A Hero That Nobody Plays Belongs To Nobody
                if unit:GetOwnerPlayerID() ~= nil or unit:IsHero() then
                    isTypeOfPlayers[unit:GetTypeName()] = true
                end
            end

            hasLooked, lookCount = true, lookCount + 1
        end)
    end

    WaitFor('the bots to look for what fights for their heroes', 5, function() return lookCount == #bots end)

    for _, entity in pairs(Testing.GetWorldEntityList()) do
        if not isHeroID[entity.entityID] and isTypeOfPlayers[Testing.GetEntityInfo(entity.entityID).typeName] then
            Testing.Delete(entity.entityID)
        end
    end
end

-- Has Every Hero Begin Anew In Its Base, At The First Level, Unhurt, And Ready, So That Nothing Is Left Of What Earlier Checks Did To It Or Had It Do; Until The Check Is Over, No Bot Gives Its Hero An Order Any More
-- What "options" Can Have: "player" Is A Bot That Goes On Playing, "position" Is Where Its Hero Stands Then, And "items" Are The Names Of All That The Hero Carries, Which Otherwise Is What A Hero Buys At The Beginning Of A Match
-- Returns The Hero Of The Player, Or The One Of This Bot If Nobody Goes On Playing, And The Number By Which "Testing" Knows It
local function ResetHeroes(options)
    options = options or {}

    -- After "ReloadScripts", This Bot Is Another One
    local player = options.player or BrainCheck.bots[BrainCheck.playerID]
    local bots, sellerCount = {}, 0

    for _, bot in pairs(BrainCheck.bots) do
        table.insert(bots, bot)
        WaitFor('the hero of ' .. bot:GetName(), 30, function() return bot:GetHeroUnit() end)
    end

    DeleteFollowers(bots)

    if options.items ~= nil then
        Replace(player.brain, 'startingItems', options.items)
    end

    for _, bot in ipairs(bots) do
        local hasOffered, hasSold = false, false

        -- Only The Bot Itself Knows What Its Hero Carries, Which It Can Sell Only At Its Base
        Replace(bot.brain, 'Act', function()
            local hero = bot:GetHeroUnit()

            if hasSold or not hero:IsAlive() or not hero:GetStashAccess() then
                return
            end

            hasSold = next(hero:GetInventory()) == nil
            sellerCount = sellerCount + (hasSold and 1 or 0)

            for slot, item in pairs(hero:GetInventory()) do
                hero:SellBySlot(slot)

                -- What Is Still There After It Was Offered Cannot Be Sold, Such As What Some Maps Give Away
                if hasOffered then
                    bot:OrderPosition(hero, 'DropItem', hero:GetPosition(), 'none', item)
                end
            end

            hasOffered = true
        end)

        Testing.Kill(GetHeroID(bot))
    end

    local deathTime = HoN.GetGameTime()

    -- A Hero That Has Struck Has To Wait For Its Next Swing, And For As Long, A Bot That Does Not See It Expects That Swing, And Keeps Away
    WaitFor('the strikes of earlier checks to be forgotten', 5, function() return HoN.GetGameTime() >= deathTime + longestSwingInterval end)

    -- Where The Hero Wants To Stand While It Is Still At Its Base Would Draw It There Later
    local Plan = player.brain.Plan

    Replace(player.brain, 'Plan', function() end)

    for _, bot in ipairs(bots) do
        Testing.RespawnHero(GetHeroID(bot))

        -- A Hero That Forgets What It Has Learned While It Is Dead Comes Back Hurt
        Testing.ResetExperience(GetHeroID(bot))
    end

    WaitFor('the heroes to sell or drop what they carry', 10, function() return sellerCount == #bots end)

    -- What A Hero Drops Lies There In A Chest
    for _, entity in pairs(Testing.GetWorldEntityList()) do
        if Testing.GetEntityInfo(entity.entityID).typeName == 'Entity_Chest' then
            Testing.Delete(entity.entityID)
        end
    end

    for _, bot in ipairs(bots) do
        for _, itemName in ipairs(bot.brain.startingItems) do
            Testing.GiveItem(GetHeroID(bot), itemName)
        end

        Testing.Refresh(GetHeroID(bot))
        Replace(bot.brain, 'Act', function() end)
    end

    if options.position ~= nil then
        Testing.SetPosition(GetHeroID(player), options.position.x, options.position.y)
        coroutine.yield()
    end

    -- The Well Would Still Heal The Hero For A While
    Testing.ClearStates(GetHeroID(player))
    coroutine.yield()

    WaitForLook(player)
    Replace(player.brain, 'Plan', Plan)

    if options.player ~= nil then
        Replace(player.brain, 'Act', BrainCheck.acts[player:GetPlayerID()])
    end

    return player:GetHeroUnit(), GetHeroID(player)
end

-- Puts Creeps Where They Stay, Each Given As "team", "kind", And "position", And Returns Them Once The Bot Sees Them, With The Numbers By Which "Testing" Knows Them
local function SpawnCreeps(descriptions)
    local creeps, creepIDs, typeNames = {}, {}, {}

    -- A Creep That The Check Has Just Deleted Is Still There Until The Next Frame
    coroutine.yield()

    for index, description in ipairs(descriptions) do
        typeNames[index] = (description.team == HoN.GetLegionTeam() and 'Creep_Legion' or 'Creep_Hellbourne') .. description.kind
        creepIDs[index] = Testing.SpawnUnit(typeNames[index], -1, description.team, description.position.x, description.position.y)
        Testing.OrderHold(creepIDs[index])
    end

    WaitFor('the creeps to come into sight', 5, function()
        for index, description in ipairs(descriptions) do
            creeps[index] = nil

            for _, unit in pairs(HoN.GetUnitsInRadius(description.position, 10, units + alive)) do
                if unit:GetTypeName() == typeNames[index] then
                    creeps[index] = unit
                end
            end

            if creeps[index] == nil then
                return false
            end
        end

        return true
    end)

    -- In The Frame In Which A Creep Is Put Somewhere, The Bots Have Thought Already, Without It
    coroutine.yield()

    return creeps, creepIDs
end

-- Does The Same With A Single Creep
local function SpawnCreep(team, kind, position)
    local creeps, creepIDs = SpawnCreeps { { team = team, kind = kind, position = position } }

    return creeps[1], creepIDs[1]
end

-- Takes Health From A Unit Until It Has Hardly More Than This; Damage Counts Only At The End Of A Frame
local function LowerHealth(unit, entityID, health)
    while unit:GetHealth() > health + 1 do
        Testing.DamageEntity(entityID, unit:GetHealth() - health)
        coroutine.yield()
    end
end

-- Lets The Check Go On In The Frames Of Another Bot Until It Is Over, Since The Game Tells A Bot Only What Its Own Team Can See
local function ThinkAs(bot)
    BrainCheck.thinkerID = bot:GetPlayerID()
    coroutine.yield()
end

-- Has The Match Server Read All Scripts Again; The Check Goes On, But "object" And Whatever Else It Has Got From A Bot Before Are Then Those Of The Old Scripts
local function ReloadScripts()
    local reloaded = BrainCheck.bots[BrainCheck.playerID]

    -- A Script Cannot Be Thrown Away While It Runs, But A Thread Goes On Between The Frames Of The Bots
    newthread(function()
        yield()
        Cmd('ReloadTeamBots')
        Cmd('ReloadBots')
    end)

    WaitFor('the scripts to be read again', 30, function() return BrainCheck.bots[BrainCheck.playerID] ~= reloaded end)
end

object.checking = {
    Expect = Expect,
    WaitFor = WaitFor,
    WaitForLook = WaitForLook,
    Replace = Replace,
    CatchErrors = CatchErrors,
    CatchLostQuestions = CatchLostQuestions,
    ReplaceSetting = ReplaceSetting,
    ReplaceHealth = ReplaceHealth,
    ReplaceHero = ReplaceHero,
    ClearMap = ClearMap,
    ResetHeroes = ResetHeroes,
    SpawnCreeps = SpawnCreeps,
    SpawnCreep = SpawnCreep,
    LowerHealth = LowerHealth,
    GetBots = GetBots,
    GetEnemyTeam = GetEnemyTeam,
    GetHeroID = GetHeroID,
    ThinkAs = ThinkAs,
    ReloadScripts = ReloadScripts,
    arena = arena
}

runfile '/bots/scene.lua'

local checks = {}

-- The Files Put Their Checks Into This Table, Which Refuses Whatever "Test-Bots.ps1" Has Missed Or Would Take For Another Check
object.checks = setmetatable({}, {
    __newindex = function(_, name, check)
        if not object.foundChecks[name] then
            error('"' .. tostring(name) .. '" is not written as "function checks.Name()" at the start of a line, so it would never run', 2)
        elseif checks[name] ~= nil then
            error('two checks are named "' .. name .. '"', 2)
        end

        checks[name] = check
    end
})

-- Sets "object.foundChecks" And "object.chosenChecks", And Runs The Files That Hold The Checks
runfile(checkScript:GetString())

-----------------------------------------------------------------------------
-- Running Them
-----------------------------------------------------------------------------

BrainCheck.names = BrainCheck.names or object.chosenChecks

local function EndCheck(result)
    -- The Last Value That Was Replaced Comes First, Since The Same One Can Have Been Replaced More Than Once
    for index = #BrainCheck.replaced, 1, -1 do
        BrainCheck.replaced[index]()
    end

    BrainCheck.replaced = {}
    BrainCheck.running, BrainCheck.thinkerID = nil, BrainCheck.playerID
    Echo('BOT CHECK ' .. BrainCheck.frameCount * object.attack.stepLength .. ' ' .. result)
end

-- Runs The Present Check Up To Where It Waits For The Next Frame
function BrainCheck.RunChecks()
    -- A Part Of The Brain That The Last Check Had Fail Would Still Rest In The Next One
    if BrainCheck.running == nil and HoN.GetGameTime() < (BrainCheck.restingEnd or 0) then
        return
    end

    if BrainCheck.running == nil then
        BrainCheck.name = table.remove(BrainCheck.names, 1)

        if BrainCheck.name == nil then
            return
        end

        BrainCheck.frameCount = 0

        if checks[BrainCheck.name] == nil then
            EndCheck('FAIL ' .. BrainCheck.name .. ': its file does not put it into "object.checks"')

            return
        end

        BrainCheck.running = coroutine.create(checks[BrainCheck.name])
    end

    -- The Wait For The Match To Begin Is Not The Doing Of The First Check, And A Scene Turns The Clock Of The Match Forward
    if HoN.GetMatchTime() > 0 then
        BrainCheck.frameCount = BrainCheck.frameCount + 1
    end

    local succeeded, reason = coroutine.resume(BrainCheck.running)

    if not succeeded then
        EndCheck('FAIL ' .. BrainCheck.name .. ': ' .. tostring(reason))
    elseif coroutine.status(BrainCheck.running) == 'dead' then
        EndCheck('PASS ' .. BrainCheck.name)
    end
end
