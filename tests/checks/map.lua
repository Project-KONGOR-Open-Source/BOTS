-- Checks Of The Brain's Picture Of The Map, And Of How The Bots Of A Team Share Its Lanes

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, ReplaceSetting, ClearMap, ResetHeroes = checking.Expect, checking.WaitFor, checking.Replace, checking.ReplaceSetting, checking.ClearMap, checking.ResetHeroes
local GetBots, GetEnemyTeam, GetHeroID, ReloadScripts = checking.GetBots, checking.GetEnemyTeam, checking.GetHeroID, checking.ReloadScripts

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, buildings, alive = 0x01, 0x02, 0x20

-- How Far A Forecast May Be Off
local tolerance = 300

local function GetEverything(mask)
    return HoN.GetUnitsInRadius(Vector3.Create(), math.huge, mask + alive)
end

local function ExpectWithin(what, distance, limit)
    if distance > limit then
        error(what .. ': expected at most ' .. limit .. ', got ' .. distance, 2)
    end
end

-- Has A Bot Of Each Team Look In Every Frame, As Part Of Its Own Thinking, Where The Creeps Meet; Returns A Table For Each Of The Two, With The Position By Lane
local function WatchMeetings()
    local watched = {}

    for _, team in ipairs { object:GetTeam(), GetEnemyTeam() } do
        local bot = GetBots(team)[1]
        local Plan = bot.brain.Plan
        local meetings = {}

        Replace(bot.brain, 'Plan', function()
            Plan()

            for _, lane in ipairs(bot.map.GetLanes()) do
                meetings[lane] = bot.map.GetCreepMeeting(lane)
            end
        end)

        table.insert(watched, meetings)
    end

    coroutine.yield()
    coroutine.yield()

    return watched
end

-- Returns A Function That Says Where Creeps Of The Two Teams Attack Each Other At The Moment, With A List Of Places For Each Lane; It Has To Be Called In Every Frame, Since It Knows The Lane Of A Creep From The Spawner That It Came From
local function MakeFightFinder()
    local lanes = {}

    return function()
        local fights = {}
        local creeps = GetEverything(units)

        for uniqueID, creep in pairs(creeps) do
            if creep:GetTeam() == object:GetTeam() and lanes[uniqueID] == nil then
                local nearest = math.huge

                for _, spawner in ipairs(HoN.GetCreepSpawners()) do
                    local distance = Vector3.Distance2D(spawner.position, creep:GetPosition())

                    if spawner.team == object:GetTeam() and distance < nearest then
                        nearest = distance
                        lanes[uniqueID] = spawner.lane
                    end
                end
            end
        end

        for uniqueID, creep in pairs(creeps) do
            local target = creep:GetAttackTarget()

            if target ~= nil and target:GetTeam() ~= creep:GetTeam() then
                local lane = lanes[uniqueID] or lanes[target:GetUniqueID()]

                if lane ~= nil and target:GetPosition() ~= nil and not target:IsBuilding() then
                    fights[lane] = fights[lane] or {}
                    table.insert(fights[lane], (creep:GetPosition() + target:GetPosition()) / 2)
                end
            end
        end

        return fights
    end
end

local function FindBase(team)
    for _, building in pairs(GetEverything(buildings)) do
        if building:IsBase() and building:GetTeam() == team then
            return building:GetPosition()
        end
    end
end

-- Returns The Tower Of A Team That Stands Farthest Out On A Lane, And How Far Along The Lane It Is, Seen From The Bot's Own End
local function FindOutermostTower(team, lane)
    local map = object.map
    local isOwn = team == object:GetTeam()
    local outermost, outermostDistance

    for _, building in pairs(GetEverything(buildings)) do
        if building:IsTower() and building:GetTeam() == team then
            local distance = map.GetLaneDistance(lane, building:GetPosition())

            if Vector3.Distance2D(map.GetLanePosition(lane, distance), building:GetPosition()) < 500 and (outermost == nil or (distance > outermostDistance) == isOwn) then
                outermost, outermostDistance = building, distance
            end
        end
    end

    return outermost, outermostDistance
end

-- Returns The Number By Which "Testing" Knows The Unit That Stands At A Position
local function FindEntityID(position)
    for _, entity in pairs(Testing.GetWorldEntityList()) do
        local place = Testing.GetEntityInfo(entity.entityID).position

        if Vector3.Distance2D(Vector3.Create(place.x, place.y), position) < 1 then
            return entity.entityID
        end
    end
end

-- Returns The Creeps Of A Team That Walk On The Lanes, Whether Or Not The Bot's Team Sees Them, Each With The Number By Which "Testing" Knows It
local function GetLaneCreeps(team)
    local typeName = team == HoN.GetLegionTeam() and 'Creep_Legion' or 'Creep_Hellbourne'
    local creeps = {}

    for _, entity in pairs(Testing.GetWorldEntityList()) do
        local information = Testing.GetEntityInfo(entity.entityID)

        if information.typeName:find(typeName, 1, true) and information.health.health > 0 then
            table.insert(creeps, { entityID = entity.entityID, position = Vector3.Create(information.position.x, information.position.y) })
        end
    end

    return creeps
end

-- Returns How Far The Foremost Creep Of A Team Has Come On A Lane, Seen From A Bot's Own End, And Where It Is
local function FindFront(bot, team, lane)
    local map = bot.map
    local isOwn = team == bot:GetTeam()
    local front, position

    for _, creep in ipairs(GetLaneCreeps(team)) do
        local distance = map.GetLaneDistance(lane, creep.position)

        if Vector3.Distance2D(map.GetLanePosition(lane, distance), creep.position) < 500 and (front == nil or (distance > front) == isOwn) then
            front, position = distance, creep.position
        end
    end

    return front, position
end

-- Waits Until A Bot Has Looked At The Creeps As They Are Now; The Game Works Out Only Now And Then What A Team Sees, And For As Long After That, A Bot May Use An Older Look
local function WaitForNextLook()
    local deadline = HoN.GetGameTime() + Cvar.GetCvar('g_fogofwarUpdateTime'):GetNumber() + 500

    WaitFor('the bot to look at the creeps again', 5, function() return HoN.GetGameTime() > deadline end)
end

-- Waits Until There Is Nearly A Whole Interval Before The Next Wave
local function WaitForWaveToLeave()
    WaitFor('a wave to leave', 180, function()
        return HoN.GetMatchTime() > 0 and HoN.GetTimeUntilCreepWaveSpawn() * 1000 > HoN.GetCreepWaveSpawnInterval() - 1000
    end)
end

-- Lets The Creeps Of The Enemy Come Into The Bot's Own Base By A Lane, With All Heroes At Home, And Returns A Place In It Of Which The Team Sees No More Than The Edge
local function OpenOwnBase(lane)
    local map, enemyMap = object.map, GetBots(GetEnemyTeam())[1].map
    local place = enemyMap.GetLanePosition(lane, enemyMap.GetLaneDistance(lane, map.GetLanePosition(lane, 0)) + 200)

    ResetHeroes()

    -- Creeps Come Into The Base Only By A Lane On Which No Tower Is Left, And Nothing In It Goes Out Of Sight As Long As The Buildings Around Stand
    for _, building in pairs(GetEverything(buildings)) do
        local position = building:GetPosition()
        local isOnLane = building:IsTower() and Vector3.Distance2D(map.GetLanePosition(lane, map.GetLaneDistance(lane, position)), position) < 500

        if building:GetTeam() == object:GetTeam() and not building:IsBase() and (isOnLane or Vector3.Distance2D(position, place) < 2500) then
            Testing.Kill(FindEntityID(position))
        end
    end

    -- Until The Next Frame, The Towers Still Stand, And A Creep That The Bot Saw In The Base Now Would Have Come By Another Lane
    coroutine.yield()

    return place
