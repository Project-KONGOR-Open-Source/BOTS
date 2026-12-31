-- What The Map Is Like: Where Its Lanes Run, Where The Creeps Meet On Them, And What The Enemy's Towers Reach; All Of It Comes From The Game, So That Another Map Needs No Change Here

local object = getfenv(0).object

local map = {}

object.map = map

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, buildings, alive = 0x01, 0x02, 0x20

-- Creeps Walk Only A Few Steps In This Time, And Looking At All Of Them Is The Dearest Thing Here
local lookingInterval = 250
local nextLookingTime = 0

-- Creeps That Are Farther Than They Walk In This Time Behind The Foremost One Of The Other Team Have Passed It, And Do Not Fight It Any More
local passingSeconds = 2

-- Creeps Can Come Into Sight This Much Later Than Forecast
local delaySeconds = 2

-- How Long The Team Remembers A Creep That It Does Not See
local rememberingDuration = 60000

-- How Many Looks Ahead On Its Way A Creep Is Taken To Be At Most Once It Is Not Seen Any More, Since The Edge Of What The Team Sees Is Ragged
local vanishingSteps = 4

-- The Creeps Of The Lanes That The Team Has Seen, By Their Unique IDs
local creeps = {}

-- What Never Changes In A Match, Worked Out When It Is First Needed, Since The Match Need Not Be Under Way When This Script Is Read
local lanes, laneNames, towers

-- How Fast A Creep Of A Lane Walks, In Game Units Per Second, Once One Has Been Seen
local creepSpeed

-- Makes The Line On Which The Creeps Of A Spawner Walk, As A List Of Straight Pieces, Each Of Which Knows How Far It Is From The Beginning
local function MakeLine(spawner)
    local line = { pieces = {}, length = 0 }
    local start = spawner.position

    for _, waypoint in ipairs(spawner.waypoints) do
        local length = Vector3.Distance2D(start, waypoint)

        if length > 0 then
            table.insert(line.pieces, {
                x = start.x,
                y = start.y,
                z = start.z,
                directionX = (waypoint.x - start.x) / length,
                directionY = (waypoint.y - start.y) / length,
                slope = (waypoint.z - start.z) / length,
                length = length,
                distance = line.length
            })

            line.length = line.length + length
            start = waypoint
        end
    end

    return line
end

-- Returns How Far Along A Line Its Nearest Point To A Position Is, And The Square Of How Far The Position Is From That Point
local function FindOnLine(line, position)
    local x, y = position.x, position.y
    local nearestDistance, nearestSquare = 0, math.huge

    for _, piece in ipairs(line.pieces) do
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

-- Returns The Point Of A Line That Is This Far From Its Beginning, Or The Nearer End If The Line Does Not Go That Far
local function GetPoint(line, distance)
    for index, piece in ipairs(line.pieces) do
        if distance <= piece.distance + piece.length or index == #line.pieces then
            local along = math.max(0, math.min(piece.length, distance - piece.distance))

            return Vector3.Create(piece.x + along * piece.directionX, piece.y + along * piece.directionY, piece.z + along * piece.slope)
        end
    end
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

-- Returns How Far Along The Own Line The Creeps Of The Two Teams Meet, Which Lies In The Stretch Between The Two Given Distances; Each Walks On A Line Of Its Own, And Those Of The Enemy Have Walked Farther On Theirs By The Lead
-- In A Bend, The Nearest Point Of The Own Line Jumps While A Creep Of The Enemy Walks On, So The Place Where The Two Meet Has To Be Looked For, And Is Not Just Halfway Between Them
local function FindMeeting(ownLine, enemyLine, lead, nearest, farthest)
    -- Halves The Stretch Until Hardly Anything Is Left Of It
    while farthest - nearest > 1 do
        local distance = (nearest + farthest) / 2

        if FindOnLine(ownLine, GetPoint(enemyLine, distance + lead)) > distance then
            nearest = distance
        else
            farthest = distance
        end
    end

    return nearest
end

