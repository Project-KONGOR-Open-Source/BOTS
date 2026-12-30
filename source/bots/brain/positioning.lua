-- Where The Hero Stands Until Its Next Swing: Where It Can Take The Most, Less What It Loses There

local object = getfenv(0).object

object.positioning = {}

local positioning = object.positioning

-- A Hero That Is No Farther From Where It Should Be Than This Stays Where It Is, In Game Units
positioning.tolerance = 50

-- How Much Better Another Place Has To Be Than The One Where The Hero Is Or Is Going, In Gold
positioning.movingWorth = 4

local danger, health, levels, map = object.danger, object.health, object.levels, object.map

-- Weighing Places In Every Frame Would Only Take Time, In Milliseconds
local weighingInterval = 250
local nextWeighingTime = 0

-- How Much Later Than Planned A Swing At A Creep Can Begin At Most, And How Early The Hero Likes To Be There, In Milliseconds
local latestDelay, spareTime = 500, 200

-- What It Costs To Stand In The Way Of A Creep Of The Own Team, In Gold
local blockingWorth = 8

-- For How Long A Place Is Judged At Least And At Most, In Milliseconds
local shortestStay, longestStay = 2000, 5000

-- How Far Behind The Place From Where It Strikes The Hero Waits At Most, And How Far Behind The Creeps It Is Safe, In Game Units
local waitingDistance, safeDistance = 400, 1200

-- How Far Back On Its Lane The Hero Is Safe From Every Tower That It Has Passed, In Game Units
local retreatingDistance = 3000

-- How Far The Hero Steps Aside For A Creep Of The Own Team, In Game Units
local sideStep = 100

-- On Which Sides Of A Creep The Hero Can Stand, As Shares Of The Direction Home And Of The One Across It
local sides = { { along = 1, beside = 0 }, { along = 0.5, beside = 0.866 }, { along = 0.5, beside = -0.866 } }

-- How Much Nearer To A Creep Than Its Reach The Hero Stands, In Game Units
local spareReach = 20

-- The Meeting Of The Creeps Can Move By This Much Before The Hero Follows, In Game Units, And When It Jumps Farther Than It Can Walk, It Has To Stay There For This Long, In Milliseconds
local followingDistance, jumpingDistance, settlingTime = 250, 700, 2000

local abs, huge, max, min, sqrt = math.abs, math.huge, math.max, math.min, math.sqrt

-- What Holds At The Last Look: The Time, The Hero And How It Moves, And Everybody Who Could Attack It
local now, hero, heroX, heroY, heroSpeed = 0, nil, 0, 0, 0
local dangers = {}

-- Where The Hero Stands On Its Lane Just Out Of The Reach Of Each Tower Nearby
local towerFronts = {}

-- The Creeps Of The Own Team That Are Walking, With Where To
local walkers = {}

-- The Place That Was Chosen Last, For Which Act The Hero Misjudges It, Where It Goes Because Of That, And Whether It Dies Wherever It Stands
local chosen, act, place
local isDeadly = false

-- Where The Hero Expects The Next Creeps, On Which Lane, And Where They Have Jumped To Since When
local focus, focusLane, jumpedTo, jumpedTime

-- Where The Hero Goes Back To From Every Place Sooner Or Later
local retreat

-- Takes In The Last Look, Which Is To Be Called In Every Frame After "danger.Update"
function positioning.Update()
    local look = danger.GetLook()

    if look == nil then
        hero, dangers, towerFronts, chosen, place, focus, retreat, isDeadly = nil, {}, {}, nil, nil, nil, nil, false

        return
    end

    now, hero, heroX, heroY, heroSpeed, dangers, towerFronts, walkers = look.time, look.hero, look.x, look.y, look.speed, look.dangers, look.towerFronts, look.walkers
end

-- Follows The Meeting Of The Creeps, But Neither Every Little Move Of It Nor One That Is Over Again At Once
local function FollowMeeting(lane)
    local meeting = map.GetCreepMeeting(lane)

    if lane ~= focusLane then
        focus, jumpedTo, focusLane, chosen, place, nextWeighingTime = nil, nil, lane, nil, nil, 0
    end

    if meeting == nil then
        return
    elseif focus == nil then
        focus = meeting
    end

    local distance = Vector3.Distance2D(focus, meeting)

    if distance <= followingDistance then
        jumpedTo = nil
    elseif distance <= jumpingDistance then
        focus, jumpedTo = meeting, nil
    elseif jumpedTo == nil or Vector3.Distance2D(jumpedTo, meeting) > jumpingDistance then
        jumpedTo, jumpedTime = meeting, HoN.GetGameTime()
    elseif HoN.GetGameTime() >= jumpedTime + settlingTime then
        focus, jumpedTo = meeting, nil
    end
end

