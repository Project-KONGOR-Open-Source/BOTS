-- How Soon An Enemy Can Use Something Again, From All That It Has And From The States On It

-- This File Works With A Table For Each Enemy, Which "memory_uses.lua" Makes And Keeps:
--     enemy           What "memory.lua" Remembers Of It, Of Which Only The "level" Counts Here
--     things          Its Abilities And Items By Their Names, Each With "typeName", "isItem", And "isThere"
--                     Further "useTime" And "seenTime", Between Which It Was Used Last, As Far As The Team Knows
--     scene           The States That It Has, As Far As The Team Knows, As "entries" By Their Names, Each With Its "beginning" And Its "ending"
--     states          The Last State That Has Brought Each Modifier, Also After Its End
--     setBack         The Names Of All Whose Cooldowns Can End At Any Moment Without Anybody Seeing It, With "any" For Everything; This File Fills It
--
-- "Get" Returns The Shortest Cooldown That The Last Use Of Something Can Have Had, And "GetShortest" That Of A Reading At Any Level That The Hero Can Have Learned
-- "IsOver" Returns Whether A State That Ends At A Time Has Surely Ended, Which Is A Little Later Than It Says
-- "CanBeUsedAgain" Returns Whether It Can Be Used A Second Time Although Its Cooldown Runs, Because Of Something That Nobody Sees
-- "GivesNothing" Returns Whether A State Changes Nothing Of All This, And "ApplyGifts" Has To Be Called Whenever Another One Came Or Went, Or The Hero Has Something Else Or Another Level
-- "Prepare" Gets The Readings Of Whatever Has Changed Since, As Soon As "knowledge.lua" Has Made Them, And Returns Whether One Of The Things Has Got Another One
--
-- This File Takes Nothing From "memory.lua", "memory_traces.lua", And "memory_uses.lua", And Only Puts Its Functions Beside Theirs, In "memory.cooldowns"

local object = getfenv(0).object
local knowledge = object.knowledge

object.memory.cooldowns = {}

local cooldowns = object.memory.cooldowns

local huge, max, min = math.huge, math.max, math.min

local stepLength = HoN.GetFrameLength()

-- What Each Ability, Item, And State Changes For The Abilities Of The Hero That Has It
local gifts = {}

-- Returns The Shortest Cooldown At Any Level That The Hero Can Have Learned, And "math.huge" If It Is Too Low For All Of Them
function cooldowns.GetShortest(user, reading)
    local shortest = huge

    for level = 1, reading.levels do
        if reading.requiredLevel == nil or user.enemy.level >= reading.requiredLevel[level] then
            shortest = min(shortest, not reading.ignoresCooldown and reading.cooldown ~= nil and reading.cooldown[level] or 0)
        end
    end

    return shortest
end

-- Returns Whether What Ends At A Time Is Surely Over; The Match Goes On In Steps, And What Has Ended Still Lets The Hero Use Something For One Or Two More
function cooldowns.IsOver(ending, time)
    return time >= ending + 2 * stepLength
end

-- Returns The Shortest Cooldown That The Last Use Can Have Had, With Whatever Can Have Changed It Then Or Changes It Now
function cooldowns.Get(user, thing, time)
    local shortest = huge

    for _, version in ipairs(thing.versions) do
        local cooldown, state = cooldowns.GetShortest(user, version.reading), version.state

        -- One That Lets The Hero Use It A Second Time Has No Cooldown, But The First Use Has
        if version.span == nil and (state == nil or not cooldowns.IsOver(state.ending, time) or cooldown > 0 and thing.useTime >= state.beginning and thing.useTime < state.ending) then
            shortest = min(shortest, cooldown)
        end
    end

    return shortest * (1 - thing.reduction)
end

function cooldowns.CanBeUsedAgain(thing, time)
    for _, version in ipairs(thing.versions) do
        if version.span ~= nil and not cooldowns.IsOver(thing.seenTime + version.span, time) then
            return true
        end
    end

    return false
end

-- Returns What Something Gives To The Hero That Has It: The Modifiers Of Its Abilities, With FALSE For Those That Only Hold Under A Condition, And By How Much Its Cooldowns Are Shorter
local function GetGift(typeName)
    if gifts[typeName] == nil then
        local definition = HoN.GetDefinition(typeName) or { name = '', attributes = {}, children = {} }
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

        gift.setsBack = definition.name:lower() == 'state' and knowledge.ShortensCooldowns(typeName)
        gift.isEmpty = next(gift.keys) == nil and gift.reductions[true] == 0 and gift.reductions[false] == 0 and not gift.setsBack
        gifts[typeName] = gift
    end

    return gifts[typeName]
end

-- Forgets When Something Was Used, Because Its Cooldown Can End At Any Moment From Now On, Or Everything If That Is "any"
-- Nobody Can Tell That Later From What The Hero Has Then
local function SetBack(user, typeName)
    user.setBack[typeName] = true

    for _, thing in pairs(user.things) do
        if typeName == 'any' or typeName == thing.typeName then
            thing.useTime = -huge
        end
    end
end

