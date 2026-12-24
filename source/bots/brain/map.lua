-- What The Map Is Like: Where Its Lanes Run, Where The Creeps Meet On Them, And What The Enemy's Towers Reach; All Of It Comes From The Game, So That Another Map Needs No Change Here

local object = getfenv(0).object

local map = {}

object.map = map

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, buildings, alive = 0x01, 0x02, 0x20

-- Creeps Walk Only A Few Steps In This Time, And Looking At All Of Them Is The Dearest Thing Here
local lookingInterval = 250
local nextLookingTime = 0

-- What Never Changes In A Match, Worked Out When It Is First Needed, Since The Match Need Not Be Under Way When This Script Is Read
local lanes, laneNames, towers

-- How Fast A Creep Of A Lane Walks, In Game Units Per Second, Once One Has Been Seen
local creepSpeed

-- Makes The Line On Which The Creeps Of A Spawner Walk, As A List Of Straight Pieces, Each Of Which Knows How Far It Is From The Beginning
local function MakeLane(spawner)
    local lane = { name = spawner.lane, pieces = {}, length = 0, towers = {} }
    local start = spawner.position

    for _, waypoint in ipairs(spawner.waypoints) do
        local length = Vector3.Distance2D(start, waypoint)

        if length > 0 then
            table.insert(lane.pieces, {
                x = start.x,
                y = start.y,
                z = start.z,
                directionX = (waypoint.x - start.x) / length,
                directionY = (waypoint.y - start.y) / length,
                slope = (waypoint.z - start.z) / length,
                length = length,
                distance = lane.length
            })

            lane.length = lane.length + length
            start = waypoint
        end
    end

    return lane
end

-- Returns How Far Along The Lane Its Nearest Point To A Position Is, And The Square Of How Far The Position Is From That Point
local function FindOnLane(lane, position)
    local x, y = position.x, position.y
    local nearestDistance, nearestSquare = 0, math.huge

    for _, piece in ipairs(lane.pieces) do
        local offsetX, offsetY = x - piece.x, y - piece.y
        local along = offsetX * piece.directionX + offsetY * piece.directionY

        if along < 0 then
            along = 0
        elseif along > piece.length then
            along = piece.length
        end

        local besideX, besideY = offsetX - along * piece.directionX, offsetY - along * piece.directionY
        local square = besideX * besideX + besideY * besideY

        if square < nearestSquare then
            nearestDistance, nearestSquare = piece.distance + along, square
        end
    end

    return nearestDistance, nearestSquare
end

-- The Towers Of Both Teams, With How Far Each Of Them Attacks; A Well That Attacks Is As Dangerous As A Tower, So It Counts As One
local function GetTowers()
    if towers ~= nil then
        return towers
    end

    towers = {}

    for _, unit in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, buildings + alive)) do
        if unit:GetCanAttack() then
            table.insert(towers, {
                unit = unit,
                isOwn = unit:GetTeam() == object:GetTeam(),
                position = unit:GetPosition(),
                -- The Game Measures An Attack Between The Corners Of The Squares Around The Two Units, And Not Between Their Circles
                reach = unit:GetAttackRange() + unit:GetBoundsRadius() * math.sqrt(2)
            })
        end
    end

    return towers
end

local function IsStanding(tower)
    return tower.unit:IsValid() and tower.unit:IsAlive()
end

-- Returns The Lanes By Their Names; A Lane Is Seen From The Spawner Of The Bot's Own Team, So That Distances Count From The Bot's Own End
local function GetLaneTable()
    if lanes ~= nil then
        return lanes
    end

    lanes, laneNames = {}, {}

    local spawners = HoN.GetCreepSpawners()

    for _, spawner in ipairs(spawners) do
        if spawner.team == object:GetTeam() and #spawner.waypoints > 0 then
            lanes[spawner.lane] = MakeLane(spawner)
            table.insert(laneNames, spawner.lane)
        end
    end

    table.sort(laneNames)

    for _, lane in pairs(lanes) do
        -- Where The Enemy's Creeps Come From
        lane.enemyStart = lane.length

        for _, spawner in ipairs(spawners) do
            if spawner.lane == lane.name and spawner.team ~= object:GetTeam() then
                lane.enemyStart = FindOnLane(lane, spawner.position)
            end
        end

        -- The Towers That Creeps Come Across On The Lane
        for _, tower in ipairs(GetTowers()) do
            local distance, square = FindOnLane(lane, tower.position)

            if square < tower.reach * tower.reach then
                table.insert(lane.towers, { unit = tower.unit, isOwn = tower.isOwn, distance = distance })
            end
        end
    end

    return lanes
end

local function FindNearestLane(position)
    local nearestLane, nearestDistance
    local nearestSquare = math.huge

    for _, lane in pairs(lanes) do
        local distance, square = FindOnLane(lane, position)

        if square < nearestSquare then
            nearestLane, nearestDistance, nearestSquare = lane, distance, square
        end
    end

    return nearestLane, nearestDistance
end

