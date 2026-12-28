-- What The Use Of An Ability Or An Item Leaves Behind, From Its Reading Alone, Without Anything That Belongs To A Match

-- "GetTraces" Takes A Reading Of "knowledge.lua", And Returns By The Names Of The Projectiles, The Areas, And The States What Each Of Them Tells About The Use; The Table Is Shared, So Nobody May Change It:
--     isCertain       Nothing But The Use Brings It About
--     lateness        How Long After The Use It Can Still Begin, Which Is "math.huge" If That Cannot Be Known; For A Projectile Without Its Flight, Which Is No Longer Than "reach"
--     isRidden        TRUE For A Projectile That Can Carry The Hero, So That The Distance Between Them Does Not Tell How Long It Is On Its Way
--     longest         How Long A State Lasts At Most
--     side            Who Gets A State: The User Itself ("self"), Its Team ("allies"), Or Its Enemies ("enemies")
--
-- This File Takes Nothing From "memory.lua" And "memory_uses.lua", And Only Puts Its Function Beside Theirs

local object = getfenv(0).object
local memory = object.memory

local huge, max, min = math.huge, math.max, math.min

-- What Was Found Already, By The Readings, Which Are Always The Same Tables
local traces = {}

local function GetHighest(list)
    return list ~= nil and max(unpack(list)) or 0
end

-- Returns Whom An Effect Reaches: The User Itself ("self"), Its Team ("allies"), Or Its Enemies ("enemies"), Or Nothing If That Depends On The Use
local function GetSide(effect, reading)
    if effect.on == 'self' or effect.on == 'allies' then
        return effect.on
    elseif effect.on ~= 'target' then
        return not effect.isForAll and 'enemies' or nil
    elseif effect.side ~= nil then
        return effect.side == 'enemy' and 'enemies' or 'allies'
    end

    local targets = reading.targets or ''
    local isForEnemies, isForAllies = targets:find('enemy') ~= nil, targets:find('ally') ~= nil or targets:find('willing') ~= nil

    return isForEnemies ~= isForAllies and (isForEnemies and 'enemies' or 'allies') or nil
end

-- Returns Whether A State Is There For Everybody To Use, Such As A Stun, Because Its Picture Lies In The Folder That All Share And Not Beside It
local function IsShared(stateName)
    local definition = HoN.GetDefinition(stateName)

    return definition ~= nil and (definition.attributes.icon or ''):find('^/shared/') ~= nil
end

-- Returns How Long An Effect Goes On Beginning Again, Each Time With Something New To See That Looks Like The First; If A State Hurts Again And Again, Nothing New Shows That
local function GetRepetition(effect)
    if effect.interval ~= nil then
        return (GetHighest(effect.hits) - 1) * GetHighest(effect.interval)
    end

    return effect.hits ~= nil and effect.state == nil and GetHighest(effect.duration) or 0
end

-- Returns How Long After The Use An Effect Can Still Begin
local function GetLateness(effect, reach)
    local unknown = effect.unknown or {}

    if unknown.delay or unknown.areaDuration or unknown.speed or effect.isByDeath and effect.within == nil then
        return huge
    end

    -- What Comes Once Something Has Died Can Come As Long As That Counts
    local within = effect.trigger == nil and GetHighest(effect.within) or 0

    return GetHighest(effect.delay) + GetRepetition(effect) + within + (effect.speed ~= nil and max(reach, GetHighest(effect.length)) / min(unpack(effect.speed)) * 1000 or 0)
end

function memory.GetTraces(reading)
    if traces[reading] ~= nil then
        return traces[reading]
    end

    local found = {}
    local reach = reading.range ~= nil and GetHighest(reading.range) or huge
    local longestDelay, latest = GetHighest(reading.channelTime), 0
    local isTriggered, isShot, isRidden = false, false, false

    for _, effect in ipairs(reading.effects) do
        -- What Is Passive Is Used Whenever Something Sets It Off, And What Is Switched On Leaves Its Traces As Long As It Is On
        local isByUse = reading.use ~= 'toggle' and (effect.trigger == nil or reading.use == 'passive' and effect.trigger ~= 'always')
        local lateness = GetLateness(effect, reach)

        isTriggered = isTriggered or not isByUse and effect.trigger ~= 'always'
        isShot = isShot or isByUse and effect.speed ~= nil
        isRidden = isRidden or isByUse and effect.speed ~= nil and effect.kind == 'move'

        if isByUse then
            longestDelay = max(longestDelay, GetHighest(effect.delay) + GetRepetition(effect))
            latest = max(latest, lateness)
        end

        if effect.state ~= nil then
            local side = GetSide(effect, reading)
            local trace = found[effect.state] or { isCertain = not IsShared(effect.state), side = side, lateness = 0, longest = 0 }
            local duration = GetHighest(effect.duration)

            for name in pairs((effect.unknown or {}).duration or {}) do
                duration = name == 'removal' and duration or 0
            end

            trace.isCertain = trace.isCertain and isByUse and side ~= nil and side == trace.side
            trace.lateness = max(trace.lateness, lateness + GetHighest(effect.areaDuration))
            trace.longest = max(trace.longest, duration > 0 and duration or huge)
            found[effect.state] = trace
        end
    end

    -- Nobody Knows Which Of The Effects A Projectile Or An Area Belongs To
    for _, name in ipairs(reading.projectiles) do
        found[name] = { isCertain = isShot or not isTriggered, lateness = longestDelay, reach = reach, isRidden = isRidden }
    end

    for _, name in ipairs(reading.areas) do
        found[name] = { isCertain = isShot or not isTriggered, lateness = max(longestDelay, latest) }
    end

    traces[reading] = found

    return found
end