-- Returns The First Two Creeps Of The Plan, Each With Where It Is, From How Far Away The Hero Strikes, When The Swing Begins, And What The Creep Is Worth
local function FindTargets(plan)
    local targets = {}

    for _, swing in ipairs(plan) do
        if #targets < 2 and (targets[1] == nil or targets[1].unit ~= swing.target) then
            local position = swing.target:GetPosition()

            table.insert(targets, { unit = swing.target, x = position.x, y = position.y, reach = swing.reach, time = swing.time, worth = swing.worth })
        end
    end

    return targets
end

-- Returns The Direction In Which The Lane Leads Home From A Place, And Notes Where The Hero Goes Back To From There
local function GetWayBack(lane, position)
    local distance, well = map.GetLaneDistance(lane, position), health.GetWell()

    if distance == nil then
        retreat = nil
        danger.SetRetreat(nil)

        return 0, 0
    end

    retreat = map.GetLanePosition(lane, max(0, distance - retreatingDistance))

    local here, behind = map.GetLanePosition(lane, distance), map.GetLanePosition(lane, max(0, distance - safeDistance))

    -- The Lane Does Not Lead Any Farther Back Than To Where It Begins, But The Creeps Of The Enemy Can Come Farther
    if distance == 0 and well then
        here, behind, retreat = Vector3.Create(position.x, position.y), well.position, well.position
    end

    danger.SetRetreat(retreat)

    local length = Vector3.Distance2D(here, behind)

    if length == 0 then
        return 0, 0
    end

    return (behind.x - here.x) / length, (behind.y - here.y) / length
end