-- Makes A Lane Out Of The Spawners Of Both Teams At Its Ends; The Creeps Of The Two Teams Walk On Lines Of Their Own, Which Are Far Apart In The Bases
local function MakeLane(spawner, enemySpawner)
    local lane = { name = spawner.lane, ownLine = MakeLine(spawner), enemyLine = MakeLine(enemySpawner), towers = {} }

    -- Where The Creeps Of Each Team Come From, On The Line Of The Other Team's Creeps, Whose Way Goes On From There Into The Base
    lane.enemyStart = FindOnLine(lane.ownLine, enemySpawner.position)
    lane.ownStart = FindOnLine(lane.enemyLine, spawner.position)
    lane.middle = FindMeeting(lane.ownLine, lane.enemyLine, 0, 0, lane.ownLine.length)

    -- The Towers That Creeps Come Across On The Lane
    for _, tower in ipairs(GetTowers()) do
        local distance, square = FindOnLine(lane.ownLine, tower.position)

        if square < tower.reach * tower.reach then
            table.insert(lane.towers, { unit = tower.unit, isOwn = tower.isOwn, distance = distance })
        end
    end

    return lane
end

-- Returns The Lanes By Their Names; A Lane Is Seen From The Spawner Of The Bot's Own Team, So That Distances Count From The Bot's Own End
local function GetLaneTable()
    if lanes ~= nil then
        return lanes
    end

    lanes, laneNames = {}, {}

    local spawners = HoN.GetCreepSpawners()

    for _, spawner in ipairs(spawners) do
        for _, enemySpawner in ipairs(spawners) do
            local isLane = spawner.team == object:GetTeam() and enemySpawner.team ~= spawner.team and enemySpawner.lane == spawner.lane

            if isLane and #spawner.waypoints > 0 and #enemySpawner.waypoints > 0 then
                lanes[spawner.lane] = MakeLane(spawner, enemySpawner)
                table.insert(laneNames, spawner.lane)
            end
        end
    end

    table.sort(laneNames)

    return lanes
end

-- Returns Whether The Creeps Of A Team Can Come Into The Other Team's Base By A Lane, Since None Of The Towers In Front Of That Base Is Left On It
local function IsOpen(lane, isOwnCreep)
    for _, tower in ipairs(lane.towers) do
        if tower.isOwn ~= isOwnCreep and tower.distance > 0 and tower.distance < lane.enemyStart and IsStanding(tower) then
            return false
        end
    end

    return true
end

-- Returns The Lane Of A Creep That Has Not Been Seen Before
local function FindCreepLane(isOwnCreep, position)
    local nearestLane, nearestOpenLane, isInBase
    local nearestSquare, nearestOpenSquare = math.huge, math.huge

    for _, lane in pairs(lanes) do
        local distance, square = FindOnLine(isOwnCreep and lane.ownLine or lane.enemyLine, position)
        local isBehindSpawner = distance > (isOwnCreep and lane.enemyStart or lane.ownStart)

        if square < nearestSquare then
            nearestLane, nearestSquare, isInBase = lane, square, isBehindSpawner
        end

        if isBehindSpawner and square < nearestOpenSquare and IsOpen(lane, isOwnCreep) then
            nearestOpenLane, nearestOpenSquare = lane, square
        end
    end

    -- The Lines Of The Lanes Cross Each Other In The Bases, But A Creep Can Have Come There Only By An Open Lane
    return isInBase and nearestOpenLane or nearestLane
end

-- Returns How Far Along A Lane A Creep Of The Enemy Is, Which Is Less Than Nothing Behind The Spawner Of The Bot's Own Team, And How Far It Has Walked On Its Own Line
local function LocateEnemyCreep(lane, position)
    local walkedDistance = FindOnLine(lane.enemyLine, position)

    if walkedDistance > lane.ownStart then
        return lane.ownStart - walkedDistance, walkedDistance
    end

    return FindOnLine(lane.ownLine, position), walkedDistance
end

-- Returns Whether A Creep Attacks What Stands In A Base, Which Can Be In Front Of The Spawners; Between Two Swings, A Creep May Name No Target, But Goes On With It
local function IsAttackingBase(creep, target)
    if target ~= nil then
        creep.isAttackingBase = target:IsBuilding() and not target:GetCanAttack()
    end

    return creep.isAttackingBase
end

