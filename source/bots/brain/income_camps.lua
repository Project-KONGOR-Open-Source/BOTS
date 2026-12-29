-- What The Team Knows About The Camps Of The Jungle: Which Creeps It Has Seen In Each, How They Were Then, And Whether Others Must Have Come Since

-- "income.lua" Runs This File And Tells What Each Camp Has; "camps.Update" Looks At One Of Them In Each Frame, Which All Get Their Turn Within A Second

local object = getfenv(0).object

object.income.camps = {}

local clearing, camps, map = object.clearing, object.income.camps, object.map

local huge, min = math.huge, math.min

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, alive = 0x01, 0x20

-- A Creep That Has Lost Or Got Back Less Than This Share Of Its Health Makes No Other Fight
local healthTolerance = 0.05

-- The Creeps Of A Camp Stand No Farther From Its Middle Than This Share Of Its Radius When They Appear
local standingShare = 0.4

-- In How Many Directions From The Middle Of A Camp The Team Has To See
local directionCount = 8

local list

-- The "unit" And The "camp" Of Each Creep Of The Jungle, By Its Unique ID
local homes = {}

local nextFillTime = 0
local lookingPlace = 0

local function FindNearestLane(position)
    local nearestLane, nearestDistance

    for _, lane in ipairs(map.GetLanes()) do
        local distance = Vector3.Distance2D(position, map.GetLanePosition(lane, map.GetLaneDistance(lane, position)))

        if nearestDistance == nil or distance < nearestDistance then
            nearestLane, nearestDistance = lane, distance
        end
    end

    return nearestLane, nearestDistance
end

-- Returns The Places That The Team Has To See To Know Everybody In A Camp: Its Middle, And Those Around It Where Somebody Can Stand
local function FindSpots(camp)
    local spots, distance = { camp.position }, standingShare * camp.radius

    for direction = 1, directionCount do
        local angle = 2 * math.pi * direction / directionCount
        local spot = camp.position + Vector3.Create(math.cos(angle), math.sin(angle)) * distance
        local length = HoN.GetPathLength(camp.position, spot)

        if length ~= nil and length < 1.1 * distance then
            table.insert(spots, spot)
        end
    end

    return spots
end

-- Returns The Camps Of The Map, Which Are An Empty List On A Map Without A Jungle
function camps.GetList()
    if list ~= nil then
        return list
    end

    list = HoN.GetNeutralCamps()

    for _, camp in ipairs(list) do
        camp.nearestLane, camp.laneDistance = FindNearestLane(camp.position)
        camp.creeps, camp.groups, camp.spots = {}, {}, FindSpots(camp)
        camp.isEmpty, camp.isGuessed, camp.stacks = true, false, 0

        -- "version" Changes With What The Camp Holds, And "fillCount" Tells Groups Apart
        camp.version, camp.fillCount, camp.arrivals = 0, 0, {}
    end

    return list
end

-- Returns How Many Of Each Kind Are In A Group
local function CountKinds(group)
    local counts = {}

    for _, creep in ipairs(group) do
        counts[creep.kind] = (counts[creep.kind] or 0) + 1
    end

    return counts
end

local function Contains(counts, otherCounts)
    for kind, count in pairs(otherCounts) do
        if (counts[kind] or 0) < count then
            return false
        end
    end

    return true
end

-- Notes The Group That Has Come With The Last Filling, All Of Which The Team Sees, Unless It Knows Such A Group Already
-- Of A Group That Is Part Of Another One, Somebody Has Killed The Others Before The Team Came
local function KeepGroup(camp)
    local counts = CountKinds(camp.arrivals)
    local groups = { camp.arrivals }

    camp.arrivals = {}

    for _, group in ipairs(camp.groups) do
        local knownCounts = CountKinds(group)

        -- Of Two That Are Alike, The Newer One Can Have Become Stronger Since
        if not Contains(counts, knownCounts) then
            if Contains(knownCounts, counts) then
                return
            end

            table.insert(groups, group)
        end
    end

    -- Whoever Holds The Former List Notices That There Is Another One
    camp.groups = groups
end

-- Returns A Creep As It Is When It Has Just Appeared
local function Restore(creep)
    local restored = {}

    for name, value in pairs(creep) do
        restored[name] = value
    end

    restored.x, restored.y, restored.health = creep.homeX, creep.homeY, creep.maximumHealth

    return restored
end

local function CountStacks(camp)
    -- Whoever Is Guessed Has Come With The Last Filling
    local fills, count = { [camp.fillCount] = camp.isGuessed }, camp.isGuessed and 1 or 0

    for _, creep in ipairs(camp.creeps) do
        if not fills[creep.fillCount] then
            fills[creep.fillCount] = true
            count = count + 1
        end
    end

    camp.stacks = camp.maximumStacks ~= nil and min(count, camp.maximumStacks) or count
    camp.isEmpty = count == 0
