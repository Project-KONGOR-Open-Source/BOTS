-- What An Enemy Can Use Again, From What The Team Has Seen It Use

-- Gives Each Enemy That "memory.lua" Knows The Function "IsReady(typeName)", Which Returns Whether The Hero Can Use This Ability Or This Item, As Far As The Team Knows
-- It Is FALSE If The Hero Is Too Low For The Ability, Or If A Use Was Seen And Even The Shortest Cooldown That It Can Have Had Is Not Over; Whoever Saw Nothing Knows Nothing, So It Is TRUE Then
--
-- From "memory.lua", This File Takes "enemies" With The Fields "unit", "guessTime", "isKnown", "isDead", "hiddenTime", "level", "abilities", And "items" Of Each Enemy, "CanBeImitated", And "HasOtherCarriers"
-- From "memory_traces.lua", It Takes "GetTraces", Which Tells What A Use Leaves Behind, And From "memory_cooldowns.lua" How Soon Something Can Be Used Again
-- "UpdateUses" Looks At Everything Again, And The Team's Brain Calls It In Every Frame After "Update"
--
-- A Use Is Seen By Its Projectile, By Its Area, Or By Its State On A Hero; What Shows None Of Them, Or One That Could Come From Something Else As Well, Always Counts As Ready
-- So Does Whatever Something Else Of The Hero, Or A State That An Ally Has Brought, Can Set Back At Any Moment, And Whatever Comes From Something That Was There Before, Such As A Trap
-- So Does What Can Be Used A Second Time, As Long As The State Lasts That Allows It, Or, If Nobody Can See What Does, As Long As It Can Last At Most
-- So Does, For A Moment, What Has Something New That Can Change It, Until "knowledge.lua" Has Read Bit By Bit What Comes Of It
-- A State Is Over Early Only If The Hero Has Given Itself Away And Does Not Have It, Or If The Hero Dies; As Long As The Team Can Be Following A Copy, Which Gets And Loses States By Itself, It Counts Until Its Time Is Over
-- An Item That Was Bought Or Handed Over Out Of Sight Is Unknown Until The Hero Is Seen Again, And Such An Item Can Have Left Any Trace That Does Not Show Whose It Is
-- So A Trace Of This Kind Only Counts For An Enemy If Every Other One Was In Sight Or Dead Since The Use, And Neither Got Nor Lost An Item, And If None Of Them Can Summon A Unit That Uses Items As Well; The Traces Of Abilities Need No Such Rule, Because Everybody Can Look Up Who Has Them, Apart From One That Was Stolen
-- Nothing Counts For A Hero As Long As Another Enemy Can Make A Copy That Looks And Acts Like It, Because Such A Copy Has Cooldowns Of Its Own; Of A Hero That Plays On Both Sides, This Can Be A Copy Of Ours
-- Three Users Are Left Out All The Same: A Hero That Has Got Something New While The Team Takes A Copy In Sight For It, A Courier, With Which No Such Trace Would Ever Count, And A Hero That Has Stolen An Ability, Whose Use Is Charged To The True Owner If Both Teams Have That Hero

local object = getfenv(0).object
local memory = object.memory
local cooldowns = memory.cooldowns

local huge, max, min = math.huge, math.max, math.min
local Distance2D = Vector3.Distance2D

local everywhere = Vector3.Create()
local enemyTeam = object:GetTeam() == HoN.GetLegionTeam() and HoN.GetHellbourneTeam() or HoN.GetLegionTeam()

-- Projectiles Can Be Gone After A Few Frames, But States Stay Longer
local stateInterval = 100
local nextStateTime, lastStateTime = 0, 0

-- What Only This File Knows Of Each Enemy, By The Name Of The Hero
local users = {}

-- Who Can Have Left A Trace, By The Name Of The Projectile, The Area, Or The State; Is Worked Out Again Whenever Somebody Has Something New
local suspects = {}

-- What "CanBeImitated" Returns Of Each Of The Enemies, And What "HasOtherCarriers" Does, Which Are Asked Again At The Same Time
local isImitated, hasOtherCarriers = {}, nil

-- Returns An Empty Table For What Was There At The Last Look, And When That Was; "isKnown" Is FALSE As Long As The Unit That Is Looked At Can Be A Copy
local function MakeScene()
    return { entries = {}, time = 0, isKnown = true }