-- Returns The Places That Are Worth A Thought
local function FindPlaces(targets, x, y, reach, backX, backY)
    local places = { { x = heroX, y = heroY, isKept = true, isHere = true } }

    local function Add(placeX, placeY)
        places[#places + 1] = { x = placeX, y = placeY }
    end

    -- Adds Places Around A Creep From Where The Hero Reaches It, On The Side Of The Own Creeps
    local function AddAround(targetX, targetY, distance)
        for _, side in ipairs(sides) do
            Add(targetX + (backX * side.along - backY * side.beside) * distance, targetY + (backY * side.along + backX * side.beside) * distance)
        end
    end

    if chosen ~= nil then
        places[2] = { x = chosen.x, y = chosen.y, isKept = true }
    end

    for _, target in ipairs(targets) do
        local distance = sqrt((target.x - heroX) ^ 2 + (target.y - heroY) ^ 2)
        local striking = max(0, target.reach - spareReach)

        AddAround(target.x, target.y, striking)

        -- The Nearest Place From Where The Hero Reaches The Creep
        if distance > striking then
            Add(target.x + (heroX - target.x) * striking / distance, target.y + (heroY - target.y) * striking / distance)
        end

        -- As Far Back As The Hero Can Wait And Still Come In Time
        local spareDistance = min(waitingDistance, (target.time - now - spareTime) * heroSpeed)

        if spareDistance > 0 then
            Add(target.x + backX * (striking + spareDistance), target.y + backY * (striking + spareDistance))
        end
    end

    -- Between Two Creeps, The Hero Reaches Both
    if #targets == 2 then
        local first, second = targets[1], targets[2]
        local half = sqrt((first.x - second.x) ^ 2 + (first.y - second.y) ^ 2) / 2
        local striking = min(first.reach, second.reach) - spareReach

        if half < striking then
            local distance = sqrt(striking ^ 2 - half ^ 2)

            Add((first.x + second.x) / 2 + backX * distance, (first.y + second.y) / 2 + backY * distance)
        end
    elseif #targets == 0 then
        AddAround(x, y, reach)
    end

    if #walkers > 0 then
        Add(heroX - backY * sideStep, heroY + backX * sideStep)
        Add(heroX + backY * sideStep, heroY - backX * sideStep)
    end

    Add(x + backX * (reach + waitingDistance), y + backY * (reach + waitingDistance))
    Add(x + backX * safeDistance, y + backY * safeDistance)

    -- Creeps That Meet At A Tower Or Behind It Leave None Of The Places Above Out Of Its Reach
    for _, position in ipairs(towerFronts) do
        Add(position.x, position.y)
    end

    return places
end

-- Returns What The Hero Can Take From A Place, Less What It Costs To Be Away From The Creeps
local function GetGain(targets, x, y, reach, candidate, arrivalTime)
    local missing = max(0, sqrt((candidate.x - x) ^ 2 + (candidate.y - y) ^ 2) - reach)
    local gain = (candidate.isKept and positioning.movingWorth or 0) - object.worth.GetSecondWorth() * missing / heroSpeed / 1000

    for _, target in ipairs(targets) do
        local walking = max(0, sqrt((candidate.x - target.x) ^ 2 + (candidate.y - target.y) ^ 2) - target.reach) / heroSpeed
        local delay = arrivalTime + walking - target.time

        gain = gain + target.worth * max(0, min(1, 1 - delay / latestDelay))
    end

    return gain
end

-- Returns What It Costs That The Hero Stands In The Way Of The Own Creeps
local function GetBlockingCost(candidate)
    local cost = 0

    for _, walker in ipairs(walkers) do
        local offsetX, offsetY = candidate.x - walker.x, candidate.y - walker.y
        local along = offsetX * walker.directionX + offsetY * walker.directionY
        local beside = abs(offsetX * walker.directionY - offsetY * walker.directionX)

        if along > 0 and along < walker.distance and beside < walker.width then
            cost = cost + blockingWorth
        end
    end

    return cost
end

-- Finds The Place Where The Most Is Left Of What The Hero Can Take, Less What It Loses There, And Returns How Much That Is
local function Weigh(targets, x, y, reach, backX, backY)
    local lastTime = targets[#targets] ~= nil and targets[#targets].time or 0
    local stayingTime = max(now + shortestStay, min(now + longestStay, lastTime))
    local places = FindPlaces(targets, x, y, reach, backX, backY)
    local best, bestWorth = nil, -huge

    for _, candidate in ipairs(places) do
        local arrivalTime = now + sqrt((candidate.x - heroX) ^ 2 + (candidate.y - heroY) ^ 2) / heroSpeed
        local leavingTime = max(arrivalTime + shortestStay, stayingTime)
        local blockingCost = GetBlockingCost(candidate)
        local gain = GetGain(targets, x, y, reach, candidate, arrivalTime) - blockingCost
        local worth = gain

        if worth > bestWorth then
            worth = worth - danger.AddLosses(candidate.x, candidate.y, arrivalTime, leavingTime, positioning.tolerance, worth - bestWorth)
        end

        candidate.gain, candidate.worth, candidate.blockingCost, candidate.arrivalTime, candidate.leavingTime = gain, worth, blockingCost, arrivalTime, leavingTime

        if worth > bestWorth then
            candidate.isBlocked = not HoN.IsWalkable(Vector3.Create(candidate.x, candidate.y))

            if not candidate.isBlocked then
                best, bestWorth = candidate, worth
            end
        end
    end

    object.journal.NotePlace(best, places, dangers, danger.GetDamageOf, positioning.tolerance)

    return best, bestWorth
end

-- Returns Where The Hero Stands That Judges The Chosen Place As Badly As Its Level Does, Which Is Only Beside It If The Hero Loses Nothing More There
local function Misjudge()
    local offset = levels.GetDistanceError('place', act)
    local x, y = chosen.x + offset.x, chosen.y + offset.y
    local leavingTime = now + longestStay

    if danger.AddLosses(x, y, now, leavingTime, positioning.tolerance, huge) > danger.AddLosses(chosen.x, chosen.y, now, leavingTime, positioning.tolerance, huge) then
        return Vector3.Create(chosen.x, chosen.y)
    end

    return Vector3.Create(x, y)
end

-- Returns Where The Hero Stands Until Its Next Swing, Or Nothing If It Does Not Matter Or No Place Is Any Good
function positioning.GetPlace()
    local lane, time = object.brain.lane, HoN.GetGameTime()

    FollowMeeting(lane)

    -- A Frame In Which The Bot Has Looked At Everybody Has Done Enough
    if hero == nil or time < nextWeighingTime or time == now then
        return place
    end

    nextWeighingTime = time + weighingInterval

    local targets = FindTargets(object.brain.plan)
    local goal = targets[1] or focus

    if goal == nil then
        isDeadly = false

        return place
    end

    local reach = targets[1] ~= nil and targets[1].reach or hero:GetAttackRange() + 2 * hero:GetBoundsRadius() * object.attack.cornerDistance
    local backX, backY = GetWayBack(lane, goal)
    local best = Weigh(targets, goal.x, goal.y, reach, backX, backY)

    isDeadly = best == nil

    if best == nil then
        -- Where No Place Is Any Good, The Hero At Least Does Not Stay
        chosen, place = nil, retreat or place

        return place
    elseif chosen == nil or best.x ~= chosen.x or best.y ~= chosen.y then
        local formerAct = act

        -- A Hero That Stays Knows Where It Is
        chosen, act = best, not best.isHere and (targets[1] ~= nil and targets[1].unit or positioning) or nil

        -- As Long As There Is No Creep, The Hero Errs In The Same Way Wherever It Goes, But Not For The Whole Match
        if formerAct == positioning and act ~= positioning then
            levels.Forget('place', positioning)
        end
    end

    -- What The Hero Loses Beside The Place Can Change While It Is On Its Way
    place = act ~= nil and Misjudge() or Vector3.Create(chosen.x, chosen.y)

    return place
end

-- Returns Whether The Hero Dies Wherever It Stands On The Lane
function positioning.IsDeadly()
    return isDeadly
end
