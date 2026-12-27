-- What An Enemy Can Use Again, From What The Team Has Seen It Use

-- Gives Each Enemy That "memory.lua" Knows The Function "IsReady(typeName)", Which Returns Whether The Hero Can Use This Ability Or This Item, As Far As The Team Knows
-- It Is FALSE If The Hero Is Too Low For The Ability, Or If A Use Was Seen And Even The Shortest Cooldown That It Can Have Had Is Not Over; Whoever Saw Nothing Knows Nothing, So It Is TRUE Then
--
-- From "memory.lua", This File Takes "enemies" With The Fields "unit", "level", And "items" Of Each Enemy
-- From "memory_traces.lua", It Takes "GetTraces", Which Tells What A Use Leaves Behind
-- "UpdateUses" Looks At Everything Again, And The Team's Brain Calls It In Every Frame After "Update"
--
-- A Use Is Seen By Its Projectile, By Its Area, Or By Its State On A Hero; What Shows None Of Them, Or One That Could Come From Something Else As Well, Always Counts As Ready
-- So Does Whatever Something Else Of The Hero Can Set Back, And Whatever A State Lets The Hero Use A Second Time, As Long As It Lasts
-- So Does, For A Moment, What Has Something New That Can Change It, Until "knowledge.lua" Has Read Bit By Bit What Comes Of It
-- An Item That Was Bought Or Handed Over Out Of Sight Is Unknown Until The Hero Is Seen Again, And So Is A Rune That Sets Back All Cooldowns

local object = getfenv(0).object
local memory = object.memory
local knowledge = object.knowledge

local huge, max, min = math.huge, math.max, math.min
local Distance2D = Vector3.Distance2D

local everywhere = Vector3.Create()
local stepLength = HoN.GetFrameLength()
local enemyTeam = object:GetTeam() == HoN.GetLegionTeam() and HoN.GetHellbourneTeam() or HoN.GetLegionTeam()

-- Projectiles Can Be Gone After A Few Frames, But States Stay Longer
local stateInterval = 100
local nextStateTime, lastStateTime = 0, 0

-- The Places Of A Hero's Abilities In Its Definition
local lastAbilitySlot = 8

-- What Only This File Knows Of Each Enemy, By The Name Of The Hero
local users = {}

-- Who Can Have Left A Trace, By The Name Of The Projectile, The Area, Or The State; Is Worked Out Again Whenever Somebody Has Something New
local suspects = {}

-- What Is There At The Moment, And Since When: The Areas Of The Enemy, And The States Of Each Of The Team's Heroes
local areaScene = { entries = {}, time = 0 }
local ownScenes = {}

-- What Each Ability, Item, And State Changes For The Abilities Of The Hero That Has It
local gifts = {}

-----------------------------------------------------------------------------
-- Who Can Have Left A Trace
-----------------------------------------------------------------------------

-- Returns The Only Use That Can Have Left A Trace, Or Nothing If There Are Several, Or If It Could Come From Something Else
-- "user" Is The Only One That Can Have Left It, If That Is Known, And "bearer" The Enemy That Has A State, Or FALSE For A Hero Of The Team
local function FindUse(typeName, user, bearer)
    if suspects[typeName] == nil then
        suspects[typeName] = {}

        for _, suspect in pairs(users) do
            for _, thing in pairs(suspect.things) do
                local trace = thing.isThere and thing.versions ~= nil and memory.GetTraces(thing.versions[1].reading)[typeName]

                if trace then
                    table.insert(suspects[typeName], { user = suspect, thing = thing, trace = trace })
                end
            end
        end
    end

    local found

    for _, suspect in ipairs(suspects[typeName]) do
        local side = suspect.trace.side
        local isPossible = user == nil or suspect.user == user

        if bearer == false then
            isPossible = side == nil or side == 'enemies'
        elseif bearer ~= nil then
            isPossible = side == nil or side == 'allies' or side == 'self' and suspect.user == bearer
        end

        if isPossible then
            if found ~= nil or not suspect.trace.isCertain then
                return nil
            end

            found = suspect
        end
    end

    return found
end

-----------------------------------------------------------------------------
-- How Long A Cooldown Lasts At Least
-----------------------------------------------------------------------------

-- Returns The Shortest Cooldown At Any Level That The Hero Can Have Learned, And "math.huge" If It Is Too Low For All Of Them
local function GetShortestCooldown(user, reading)
    local shortest = huge

    for level = 1, reading.levels do
        if reading.requiredLevel == nil or user.enemy.level >= reading.requiredLevel[level] then
            shortest = min(shortest, reading.cooldown ~= nil and reading.cooldown[level] or 0)
        end
    end

    return shortest
