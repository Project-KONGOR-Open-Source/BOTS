-- What The Team Knows About The Camps Of The Jungle: Which Creeps It Has Seen In Each, How They Were Then, And Whether Others Must Have Come Since

-- "income.lua" Runs This File And Tells What Each Camp Has; "camps.Update" Looks At One Of Them In Each Frame, Which All Get Their Turn Within A Second

local object = getfenv(0).object

object.income.camps = {}

local clearing, camps, map = object.clearing, object.income.camps, object.map

local huge, max, min = math.huge, math.max, math.min

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, alive = 0x01, 0x20

-- A Creep That Has Lost Or Got Back Less Than This Share Of Its Health Makes No Other Fight
local healthTolerance = 0.05

-- The Creeps Of A Camp Stand No Farther From Its Middle Than This Share Of Its Radius When They Appear
local standingShare = 0.4

-- In How Many Directions From The Middle Of A Camp The Team Has To See
local directionCount = 8

local list

-- How Many Heroes The Team Has, Among Whom They Can Share Experience
local heroCount = 0

-- The "unit" And The "camp" Of Each Creep Of The Jungle, By Its Unique ID, With The "arrivals" Of The Camp Among Which It Came, And The "creep" As The Team Has Seen It Last
local homes = {}

-- What Each Group Is Like When It Has Just Come, By Its Kinds And By How Far It Follows Somebody, Since Many Camps Can Hold The Same Ones
local fillings = {}

-- The Kinds Whose Definitions Nobody Has Read Yet
local unreadKinds = {}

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

-- Returns How Many Of Each Kind There Are
local function CountKinds(kinds)
    local counts = {}

    for _, kind in ipairs(kinds) do
        counts[kind] = (counts[kind] or 0) + 1
    end

    return counts
end

-- Returns The Camps Of The Map, Which Are An Empty List On A Map Without A Jungle
function camps.GetList()
    if list ~= nil then
        return list
    end

    list = HoN.GetNeutralCamps()

    for _, camp in ipairs(list) do
        camp.nearestLane, camp.laneDistance = FindNearestLane(camp.position)
        camp.creeps, camp.spots = {}, FindSpots(camp)
        camp.isEmpty, camp.isGuessed, camp.stacks = true, false, 0

        -- "version" Changes With What The Camp Holds, And "arrivals" Has The Kinds Of The Creeps That The Team Has Seen Since It Knew All Who Were There, Dead Ones Too
        camp.version, camp.arrivals, camp.counts = 0, {}, {}

        for place, kinds in ipairs(camp.groups) do
            table.sort(kinds)
            camp.counts[place] = CountKinds(kinds)

            for _, kind in ipairs(kinds) do
                unreadKinds[kind] = true
            end
        end
    end

    return list
end

-- Reads What The Definition Of One More Kind Of Creep Tells, And Returns Whether There Was One Left
function camps.ReadNext()
    local kind = next(unreadKinds)

    if kind == nil then
        return false
    end

    unreadKinds[kind] = nil
    clearing.DescribeGroup({ kind }, 0, 0, 1)

    return true
end

local function Contains(counts, otherCounts)
    for kind, count in pairs(otherCounts) do
        if (counts[kind] or 0) < count then
            return false
        end
    end

    return true
end

-- Returns The Places Of The Groups Of Which Creeps Of These Kinds Can Be A Part
local function FindGroups(camp, kinds)
    local places, counts = {}, CountKinds(kinds)

    for place, groupCounts in ipairs(camp.counts) do
        if Contains(groupCounts, counts) then
            table.insert(places, place)
        end
    end

    return places
end

-- Returns How Many Groups It Takes At Least To Have All These Creeps, Of Which Some Can Have Died, But No More Than So Many
local function CountGroups(camp, counts, most)
    if next(counts) == nil or most == 0 then
        return 0
    end

    local fewest, isKnown = most, false

    for _, groupCounts in ipairs(camp.counts) do
        local others, isSmaller = {}, false

        for kind, count in pairs(counts) do
            local missingCount = count - (groupCounts[kind] or 0)

            others[kind] = missingCount > 0 and missingCount or nil
            isSmaller = isSmaller or missingCount < count
        end

        if isSmaller then
            fewest, isKnown = min(fewest, 1 + CountGroups(camp, others, fewest - 1)), true
        end
    end

    -- What Is In No Group Has Come In Another Way
    return isKnown and fewest or 0
