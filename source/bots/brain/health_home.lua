-- How The Hero Gets Home: Where Its Team Heals, And On Which Way It Loses The Least

local object = getfenv(0).object
local health = object.health
local shared = health.shared

-- What "HoN.GetUnitsInRadius" Is Asked For
local buildings, alive = 0x02, 0x20

-- Looking For The Way Home In Every Frame Would Only Take Time, In Milliseconds
local waySearchingInterval = 500
local nextWaySearchingTime = 0

-- How Far The Hero Walks Aside At Most On Its Way Home, How Much Less It Tries Where It Cannot Walk That Far, And How Near It Comes To The End Of Such A Detour, In Game Units
local detour, detourStep, arrivingDistance = 900, 150, 100

-- Which Share Of The Damage On Its Way Another Way Has To Have At Most, Until The Hero Turns Around Although It Would Die On Both
local turningShare = 0.5

-- A Hero That Is Chased Does Not Turn Away From Its Home, Or From Where It Was Going, By More Than This Angle, Of Which This Is The Cosine
local sharpestTurn = math.cos(math.rad(120))

-- The Healing Well Of The Team, Which Never Changes In A Match
local well

-- By Which Place The Hero Goes, Where Its Detour Began, And What That Way Cost When It Was Chosen
local wayPoint, wayStart, wayCost

-- The Corners Of The Walk Home From Where The Hero Was At The Last Look, Without A Detour And By The Place It Goes By; They Are Kept, Since Asking For A Long Walk Is Dear
local homeWalk, detourWalk

-- Where The Hero Has Asked How Far It Has To Walk Home, How Much Longer Than A Straight Line That Was, And How Far Away From There It Asks Again, Since That Is Nearly The Same From Every Place Nearby, In Game Units
local askedPlace, bends
local askingDistance = 1000

-- Nearly Every Slow Is Over After This Time, In Milliseconds, And The Highest Speeds Of The Hero In The Last Span Of That Length And In The One Before, With When The Next One Begins
local slowDuration = 5000
local highestSpeed, formerSpeed, nextSpeedTime = 0, 0, 0

-- At Which Share Of How Far Away The Well Works The Hero Stays
local stayingShare = 0.5

-- How Far Around The Well The Hero Looks For Its Goal, As A Share Of How Far Away The Well Works, And How Far Apart The Places Are That It Tries, In Game Units And In Degrees
local goalShare, goalStep, goalAngle = 0.5, 100, 45

-- When The Hero Looks For Its Goal Again After It Has Found None, And After How Long It Does So, In Milliseconds, Since Every Way That Does Not Exist Is Dear
local nextGoalSearchingTime = 0
local goalSearchingInterval = 10000

-- Returns Where The Team Heals, With How Far Away That Works, As "radius", And Which Share Of All Its Health A Hero Gets There In A Second, As "rate", Or FALSE If There Is None
function health.GetWell()
    if well ~= nil then
        return well
    end

    for _, building in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, buildings + alive)) do
        if building:GetTeam() == object:GetTeam() and building:IsUnitType('Well') then
            for _, node in ipairs(HoN.GetDefinition(building:GetTypeName()).children) do
                local state = node.name == 'aura' and HoN.GetDefinition(node.attributes.state)
                local rate = state and tonumber(state.attributes.healthregenpercent)

                if rate and rate > 0 then
                    well = { position = building:GetPosition(), radius = tonumber(node.attributes.radius), rate = rate }

                    return well
                end
            end
        end
    end

    -- Not Every Map Has One, Which Nobody Knows Before The Search Is Over
    well = false

    return well
end

-- Returns Where A Walk Home Ends, Since The Well Itself Can Stand On Ground Where Nobody Can Walk
local function GetGoal(position)
    -- No Way Leads Anywhere From A Place Where Nobody Can Walk, Which Says Nothing About The Goal
    if well.goal ~= nil or HoN.GetGameTime() < nextGoalSearchingTime or not HoN.IsWalkable(position) then
        return well.goal or well.position
    end

    for distance = 0, well.radius * goalShare, goalStep do
        for angle = 0, distance > 0 and 360 - goalAngle or 0, goalAngle do
            local place = well.position + Vector3.Create(math.cos(math.rad(angle)), math.sin(math.rad(angle))) * distance

            if HoN.IsWalkable(place) and HoN.GetPathLength(place, position) then
                well.goal = place

                return place
            end
        end
    end

    nextGoalSearchingTime = HoN.GetGameTime() + goalSearchingInterval

    return well.position
end