end

-- Returns The Shortest Cooldown That The Last Use Can Have Had, With Whatever Can Have Changed It Then Or Changes It Now
local function GetCooldown(user, thing, time)
    local shortest = huge

    for _, version in ipairs(thing.versions) do
        local cooldown, state = GetShortestCooldown(user, version.reading), version.state

        -- One That Lets The Hero Use It A Second Time Has No Cooldown, But The First Use Has
        if state == nil or time < state.ending or cooldown > 0 and thing.useTime >= state.beginning and thing.useTime < state.ending then
            shortest = min(shortest, cooldown)
        end
    end

    return shortest * (1 - thing.reduction)
end

local function IsReady(user, typeName)
    local thing = user.things[typeName]

    if thing == nil or thing.versions == nil or thing.isWaiting then
        return true
    end

    local time = HoN.GetGameTime()
    local cooldown = GetCooldown(user, thing, time)

    return cooldown < huge and time >= thing.useTime + cooldown
end

-- Notes The Earliest Time At Which A Use Can Have Been That Left A Trace, Unless The Trace Can Still Come From The Use Before
local function NoteUse(use, time)
    local user, thing = use.user, use.thing

    -- Whatever Has Left This Trace Can Have Been Set Back Since, Also When The Trace Is Still There Later And What Could Do So Is Gone
    if user.setBack.any or user.setBack[thing.typeName] then
        thing.earliestTime = HoN.GetGameTime()
    end

    if time < thing.earliestTime then
        return
    end

    local isAgain = false

    for _, version in ipairs(thing.versions) do
        local state = version.state

        if state ~= nil and time < state.ending and GetShortestCooldown(user, version.reading) == 0 then
            time, isAgain = min(time, state.beginning), true
        end
    end

    -- A Second Use Only Tells That There Was A First One, Which Can Be Known Already
    if time >= thing.useTime + GetCooldown(user, thing, isAgain and huge or time) then
        thing.useTime = time
        thing.reduction = user.reductions[thing.isItem]
    end
end

-- Returns What Something Gives To The Hero That Has It: The Modifiers Of Its Abilities, With FALSE For Those That Only Hold Under A Condition, And By How Much Its Cooldowns Are Shorter
local function GetGift(typeName)
    if gifts[typeName] == nil then
        local definition = HoN.GetDefinition(typeName) or { attributes = {}, children = {} }
        local gift = { keys = {}, reductions = { [true] = 0, [false] = 0 } }

        for index = 0, #definition.children do
            local part = index == 0 and definition or definition.children[index]

            if index == 0 or part.name:lower() == 'modifier' then
                for _, name in ipairs({ 'modifierkey', 'modifierkey2' }) do
                    for key in (part.attributes[name] or ''):gmatch('[^,%s]+') do
                        gift.keys[key] = gift.keys[key] or index == 0
                    end
                end

                for isItem, name in pairs({ [true] = 'reduceditemcooldowns', [false] = 'reducedabilitycooldowns' }) do
                    for number in (part.attributes[name] or ''):gmatch('[^,]+') do
                        gift.reductions[isItem] = max(gift.reductions[isItem], tonumber(number) or 0)
                    end
                end
            end
        end

        gift.isEmpty = next(gift.keys) == nil and gift.reductions[true] == 0 and gift.reductions[false] == 0
        gifts[typeName] = gift
    end

    return gifts[typeName]
end

-- Works Out What Everything That The Hero Has, As Far As The Team Knows, Changes For Its Abilities And Items
local function ApplyGifts(user)
    -- Modifiers That Hold, And Modifiers That Can Hold Without Anybody Seeing It
    user.keys, user.possibleKeys = {}, {}
    user.reductions = { [true] = 0, [false] = 0 }
    user.setBack = {}
    user.isCurrent = false

    local function Shorten(gift)
        for isItem, reduction in pairs(gift.reductions) do
            user.reductions[isItem] = min(1, user.reductions[isItem] + reduction)
        end
    end

    for typeName, thing in pairs(user.things) do
        thing.isCurrent, thing.missing = false, nil

        if thing.isThere and (thing.isItem or thing.versions ~= nil and GetShortestCooldown(user, thing.versions[1].reading) < huge) then
            local gift = GetGift(typeName)

            Shorten(gift)

            for key, isCertain in pairs(gift.keys) do
                local keys = thing.isItem and isCertain and user.keys or user.possibleKeys

                keys[key] = true
            end
        end
    end

    for name, state in pairs(user.scene.entries) do
        local gift = GetGift(name)

        Shorten(gift)

        for key in pairs(gift.keys) do
            user.states[key] = state
        end
    end

    -- A Cooldown That Already Runs Gets Shorter As Well
    for _, thing in pairs(user.things) do
        thing.reduction = max(thing.reduction, user.reductions[thing.isItem])
    end