end

-- What Is There At The Moment, And Since When: The Areas Of The Enemy, And The States Of Each Of The Team's Heroes
local areaScene = MakeScene()
local ownScenes = {}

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

-- Forgets What Can Be Different Now That Somebody Has Something New, Or That Something New Was Read
local function ForgetAnswers()
    suspects, isImitated, hasOtherCarriers = {}, {}, nil
end

-- Returns Whether Somebody Else Can Have Used An Item Since This Time That The Team Did Not Know Of
local function CanBeUsedByOther(user, time)
    if hasOtherCarriers == nil then
        hasOtherCarriers = memory.HasOtherCarriers()
    end

    if hasOtherCarriers then
        return true
    end

    for _, other in pairs(users) do
        if other ~= user and max(other.enemy.hiddenTime, other.unclearTime) >= time then
            return true
        end
    end

    return false
end

local function CanBeImitated(user)
    if isImitated[user] == nil then
        isImitated[user] = memory.CanBeImitated(user.enemy)
    end

    return isImitated[user]
end

-----------------------------------------------------------------------------
-- What Was Used, And When
-----------------------------------------------------------------------------

local function IsReady(user, typeName)
    local thing = user.things[typeName]

    if thing == nil or thing.versions == nil or thing.isWaiting then
        return true
    end

    local time = HoN.GetGameTime()
    local cooldown = cooldowns.Get(user, thing, time)

    -- What Was Seen Can Have Been A Copy That Another Enemy Has Made, Which "useTime" Does Not Tell, So A Function For The Remaining Cooldown Would Have To Ask "CanBeImitated" As Well
    return cooldown < huge and (time >= thing.useTime + cooldown or cooldowns.CanBeUsedAgain(thing, time) or CanBeImitated(user))
end

-- Notes The Earliest Time At Which A Use Can Have Been That Left A Trace, Unless The Trace Can Still Come From The Use Before; "isNamed" Tells Whether The Trace Itself Shows Whose It Is
local function NoteUse(use, time, isNamed)
    local user, thing = use.user, use.thing

    -- Whatever Has Left This Trace Can Be Set Back At Any Moment, And Can Have Been By The Time When The Trace Is Still There But What Could Do So Is Gone
    if user.setBack.any or user.setBack[thing.typeName] then
        thing.earliestTime = HoN.GetGameTime()

        return
    elseif time < thing.earliestTime or thing.isItem and not isNamed and CanBeUsedByOther(user, time) then
        return
    end

    local isAgain = false

    for _, version in ipairs(thing.versions) do
        local state = version.state

        if state ~= nil and not cooldowns.IsOver(state.ending, time) and cooldowns.GetShortest(user, version.reading) == 0 then
            time, isAgain = min(time, state.beginning), true
        end
    end

    -- A Second Use Only Tells That There Was A First One, Which Can Be Known Already
    if time >= thing.useTime + cooldowns.Get(user, thing, isAgain and huge or time) then
        thing.useTime, thing.seenTime = time, HoN.GetGameTime()
        thing.reduction = user.reductions[thing.isItem]
    end
end

-----------------------------------------------------------------------------
-- What The Team Sees
-----------------------------------------------------------------------------

local function AddThing(user, typeName, isItem)
    user.things[typeName] = user.things[typeName] or { typeName = typeName, isItem = isItem, useTime = -huge, seenTime = -huge, earliestTime = -huge, reduction = 0 }
    user.things[typeName].isThere = true
end

local function AddUser(typeName, enemy)
    -- "unclearTime" Is When It Last Got Or Lost An Item, Or Had Something That Was Still To Be Read, So That Nobody Can Tell What It Had Before
    local user = { enemy = enemy, items = {}, level = 0, things = {}, scene = MakeScene(), unclearTime = HoN.GetGameTime() }

    -- The Last State That Has Brought Each Modifier, Also After Its End
    user.states = {}

    for _, name in ipairs(enemy.abilities) do
        AddThing(user, name, false)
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

    if user.items ~= enemy.items then
        user.unclearTime = HoN.GetGameTime()
    end

    if user.items ~= enemy.items or user.level ~= enemy.level then
        for _, name in ipairs(user.items) do
            user.things[name].isThere = false
        end

        for _, name in ipairs(enemy.items) do
            AddThing(user, name, true)
        end

        user.items, user.level = enemy.items, enemy.level
        ForgetAnswers()
        cooldowns.ApplyGifts(user)
    end
