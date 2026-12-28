-- What A Use Does: Whom Each Of Its Effects Meets, When, How Likely, And What That Takes From Them Or Gives Them

local object = getfenv(0).object
local shared = object.casting.shared

local stepLength, CountSteps = object.attack.stepLength, object.attack.CountSteps
local Expect, GetChance = shared.Expect, shared.GetChance

local abs, atan2, deg, floor, huge, max, min, sqrt = math.abs, math.atan2, math.deg, math.floor, math.huge, math.max, math.min, math.sqrt
local insert = table.insert

-- The Kinds Of Effects That Somebody Has To Be Met By
local meetingKinds = { block = true, damage = true, dispel = true, heal = true, interrupt = true, mana = true, push = true, state = true }

-- What Tells Two Effects Apart That Do Not Come To The Same Place At The Same Time, And What Tells Those Apart That Do Not Meet The Same Units There
local placeFields = { 'around', 'radius', 'radiusAtStart', 'arc', 'length', 'speed', 'impactDistance', 'delay' }
local unitFields = { 'on', 'areaDuration', 'targetCount', 'side', 'isForAll', 'isForOthers' }

-- Whoever Is Less Likely Met Than This Is Not Told
local leastChance = 0.05

-- How Often The Place Of A Unit Is Worked Out Again, Because A Projectile Needs Another Time To Get There
local rounds = 2

-- What The Reader Can Leave Open Of An Amount, As Far As It Can Be Seen In A Match; "GetStats" Only Answers For Heroes
local measures = {
    health = function(unit) return unit:GetHealth() end,
    maxhealth = function(unit) return unit:GetMaxHealth() end,
    missinghealth = function(unit) return unit:GetMaxHealth() - unit:GetHealth() end,
    mana = function(unit) return unit:GetMana() end,
    maxmana = function(unit) return unit:GetMaxMana() end,
    missingmana = function(unit) return unit:GetMaxMana() - unit:GetMana() end,
    attackdamage = function(unit) return (unit:GetFinalAttackDamageMin() + unit:GetFinalAttackDamageMax()) / 2 end,
    strength = function(unit) return unit:GetStats().Strength end,
    agility = function(unit) return unit:GetStats().Agility end,
    intelligence = function(unit) return unit:GetStats().Intelligence end,
    level = function(unit) return unit:GetLevel() end
}

-- The Effects Of An Ability At One Level, Put Together By Where And When They Meet Somebody; The Lists Of "knowledge" Stay The Same All Match
local plans = setmetatable({}, { __mode = 'k' })

-----------------------------------------------------------------------------
-- Who Is Met
-----------------------------------------------------------------------------

-- Notes That Nobody Knows Whether An Effect Comes
local function NoteCondition(effect, doubts)
    doubts[effect.kind .. ',condition,' .. (effect.condition or 'again'):gsub('%s+', '_')] = true
end

-- Returns The Values Of Some Fields In One Text
local function JoinFields(effect, fields)
    local parts = {}

    for index, field in ipairs(fields) do
        parts[index] = tostring(effect[field])
    end

    return table.concat(parts, ' ')
end