end

local function CountStacks(camp)
    local kinds, formerKinds = {}, {}

    for _, creep in ipairs(camp.creeps) do
        table.insert(kinds, creep.kind)

        if creep.home.arrivals ~= camp.arrivals then
            table.insert(formerKinds, creep.kind)
        end
    end

    local most = camp.maximumStacks or #kinds
    local count = max(min(#kinds, 1), CountGroups(camp, CountKinds(kinds), most))

    -- Whoever Is Guessed Has Come With The Last Filling
    if camp.isGuessed then
        count = max(count, 1 + CountGroups(camp, CountKinds(formerKinds), most))
    end

    camp.stacks = camp.maximumStacks ~= nil and min(count, camp.maximumStacks) or count
    camp.isEmpty = count == 0
end

-- Returns How Likely Each Group Of A Camp Is To Come Next, If These Say How Likely Each Is The One That Came Last, Or Nothing Says It Because None Has Come Yet
function camps.GetNextShares(camp, shares)
    local count, nextShares = #camp.groups, {}

    for place = 1, count do
        nextShares[place] = shares == nil and 1 / count or 0
    end

    for formerPlace, share in ipairs(shares or {}) do
        -- None Comes Twice In A Row, But The Next One In The List In Its Place, Or After The Last One The One Before It
        local heir = formerPlace < count and formerPlace + 1 or max(1, count - 1)

        for place = 1, count do
            local follower = place ~= formerPlace and place or heir

            nextShares[follower] = nextShares[follower] + share / count
        end
    end

    return nextShares
end

-- Returns The Places Of The Groups That Can Have Come Last, And Whether The Team Has Seen All Creeps Of That Group
local function FindLastGroups(camp)
    local places = FindGroups(camp, camp.arrivals)

    -- Some Of Its Creeps Can Be Missing, But Only If There Is No Group With Exactly Those That The Team Has Seen
    for _, place in ipairs(places) do
        if #camp.arrivals > 0 and #camp.groups[place] == #camp.arrivals then
            return { place }, true
        end
    end

    return places, false
end

-- Notes Which Group Came Last, Once The Team Has Seen All Of It, Or As Much As It Will Ever See
local function NoteArrivals(camp)
    local places = FindLastGroups(camp)

    -- A Stack That Nobody Has Seen Before Tells Nothing
    if #camp.arrivals > 0 and #places > 0 then
        camp.shares = {}

        for place = 1, #camp.groups do
            camp.shares[place] = 0
        end

        for _, place in ipairs(places) do
            camp.shares[place] = 1 / #places
        end
    end

    -- Whoever Came Among The Others Is Not New Any More
    camp.arrivals = {}
end

-- Notes That Another Group Has Come, Of Which Nobody Has Seen Anything Yet
local function NoteFilling(camp)
    NoteArrivals(camp)
    camp.isGuessed, camp.shares = true, camps.GetNextShares(camp, camp.shares)
end

-- Returns Whether A Camp Can Have Been Filled Since The Team Saw Somebody There
local function CanHaveBeenFilled(camp)
    return camp.fillTime ~= nil and camp.seenTime < camp.fillTime
end

-- Notes The Creeps That The Team Sees For The First Time
local function AddArrivals(camp, creeps)
    local kinds, allKinds = {}, { unpack(camp.arrivals) }

    for _, creep in ipairs(creeps) do
        table.insert(kinds, creep.kind)
        table.insert(allKinds, creep.kind)
    end

    -- If The Team Knew All Who Were There, Or These Cannot Be Of One Group With Those That It Saw Before The Last Filling, They Have Come With A Later One
    if #FindGroups(camp, kinds) > 0 and (not camp.isGuessed or #FindGroups(camp, allKinds) == 0 and CanHaveBeenFilled(camp)) then
        NoteFilling(camp)
    end

    for _, creep in ipairs(creeps) do
        table.insert(camp.arrivals, creep.kind)
        creep.home.arrivals = camp.arrivals
    end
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

-- Returns Whether More Is Known About Some Creeps That Were Described By Their Definitions, Or Whether Others Share Their Experience
local function HaveChanged(creeps)
    for _, creep in ipairs(creeps) do
        if creep.talents ~= clearing.GetTalents(creep.kind) or #creep.experience ~= heroCount then
            return true
        end
    end

    return false
end

-- Returns Creeps With Whom A Hero Can Have To Fight All At Once, With What "income.lua" Has To Know About Them
local function MakeContent(camp, creeps)
    creeps.chaseTime, creeps.chaseDistance, creeps.fights = camp.chaseTime, camp.chaseDistance, {}

    return creeps
end

-- Returns What A Camp Holds After Each Of Its Groups Has Come Into It While It Was Empty, In The Order Of The Groups
function camps.GetFillings(camp)
    if camp.fillings ~= nil then
        return camp.fillings
    end

    camp.fillings = { places = {} }

    for place, kinds in ipairs(camp.groups) do
        local title = table.concat({ camp.chaseTime or huge, camp.chaseDistance or huge, unpack(kinds) }, ' ')

        if fillings[title] == nil or HaveChanged(fillings[title]) then
            fillings[title] = MakeContent(camp, clearing.DescribeGroup(kinds, 0, 0, heroCount))

            -- It Stands At No Place Of The Map
            fillings[title].isAnywhere = true
        end

        camp.fillings[place], camp.fillings.places[place] = fillings[title], place
    end

    return camp.fillings
end

-- Returns All That A Camp Can Hold Now As Far As The Team Knows, Each As A List Of Creeps, And How Likely Each Of Them Is
-- If The Team Still Guesses Which Group Came Last, "places" Has That Of The Group For Each Of Them
function camps.GetContents(camp)
    local shares = camp.isGuessed and (camp.shares or camps.GetNextShares(camp)) or nil

    if camp.isGuessed and #camp.creeps == 0 and #camp.arrivals == 0 then
        return camps.GetFillings(camp), shares
    elseif camp.contents ~= nil and camp.contents.version == camp.version then
        return camp.contents, camp.contents.shares
    end

    local places = camp.isGuessed and FindGroups(camp, camp.arrivals) or {}
    local contents = { version = camp.version, shares = {}, places = #places > 0 and places or nil }
    local total = 0

    for _, place in ipairs(places) do
        local missingCounts, missingKinds = CountKinds(camp.arrivals), {}

        for _, kind in ipairs(camp.groups[place]) do
            if (missingCounts[kind] or 0) > 0 then
                missingCounts[kind] = missingCounts[kind] - 1
            else
                table.insert(missingKinds, kind)
            end
        end

        local creeps = { unpack(camp.creeps) }

        for _, creep in ipairs(clearing.DescribeGroup(missingKinds, camp.position.x, camp.position.y, heroCount, camp.creeps)) do
            table.insert(creeps, creep)
        end

        table.insert(contents, MakeContent(camp, creeps))
        table.insert(contents.shares, shares[place])
        total = total + shares[place]
    end

    -- The Team Knows All Of Them, Or They Have Come In More Than One Group
    if #contents == 0 then
        contents[1], contents.shares[1], total = MakeContent(camp, { unpack(camp.creeps) }), 1, 1
    end

    for index, share in ipairs(contents.shares) do
        -- What The Team Sees Can Speak Against What It Took For Likely
        contents.shares[index] = total > 0 and share / total or 1 / #contents
    end

    camp.contents = contents

    return contents, contents.shares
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
local function Describe(unit, home, hero, time)
    local creep, former = clearing.DescribeCreep(unit, hero, heroCount), home.creep

    -- What A Creep Gets Back Once Nobody Sees It Any More Is Counted From Here
    creep.seenTime, creep.seenHealth = time, creep.health

    -- A Creep That Attacks Somebody May Be Far From Its Place
    if former == nil or creep.x == former.x and creep.y == former.y and unit:GetAttackTarget() == nil then
        creep.homeX, creep.homeY = creep.x, creep.y
    else
        creep.homeX, creep.homeY = former.homeX, former.homeY
    end

    creep.home, home.creep = home, creep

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

-- Gives A Creep What Its Abilities Do As Soon As That Has Been Read, And Returns Whether It Has Changed
local function RenewTalents(creep)
    local talents = clearing.GetTalents(creep.kind)
    local hasChanged = creep.talents ~= talents

    creep.talents = talents

    return hasChanged
end

local function LookAtCamp(camp, hero)
    local time = HoN.GetMatchTime()
    local creeps, newCreeps, known = {}, {}, {}
    local isInSight, hasChanged = IsInSight(camp), false

    for _, creep in ipairs(camp.creeps) do
        local unit = creep.unit

        if unit:IsValid() and unit:GetHealth() ~= nil and unit:IsAlive() and unit:GetOwnerPlayerID() == nil then
            local present = Describe(unit, creep.home, hero, time)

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
            hasChanged = PassTime(creep, camp, time) or hasChanged
            hasChanged = RenewTalents(creep) or hasChanged
            table.insert(creeps, creep)
        end
    end

    for uniqueID, unit in pairs(HoN.GetUnitsInRadius(camp.position, camp.radius, units + alive)) do
        if not known[unit] and unit:GetTeam() == HoN.GetNeutralTeam() and unit:GetOwnerPlayerID() == nil and unit:GetCanAttack() and unit:GetHealth() ~= nil then
            homes[uniqueID] = homes[uniqueID] or { unit = unit, camp = FindCamp(unit:GetPosition()) }

            local home = homes[uniqueID]

            if home.camp == camp then
                local isKnown = home.creep ~= nil
                local creep = Describe(unit, home, hero, time)

                creep.notedHealth, hasChanged = creep.health, true
                table.insert(creeps, creep)

                -- A Creep Of Which The Team Has Only Lost Sight For A While Has Not Come Anew
                if not isKnown then
                    table.insert(newCreeps, creep)
                end
            end
        end
    end

    camp.creeps = creeps

    if #newCreeps > 0 then
        AddArrivals(camp, newCreeps)
        camp.isGuessed = true
    end

    -- Once The Team Has Seen A Whole Group, It Has Nobody Else To Guess, Even If It Does Not See All Of The Camp
    if isInSight or camp.isGuessed and select(2, FindLastGroups(camp)) then
        NoteArrivals(camp)
        hasChanged, camp.isGuessed = hasChanged or camp.isGuessed, false
    end

    if isInSight or next(known) ~= nil or #newCreeps > 0 then
        camp.seenTime = time
    end

    for _, filling in ipairs(camp.fillings or {}) do
        if HaveChanged(filling) then
            camp.fillings, hasChanged = nil, hasChanged or camp.isGuessed
        end
    end

    if hasChanged then
        camp.version = camp.version + 1
        CountStacks(camp)
    end
end

-- Returns Whether Creeps That Nobody Has Seen Can Keep A Camp From Being Filled Now
local function HidesCreeps(camp)
    if not camp.isGuessed or #camp.arrivals == 0 then
        -- A Group Of Which Nobody Has Seen Anything Stays, Or Another One Would Come Each Minute Without A Reason
        return camp.isGuessed
    end

    -- If Nobody Has Seen Any Of Them Since The Last Filling, Somebody Else Can Have Killed The Others Before That
    return #FindGroups(camp, camp.arrivals) > 0 and not CanHaveBeenFilled(camp)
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
            local isBlocked = HidesCreeps(camp) or camp.maximumStacks ~= nil and camp.stacks >= camp.maximumStacks

            for _, creep in ipairs(camp.creeps) do
                isBlocked = isBlocked or Vector3.Distance2D(Vector3.Create(creep.x, creep.y), camp.position) <= camp.radius
            end

            -- What The Team Sees It Does Not Have To Guess
            if not isBlocked and not IsInSight(camp) then
                NoteFilling(camp)
                camp.version = camp.version + 1
                CountStacks(camp)
            end

            camp.fillTime = camp.nextSpawnTime
        end

        camp.nextSpawnTime = present.nextSpawnTime
        nextFillTime = min(nextFillTime, present.nextSpawnTime or huge)
    end
end

-- Goes On With The Next Camp
function camps.Update()
    local hero, count = camps.FindHero()

    if hero ~= nil and #camps.GetList() > 0 then
        heroCount = count
        Refill()
        lookingPlace = lookingPlace % #list + 1
        LookAtCamp(list[lookingPlace], hero)
    end
end