end

-- Returns Whether The Team Sees Everybody Who Can Be In A Camp
local function IsInSight(camp)
    for _, spot in ipairs(camp.spots) do
        if not HoN.CanSeePosition(spot) then
            return false
        end
    end

    return true
end

-- Returns All That A Camp Can Hold, As Far As The Team Knows, Each As A List Of Creeps
-- Of A Group That The Team Has Seen Only In Part, It Knows The Rest If It Has Seen Such A Group Before
function camps.GetContents(camp)
    if not camp.isGuessed then
        return #camp.creeps > 0 and { camp.creeps } or {}
    end

    local contents, arrivals = {}, {}

    for _, creep in ipairs(camp.creeps) do
        if creep.fillCount == camp.fillCount then
            table.insert(arrivals, creep)
        end
    end

    local seenCounts = CountKinds(arrivals)

    for _, group in ipairs(camp.groups) do
        if Contains(CountKinds(group), seenCounts) then
            local missingCounts, content = CountKinds(group), {}

            for _, creep in ipairs(camp.creeps) do
                table.insert(content, creep)
            end

            for kind, count in pairs(seenCounts) do
                missingCounts[kind] = missingCounts[kind] - count
            end

            for _, creep in ipairs(group) do
                if missingCounts[creep.kind] > 0 then
                    missingCounts[creep.kind] = missingCounts[creep.kind] - 1
                    table.insert(content, creep)
                end
            end

            table.insert(contents, content)
        end
    end

    return contents
end

-- Returns The Camp Of A Creep That Has Not Been Seen Before
local function FindCamp(position)
    local nearestCamp, nearestDistance = nil, huge

    for _, camp in ipairs(list) do
        local distance = Vector3.Distance2D(position, camp.position)

        if distance < nearestDistance then
            nearestCamp, nearestDistance = camp, distance
        end
    end

    return nearestCamp
end

-- Returns A Hero Of The Team That Can Still Get Experience, If There Is One, And How Many Heroes The Team Has
function camps.FindHero()
    local anyHero, count = nil, 0

    for _, hero in pairs(HoN.GetHeroes(object:GetTeam())) do
        local level = hero:GetLevel()

        if anyHero == nil or HoN.GetExperienceForLevel(level + 1) > HoN.GetExperienceForLevel(level) then
            anyHero = hero
        end

        count = count + 1
    end

    return anyHero, count
end

-- Returns The Description Of A Creep In Sight, With What The Team Remembers Of It
local function Describe(unit, former, hero, heroCount, time)
    local creep = clearing.DescribeCreep(unit, hero, heroCount)

    -- What A Creep Gets Back Once Nobody Sees It Any More Is Counted From Here
    creep.seenTime, creep.seenHealth = time, creep.health

    -- A Creep That Attacks Somebody May Be Far From Its Place
    if former == nil or creep.x == former.x and creep.y == former.y and unit:GetAttackTarget() == nil then
        creep.homeX, creep.homeY = creep.x, creep.y
    else
        creep.homeX, creep.homeY = former.homeX, former.homeY
    end

    creep.fillCount = former ~= nil and former.fillCount or nil

    return creep
end

-- Has A Creep That Nobody Sees Get Back Its Health And Go Home, As Any Player Would Expect, And Returns Whether That Makes Another Fight
local function PassTime(creep, camp, time)
    local passedTime, hasChanged = time - creep.seenTime, false

    creep.health = min(creep.maximumHealth, creep.seenHealth + passedTime / 1000 * creep.healthRegen)

    if creep.health - creep.notedHealth > healthTolerance * creep.maximumHealth or creep.health == creep.maximumHealth and creep.notedHealth < creep.health then
        creep.notedHealth, hasChanged = creep.health, true
    end

    -- It Follows Nobody For Longer Than This
    if (creep.x ~= creep.homeX or creep.y ~= creep.homeY) and passedTime >= (camp.chaseTime or 0) then
        creep.x, creep.y, hasChanged = creep.homeX, creep.homeY, true
    end

    return hasChanged
end

-- Gives These Creeps What Their Abilities Do As Soon As That Has Been Read, And Returns Whether It Has Changed
local function RenewTalents(creeps)
    local hasChanged = false

    for _, creep in ipairs(creeps) do
        local talents = clearing.GetTalents(creep.kind)

        if creep.talents ~= talents then
            creep.talents, hasChanged = talents, true
        end
    end

    return hasChanged
end

