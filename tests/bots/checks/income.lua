-- Checks Of What The Team's Brain Knows About The Camps Of The Jungle, And Of What It Says That A Hero Pays And Earns There And On The Lanes

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, ReplaceSetting, ClearMap, ResetHeroes = checking.Expect, checking.WaitFor, checking.Replace, checking.ReplaceSetting, checking.ClearMap, checking.ResetHeroes
local GetBots, GetEnemyTeam, GetHeroID, ThinkAs, arena = checking.GetBots, checking.GetEnemyTeam, checking.GetHeroID, checking.ThinkAs, checking.arena

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, alive = 0x01, 0x20

-- From Here, A Hero Sees A Camp, And No Creep Of It Notices The Hero
local lookingDistance = 900

-- The Heroes Of Two Camps That Are Cleared At The Same Time Are Too Far Away From Each Other To Share Anything
local sharingDistance = 2000

-- How Far A Forecast May Be Off, As A Share Of What Came, And How Many Of Ten May Be Worse
local tolerance, worseShare = 0.2, 0.1

-- The River, And A Hill Beside It
local riverbed, hilltop = Vector3.Create(3900, 10900), Vector3.Create(3900, 11420)

-- How Much Health May Always Be Missing Or Too Much, As A Share Of All That The Hero Has, Since One Hit More Or Less Is A Matter Of Luck
local healthTolerance = 0.05

-- With These, Some Heroes Can Clear A Camp At The First Level Already
local strongItems = { 'Item_Lifetube', 'Item_Lifetube', 'Item_Punchdagger', 'Item_Punchdagger' }

-- With These, Much Of A Fight Is A Matter Of Luck, Which Evens Out Only In A Long One
local deflectingItems = { 'Item_IronBuckler', 'Item_Lifetube', 'Item_Punchdagger', 'Item_Punchdagger' }

-- With One Of These, A Hero Hits Harder After It Has Hidden, Which No Bot Does Yet
local sneakingItems = { 'Item_Stealth', 'Item_Lifetube', 'Item_Lifetube', 'Item_Punchdagger' }

-- A Check With Fewer Fights Shows Nothing
local leastFights = 10

-- A Fight That Takes Longer Is Lost, In Seconds
local longestFight = 150

local function GetIncome()
    local teamBrain = HoN.GetTeamBotBrain()

    return teamBrain ~= nil and teamBrain.income or error('the team brain does not know what a place is worth', 2)
end

local function ExpectNear(what, actual, expected, limit)
    if math.abs(actual - expected) > limit then
        error(what .. ': expected ' .. expected .. ', give or take ' .. limit .. ', got ' .. actual, 2)
    end
end

-- Returns The Creeps Of The Jungle Near A Place That The Team Sees
local function FindCreeps(position, radius)
    local creeps = {}

    for _, unit in pairs(HoN.GetUnitsInRadius(position, radius, units + alive)) do
        if unit:GetTeam() == HoN.GetNeutralTeam() and unit:GetHealth() ~= nil then
            table.insert(creeps, unit)
        end
    end

    return creeps
end

-- Returns The Numbers By Which "Testing" Knows The Creeps Of The Jungle
local function GetCreepIDs()
    local creepIDs = {}

    for _, entity in pairs(Testing.GetWorldEntityList()) do
        if Testing.GetEntityInfo(entity.entityID).typeName:find('^Neutral_') then
            table.insert(creepIDs, entity.entityID)
        end
    end

    return creepIDs
end

-- Makes All Creeps Of The Jungle Twice As Strong
local function DoubleCreeps()
    for _, creepID in ipairs(GetCreepIDs()) do
        Testing.ApplyState(creepID, 'State_BrainCheck_TwiceAsStrong', 600000)
        Testing.Refresh(creepID)
    end
end

local function IsInCamp(creepID, camp)
    local position = Testing.GetEntityInfo(creepID).position

    return Vector3.Distance2D(Vector3.Create(position.x, position.y), camp.position) <= camp.radius
end

-- Returns The Kinds Of The Creeps That Are In A Camp, Whether Or Not Anybody Sees Them
local function GetTrueKinds(camp)
    local kinds = {}

    for _, creepID in ipairs(GetCreepIDs()) do
        if IsInCamp(creepID, camp) then
            table.insert(kinds, Testing.GetEntityInfo(creepID).typeName)
        end
    end

    table.sort(kinds)

    return table.concat(kinds, ' ')
end

-- Takes All Creeps Of The Jungle Away, Except For Those In Some Camps, And Leaves No Corpses
local function EmptyCamps(keptCamps)
    for _, creepID in ipairs(GetCreepIDs()) do
        local isKept = false

        for _, camp in ipairs(keptCamps or {}) do
            isKept = isKept or IsInCamp(creepID, camp)
        end

        if not isKept then
            Testing.Delete(creepID)
        end
    end

    coroutine.yield()
end

-- Fills Each Camp With One Of The Groups That It Can Hold, But Never With The Same One As The Last Time, Unless Somebody Stands In It
local function FillCamps()
    local setting = Cvar.GetCvar('g_spawnNeutrals')

    setting:Set('true')
    Testing.SpawnNeutrals()
    setting:Set('false')
    coroutine.yield()
end

local function PutAt(bot, place)
    Testing.SetPosition(GetHeroID(bot), place.x, place.y)
end

-- What A Team Sees Follows Its Heroes A Little Later
local function WaitForSight()
    for _ = 1, 8 do
        coroutine.yield()
    end
end

-- Puts The Hero Of A Bot Where It Sees A Camp And Can Walk Straight Into It, And Returns That Place, Or Nothing If There Is None
local function FindPlace(bot, camp)
    for angle = 0, 345, 15 do
        local place = camp.position + Vector3.Create(math.cos(math.rad(angle)), math.sin(math.rad(angle))) * lookingDistance
        local length = HoN.GetPathLength(place, camp.position)

        if length ~= nil and length < lookingDistance * 1.02 then
            PutAt(bot, place)
            WaitForSight()

            local canSee = true

            for _, spot in ipairs(camp.spots) do
                canSee = canSee and HoN.CanSeePosition(spot)
            end

            if canSee then
                return place
            end
        end
    end
end

-- Returns The First Camps That A Hero Can See And Walk Straight Into, As Many As Are Wanted, Each With Its "place" There, As The Team's Brain Has Them
local function FindCamps(bot, count)
    local camps = {}

    for _, camp in ipairs(GetIncome().GetCamps()) do
        local place = #camps < count and FindPlace(bot, camp) or nil

        if place ~= nil then
            table.insert(camps, { camp = camp, place = place })
        end
    end

    -- Whoever Fills The Camps Now Can Rely On Nobody Seeing That
    PutAt(bot, arena)
    WaitForSight()

    return camps
end

-- Waits Until The Team Has Looked At Every Camp Again
local function WaitForLooks()
    local time = HoN.GetGameTime()

    WaitFor('the team to look at its camps', 5, function() return HoN.GetGameTime() >= time + 2000 end)
end

local function GetKinds(creeps)
    local kinds = {}

    for _, creep in ipairs(creeps) do
        table.insert(kinds, creep.kind or creep:GetTypeName())
    end

    table.sort(kinds)

    return table.concat(kinds, ' ')
end