end

-- Returns Whether The Match Gives A Modifier To Everybody, Which The Team Can Tell From Its Own Heroes
local function IsForEverybody(key)
    for _, hero in pairs(HoN.GetHeroes(object:GetTeam())) do
        local ability = hero:GetAbility(0)

        if ability == nil or not ability:HasModifierKey(key) then
            return false
        end
    end

    return true
end

-- Returns A Reading If It Is There, And Otherwise Asks For It, Since Making It At Once Can Take Longer Than A Frame Should
local function ReadOrAsk(thing, keys)
    if knowledge.IsRead(thing.typeName, keys) then
        return knowledge.Read(thing.typeName, keys)
    end

    knowledge.ReadAhead(thing.typeName, keys)
    thing.missing = keys

    return nil
end

-- Gets The Readings Of An Ability Or An Item: The First With All Modifiers That Hold, And One More For Each That Can Hold Or That A State Has Brought, If It Makes The Cooldown Shorter
-- As Long As One Of Them Is Missing, Nobody Knows How Short The Cooldown Can Be, So The Thing Is "isWaiting" And Counts As Ready
local function Prepare(user, thing)
    thing.missing = nil

    local plain = ReadOrAsk(thing, {})
    local held, versions = {}, {}

    for key in pairs(plain and plain.modifiers or {}) do
        held[key] = (user.keys[key] or IsForEverybody(key)) or nil
    end

    local reading = plain and ReadOrAsk(thing, held)

    for key in pairs(reading and reading.modifiers or {}) do
        if not held[key] and (user.possibleKeys[key] or user.states[key] ~= nil) then
            local otherKeys = { [key] = true }

            for heldKey in pairs(held) do
                otherKeys[heldKey] = true
            end

            local other = ReadOrAsk(thing, otherKeys)

            if other ~= nil and GetShortestCooldown(user, other) < GetShortestCooldown(user, reading) then
                table.insert(versions, { reading = other, state = not user.possibleKeys[key] and user.states[key] or nil })
            end
        end
    end

    thing.isWaiting = thing.missing ~= nil
    thing.isCurrent = not thing.isWaiting

    -- What Has No Definition Never Gets A Reading
    if thing.isWaiting or not reading then
        return
    end

    local isNew = thing.versions == nil

    if isNew or thing.versions[1].reading ~= reading then
        suspects = {}
    end

    table.insert(versions, 1, { reading = reading })
    thing.versions = versions

    -- Whoever Can Set A Cooldown Back Can Have Done So Unseen, And Nobody Can Tell That Later From What The Hero Has Then
    if thing.isThere and GetShortestCooldown(user, reading) < huge then
        for typeName in pairs(reading.shortens) do
            user.setBack[typeName] = true

            for _, other in pairs(user.things) do
                if typeName == 'any' or typeName == other.typeName then
                    other.useTime = -huge
                end
            end
        end
    end

    if isNew and not thing.isItem and not GetGift(thing.typeName).isEmpty then
        ApplyGifts(user)
    end
end

-- Prepares Everything For Which Something Has Changed, Or For Which The Reading That Was Missing Is There Now
local function PrepareAll()
    -- Without Its Own Heroes, The Team Cannot Tell What Holds For Everybody
    if next(HoN.GetHeroes(object:GetTeam())) == nil then
        return
    end

    for _, user in pairs(users) do
        if not user.isCurrent then
            user.isCurrent = true

            for _, thing in pairs(user.things) do
                if not thing.isCurrent and (thing.missing == nil or knowledge.IsRead(thing.typeName, thing.missing)) then
                    Prepare(user, thing)
                end

                user.isCurrent = user.isCurrent and thing.isCurrent
            end
        end
    end
end

-----------------------------------------------------------------------------
-- What The Team Sees
-----------------------------------------------------------------------------

local function AddThing(user, typeName, isItem)
    user.things[typeName] = user.things[typeName] or { typeName = typeName, isItem = isItem, useTime = -huge, earliestTime = -huge, reduction = 0 }
    user.things[typeName].isThere = true
end

local function AddUser(typeName, enemy)
    local attributes = HoN.GetDefinition(typeName).attributes
    local user = { enemy = enemy, items = {}, level = 0, things = {}, scene = { entries = {}, time = 0 } }

    -- The Last State That Has Brought Each Modifier, Also After Its End
    user.states = {}

    for slot = 0, lastAbilitySlot do
        if (attributes['inventory' .. slot] or '') ~= '' then
            AddThing(user, attributes['inventory' .. slot], false)
        end
    end

    function enemy.IsReady(thingName)
        return IsReady(user, thingName)
    end

    users[typeName] = user

    return user