-- Returns The Corners Of The Walk Home, By A Place If There Is One, Or Nothing If The Hero Cannot Get To That Place
-- Behind The Place, The Way Is Straight, Since The Hero Looks For A Way Again There
local function FindWalk(position, place)
    if place == nil then
        local goal = GetGoal(position)

        return HoN.GetPath(position, goal) or { position, goal }
    end

    local walk = HoN.GetPath(position, place)

    if walk ~= nil then
        table.insert(walk, well.position)
    end

    return walk
end

-- Returns What Is Left Of A Walk, Or Nothing If The Hero Is Not On It Any More
local function FindRest(walk, position)
    local nearest, nearestDistance

    for index = 2, #walk do
        local last, corner = walk[index - 1], walk[index]
        local wayX, wayY = corner.x - last.x, corner.y - last.y
        local share = math.max(0, math.min(1, ((position.x - last.x) * wayX + (position.y - last.y) * wayY) / math.max(1, wayX ^ 2 + wayY ^ 2)))
        local distance = math.sqrt((last.x + wayX * share - position.x) ^ 2 + (last.y + wayY * share - position.y) ^ 2)

        if distance <= arrivingDistance and (nearest == nil or distance <= nearestDistance) then
            nearest, nearestDistance = index, distance
        elseif distance > arrivingDistance and nearest ~= nil then
            -- A Detour Can Lead Past The Same Place Again Later
            break
        end
    end

    if nearest == nil then
        return nil
    end

    local rest = { position }

    for index = nearest, #walk do
        table.insert(rest, walk[index])
    end

    return rest
end

-- Returns What It Costs To Go Home On A Way, From Corner To Corner, With What The Hero Loses Until It Is Some Way Nearer To Its Home, And How Much Damage It Takes Until Then On Average; On A Detour, Whoever Chases The Hero Has More Time
local function GetCostOfWay(way, now, distance)
    local length, left, nextLeft = 0, distance, math.max(0, distance - 2 * detour)
    local judged = { way[1] }

    for index = 2, #way do
        local last, corner = way[index - 1], way[index]
        local cornerLeft = Vector3.Distance2D(corner, well.position)

        length = length + Vector3.Distance2D(last, corner)

        if left > nextLeft then
            judged[index] = cornerLeft >= nextLeft and corner or last + (corner - last) * ((left - nextLeft) / (left - cornerLeft))
            left = cornerLeft
        end
    end

    -- What Belongs To A Place, Like The Shots Of A Tower, Is Judged On The Walk Itself, But What Grows With Time, Like The Hits Of Whoever Goes Along With The Hero, Is Compared By Straight Lines
    -- Behind The End Of A Detour The Way Is A Straight Line, So The Walk Home Must Count As A Straight Line Too, Or Every Bend In It Would Speak For A Detour
    if way == homeWalk then
        length = distance
    end

    local speed = object.brain.heroUnit:GetMoveSpeed()
    local damage, average = object.danger.GetDamageOnWay(judged, now, (length - nextLeft) / speed * 1000)

    return object.worth.GetSecondWorth() * (length - distance) / speed + health.GetCost(damage), average
end

-- Returns Whether A Way Turns Away From A Direction By More Than A Hero That Is Chased Would
local function TurnsAway(way, direction)
    return Vector3.Dot(way, direction) < sharpestTurn * Vector3.Length(way) * Vector3.Length(direction)
end

-- Returns Whether A Hero That Is Chased Must Not Go To A Place, Since It Would Run Away From Its Home, Or Back Where It Comes From; It Can Still Step Aside
local function LeadsBack(place, position)
    local way = place - position

    return TurnsAway(way, well.position - position) or TurnsAway(way, position - wayStart)
end