function checks.Camp_Is_Known_As_It_Was_Last_Seen()
    ClearMap()
    ResetHeroes { position = arena }
    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local camp = found.camp

    FillCamps()
    PutAt(object, found.place)
    WaitForLooks()

    local creeps = FindCreeps(camp.position, camp.radius)

    Expect('how many creeps the team knows', #camp.creeps, #creeps)
    Expect('which creeps the team knows', GetKinds(camp.creeps), GetKinds(creeps))
    Expect('whether the camp is empty', camp.isEmpty, false)
    Expect('whether the team guesses', camp.isGuessed, false)
    Expect('how many groups there are', camp.stacks, 1)

    -- One Creep Is Hurt While The Team Sees It, And Then Again When Nobody Does
    local wounded = camp.creeps[1].unit
    local position = wounded:GetPosition()
    local woundedID

    -- Between Two Looks Of The Team, A Creep Gets Back No More Than This, Which Is Far Less Than It Loses Here
    local regainedHealth = 10

    for _, creepID in ipairs(GetCreepIDs()) do
        local creepPosition = Testing.GetEntityInfo(creepID).position

        if Vector3.Distance2D(Vector3.Create(creepPosition.x, creepPosition.y), position) < 1 then
            woundedID = creepID
        end
    end

    local function GetKnownHealth()
        for _, creep in ipairs(camp.creeps) do
            if creep.unit == wounded then
                return creep.health
            end
        end
    end

    Testing.DamageEntity(woundedID, 100)
    WaitForLooks()
    ExpectNear('the health of a creep in sight', GetKnownHealth(), wounded:GetHealth(), regainedHealth)

    local knownHealth, knownTime, creepCount = GetKnownHealth(), HoN.GetGameTime(), #camp.creeps
    local healthRegen = wounded:GetHealthRegen()

    PutAt(object, arena)
    WaitFor('the creep to be out of sight', 5, function() return wounded:GetHealth() == nil end)
    Testing.DamageEntity(woundedID, 100)
    WaitForLooks()

    -- The Team Expects The Creep To Get Its Health Back, But Does Not Know That Somebody Has Hurt It
    ExpectNear('the health of a creep out of sight', GetKnownHealth(), knownHealth, regainedHealth + (HoN.GetGameTime() - knownTime) / 1000 * healthRegen)

    local seenTime = camp.seenTime

    EmptyCamps()
    WaitForLooks()
    Expect('how many creeps the team remembers', #camp.creeps, creepCount)
    Expect('whether the team knows that the camp is empty', camp.isEmpty, false)
    Expect('when the team has seen the camp last', camp.seenTime, seenTime)

    PutAt(object, found.place)
    WaitForLooks()
    Expect('how many creeps the team believes in when it sees none', #camp.creeps, 0)
    Expect('whether the team sees that the camp is empty', camp.isEmpty, true)
    Expect('how many groups there are in an empty camp', camp.stacks, 0)
end

-- Returns The Number By Which "Testing" Knows A Creep Of The Jungle That The Team Sees
local function FindCreepID(creep)
    local position = creep.unit:GetPosition()

    for _, creepID in ipairs(GetCreepIDs()) do
        local creepPosition = Testing.GetEntityInfo(creepID).position

        if Vector3.Distance2D(Vector3.Create(creepPosition.x, creepPosition.y), position) < 1 then
            return creepID
        end
    end
end

function checks.Creep_Out_Of_Sight_Gets_Its_Health_Back_And_Goes_Home()
    ClearMap()
    ResetHeroes { position = arena }
    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local camp = found.camp

    FillCamps()
    PutAt(object, found.place)
    WaitForLooks()

    -- As If Somebody Had Drawn It Away And Hurt It
    local creep = camp.creeps[1]
    local creepID, unit = FindCreepID(creep), creep.unit
    local homeX, homeY = creep.homeX, creep.homeY
    local outside = camp.position + (found.place - camp.position) * (1.2 * camp.radius / lookingDistance)

    Testing.DamageEntity(creepID, 0.9 * creep.maximumHealth)
    Testing.SetPosition(creepID, outside.x, outside.y)
    WaitFor('the team to notice both', 5, function()
        creep = camp.creeps[1]

        return creep.unit == unit and creep.health < 0.5 * creep.maximumHealth and creep.x ~= homeX
    end)
    PutAt(object, arena)
    WaitFor('the creep to be out of sight', 5, function() return unit:GetHealth() == nil end)

    -- The Team Can Have Looked At It Again On The Way
    creep = camp.creeps[1]

    -- As If Its Kind Healed Faster, Which Takes Minutes Otherwise
    local version, seenHealth = camp.version, creep.health

    creep.healthRegen = 0.1 * creep.maximumHealth
    WaitFor('half of its health to come back', 10, function() return creep.health > seenHealth + 0.4 * creep.maximumHealth end)
    Expect('whether that makes another fight', camp.version > version, true)
    WaitFor('all of its health to come back', 10, function() return creep.health == creep.maximumHealth end)
    WaitFor('the creep to go home', 30, function() return creep.x == creep.homeX and creep.y == creep.homeY end)
    Expect('where the creep belongs', creep.homeX == homeX and creep.homeY == homeY, true)
end

function checks.Health_Of_A_Creep_Out_Of_Sight_Is_What_It_Really_Has()
    ClearMap()
    ResetHeroes { position = arena }
    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local camp = found.camp

    FillCamps()
    PutAt(object, found.place)
    WaitForLooks()

    local creepID, unit = FindCreepID(camp.creeps[1]), camp.creeps[1].unit

    Testing.DamageEntity(creepID, 0.5 * camp.creeps[1].maximumHealth)
    WaitForLooks()

    local seenHealth, seenTime = camp.creeps[1].health, HoN.GetGameTime()

    PutAt(object, arena)
    WaitFor('the creep to be out of sight', 5, function() return unit:GetHealth() == nil end)

    -- Each Look At A Creep In Sight Describes It Anew
    local creep = camp.creeps[1]

    WaitFor('some time to pass', 20, function() return HoN.GetGameTime() >= seenTime + 15000 end)

    local trueHealth = Testing.GetEntityInfo(creepID).health.health

    Expect('whether the creep has got back anything', trueHealth > seenHealth, true)
    -- The Team Looks At Each Camp Once In A While
    ExpectNear('the health of the creep', creep.health, trueHealth, 2 * creep.healthRegen + 1)
end

function checks.Creeps_Out_Of_Sight_Get_What_Has_Been_Read_About_Their_Kind_Since()
    ClearMap()
    ResetHeroes { position = arena }
    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local camp = found.camp

    FillCamps()
    PutAt(object, found.place)
    WaitForLooks()

    local unit = camp.creeps[1].unit

    PutAt(object, arena)
    WaitFor('the creeps to be out of sight', 5, function() return unit:GetHealth() == nil end)
    WaitForLooks()

    -- As If The Abilities Of All Kinds Had Been Read Only Now
    local version, talents = camp.version, { criticalFactor = 2, auras = {} }

    Replace(HoN.GetTeamBotBrain().clearing, 'GetTalents', function() return talents end)
    WaitForLooks()

    for _, creep in ipairs(camp.creeps) do
        Expect('whether the team knows what a ' .. creep.kind .. ' does', creep.talents == talents, true)
    end

    for _, creeps in ipairs(GetIncome().camps.GetFillings(camp)) do
        for _, creep in ipairs(creeps) do
            Expect('whether the team expects that of the next ' .. creep.kind, creep.talents == talents, true)
        end
    end

    Expect('whether that makes another fight', camp.version > version, true)
end

-- Returns The Place Of The Group That Has These Kinds, Given As "GetKinds" Returns Them, Among Those Of A Camp
local function FindGroup(camp, kinds)
    for place, group in ipairs(camp.groups) do
        if table.concat(group, ' ') == kinds then
            return place
        end
    end
end

function checks.Next_Group_Of_A_Camp_Comes_As_Often_As_Told()
    ClearMap()

    local income = GetIncome()
    local list, lastPlaces = income.GetCamps(), {}
    local roundCount, comingCount, toldHeirs, heirs = 40, 0, 0, 0

    -- Returns The Kinds Of The Creeps Of Every Camp, Whether Or Not Anybody Sees Them
    local function GetAllKinds()
        local kinds = {}

        for index in ipairs(list) do
            kinds[index] = {}
        end

        for _, creepID in ipairs(GetCreepIDs()) do
            local info = Testing.GetEntityInfo(creepID)
            local nearest, nearestDistance = nil, math.huge

            for index, camp in ipairs(list) do
                local distance = Vector3.Distance2D(Vector3.Create(info.position.x, info.position.y), camp.position)

                if distance < nearestDistance then
                    nearest, nearestDistance = index, distance
                end
            end

            table.insert(kinds[nearest], info.typeName)
        end

        for index, names in ipairs(kinds) do
            table.sort(names)
            kinds[index] = table.concat(names, ' ')
        end

        return kinds
    end

    for _ = 1, roundCount do
        EmptyCamps()

        -- A Camp Forgets Only After A While That A Group Is Gone Which Nobody Has Killed, And Holds No More Than So Many
        WaitFor('the camps to be filled', 20, function()
            FillCamps()

            return #GetCreepIDs() > 0
        end)

        local kinds = GetAllKinds()

        for index, camp in ipairs(list) do
            local place, lastPlace = FindGroup(camp, kinds[index]), lastPlaces[index]

            Expect('whether "' .. kinds[index] .. '" in camp ' .. index .. ' is one of the groups that it can hold', place ~= nil, true)

            if lastPlace ~= nil and #camp.groups > 2 then
                local shares, total, likeliest = {}, 0, 1

                for other = 1, #camp.groups do
                    shares[other] = other == lastPlace and 1 or 0
                end

                shares = income.camps.GetNextShares(camp, shares)

                for other, share in ipairs(shares) do
                    total, likeliest = total + share, share > shares[likeliest] and other or likeliest
                end

                ExpectNear('how likely all groups are together', total, 1, 0.001)
                Expect('whether a group can come twice in a row', shares[lastPlace] == 0 and place ~= lastPlace, true)
                comingCount, toldHeirs, heirs = comingCount + 1, toldHeirs + shares[likeliest], heirs + (place == likeliest and 1 or 0)
            end

            lastPlaces[index] = place
        end
    end

    -- Luck Leaves It That Far Off Less Than Once In Ten Thousand Times
    ExpectNear('how often the likeliest group came in ' .. comingCount .. ' times', heirs, toldHeirs, 2 * math.sqrt(comingCount))
end

function checks.Creep_That_Nobody_Has_Seen_Is_Described_As_It_Turns_Out_To_Be()
    ClearMap()
    ResetHeroes { position = arena }
    EmptyCamps()

    local GetFillings = GetIncome().camps.GetFillings
    local found, seenKinds, kindCount = FindCamps(object, 6), {}, 0

    WaitFor('the abilities of all creeps to be read', 60, function()
        for _, camp in ipairs(GetIncome().GetCamps()) do
            for _, creeps in ipairs(GetFillings(camp)) do
                for _, creep in ipairs(creeps) do
                    if not creep.talents.isComplete then
                        return false
                    end
                end
            end
        end

        return true
    end)

    local names = {
        'maximumHealth', 'healthRegen', 'boundsRadius', 'speed', 'damage', 'baseDamage', 'damageMultiplier', 'attackRange', 'attackSpeed', 'cooldown', 'duration', 'actionTime', 'projectileSpeed', 'noticingRange', 'armour',
        'resistance', 'magicResistance', 'vulnerability', 'gold'
    }

    for _ = 1, 3 do
        EmptyCamps()
        FillCamps()

        for _, place in ipairs(found) do
            local camp = place.camp

            PutAt(object, place.place)
            WaitForLooks()

            local filling, isTaken = GetFillings(camp)[FindGroup(camp, GetKinds(camp.creeps))], {}

            for _, creep in ipairs(camp.creeps) do
                for index, told in ipairs(filling) do
                    if told.kind == creep.kind and not isTaken[index] then
                        isTaken[index] = true

                        -- What An Aura Gives Only To Some, The Team Takes For A Gift To All
                        local isStronger = false

                        for _, other in ipairs(filling) do
                            for _, aura in ipairs(other.talents.auras) do
                                Expect('whether a ' .. creep.kind .. ' is told to have ' .. aura.state, told.states[aura.state], true)
                                isStronger = isStronger or not creep.states[aura.state]
                            end
                        end

                        for _, name in ipairs(names) do
                            if not isStronger or name ~= 'damage' then
                                ExpectNear('the ' .. name .. ' of a ' .. creep.kind, told[name] or 0, creep[name] or 0, 0.001 * math.max(1, creep[name] or 0))
                            end
                        end

                        for count, experience in ipairs(creep.experience) do
                            ExpectNear('the experience of a ' .. creep.kind .. ' for ' .. count, told.experience[count], experience, 0.001)
                        end

                        kindCount = kindCount + (seenKinds[creep.kind] and 0 or 1)
                        seenKinds[creep.kind] = true

                        break
                    end
                end
            end
        end
    end

    Expect('whether there were enough kinds to show something', kindCount >= 12, true)
end

function checks.Nearest_Lane_Of_Each_Camp_Is_Known()
    WaitFor('the match to begin', 180, function() return HoN.GetMatchTime() > 0 end)

    for index, camp in ipairs(GetIncome().GetCamps()) do
        local nearestLane, nearestDistance = nil, math.huge

        for _, lane in ipairs(object.map.GetLanes()) do
            for distance = 0, 20000, 50 do
                local beside = Vector3.Distance2D(object.map.GetLanePosition(lane, distance), camp.position)

                if beside < nearestDistance then
                    nearestLane, nearestDistance = lane, beside
                end
            end
        end

        Expect('the nearest lane of camp ' .. index, camp.nearestLane, nearestLane)
        ExpectNear('how far camp ' .. index .. ' is from it', camp.laneDistance, nearestDistance, 30)
    end
end

function checks.Camp_Is_Full_Again_After_The_Minute()
    ClearMap()

    local hero, heroID = ResetHeroes { position = arena }

    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local camp, income = found.camp, GetIncome()

    -- Returns The Gold That A Strong Hero Gets In This Camp On Average, If Its Last Group Had These Kinds, Or If Nobody Knows Any
    local function GetAverageGold(kinds)
        local count, lastPlace, total = #camp.groups, kinds ~= nil and FindGroup(camp, kinds) or nil, 0

        for place, group in ipairs(camp.groups) do
            local isLikelier = lastPlace ~= nil and place == (lastPlace < count and lastPlace + 1 or lastPlace - 1)

            for _, kind in ipairs(group) do
                total = total + (place ~= lastPlace and object.attack.GetKindBounty(kind, 1) * (isLikelier and 2 or 1) / count or 0)
            end
        end

        return total
    end

    -- As If Nobody Had Seen This Camp Before
    camp.shares = nil

    -- Strong Enough For Whatever Can Come
    Testing.LevelMax(heroID)
    Testing.Refresh(heroID)
    FillCamps()
    PutAt(object, found.place)
    WaitForLooks()

    local firstKinds, firstClearing = GetKinds(camp.creeps), income.GetClearing(hero, camp)

    Expect('whether the camp that is seen is guessed', firstClearing.isGuessed, false)

    -- A Hero That Stands In The Camp Keeps It Empty
    EmptyCamps()
    PutAt(object, camp.position)
    WaitForLooks()
    Expect('whether the camp is empty', camp.isEmpty, true)
    Expect('whether there is something to clear in it', income.GetClearing(hero, camp), nil)
    ReplaceSetting('g_spawnNeutrals', 'true')

    local function WaitForFill()
        local spawnTime = camp.nextSpawnTime

        WaitFor('the camps to be filled', 70, function() return camp.nextSpawnTime ~= spawnTime end)
        WaitForLooks()
    end

    -- Returns What The Clearing Of A Camp Is Worth That Nobody Sees, Once All Fights Have Been Played Through
    local function GetGuess()
        WaitFor('the fights with all groups to be played through', 30, function()
            for _, creeps in ipairs(income.camps.GetFillings(camp)) do
                local fight = creeps.fights[hero:GetUniqueID()]

                if #creeps > 0 and (fight == nil or not fight.isPlayed) then
                    return false
                end
            end

            return true
        end)

        return income.GetClearing(hero, camp)
    end

    WaitForFill()
    Expect('whether a camp in which a hero stands is empty', camp.isEmpty, true)
    Expect('whether the team guesses what it sees', camp.isGuessed, false)

    PutAt(object, arena)
    WaitForLooks()
    Expect('whether the camp is still empty before the minute', camp.isEmpty, true)
    WaitForFill()
    Expect('whether the camp is empty after the minute', camp.isEmpty, false)
    Expect('whether the team guesses', camp.isGuessed, true)
    Expect('how many groups there are', camp.stacks, 1)

    local guess = GetGuess()

    Expect('whether the clearing is marked as a guess', guess.isGuessed, true)
    ExpectNear('the gold if the team has seen the last group', guess.gold, GetAverageGold(firstKinds), 0.1)

    -- Once The Team Looks, It Knows
    PutAt(object, found.place)
    WaitForLooks()
    Expect('whether the team guesses once it looks', camp.isGuessed, false)
    Expect('which creeps the team knows', GetKinds(camp.creeps), GetKinds(FindCreeps(camp.position, camp.radius)))
    Expect('whether the same creeps came again', GetKinds(camp.creeps) == firstKinds, false)

    -- What The Team Has Seen Now Is What Will Not Come Next
    local secondKinds = GetKinds(camp.creeps)

    EmptyCamps()
    WaitForLooks()
    PutAt(object, arena)
    WaitForFill()
    Expect('whether the team guesses after another minute', camp.isGuessed, true)
    ExpectNear('the gold if the team has seen another group since', GetGuess().gold, GetAverageGold(secondKinds), 0.1)

    -- Until Somebody Has Seen A Group, Each Is As Likely As Any Other
    camp.shares = nil
    ExpectNear('the gold if nobody has ever seen the camp', GetGuess().gold, GetAverageGold(), 0.1)
end

function checks.Camp_Is_Full_Again_Although_Corpses_Lie_In_It()
    ClearMap()
    ResetHeroes { position = arena }
    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local camp = found.camp

    FillCamps()
    PutAt(object, found.place)
    WaitForLooks()

    local spawnTime, creepIDs = camp.nextSpawnTime, {}

    for _, creep in ipairs(camp.creeps) do
        table.insert(creepIDs, FindCreepID(creep))
    end

    -- Somebody Clears The Camp So Shortly Before The Minute Is Full That The Dead Still Lie There Then
    if spawnTime - HoN.GetMatchTime() < 12000 then
        WaitFor('the next minute', 20, function() return camp.nextSpawnTime ~= spawnTime end)
        spawnTime = camp.nextSpawnTime
    end

    WaitFor('the end of the minute', 70, function() return spawnTime - HoN.GetMatchTime() <= 7000 end)

    for _, creepID in ipairs(creepIDs) do
        Testing.Kill(creepID)
    end

    WaitForLooks()
    Expect('whether the team sees that the camp is empty', camp.isEmpty, true)
    PutAt(object, arena)
    ReplaceSetting('g_spawnNeutrals', 'true')
    WaitFor('the camps to be filled', 20, function() return camp.nextSpawnTime ~= spawnTime end)

    local corpseCount = 0

    for _, creepID in ipairs(creepIDs) do
        corpseCount = corpseCount + (Testing.GameEntityExists(creepID) and 1 or 0)
    end

    Expect('how many corpses lie in the camp', corpseCount, #creepIDs)
    WaitForLooks()
    Expect('whether the team takes the camp for full', camp.isGuessed, true)
    PutAt(object, found.place)
    WaitForLooks()
    Expect('whether there are creeps in the camp', #FindCreeps(camp.position, camp.radius) > 0, true)
    Expect('whether the team was right', camp.isEmpty, false)
end

function checks.Hero_That_Waits_For_A_Camp_To_Be_Filled_Walks_In_Afterwards()
    ClearMap()

    local hero, heroID = ResetHeroes { position = arena }

    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local camp, income = found.camp, GetIncome()

    Testing.LevelMax(heroID)
    Testing.Refresh(heroID)
    FillCamps()
    PutAt(object, found.place)
    WaitForLooks()

    local kinds, gold = GetKinds(camp.creeps), income.GetClearing(hero, camp).gold

    EmptyCamps()
    WaitForLooks()

    -- So That The Camp Can Hold Nothing Else Next Time
    for _, name in ipairs { 'groups', 'counts' } do
        Replace(camp, name, { camp[name][FindGroup(camp, kinds)] })
    end

    Replace(camp, 'fillings', nil)
    Replace(camp, 'shares', nil)

    if camp.nextSpawnTime - HoN.GetMatchTime() < 20000 then
        local spawnTime = camp.nextSpawnTime

        WaitFor('the next minute', 30, function() return camp.nextSpawnTime ~= spawnTime end)
        WaitForLooks()
    end

    local walkingTime = camp.radius / hero:GetMoveSpeed() * 1000

    -- When The Last Creep Of The Group Dies After The Beginning Of The Fight
    local lastTime

    -- Returns What The Hero Gets If The Last Creep Can Die So Long After A Time
    local function GetGold(startTime, extraTime)
        return income.GetEarnings(hero, camp, (startTime + lastTime + extraTime) / 1000, 0).gold
    end

    WaitFor('the fight to be played through', 30, function()
        local fight = income.camps.GetFillings(camp)[1].fights[hero:GetUniqueID()]

        lastTime = fight ~= nil and fight.isPlayed and math.max(unpack(fight.ending.deathTimes)) or nil

        return lastTime
    end)

    local fillTime = camp.nextSpawnTime - HoN.GetMatchTime()

    Expect('whether the hero gets less if there is no time to walk in first', GetGold(fillTime, 0.5 * walkingTime) < gold - 0.1, true)
    ExpectNear('what the hero gets once it has walked in', GetGold(fillTime, walkingTime + 200), gold, 0.1)

    -- Somebody Who Comes Later Finds The Camp Full
    PutAt(object, arena)
    coroutine.yield()

    local wayDuration = HoN.GetPathLength(hero:GetPosition(), camp.position) / hero:GetMoveSpeed() * 1000

    WaitFor('the minute to end before the hero can be there', 60, function() return camp.nextSpawnTime - HoN.GetMatchTime() < wayDuration - 2 * walkingTime end)
    ExpectNear('what the hero gets that comes after the minute', GetGold(wayDuration, 200), gold, 0.1)
end

function checks.Camp_Holds_Two_Groups_After_Its_Creeps_Were_Away_When_The_Minute_Was_Full()
    ClearMap()
    ResetHeroes { position = arena }
    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local camp = found.camp

    FillCamps()
    PutAt(object, found.place)
    WaitForLooks()

    local firstCount, spawnTime = #camp.creeps, camp.nextSpawnTime
    local outside = camp.position + (found.place - camp.position) * (1.5 * camp.radius / lookingDistance)
    local creepIDs, positions = {}, {}

    for _, creepID in ipairs(GetCreepIDs()) do
        local position = Testing.GetEntityInfo(creepID).position

        if Vector3.Distance2D(Vector3.Create(position.x, position.y), camp.position) <= camp.radius then
            table.insert(creepIDs, creepID)
            positions[creepID] = position
        end
    end

    -- Nobody Whom The Creeps Could Follow Is Near
    PutAt(object, arena)
    ReplaceSetting('g_spawnNeutrals', 'true')

    WaitFor('the camps to be filled', 70, function()
        for _, creepID in ipairs(creepIDs) do
            Testing.SetPosition(creepID, outside.x, outside.y)
        end

        return camp.nextSpawnTime ~= spawnTime
    end)

    PutAt(object, found.place)
    WaitForLooks()
    Expect('how many groups there are', camp.stacks, 2)
    Expect('whether the team knows more creeps than before', #camp.creeps > firstCount, true)
    Expect('whether the team guesses', camp.isGuessed, false)

    -- Somebody Who Has Never Been There Before Sees That There Are Too Many For One Group Once The First Ones Are Back
    local creepCount = #camp.creeps

    for creepID, position in pairs(positions) do
        Testing.SetPosition(creepID, position.x, position.y)
    end

    camp.creeps = {}
    WaitForLooks()
    Expect('how many creeps the team sees at first sight', #camp.creeps, creepCount)
    Expect('how many groups there are at first sight', camp.stacks, 2)
end

-- Returns All That A Camp Can Hold As Far As The Team Knows
local function GetGuesses(camp)
    local titles = {}

    for _, creeps in ipairs((GetIncome().camps.GetContents(camp))) do
        table.insert(titles, GetKinds(creeps))
    end

    return table.concat(titles, ', ')
end

-- Has The Team See All Creeps Of A Camp But One, As If That Stood Behind A Tree, And Returns What Shows It Again
local function HideCreep(camp)
    local GetUnitsInRadius, CanSeePosition = HoN.GetUnitsInRadius, HoN.CanSeePosition
    local hidden

    Replace(HoN, 'GetUnitsInRadius', function(...)
        local others = {}

        for uniqueID, unit in pairs(GetUnitsInRadius(...)) do
            local isCreep = unit:GetTeam() == HoN.GetNeutralTeam() and Vector3.Distance2D(unit:GetPosition(), camp.position) <= camp.radius

            hidden = hidden or isCreep and unit or nil

            if unit ~= hidden then
                others[uniqueID] = unit
            end
        end

        return others
    end)
    Replace(HoN, 'CanSeePosition', function() return false end)

    return function() HoN.GetUnitsInRadius, HoN.CanSeePosition = GetUnitsInRadius, CanSeePosition end
end

-- Waits Until No Camp Will Be Filled For So Many Seconds, Since A Check Can Take That Long In Which Nothing May Come Between
local function WaitForFilling(camp, seconds)
    local spawnTime = camp.nextSpawnTime

    if spawnTime - HoN.GetMatchTime() < seconds * 1000 then
        WaitFor('the next minute', seconds + 5, function() return camp.nextSpawnTime ~= spawnTime end)
    end
end

function checks.Camp_Seen_In_Part_Holds_One_Group()
    ClearMap()
    ResetHeroes { position = arena }
    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local camp, GetContents = found.camp, GetIncome().camps.GetContents

    FillCamps()

    camp.shares = nil

    local kinds, ShowCreep = GetTrueKinds(camp), HideCreep(camp)

    PutAt(object, found.place)
    WaitForLooks()

    local seenCount = #camp.creeps

    Expect('whether the team sees only some of the creeps', seenCount > 0, true)
    Expect('whether the team guesses the others', camp.isGuessed, true)
    Expect('how many groups there are of which the team sees a part', camp.stacks, 1)

    local contents, shares = GetContents(camp)
    local isPossible, total = false, 0

    for index, creeps in ipairs(contents) do
        Expect('whether ' .. GetKinds(creeps) .. ' is a group of the camp', FindGroup(camp, GetKinds(creeps)) ~= nil, true)
        isPossible, total = isPossible or GetKinds(creeps) == kinds, total + shares[index]
    end

    Expect('whether the team takes ' .. kinds .. ' for possible', isPossible, true)
    ExpectNear('how likely all that is possible is together', total, 1, 0.001)

    -- The Minute Fills Nothing, Since They Stand There
    local spawnTime = camp.nextSpawnTime

    WaitFor('the next minute', 70, function() return camp.nextSpawnTime ~= spawnTime end)
    WaitForLooks()
    ShowCreep()
    WaitForLooks()
    Expect('which creeps the team knows once it sees all', GetKinds(camp.creeps), kinds)
    Expect('how many groups there are once the team sees all', camp.stacks, 1)
    Expect('whether the team still guesses', camp.isGuessed, false)
    Expect('which group the team takes for the last one', camp.shares[FindGroup(camp, kinds)], 1)
end

function checks.Creep_That_Nobody_Has_Seen_Keeps_Its_Camp_From_Being_Filled_Once()
    ClearMap()
    ResetHeroes { position = arena }
    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local camp = found.camp

    WaitForFilling(camp, 20)
    FillCamps()
    camp.shares = nil

    local formerPlace = FindGroup(camp, GetTrueKinds(camp))

    HideCreep(camp)
    PutAt(object, found.place)
    WaitForLooks()

    for _, creep in ipairs(camp.creeps) do
        Testing.Kill(FindCreepID(creep))
    end

    WaitForLooks()
    Expect('how many creeps the team knows', #camp.creeps, 0)
    Expect('whether the team guesses that there is another one', camp.isGuessed, true)

    local guesses, spawnTime = GetGuesses(camp), camp.nextSpawnTime

    ReplaceSetting('g_spawnNeutrals', 'true')
    WaitFor('the next minute', 70, function() return camp.nextSpawnTime ~= spawnTime end)
    WaitForLooks()
    Expect('what the camp can hold after the minute', GetGuesses(camp), guesses)
    Expect('how many groups there are', camp.stacks, 1)

    -- The Dead Lie There For A While
    WaitFor('one creep to be left', 30, function() return not GetTrueKinds(camp):find(' ') end)
    Expect('whether that is what stands there', GetTrueKinds(camp), guesses)

    -- Nobody Has Seen Anybody There For Longer Than A Minute, So Somebody Else Can Have Killed The Last One Before The Camp Was Filled Again
    spawnTime = camp.nextSpawnTime
    WaitFor('the minute after', 70, function() return camp.nextSpawnTime ~= spawnTime end)
    WaitForLooks()

    local contents, shares = GetIncome().camps.GetContents(camp)

    Expect('how many groups the camp can hold after two minutes', #contents, #camp.groups)
    Expect('how likely the group that came last has come again', shares[formerPlace], 0)
    Expect('how many groups there are after two minutes', camp.stacks, 1)
end

-- Has The Team See All But One Creep Of A Camp, And All But One Place, And Returns What Shows That Creep Again
local function LookAtPart(found)
    local camp, CanSeePosition = found.camp, HoN.CanSeePosition
    local hiddenSpot, count = camp.spots[#camp.spots], #camp.groups[FindGroup(camp, GetTrueKinds(camp))]
    local ShowCreep = HideCreep(camp)

    HoN.CanSeePosition = function(position) return position ~= hiddenSpot and CanSeePosition(position) end
    PutAt(object, found.place)
    WaitForLooks()
    Expect('how many creeps the team knows if it sees all but one', #camp.creeps, count - 1)

    return ShowCreep
end

-- Has Somebody Else Clear All Camps While Nobody Of The Team Looks, After Which They Are Filled With Other Groups, As If That Were The Minute For This One
local function FillUnseen(camp)
    PutAt(object, arena)
    WaitForSight()
    EmptyCamps()
    FillCamps()
    camp.fillTime = HoN.GetMatchTime()
end

function checks.Creeps_Of_A_Later_Group_Are_Not_Added_To_What_Was_Left()
    ClearMap()
    ResetHeroes { position = arena }
    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local camp = found.camp

    FillCamps()
    camp.shares = nil

    -- The First Time, The Team Has Killed Nobody, And The Second Time, It Has Killed All That It Saw
    for _, isKilling in ipairs { false, true } do
        local ShowCreep = LookAtPart(found)

        Expect('what the camp can hold of which the team sees a part', GetGuesses(camp), GetTrueKinds(camp))

        for _, creep in ipairs(isKilling and camp.creeps or {}) do
            Testing.Kill(FindCreepID(creep))
        end

        WaitForLooks()
        ShowCreep()
        FillUnseen(camp)
    end

    LookAtPart(found)
    Expect('what the camp can hold of which the team has seen parts of two groups before', GetGuesses(camp), GetTrueKinds(camp))
end

function checks.Stack_That_Comes_Into_Sight_One_By_One_Is_Not_Taken_For_A_Larger_One()
    ClearMap()
    ResetHeroes { position = arena }
    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local camp = found.camp
    local outside = camp.position + (found.place - camp.position) * (1.5 * camp.radius / lookingDistance)
    local positions = {}

    WaitForFilling(camp, 30)
    FillCamps()

    -- The First Group Is Away While The Second One Comes
    for _, creepID in ipairs(GetCreepIDs()) do
        if IsInCamp(creepID, camp) then
            positions[creepID] = Testing.GetEntityInfo(creepID).position
            Testing.SetPosition(creepID, outside.x, outside.y)
        end
    end

    coroutine.yield()
    FillCamps()

    for creepID, position in pairs(positions) do
        Testing.SetPosition(creepID, position.x, position.y)
    end

    local kinds, shown, units = GetTrueKinds(camp), {}, {}
    local GetUnitsInRadius, CanSeePosition = HoN.GetUnitsInRadius, HoN.CanSeePosition
    local hiddenSpot = camp.spots[#camp.spots]

    -- The Team Sees Only The Creeps That Have Been Shown, And Never All Of The Camp
    Replace(HoN, 'GetUnitsInRadius', function(...)
        local others = {}

        for uniqueID, unit in pairs(GetUnitsInRadius(...)) do
            others[uniqueID] = (unit:GetTeam() ~= HoN.GetNeutralTeam() or shown[uniqueID]) and unit or nil
        end

        return others
    end)
    Replace(HoN, 'CanSeePosition', function(position) return position ~= hiddenSpot and CanSeePosition(position) end)
    PutAt(object, found.place)
    WaitForLooks()

    for _, unit in pairs(GetUnitsInRadius(camp.position, camp.radius, 0x01 + 0x20)) do
        if unit:GetTeam() == HoN.GetNeutralTeam() then
            table.insert(units, unit)
        end
    end

    table.sort(units, function(first, second) return first:GetTypeName() < second:GetTypeName() end)

    -- From Both Ends Of The List, So That Creeps Of Both Groups Take Turns
    for count = 1, #units do
        shown[table.remove(units, count % 2 == 1 and 1 or #units):GetUniqueID()] = true
        WaitForLooks()
        Expect('how many creeps the team knows', #camp.creeps, count)
        Expect('whether the team takes ' .. GetKinds(camp.creeps) .. ' for more than two groups', camp.stacks > 2, false)
    end

    Expect('how many groups there are once the team knows all creeps', camp.stacks, 2)
    Expect('what the camp can hold then', GetGuesses(camp), kinds)
end

function checks.Group_That_The_Team_Has_Seen_Last_Has_Not_Come_Again()
    ClearMap()
    ResetHeroes { position = arena }
    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local camp = found.camp

    FillCamps()

    local formerKinds = GetTrueKinds(camp)

    PutAt(object, found.place)
    WaitForLooks()
    Expect('which creeps the team knows', GetKinds(camp.creeps), formerKinds)
    FillUnseen(camp)

    local kinds, formerPlace = GetTrueKinds(camp), FindGroup(camp, formerKinds)
    local place = FindGroup(camp, kinds)

    -- As If The First Group Had The Creeps Of The Second One As Well, So That What The Team Sees Now Can Be A Part Of Each
    for _, name in ipairs { 'groups', 'counts' } do
        local list = { unpack(camp[name]) }

        list[formerPlace] = {}

        for key, value in pairs(camp[name][place]) do
            list[formerPlace][key] = value
        end

        Replace(camp, name, list)
    end

    table.insert(camp.groups[formerPlace], 'Neutral_Dragon')
    camp.counts[formerPlace].Neutral_Dragon = 1
    Replace(camp, 'fillings', nil)
    LookAtPart(found)

    local contents, shares = GetIncome().camps.GetContents(camp)

    Expect('how many groups the team sees a part of', #contents, 2)

    for index, creeps in ipairs(contents) do
        Expect('how likely ' .. GetKinds(creeps) .. ' stands there', shares[index], GetKinds(creeps) == kinds and 1 or 0)
    end
end

function checks.Camp_Is_Empty_Once_A_Whole_Group_Has_Died()
    ClearMap()

    local hero, heroID = ResetHeroes { position = arena }

    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local camp, CanSeePosition = found.camp, HoN.CanSeePosition
    local hiddenSpot = camp.spots[#camp.spots]

    Testing.LevelMax(heroID)
    Testing.Refresh(heroID)
    WaitForFilling(camp, 20)
    FillCamps()

    -- As If A Tree Stood Before A Place In The Camp Where Nobody Is
    Replace(HoN, 'CanSeePosition', function(position) return position ~= hiddenSpot and CanSeePosition(position) end)
    PutAt(object, found.place)
    WaitForLooks()
    Expect('which creeps the team knows', GetKinds(camp.creeps), GetTrueKinds(camp))
    Expect('how many groups there are', camp.stacks, 1)
    Expect('whether the team guesses that there is anybody else', camp.isGuessed, false)

    for _, creep in ipairs(camp.creeps) do
        Testing.Kill(FindCreepID(creep))
    end

    WaitForLooks()
    Expect('how many groups there are once they are dead', camp.stacks, 0)
    Expect('whether the camp is empty', camp.isEmpty, true)
    WaitFor('the fights with the next groups to be known', 30, function() return not select(2, GetIncome().GetEarnings(hero, camp, 120, 0)) end)
    Expect('whether the hero gets something from the next group', GetIncome().GetEarnings(hero, camp, 120, 0).gold > 0, true)
end

function checks.Creep_That_Nobody_Has_Seen_For_A_Moment_Is_No_New_Group()
    ClearMap()

    local hero, heroID = ResetHeroes { position = arena }

    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local camp, income, CanSeePosition = found.camp, GetIncome(), HoN.CanSeePosition
    local hiddenSpot = camp.spots[#camp.spots]

    Testing.LevelMax(heroID)
    Testing.Refresh(heroID)

    -- As If A Tree Stood Before A Place In The Camp Where Nobody Is, So That Others Could Be There
    local function HideSpot()
        HoN.CanSeePosition = function(position) return position ~= hiddenSpot and CanSeePosition(position) end
    end

    -- Has A Creep Vanish From A Place That The Team Sees, As Behind Trees, And Come Back
    local function LoseCreep(isGuessed)
        local kinds, guesses, count, creep = GetKinds(camp.creeps), GetGuesses(camp), #camp.creeps, camp.creeps[1]
        local creepID, homeX, homeY = FindCreepID(creep), creep.homeX, creep.homeY

        Testing.SetPosition(creepID, arena.x, arena.y)
        WaitFor('the creep to be out of sight', 5, function() return creep.unit:GetHealth() == nil end)
        WaitForLooks()
        Expect('how many creeps the team knows while one is gone', #camp.creeps, count - 1)
        Testing.SetPosition(creepID, homeX, homeY)
        WaitForLooks()
        Expect('which creeps the team knows once it is back', GetKinds(camp.creeps), kinds)
        Expect('how many groups there are', camp.stacks, 1)
        Expect('whether the team guesses', camp.isGuessed, isGuessed)
        WaitFor('the fight to be played through', 10, function() return not select(2, income.GetClearing(hero, camp)) end)

        local told = income.GetClearing(hero, camp)

        Expect('how many fights the hero can have to win', told ~= nil and #told.endings, 1)
        Expect('against whom', GetKinds(told.endings[1].creeps), guesses)
    end

    Replace(HoN, 'CanSeePosition', CanSeePosition)

    -- A Group That The Team Has Seen All Of Before
    FillCamps()
    PutAt(object, found.place)
    WaitForLooks()
    HideSpot()
    LoseCreep(false)
    HoN.CanSeePosition = CanSeePosition
    WaitForLooks()
    Expect('how many groups there are once the team sees all', camp.stacks, 1)
    Expect('which group the team takes for the last one', camp.shares[FindGroup(camp, GetKinds(camp.creeps))], 1)

    -- And One Of Which It Has Not Seen All
    EmptyCamps()
    WaitForLooks()
    PutAt(object, arena)
    WaitForSight()
    FillCamps()
    HideCreep(camp)
    HideSpot()
    PutAt(object, found.place)
    WaitForLooks()
    LoseCreep(true)
end

function checks.Creeps_From_Before_Stay_Beside_Whoever_Is_Guessed()
    local function MakeCamp(former, arrivals)
        local creeps, new = {}, {}

        for _, kind in ipairs(former) do
            table.insert(creeps, { kind = kind, states = {}, talents = { auras = {} } })
        end

        for _, kind in ipairs(arrivals) do
            table.insert(creeps, { kind = kind, states = {}, talents = { auras = {} } })
            table.insert(new, kind)
        end

        return {
            isGuessed = true,
            position = arena,
            version = 0,
            creeps = creeps,
            arrivals = new,
            groups = { { 'Neutral_Wolf', 'Neutral_Wolf', 'Neutral_WolfCommander' }, { 'Neutral_Ogre', 'Neutral_Ogre' }, {} },
            counts = { { Neutral_Wolf = 2, Neutral_WolfCommander = 1 }, { Neutral_Ogre = 2 }, {} }
        }
    end

    local function GetAll(former, arrivals)
        local titles = {}

        for _, creeps in ipairs((GetIncome().camps.GetContents(MakeCamp(former, arrivals)))) do
            table.insert(titles, (GetKinds(creeps):gsub('Neutral_', '')))
        end

        return table.concat(titles, ', ')
    end

    Expect('what a camp can hold that nobody has seen', GetAll({}, {}), 'Wolf Wolf WolfCommander, Ogre Ogre, ')
    Expect('what a camp can hold of which the team sees a wolf', GetAll({}, { 'Neutral_Wolf' }), 'Wolf Wolf WolfCommander')
    Expect('what a camp can hold of which the team sees two ogres', GetAll({}, { 'Neutral_Ogre', 'Neutral_Ogre' }), 'Ogre Ogre')
    Expect('what a camp can hold of which the team sees more than one group', GetAll({}, { 'Neutral_Ogre', 'Neutral_Wolf' }), 'Ogre Wolf')
    Expect('what a camp can hold beside an old ogre', GetAll({ 'Neutral_Ogre' }, {}), 'Ogre Wolf Wolf WolfCommander, Ogre Ogre Ogre, Ogre')
    Expect('what a camp can hold beside an old ogre and a new wolf', GetAll({ 'Neutral_Ogre' }, { 'Neutral_Wolf' }), 'Ogre Wolf Wolf WolfCommander')
end

function checks.Camp_That_Is_Too_Strong_Has_No_Clearing()
    ClearMap()

    local hero, heroID = ResetHeroes { position = arena }

    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local camp, income = found.camp, GetIncome()

    FillCamps()
    DoubleCreeps()
    PutAt(object, found.place)
    WaitForLooks()
    Expect('whether a hero of the first level clears the camp', income.GetClearing(hero, camp), nil)

    EmptyCamps()
    FillCamps()
    Testing.LevelMax(heroID)
    Testing.Refresh(heroID)
    WaitForLooks()

    local clearing = income.GetClearing(hero, camp)
    local neededHealth = hero:GetMaxHealth() - clearing.endings[1].lowestHealth

    Expect('whether a hero of the highest level gets experience', clearing.experience, 0)
    Expect('what it costs in mana', clearing.manaCost, 0)

    -- What Counts Is The Health That The Hero Has Now
    Testing.DamageEntity(heroID, 0.98 * hero:GetMaxHealth())
    coroutine.yield()
    Expect('whether the hero is hurt', hero:GetHealth() < 0.9 * neededHealth, true)
    Expect('whether a hurt hero clears the camp', income.GetClearing(hero, camp), nil)
    Expect('what a hurt hero gets there', income.GetEarnings(hero, camp, 60).gold, 0)
end

function checks.Group_That_Came_Last_Does_Not_Count_Among_Those_That_Can_Be_There()
    ClearMap()

    local hero, heroID = ResetHeroes { position = arena }

    EmptyCamps()
    WaitForLooks()

    local clearing, income = HoN.GetTeamBotBrain().clearing, GetIncome()
    local list, DescribeHero = income.GetCamps(), clearing.DescribeHero
    local strike = { source = 'Strike', amount = 10, share = 0, chance = 1, isPure = true }

    -- As If An Ability Added This To Each Hit, Which Shows In None Of The Hero's Values
    Replace(clearing, 'DescribeHero', function(who)
        local description = DescribeHero(who)

        description.strikes = { strike }

        return description
    end)

    Testing.ResetExperience(heroID)
    Testing.GiveExperience(heroID, HoN.GetExperienceForLevel(16))
    Testing.Refresh(heroID)

    -- The Hero Wins Only Against The First Group Of Each Camp; The Others Are Of Another Size In Each, So That No Fight Counts For Two Camps
    for index, camp in ipairs(list) do
        local groups, counts = { { 'Neutral_Goat' } }, { { Neutral_Goat = 1 } }

        for place, kind in ipairs { 'Neutral_Dragon', 'Neutral_DragonMaster' } do
            groups[place + 1], counts[place + 1] = {}, { [kind] = 20 + index }

            for _ = 1, 20 + index do
                table.insert(groups[place + 1], kind)
            end
        end

        Replace(camp, 'groups', groups)
        Replace(camp, 'counts', counts)
        Replace(camp, 'fillings', nil)
        Replace(camp, 'version', camp.version + 1)

        -- The Team Has Seen The First Group, And Nobody Has Seen What Came After It
        Replace(camp, 'creeps', {})
        Replace(camp, 'arrivals', {})
        Replace(camp, 'shares', income.camps.GetNextShares(camp, { 1, 0, 0 }))
        Replace(camp, 'isGuessed', true)
        Replace(camp, 'isEmpty', false)
        Replace(camp, 'stacks', 1)
    end

    -- Expects That No Camp Is Worth Anything To The Hero, And Returns For How Many "GetClearing" Does Not Know It Yet, And For How Many "GetEarnings" Does Not
    local function CountUnknown()
        local unknownCount, unknownEarningsCount = 0, 0

        for index, camp in ipairs(list) do
            local told, isUnknown = income.GetClearing(hero, camp)
            local earnings, areEarningsUnknown = income.GetEarnings(hero, camp, 240, 0)

            Expect('what it costs to clear camp ' .. index, told, nil)
            Expect('the gold in camp ' .. index, earnings.gold, 0)
            Expect('the experience in camp ' .. index, earnings.experience, 0)
            unknownCount = unknownCount + (isUnknown and 1 or 0)
            unknownEarningsCount = unknownEarningsCount + (areEarningsUnknown and 1 or 0)
        end

        return unknownCount, unknownEarningsCount
    end

    -- Has The Hero Hit That Much Harder; What It Won Before, It Wins Then Too, So That Only The Fights That It Lost Are Not Known For A While
    local function Strengthen(amount, isClearingUnknown)
        strike = { source = 'Strike', amount = amount, share = 0, chance = 1, isPure = true }
        WaitFor('the fights to be unknown', 5, function()
            local unknownCount, unknownEarningsCount = CountUnknown()

            return (unknownCount > 0) == isClearingUnknown and unknownEarningsCount > 0
        end)
        WaitFor('the fights to be known again', 60, function()
            local unknownCount, unknownEarningsCount = CountUnknown()

            return unknownCount == 0 and unknownEarningsCount == 0
        end)
    end

    WaitFor('all fights to be known', 60, function() return CountUnknown() == 0 end)
    Strengthen(20, true)

    -- If The First Group Is Gone, One Of The Others Comes Next, And Keeps The First One From Coming After It
    for _, camp in ipairs(list) do
        camp.isGuessed, camp.isEmpty, camp.stacks, camp.shares, camp.version = false, true, 0, { 1, 0, 0 }, camp.version + 1
    end

    Strengthen(30, false)
end

function checks.Group_That_Is_Too_Strong_Keeps_All_Others_From_Coming()
    ClearMap()

    local hero = ResetHeroes { position = arena }

    EmptyCamps()
    WaitForLooks()

    local clearing, income = HoN.GetTeamBotBrain().clearing, GetIncome()
    local goat = clearing.DescribeGroup({ 'Neutral_Goat' }, 0, 0, 1)[1]
    local duration, healthCost

    -- The Hero Wins Every Fight Without A Dragon, And All Of Them Go Alike
    Replace(clearing, 'Play', function(fighter, creeps, options)
        local ending = { duration = duration, healthCost = healthCost, lowestHealth = fighter.health - healthCost, order = {}, deathTimes = {} }

        for index, creep in ipairs(creeps) do
            if creep.kind == 'Neutral_Dragon' then
                return nil
            end

            ending.order[index], ending.deathTimes[index] = index, duration
        end

        return ending
    end)

    -- Returns A Camp With Groups Of One Creep Each Of Which The Hero Can Win So Many
    local function MakeCamp(wonCount, count)
        local groups, counts, shares = {}, {}, {}

        for place = 1, count do
            local kind = place <= wonCount and 'Neutral_Goat' or 'Neutral_Dragon'

            groups[place], counts[place], shares[place] = { kind }, { [kind] = 1 }, 1 / count
        end

        -- Camps With Another Chase Do Not Share The Fights That Have Been Played Through
        return {
            position = arena, radius = 300, chaseTime = duration, chaseDistance = healthCost, respawnInterval = 60000, nextSpawnTime = HoN.GetMatchTime() + 30000, isGuessed = true, isEmpty = false,
            stacks = 1, version = 0, creeps = {}, arrivals = {}, groups = groups, counts = counts, shares = shares
        }
    end

    local function GetEarnings(camp, seconds)
        WaitFor('the fights to be known', 10, function()
            local isKnown = true

            -- Whoever Asks Has The Fights Played Through
            income.GetClearing(hero, camp)

            for _, creeps in ipairs((income.camps.GetContents(camp))) do
                local fight = creeps.fights[hero:GetUniqueID()]

                -- Nobody Asks For The Fight With A Group That Cannot Be There
                isKnown = isKnown and (fight == nil or fight.isPlayed)
            end

            return isKnown
        end)

        camp.nextSpawnTime = HoN.GetMatchTime() + 30000

        return income.GetEarnings(hero, camp, seconds, 0)
    end

    -- Returns How Many Fights The Hero Has And Wins On Average, If It Stays Through So Many Of Them, And The First Groups Come This Likely
    local function CountFights(camp, shares, wonCount, fightCount)
        local count = 0

        for _ = 1, fightCount do
            local cleared = {}

            for place = 1, #camp.groups do
                cleared[place] = place <= wonCount and shares[place] or 0
                count = count + cleared[place]
            end

            shares = income.camps.GetNextShares(camp, cleared)
        end

        return count
    end

    -- A Short And Easy Fight, One That Takes Longer Than A Minute, And One Of Which The Hero Cannot Have Many In A Row
    for index, fight in ipairs { { 10000, 1 }, { 65000, 1 }, { 10000, 0.3 * hero:GetMaxHealth() } } do
        duration, healthCost = unpack(fight)

        for seconds = 60, 360, 60 do
            local fightCount = math.floor(GetEarnings(MakeCamp(5, 5), seconds).gold / goat.gold + 0.5)

            for _, case in ipairs { { 1, 3 }, { 2, 3 }, { 3, 5 }, { 4, 5 } } do
                local camp = MakeCamp(unpack(case))
                local count, what = CountFights(camp, camp.shares, case[1], fightCount), case[1] .. ' of ' .. case[2] .. ' groups in ' .. seconds .. ' seconds of fight ' .. index
                local earnings = GetEarnings(camp, seconds)

                ExpectNear('how many fights bring gold with ' .. what, earnings.gold / goat.gold, count, 0.001)
                ExpectNear('how many fights bring experience with ' .. what, earnings.experience / goat.experience[1], count, 0.001)
            end
        end
    end

    -- The Team Sees One Of The Two Creeps Of The Only Group That The Hero Can Win, After Which Another One Comes
    duration, healthCost = 10000, 1

    local camp = MakeCamp(1, 3)

    camp.groups[1], camp.counts[1] = { 'Neutral_Goat', 'Neutral_Goat' }, { Neutral_Goat = 2 }
    camp.creeps, camp.arrivals = clearing.DescribeGroup({ 'Neutral_Goat' }, arena.x, arena.y, 1), { 'Neutral_Goat' }
    ExpectNear('how many creeps bring gold after a group that the team has seen in part', GetEarnings(camp, 240).gold / goat.gold, 2, 0.001)

    -- Every Second Time Nobody Comes, Which Keeps Nobody Else From Coming
    camp = MakeCamp(1, 2)
    camp.groups[2], camp.counts[2], camp.shares = {}, {}, { 1, 0 }
    ExpectNear('how many fights bring gold if one of the groups is empty', GetEarnings(camp, 240).gold / goat.gold, 3, 0.001)
end

function checks.Answer_Follows_A_Hero_That_Has_Changed_And_Nobody_Who_Asks_Waits_For_It()
    ClearMap()

    local hero, heroID = ResetHeroes { position = arena }

    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local clearing, income = HoN.GetTeamBotBrain().clearing, GetIncome()
    local DescribeHero, Play = clearing.DescribeHero, clearing.Play
    local strike = { source = 'Strike', amount = 10, share = 0, chance = 1, isPure = true }
    local playCount, renewedCount, won = 0, 0, {}

    -- As If An Ability Added This To Each Hit, Which Shows In None Of The Hero's Values
    Replace(clearing, 'DescribeHero', function(who)
        local description = DescribeHero(who)

        description.strikes = { strike }

        return description
    end)

    Replace(clearing, 'Play', function(fighter, creeps, options)
        local ending = Play(fighter, creeps, options)

        playCount = playCount + 1

        -- Every Fight Is Played Through Again With Creeps That Hit Harder, And The Hero Has To Win Both Times
        if options.harm == nil then
            renewedCount, won[creeps] = renewedCount + (won[creeps] and 1 or 0), false
        else
            won[creeps] = ending ~= nil
        end

        return ending
    end)

    -- Returns How Many Times The Brain Plays Through A Fight Because Somebody Asks For Every Camp, How Many Of These Fights The Hero Had Won Before, And For How Many Camps The Brain Does Not Know The Answer Yet
    local function CountPlays()
        local unknownEarningsCount = 0

        playCount, renewedCount = 0, 0

        for _, camp in ipairs(income.GetCamps()) do
            local _, isUnknown = income.GetEarnings(hero, camp, 120)

            unknownEarningsCount = unknownEarningsCount + (isUnknown and 1 or 0)
        end

        return playCount, renewedCount, unknownEarningsCount
    end

    Testing.LevelMax(heroID)
    Testing.Refresh(heroID)
    FillCamps()
    PutAt(object, found.place)
    WaitForLooks()
    WaitFor('every fight to be played through', 60, function() return CountPlays() == 0 end)

    local former, askedCount = income.GetClearing(hero, found.camp).duration, 0

    strike = { source = 'Strike', amount = 100, share = 0, chance = 1, isPure = true }

    WaitFor('the hero to need less time', 30, function()
        askedCount = askedCount + select(2, CountPlays())

        return income.GetClearing(hero, found.camp).duration < former
    end)

    -- A Fight That The Hero Could Not Win Before Says Nothing About A Stronger One
    Expect('how many fights that the hero had won were played through again for the answers', askedCount, 0)

    -- Who Has Got Weaker Has No Former Answer, But No Frame Plays Through More Than A Few Fights, Each Of Them Twice
    WaitFor('every fight to be played through again', 60, function()
        coroutine.yield()

        return CountPlays() == 0
    end)

    local mostPlays, unknownCount = 0, 0

    local function NotePlays()
        local count, _, unknownEarningsCount = CountPlays()

        mostPlays, unknownCount = math.max(mostPlays, count), unknownCount + unknownEarningsCount
    end

    strike = { source = 'Strike', amount = 10, share = 0, chance = 1, isPure = true }

    WaitFor('the hero to need more time', 5, function()
        NotePlays()

        local present, isUnknown = income.GetClearing(hero, found.camp)

        return isUnknown or present.duration >= former - 1
    end)

    WaitFor('every camp to have an answer', 60, function()
        NotePlays()

        local isOver = true

        for _, camp in ipairs(income.GetCamps()) do
            local _, isUnknown = income.GetClearing(hero, camp)

            unknownCount, isOver = unknownCount + (isUnknown and 1 or 0), isOver and not isUnknown
        end

        return isOver
    end)

    Expect('whether the brain has said that it does not know yet', unknownCount > 0, true)
    Expect('whether a frame played through ' .. mostPlays .. ' times', mostPlays > 0 and mostPlays <= 4, true)
end

function checks.Ways_Are_Measured_A_Few_At_A_Time()
    ClearMap()

    local hero = ResetHeroes { position = arena }
    local income, GetPathLength = GetIncome(), HoN.GetPathLength
    local measuredCount = 0

    -- Returns How Many Ways The Brain Measures Because Somebody Asks For Every Camp
    local function CountWays()
        measuredCount = 0

        for _, camp in ipairs(income.GetCamps()) do
            income.GetEarnings(hero, camp, 120, 0)
        end

        return measuredCount
    end

    Replace(HoN, 'GetPathLength', function(...)
        measuredCount = measuredCount + 1

        return GetPathLength(...)
    end)

    WaitFor('every way to be known', 20, function() return CountWays() == 0 end)
    WaitForLooks()
    PutAt(object, object.map.GetLanePosition(object.map.GetLanes()[1], 0))
    coroutine.yield()

    local mostCount = CountWays()

    Expect('whether somebody has to measure when a hero is somewhere else', mostCount > 0, true)

    WaitFor('every way to be measured again', 20, function()
        coroutine.yield()

        local count = CountWays()

        mostCount = math.max(mostCount, count)

        return count == 0
    end)

    Expect('whether a frame measured no more than a few ways, and not ' .. mostCount, mostCount <= 4, true)
end

function checks.Hero_That_Has_Got_Weaker_Is_Never_Told_What_It_Could_Do_Before()
    ClearMap()

    local hero, heroID = ResetHeroes { position = arena }

    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local clearing, income = HoN.GetTeamBotBrain().clearing, GetIncome()
    local DescribeHero = clearing.DescribeHero
    local isNight = true
    local strikes = { { source = 'First', amount = 10, share = 0, chance = 1, isPure = true }, { source = 'Second', amount = 300, share = 0, chance = 1, isPure = true } }

    Replace(clearing, 'DescribeHero', function(who)
        local description = DescribeHero(who)

        description.strikes = strikes

        return description
    end)
    Replace(HoN, 'IsNight', function() return isNight end)

    Testing.LevelMax(heroID)
    Testing.Refresh(heroID)
    FillCamps()
    PutAt(object, found.place)
    WaitForLooks()
    WaitForLooks()

    -- From Now On, Nothing Is Played Through But What Somebody Asks For
    Replace(income, 'Update', function() end)

    local former = income.GetClearing(hero, found.camp)

    -- The Hero Has Sold One Thing, And What It Has Bought For That Does Not Make Up For It
    strikes = { strikes[1], { source = 'Third', amount = 10, share = 0, chance = 1, isPure = true } }
    WaitForLooks()

    local weaker = income.GetClearing(hero, found.camp)

    Expect('whether the weaker hero needs longer', weaker.duration > former.duration, true)

    isNight = false
    Expect('whether the answer for the night still holds by day', income.GetClearing(hero, found.camp).endings[1] == weaker.endings[1], false)

    -- A Stronger Hero Does Not Have To Wait For Its Answer
    local day = income.GetClearing(hero, found.camp)

    strikes = { { source = 'First', amount = 100, share = 0, chance = 1, isPure = true }, strikes[2] }
    WaitForLooks()
    Expect('whether the answer for a stronger hero is the former one at first', income.GetClearing(hero, found.camp).endings[1] == day.endings[1], true)
end

function checks.Strength_That_Is_Only_Lent_Does_Not_Count_For_A_Fight()
    ClearMap()

    local hero, heroID = ResetHeroes { position = arena }
    local clearing = HoN.GetTeamBotBrain().clearing

    Testing.LevelMax(heroID)
    Testing.ClearStates(heroID)
    Testing.Refresh(heroID)
    WaitForLooks()

    local former = clearing.DescribeHero(hero)
    local names = { 'damage', 'cooldown', 'duration', 'actionTime', 'attackRange', 'speed', 'maximumHealth', 'healthRegen', 'resistance', 'lifeSteal', 'evasionMelee', 'evasionRanged' }

    local function ExpectSame(what)
        local description = clearing.DescribeHero(hero, former)

        for _, name in ipairs(names) do
            ExpectNear('the ' .. name .. ' ' .. what, description[name], former[name], 0.01 * math.max(1, math.abs(former[name])))
        end

        Expect('whether the fights of the hero stay the same ' .. what, (clearing.Compare(description, former)), false)
    end

    -- A Rune, A Potion, The Auras Of Friends, And What Is Mixed Up With The Hero's Own Values
    for _, stateName in ipairs { 'State_PowerupDamage', 'State_PowerupRegen', 'State_Refresh_Tablet', 'State_DaemonicBreastplate_Ally_Small', 'State_ElderParasite', 'State_Energizer_Buff', 'State_PowerupMoveSpeed', 'State_OpheliasPact_PermaBuff3' } do
        -- What Heals Somebody Often Ends Once There Is Nothing Left To Heal
        Testing.Refresh(heroID)
        Testing.DamageEntity(heroID, 0.5 * hero:GetMaxHealth())
        coroutine.yield()
        Testing.ApplyState(heroID, stateName, 20000)
        coroutine.yield()
        coroutine.yield()

        local isThere = false

        for _, state in ipairs(hero:GetStates()) do
            isThere = isThere or state.name == stateName
        end

        Expect('whether the hero has ' .. stateName, isThere, true)
        ExpectSame('with ' .. stateName)
        Testing.ClearStates(heroID)
        coroutine.yield()
        coroutine.yield()
    end

    -- The Well Heals Whoever Is Hurt, And For A While After The Hero Has Left It
    local well = object.health.GetWell().position
    local regen = hero:GetHealthRegen()

    Testing.Refresh(heroID)
    Testing.DamageEntity(heroID, 0.7 * hero:GetMaxHealth())
    PutAt(object, well)
    WaitFor('the well to heal the hero', 10, function() return hero:GetHealthRegen() > 2 * regen + 10 end)
    ExpectSame('at the well')
    PutAt(object, arena)
    coroutine.yield()
    ExpectSame('just after the well')
end

function checks.Aura_Of_The_Hero_Itself_Counts_For_A_Fight()
    ClearMap()

    local hero, heroID = ResetHeroes { position = arena }
    local clearing = HoN.GetTeamBotBrain().clearing

    local function GetDamage()
        return (hero:GetFinalAttackDamageMin() + hero:GetFinalAttackDamageMax()) / 2
    end

    Testing.ClearStates(heroID)

    local formerDamage = GetDamage()

    Testing.GiveItem(heroID, 'Item_LifeSteal5')
    WaitFor('the aura', 10, function() return GetDamage() > 1.05 * formerDamage end)
    WaitFor('the item to be read, after which the hero keeps what the aura gives to it', 30, function() return math.abs(clearing.DescribeHero(hero).damage - GetDamage()) < 0.1 end)
    ExpectNear('the resistance', clearing.DescribeHero(hero).resistance, hero:GetPhysicalResistance(), 0.001)
end

function checks.Nobody_Who_Describes_A_Hero_Waits_Until_Its_Items_Have_Been_Read()
    ClearMap()

    local hero, heroID = ResetHeroes { position = arena }
    local teamBrain, itemName = HoN.GetTeamBotBrain(), 'Item_IronBuckler'
    local GetDefinition, Update = HoN.GetDefinition, object.knowledge.Update
    local readCount = 0

    Testing.GiveItem(heroID, itemName)
    WaitFor('the item', 5, function() return hero:FindItemInInventory(itemName)[1] end)

    for _, team in ipairs { HoN.GetLegionTeam(), HoN.GetHellbourneTeam() } do
        for _, bot in ipairs(GetBots(team)) do
            Replace(bot.knowledge, 'Update', function() end)
        end
    end

    -- A Reading That Has Begun Already Can Be Past The Item
    Replace(object.knowledge.shared, 'readingAhead', nil)
    Replace(teamBrain, 'readings', {})

    Replace(HoN, 'GetDefinition', function(typeName)
        readCount = readCount + (typeName == itemName and 1 or 0)

        return GetDefinition(typeName)
    end)

    Expect('the deflection before the item has been read', teamBrain.clearing.DescribeHero(hero).deflection, 0)
    Expect('how often somebody waited for the item', readCount, 0)

    WaitFor('the item to be read ahead', 10, function()
        Update()

        return teamBrain.clearing.DescribeHero(hero).deflection > 0
    end)
end

function checks.Order_Of_The_Targets_Can_Be_Given()
    ClearMap()

    local hero, heroID = ResetHeroes { position = arena }

    EmptyCamps()

    local found = FindCamps(object, 1)[1]
    local clearing = HoN.GetTeamBotBrain().clearing

    Testing.LevelMax(heroID)
    FillCamps()
    PutAt(object, found.place)
    WaitForLooks()

    local creeps, description = found.camp.creeps, clearing.DescribeHero(hero)
    local order = {}

    for place, index in ipairs(clearing.GetOrder(description, creeps)) do
        order[#creeps + 1 - place] = index
    end

    local reversed = clearing.Play(description, creeps, { order = order })

    for place = 2, #order do
        Expect('whether the target at place ' .. place .. ' dies later than the one before', reversed.deathTimes[order[place]] > reversed.deathTimes[order[place - 1]], true)
    end
end

-- Returns Somebody For A Fight That Only The Forecast Plays Through, With These Values Instead Of The Usual Ones
local function MakeFighter(changes)
    local fighter = {
        x = 0, y = 0, health = 600, maximumHealth = 600, healthRegen = 0, boundsRadius = 30, speed = 300, damage = 30, cooldown = 1500, duration = 1000, actionTime = 400, resistance = 0,
        damageMultiplier = 1, attackRange = 130, attackSpeed = 1, noticingRange = 400, armour = 0, magicResistance = 0, vulnerability = 1, states = {}, talents = { criticalFactor = 1, auras = {} },
        turningAwayTime = 150, turningBackTime = 150, evasionMelee = 0, evasionRanged = 0, lifeSteal = 0, criticalFactor = 1, deflection = 0, deflectionChance = 0, strikes = {}, heals = {},
        missChance = 0, uphillMissChance = 0
    }

    for name, value in pairs(changes) do
        fighter[name] = value
    end

    fighter.baseDamage = changes.baseDamage or fighter.damage

    return fighter
end

function checks.Strike_With_A_Cooldown_Comes_Only_When_It_Is_Ready()
    local clearing = HoN.GetTeamBotBrain().clearing

    -- Returns How Long A Hero With This Strike Takes To Kill A Creep With So Much Health
    local function GetDuration(health, strike)
        local hero = MakeFighter { y = -900, health = 5000, maximumHealth = 5000, damage = 100, strikes = { strike } }

        return clearing.Play(hero, { MakeFighter { health = health, maximumHealth = health } }, {}).duration
    end

    -- Swings Come Every One And A Half Seconds, So The First, The Fourth, And The Seventh Hit Have It
    Expect('how long six hits take of which two are stronger', GetDuration(1000, { source = 'Strike', amount = 200, share = 0, chance = 1, cooldown = 4000 }), GetDuration(600))

    -- With This Luck, It Comes With The Second Hit At First, And With Every Fourth One From Then On
    Expect('how long six hits take of which two are stronger by luck', GetDuration(1000, { source = 'Strike', amount = 200, share = 0, chance = 0.5, cooldown = 4000 }), GetDuration(600))
    Expect('how long hits take which are all stronger', GetDuration(900, { source = 'Strike', amount = 200, share = 0, chance = 1 }), GetDuration(300))
end

function checks.Hit_That_Burns_Renews_The_Fire_And_Does_Not_Add_To_It()
    local clearing = HoN.GetTeamBotBrain().clearing
    local fire = { source = 'Fire', amount = 240, share = 0, chance = 1, duration = 8000 }

    local function Play(creeps, strike, damage)
        return clearing.Play(MakeFighter { y = -900, health = 5000, maximumHealth = 5000, damage = damage or 100, strikes = { strike } }, creeps, { order = { 1, 2 } })
    end

    local function GetDuration(health, strike)
        return Play({ MakeFighter { health = health, maximumHealth = health } }, strike).duration
    end

    -- Thirty A Second, Of Which Six Whole Swings Have Seen Two Hundred And Seventy When The Seventh Hit Comes, And The Rest Of The Creep Burns For A Second
    Expect('how long a creep lives that burns', GetDuration(1000, fire), GetDuration(700) + 1000)

    -- The Creep That Burns Dies In The Middle Of A Swing, And The Other One Is Too Far Away For That Swing, And Stays There
    local burning, other = MakeFighter { health = 142, maximumHealth = 142, speed = 1 }, MakeFighter { x = 400, health = 100, maximumHealth = 100, speed = 1 }
    local ending = Play({ burning, other }, fire)

    Expect('whether the hero walks to the next creep first', ending.deathTimes[2] - ending.deathTimes[1] > 500, true)
end

function checks.Hits_That_Miss_Make_A_Fight_Longer()
    local clearing = HoN.GetTeamBotBrain().clearing

    -- Returns How Long A Hero Takes To Kill A Creep That Stands So Much Higher
    local function GetDuration(height, damage, missChance, uphillMissChance, projectileSpeed)
        local hero = MakeFighter {
            y = -900, health = 5000, maximumHealth = 5000, damage = damage, missChance = missChance, uphillMissChance = uphillMissChance,
            attackRange = projectileSpeed ~= nil and 600 or 130, projectileSpeed = projectileSpeed
        }

        return clearing.Play(hero, { MakeFighter { health = 1200, maximumHealth = 1200, speed = 1 } }, { GetHeight = function(_, y) return y < -100 and 0 or height end }).duration
    end

    Expect('how long it takes to kill a creep on a hill', GetDuration(100, 100, 0, 0.5, 900), GetDuration(0, 50, 0, 0, 900))
    Expect('how long it takes to kill a creep on a little step', GetDuration(20, 100, 0, 0.5, 900), GetDuration(0, 100, 0, 0, 900))
    Expect('how long it takes to kill a creep in a valley', GetDuration(-100, 100, 0, 0.5, 900), GetDuration(0, 100, 0, 0, 900))
    Expect('how long it takes if every other shot misses anywhere', GetDuration(0, 100, 0.5, 0.5, 900), GetDuration(0, 50, 0, 0, 900))
    Expect('how long it takes without shots if every other hit misses', GetDuration(0, 100, 0.5, 0.5), GetDuration(0, 50, 0, 0))
end

function checks.Creep_That_Hurts_The_Most_For_Its_Health_Comes_First()
    local clearing = HoN.GetTeamBotBrain().clearing
    local hero = MakeFighter { y = -900, health = 2000, maximumHealth = 2000, damage = 60 }
    local tough, dangerous = MakeFighter { x = 50, health = 900, maximumHealth = 900, damage = 10 }, MakeFighter { x = -50, health = 200, damage = 60 }

    Expect('which of the two comes first', clearing.GetOrder(hero, { tough, dangerous })[1], 2)
    Expect('which of the two comes first the other way round', clearing.GetOrder(hero, { dangerous, tough })[1], 1)
    Expect('whether that saves health', clearing.Play(hero, { tough, dangerous }, {}).healthCost < clearing.Play(hero, { tough, dangerous }, { order = { 1, 2 } }).healthCost, true)
end

function checks.Aura_Counts_Only_For_The_Creeps_That_Have_It()
    local clearing = HoN.GetTeamBotBrain().clearing

    -- Returns The Fight With One That Gives An Aura To Its Friend, Or That Has An Aura Which Does Not Reach The Friend
    local function Play(strengths, isReached, order)
        local hero = MakeFighter { y = -900, health = 2000, maximumHealth = 2000, damage = 60 }
        local giver = MakeFighter { talents = { criticalFactor = 1, auras = { { state = 'Aura', strengths = strengths } } } }
        local friend = MakeFighter { x = 50, baseDamage = 20, states = { Aura = isReached or nil } }

        return clearing.Play(hero, { giver, friend }, { order = order })
    end

    local harder, healing = { basedamagemultiplier = 0.5 }, { lifesteal = 0.5 }

    Expect('whether only a friend with the aura hits more softly without it', Play(harder, true, { 1, 2 }).healthCost < Play(harder, false, { 1, 2 }).healthCost, true)
    Expect('whether only a friend with the aura gets health back from its hits', Play(healing, true, { 2, 1 }).duration > Play(healing, false, { 2, 1 }).duration, true)
end

function checks.Hero_That_Lives_Off_Its_Hits_Needs_More_Than_The_Little_It_Loses()
    ClearMap()

    local hero, heroID = ResetHeroes { position = arena }
    local clearing, income = HoN.GetTeamBotBrain().clearing, GetIncome()

    -- What Counts Is The Health That The Hero Really Has, Which Has To Be More Than It Is Described With
    Testing.LevelMax(heroID)
    Testing.Refresh(heroID)

    -- With Every Hit, The Hero Gets Back All That It Deals
    Replace(clearing, 'DescribeHero', function()
        return MakeFighter { y = -900, health = 1000, maximumHealth = 1000, damage = 60, lifeSteal = 1 }
    end)

    -- Until The Hero Is Described Again
    WaitForLooks()

    local function GetClearing(damage)
        return income.GetClearing(hero, { isGuessed = false, creeps = { MakeFighter { health = 3000, maximumHealth = 3000, damage = damage, gold = 10, experience = { 10 } } } })
    end

    Expect('whether the hero clears a camp that hits half as hard as the hero', GetClearing(30) ~= nil, true)

    -- By The Forecast, The Hero Has A Third Of Its Health Left, But It Dies If The Creep Is A Little Luckier
    Expect('whether the hero clears a camp that hits a little harder than the hero', GetClearing(72), nil)
end

function checks.Stepping_Back_Saves_Health_Only_Where_The_Hero_Reaches_Farther()
    local clearing = HoN.GetTeamBotBrain().clearing
    local creeps = { MakeFighter { x = 50 }, MakeFighter { x = -50 } }

    local function GetHealthCost(attackRange, stepsBack)
        return clearing.Play(MakeFighter { y = -900, health = 2000, maximumHealth = 2000, damage = 60, attackRange = attackRange }, creeps, { stepsBack = stepsBack }).healthCost
    end

    Expect('whether a hero that reaches far loses less when it steps back', GetHealthCost(600, true) < 0.8 * GetHealthCost(600, false), true)
    Expect('what a hero that reaches as far as the creeps loses when it steps back', GetHealthCost(130, true), GetHealthCost(130, false))
end

-- Match From Its Beginning: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainMagmusBot@5
function checks.Lane_Is_Worth_As_Much_Before_The_First_Wave_As_Afterwards()
    Expect('the time of the match, before the first wave', HoN.GetMatchTime(), 0)

    local hero, income = object:GetHeroUnit(), GetIncome()
    local lanes = object.map.GetLanes()
    local firstWorths = {}

    -- Returns What Ten Waves On A Lane Bring To One Hero, And The Experience Of Each Of Two
    local function GetWorth(lane)
        local interval = HoN.GetCreepWaveSpawnInterval() / 1000
        local short, long = income.GetEarnings(hero, lane, 600, 0), income.GetEarnings(hero, lane, 600 + 10 * interval, 0)
        local shared, longShared = income.GetEarnings(hero, lane, 600, 1), income.GetEarnings(hero, lane, 600 + 10 * interval, 1)

        return { gold = long.gold - short.gold, experience = long.experience - short.experience, shared = longShared.experience - shared.experience }
    end

    for _, lane in ipairs(lanes) do
        firstWorths[lane] = GetWorth(lane)
        Expect('whether ' .. lane .. ' is worth something before anybody has seen a creep', firstWorths[lane].gold > 0 and firstWorths[lane].experience > 0, true)
        Expect('whether the hero gets nothing before the first creeps can meet', income.GetEarnings(hero, lane, 10, 0).gold, 0)
    end

    WaitFor('the first waves to meet', 180, function() return HoN.GetMatchTime() > 40000 end)

    for _, lane in ipairs(lanes) do
        local worth = GetWorth(lane)

        for name, value in pairs(worth) do
            ExpectNear('the ' .. name .. ' on ' .. lane .. ' as it was told before the first wave', firstWorths[lane][name], value, 0.02 * value)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainFlintBeastwoodBot@5|BrainGlaciusBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5 bots2:BrainLegionnaireBot@5|BrainSwiftbladeBot@5|BrainMoonQueenBot@5|BrainParasiteBot@5|BrainOpheliaBot@5
function checks.Lane_Shared_By_Two_Is_Worth_Less_To_Each()
    ResetHeroes()

    local teamBrain, income = HoN.GetTeamBotBrain(), GetIncome()
    local seconds = 120

    -- Until Creeps Of The Enemy Have Come On Every Lane, The Way Of The First Ones Counts Too
    WaitFor('the waves to meet', 180, function() return HoN.GetMatchTime() > 60000 end)

    for _, bot in ipairs(GetBots(object:GetTeam())) do
        local hero = bot:GetHeroUnit()
        local lane = teamBrain.lanes[hero:GetUniqueID()]
        local alone, shared = income.GetEarnings(hero, lane, seconds, 0), income.GetEarnings(hero, lane, seconds, 1)
        local partnerCount = -1

        for _, otherLane in pairs(teamBrain.lanes) do
            partnerCount = partnerCount + (otherLane == lane and 1 or 0)
        end

        Expect('whether the lane is worth something', alone.gold > 0 and alone.experience > 0, true)
        Expect('whether each of two gets less gold', shared.gold < alone.gold, true)
        Expect('whether each of two gets less experience', shared.experience < alone.experience, true)
        ExpectNear('the experience of each of two', shared.experience, alone.experience / 2, 1)

        -- Whose Lane It Is Shares It, Wherever The Heroes Are Now
        ExpectNear('the gold with those who have the lane', income.GetEarnings(hero, lane, seconds).gold, income.GetEarnings(hero, lane, seconds, partnerCount).gold, 0.1)

        -- The Way There Costs Time, And Somebody Who Does Not Arrive Gets Nothing
        PutAt(bot, object.map.GetCreepMeeting(lane))
        coroutine.yield()
        Expect('whether the way there costs something', income.GetEarnings(hero, lane, seconds, 0).gold > alone.gold, true)
        PutAt(bot, object.map.GetLanePosition(lane, 0))
        coroutine.yield()
        Expect('what a hero gets that does not arrive', income.GetEarnings(hero, lane, 1, 0).gold, 0)
    end

    Expect('what a lane is worth that there is not', income.GetEarnings(object:GetHeroUnit(), 'nowhere', seconds, 0), nil)
end

-- Has A Bot Attack Creeps One After Another, And Nothing Else
local function AttackInOrder(bot, creeps)
    local hero = bot:GetHeroUnit()
    local target, orderTime

    Replace(bot.brain, 'Act', function()
        while creeps[1] ~= nil and (not creeps[1]:IsValid() or creeps[1]:IsAlive() == false) do
            table.remove(creeps, 1)
        end

        -- An Order Against Somebody Who Is Out Of Sight For A Moment Is Lost
        if creeps[1] ~= nil and (creeps[1] ~= target or hero:GetAttackTarget() ~= target and HoN.GetGameTime() >= orderTime + 500) then
            target, orderTime = creeps[1], HoN.GetGameTime()
            bot:OrderEntity(hero, 'Attack', target)
        end
    end)
end

-- Returns Whether The Bots Can Tell All That An Ability Does To An Attack; What Depends On A Count Or A Copy Of The Blow That Only The Match Knows Is Left Out Of Any Forecast, And Always Helps The Hero
local function IsTold(ability)
    local reading = object.knowledge.Read(ability:GetTypeName())

    if reading == nil or #reading.effects == 0 and #reading.unread > 0 then
        return false
    end

    for _, effect in ipairs(reading.effects) do
        if effect.trigger ~= nil and effect.condition ~= nil and effect.chance == nil then
            return false
        end
    end

    return true
end

-- Gives A Hero This Level With All Its Health, And Has Its Bot Learn What It Can
local function SetLevel(bot, level)
    local hero, heroID = bot:GetHeroUnit(), GetHeroID(bot)

    if not hero:IsAlive() then
        Testing.RespawnHero(heroID)
    end

    Testing.ResetExperience(heroID)

    if level > 1 then
        Testing.GiveExperience(heroID, HoN.GetExperienceForLevel(level))
    end

    -- Only The Bot Itself Can Learn
    Replace(bot.brain, 'Act', function()
        for slot = 0, 8 do
            local ability = hero:GetAbility(slot)

            if hero:GetAbilityPointsAvailable() > 0 and ability ~= nil and ability:CanLevelUp() and IsTold(ability) then
                ability:LevelUp()
            end
        end
    end)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainFlintBeastwoodBot@5|BrainMagmusBot@5 bots2:BrainMagmusBot@5
function checks.Heroes_Miss_As_Often_As_The_Match_Server_Tells()
    local clearing, bots = HoN.GetTeamBotBrain().clearing, GetBots(object:GetTeam())
    local shooter, fighter = bots[1]:GetHeroUnit(), bots[2]:GetHeroUnit()

    ClearMap()
    ResetHeroes()

    -- Each Of The Two Is The Target Of The Other One
    for index, bot in ipairs(bots) do
        Replace(bot.brain, 'Act', function() end)
        PutAt(bot, hilltop + Vector3.Create(200 * index, 0))
    end

    coroutine.yield()

    local function ExpectAsTold(what, hero, target)
        local description = clearing.DescribeHero(hero)

        ExpectNear('how often ' .. what .. ' misses', description.missChance, hero:GetMissChance(target, target:GetPosition()), 0.001)
        ExpectNear('how often ' .. what .. ' misses uphill', description.uphillMissChance, hero:GetMissChance(target, riverbed), 0.001)

        return description.missChance, description.uphillMissChance
    end

    local missChance, uphillMissChance = ExpectAsTold('a hero that shoots', shooter, fighter)

    Expect('whether a hero that shoots misses more often uphill', uphillMissChance > missChance, true)
    ExpectAsTold('a hero that does not shoot', fighter, shooter)

    for _, bot in ipairs(bots) do
        Testing.ApplyState(GetHeroID(bot), 'State_BrainCheck_HalfBlind', 20000)
    end

    coroutine.yield()
    ExpectNear('how often a hero misses that hardly sees', ExpectAsTold('a hero that shoots and hardly sees', shooter, fighter), 0.5, 0.001)
    ExpectNear('how often the other one misses', ExpectAsTold('a hero that does not shoot and hardly sees', fighter, shooter), 0.5, 0.001)
end

-- Match: map:caldavar mode:bm casual:true allowduplicate:true bots1:BrainFlintBeastwoodBot@5 bots2:BrainMagmusBot@5
function checks.No_Shot_Misses_Uphill_In_A_Casual_Match()
    -- Returns A Camp And A Place From Where A Shot At It Goes Uphill
    local function FindHill()
        for _, camp in ipairs(GetIncome().GetCamps()) do
            for angle = 0, 345, 15 do
                local place = camp.position + Vector3.Create(math.cos(math.rad(angle)), math.sin(math.rad(angle))) * 500

                if HoN.GetPathLength(place, camp.position) ~= nil and HoN.GetGroundHeight(camp.position) - HoN.GetGroundHeight(place) >= 100 then
                    return camp, place
                end
            end
        end
    end

    ClearMap()

    local hero, heroID = ResetHeroes { position = arena }

    EmptyCamps()

    local clearing, income = HoN.GetTeamBotBrain().clearing, GetIncome()
    local camp, place = FindHill()
    local hillCount = 0

    Replace(object.brain, 'Act', function() end)
    Testing.LevelMax(heroID)
    Testing.Refresh(heroID)
    PutAt(object, place)
    WaitForLooks()

    for _, kinds in ipairs(camp.groups) do
        local told

        WaitFor('the fight to be played through', 10, function()
            told = income.GetClearing(hero, {
                creeps = clearing.DescribeGroup(kinds, camp.position.x, camp.position.y, 1), version = 0, isGuessed = false, chaseTime = camp.chaseTime, chaseDistance = camp.chaseDistance
            })

            return told ~= nil
        end)

        local ending = told.endings[1]

        -- Returns How Long The Same Fight Takes If The Ground Is That High, And If The Hero Misses That Often Uphill
        local function GetDuration(GetHeight, uphillMissChance)
            local description = clearing.DescribeHero(hero)

            description.uphillMissChance = uphillMissChance

            return clearing.Play(description, ending.creeps, { order = ending.order, isNight = HoN.IsNight(), chaseTime = camp.chaseTime, chaseDistance = camp.chaseDistance, GetHeight = GetHeight }).duration
        end

        local levelDuration = GetDuration(nil, 0)

        if GetDuration(function(x, y) return HoN.GetGroundHeight(Vector3.Create(x, y)) end, 0.25) > levelDuration then
            hillCount = hillCount + 1
        end

        Expect('how long the fight on the hill takes with ' .. table.concat(kinds, ' '), told.duration, levelDuration)
    end

    Expect('whether the hill would count in another match', hillCount > 0, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainKrakenBot@5|BrainGauntletBot@5|BrainEbulusBot@5|BrainPestilenceBot@5|BrainGladiatorBot@5 bots2:BrainKrakenBot@5
function checks.Strikes_Of_A_Hero_Come_As_Often_As_The_Definitions_Say()
    ClearMap()
    ResetHeroes { position = arena }

    local clearing = HoN.GetTeamBotBrain().clearing
    local itemName = 'Item_Stealth'

    -- What Comes Only After A Use Is Not There, And Everything Else Has The Cooldown, The Chance, And The Time That Its Definition Has
    local expected = {
        Hero_Kraken = { Ability_Kraken3 = 'cooldown' },
        Hero_Gauntlet = {},
        Hero_Ebulus = { Ability_Ebulus3 = 'duration' },
        Hero_Pestilence = { Ability_Pestilence3 = 'cooldown' },
        Hero_Gladiator = { Ability_Gladiator3 = 'cooldown' }
    }

    for _, bot in ipairs(GetBots(object:GetTeam())) do
        SetLevel(bot, 25)
        Testing.GiveItem(GetHeroID(bot), itemName)
    end

    for _, bot in ipairs(GetBots(object:GetTeam())) do
        local hero = bot:GetHeroUnit()
        local kind, strikes = hero:GetTypeName(), {}
        local wanted = expected[kind]

        WaitFor('the item and the abilities of ' .. kind, 30, function()
            local item = hero:FindItemInInventory(itemName)[1]
            local isRead = item ~= nil and object.knowledge.HasEffects(item)

            strikes = {}

            for _, strike in ipairs(clearing.DescribeHero(hero).strikes) do
                strikes[strike.source] = strike
            end

            for name in pairs(wanted) do
                isRead = isRead and strikes[name] ~= nil
            end

            for slot = 0, 3 do
                local ability = hero:GetAbility(slot)

                isRead = isRead and (not IsTold(ability) or ability:GetLevel() > 0 and not ability:CanLevelUp() and object.knowledge.HasEffects(ability))
            end

            return isRead
        end)

        for name, strike in pairs(strikes) do
            Expect('whether ' .. name .. ' can come with a hit of ' .. kind, wanted[name] ~= nil, true)

            local reading = object.knowledge.Read(name)
            local level = #reading.effects[1].delay

            for _, effect in ipairs(reading.effects) do
                if effect.kind == 'damage' and effect.on == 'target' and effect.trigger == 'attack' then
                    ExpectNear('the amount of ' .. name, strike.amount, effect.amount[level], 0.01)
                    Expect('the chance of ' .. name, strike.chance, effect.chance ~= nil and effect.chance[level] or 1)
                    Expect('the duration of ' .. name, strike.duration, effect.duration ~= nil and effect.duration[level] or nil)
                end
            end

            Expect('the cooldown of ' .. name, strike.cooldown, wanted[name] == 'cooldown' and reading.cooldown[level] or nil)
        end
    end
end

-- Has Every Hero Of A Team Clear Camps That It Is Said To Survive, And Returns What Was Told And What Came
-- What "options" Can Have: "Change" Is Called Once The Camps Are Full; And "spareHealth" Is Which Share Of The Health That A Hero Is Said To Need It Has On Top When The Fight Begins, Instead Of All Its Health
local function ClearCamps(bots, places, level, roundCount, done, options)
    local fights = {}

    for round = 1, roundCount do
        local fighters = {}

        -- The Heroes Take Turns At The Camps, Far Enough From Each Other
        for index, bot in ipairs(bots) do
            SetLevel(bot, level)

            for offset = 0, #places - 1 do
                local place = places[(round * 3 + index * 5 + offset) % #places + 1]
                local isFar = true

                for _, other in ipairs(fighters) do
                    isFar = isFar and Vector3.Distance2D(other.camp.position, place.camp.position) >= sharingDistance
                end

                if isFar then
                    table.insert(fighters, { bot = bot, hero = bot:GetHeroUnit(), camp = place.camp, place = place.place })
                    break
                end
            end
        end

        for _ = 1, 8 do
            coroutine.yield()
        end

        -- At Night, The Heroes See Less, And The Creeps Sleep
        Testing.SetTimeOfDawn(HoN.GetMatchTime())

        for _, fighter in ipairs(fighters) do
            PutAt(fighter.bot, fighter.place)
            Testing.ClearStates(GetHeroID(fighter.bot))
            Testing.Refresh(GetHeroID(fighter.bot))
        end

        for _ = 1, 4 do
            coroutine.yield()
        end

        -- Of Several Fillings, The First One Counts That Brings Every Hero Something New
        for _ = 1, 6 do
            local newCount = 0

            EmptyCamps()
            FillCamps()
            coroutine.yield()

            for _, fighter in ipairs(fighters) do
                fighter.title = fighter.hero:GetTypeName() .. ' ' .. level .. ' ' .. GetTrueKinds(fighter.camp)
                newCount = newCount + (done[fighter.title] and 0 or 1)
            end

            if newCount == #fighters then
                break
            end
        end

        local camps = {}

        for _, fighter in ipairs(fighters) do
            table.insert(camps, fighter.camp)
        end

        -- A Hero That Waits Between Two Camps Would Shoot At The Creeps Of The Other One, Which No Forecast Reckons With
        EmptyCamps(camps)

        if options.Change ~= nil then
            options.Change()
        end

        WaitForLooks()

        local isOver = false

        for _, fighter in ipairs(fighters) do
            local bot, hero = fighter.bot, fighter.hero

            Testing.Refresh(GetHeroID(bot))
            coroutine.yield()

            local clearing = GetIncome().GetClearing(hero, fighter.camp)

            if clearing ~= nil and options.spareHealth ~= nil and not done[fighter.title] then
                Testing.DamageEntity(GetHeroID(bot), math.max(0, hero:GetHealth() - (1 + options.spareHealth) * clearing.endings[1].neededHealth))
                coroutine.yield()
                clearing = GetIncome().GetClearing(hero, fighter.camp)
                Expect('whether ' .. fighter.title .. ' is still said to live', clearing ~= nil, true)
            end

            if done[fighter.title] then
                fighter.isOver = true
            elseif clearing == nil then
                fighter.isOver = true
                done[fighter.title] = 'too strong'
            else
                local ending = clearing.endings[1]
                local creeps = {}

                for place, index in ipairs(ending.order) do
                    creeps[place] = ending.creeps[index].unit
                end

                fighter.told, fighter.targets, fighter.creeps = clearing, creeps, { unpack(creeps) }
                fighter.startTime, fighter.startHealth, fighter.lowestHealth = HoN.GetGameTime(), hero:GetHealth(), hero:GetHealth()
                fighter.startGold, fighter.deaths, fighter.maximumHealth = bot:GetGold(), {}, hero:GetMaxHealth()
                PutAt(bot, { x = ending.startX, y = ending.startY })
                AttackInOrder(bot, creeps)
                table.insert(fights, fighter)
                done[fighter.title] = fighter
            end
        end

        -- Until The Last Of Them Has Cleared Its Camp Or Died
        while not isOver do
            coroutine.yield()
            isOver = true

            for _, fighter in ipairs(fighters) do
                if not fighter.isOver then
                    local remaining, duration = 0, HoN.GetGameTime() - fighter.startTime

                    for place, creep in ipairs(fighter.creeps) do
                        if creep:IsValid() and creep:IsAlive() ~= false then
                            remaining = remaining + 1
                        elseif fighter.deaths[place] == nil then
                            fighter.deaths[place] = duration
                        end
                    end

                    fighter.lowestHealth = math.min(fighter.lowestHealth, fighter.hero:GetHealth())

                    if remaining == 0 or not fighter.hero:IsAlive() or duration > longestFight * 1000 then
                        fighter.isOver, fighter.hasWon = true, remaining == 0 and fighter.hero:IsAlive()
                        fighter.duration, fighter.healthCost = duration, fighter.startHealth - fighter.hero:GetHealth()
                        fighter.gold = fighter.bot:GetGold() - fighter.startGold
                        fighter.hasRisen = fighter.hero:GetLevel() ~= level
                    end

                    isOver = false
                end
            end
        end
    end

    return fights
end

-- Returns Whether What Was Told Is Near Enough To What Came
local function IsNear(told, came, always)
    return math.abs(told - came) <= math.max(tolerance * math.abs(came), always)
end

-- Returns The Same, But Lets The Hero Do Better Than It Was Told
local function IsNoWorse(told, came, always)
    return came <= told or IsNear(told, came, always)
end

-- Expects That Nobody Has Died Who Was Said To Live, And That Nearly All Went As Told, Or Better If That Is Allowed; The Log Has Every Fight
local function ExpectAsTold(fights, canBeBetter)
    local worse, failures = 0, {}

    for _, fight in ipairs(fights) do
        local maximumHealth, ending = fight.maximumHealth, fight.told.endings[1]
        -- Moments Decide How Often A Creep That Turns Back Strikes, So That A Hero Can Come Off Much Better
        local IsRight = (canBeBetter or ending.hasTurnedBack) and IsNoWorse or IsNear
        local isNear = fight.hasWon and IsRight(fight.told.duration, fight.duration, 0) and IsRight(fight.told.healthCost, fight.healthCost, healthTolerance * maximumHealth)

        Echo(string.format('CLEARING %s: %s, told %.1f s and %.0f health, came %.1f s and %.0f health of %.0f, at least %.0f left where %.0f were told, gold %.0f and %.0f%s%s', fight.title, isNear and 'as told' or fight.hasWon and 'not as told' or 'LOST',
            fight.told.duration / 1000, fight.told.healthCost, fight.duration / 1000, fight.healthCost, maximumHealth, fight.lowestHealth, ending.lowestHealth, fight.told.gold, fight.gold, fight.hasRisen and ', with another level' or '', ending.hasTurnedBack and ', with creeps that turn back' or ''))

        for place, index in ipairs(ending.order) do
            Echo(string.format('CLEARING     %s, told dead after %.1f s, came %.1f s', ending.creeps[index].kind, ending.deathTimes[index] / 1000, (fight.deaths[place] or 0) / 1000))
        end

        if not isNear then
            worse = worse + 1
        end

        if not fight.hasWon then
            table.insert(failures, fight.title)
        end
    end

    Expect('whether there were enough fights, and not ' .. #fights, #fights >= leastFights, true)
    Expect('who was said to live and died', table.concat(failures, ', '), '')
    Expect('whether at most a tenth of ' .. #fights .. ' fights went worse than told, and not ' .. worse, worse <= worseShare * #fights, true)
end

-- Returns The Fights Of The Heroes Of Both Teams With These Items At These Levels, With As Many Rounds At Each As Are Wanted, And With The Options Of "ClearCamps"
local function ClearCampsOfBothTeams(items, levels, roundCount, options)
    local fights = {}

    ClearMap()

    for _, bot in pairs(BrainCheck.bots) do
        Replace(bot.brain, 'startingItems', items)
    end

    for _, team in ipairs { object:GetTeam(), GetEnemyTeam() } do
        local bots, done = GetBots(team), {}

        -- The Heroes Of The Other Team Would Attack Whoever Comes Near The Camps Where They Have Been Left
        ResetHeroes()
        ThinkAs(bots[1])

        local places = FindCamps(bots[1], math.huge)

        for _, level in ipairs(levels) do
            for _, fight in ipairs(ClearCamps(bots, places, level, roundCount, done, options or {})) do
                table.insert(fights, fight)
            end
        end
    end

    return fights
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainFlintBeastwoodBot@5|BrainGlaciusBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5 bots2:BrainLegionnaireBot@5|BrainSwiftbladeBot@5|BrainMoonQueenBot@5|BrainParasiteBot@5|BrainOpheliaBot@5
function checks.Clearing_Goes_As_Told()
    ExpectAsTold(ClearCampsOfBothTeams(strongItems, { 1, 6, 11 }, 4))
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainLegionnaireBot@5|BrainSwiftbladeBot@5|BrainMoonQueenBot@5|BrainParasiteBot@5|BrainOpheliaBot@5 bots2:BrainFlintBeastwoodBot@5|BrainGlaciusBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Clearing_Goes_As_Told_In_Camps_That_Are_Twice_As_Strong()
    ExpectAsTold(ClearCampsOfBothTeams(deflectingItems, { 11, 16, 21 }, 3, { Change = DoubleCreeps }))
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainLegionnaireBot@5|BrainSwiftbladeBot@5|BrainMoonQueenBot@5|BrainParasiteBot@5|BrainOpheliaBot@5 bots2:BrainFlintBeastwoodBot@5|BrainGlaciusBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Clearing_Goes_As_Told_At_Night()
    local function BringNight()
        -- By Day, The Heroes See More
        WaitForLooks()

        for minutes = 1, 60 do
            if not HoN.IsNight() then
                Testing.SetTimeOfDawn(HoN.GetMatchTime() - minutes * 60000)
            end
        end

        Expect('whether it is night', HoN.IsNight(), true)
    end

    ExpectAsTold(ClearCampsOfBothTeams(strongItems, { 6, 11 }, 2, { Change = BringNight }))
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainKrakenBot@5|BrainGauntletBot@5|BrainEbulusBot@5|BrainPestilenceBot@5|BrainGladiatorBot@5 bots2:BrainEbulusBot@5|BrainGladiatorBot@5|BrainKrakenBot@5|BrainPestilenceBot@5|BrainGauntletBot@5
function checks.Clearing_Goes_As_Told_By_Heroes_That_Strike_Harder_Now_And_Then()
    -- Some Of These Strikes Hit Several Creeps Or Stun Them, Which No Forecast Tells, And Which Always Helps The Hero
    ExpectAsTold(ClearCampsOfBothTeams(sneakingItems, { 1, 6, 11 }, 3), true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainKrakenBot@5|BrainSwiftbladeBot@5|BrainEbulusBot@5|BrainPredatorBot@5|BrainGladiatorBot@5 bots2:BrainLegionnaireBot@5|BrainGauntletBot@5|BrainMoonQueenBot@5|BrainParasiteBot@5|BrainFlintBeastwoodBot@5
function checks.Clearing_Goes_As_Told_With_Hardly_More_Health_Than_It_Needs()
    -- With Less Than All Its Health, A Hero Keeps More Of What It Gets Back
    ExpectAsTold(ClearCampsOfBothTeams(strongItems, { 6, 11 }, 3, { spareHealth = 0.05 }), true)
end