end

-- Goes Through What Is There By Name, And Finds Out Since When: Since The Last Look If Nothing Can Have Begun Unseen Before
-- What Has Been There Since The Last Look, Or Should Not Have Ended Yet, Is Still The Same, Even If It Is To End Later Now, Because A State Can Stand Still Or Be Prolonged; A Second Use In This Time Stays Unnoticed
local function Watch(scene, list, time, isWatched)
    local entries = {}

    for _, present in ipairs(list) do
        local name = present.name or present.typeName
        local ending = present.remainingTime ~= nil and time + present.remainingTime or huge

        if entries[name] == nil or ending > entries[name].ending then
            entries[name] = { ending = ending, firstEnding = ending, beginning = isWatched and scene.time or -huge }
        end
    end

    for name, former in pairs(scene.entries) do
        local present = entries[name]

        if present ~= nil and (isWatched or former.ending > time) then
            entries[name], former.ending = former, max(former.ending, present.ending)
        elseif present == nil and scene.isKnown then
            former.ending = min(former.ending, time)
        elseif present == nil and former.ending > time then
            -- The Hero Can Still Have It Although A Copy Does Not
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
                local distance = user ~= nil and not use.trace.isRidden and Distance2D(source:GetPosition(), projectile.position) or use.trace.reach

                NoteUse(use, time - distance / projectile.speed * 1000 - use.trace.lateness, user ~= nil)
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
            local beginning = state.ending < huge and max(state.beginning, state.firstEnding - use.trace.longest) or state.beginning

            NoteUse(use, min(time, beginning) - use.trace.lateness, use.trace.side == 'self')
        end
    end
end

local function LookAtStatesOfEnemy(user, time)
    local scene, unit = user.scene, user.enemy.unit
    local former = scene.entries

    -- "followTime" Is When This Unit Was Looked At First, And Whoever Had To Guess Cannot Know Whether It Is Still The Same One
    if scene.unit ~= unit or user.enemy.guessTime > scene.time then
        scene.unit, scene.followTime = unit, time
    end

    scene.isKnown = user.enemy.isKnown
    LookAtStates(unit, scene, user, time, scene.followTime < time and scene.time == lastStateTime)

    local hasChanged = false

    for name, state in pairs(scene.entries) do
        hasChanged = hasChanged or former[name] ~= state and not cooldowns.GivesNothing(name)
    end

    for name in pairs(former) do
        hasChanged = hasChanged or scene.entries[name] == nil and not cooldowns.GivesNothing(name)
    end

    if hasChanged then
        cooldowns.ApplyGifts(user)
    end
end

-- Ends What Was On A Hero When It Dies, Apart From What The Game Lets It Keep
local function EndStates(user, time)
    local kept, hasEnded = {}, false

    for name, state in pairs(user.scene.entries) do
        local definition = HoN.GetDefinition(name)

        if definition and (definition.attributes.deathpersist or ''):lower() == 'true' then
            kept[name] = state
        else
            state.ending, hasEnded = min(state.ending, time), true
        end
    end

    if hasEnded then
        user.scene.entries = kept
        cooldowns.ApplyGifts(user)
    end
end

function memory.UpdateUses()
    local time = HoN.GetGameTime()

    for typeName, enemy in pairs(memory.enemies) do
        FollowEnemy(typeName, enemy)

        local user = users[typeName]

        if enemy.isDead and not user.isDead then
            EndStates(user, time)
        end

        user.isDead = enemy.isDead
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
            ownScenes[hero] = ownScenes[hero] or MakeScene()
            LookAtStates(hero, ownScenes[hero], false, time, true)
        end

        nextStateTime, lastStateTime = time + stateInterval, time
    end

    for _, user in pairs(users) do
        if cooldowns.Prepare(user) then
            ForgetAnswers()
        end

        if not user.isCurrent then
            user.unclearTime = time
        end
    end
end