-- Returns Where The Hero Goes To Get Home, Which Is Around The Creeps Of The Enemy If They Stand In Its Way, And Where It Stays Once It Is There; If It Would Die On Every Way, It Takes The One With The Least Damage
function health.GetWayHome()
    local now, position = HoN.GetGameTime(), object.brain.heroUnit:GetPosition()
    local distance = Vector3.Distance2D(position, well.position)

    if distance < well.radius * stayingShare then
        wayPoint = nil

        return position
    elseif wayPoint ~= nil and now < nextWaySearchingTime then
        return wayPoint
    end

    nextWaySearchingTime = now + waySearchingInterval

    -- A Detour Is Short, While The Way Home Can Lead Around Anything
    if wayPoint == nil or wayPoint == well.position then
        wayStart = position
    end

    local direction = (well.position - position) / distance
    local isChased = object.danger.IsChased()
    local formerPoint, formerCost, formerAverage, leastAverage, bestWalk = wayPoint, nil, nil, nil, nil

    -- Two Ways Can Cost Nearly The Same, And The Hero Must Not Turn Around Between Them
    if formerPoint ~= nil and formerPoint ~= well.position and Vector3.Distance2D(position, formerPoint) > arrivingDistance and not (isChased and LeadsBack(formerPoint, position)) then
        detourWalk = detourWalk ~= nil and FindRest(detourWalk, position) or FindWalk(position, formerPoint)

        if detourWalk ~= nil then
            formerCost, formerAverage = GetCostOfWay(detourWalk, now, distance)
        end

        if formerCost ~= nil and formerCost < math.huge and formerCost <= wayCost then
            return wayPoint
        end
    end

    homeWalk = homeWalk ~= nil and FindRest(homeWalk, position) or FindWalk(position)
    wayPoint, wayCost, leastAverage = well.position, math.huge, math.huge

    if not (isChased and LeadsBack(well.position, position)) then
        wayCost, leastAverage = GetCostOfWay(homeWalk, now, distance)
    end

    if formerPoint == well.position then
        formerCost, formerAverage = wayCost, leastAverage
    end

    local function IsBetter(way)
        local cost, average = GetCostOfWay(way, now, distance)

        return cost < wayCost or cost == wayCost and average < leastAverage, cost, average
    end

    -- Looks For The Farthest Place In A Direction To Which The Hero Can Walk, And Takes It If The Way By It Is Better Than The Best One So Far
    local function TryDetour(angle)
        local cosine, sine = math.cos(math.rad(angle)), math.sin(math.rad(angle))
        local aside = Vector3.Create(direction.x * cosine - direction.y * sine, direction.y * cosine + direction.x * sine)

        for length = math.min(distance, detour), detourStep, -detourStep do
            local place = position + aside * length

            if HoN.IsWalkable(place) then
                -- The Walk Is Only Asked For If The Straight Way Is Better Already, And Only Once In A Direction, Since Finding None Is The Dearest
                local isWorthIt = not (isChased and LeadsBack(place, position)) and IsBetter({ position, place, well.position })
                local walk = isWorthIt and FindWalk(position, place) or nil

                if walk ~= nil then
                    local isBetter, cost, average = IsBetter(walk)

                    if isBetter then
                        wayPoint, wayCost, leastAverage, bestWalk = place, cost, average, walk
                    end
                end

                return
            end
        end
    end

    -- Nothing Is Shorter Than The Walk Home Without A Detour
    if leastAverage > 0 then
        for _, angle in ipairs { 45, -45, 90, -90, 135, -135 } do
            TryDetour(angle)
        end
    end

    if formerCost == math.huge and wayCost == math.huge and leastAverage > formerAverage * turningShare then
        wayPoint, leastAverage = formerPoint, formerAverage
    end

    if wayPoint ~= formerPoint then
        wayStart, detourWalk = position, bestWalk
    end

    object.journal.NoteWay(wayPoint == well.position, wayCost, leastAverage)

    return wayPoint
end

-- Notes How Fast The Hero Is, Which Is To Be Called In Every Frame
function shared.NoteSpeed()
    local now = HoN.GetGameTime()

    if now >= nextSpeedTime then
        formerSpeed, highestSpeed, nextSpeedTime = highestSpeed, 0, now + slowDuration
    end

    highestSpeed = math.max(highestSpeed, object.brain.heroUnit:GetMoveSpeed())
end

-- Returns How Fast The Hero Walks When Nothing Slows It For A Moment, Since A Slow Lasts Much Shorter Than A Trip
function shared.GetUsualSpeed()
    return math.max(formerSpeed, highestSpeed)
end

-- Returns How Far The Hero Is From Where It Heals, Which No Way Is Shorter Than
function shared.GetStraightDistance()
    return math.max(0, Vector3.Distance2D(object.brain.heroUnit:GetPosition(), well.position) - well.radius * stayingShare)
end

-- Returns How Far The Hero Has To Walk Until It Heals, If It Goes Around Nothing But What Always Stands In Its Way
function shared.GetWalkingDistance()
    local position = object.brain.heroUnit:GetPosition()

    if askedPlace == nil or Vector3.Distance2D(position, askedPlace) > askingDistance then
        local length = 0

        homeWalk = homeWalk ~= nil and FindRest(homeWalk, position) or FindWalk(position)

        for index = 2, #homeWalk do
            length = length + Vector3.Distance2D(homeWalk[index - 1], homeWalk[index])
        end

        askedPlace, bends = position, math.max(0, length - Vector3.Distance2D(position, well.position))
    end

    return shared.GetStraightDistance() + bends
end

-- Ends The Trip, After Which The Hero Looks For A Way Again Wherever It Is Then
function shared.EndTrip()
    wayPoint, homeWalk, detourWalk = nil, nil, nil
end