-- Moves The Place Of An Invasion To Where Its Creep Has Walked Out Of Sight Since The Last Look; The Place Where It Was Seen Last Can Still Be In Sight, And Then The Creep Would Seem To Be Gone
local function FollowOutOfSight(invasion)
    local creep = invasion.creep

    if creep.formerTime ~= nil then
        local step = (creep.position - creep.formerPosition) / (creep.time - creep.formerTime) * lookingInterval

        for count = 1, vanishingSteps do
            invasion.position = creep.position + step * count

            if not HoN.CanSeePosition(invasion.position) then
                break
            end
        end
    end
end

-- Looks At All The Creeps That The Team Sees, And Notes For Each Lane How Far Those Of Either Team Have Come, And Whether Any Of Them Is In The Other Team's Base
local function LookAtCreeps()
    local ownTeam, neutralTeam = object:GetTeam(), HoN.GetNeutralTeam()
    local time = HoN.GetGameTime()
    local highestSpeed = 0

    for _, lane in pairs(lanes) do
        lane.ownFront, lane.enemyFront, lane.ownFrontToMeet = nil, nil, nil
        lane.isInOwnBase, lane.isInEnemyBase = false, false
    end

    for uniqueID, unit in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, units + alive)) do
        local team = unit:GetTeam()

        -- What Players Summon Belongs To Them, And A Courier Cannot Attack
        if team ~= neutralTeam and unit:GetOwnerPlayerID() == nil and unit:GetCanAttack() then
            local position = unit:GetPosition()
            local creep = creeps[uniqueID]

            -- The Lanes Run Together Towards The Bases, So The Place Where A Creep Was First Seen Tells Its Lane Better Than Any Later One
            if creep == nil then
                creep = { isOwn = team == ownTeam, lane = FindCreepLane(team == ownTeam, position), firstTime = time }
                creeps[uniqueID] = creep
            end

            local lane = creep.lane

            creep.unit = unit
            creep.formerPosition, creep.formerTime = creep.position, creep.time
            creep.position, creep.time = position, time

            if creep.isOwn then
                creep.distance = FindOnLine(lane.ownLine, position)

                if IsAttackingBase(creep, unit:GetAttackTarget()) or creep.distance > lane.enemyStart then
                    lane.isInEnemyBase = true
                end

                if lane.ownFront == nil or creep.distance > lane.ownFront then
                    lane.ownFront, lane.ownFrontPosition = creep.distance, position
                end
            else
                local walkedDistance

                creep.distance, walkedDistance = LocateEnemyCreep(lane, position)

                if IsAttackingBase(creep, unit:GetAttackTarget()) or creep.distance < 0 then
                    lane.isInOwnBase = true
                end

                if lane.enemyFront == nil or walkedDistance > lane.enemyWalkedDistance then
                    lane.enemyFront, lane.enemyWalkedDistance, lane.enemyFrontCreep = creep.distance, walkedDistance, creep
                    lane.lastEnemyWalkedDistance, lane.lastEnemyTime = walkedDistance, time
                end
            end

            highestSpeed = math.max(highestSpeed, unit:GetMoveSpeed())
        end
    end

    if highestSpeed > 0 then
        creepSpeed = highestSpeed
    end

    for _, lane in pairs(lanes) do
        if lane.isInOwnBase then
            lane.invasion = { creep = lane.enemyFrontCreep, position = lane.enemyFrontCreep.position, time = time }
        elseif lane.invasion ~= nil then
            local invasion = lane.invasion
            local unit = invasion.creep.unit

            -- The Game Tells That A Creep Is Dead Only To Those Who See It, And Nothing About One That Nobody Sees
            local isOver = invasion.creep.time == time or unit:IsValid() and unit:IsAlive() == false

            -- Nobody Knows Where The Creep Goes After Its First Steps Out Of Sight
            if not isOver and not invasion.isFollowed then
                FollowOutOfSight(invasion)
                invasion.isFollowed = true
            end

            -- A Creep That Is Seen Again Outside Of The Base, Or Seen To Be Dead, Is Not In The Base Any More, And Neither Is One That Is Not Where It Has To Be
            if isOver or time - invasion.time > rememberingDuration or HoN.CanSeePosition(invasion.position) then
                lane.invasion = nil
            end
        end
    end

    for uniqueID, creep in pairs(creeps) do
        local lane = creep.lane

        if time - creep.time > rememberingDuration then
            creeps[uniqueID] = nil
        elseif creep.isOwn and creep.time == time and (lane.enemyFront == nil or creep.distance < lane.enemyFront + creepSpeed * passingSeconds) then
            lane.ownFrontToMeet = math.max(lane.ownFrontToMeet or 0, creep.distance)
        end
    end