local function LookAtCamp(camp)
    local time = HoN.GetMatchTime()
    local hero, heroCount = camps.FindHero()

    if hero == nil then
        return
    end

    local creeps, known = {}, {}
    local isInSight, hasChanged = IsInSight(camp), false

    for _, creep in ipairs(camp.creeps) do
        local unit = creep.unit

        if unit:IsValid() and unit:GetHealth() ~= nil and unit:IsAlive() and unit:GetOwnerPlayerID() == nil then
            local present = Describe(unit, creep, hero, heroCount, time)

            -- A Difference Counts From The Health For Which The Last Fight Was Played Through
            present.notedHealth = creep.notedHealth

            if math.abs(present.health - present.notedHealth) > healthTolerance * present.maximumHealth or present.damage ~= creep.damage or present.cooldown ~= creep.cooldown or present.talents ~= creep.talents then
                present.notedHealth, hasChanged = present.health, true
            end

            table.insert(creeps, present)
            known[unit] = true
        elseif unit:IsValid() and (unit:IsAlive() == false or unit:GetHealth() ~= nil) or HoN.CanSeePosition(Vector3.Create(creep.x, creep.y)) and HoN.CanSeePosition(Vector3.Create(creep.homeX, creep.homeY)) then
            -- The Team Sees That It Is Dead, That It Belongs To A Player Now, Or That It Is Neither Where It Was Nor Where It Belongs; A Creep That Dies Out Of Sight Is Not Valid Any More, Which No Player Would Know
            hasChanged = true
        else
            hasChanged = PassTime(creep, camp, time) or RenewTalents { creep } or hasChanged
            table.insert(creeps, creep)
        end
    end

    for uniqueID, unit in pairs(HoN.GetUnitsInRadius(camp.position, camp.radius, units + alive)) do
        if not known[unit] and unit:GetTeam() == HoN.GetNeutralTeam() and unit:GetOwnerPlayerID() == nil and unit:GetCanAttack() and unit:GetHealth() ~= nil then
            homes[uniqueID] = homes[uniqueID] or { unit = unit, camp = FindCamp(unit:GetPosition()) }

            if homes[uniqueID].camp == camp then
                local creep = Describe(unit, nil, hero, heroCount, time)

                creep.fillCount, creep.notedHealth = camp.fillCount, creep.health
                table.insert(creeps, creep)
                table.insert(camp.arrivals, Restore(creep))

                -- Who Sees Only Some Of The New Creeps Still Has To Guess The Others
                camp.isGuessed, hasChanged = not isInSight, true
            end
        end
    end

    camp.creeps = creeps

    if isInSight then
        if #camp.arrivals > 0 then
            KeepGroup(camp)
        end

        hasChanged = hasChanged or camp.isGuessed
        camp.isGuessed, camp.seenTime = false, time
    elseif next(known) ~= nil then
        camp.seenTime = time
    end

    local haveGroupsChanged = false

    for _, group in ipairs(camp.groups) do
        haveGroupsChanged = RenewTalents(group) or haveGroupsChanged
    end

    if haveGroupsChanged then
        -- Whoever Holds The Former List Notices That There Is Another One
        camp.groups = { unpack(camp.groups) }
    end

    if hasChanged or haveGroupsChanged and camp.isGuessed then
        camp.version = camp.version + 1
    end

    CountStacks(camp)
end

-- Notes That The Camps Have Been Filled, As Far As Nobody Who The Team Knows Of Has Stood In The Way
local function Refill()
    local time = HoN.GetMatchTime()

    if time < nextFillTime then
        return
    end

    nextFillTime = huge

    -- Nobody Asks For Creeps Again That Are Gone
    for uniqueID, home in pairs(homes) do
        if not home.unit:IsValid() then
            homes[uniqueID] = nil
        end
    end

    for index, present in ipairs(HoN.GetNeutralCamps()) do
        local camp = list[index]

        if camp.nextSpawnTime ~= nil and camp.nextSpawnTime ~= present.nextSpawnTime then
            local isBlocked = camp.maximumStacks ~= nil and camp.stacks >= camp.maximumStacks

            for _, creep in ipairs(camp.creeps) do
                isBlocked = isBlocked or Vector3.Distance2D(Vector3.Create(creep.x, creep.y), camp.position) <= camp.radius
            end

            camp.fillCount, camp.arrivals = camp.fillCount + 1, {}

            -- What The Team Sees It Does Not Have To Guess
            if not isBlocked and not camp.isGuessed and not IsInSight(camp) then
                camp.isGuessed = true
                camp.version = camp.version + 1
                CountStacks(camp)
            end
        end

        camp.nextSpawnTime = present.nextSpawnTime
        nextFillTime = min(nextFillTime, present.nextSpawnTime or huge)
    end
end

-- Goes On With The Next Camp
function camps.Update()
    if #camps.GetList() > 0 then
        Refill()
        lookingPlace = lookingPlace % #list + 1
        LookAtCamp(list[lookingPlace])
    end
end