end

-- Takes Over What "memory.lua" Has Noticed: Other Items, And Another Level, With Which The Hero Can Have Learned Something That Changes The Rest
local function FollowEnemy(typeName, enemy)
    local user = users[typeName] or AddUser(typeName, enemy)

    if user.items ~= enemy.items or user.level ~= enemy.level then
        for _, name in ipairs(user.items) do
            user.things[name].isThere = false
        end

        for _, name in ipairs(enemy.items) do
            AddThing(user, name, true)
        end

        user.items, user.level = enemy.items, enemy.level
        suspects = {}
        ApplyGifts(user)
    end
end

-- Goes Through What Is There By Name, And Finds Out Since When: Since The Last Look If Nothing Can Have Begun Unseen Before, And Also If It Is To End Later Than It Was Then
local function Watch(scene, list, time, isWatched)
    local entries = {}

    for _, present in ipairs(list) do
        local name = present.name or present.typeName
        local ending = present.remainingTime ~= nil and time + present.remainingTime or huge

        if entries[name] == nil or ending > entries[name].ending then
            entries[name] = { ending = ending, beginning = isWatched and scene.time or -huge }
        end
    end

    for name, former in pairs(scene.entries) do
        if entries[name] == nil then
            former.ending = min(former.ending, time)
        elseif entries[name].ending <= former.ending + stepLength then
            entries[name] = former
        end
    end

    scene.entries, scene.time = entries, time
end

local function LookAtProjectiles(time)
    for _, projectile in ipairs(HoN.GetProjectiles(everywhere, huge)) do
        if projectile.team == enemyTeam and (projectile.speed or 0) > 0 then
            local source = projectile.source
            local user = source ~= nil and users[source:GetTypeName()] or nil
            local use = FindUse(projectile.typeName, user)

            if use ~= nil then
                local distance = user ~= nil and Distance2D(source:GetPosition(), projectile.position) or use.trace.reach

                NoteUse(use, time - distance / projectile.speed * 1000 - use.trace.lateness)
            end
        end
    end
end

local function LookAtAreas(time)
    local list = {}

    for _, area in ipairs(HoN.GetAffectors(everywhere, huge)) do
        -- One Without A Time Began Unseen
        if area.team == enemyTeam and area.remainingTime ~= nil then
            table.insert(list, area)
        end
    end

    Watch(areaScene, list, time, true)

    for name, area in pairs(areaScene.entries) do
        local use = FindUse(name)

        if use ~= nil then
            NoteUse(use, area.beginning - use.trace.lateness)
        end
    end
end

local function LookAtStates(unit, scene, bearer, time, isWatched)
    Watch(scene, unit:GetStates(), time, isWatched)

    for name, state in pairs(scene.entries) do
        local use = FindUse(name, nil, bearer)

        if use ~= nil then
            local beginning = state.ending < huge and max(state.beginning, state.ending - use.trace.longest) or state.beginning

            NoteUse(use, min(time, beginning) - use.trace.lateness)
        end
    end
end

local function LookAtStatesOfEnemy(user, time)
    local scene, unit = user.scene, user.enemy.unit
    local former = scene.entries

    LookAtStates(unit, scene, user, time, scene.unit == unit and scene.time == lastStateTime)
    scene.unit = unit

    local hasChanged = false

    for name, state in pairs(scene.entries) do
        hasChanged = hasChanged or former[name] ~= state and not GetGift(name).isEmpty
    end

    for name in pairs(former) do
        hasChanged = hasChanged or scene.entries[name] == nil and not GetGift(name).isEmpty
    end

    if hasChanged then
        ApplyGifts(user)
    end
end

function memory.UpdateUses()
    local time = HoN.GetGameTime()

    for typeName, enemy in pairs(memory.enemies) do
        FollowEnemy(typeName, enemy)
    end

    LookAtProjectiles(time)
    LookAtAreas(time)

    if time >= nextStateTime then
        for _, user in pairs(users) do
            if user.enemy.unit ~= nil then
                LookAtStatesOfEnemy(user, time)
            end
        end

        for _, hero in pairs(HoN.GetHeroes(object:GetTeam())) do
            ownScenes[hero] = ownScenes[hero] or { entries = {}, time = 0 }
            LookAtStates(hero, ownScenes[hero], false, time, true)
        end

        nextStateTime, lastStateTime = time + stateInterval, time
    end

    PrepareAll()
end