-- Looks At All The Creeps That The Team Sees, And Notes For Each Lane How Far The Foremost Creep Of Either Team Has Come
local function LookAtCreeps()
    local ownTeam, neutralTeam = object:GetTeam(), HoN.GetNeutralTeam()
    local highestSpeed = 0

    for _, lane in pairs(lanes) do
        lane.ownFront, lane.enemyFront = nil, nil
    end

    for _, unit in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, units + alive)) do
        local team = unit:GetTeam()

        -- What Players Summon Belongs To Them, And A Courier Cannot Attack
        if team ~= neutralTeam and unit:GetOwnerPlayerID() == nil and unit:GetCanAttack() then
            local lane, distance = FindNearestLane(unit:GetPosition())

            if team == ownTeam then
                lane.ownFront = math.max(lane.ownFront or 0, distance)
            else
                lane.enemyFront = math.min(lane.enemyFront or lane.length, distance)
                lane.lastEnemyFront, lane.lastEnemyTime = lane.enemyFront, HoN.GetGameTime()
            end

            highestSpeed = math.max(highestSpeed, unit:GetMoveSpeed())
        end
    end

    if highestSpeed > 0 then
        creepSpeed = highestSpeed
    end
end

-- Returns How Far Along The Lane The Foremost Creeps Of The Enemy Should Be While The Team Sees None Of Them
local function GuessEnemyFront(lane, own, untilNextWave)
    local waveDistance = creepSpeed * HoN.GetCreepWaveSpawnInterval() / 1000

    -- The First Wave Has Left When The Match Began, And Nothing Has Come Farther
    local farthest = math.max(own, lane.enemyStart - creepSpeed * (HoN.GetMatchTime() / 1000 + 1))

    -- Creeps That Would Be In Sight Even After Being Held Up For A Second Are Gone
    local function CanBeAt(distance)
        return distance > farthest and not HoN.CanSeePosition(map.GetLanePosition(lane.name, distance + creepSpeed))
    end

    -- The Next Wave Is Yet To Come, And Each Wave Before It Has Walked For Longer
    local front = lane.enemyStart + creepSpeed * untilNextWave

    while CanBeAt(front - waveDistance) do
        front = front - waveDistance
    end

    -- Creeps That Were Held Up By A Fight Walk On From Where They Were Last Seen
    if lane.lastEnemyFront ~= nil then
        local lastFront = lane.lastEnemyFront - creepSpeed * (HoN.GetGameTime() - lane.lastEnemyTime) / 1000

        if CanBeAt(lastFront) then
            front = math.min(front, lastFront)
        else
            lane.lastEnemyFront = nil
        end
    end

    return front
end

-- Returns How Far Along The Lane The Foremost Creeps Of The Two Teams Will Meet, Or Fight Already; Both Walk Equally Fast, So It Is In The Middle Between Them
local function ForecastMeeting(lane)
    -- Before The First Wave, And While Nothing Is Known About Any Creep, Both Teams' Creeps Are Still To Leave Their Spawners
    if creepSpeed == nil then
        return lane.enemyStart / 2
    end

    local untilNextWave = HoN.GetTimeUntilCreepWaveSpawn()
    local own = lane.ownFront or -creepSpeed * untilNextWave
    local enemy = lane.enemyFront or GuessEnemyFront(lane, own, untilNextWave)
    local meeting = (own + enemy) / 2

    -- Creeps Stop At A Tower Of The Other Team To Fight It, And Wait There For Those That They Would Have Met Behind It
    for _, tower in ipairs(lane.towers) do
        if IsStanding(tower) then
            if tower.isOwn and tower.distance < enemy then
                meeting = math.max(meeting, tower.distance)
            elseif not tower.isOwn and tower.distance > own then
                meeting = math.min(meeting, tower.distance)
            end
        end
    end

    return meeting
end

-- Returns The Names Of The Lanes In A Fixed Order, Which Is An Empty List On A Map Without Lanes
function map.GetLanes()
    GetLaneTable()

    return laneNames
end

-- Returns The Point Of A Lane That Is This Far From The Bot's Own End, Or The Nearer End If The Lane Does Not Go That Far
function map.GetLanePosition(laneName, distance)
    local lane = GetLaneTable()[laneName]

    if lane == nil then
        return nil
    end

    for index, piece in ipairs(lane.pieces) do
        if distance <= piece.distance + piece.length or index == #lane.pieces then
            local along = math.max(0, math.min(piece.length, distance - piece.distance))

            return Vector3.Create(piece.x + along * piece.directionX, piece.y + along * piece.directionY, piece.z + along * piece.slope)
        end
    end
end

-- Returns How Far From The Bot's Own End The Point Of A Lane Is That Is Nearest To A Position
function map.GetLaneDistance(laneName, position)
    local lane = GetLaneTable()[laneName]

    if lane == nil then
        return nil
    end

    return (FindOnLane(lane, position))
end

-- Returns Where The Creeps Of Both Teams Fight On A Lane, Or Where They Will Meet Next, As Far As The Team Can Know
function map.GetCreepMeeting(laneName)
    local lane = GetLaneTable()[laneName]

    if lane == nil then
        return nil
    end

    if HoN.GetGameTime() >= nextLookingTime then
        nextLookingTime = HoN.GetGameTime() + lookingInterval
        LookAtCreeps()

        for _, eachLane in pairs(lanes) do
            eachLane.meeting = ForecastMeeting(eachLane)
        end
    end

    return map.GetLanePosition(laneName, lane.meeting)
end

-- Returns Whether An Enemy Tower Would Reach The Bot's Hero At A Position
function map.IsUnderEnemyTower(position)
    local hero = object:GetHeroUnit()
    local heroReach = hero ~= nil and hero:GetBoundsRadius() * math.sqrt(2) or 0

    for _, tower in ipairs(GetTowers()) do
        if not tower.isOwn and Vector3.Distance2D(tower.position, position) <= tower.reach + heroReach and IsStanding(tower) then
            return true
        end
    end

    return false
end
