-- The Root Script Of The Checks' Bots, Which Runs The Brain, And In The First Bot Of A Match The Checks That "Test-Bots.ps1" Has Chosen For It

local object = getfenv(0).object
local playerID = object:GetPlayerID()

-- What The Bots Of A Match Share With Its Checks, And What Outlasts A Script That Is Read Again; "globals" Has The Names Of All Globals From Before The First Brain
if BrainCheck == nil then
    BrainCheck = { playerID = playerID, thinkerID = playerID, bots = {}, replaced = {}, globals = {} }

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

object.checking = { Expect = Expect, WaitFor = WaitFor, Replace = Replace, ReplaceSetting = ReplaceSetting, ReplaceHealth = ReplaceHealth, ClearMap = ClearMap, GetBots = GetBots, ThinkAs = ThinkAs, ReloadScripts = ReloadScripts }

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
    Echo('BOT CHECK ' .. result)
end

-- Runs The Present Check Up To Where It Waits For The Next Frame
function BrainCheck.RunChecks()
    if BrainCheck.running == nil then
        BrainCheck.name = table.remove(BrainCheck.names, 1)

        if BrainCheck.name == nil then
            return
        end

        if checks[BrainCheck.name] == nil then
            EndCheck('FAIL ' .. BrainCheck.name .. ': its file does not put it into "object.checks"')

            return
        end

        BrainCheck.running = coroutine.create(checks[BrainCheck.name])
    end

    local succeeded, reason = coroutine.resume(BrainCheck.running)

    if not succeeded then
        EndCheck('FAIL ' .. BrainCheck.name .. ': ' .. tostring(reason))
    elseif coroutine.status(BrainCheck.running) == 'dead' then
        EndCheck('PASS ' .. BrainCheck.name)
    end
end