-- Works Out What Everything That The Hero Has, As Far As The Team Knows, Changes For Its Abilities And Items
function cooldowns.ApplyGifts(user)
    -- Modifiers That Hold, Modifiers That Can Hold Without Anybody Seeing It, And Those Which Something Lets Hold Only For A While After Its Use, With Its Name And That Time
    user.keys, user.possibleKeys, user.passingKeys = {}, {}, {}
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

        if thing.isThere and (thing.isItem or thing.versions ~= nil and cooldowns.GetShortest(user, thing.versions[1].reading) < huge) then
            local gift = GetGift(typeName)

            Shorten(gift)

            for key, isCertain in pairs(gift.keys) do
                local keys = thing.isItem and isCertain and user.keys or user.possibleKeys

                keys[key] = true
            end

            for key, span in pairs(thing.versions ~= nil and thing.versions[1].reading.brings or {}) do
                if span < huge and user.passingKeys[key] == nil then
                    user.passingKeys[key] = { typeName = typeName, span = span }
                else
                    user.possibleKeys[key] = true
                end
            end
        end
    end

    for name, state in pairs(user.scene.entries) do
        local gift = GetGift(name)

        Shorten(gift)

        for key in pairs(gift.keys) do
            user.states[key] = state
        end

        if gift.setsBack then
            SetBack(user, 'any')
        end
    end

    -- A Cooldown That Already Runs Gets Shorter As Well
    for _, thing in pairs(user.things) do
        thing.reduction = max(thing.reduction, user.reductions[thing.isItem])
    end
end

-- Returns Whether One Of The Items Of A Hero, Or A State On It, Gives It A Modifier
local function HasByItself(hero, key)
    for _, item in pairs(hero:GetInventory()) do
        if GetGift(item:GetTypeName()).keys[key] ~= nil then
            return true
        end
    end

    for _, state in ipairs(hero:GetStates()) do
        if GetGift(state.name or state.typeName).keys[key] ~= nil then
            return true
        end
    end

    return false
end

-- Returns Whether The Match Gives A Modifier To Everybody, Which The Team Can Tell From Its Own Heroes
-- What They Have From Their Items And States Proves Nothing, And The Team Sees On The Enemy Itself Whether It Has The Same
local function IsForEverybody(key)
    for _, hero in pairs(HoN.GetHeroes(object:GetTeam())) do
        local ability = hero:GetAbility(0)

        if ability == nil or not ability:HasModifierKey(key) or HasByItself(hero, key) then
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

-- Adds What A Modifier That Can Hold Makes Of The Cooldown Of Something, If That Is Shorter Than Usual: From When To When A State Has Brought It, Or How Long After The Use It Can Hold, Or Neither If Nobody Knows
local function AddVersion(user, thing, versions, key, usual, other)
    local cooldown = cooldowns.GetShortest(user, other)
    local passing = user.passingKeys[key]

    if cooldown >= cooldowns.GetShortest(user, usual) then
        return
    elseif user.possibleKeys[key] or passing ~= nil and (passing.typeName ~= thing.typeName or cooldown > 0) then
        table.insert(versions, { reading = other })

        return
    end

    if passing ~= nil then
        table.insert(versions, { reading = other, span = passing.span + max(unpack(other.castActionTime or { 0 })) })
    end

    if user.states[key] ~= nil then
        table.insert(versions, { reading = other, state = user.states[key] })
    end
end

-- Gets The Readings Of An Ability Or An Item, And Returns Whether The First Is Another One Now: The First With All Modifiers That Hold, And One More For Each That Can Hold, If It Makes The Cooldown Shorter
-- As Long As One Of Them Is Missing, Nobody Knows How Short The Cooldown Can Be, So The Thing Is "isWaiting" And Counts As Ready
local function PrepareThing(user, thing)
    thing.missing = nil

    local plain = ReadOrAsk(thing, {})
    local held, versions, shortened = {}, {}, {}

    for key in pairs(plain and plain.modifiers or {}) do
        held[key] = (user.keys[key] or IsForEverybody(key)) or nil
    end

    local reading = plain and ReadOrAsk(thing, held)

    for key in pairs(reading and reading.modifiers or {}) do
        if not held[key] and (user.possibleKeys[key] or user.passingKeys[key] ~= nil or user.states[key] ~= nil) then
            local otherKeys = { [key] = true }

            for heldKey in pairs(held) do
                otherKeys[heldKey] = true
            end

            local other = ReadOrAsk(thing, otherKeys)

            if other then
                AddVersion(user, thing, versions, key, reading, other)

                for typeName in pairs(other.shortens) do
                    shortened[typeName] = true
                end
            end
        end
    end

    thing.isWaiting = thing.missing ~= nil
    thing.isCurrent = not thing.isWaiting

    -- What Has No Definition Never Gets A Reading
    if thing.isWaiting or not reading then
        return false
    end

    local former = thing.versions ~= nil and thing.versions[1].reading or nil

    table.insert(versions, 1, { reading = reading })
    thing.versions = versions

    if thing.isThere and cooldowns.GetShortest(user, reading) < huge then
        for typeName in pairs(reading.shortens) do
            shortened[typeName] = true
        end

        for typeName in pairs(shortened) do
            SetBack(user, typeName)
        end
    end

    -- What It Changes For The Others Is Only Known Now
    if former ~= reading and (next(reading.brings) ~= nil or former ~= nil and next(former.brings) ~= nil or former == nil and not thing.isItem and not GetGift(thing.typeName).isEmpty) then
        cooldowns.ApplyGifts(user)
    end

    return former ~= reading
end

-- Returns Whether A State Changes Nothing For The Abilities Of The Hero That Has It
function cooldowns.GivesNothing(typeName)
    return GetGift(typeName).isEmpty
end

-- Prepares Everything For Which Something Has Changed, Or For Which The Reading That Was Missing Is There Now
function cooldowns.Prepare(user)
    -- Without Its Own Heroes, The Team Cannot Tell What Holds For Everybody
    if user.isCurrent or next(HoN.GetHeroes(object:GetTeam())) == nil then
        return false
    end

    local hasOther = false

    user.isCurrent = true

    for _, thing in pairs(user.things) do
        if not thing.isCurrent and (thing.missing == nil or knowledge.IsRead(thing.typeName, thing.missing)) then
            hasOther = PrepareThing(user, thing) or hasOther
        end

        user.isCurrent = user.isCurrent and thing.isCurrent
    end

    return hasOther
end