end

-- Puts A Creep Of The Enemy Somewhere, And Returns It Once The Bot Sees It, With The Number By Which "Testing" Knows It
local function SpawnEnemyCreep(position)
    local creepID = Testing.SpawnUnit('Creep_HellbourneMelee', -1, GetEnemyTeam(), position.x, position.y)

    local creep = WaitFor('the creep to come into sight', 5, function()
        for _, unit in pairs(HoN.GetUnitsInRadius(position, 100, units + alive)) do
            if unit:GetTeam() == GetEnemyTeam() then
                return unit
            end
        end
    end)

    return creep, creepID
end

local function ExpectNoEnemyCreepInSight(lane)
    local map = object.map

    for _, creep in pairs(GetEverything(units)) do
        if creep:GetTeam() == GetEnemyTeam() then
            local position = creep:GetPosition()
            local offset = Vector3.Distance2D(map.GetLanePosition(lane, map.GetLaneDistance(lane, position)), position)

            Expect('whether a creep of the enemy is in sight on ' .. lane, offset < 500, false)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
-- Match: map:caldavar_old mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:midwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
-- Match: map:riftwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Lane_Runs_From_Base_To_Base()
    local bot, enemy = GetBots(object:GetTeam())[1], GetBots(GetEnemyTeam())[1]
    local laneCount = 0

    for _, spawner in ipairs(HoN.GetCreepSpawners()) do
        local owner = spawner.team == bot:GetTeam() and bot or enemy
        local ownBase, otherBase = FindBase(owner:GetTeam()), FindBase(owner == bot and enemy:GetTeam() or bot:GetTeam())
        local width = Vector3.Distance2D(ownBase, otherBase)
        local name = 'the lane "' .. spawner.lane .. '" of team ' .. spawner.team

        ExpectWithin('how far ' .. name .. ' begins from its spawner', Vector3.Distance2D(owner.map.GetLanePosition(spawner.lane, 0), spawner.position), 1)
        Expect('the distance of the spawner on ' .. name, owner.map.GetLaneDistance(spawner.lane, spawner.position), 0)
        ExpectWithin('how far ' .. name .. ' ends from the other base', Vector3.Distance2D(owner.map.GetLanePosition(spawner.lane, math.huge), otherBase), width / 5)
        laneCount = laneCount + 1
    end

    Expect('the number of lanes, counted once for each team', #bot.map.GetLanes() + #enemy.map.GetLanes(), laneCount)
    Expect('whether there is a lane', laneCount > 0, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
-- Match: map:caldavar_old mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:midwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
-- Match: map:riftwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Distance_And_Position_Agree()
    local step = 100

    for _, team in ipairs { object:GetTeam(), GetEnemyTeam() } do
        local map = GetBots(team)[1].map

        for _, lane in ipairs(map.GetLanes()) do
            local length = map.GetLaneDistance(lane, map.GetLanePosition(lane, math.huge))
            local previous = map.GetLanePosition(lane, -step)

            Expect('the distance of a position before the beginning of ' .. lane, map.GetLaneDistance(lane, previous), 0)
            Expect('whether ' .. lane .. ' is longer than a few steps', length > step * 10, true)

            for distance = 0, length, step do
                local position = map.GetLanePosition(lane, distance)
                local beside = position + Vector3.Create(step, -step)

                ExpectWithin('how far off the distance is at ' .. distance .. ' on ' .. lane, math.abs(map.GetLaneDistance(lane, position) - distance), 1)
                ExpectWithin('the step to ' .. distance .. ' on ' .. lane, Vector3.Distance2D(position, previous), step + 1)

                -- The Nearest Point Of The Lane Is At Most As Far Away As The One That The Position Was Made From
                ExpectWithin('the way back to ' .. lane .. ' at ' .. distance, Vector3.Distance2D(map.GetLanePosition(lane, map.GetLaneDistance(lane, beside)), beside), step * math.sqrt(2) + 1)
                previous = position
            end
        end
    end
end

-- The Forecast Is Compared Along The Lane, Where A Bot Walks, And Not Sideways: The Two Teams' Creeps Walk Lines That Are Some Way Apart On Some Maps
-- Match From Its Beginning: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
-- Match From Its Beginning: map:caldavar_old mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
-- Match From Its Beginning: map:midwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
-- Match From Its Beginning: map:riftwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Creeps_Meet_Where_Forecast()
    Expect('the time of the match, before the first wave', HoN.GetMatchTime(), 0)
    ResetHeroes()

    -- Creeps Do Not Leave Exactly At Their Spawner, And Walk Beside Their Line In A Bend; This Is How Far That Moves The Meeting, And A Margin
    local walkingTolerance = 100

    -- The Same For The Place Where The Waves Meet, Together With What The Straight Way Between Two Creeps Leaves Out Of A Bend
    local meetingTolerance = 150

    local watched = WatchMeetings()
    local FindFights = MakeFightFinder()
    local lanes = object.map.GetLanes()
    local forecasts, hasMet = { {}, {} }, {}
    local bots = { GetBots(object:GetTeam())[1], GetBots(GetEnemyTeam())[1] }
    local metCount = 0

    for index, meetings in ipairs(watched) do
        for _, lane in ipairs(lanes) do
            forecasts[index][lane] = meetings[lane]
        end
    end

    WaitFor('the first wave to meet on every lane', 180, function()
        local fights = FindFights()

        for _, lane in ipairs(lanes) do
            local fight = fights[lane]

            if not hasMet[lane] then
                for index, meetings in ipairs(watched) do
                    local bot = bots[index]
                    local name = ' of team ' .. index .. ' on ' .. lane

                    ExpectWithin('how far the meeting' .. name .. ' has moved while the creeps walked', Vector3.Distance2D(meetings[lane], forecasts[index][lane]), walkingTolerance)

                    -- Any Creep Of A Wave Can Be The First To Strike, Also One At Its Back, So The Waves Meet Halfway Between Their Foremost Creeps, And Not Where The First Fight Is
                    if fight ~= nil then
                        local front, position = FindFront(bot, bot:GetTeam(), lane)
                        local _, enemyPosition = FindFront(bots[3 - index], bots[3 - index]:GetTeam(), lane)

                        Expect('whether both teams have a creep near ' .. lane .. ' when the waves meet', position ~= nil and enemyPosition ~= nil, true)

                        local meetingDistance = front + Vector3.Distance2D(position, enemyPosition) / 2

                        ExpectWithin('how far along the lane the forecast' .. name .. ' was from where the waves met', math.abs(bot.map.GetLaneDistance(lane, forecasts[index][lane]) - meetingDistance), meetingTolerance)
                    end
                end
            end

            if not hasMet[lane] and fight ~= nil then
                hasMet[lane] = true
                metCount = metCount + 1
            end
        end

        return metCount == #lanes
    end)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
-- Match: map:caldavar_old mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:midwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
-- Match: map:riftwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Creeps_Meet_Where_They_Fight()
    ResetHeroes()

    local watched = WatchMeetings()
    local FindFights = MakeFightFinder()
    local lookCount, nearCount = 0, 0

    WaitFor('the creeps to meet', 180, function() return next(FindFights()) end)

    -- Without Creeps Of The Enemy In Their Way, Those Of The Bot's Own Team Walk On, And Meet The Next Wave Far From The Middle Of The Lane
    for _, creep in ipairs(GetLaneCreeps(GetEnemyTeam())) do
        Testing.Kill(creep.entityID)
    end

    WaitFor('the fight to end', 5, function() return next(FindFights()) == nil end)
    WaitFor('the creeps to meet again', 120, function() return next(FindFights()) end)

    local deadline = HoN.GetGameTime() + 10000

    WaitFor('ten seconds of fighting', 60, function()
        for lane, places in pairs(FindFights()) do
            for _, meetings in ipairs(watched) do
                local nearest = math.huge

                for _, place in ipairs(places) do
                    nearest = math.min(nearest, Vector3.Distance2D(meetings[lane], place))
                end

                lookCount = lookCount + 1
                nearCount = nearCount + (nearest <= tolerance and 1 or 0)
            end
        end

        return HoN.GetGameTime() > deadline
    end)

    -- When The Last Creep Of A Wave Gets Its Last Blow, The Next Meeting Is Somewhere Else Already
    Expect('whether the meeting was at a fight in nine of ten looks, with ' .. nearCount .. ' of ' .. lookCount, nearCount >= lookCount * 0.9, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
-- Match: map:caldavar_old mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:midwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
-- Match: map:riftwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Meeting_Lies_On_The_Own_Lane()
    local function ExpectOnLanes(situation, watched)
        for index, meetings in ipairs(watched) do
            local map = GetBots(index == 1 and object:GetTeam() or GetEnemyTeam())[1].map

            for lane, meeting in pairs(meetings) do
                ExpectWithin('how far beside ' .. lane .. ' team ' .. index .. ' expects the meeting ' .. situation, Vector3.Distance2D(meeting, map.GetLanePosition(lane, map.GetLaneDistance(lane, meeting))), 1)
            end
        end
    end

    ResetHeroes()

    local watched = WatchMeetings()

    WaitFor('the creeps to meet', 180, function() return next(MakeFightFinder()()) end)
    WaitForNextLook()
    ExpectOnLanes('while creeps fight', watched)

    -- Creeps Of The Next Wave Would Be Seen Before The Scripts Are Read Again
    WaitForWaveToLeave()
    Testing.KillCreeps()
    WaitForNextLook()
    ExpectOnLanes('of the next waves', watched)

    ReloadScripts()
    ExpectOnLanes('before any creep was seen', WatchMeetings())
end

-- Match: map:riftwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_Lost_From_Sight_Is_Not_Forgotten()
    local map = object.map
    local lane = map.GetLanes()[1]
    local length = map.GetLaneDistance(lane, GetBots(GetEnemyTeam())[1].map.GetLanePosition(lane, 0))
    local front, back = map.GetLanePosition(lane, length * 0.65), map.GetLanePosition(lane, length * 0.3)

    ResetHeroes()

    -- Goes By No Creeps But These, Of Which The Enemy's Stands Where No Wave Of This Time Could Be
    WaitFor('the next wave to be near', 180, function() return HoN.GetTimeUntilCreepWaveSpawn() < 1 end)
    Testing.KillCreeps()
    Testing.SpawnUnit('Creep_HellbourneMelee', -1, GetEnemyTeam(), front.x, front.y)

    local scout = Testing.SpawnUnit('Creep_LegionMelee', -1, object:GetTeam(), front.x, front.y)

    WaitForNextLook()
    Testing.Kill(scout)
    Testing.SpawnUnit('Creep_LegionMelee', -1, object:GetTeam(), back.x, back.y)

    -- A Fallen Creep Still Sees For A Moment
    WaitFor('the sight of the fallen creep to fade', 10, function() return not HoN.CanSeePosition(front) end)
    WaitForNextLook()
    ExpectNoEnemyCreepInSight(lane)
    ExpectWithin('how far off the forecast is', math.abs(map.GetLaneDistance(lane, map.GetCreepMeeting(lane)) - length * (0.65 + 0.3) / 2), tolerance)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Creep_That_Was_Seen_To_Die_Is_Not_Met()
    local map = object.map
    local lane = 'middle'
    local length = map.GetLaneDistance(lane, GetBots(GetEnemyTeam())[1].map.GetLanePosition(lane, 0))
    local own, enemy = map.GetLanePosition(lane, length * 0.5 - 200), map.GetLanePosition(lane, length * 0.5 + 200)
    local meetings = {}

    ResetHeroes()
    WaitFor('the match to be old enough', 180, function() return HoN.GetMatchTime() > HoN.GetCreepWaveSpawnInterval() * 2 end)
    WaitFor('the next wave to be near', 60, function() return HoN.GetTimeUntilCreepWaveSpawn() < 1 end)
    Testing.KillCreeps()

    -- The Next Wave Stays Where It Is
    Replace(HoN, 'GetTimeUntilCreepWaveSpawn', function() return HoN.GetCreepWaveSpawnInterval() / 1000 - 3 end)

    local ownID = Testing.SpawnUnit('Creep_LegionMelee', -1, object:GetTeam(), own.x, own.y)
    local enemyID = Testing.SpawnUnit('Creep_HellbourneMelee', -1, GetEnemyTeam(), enemy.x, enemy.y)

    Testing.OrderHold(ownID)
    Testing.OrderHold(enemyID)
    WaitForNextLook()
    WaitForNextLook()
    ExpectWithin('how far from the two creeps they meet', math.abs(map.GetLaneDistance(lane, map.GetCreepMeeting(lane)) - length * 0.5), tolerance)
    Testing.Kill(enemyID)

    for index = 1, 12 do
        WaitForNextLook()
        meetings[index] = map.GetLaneDistance(lane, map.GetCreepMeeting(lane))
    end

    ExpectNoEnemyCreepInSight(lane)
    Expect('whether the own creep meets the next wave farther away', meetings[12] > length * 0.5 + 2 * tolerance, true)
    ExpectWithin('how far from there the meeting is right after the death', math.abs(meetings[1] - meetings[12]), tolerance)
    Testing.Delete(ownID)
end

-- Match: map:riftwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Unseen_Creeps_Are_Met_Where_Forecast()
    local map = object.map
    local lane = map.GetLanes()[1]
    local length = map.GetLaneDistance(lane, GetBots(GetEnemyTeam())[1].map.GetLanePosition(lane, 0))

    ResetHeroes()

    -- With The Creeps Of The Wave Before Out Of The Way, The Next Wave Of The Enemy Comes Without Being Seen, While A Creep Of The Bot's Own Team Stands Far Out On The Lane
    WaitFor('the next wave to be near', 180, function() return HoN.GetTimeUntilCreepWaveSpawn() < 1 end)
    Testing.KillCreeps()
    WaitFor('the next wave to be under way', 60, function() return HoN.GetTimeUntilCreepWaveSpawn() * 1000 < HoN.GetCreepWaveSpawnInterval() - 3000 and HoN.GetTimeUntilCreepWaveSpawn() > 1 end)

    local outpost = map.GetLanePosition(lane, length * 0.65)

    Testing.SpawnUnit('Creep_LegionMelee', -1, object:GetTeam(), outpost.x, outpost.y)
    WaitForNextLook()
    ExpectNoEnemyCreepInSight(lane)

    local expected = (length * 0.65 + FindFront(object, GetEnemyTeam(), lane)) / 2

    ExpectWithin('how far off the forecast is', math.abs(map.GetLaneDistance(lane, map.GetCreepMeeting(lane)) - expected), tolerance)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
-- Match: map:caldavar_old mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:midwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
-- Match: map:riftwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Unseen_Creeps_Are_Expected_On_Their_Own_Line()
    local interval = HoN.GetCreepWaveSpawnInterval()
    local gap = 100
    local untilNextWave

    -- No Creep Can Have Walked For Longer Than The Match Lasts, And Here They Walk The Whole Lane
    WaitFor('the match to be old enough', 180, function() return HoN.GetMatchTime() > interval * 3 end)
    WaitForWaveToLeave()
    Testing.KillCreeps()

    -- What The Team Remembers Of Creeps That It Has Seen Would Count As Well
    ReloadScripts()
    ResetHeroes()

    local map, enemyMap = object.map, GetBots(GetEnemyTeam())[1].map

    -- In Sight Of The Bot's Own Creeps And Towers, It Would Hardly Ever Come To A Guess
    Replace(HoN, 'CanSeePosition', function() return false end)
    Replace(HoN, 'GetTimeUntilCreepWaveSpawn', function() return untilNextWave end)

    -- Returns How Far Along The Lane Creeps Of The Enemy Are That Have Walked This Far
    local function ConvertWalkedDistance(lane, walkedDistance)
        return map.GetLaneDistance(lane, enemyMap.GetLanePosition(lane, walkedDistance))
    end

    local function ExpectMeeting(what, lane, expected)
        WaitForNextLook()
        ExpectWithin('how far off the forecast on ' .. lane .. ' is ' .. what, math.abs(map.GetLaneDistance(lane, map.GetCreepMeeting(lane)) - expected), gap / 2)
    end

    for _, lane in ipairs(map.GetLanes()) do
        for _, share in ipairs { 0.3, 0.7 } do
            local place = map.GetLanePosition(lane, ConvertWalkedDistance(lane, 0) * share)

            Testing.SpawnUnit('Creep_LegionMelee', -1, object:GetTeam(), place.x, place.y)

            local creep = WaitFor('the own creep on ' .. lane, 5, function() return select(2, next(HoN.GetUnitsInRadius(place, gap, units + alive))) end)
            local own, creepSpeed = map.GetLaneDistance(lane, creep:GetPosition()), creep:GetMoveSpeed()
            local waveDistance = creepSpeed * interval / 1000
            local walkedDistance, restOfWay = 0, 0

            while ConvertWalkedDistance(lane, walkedDistance + 10) > own + gap do
                walkedDistance = walkedDistance + 10
            end

            while ConvertWalkedDistance(lane, walkedDistance + restOfWay) > own + restOfWay do
                restOfWay = restOfWay + 10
            end

            untilNextWave = (math.ceil(walkedDistance / waveDistance) * waveDistance - walkedDistance) / creepSpeed
            ExpectMeeting('with an own creep at ' .. share .. ' of the way', lane, own + restOfWay)
            Testing.KillCreeps()
            coroutine.yield()
        end

        untilNextWave = interval / 1000 / 2
        ExpectMeeting('when the creeps have come to the end of their way', lane, ConvertWalkedDistance(lane, math.huge))
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Creeps_Are_Met_No_Farther_Back_Than_The_Own_Tower()
    local map = object.map
    local tower, towerDistance = FindOutermostTower(object:GetTeam(), 'middle')
    local inFront = map.GetLanePosition('middle', towerDistance + 500)

    ResetHeroes()
    WaitForWaveToLeave()
    Testing.KillCreeps()
    Testing.SpawnUnit('Creep_HellbourneMelee', -1, GetEnemyTeam(), inFront.x, inFront.y)
    WaitForNextLook()
    ExpectWithin('how far the meeting is from the tower', Vector3.Distance2D(map.GetCreepMeeting('middle'), tower:GetPosition()), tolerance)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Creeps_Are_Met_No_Farther_Out_Than_The_Enemy_Tower()
    local map = object.map
    local tower, towerDistance = FindOutermostTower(GetEnemyTeam(), 'middle')
    local inFront = map.GetLanePosition('middle', towerDistance - 500)

    ResetHeroes()
    WaitForWaveToLeave()
    Testing.KillCreeps()
    Testing.SpawnUnit('Creep_LegionMelee', -1, object:GetTeam(), inFront.x, inFront.y)
    WaitForNextLook()
    ExpectWithin('how far the meeting is from the tower', Vector3.Distance2D(map.GetCreepMeeting('middle'), tower:GetPosition()), tolerance)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Wave_That_Is_Due_Leaves_The_Forecast_As_It_Is()
    local map = object.map
    local spawner = map.GetLanePosition('middle', 0)
    local untilNextWave

    -- A Wave That Leaves Between Two Looks At The Creeps Moves The Meeting, So The Check Begins Just After One Has Left, With A Whole Interval In Hand
    WaitForWaveToLeave()

    -- Creeps That The Team Remembers Would Walk On, And Move The Meeting When They Are Forgotten
    Testing.KillCreeps()
    ReloadScripts()
    ResetHeroes()

    -- The Next Wave Counts Only Once The Team Has Seen How Fast Creeps Walk
    Testing.SpawnUnit('Creep_LegionMelee', -1, object:GetTeam(), spawner.x, spawner.y)
    WaitForNextLook()
    Testing.KillCreeps()
    Replace(HoN, 'GetTimeUntilCreepWaveSpawn', function() return untilNextWave end)

    local function GetMeetings(answer)
        local meetings = {}

        untilNextWave = answer
        WaitForNextLook()

        for _, lane in ipairs(map.GetLanes()) do
            meetings[lane] = map.GetCreepMeeting(lane)
        end

        return meetings
    end

    local interval = HoN.GetCreepWaveSpawnInterval() / 1000

    -- What The Game Answers While A Wave Is Due That Leaves At Any Moment, And What It Makes Of A Whole Interval, Since It Rounds
    for answer, meant in pairs { [0] = 0.05, [interval * 1.0000001] = interval } do
        local expected = GetMeetings(meant)

        for lane, meeting in pairs(GetMeetings(answer)) do
            ExpectWithin('how far the answer ' .. answer .. ' has moved the meeting on ' .. lane, Vector3.Distance2D(meeting, expected[lane]), tolerance)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Team_Looks_At_Its_Creeps_Once_For_All_Its_Bots()
    local GetUnitsInRadius = HoN.GetUnitsInRadius
    local lane = object.map.GetLanes()[1]
    local lookCounts, answers = {}, {}
    local mostAnswers, askedTeam = 0, nil

    -- Only The Brain Of A Team Looks At The Creeps, Whether It Wants To Know Something Itself Or A Bot Asks It
    for _, bot in ipairs { GetBots(GetEnemyTeam())[1], object } do
        checking.ThinkAs(bot)

        local teamMap, team = HoN.GetTeamBotBrain().map, bot:GetTeam()

        for _, name in ipairs { 'GetCreeps', 'GetCreepMeeting', 'FindCreepMeeting' } do
            local Ask = teamMap[name]

            Replace(teamMap, name, function(...)
                askedTeam = team

                return Ask(...)
            end)
        end
    end

    Replace(HoN, 'GetUnitsInRadius', function(position, radius, mask)
        if radius == math.huge and mask == units + alive then
            lookCounts[askedTeam] = (lookCounts[askedTeam] or 0) + 1
        end

        return GetUnitsInRadius(position, radius, mask)
    end)

    for _, bot in ipairs(GetBots(object:GetTeam())) do
        local Plan = bot.brain.Plan

        Replace(bot.brain, 'Plan', function()
            local time = HoN.GetGameTime()

            Plan()
            answers[time] = answers[time] or {}
            table.insert(answers[time], bot.map.GetCreepMeeting(lane))
        end)
    end

    local start = HoN.GetGameTime()

    WaitFor('two seconds of the match', 5, function() return HoN.GetGameTime() >= start + 2000 end)

    for _, meetings in pairs(answers) do
        mostAnswers = math.max(mostAnswers, #meetings)

        for _, meeting in ipairs(meetings) do
            ExpectWithin('how far apart the answers of two bots in one frame are', Vector3.Distance2D(meeting, meetings[1]), 0)
        end
    end

    Expect('the number of bots that know where the creeps meet', mostAnswers, #GetBots(object:GetTeam()))

    -- However Many Bots A Team Has
    Expect('whether a team with one bot looks as often as one with five, with ' .. lookCounts[GetEnemyTeam()] .. ' and ' .. lookCounts[object:GetTeam()] .. ' looks', math.abs(lookCounts[object:GetTeam()] - lookCounts[GetEnemyTeam()]) <= 1, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
-- Match: map:riftwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Creeps_That_Have_Passed_Each_Other_Do_Not_Meet()
    local map = object.map
    local lane = map.GetLanes()[1]
    local length = map.GetLaneDistance(lane, map.GetLanePosition(lane, math.huge))
    local own, enemy = map.GetLanePosition(lane, length * 0.6), map.GetLanePosition(lane, tolerance / 2)

    ResetHeroes()
    WaitForWaveToLeave()
    Testing.KillCreeps()
    Testing.SpawnUnit('Creep_LegionMelee', -1, object:GetTeam(), own.x, own.y)
    Testing.SpawnUnit('Creep_HellbourneMelee', -1, GetEnemyTeam(), enemy.x, enemy.y)
    WaitForNextLook()
    ExpectWithin('how far the meeting is from the creep in front of the base', Vector3.Distance2D(map.GetCreepMeeting(lane), enemy), tolerance)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
-- Match: map:riftwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Creeps_Are_Met_No_Farther_Out_Than_The_Enemy_Spawner()
    local map = object.map
    local lane = map.GetLanes()[1]
    local spawnerDistance = map.GetLaneDistance(lane, GetBots(GetEnemyTeam())[1].map.GetLanePosition(lane, 0))
    local own = map.GetLanePosition(lane, spawnerDistance - tolerance / 2)

    ResetHeroes()

    -- The Next Wave Of The Enemy Leaves From Its Spawner, However Long That Takes
    WaitForWaveToLeave()
    Testing.KillCreeps()
    Testing.SpawnUnit('Creep_LegionMelee', -1, object:GetTeam(), own.x, own.y)
    WaitForNextLook()
    ExpectWithin('how far the meeting is from the spawner, along the lane', math.abs(map.GetLaneDistance(lane, map.GetCreepMeeting(lane)) - spawnerDistance), tolerance / 2)
end

-- Match At Its End: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
-- Match At Its End: map:riftwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_In_A_Base_Counts_Only_For_Its_Own_Lane()
    local map = object.map
    local maps = { [object:GetTeam()] = map, [GetEnemyTeam()] = GetBots(GetEnemyTeam())[1].map }
    local lanes = map.GetLanes()
    local openLane, closedLane = lanes[1], lanes[#lanes]

    -- A Wave That Leaves Meanwhile Would Be Met As Well, And So Would The Creeps That The Team Remembers
    ClearMap()
    ReloadScripts()
    ResetHeroes()

    -- Creeps Can Come Into A Base By This Lane, Since None Of The Towers That Stand On It In Front Of The Bases Is Left
    for _, building in pairs(GetEverything(buildings)) do
        local distance = maps[building:GetTeam()] ~= nil and maps[building:GetTeam()].GetLaneDistance(openLane, building:GetPosition()) or 0

        if building:IsTower() and distance > 0 and Vector3.Distance2D(maps[building:GetTeam()].GetLanePosition(openLane, distance), building:GetPosition()) < 500 then
            Testing.Kill(FindEntityID(building:GetPosition()))
        end
    end

    -- Until The Next Frame, The Towers Still Stand, And A Creep That A Bot Saw In A Base Now Would Have Come By Another Lane
    coroutine.yield()

    -- Has A Creep Stand This Far From The End Of The Way That The Creeps Of Its Team Walk On A Lane, While Creeps Of Both Teams Stand Opposite Each Other On Every Other Lane
    local function CheckPlace(team, lane, back, beside, wasSeenBefore)
        local walkerMap = maps[team]
        local length = walkerMap.GetLaneDistance(lane, walkerMap.GetLanePosition(lane, math.huge))
        -- Beside The Line, As Creeps Stand That Attack A Building, And Where The Line Of Another Lane May Be Nearer
        local place = walkerMap.GetLanePosition(lane, length - back) + Vector3.Create(beside, -beside)
        local start = wasSeenBefore and walkerMap.GetLanePosition(lane, length / 2) or place
        local name = 'with a creep of team ' .. team .. ' on ' .. lane .. ', ' .. back .. ' from the end of its way and ' .. beside .. ' beside it'
        local fights = {}

        Testing.KillCreeps()

        for _, otherLane in ipairs(lanes) do
            if otherLane ~= lane then
                local distance = map.GetLaneDistance(otherLane, map.GetLanePosition(otherLane, math.huge)) * 0.45
                local own, enemy = map.GetLanePosition(otherLane, distance - 100), map.GetLanePosition(otherLane, distance + 100)

                Testing.SpawnUnit('Creep_LegionMelee', -1, object:GetTeam(), own.x, own.y)
                Testing.SpawnUnit('Creep_HellbourneMelee', -1, GetEnemyTeam(), enemy.x, enemy.y)
                fights[otherLane] = map.GetLanePosition(otherLane, distance)
            end
        end

        local creep = Testing.SpawnUnit(team == HoN.GetLegionTeam() and 'Creep_LegionMelee' or 'Creep_HellbourneMelee', -1, team, start.x, start.y)

        if wasSeenBefore then
            -- The Bot's Team Sees A Creep Of The Enemy Only Next To One Of Its Own
            Testing.SpawnUnit('Creep_LegionMelee', -1, object:GetTeam(), start.x, start.y)
            WaitForNextLook()
            Testing.SetPosition(creep, place.x, place.y)
        end

        WaitForNextLook()
        ExpectWithin('how far the meeting on its lane is from it, ' .. name, Vector3.Distance2D(map.GetCreepMeeting(lane), Vector3.Create(Testing.GetEntityInfo(creep).position.x, Testing.GetEntityInfo(creep).position.y)), tolerance / 3)

        for otherLane, fight in pairs(fights) do
            ExpectWithin('how far the meeting on ' .. otherLane .. ' is from the fight there, ' .. name, Vector3.Distance2D(map.GetCreepMeeting(otherLane), fight), tolerance)
        end
    end

    for _, team in ipairs { object:GetTeam(), GetEnemyTeam() } do
        for back = 0, 800, 200 do
            for beside = -100, 100, 200 do
                CheckPlace(team, openLane, back, beside, false)
                CheckPlace(team, closedLane, back, beside, true)
            end
        end
    end

    Testing.KillCreeps()
end

-- Match At Its End: map:midwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Creeps_At_The_Base_Of_Midwars_Are_Met_There()
    ResetHeroes()

    local watched = WatchMeetings()

    for _, building in pairs(GetEverything(buildings)) do
        if building:IsTower() then
            Testing.Kill(FindEntityID(building:GetPosition()))
        end
    end

    for _, team in ipairs { object:GetTeam(), GetEnemyTeam() } do
        local base = FindBase(team == object:GetTeam() and GetEnemyTeam() or object:GetTeam())
        local map = GetBots(team)[1].map
        local lane = map.GetLanes()[1]
        local place = map.GetLanePosition(lane, map.GetLaneDistance(lane, base) - 600)

        -- The Next Wave Of The Base Would Fight The Creep
        WaitForWaveToLeave()
        Testing.KillCreeps()

        local creepID = Testing.SpawnUnit(team == HoN.GetLegionTeam() and 'Creep_LegionSiege' or 'Creep_HellbourneSiege', -1, team, place.x, place.y)

        Testing.OrderAttack(creepID, FindEntityID(base))

        local creep = WaitFor('the creep to attack the base', 10, function()
            for _, unit in pairs(GetEverything(units)) do
                local target = unit:GetAttackTarget()

                if unit:GetTeam() == team and target ~= nil and target:IsBase() then
                    return unit
                end
            end
        end)

        local deadline = HoN.GetGameTime() + 5000

        WaitForNextLook()

        -- Between Two Swings, A Siege Creep Names No Target
        while HoN.GetGameTime() < deadline do
            for index, meetings in ipairs(watched) do
                ExpectWithin('how far team ' .. index .. ' expects the meeting from the creep of team ' .. team .. ' that attacks the base', Vector3.Distance2D(meetings[lane], creep:GetPosition()), tolerance / 3)
            end

            coroutine.yield()
        end
    end

    Testing.KillCreeps()
end

-- Match At Its End: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_In_The_Own_Base_Is_Remembered()
    local map = object.map
    local lane = 'middle'
    local place = OpenOwnBase(lane)
    local outpost = map.GetLanePosition(lane, map.GetLaneDistance(lane, map.GetLanePosition(lane, math.huge)) * 0.3)

    -- Each Wave Of The Own Team Shows The Base For A While
    WaitForWaveToLeave()
    Testing.KillCreeps()

    local scoutID = Testing.SpawnUnit('Creep_LegionMelee', -1, object:GetTeam(), place.x, place.y)
    local creep, creepID = SpawnEnemyCreep(place)

    Testing.SpawnUnit('Creep_LegionMelee', -1, object:GetTeam(), outpost.x, outpost.y)
    Testing.Stun(creepID, 60000)
    WaitForNextLook()
    ExpectWithin('how far the meeting is from the creep in the base', Vector3.Distance2D(map.GetCreepMeeting(lane), place), tolerance / 3)

    Testing.Delete(scoutID)

    -- The Creep Stands Beside The Place, And What The Scout Saw Does Not Go Out Of Sight Everywhere At Once
    WaitFor('the creep to go out of sight', 10, function() return creep:GetPosition() == nil end)

    for _ = 1, 10 do
        WaitForNextLook()
        ExpectNoEnemyCreepInSight(lane)
        ExpectWithin('how far the meeting is from where the creep was seen last', Vector3.Distance2D(map.GetCreepMeeting(lane), place), tolerance / 3)
    end

    -- Once Somebody Looks There Again, The Creep Is Seen Or Gone
    Testing.Delete(creepID)
    Testing.SpawnUnit('Creep_LegionMelee', -1, object:GetTeam(), place.x, place.y)
    WaitForNextLook()
    Expect('whether the creep is forgotten once its place is empty', Vector3.Distance2D(map.GetCreepMeeting(lane), place) > tolerance, true)
    Testing.KillCreeps()
end

-- Has The Base Open, And No Creep Near It For A While, And Returns Where Its Last Building Still Sees A Creep
local function PrepareEdgeOfSight()
    local place = OpenOwnBase('middle')

    WaitForWaveToLeave()
    Testing.KillCreeps()

    -- Units See Less Far At Night
    Testing.SetTimeOfDawn(HoN.GetMatchTime())

    return place + Vector3.Create(-150, -1220)
end

-- Has A Creep Walk From Where The Last Building Sees It To Where Nobody Does
local function SendCreepOutOfSight(start)
    local creep, creepID = SpawnEnemyCreep(start)

    Testing.OrderMove(creepID, start.x + 1550, start.y)

    return creep, creepID
end

-- Returns Where A Creep Was Seen Last, Once It Has Walked Out Of Sight
local function WaitForEdge(creep)
    local edge

    WaitFor('the creep to walk out of sight', 10, function()
        local position = creep:GetPosition()

        edge = position or edge

        return position == nil
    end)

    return edge
end

-- Returns How Far The Nearest Meeting Is From A Position, And On Which Lane That Is; For Which Lane A Creep In The Base Counts Depends On Which Of Them Have No Tower Left
local function FindNearestMeeting(position)
    local nearest, nearestLane = math.huge, nil

    for _, lane in ipairs(object.map.GetLanes()) do
        local distance = Vector3.Distance2D(object.map.GetCreepMeeting(lane), position)

        if distance < nearest then
            nearest, nearestLane = distance, lane
        end
    end

    return nearest, nearestLane
end

-- Match At Its End: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_That_Walks_Out_Of_Sight_In_The_Own_Base_Is_Remembered()
    local start = PrepareEdgeOfSight()
    local creep, creepID = SendCreepOutOfSight(start)
    local edge = WaitForEdge(creep)

    for _ = 1, 4 do
        WaitForNextLook()
        ExpectWithin('how far the meeting is from where the creep has walked out of sight', FindNearestMeeting(edge), tolerance)
    end

    -- Where It Was Going Does Not Matter Any More Once The Bot Has Seen It Die
    Testing.Delete(creepID)
    creep, creepID = SendCreepOutOfSight(start)
    WaitFor('the creep to come to the edge of what the team sees', 10, function() return Vector3.Distance2D(creep:GetPosition(), edge) < 60 end)
    Testing.Kill(creepID)
    WaitForNextLook()
    Expect('whether a creep that has died is forgotten', FindNearestMeeting(edge) > tolerance, true)
end

-- Match At Its End: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_That_Comes_Back_To_The_Lane_Is_Not_Looked_For_In_The_Base()
    local map = object.map
    local creep, creepID = SendCreepOutOfSight(PrepareEdgeOfSight())
    local edge = WaitForEdge(creep)

    WaitForNextLook()

    local distance, lane = FindNearestMeeting(edge)

    ExpectWithin('how far the meeting is from where the creep has walked out of sight', distance, tolerance)

    -- The Bot's Team Sees A Creep Of The Enemy Only Next To One Of Its Own
    local onLane = map.GetLaneDistance(lane, map.GetLanePosition(lane, math.huge)) * 0.45
    local own, enemy = map.GetLanePosition(lane, onLane - 100), map.GetLanePosition(lane, onLane + 100)

    Testing.SpawnUnit('Creep_LegionMelee', -1, object:GetTeam(), own.x, own.y)
    Testing.SetPosition(creepID, enemy.x, enemy.y)

    -- It Would Go On To Where It Was Sent, And Out Of Sight Again
    Testing.OrderHold(creepID)
    WaitFor('the creep to come back into sight', 5, function() return creep:GetPosition() ~= nil end)
    WaitForNextLook()
    ExpectWithin('how far the meeting is from the creep on the lane', Vector3.Distance2D(map.GetCreepMeeting(lane), creep:GetPosition()), tolerance)
    Testing.KillCreeps()
end

-- Match At Its End: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_That_Dies_As_Soon_As_It_Is_Seen_Again_Is_Forgotten()
    local start = PrepareEdgeOfSight()

    -- Whether The Bot Looks Around Between The Two Moments Depends On When They Come
    for _ = 1, 4 do
        local creep, creepID = SendCreepOutOfSight(start)
        local edge = WaitForEdge(creep)

        WaitForNextLook()
        ExpectWithin('how far the meeting is from where the creep has walked out of sight', FindNearestMeeting(edge), tolerance)

        -- What Happens To It Where Nobody Sees It Is Nothing That The Bot Can Know
        Expect('whether a creep out of sight is alive', creep:IsAlive(), nil)

        Testing.SetPosition(creepID, start.x, start.y)
        WaitFor('the creep to come back into sight', 5, function() return creep:GetPosition() ~= nil end)
        Testing.Kill(creepID)
        WaitForNextLook()
        Expect('whether the creep is seen to be dead', creep:IsAlive(), false)
        Expect('whether its place is forgotten', FindNearestMeeting(edge) > tolerance, true)
    end

    -- A Creep That Dies Where Nobody Sees It Stays Where It Was, As Far As The Bot Knows
    local creep, creepID = SendCreepOutOfSight(start)
    local edge = WaitForEdge(creep)

    WaitForNextLook()
    Testing.Kill(creepID)

    for _ = 1, 4 do
        WaitForNextLook()
        Expect('whether a creep that has died out of sight is alive', creep:IsAlive(), nil)
        ExpectWithin('how far the meeting is from where a creep has died out of sight', FindNearestMeeting(edge), tolerance)
    end

    Testing.KillCreeps()
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Five_Bots_Play_2_1_2()
    local counts = {}

    for _, bot in ipairs(GetBots(object:GetTeam())) do
        local lane = WaitFor('the lane of ' .. bot:GetName(), 30, function() return bot.brain.lane end)

        Expect('the lane that the team has given ' .. bot:GetName(), HoN.GetTeamBotBrain().lanes[bot:GetHeroUnit():GetUniqueID()], lane)
        counts[lane] = (counts[lane] or 0) + 1
    end

    Expect('how many play in the middle', counts.middle, 1)

    for _, lane in ipairs(object.map.GetLanes()) do
        if lane ~= 'middle' then
            Expect('how many play on ' .. lane, counts[lane], 2)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.One_Bot_Goes_To_The_Middle()
    local bots = GetBots(GetEnemyTeam())

    Expect('the number of bots', #bots, 1)
    Expect('its lane', WaitFor('its lane', 30, function() return bots[1].brain.lane end), 'middle')
end

-- Match: map:riftwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Bots_Share_Two_Lanes_Evenly()
    local counts = {}

    for _, bot in ipairs(GetBots(object:GetTeam())) do
        local lane = WaitFor('the lane of ' .. bot:GetName(), 30, function() return bot.brain.lane end)

        counts[lane] = (counts[lane] or 0) + 1
    end

    Expect('the difference between the two lanes', math.abs((counts.top or 0) - (counts.bottom or 0)), 1)

    local enemy = GetBots(GetEnemyTeam())[1]
    local lane = WaitFor('the lane of the bot that is alone', 30, function() return enemy.brain.lane end)

    Expect('whether the bot that is alone has one of the two', lane == 'top' or lane == 'bottom', true)
end

-- Match: map:midwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.All_Bots_Go_To_The_Only_Lane()
    for _, bot in ipairs(GetBots(object:GetTeam())) do
        Expect('the lane of ' .. bot:GetName(), WaitFor('the lane of ' .. bot:GetName(), 30, function() return bot.brain.lane end), 'middle')
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Lanes_Stay_The_Same_After_A_Reload()
    local function DescribeLanes()
        local descriptions = {}

        for index, bot in ipairs(GetBots(object:GetTeam())) do
            descriptions[index] = bot:GetName() .. ' ' .. WaitFor('the lane of ' .. bot:GetName(), 30, function() return bot.brain.lane end)
        end

        return table.concat(descriptions, ', ')
    end

    local lanes = DescribeLanes()

    ReloadScripts()
    Expect('the lanes after the scripts were read again', DescribeLanes(), lanes)
end

-- Waits For The Hero Of This Bot, And Has The Bot Want No Creep, Since It Goes To One That It Wants, With A Lane Or Without
local function WantNoCreep()
    WaitFor('the hero', 30, function() return object:GetHeroUnit() end)
    Replace(object.farming, 'Plan', function() return {} end)
end

function checks.Bot_Without_A_Lane_Stays_Where_It_Is()
    local teamBrain = HoN.GetTeamBotBrain()

    WantNoCreep()

    -- As In The Frame After A Reload, In Which The Team Brain Has Not Thought Yet
    Replace(teamBrain, 'onthink', function() end)
    Replace(teamBrain, 'lanes', nil)
    coroutine.yield()
    coroutine.yield()

    Expect('its lane', object.brain.lane, nil)
    Expect('where it goes', object.brain.destination, nil)
end

function checks.Bot_Copes_Without_Its_Team_Brain()
    local teamBrain = HoN.GetTeamBotBrain()

    WantNoCreep()

    -- As In A Frame In Which The Team Brain Has Not Read Its Scripts Yet, And In One In Which There Is None At All
    for _, missing in ipairs { { owner = teamBrain, name = 'map' }, { owner = HoN, name = 'GetTeamBotBrain', value = function() end } } do
        Replace(teamBrain, 'onthink', function() end)
        Replace(teamBrain, 'lanes', nil)
        Replace(missing.owner, missing.name, missing.value)
        coroutine.yield()
        coroutine.yield()

        Expect('its lane without ' .. missing.name, object.brain.lane, nil)
        Expect('where it goes without ' .. missing.name, object.brain.destination, nil)
        Expect('where creeps meet without ' .. missing.name, object.map.GetCreepMeeting(object.map.GetLanes()[1]), nil)
    end
end

-- Match At Its End: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Enemy_Tower_Reaches_As_Far_As_It_Attacks()
    local map = object.map
    local hero = WaitFor('the hero', 30, function() return object:GetHeroUnit() end)
    local heroID = GetHeroID(object)

    -- The Tower Falls In The End, And Other Checks Need The One In The Middle
    local tower, towerDistance = FindOutermostTower(GetEnemyTeam(), 'top')
    local direction = Vector3.Normalize(map.GetLanePosition('top', towerDistance - 1000) - tower:GetPosition())
    local start = tower:GetPosition() + direction * 1200

    -- At Night, A Tower Does Not See As Far As It Attacks, So A New Day Begins With This Check
    Testing.SetTimeOfDawn(math.max(0, HoN.GetMatchTime()))

    -- An Earlier Check Can Have Stunned The Hero For Longer Than It Lasted
    ResetHeroes()
    Expect('whether the own tower counts', map.IsUnderEnemyTower(FindOutermostTower(object:GetTeam(), 'middle'):GetPosition(), hero), false)

    -- Walks The Hero Towards The Tower Until The Brain Says That It Reaches A Place This Far Ahead, And Returns Whether The Tower Attacks The Hero There
    local function StopBefore(ahead)
        object:OrderPosition(hero, 'Move', tower:GetPosition())
        WaitFor('the hero to come to the tower', 20, function() return map.IsUnderEnemyTower(hero:GetPosition() - direction * ahead, hero) end)
        Testing.OrderHold(heroID)

        local deadline = HoN.GetGameTime() + 2000

        return WaitFor('the tower', 5, function()
            if tower:GetAttackTarget() == hero then
                return 'attacked'
            end

            return HoN.GetGameTime() > deadline and 'left alone'
        end)
    end

    -- The Tower Finds A Hero That Was Put Somewhere Only Once It Has Walked
    Testing.SetPosition(heroID, start.x, start.y)

    Expect('what happens to the hero just outside of the reach', StopBefore(45), 'left alone')
    Expect('whether the tower reaches the hero there', map.IsUnderEnemyTower(hero:GetPosition(), hero), false)
    Expect('what happens to the hero just inside of the reach', StopBefore(0), 'attacked')
    Expect('whether the team brain says so too', HoN.GetTeamBotBrain().map.IsUnderEnemyTower(hero:GetPosition(), hero), true)
    Expect('whether the tower reaches a place a little farther away', map.IsUnderEnemyTower(hero:GetPosition() + direction * 45, hero), false)

    local function IsListed()
        for _, standing in ipairs(map.GetEnemyTowers()) do
            Expect('the team of a tower of the enemy', standing.unit:GetTeam(), GetEnemyTeam())

            if standing.unit == tower then
                return true
            end
        end

        return false
    end

    Expect('whether the tower is one of those that stand', IsListed(), true)
    Testing.Kill(FindEntityID(tower:GetPosition()))
    coroutine.yield()
    Expect('whether a fallen tower counts', map.IsUnderEnemyTower(hero:GetPosition(), hero), false)
    Expect('whether a fallen tower is one of those that stand', IsListed(), false)

    -- Takes The Hero Home Again
    Testing.Kill(heroID)
    coroutine.yield()
    Testing.RespawnHero(heroID)
end

function checks.Building_That_Guards_The_Enemy_Well_Counts_As_A_Tower()
    local map = object.map
    local hero = WaitFor('the hero', 30, function() return object:GetHeroUnit() end)
    local heroID = GetHeroID(object)
    local guard

    for _, building in pairs(GetEverything(buildings)) do
        if building:GetTeam() == GetEnemyTeam() and building:IsUnitType('Well_AttackStructure') then
            guard = building
        end
    end

    Expect('whether the building is a tower', guard:IsTower(), false)
    Replace(object.brain, 'Act', function() end)

    -- Returns Whether A Hero Can Stand At A Place Where No Tower Reaches It
    local function IsFree(place)
        for _, tower in pairs(GetEverything(buildings)) do
            if tower:IsTower() and tower:GetTeam() == GetEnemyTeam() and Vector3.Distance2D(tower:GetPosition(), place) <= tower:GetAttackRange() + 200 then
                return false
            end
        end

        return HoN.IsWalkable(place)
    end

    local place

    for angle = 0, 350, 10 do
        local candidate = guard:GetPosition() + Vector3.Create(math.cos(math.rad(angle)), math.sin(math.rad(angle))) * 500

        if place == nil and IsFree(candidate) then
            place = candidate
        end
    end

    -- The Building Finds A Hero That Was Put Somewhere Only Once It Has Walked
    Testing.SetPosition(heroID, place.x, place.y)
    object:OrderPosition(hero, 'Move', guard:GetPosition())
    WaitFor('the building to attack the hero', 5, function() return hero:GetHealth() < hero:GetMaxHealth() / 2 or not hero:IsAlive() end)
    Expect('whether the place counts as under a tower', map.IsUnderEnemyTower(place, hero), true)

    -- Takes The Hero Home Again
    Testing.Kill(heroID)
    coroutine.yield()
    Testing.RespawnHero(heroID)
end

-- Match: map:soccer mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
-- Match: map:devowars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Map_Without_Lanes_Is_Harmless()
    local bots = GetBots(object:GetTeam())
    local places = {}

    for index, bot in ipairs(bots) do
        places[index] = WaitFor('the hero of ' .. bot:GetName(), 30, function() return bot:GetHeroUnit() end):GetPosition()
    end

    -- Any Mistake Of The Brain On The Way Fails The Match, So It Has To Get Past The Beginning
    WaitFor('the match to be under way', 180, function() return HoN.GetMatchTime() > 10000 end)

    Expect('the number of lanes', #object.map.GetLanes(), 0)

    for index, bot in ipairs(bots) do
        Expect('the lane of ' .. bot:GetName(), bot.brain.lane, nil)
        Expect('where ' .. bot:GetName() .. ' goes', bot.brain.destination, nil)
        ExpectWithin('how far ' .. bot:GetName() .. ' has gone', Vector3.Distance2D(bot:GetHeroUnit():GetPosition(), places[index]), 1)
    end

    -- A Lane That Does Not Exist, As In A Hero File That Names One
    Expect('a position on a lane that does not exist', object.map.GetLanePosition('middle', 1000), nil)
    Expect('a distance on a lane that does not exist', object.map.GetLaneDistance('middle', places[1]), nil)
    Expect('where the creeps meet on a lane that does not exist', object.map.GetCreepMeeting('middle'), nil)
    Expect('whether an enemy tower reaches the hero', object.map.IsUnderEnemyTower(places[1], bots[1]:GetHeroUnit()), false)
end

-- No Wave Ever Comes In This Match, So A Check That Waits For One Cannot Share It
-- Match From Its Beginning: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5
function checks.Match_Without_Creeps_Has_No_Next_Wave()
    local map = object.map
    local lane = 'middle'
    local length = map.GetLaneDistance(lane, GetBots(GetEnemyTeam())[1].map.GetLanePosition(lane, 0))
    local place, outpost = map.GetLanePosition(lane, length * 0.6), map.GetLanePosition(lane, length * 0.4)
    local ownTeam, enemyTeam = object:GetTeam(), GetEnemyTeam()

    Expect('the time of the match, before the first wave', HoN.GetMatchTime(), 0)
    ReplaceSetting('sv_spawnCreeps', 'false')
    ResetHeroes()
    WaitFor('the match to begin', 180, function() return HoN.GetMatchTime() > 0 end)
    Expect('the time until the next wave', HoN.GetTimeUntilCreepWaveSpawn(), nil)

    local middle = map.GetCreepMeeting(lane)

    -- Has Creeps Of The Teams Stand At Their Places, And Expects The Meeting
    local function ExpectMeeting(who, ownPlace, enemyPlace, expected)
        Testing.KillCreeps()

        if ownPlace ~= nil then
            Testing.SpawnUnit('Creep_LegionMelee', -1, ownTeam, ownPlace.x, ownPlace.y)
        end

        if enemyPlace ~= nil then
            Testing.SpawnUnit('Creep_HellbourneMelee', -1, enemyTeam, enemyPlace.x, enemyPlace.y)
        end

        WaitForNextLook()
        ExpectWithin('how far the meeting is from where it should be with ' .. who, Vector3.Distance2D(map.GetCreepMeeting(lane), expected), tolerance)
    end

    -- A Creep That Nobody Comes To Meet Walks On To The Next Tower
    ExpectMeeting('a creep of either team', outpost, outpost + Vector3.Normalize(place - outpost) * 300, outpost)
    ExpectMeeting('one of the own team', outpost, nil, FindOutermostTower(enemyTeam, lane):GetPosition())
    ExpectMeeting('none at all', nil, nil, middle)
end