end

-- Returns How Far Along A Lane Creeps Of The Enemy Are That Have Walked This Far On Their Own Line, Which Is At Their Spawner If They Are Still To Leave It
local function ConvertWalkedDistance(lane, walkedDistance)
    return (FindOnLine(lane.ownLine, GetPoint(lane.enemyLine, walkedDistance)))
end

-- Returns How Far The Foremost Creeps Of The Enemy Should Have Walked On Their Own Line While The Team Sees None Of Them, Which Is Less Than Nothing If They Are Still To Leave Their Spawner
local function GuessEnemyWalkedDistance(lane, own, untilNextWave)
    local waveDistance = creepSpeed * HoN.GetCreepWaveSpawnInterval() / 1000

    -- The First Wave Has Left When The Match Began, And Nothing Has Come Farther
    local farthest = creepSpeed * (HoN.GetMatchTime() / 1000 + 1)

    -- Creeps That Would Be In Sight In Spite Of A Delay Are Gone
    local function CanHaveWalked(distance)
        return distance < farthest and ConvertWalkedDistance(lane, distance) > own and not HoN.CanSeePosition(GetPoint(lane.enemyLine, distance - creepSpeed * delaySeconds))
    end

    -- The Next Wave Is Yet To Come, And Each Wave Before It Has Walked For Longer
    local walkedDistance = -creepSpeed * untilNextWave

    for _ = 1, untilNextWave < math.huge and math.ceil((lane.ownStart - walkedDistance) / waveDistance) or 0 do
        if not CanHaveWalked(walkedDistance + waveDistance) then
            break
        end

        walkedDistance = walkedDistance + waveDistance
    end

    -- Creeps That Were Held Up By A Fight Walk On From Where They Were Last Seen, Unless The Foremost One Was Seen To Die
    if lane.lastEnemyWalkedDistance ~= nil then
        local lastWalkedDistance = lane.lastEnemyWalkedDistance + creepSpeed * (HoN.GetGameTime() - lane.lastEnemyTime) / 1000
        local front = lane.enemyFrontCreep.unit

        if not (front:IsValid() and front:IsAlive() == false) and CanHaveWalked(lastWalkedDistance) then
            walkedDistance = math.max(walkedDistance, lastWalkedDistance)
        else
            lane.lastEnemyWalkedDistance = nil
        end
    end

    return walkedDistance
end

-- Returns Where The Foremost Creeps Of The Two Teams Will Meet On A Lane, Or Fight Already; Both Walk Equally Fast
local function ForecastMeeting(lane)
    -- Before The First Wave, And While Nothing Is Known About Any Creep, Both Teams' Creeps Are Still To Leave Their Spawners
    if creepSpeed == nil then
        return GetPoint(lane.ownLine, lane.middle)
    end

    -- Creeps In A Base Leave The Lane To Attack What Stands There, So The Fight Is Where They Are, Or Where They Were When They Went Out Of Sight; The Bot's Own Base Comes First, Since It Has To Be Defended
    if lane.invasion ~= nil then
        return lane.invasion.position
    elseif lane.isInEnemyBase then
        return lane.ownFrontPosition
    end

    -- In A Match Without Creeps, No Wave Is Ever To Come, And A Creep That Is There Anyway Walks On Until Something Stands In Its Way
    local untilNextWave = HoN.GetTimeUntilCreepWaveSpawn() or math.huge
    local own = lane.ownFrontToMeet or -creepSpeed * untilNextWave
    local enemy, enemyWalkedDistance = lane.enemyFront, lane.enemyWalkedDistance

    if enemy == nil then
        enemyWalkedDistance = GuessEnemyWalkedDistance(lane, own, untilNextWave)
        enemy = ConvertWalkedDistance(lane, enemyWalkedDistance)
    end

    if own == -math.huge and enemyWalkedDistance == -math.huge then
        return GetPoint(lane.ownLine, lane.middle)
    end

    -- Creeps That Are Yet To Leave Their Spawner Are Not Met Behind It
    local nearest, farthest = math.max(0, math.min(own, enemy)), math.min(lane.enemyStart, math.max(own, enemy))
    local meeting = FindMeeting(lane.ownLine, lane.enemyLine, enemyWalkedDistance - own, nearest, farthest)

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

    return GetPoint(lane.ownLine, meeting)
