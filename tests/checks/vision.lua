-- Checks Of Where The Team's Brain Would Put Wards

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, ClearMap, ResetHeroes = checking.Expect, checking.WaitFor, checking.Replace, checking.ClearMap, checking.ResetHeroes
local GetBots, GetEnemyTeam, GetHeroID, ReloadScripts, SpawnCreep, ThinkAs = checking.GetBots, checking.GetEnemyTeam, checking.GetHeroID, checking.ReloadScripts, checking.SpawnCreep, checking.ThinkAs

-- What "HoN.GetUnitsInRadius" Is Asked For
local creeps, buildings, alive = 0x01, 0x02, 0x20

local everywhere = Vector3.Create()

-- Everything Is Compared Anew About Once A Minute, Which Then Takes Some Seconds, And The First Time The Items Of The Shops Have To Be Read As Well
local surveyDuration = 150

-- How Far Apart The Places On A Way Are By Which The Checks Judge What A Ward Sees
local judgingInterval = 300

local function GetVision()
    return HoN.GetTeamBotBrain().vision
end

-- Returns The Best Places For A Ward Once There Are Any
local function WaitForSpots(kind)
    WaitFor('places for a ward of ' .. kind, surveyDuration, function() return #GetVision().GetSpots(kind) > 0 end)

    return GetVision().GetSpots(kind)
end

-- Returns The Best Places For A Ward As Soon As The Condition Holds For Them, Which It Is Given
local function WaitForChange(what, kind, condition)
    WaitFor(what, surveyDuration, function() return #GetVision().GetSpots(kind) > 0 and condition(GetVision().GetSpots(kind)) end)

    return GetVision().GetSpots(kind)
end

-- Returns The Best Places After Everything Was Compared Again, From Its Beginning On, As Long As No Ward Appears Or Ends In The Meantime
local function WaitForSurvey(kind)
    for _ = 1, 2 do
        local formerSpots = GetVision().GetSpots(kind)

        WaitFor('the places to be compared again', surveyDuration, function() return GetVision().GetSpots(kind) ~= formerSpots end)
    end

    return GetVision().GetSpots(kind)
end

-- Takes Away The Wards Of Earlier Checks, Which Would Go On Seeing
local function RemoveWards()
    for _, kind in ipairs { 'sight', 'revelation' } do
        local ward = WaitFor('the ward of ' .. kind .. ' to be read', surveyDuration, function() return GetVision().GetWard(kind) end)

        for _, entity in pairs(Testing.GetWorldEntityList()) do
            if Testing.GetEntityInfo(entity.entityID).typeName == ward.unitName then
                Testing.Delete(entity.entityID)
            end
        end
    end

    if next(GetVision().GetStandingWards()) ~= nil then
        local formerSpots = GetVision().GetSpots('sight')

        WaitFor('the places without the wards of earlier checks', surveyDuration, function() return GetVision().GetSpots('sight') ~= formerSpots end)
    end
end

-- Puts A Ward Of The Bot's Team Somewhere, Which Stands As Long As One From The Shop, And Returns The Number By Which "Testing" Knows It
local function PlaceWard(kind, position)
    local ward = GetVision().GetWard(kind)
    local wardID = Testing.SpawnUnit(ward.unitName, object:GetPlayerID(), object:GetTeam(), position.x, position.y)

    Testing.SetLifetime(wardID, ward.lifetime)

    return wardID
end

-- Lets The Check Look At The Match First With The Eyes Of The One Team And Then With Those Of The Other
local function ForBothTeams(Look)
    for _, team in ipairs { object:GetTeam(), GetEnemyTeam() } do
        ThinkAs(GetBots(team)[1])
        Look(team)
    end

    ThinkAs(object)
end

-- Has Both Teams Think Anew About A Map On Which Nothing Happens, So That The Places Are The Same Whatever Earlier Checks Did, And Returns The Hero Of This Bot, And The Number By Which "Testing" Knows It
local function BeginAnew()
    ClearMap()
    ReloadScripts()

    ForBothTeams(function()
        local map, meetings = HoN.GetTeamBotBrain().map, {}

        for _, laneName in ipairs(map.GetLanes()) do
            meetings[laneName] = map.GetCreepMeeting(laneName)
        end

        local function GetMeeting(laneName)
            local meeting = meetings[laneName]

            return meeting ~= nil and Vector3.Create(meeting.x, meeting.y) or nil
        end

        -- Without Creeps, The Place Where They Would Meet Next Goes To And Fro
        Replace(map, 'GetCreepMeeting', GetMeeting)
        Replace(map, 'FindCreepMeeting', GetMeeting)

        -- The Team Would Take The Camps That A Check Adds Or Leaves Out For Those Of The Map, And Go By Them After The Check As Well
        Replace(HoN.GetTeamBotBrain().income, 'Update', function() end)
    end)

    local hero, heroID = ResetHeroes()

    RemoveWards()
    WaitForSpots('sight')

    return hero, heroID
end

-- Leaves Nothing On The Map That Is Worth Seeing But These "camps", "bosses", And "runes"
local function LeaveOnly(sights)
    Replace(HoN, 'GetNeutralCamps', function() return sights.camps or {} end)
    Replace(HoN, 'GetBossSpots', function() return sights.bosses or {} end)
    Replace(HoN, 'GetRuneSpots', function() return sights.runes or {} end)

    -- What The Runes Are Worth Would Change With The Time Until They Come
    Replace(HoN, 'GetNextRuneTime', HoN.GetMatchTime)

    -- Without Ways, Nobody Comes To The Lanes
    Replace(HoN, 'GetPath', function() end)
end

local function GetWell(team)
    for _, building in pairs(HoN.GetUnitsInRadius(everywhere, math.huge, buildings + alive)) do
        if building:IsUnitType('Well') and building:GetTeam() == team then
            return building:GetPosition()
        end
    end
end

-- Returns A Place Beside The Well Of A Team From Which A Hero Can Walk To The Lanes
local function GetHome(team)
    local well, meeting = GetWell(team), object.map.GetCreepMeeting(object.map.GetLanes()[1])

    for distance = 0, 1500, 100 do
        for angle = 0, 330, 30 do
            local place = well + Vector3.Create(math.cos(math.rad(angle)), math.sin(math.rad(angle))) * distance

            if HoN.GetPathLength(place, meeting) ~= nil then
                return place
            end
        end
    end
end

-- Returns The Team That Is Sooner At A Place
local function GetNearerTeam(position)
    local ownLength = HoN.GetPathLength(GetHome(object:GetTeam()), position) or math.huge
    local enemyLength = HoN.GetPathLength(GetHome(GetEnemyTeam()), position) or math.huge

    return ownLength < enemyLength and object:GetTeam() or GetEnemyTeam()
end

-- Returns The Camp Next To The Base Of Each Team, By The Teams
local function GetNearestCamps()
    local camps = {}

    for _, team in ipairs { object:GetTeam(), GetEnemyTeam() } do
        local home, shortest = GetHome(team), math.huge

        for _, camp in ipairs(HoN.GetNeutralCamps()) do
            local length = HoN.GetPathLength(home, camp.position) or math.huge

            if length < shortest then
                camps[team], shortest = camp, length
            end
        end
    end

    return camps
end

-- Returns The Team To Whose Camp A Place Is Nearer
local function GetNearerCamp(camps, position)
    local ownDistance = Vector3.Distance2D(camps[object:GetTeam()].position, position)

    return ownDistance < Vector3.Distance2D(camps[GetEnemyTeam()].position, position) and object:GetTeam() or GetEnemyTeam()
end

-- Returns What A Player Would Want To See, Which Is What These Checks Work Out For Themselves: The Runes, The Camps, And The Ways To The Middles Of The Lanes From The Bases, The Runes, And The Other Lanes, Without What The Team Sees Anyway
-- How Much Each Of These Places Counts Comes Second: The Runes Together Count As Much As All Camps, And As Much As All Ways
local function GetWanted()
    local origins, middles, wanted, shares = { GetHome(object:GetTeam()), GetHome(GetEnemyTeam()) }, {}, {}, {}
    local runes, camps, ways = {}, {}, {}

    for _, laneName in ipairs(object.map.GetLanes()) do
        table.insert(middles, object.map.GetCreepMeeting(laneName))
        table.insert(origins, object.map.GetCreepMeeting(laneName))
    end

    for _, spot in ipairs(HoN.GetRuneSpots()) do
        table.insert(origins, spot.position)
        table.insert(runes, spot.position)
    end

    for _, camp in ipairs(HoN.GetNeutralCamps()) do
        table.insert(camps, camp.position)
    end

    for _, middle in ipairs(middles) do
        for _, origin in ipairs(origins) do
            local path = HoN.GetPath(origin, middle) or {}

            for index = 2, #path do
                local length = Vector3.Distance2D(path[index - 1], path[index])

                for distance = judgingInterval, length, judgingInterval do
                    table.insert(ways, path[index - 1] + (path[index] - path[index - 1]) * (distance / length))
                end
            end
        end
    end

    for _, places in ipairs { runes, camps, ways } do
        for _, position in ipairs(places) do
            if not HoN.CanSeePosition(position) then
                table.insert(wanted, position)
                table.insert(shares, 1 / #places)
            end
        end
    end

    return wanted, shares
end

-- Returns Which Of These Places A Ward Of Sight Would See
local function See(position, wanted)
    return (HoN.WouldSee(position, GetVision().GetWard('sight').sightRange, wanted))
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:midwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Ward_Sees_More_Than_A_Random_Place()
    BeginAnew()

    ForBothTeams(function(team)
        local spots, home = WaitForSpots('sight'), GetHome(team)
        local wanted, shares = GetWanted()
        local corner, oppositeCorner = GetWell(object:GetTeam()), GetWell(GetEnemyTeam())
        local enemyCamps, judgements = {}, {}

        for _, camp in ipairs(HoN.GetNeutralCamps()) do
            if GetNearerTeam(camp.position) ~= team then
                table.insert(enemyCamps, camp)
            end
        end

        -- A Ward In A Camp Of The Enemy Sees Little, But Keeps It Empty, So All These Camps Together Count As Much As All Runes As Well
        local function Judge(position)
            local isSeen, value = See(position, wanted), 0

            for index, share in ipairs(shares) do
                value = value + (isSeen[index] and share or 0)
            end

            for _, camp in ipairs(enemyCamps) do
                value = value + (Vector3.Distance2D(position, camp.position) <= camp.radius and 1 / #enemyCamps or 0)
            end

            return value
        end

        while #judgements < 300 do
            local place = Vector3.Create(corner.x + math.random() * (oppositeCorner.x - corner.x), corner.y + math.random() * (oppositeCorner.y - corner.y))

            if HoN.IsWalkable(place) and HoN.GetPathLength(home, place) ~= nil then
                table.insert(judgements, Judge(place))
            end
        end

        for index, spot in ipairs(spots) do
            local judgement, count = Judge(spot.position), 0

            for _, other in ipairs(judgements) do
                count = count + (other < judgement and 1 or 0)
            end

            -- The First Place Has To Be Among The Best There Are, While Those At The End Of The List Only Show What The Ones Before Them Do Not
            if count <= #judgements * (index == 1 and 5 / 6 or 1 / 2) then
                error(('place %d of team %d, which is worth %.0f, is better than only %d of %d random places'):format(index, team, spot.worth, count, #judgements))
            elseif index > 1 and spot.worth > spots[index - 1].worth then
                error(('place %d of team %d is worth %.0f, and the one before it only %.0f'):format(index, team, spot.worth, spots[index - 1].worth))
            end
        end
    end)
end

-- A Camp That Is Put Around One Of The Best Places Drives The Ward Away, On A Map That Has It There From The Beginning As Well As Here
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Own_Camp_Stays_Open()
    local GetNeutralCamps = HoN.GetNeutralCamps

    BeginAnew()

    -- Returns The Place That Would Close An Own Camp, If There Is One
    local function FindClosing(kind)
        local reach = GetVision().GetWard(kind).reach

        for _, spot in ipairs(GetVision().GetSpots(kind)) do
            for _, camp in ipairs(HoN.GetNeutralCamps()) do
                if Vector3.Distance2D(spot.position, camp.position) <= camp.radius + reach and GetNearerTeam(camp.position) == object:GetTeam() then
                    return spot
                end
            end
        end
    end

    WaitForSpots('sight')
    WaitForSpots('revelation')
    Expect('the place of sight that closes a camp', FindClosing('sight'), nil)
    Expect('the place of revelation that closes a camp', FindClosing('revelation'), nil)

    local tempting

    for _, spot in ipairs(GetVision().GetSpots('sight')) do
        tempting = tempting or GetNearerTeam(spot.position) == object:GetTeam() and spot or nil
    end

    Expect('whether one of the best places is on the own side', tempting ~= nil, true)

    local hasNewCamp = true

    Replace(HoN, 'GetNeutralCamps', function()
        local camps = GetNeutralCamps()

        if hasNewCamp then
            table.insert(camps, { position = tempting.position, radius = camps[1].radius })
        end

        return camps
    end)

    Expect('whether the place is in the camp now', FindClosing('sight') == tempting, true)
    WaitForChange('the wards to leave the camp', 'sight', function() return FindClosing('sight') == nil end)

    -- The Camp Only Drives The Ward Away As Long As It Is There
    hasNewCamp = false

    WaitForChange('a ward to come back', 'sight', function(spots)
        for _, spot in ipairs(spots) do
            if Vector3.Distance2D(spot.position, tempting.position) < 300 then
                return true
            end
        end

        return false
    end)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Two_Wards_Do_Not_See_The_Same()
    BeginAnew()

    local first = WaitForSpots('sight')[1]
    local wanted = GetWanted()
    local isSeen = See(first.position, wanted)
    local count = 0

    for index = 1, #wanted do
        count = count + (isSeen[index] and 1 or 0)
    end

    PlaceWard('sight', first.position)

    local spots = WaitForChange('the place of the ward to be taken', 'sight', function(spots) return Vector3.Distance2D(spots[1].position, first.position) > 1 end)

    -- Neither The Next Place Nor The Ones After It See Much Of What The Standing Ward Sees
    for index = 1, 3 do
        local isSeenFromNext, sharedCount = See(spots[index].position, wanted), 0

        for wantedIndex = 1, #wanted do
            sharedCount = sharedCount + (isSeen[wantedIndex] and isSeenFromNext[wantedIndex] and 1 or 0)
        end

        if sharedCount > count / 2 then
            error('place ' .. index .. ' sees ' .. sharedCount .. ' of the ' .. count .. ' places that the ward sees already')
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Ward_Is_Replaced_When_It_Runs_Out()
    local hero, heroID = BeginAnew()
    local first = WaitForSpots('sight')[1]
    local ward = GetVision().GetWard('sight')
    local walkingTime = HoN.GetPathLength(GetHome(object:GetTeam()), first.position) / hero:GetMoveSpeed() * 1000

    -- Returns What All The Best Places Are Worth Together, Since Other Places Than Before Can Bring What The Ward Has Brought
    local function GetWorth()
        local sum = 0

        for _, spot in ipairs(GetVision().GetSpots('sight')) do
            sum = sum + spot.worth
        end

        return sum
    end

    local worth = GetWorth()

    -- That The Hero Is Slow At The Moment Tells Nothing About The Time When The Ward Ends
    Testing.ApplyState(heroID, 'State_Frosty_Ability1', 5000)
    Testing.ApplyState(heroID, 'State_FrostfieldPlate', 5000)

    local wardID = PlaceWard('sight', first.position)
    local endTime = HoN.GetGameTime() + ward.lifetime

    WaitFor('the place to be worth nothing', 10, function() return GetWorth() < worth - 0.5 * first.worth end)
    WaitFor('the place to be worth something again', ward.lifetime / 1000, function() return GetWorth() > worth - 0.2 * first.worth end)

    local remainingTime = endTime - HoN.GetGameTime()

    if remainingTime < walkingTime or remainingTime > walkingTime + 20000 then
        error('the place was worth something again ' .. remainingTime .. ' milliseconds before the end, and the way there takes ' .. walkingTime)
    end

    Expect('whether the ward still stands', Testing.GetEntityInfo(wardID) ~= nil, true)
    WaitFor('the ward to be gone', 60, function() return next(GetVision().GetStandingWards()) == nil end)
    Expect('whether the ward was there until its end', math.abs(HoN.GetGameTime() - endTime) < 2000, true)
    Expect('whether the place still has its worth', GetWorth() > worth - 0.2 * first.worth, true)
end

-- On A Map That Has Nothing But One Rune, Which Appears There When A Ward Sees The Place Already
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Place_That_Only_A_Ward_Sees_Is_Dark_Without_It()
    local rune = HoN.GetRuneSpots()[1]
    local sights = {}

    BeginAnew()
    LeaveOnly(sights)

    Expect('how many places there are on an empty map', #WaitForSurvey('sight'), 0)
    Expect('whether the team sees the place of the rune', HoN.CanSeePosition(rune.position), false)

    local wardID = PlaceWard('sight', rune.position)

    WaitFor('the ward to be noticed', 5, function() return next(GetVision().GetStandingWards()) ~= nil end)
    sights.runes = { rune }

    for _ = 1, 2 do
        Expect('how many places are worth another ward', #WaitForSurvey('sight'), 0)
    end

    Testing.Delete(wardID)

    local worth = WaitForSpots('sight')[1].worth

    Expect('whether the place was worth as much at once', worth > 0.8 * WaitForSurvey('sight')[1].worth, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Place_That_A_Tower_Sees_Is_Dark_Once_The_Tower_Has_Fallen_Beside_A_Ward()
    local rune = HoN.GetRuneSpots()[1]
    local typeName = object:GetTeam() == HoN.GetLegionTeam() and 'Building_LegionTower' or 'Building_HellbourneTower'

    BeginAnew()
    LeaveOnly { runes = { rune } }

    local towerID = Testing.SpawnUnit(typeName, -1, object:GetTeam(), rune.position.x + 300, rune.position.y)

    Expect('how many places are worth a ward beside the tower', #WaitForSurvey('sight'), 0)

    local wardID = PlaceWard('sight', rune.position)

    WaitForSurvey('sight')
    WaitForSurvey('sight')
    Testing.Delete(wardID)

    -- What A Ward Has Seen For Minutes Is Still Nothing That Only A Ward Sees
    Expect('how many places are worth a ward when the first one is gone', #WaitForSurvey('sight'), 0)

    wardID = PlaceWard('sight', rune.position)
    WaitFor('the next ward to be noticed', 5, function() return next(GetVision().GetStandingWards()) ~= nil end)
    Testing.Delete(towerID)
    WaitForSurvey('sight')
    WaitForSurvey('sight')
    Testing.Delete(wardID)

    local worth = WaitForSpots('sight')[1].worth

    Expect('whether the place was worth as much at once', worth > 0.8 * WaitForSurvey('sight')[1].worth, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Ward_Is_Told_Once_All_Items_Are_Read()
    local itemNames = {}

    WaitForSpots('sight')

    for _, kind in ipairs { 'sight', 'revelation' } do
        itemNames[kind] = GetVision().GetWard(kind).itemName
    end

    ReloadScripts()

    for _, kind in ipairs { 'sight', 'revelation' } do
        Expect('the first answer for ' .. kind, WaitFor('a ward of ' .. kind, surveyDuration, function() return GetVision().GetWard(kind) end).itemName, itemNames[kind])
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.First_List_Leaves_Out_What_The_Team_Sees()
    local rune, GetNeutralCamps = HoN.GetRuneSpots()[1], HoN.GetNeutralCamps

    -- Returns How Many Places There Are In The First List Of A Brain That Knows Nothing Yet
    local function CountFirstSpots()
        ReloadScripts()

        for _, team in ipairs { object:GetTeam(), GetEnemyTeam() } do
            for _, bot in ipairs(GetBots(team)) do
                Replace(bot.brain, 'Act', function() end)
            end
        end

        local formerSpots = GetVision().GetSpots('sight')

        WaitFor('the first list', surveyDuration, function() return GetVision().GetSpots('sight') ~= formerSpots end)

        return #GetVision().GetSpots('sight')
    end

    BeginAnew()
    LeaveOnly { runes = { rune } }
    Expect('whether a rune in the dark is worth a ward', CountFirstSpots() > 0, true)

    SpawnCreep(object:GetTeam(), 'Melee', rune.position)
    Expect('how many places are worth a ward for a rune that a creep sees', CountFirstSpots(), 0)

    -- The Brains That Were Read Meanwhile Know A Map Without Camps, And Would Go By That After The Check As Well
    HoN.GetNeutralCamps = GetNeutralCamps
    ReloadScripts()
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Rune_Counts_As_Long_As_Runes_Come_Before_The_Ward_Ends()
    local remainingTime

    BeginAnew()
    LeaveOnly { runes = { HoN.GetRuneSpots()[1] } }
    Replace(HoN, 'GetNextRuneTime', function() return remainingTime ~= nil and HoN.GetMatchTime() + remainingTime or nil end)

    local lifetime = GetVision().GetWard('sight').lifetime

    Expect('how many places are worth a ward when no rune will come any more', #WaitForSurvey('sight'), 0)

    remainingTime = 2 * lifetime
    Expect('how many places are worth a ward that is gone when the runes come', #WaitForSurvey('sight'), 0)

    remainingTime = lifetime / 2

    local worth = WaitForSurvey('sight')[1].worth

    remainingTime = 0
    Expect('whether the place is worth more shortly before the runes come', WaitForSurvey('sight')[1].worth > 1.5 * worth, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Bosses_Count_Once_The_Heroes_Are_Strong_Enough()
    BeginAnew()
    LeaveOnly { bosses = HoN.GetBossSpots() }
    Expect('how many places are worth a ward for heroes of the first level', #WaitForSurvey('sight'), 0)

    for _, team in ipairs { object:GetTeam(), GetEnemyTeam() } do
        Testing.LevelMax(GetHeroID(GetBots(team)[1]))
    end

    ForBothTeams(function(team)
        local spots = WaitForSurvey('sight')

        for _, boss in ipairs(HoN.GetBossSpots()) do
            local isWatched = false

            for _, spot in ipairs(spots) do
                isWatched = isWatched or See(spot.position, { boss.position })[1] or false
            end

            Expect('whether team ' .. team .. ' would watch the boss', isWatched, true)
        end
    end)
end

-- On A Map That Has Nothing But The Camp Next To Each Of The Two Bases
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Team_That_Is_Ahead_Looks_At_The_Camps_Of_The_Enemy()
    BeginAnew()

    local camps = GetNearestCamps()

    LeaveOnly { camps = { camps[object:GetTeam()], camps[GetEnemyTeam()] } }

    -- Returns For Each Team What The Places At Its Own Camp Bring, And At The One Of The Enemy
    local function GetWorths()
        local worths = {}

        ForBothTeams(function(team)
            worths[team] = { own = 0, enemy = 0 }

            for _, spot in ipairs(WaitForSurvey('sight')) do
                local side = GetNearerCamp(camps, spot.position) == team and 'own' or 'enemy'

                worths[team][side] = worths[team][side] + spot.worth
            end
        end)

        return worths[object:GetTeam()], worths[GetEnemyTeam()]
    end

    local before, enemyBefore = GetWorths()

    Testing.LevelMax(GetHeroID(object))

    local ahead, behind = GetWorths()

    Expect('whether the team that is ahead gets more for the camp of the enemy', ahead.enemy > before.enemy, true)
    Expect('whether it gets less for its own', ahead.own < before.own, true)
    Expect('whether the team that is behind gets less for the camp of the enemy', behind.enemy < enemyBefore.enemy, true)
    Expect('whether it gets more for its own', behind.own > enemyBefore.own, true)
end

-- On A Map That Has Nothing But The Camp Next To Each Of The Two Bases, Each Team Would Close The One Of The Other, So Each Has To Look For The Enemy's Ward In Its Own
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Revelation_Goes_Where_The_Enemy_Would_Put_Its_Wards()
    BeginAnew()

    local camps = GetNearestCamps()
    local sightSpots, revelationSpots = {}, {}

    LeaveOnly { camps = { camps[object:GetTeam()], camps[GetEnemyTeam()] } }

    ForBothTeams(function(team)
        sightSpots[team], revelationSpots[team] = WaitForSurvey('sight')[1], GetVision().GetSpots('revelation')[1]
        Expect('at whose camp team ' .. team .. ' puts its best ward', GetNearerCamp(camps, sightSpots[team].position) ~= team, true)
    end)

    for _, team in ipairs { object:GetTeam(), GetEnemyTeam() } do
        local enemyTeam = team == object:GetTeam() and GetEnemyTeam() or object:GetTeam()

        Expect('whether team ' .. team .. ' would reveal the best ward of the enemy', Vector3.Distance2D(revelationSpots[team].position, sightSpots[enemyTeam].position) <= GetVision().GetWard('revelation').revealRange, true)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainMagmusBot@5
function checks.Lane_Against_The_Invisible_Gets_Revelation()
    local hero = BeginAnew()
    local enemyBot = GetBots(GetEnemyTeam())[1]
    local enemy = HoN.GetTeamBotBrain().memory.GetEnemy(enemyBot:GetHeroUnit():GetTypeName())
    local revealRange = GetVision().GetWard('revelation').revealRange
    local laneName = object.map.GetLanes()[1]
    local meeting = object.map.GetCreepMeeting(laneName)

    -- Returns Whether One Of The Best Places Would Show Who Fights Where The Creeps Meet
    local function IsLaneShown(spots)
        for index = 1, math.min(3, #spots) do
            if Vector3.Distance2D(spots[index].position, meeting) <= revealRange then
                return true
            end
        end

        return false
    end

    Testing.SetPosition(GetHeroID(enemyBot), meeting.x, meeting.y)
    Testing.SetPosition(GetHeroID(object), meeting.x, meeting.y)
    WaitFor('the enemy to come into sight', 5, function() return object:CanSeeUnit(enemyBot:GetHeroUnit()) end)
    WaitForChange('the lane to get a ward of revelation', 'revelation', IsLaneShown)

    -- The Same Enemy Without The Ability That Hides It
    Replace(enemy, 'abilities', {})
    WaitForChange('the lane to need no ward of revelation', 'revelation', function(spots) return not IsLaneShown(spots) end)
    Expect('whether the hero is still there', hero:IsAlive(), true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Dearest_Frames_Of_Vision_Are_Cheaper_Than_Those_Of_A_Bot()
    local GetGameTime = HoN.GetGameTime
    local stepLength = object.attack.stepLength
    local Observe, Plan = object.brain.Observe, object.brain.Plan
    local time

    WaitFor('creeps of both teams to be at the hero', 240, function()
        local hero = object:GetHeroUnit()
        local hasOwn, hasEnemy = false, false

        for _, creep in pairs(hero:IsAlive() and HoN.GetUnitsInRadius(hero:GetPosition(), 800, creeps + alive) or {}) do
            hasOwn = hasOwn or creep:GetTeam() == object:GetTeam()
            hasEnemy = hasEnemy or creep:GetTeam() == GetEnemyTeam()
        end

        return hasOwn and hasEnemy
    end)

    Replace(HoN, 'GetGameTime', function() return time or GetGameTime() end)

    -- Nobody Else Thinks While It Is Measured, And Back On The Clock Of The Match, A Bot Would Find What It Has Seen To Be Yet To Come
    local function StopThinking()
        ForBothTeams(function(team)
            Replace(GetVision(), 'Update', function() end)

            for _, bot in ipairs(GetBots(team)) do
                Replace(bot.brain, 'Observe', function() end)
                Replace(bot.brain, 'Plan', function() end)
            end
        end)
    end

    -- The Clock Of The Match Server Stands Still For Several Frames, And Then Jumps
    local function WaitForClock()
        local formerTime = GetTime()

        while GetTime() == formerTime do
            coroutine.yield()
        end

        return GetTime()
    end

    -- Returns How Long The Dearest Of Several Spans Of Frames Takes; Each Is Played Between Two Jumps, With A Clock Of The Match That Goes On, And Is So Long That It Counts For More Than What The Match Server Does Besides
    local function Measure(Think, spanCount)
        local spanTime, spanLength, longest = GetGameTime(), 40, 0

        for _ = 1, spanCount do
            local startTime = WaitForClock()

            for frame = 1, spanLength do
                time = spanTime + frame * stepLength
                Think()
            end

            time, spanTime = nil, spanTime + spanLength * stepLength
            longest = math.max(longest, WaitForClock() - startTime)
        end

        return longest
    end

    StopThinking()

    local botDuration = Measure(function()
        Observe()
        Plan()
    end, 20)

    -- A Brain That Knows Nothing Yet Reads The Shops, Looks For The Bases, And Compares All Places For The First Time, And Then All Of Them Once More
    ReloadScripts()

    local vision, Update = GetVision(), GetVision().Update

    StopThinking()

    local visionDuration = Measure(Update, 50)

    Expect('whether there are places for wards by then', #vision.GetSpots('sight') > 0, true)

    -- The Team's Brain Would Wait For The Time That Has Only Gone By On The Other Clock
    ReloadScripts()

    Echo(('Vision: the dearest frames took %d, and those of a bot %d'):format(visionDuration, botDuration))

    if visionDuration >= botDuration then
        error('the dearest frames of the places for wards take ' .. visionDuration .. ', and those of a bot ' .. botDuration)
    end
end