-- Returns The Effects In Groups Which Meet The Same Units At The Same Time, With What Else The Use Brings, And What Of It Is Not Certain
function shared.GetPlan(effects)
    local plan = plans[effects]

    if plan ~= nil then
        return plan
    end

    local groups, shots = {}, {}

    plan = { groups = {}, effects = {}, later = {}, doubts = {}, isForTarget = false, moves = false, moveDelay = 0, summons = false, hasTriggers = false, isForSight = false }
    plans[effects] = plan

    for _, effect in ipairs(effects) do
        -- What Something Else Sets Off Is No Part Of The Use Itself, And Has To Do With It Only If It Has To Come Soon After It
        local isOfUse = effect.trigger == nil

        if not isOfUse then
            plan.hasTriggers = true

            if effect.within ~= nil or effect.unknown ~= nil and effect.unknown.within ~= nil then
                insert(plan.later, effect)
            end
        elseif meetingKinds[effect.kind] then
            -- Whatever Comes Around The Hero After It Has Moved Comes Where It Has Got To
            local place = tostring(plan.moves) .. ' ' .. (effect.on == 'allies' and 'area' or effect.on) .. ' ' .. JoinFields(effect, placeFields)
            local key = place .. ' ' .. JoinFields(effect, unitFields)
            local group = groups[key]

            if group == nil then
                group = { index = #plan.groups + 1, isAfterMove = plan.moves, place = place }

                for _, fields in ipairs({ placeFields, unitFields }) do
                    for _, field in ipairs(fields) do
                        group[field] = effect[field]
                    end
                end

                -- One Shot Can Do Different Things To Different Units, And Any Of Them Takes It
                if group.targetCount ~= nil then
                    shots[place] = shots[place] or {}
                    insert(shots[place], group)
                    group.shot = shots[place]
                end

                groups[key] = group
                plan.groups[group.index] = group
                plan.isForTarget = plan.isForTarget or group.on == 'target'
            end

            insert(plan.effects, { effect = effect, group = group })
        elseif effect.kind == 'move' and effect.condition ~= nil then
            NoteCondition(effect, plan.doubts)
        elseif effect.kind == 'move' then
            plan.moves, plan.moveDelay = true, effect.delay
        elseif effect.kind == 'sight' then
            plan.isForSight = true
        elseif effect.kind == 'summon' then
            plan.summons = true
        end
    end

    return plan
end

-- Returns Whether Nothing Of An Ability Reaches A Unit That Is Protected In These Ways
function shared.IsProtected(context, isInvulnerable, isMagicImmune, isPhysicalImmune)
    return (isInvulnerable and not context.ignoresInvulnerability or context.isMagic and isMagicImmune or context.isPhysical and isPhysicalImmune) == true
end

-- Returns Whether A Group Of Effects Is Meant For Somebody, Wherever It Is
local function IsFor(group, shape, person)
    local on = group.on

    if on == 'self' then
        return person.isUser == true
    elseif not person.isUser and shared.IsProtected(shape.context, person.isInvulnerable, person.isMagicImmune, person.isPhysicalImmune) then
        return false
    elseif on == 'target' then
        return person == shape.target and (group.side == nil or group.side == 'ally' == person.isOwn)
    end

    if on == 'allies' then
        if not person.isOwn or group.isForOthers and group.around == 'self' and person.isUser then
            return false
        end
    elseif person.isUser or person.isOwn and not group.isForAll then
        return false
    end

    if group.isForOthers and group.around == 'target' and person == shape.target then
        return false
    end

    -- Without A Chosen Unit, The First One That Is Met Decides
    return group.side == nil or group.side == 'ally' == (shape.target or person).isOwn
end

-- Returns The Two Ends Of A Line
local function GetEnds(group, shape)
    if group.around ~= 'target' then
        if group.length ~= nil then
            return shape.x, shape.y, shape.x + shape.directionX * group.length, shape.y + shape.directionY * group.length
        end

        return shape.x, shape.y, shape.endX or shape.aimX, shape.endY or shape.aimY
    elseif group.length ~= nil then
        return shape.aimX, shape.aimY, shape.aimX + shape.directionX * group.length, shape.aimY + shape.directionY * group.length
    end

    -- What Begins At The Target Ends At The Second Position, Or Comes Back To The Hero
    return shape.aimX, shape.aimY, shape.endX or shape.x, shape.endY or shape.y
end

local function GetFlightTime(group, distance)
    if group.speed == nil then
        return 0
    end

    return CountSteps(max(0, distance - (group.impactDistance or 0)) / group.speed * 1000) * stepLength
end

-- Returns How Far From Its Middle Something Meets Units Of A Size That Flies In A Direction; The Game Moves A Square, Which Is Broader Where It Flies Askew, Although Many Are Made Smaller There
local function GetFlyingReach(radius, size, directionX, directionY)
    local across, along = abs(directionX), abs(directionY)

    return (radius * max(across, along) + size) * (across + along)
end

-- Returns How Likely A Line Meets Somebody, When, How Far From Its Edge That Is Expected To Be, And How Far From Its Beginning
local function MeetOnLine(group, shape, course, noticedTime)
    local startX, startY, endX, endY = GetEnds(group, shape)
    local lengthX, lengthY = endX - startX, endY - startY
    local length = sqrt(lengthX * lengthX + lengthY * lengthY)

    if length < 1 then
        return 0
    end

    lengthX, lengthY = lengthX / length, lengthY / length

    local time = shape.time + group.delay
    local along, aside, reach

    for round = 0, group.speed ~= nil and rounds or 0 do
        local x, y = Expect(course, time)

        along = (x - startX) * lengthX + (y - startY) * lengthY
        aside = abs((x - startX) * lengthY - (y - startY) * lengthX)
        reach = group.radius

        if group.radiusAtStart ~= nil then
            reach = group.radiusAtStart + (group.radius - group.radiusAtStart) * max(0, min(1, along / length))
        end

        reach = group.speed ~= nil and GetFlyingReach(reach, course.size, lengthX, lengthY) or reach + course.size

        if round < rounds then
            -- What Flies Along The Line Touches Somebody Before It Is At The Same Height
            time = shape.time + group.delay + GetFlightTime(group, max(0, min(length, along) - sqrt(max(0, reach * reach - aside * aside))))
        end
    end

    local chance = GetChance(course, time, noticedTime, startX - lengthX * course.size, startY - lengthY * course.size, reach, lengthX, lengthY, length + 2 * course.size)

    return chance, time, max(0, min(reach - aside, along + course.size, length + course.size - along)), along
end

-- Returns The Same For A Circle, Or For A Part Of One
local function MeetInArea(group, shape, course, noticedTime)
    local time = shape.time + group.delay

    if group.radius == huge then
        return 1, time, huge, 0
    end

    local x, y

    if group.around == 'target' and shape.target ~= nil then
        for _ = 1, rounds do
            x, y = Expect(shape.target.course, time)
            time = shape.time + group.delay + GetFlightTime(group, sqrt((x - shape.x) ^ 2 + (y - shape.y) ^ 2))
        end

        x, y = Expect(shape.target.course, time)
    elseif group.around == 'target' or group.isAfterMove then
        x, y = shape.aimX, shape.aimY
        time = time + GetFlightTime(group, sqrt((x - shape.x) ^ 2 + (y - shape.y) ^ 2))
    else
        x, y = shape.x, shape.y

        local unitX, unitY = Expect(course, time)

        time = time + GetFlightTime(group, sqrt((x - unitX) ^ 2 + (y - unitY) ^ 2))
    end

    local unitX, unitY = Expect(course, time)
    local deltaX, deltaY = unitX - x, unitY - y
    local distance = sqrt(deltaX * deltaX + deltaY * deltaY)

    if group.arc ~= nil and distance > 0 then
        local angle = abs(deg(atan2(shape.directionX * deltaY - shape.directionY * deltaX, shape.directionX * deltaX + shape.directionY * deltaY)))

        if angle > group.arc / 2 then
            return 0
        end
    end

    local reach = group.radius + course.size

    return GetChance(course, time, noticedTime, x, y, reach), time, max(0, reach - distance), distance
end

-- Returns How Likely Somebody Is Met At The Place Of A Group Of Effects, When, How Far From The Edge, And How Far From The Beginning
local function MeetAtPlace(group, shape, person)
    -- Only Enemies Have A Reason To Turn Away
    local noticedTime = person.canTurnAway and shape.noticedTime or nil

    if group.on == 'self' then
        return 1, shape.time + group.delay, huge, 0
    elseif group.on == 'target' then
        local course = person.course
        local time = shape.time + group.delay

        for _ = 1, rounds do
            local x, y = Expect(course, time)

            time = shape.time + group.delay + GetFlightTime(group, sqrt((x - shape.x) ^ 2 + (y - shape.y) ^ 2))
        end

        return shape.targetChance, time, huge, 0
    elseif group.on == 'line' then
        return MeetOnLine(group, shape, person.course, noticedTime)
    end

    return MeetInArea(group, shape, person.course, noticedTime)
end

-- Returns How A Group Of Effects Meets Somebody Whom Nobody Stands In The Way Of, Or Nothing If It Does Not
local function Meet(group, shape, person)
    if not IsFor(group, shape, person) then
        return nil
    end

    -- Most Abilities Do Several Things At One Place
    local places = shape.meetings
    local atPlace = places[group.place]

    if atPlace == nil then
        atPlace = {}
        places[group.place] = atPlace
    end

    local meeting = atPlace[person]

    if meeting == nil then
        local chance, time, margin, distance = MeetAtPlace(group, shape, person)

        meeting = chance > leastChance and { chance = chance, time = time, margin = margin, distance = distance } or false
        atPlace[person] = meeting
    end

    return meeting or nil
end

-- Returns How Likely A Shot Is Still There For Each Of Those Whom It Can Meet, Which Others Before Them Can Have Taken
local function ShareOut(group, shape, people)
    local shares, all, sum = {}, {}, 0

    for _, list in ipairs({ people, shape.context.others }) do
        for _, person in ipairs(list) do
            for _, part in ipairs(group.shot) do
                local meeting = Meet(part, shape, person)

                if meeting ~= nil then
                    insert(all, { person = person, chance = meeting.chance, distance = meeting.distance })
                    sum = sum + meeting.chance

                    break
                end
            end
        end
    end

    if group.on ~= 'line' then
        -- Nobody Knows Which Of Those Around It Is Chosen
        for _, one in ipairs(all) do
            shares[one.person] = min(1, group.targetCount / sum)
        end

        return shares
    end

    table.sort(all, function(first, second) return first.distance < second.distance end)

    -- How Likely Each Number Of Units Has Been Met So Far
    local numbers = { [0] = 1 }

    for _, one in ipairs(all) do
        local share = 0

        for number = group.targetCount - 1, 0, -1 do
            share = share + (numbers[number] or 0)
            numbers[number] = (numbers[number] or 0) * (1 - one.chance) + (numbers[number - 1] or 0) * one.chance
        end

        shares[one.person] = share
    end

    return shares
end

-- Returns Whom A Use Of This Shape Meets, Each With How Likely Anything Does That Is Meant For It, And With The Meetings By The Numbers Of The Groups; What Comes Second Is How Many It Is Expected To Meet, Less The Allies That It Harms
function shared.FindMet(plan, shape, people)
    local met, byPerson, count = {}, {}, 0

    shape.meetings = {}

    for number, group in ipairs(plan.groups) do
        local shares = group.shot ~= nil and ShareOut(group, shape, people) or nil

        for _, person in ipairs(people) do
            local meeting = Meet(group, shape, person)
            local chance = meeting ~= nil and meeting.chance * (shares ~= nil and shares[person] or 1) or 0

            if chance > leastChance then
                local one = byPerson[person]

                if one == nil then
                    one = { person = person, chance = 0, harm = 0, time = huge, chances = {}, meetings = {} }
                    byPerson[person] = one
                    insert(met, one)
                end

                one.chances[number], one.meetings[number] = chance, meeting
                one.time = min(one.time, meeting.time)

                if person.isOwn and (group.on == 'area' or group.on == 'line') then
                    one.harm = max(one.harm, chance)
                else
                    one.chance = max(one.chance, chance)
                end
            end
        end
    end

    for _, one in ipairs(met) do
        count = count + (one.person.isUser and 0 or one.chance - one.harm)
    end

    return met, count
end

-----------------------------------------------------------------------------
-- What It Does To Them
-----------------------------------------------------------------------------

-- Returns The Known Part Of An Amount With What Can Be Seen Of The Rest, And Notes What Stays Open
local function GetAmount(effect, user, unit, doubts)
    local amount = effect.amount or 0

    for field, names in pairs(effect.unknown or {}) do
        for name, factor in pairs(names) do
            local whose, measure = name:match('^(%a+)_(%a+)$')
            local owner = whose == 'source' and user or whose == 'target' and unit or nil

            if field == 'amount' and factor and owner ~= nil and measures[measure] ~= nil then
                amount = amount + factor * measures[measure](owner)
            else
                doubts[effect.kind .. ',' .. field .. ',' .. name] = true
            end
        end
    end

    return amount
end

-- Returns The Part Of Some Damage That Gets Through To A Unit
local function GetPassingShare(kind, unit)
    if kind == 'None' then
        return 1
    elseif kind:find('Magic', 1, true) then
        return kind == 'Magic' and unit:IsMagicImmune() and 0 or 1 - unit:GetMagicResistance()
    end

    return kind == 'Physical' and unit:IsPhysicalImmune() and 0 or 1 - unit:GetPhysicalResistance()
end

-- Returns How Long Somebody Stays In An Area, Which An Enemy Leaves By The Shortest Way As Soon As It Can Walk, And An Ally Does Not
local function GetStay(person, margin, heldTime)
    local stride = person.course.stride

    return (person.isOwn or stride <= 0) and huge or heldTime + margin / stride * stepLength
end

-- Returns How Often Somebody Gets An Amount That An Area Gives Only As Long As It Is There, Or Which Part Of It, And Notes If Nobody Knows For How Long
local function GetStayingFactor(effect, stay, doubts)
    local isForPlace = effect.on ~= 'target' and effect.on ~= 'self'
    local duration = effect.duration or 0
    local areaDuration = not effect.isOnce and effect.areaDuration or nil

    if effect.isPerSecond then
        local time = isForPlace and (areaDuration ~= nil or effect.state == nil) and min(stay, areaDuration or duration > 0 and duration or huge) or huge

        if not isForPlace or areaDuration == nil then
            doubts[effect.kind .. ',duration,removal'] = true
        end

        -- Where Nobody Knows For How Long At All, One Second Is All That Can Be Told
        return time < huge and time / 1000 or 1
    elseif not isForPlace or duration <= 0 then
        return 1
    elseif effect.state ~= nil then
        -- The State Goes On Without The Area, Which Begins It Anew As Long As Somebody Is There
        return areaDuration ~= nil and max(1, min(stay, areaDuration) / duration) or 1
    elseif effect.hits ~= nil and effect.hits > 1 then
        -- The First Part Comes At Once, And The Others After Equal Times
        return min(1, (floor(stay * (effect.hits - 1) / duration) + 1) / effect.hits)
    end

    return min(1, stay / duration)
end

-- Returns How Long A Disable Holds Altogether That Comes In Parts, Which Can Overlap
local function AddUp(parts)
    table.sort(parts, function(first, second) return first.start < second.start end)

    local sum, finish = 0, -huge

    for _, part in ipairs(parts) do
        sum = sum + max(0, part.finish - max(finish, part.start)) * part.weight
        finish = max(finish, part.finish)
    end

    return sum
end

-- Returns What The Use Does To Each Of Those Whom It Meets, As "casting.lua" Describes It, And Notes What It Rests On That Nobody Knows; The Damage Is Misjudged By This Error
function shared.DescribeHits(plan, shape, met, damageError, doubts)
    local hits = {}

    for _, one in ipairs(met) do
        local person, unit = one.person, one.person.unit
        local hit = { unit = unit, typeName = unit:GetTypeName(), chance = max(one.chance, one.harm), time = one.time, movement = person.course.kind, isGuess = person.isGuess, isHarmed = one.harm > one.chance, damage = 0, healing = 0, disables = {}, effects = {}, possible = {} }
        -- Whoever Is Under A Stun Already Stays Until It Is Over
        local parts, heldTime = {}, max(0, person.course.freeTime - one.time)
        local deltaX, deltaY = person.course.x - shape.x, person.course.y - shape.y

        hit.distance = sqrt(deltaX * deltaX + deltaY * deltaY)

        for _, item in ipairs(plan.effects) do
            local effect, meeting = item.effect, one.meetings[item.group.index]

            if meeting ~= nil then
                local isOpen = effect.condition ~= nil and effect.chance == nil or effect.isByDeath

                -- What The Same State Has Done Already Does Not Come In Full Again
                if isOpen or effect.isAgain then
                    insert(hit.possible, effect)
                    NoteCondition(effect, doubts)
                else
                    -- All Of This Counts For The Case That The Unit Is Met At All
                    local weight = one.chances[item.group.index] / hit.chance * (effect.chance or 1)
                    local amount, duration = GetAmount(effect, shape.context.user, unit, doubts), effect.duration or 0
                    local holds = effect.disables ~= nil and (effect.disables.stunned or effect.disables.immobilised)

                    -- A State Without A Time Of Its Own Lasts As Long As Somebody Is In The Area, And Nobody Leaves One That Holds It
                    if duration <= 0 and effect.areaDuration ~= nil and not effect.isOnce then
                        duration = holds and effect.areaDuration or min(effect.areaDuration, GetStay(person, meeting.margin, heldTime))
                    end

                    if holds then
                        heldTime = max(heldTime, duration)
                    end

                    local factor = GetStayingFactor(effect, GetStay(person, meeting.margin, heldTime), doubts)

                    insert(hit.effects, effect)

                    if effect.kind == 'damage' then
                        hit.damage = hit.damage + weight * amount * GetPassingShare(effect.type, unit) * factor * (1 + damageError)
                    elseif effect.kind == 'heal' then
                        hit.healing = hit.healing + weight * amount * factor
                    end

                    for disable in pairs(effect.disables or {}) do
                        parts[disable] = parts[disable] or {}
                        insert(parts[disable], { start = meeting.time, finish = meeting.time + duration, weight = weight })
                    end
                end
            end
        end

        for disable, list in pairs(parts) do
            hit.disables[disable] = AddUp(list)
        end

        -- Nobody Can Be Healed Beyond Its Full Health
        hit.healing = min(hit.healing, unit:GetMaxHealth() - unit:GetHealth())
        insert(hits, hit)
    end

    -- Whoever The Use Is For Comes First, And The Hero Itself Last
    table.sort(hits, function(first, second)
        if (first.unit == shape.context.user) ~= (second.unit == shape.context.user) then
            return second.unit == shape.context.user
        elseif first.isHarmed ~= second.isHarmed then
            return second.isHarmed
        elseif first.chance ~= second.chance then
            return first.chance > second.chance
        end

        -- The Numbers Of The Units Would Tell A Hero From Its Copies
        return first.distance < second.distance
    end)

    return hits
end