end

-- Looks At The Creeps Again If The Last Look Is Long Enough Ago
local function KeepLooking()
    if HoN.GetGameTime() >= nextLookingTime then
        nextLookingTime = HoN.GetGameTime() + lookingInterval
        LookAtCreeps()

        for _, lane in pairs(lanes) do
            lane.meeting = ForecastMeeting(lane)
        end
    end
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

    return GetPoint(lane.ownLine, distance)
end

-- Returns How Far From The Bot's Own End The Point Of A Lane Is That Is Nearest To A Position
function map.GetLaneDistance(laneName, position)
    local lane = GetLaneTable()[laneName]

    if lane == nil then
        return nil
    end

    return (FindOnLine(lane.ownLine, position))
end

-- Where The Creeps Met On Each Lane When This Bot Was Told So Last
local lastMeetings = {}

-- Returns Where The Creeps Of Both Teams Fight On A Lane, Or Where They Will Meet Next, As Far As The Team Can Know; Once Creeps Of The Enemy Have Come Into The Bot's Own Base, That Is Beside The Lane, Where They Stand
function map.GetCreepMeeting(laneName)
    local teamBrain = HoN.GetTeamBotBrain()

    -- The Team Looks At The Creeps Once For All Its Bots; In A Frame In Which It Has Not Read Its Scripts Yet, Nobody Knows Where They Meet
    if teamBrain == nil or teamBrain.map == nil then
        return nil
    end

    local meeting = teamBrain.map.FindCreepMeeting(laneName)

    if meeting ~= nil then
        local last = lastMeetings[laneName] or {}

        lastMeetings[laneName], last.x, last.y = last, meeting.x, meeting.y
    end

    return meeting
end

-- Returns What "GetCreepMeeting" Has Answered Last, Or Nothing If It Never Has; It Works Nothing Out, So That It Can Be Asked When That One Fails
function map.GetLastCreepMeeting(laneName)
    local last = lastMeetings[laneName]

    return last and Vector3.Create(last.x, last.y)
end

-- Works Out What "GetCreepMeeting" Answers, Which Is For The Team Brain Only
function map.FindCreepMeeting(laneName)
    local lane = GetLaneTable()[laneName]

    if lane == nil then
        return nil
    end

    KeepLooking()

    -- A Copy, Which The Caller May Change
    return Vector3.Create(lane.meeting.x, lane.meeting.y, lane.meeting.z)
end

-- Returns The Creeps Of The Lanes That The Team Has Seen Of Late, By Their Unique IDs, Each With Its "unit", Whether It "isOwn", Its "lane", Which Has A "name", And When The Team Saw It First, As "firstTime"; Only The Team Brain Has Them
function map.GetCreeps()
    if next(GetLaneTable()) ~= nil then
        KeepLooking()
    end

    return creeps
end

-- Returns The Towers Of The Enemy That Still Stand, Each With Its "unit", Its "position", And How Far It Reaches, As "reach", Whether Or Not The Team Sees Them
function map.GetEnemyTowers()
    local standing = {}

    for _, tower in ipairs(GetTowers()) do
        if not tower.isOwn and IsStanding(tower) then
            table.insert(standing, tower)
        end
    end

    return standing
end

-- Returns Whether An Enemy Tower Would Reach A Unit At A Position
function map.IsUnderEnemyTower(position, unit)
    local unitReach = unit:GetBoundsRadius() * math.sqrt(2)

    for _, tower in ipairs(GetTowers()) do
        if not tower.isOwn and Vector3.Distance2D(tower.position, position) <= tower.reach + unitReach and IsStanding(tower) then
            return true
        end
    end

    return false
end
