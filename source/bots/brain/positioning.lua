-- Where The Hero Stands Until Its Next Swing: Where It Can Take The Most, Less What It Loses There

local object = getfenv(0).object

object.positioning = {}

local positioning = object.positioning

-- A Hero That Is No Farther From Where It Should Be Than This Stays Where It Is, In Game Units
positioning.tolerance = 50

-- How Much Better Another Place Has To Be Than The One Where The Hero Is Or Is Going, In Gold
positioning.movingWorth = 4

local forecast, health, levels, map, sight = object.forecast, object.health, object.levels, object.map, object.sight

-- Weighing Places In Every Frame Would Only Take Time, In Milliseconds
local weighingInterval = 250
local nextLookingTime, nextWeighingTime = 0, 0

-- How Much Later Than Planned A Swing At A Creep Can Begin At Most, And How Early The Hero Likes To Be There, In Milliseconds
local latestDelay, spareTime = 500, 200

-- What It Costs To Stand In The Way Of A Creep Of The Own Team, And For How Long The Creep Is Taken To Walk On, In Milliseconds
local blockingWorth, blockingTime = 8, 1000

-- For How Long A Place Is Judged At Least And At Most, In Milliseconds
local shortestStay, longestStay = 2000, 5000

-- How Far Behind The Place From Where It Strikes The Hero Waits At Most, And How Far Behind The Creeps It Is Safe, In Game Units
local waitingDistance, safeDistance = 400, 1200

-- How Far Back On Its Lane The Hero Is Safe From Every Tower That It Has Passed, In Game Units
local retreatingDistance = 3000

-- How Nearly A Creep Of The Jungle Has To Walk Towards The Hero To Come After It, As The Cosine Of The Angle Between The Two Directions
local comingShare = 0.5

-- How Far The Hero Steps Aside For A Creep Of The Own Team, In Game Units
local sideStep = 100

-- On Which Sides Of A Creep The Hero Can Stand, As Shares Of The Direction Home And Of The One Across It
local sides = { { along = 1, beside = 0 }, { along = 0.5, beside = 0.866 }, { along = 0.5, beside = -0.866 } }

-- Towers And Camps Of The Jungle Farther Away Than This Do Not Matter Yet, In Game Units
local seeingDistance = 3000

-- How Much Nearer To A Creep Than Its Reach The Hero Stands, And Into Which Pieces It Divides A Way, In Game Units
local spareReach, pieceLength = 20, 200

-- The Meeting Of The Creeps Can Move By This Much Before The Hero Follows, In Game Units, And When It Jumps Farther Than It Can Walk, It Has To Stay There For This Long, In Milliseconds
local followingDistance, jumpingDistance, settlingTime = 250, 700, 2000

-- Whoever Has Attacked The Hero Can Turn Away For A Moment, And Still Chases It For This Long, In Milliseconds
local chasingTime = 2000

-- Which Shares Of A Time Are Tried When The Bot Asks How Long Nobody Hits The Hero
local quietShares = { 1, 0.5, 0.25 }

local abs, ceil, floor, huge, max, min, sqrt = math.abs, math.ceil, math.floor, math.huge, math.max, math.min, math.sqrt

-- What Holds At The Last Look: The Time, The Hero And How It Moves, And Everybody Who Could Attack It
local now, hero, heroX, heroY, heroSpeed = 0, nil, 0, 0, 0
local dangers = {}

-- The Towers Nearby That Nobody Of The Team Sees, So That Nobody Knows Whom They Attack
local unseenTowers = {}

-- Where The Hero Stands On Its Lane Just Out Of The Reach Of Each Tower Nearby
local towerFronts = {}

-- The Creeps Of The Own Team That Are Walking, With Where To
local walkers = {}

-- How Many Units Attacked The Hero At The Last Look, How Many Looks There Were, And When Somebody Who Can Walk Has Attacked It Last
local attackerCount, lookCount, chasedTime = 0, 0, -huge

-- When Each Unit Has Last Attacked The Hero Or Come After It, As Long As Anybody Still Knows The Unit
local pursuitTimes = setmetatable({}, { __mode = 'k' })

-- The Place That Was Chosen Last, For Which Act The Hero Misjudges It, Where It Goes Because Of That, And Whether It Dies Wherever It Stands
local chosen, act, place
local isDeadly = false

-- Where The Hero Expects The Next Creeps, On Which Lane, And Where They Have Jumped To Since When
local focus, focusLane, jumpedTo, jumpedTime

-- Where The Hero Goes Back To From Every Place Sooner Or Later
local retreat

-- Where The Hero Is After Each Piece Of The Way That Is Judged, When, And How Long It Walks On That Piece
local piecesX, piecesY, pieceTimes, pieceDurations = {}, {}, {}, {}

-----------------------------------------------------------------------------
-- What The Hero Loses At A Place
-----------------------------------------------------------------------------

-- Returns How High A Unit Ranks A Target At This Distance Between Their Corners; "sight.FindFoe" Counts In The Same Way, But Has To Be Too Fast To Call This
local function GetRank(actor, ranks, gap, isTarget)
    local rank = -huge

    if gap <= actor.aggroRange then
        rank = ranks.aggro - gap / actor.aggroRange
    end

    if gap <= actor.attackRange then
        rank = max(rank, ranks.attack - gap / actor.attackRange, isTarget and ranks.current or -huge)
    end

    if gap <= actor.proximityRange then
        rank = max(rank, ranks.proximity - gap / actor.proximityRange)
    end

    return rank
end

-- Returns Whom A Unit Can Attack Instead Of The Hero, Each With Its "rank" And With When It Is Dead At The Earliest If No Player Strikes Again, As "deathTime", Which Nobody Knows Beyond The Forecast, And How The Unit Ranks The Hero
local function FindGuards(scene, actor, heroActor, deathTimes, future)
    -- The Unit Itself Can Hold The Enemies That Another Bot Has Found In Its Own Scene Since
    local enemies, guards, heroRanks = scene.enemies[actor], {}, nil

    for index = 1, #enemies, 2 do
        local other, ranks = enemies[index], enemies[index + 1]

        if other == heroActor then
            heroRanks = ranks
        elseif not other.isPlayers then
            local gap = max(0, sqrt((other.startX - actor.startX) ^ 2 + (other.startY - actor.startY) ^ 2) - other.corner - actor.corner)
            local rank = GetRank(actor, ranks, gap, other.unit == actor.targetUnit)

            if rank > -huge then
                -- Many Units Can Have The Same Guard
                deathTimes[other] = deathTimes[other] or other.isCreep and forecast.GetDeathTime(other.unit, future) or now + sight.horizon
                table.insert(guards, { rank = rank, deathTime = deathTimes[other] })
            end
        end
    end

    return guards, heroRanks
end

-- Returns Whether A Creep Of The Jungle Comes After The Hero, Which It Names As Its Target Only When It Swings
local function IsComing(actor, heroActor)
    local wayX, wayY = heroX - actor.startX, heroY - actor.startY
    local distance, stride = sqrt(wayX ^ 2 + wayY ^ 2), sqrt(actor.movementX ^ 2 + actor.movementY ^ 2)
    local limit = max(actor.aggroRange, actor.attackRange) + actor.corner + heroActor.corner

    return stride > 0 and distance <= limit and wayX * actor.movementX + wayY * actor.movementY > comingShare * distance * stride
end

-- Notes That Somebody Who Can Walk Is After The Hero
local function NotePursuit(actor)
    chasedTime, pursuitTimes[actor] = now, now
end

-- Notes A Unit That Could Attack The Hero, And Returns What Is Known About It As A Danger; "damages" Holds What A Hit Of Each Kind Of Unit Does
local function AddDanger(scene, heroActor, actor, isAttacking, damages)
    -- Units Of A Kind Do The Same Damage, And Working It Out Is Dear
    if damages[actor.kind] == nil then
        local _, highest = sight.GetHit(actor, heroActor)

        damages[actor.kind] = highest
    end

    -- A Unit That Fights Stays Where It Is, And One Of The Jungle Only Walks To Attack Somebody Or To Return To Its Camp
    local isPassing = actor.isOfLane and actor.targetUnit == nil

    local danger = {
        actor = actor,
        x = actor.startX,
        y = actor.startY,
        speedX = isPassing and actor.movementX / object.attack.stepLength or 0,
        speedY = isPassing and actor.movementY / object.attack.stepLength or 0,
        corner = actor.corner + heroActor.corner,
        range = actor.attackRange,
        -- A Unit That Can Walk Comes Nearer Until It Notices The Hero
        limit = actor.isBuilding and actor.attackRange or max(actor.aggroRange, actor.attackRange),
        speed = actor.stride > 0 and actor.stride / object.attack.stepLength or nil,
        damage = damages[actor.kind],
        actionTime = actor.actionTime,
        cooldown = actor.cooldown,
        readyTime = scene.time + actor.firstReadyStep * object.attack.stepLength,
        deathTime = huge,
        isAttacking = isAttacking
    }

    table.insert(dangers, danger)

    return danger
end

-- Has A Creep Of The Jungle Count Like A Tower That Reaches As Far As The Creep Notices Somebody, Since It Stays In Its Camp Until Then
local function KeepInCamp(danger)
    danger.speed, danger.range, danger.limit = nil, danger.actor.aggroRange, danger.actor.aggroRange
end

-- Notes Everybody Who Could Attack The Hero: Towers And Creeps, And An Enemy Hero Only If It Already Does
local function LookAtDangers(scene, heroActor)
    local damages, deathTimes, future = {}, {}, forecast.LeaveOutPlayers(true)

    dangers, unseenTowers, towerFronts, walkers, attackerCount = {}, {}, {}, {}, 0
    sight.FindAllEnemies(scene)

    for _, tower in ipairs(map.GetEnemyTowers()) do
        if Vector3.Distance2D(tower.position, hero:GetPosition()) < seeingDistance then
            local reach = tower.reach + heroActor.corner
            local distance = object.brain.lane and map.GetLaneDistance(object.brain.lane, tower.position)

            if scene.byUnit[tower.unit] == nil then
                table.insert(unseenTowers, { x = tower.position.x, y = tower.position.y, reach = reach })
            end

            if distance then
                table.insert(towerFronts, map.GetLanePosition(object.brain.lane, max(0, distance - reach - 2 * positioning.tolerance)))
            end
        end
    end

    for _, actor in ipairs(scene.actors) do
        local isAttacking = actor.targetUnit == hero

        if not actor.isOwn and actor.canStrike and (isAttacking or not actor.isPlayers) then
            local danger = AddDanger(scene, heroActor, actor, isAttacking, damages)

            if not actor.isPlayers then
                danger.guards, danger.heroRanks = FindGuards(scene, actor, heroActor, deathTimes, future)
            end

            if actor.isCreep then
                danger.deathTime = select(2, forecast.GetDeathTime(actor.unit, future)) or huge
            end

            if actor.isCreep and not actor.isOfLane and not isAttacking then
                KeepInCamp(danger)
            end

            attackerCount = attackerCount + (isAttacking and 1 or 0)

            if isAttacking and not actor.isBuilding then
                NotePursuit(actor)
            end
        elseif actor.isOwn and actor.isOfLane and actor.targetUnit == nil then
            local stride = sqrt(actor.movementX ^ 2 + actor.movementY ^ 2)

            if stride > 0 then
                table.insert(walkers, {
                    x = actor.startX,
                    y = actor.startY,
                    directionX = actor.movementX / stride,
                    directionY = actor.movementY / stride,
                    distance = actor.stride / object.attack.stepLength * blockingTime,
                    width = actor.corner + heroActor.corner
                })
            end
        end
    end

    for _, actor in ipairs(scene.bystanders) do
        if actor.canStrike and sqrt((actor.startX - heroX) ^ 2 + (actor.startY - heroY) ^ 2) < seeingDistance then
            -- Nobody Knows Whether One That Is Out Of Sight Still Comes
            if actor.time >= scene.time and IsComing(actor, heroActor) then
                NotePursuit(actor)
            end

            -- A Creep That Has Just Given Up Would Otherwise Look Like One That Stands In Its Camp, Right Beside The Hero
            local isFollowing = now - (pursuitTimes[actor] or -huge) < chasingTime
            local danger = AddDanger(scene, heroActor, actor, isFollowing, damages)

            if not isFollowing then
                danger.isWaiting = true
                KeepInCamp(danger)
            end
        end
    end
end

-- Returns When A Unit Turns To A Hero At This Distance Between Their Corners, Which Is Once Nobody Is Left Whom It Would Rather Attack
local function FindTurningTime(danger, gap)
    if danger.isWaiting then
        return now
    elseif danger.guards == nil or danger.heroRanks == nil then
        return danger.isAttacking and now or huge
    end

    local rank = GetRank(danger.actor, danger.heroRanks, min(gap, danger.limit), danger.isAttacking)
    local turningTime = now

    for _, guard in ipairs(danger.guards) do
        if guard.rank >= rank and guard.deathTime > turningTime then
            turningTime = guard.deathTime
        end
    end

    return turningTime
end

-- Returns Where On A Straight Way Something Begins And Ends To Reach The Hero, As Distances From The Beginning, And How Near The Way Leads To It, Or Nothing If It Does Not Reach That Way
local function FindReachOnWay(fromX, fromY, toX, toY, x, y, reach)
    local length = sqrt((toX - fromX) ^ 2 + (toY - fromY) ^ 2)

    if length == 0 then
        return nil
    end

    local along = ((x - fromX) * (toX - fromX) + (y - fromY) * (toY - fromY)) / length
    local besideSquare = max(0, (x - fromX) ^ 2 + (y - fromY) ^ 2 - along ^ 2)

    if besideSquare >= reach ^ 2 then
        return nil
    end

    local half = sqrt(reach ^ 2 - besideSquare)
    local beginning, ending = max(0, along - half), min(length, along + half)

    if beginning >= ending then
        return nil
    end

    return beginning, ending, sqrt(besideSquare)
end

-- Returns How Much Damage A Tower Does To A Hero At Most That Walks Past It On A Straight Way, Once Nobody Keeps It Busy Any More, Or At Once If That Does Not Count
local function GetDamageOfTowerOnWay(danger, fromX, fromY, toX, toY, startTime, isKeptBusy)
    local beginning, ending, nearest = FindReachOnWay(fromX, fromY, toX, toY, danger.x, danger.y, danger.range + danger.corner)

    if beginning == nil then
        return 0
    end

    local turningTime = isKeptBusy and FindTurningTime(danger, max(0, nearest - danger.corner)) or now
    local strikingTime = max(startTime + beginning / heroSpeed, turningTime, danger.readyTime) + danger.actionTime
    local endingTime = startTime + ending / heroSpeed

    if strikingTime > endingTime then
        return 0
    end

    return danger.damage * (floor((endingTime - strikingTime) / danger.cooldown) + 1)
end

-- Returns How Much Damage A Unit Does To A Hero At Most That Stands No Farther From A Place Than "tolerance", From When It Arrives There Until It Leaves
local function GetDamageOf(danger, x, y, arrivalTime, leavingTime, tolerance)
    local gap = max(0, sqrt((x - danger.x) ^ 2 + (y - danger.y) ^ 2) - danger.corner - tolerance)
    local walkingTime = 0

    if danger.speed ~= nil then
        walkingTime = max(0, gap - danger.range) / danger.speed
    elseif gap > danger.range then
        -- The Hero Can Pass The Tower On Its Way To The Place, And On Its Way Back, When Nobody Knows Whether The Creeps That Keep The Tower Busy Still Live
        -- A Camp Of The Jungle That Fights Counts Only On The Way To The Place, Since The Hero Would Otherwise Give Up The Creeps In Front Of It, And Run Right Into The Camp Just When That Gets Free
        local isOnWayBack = retreat ~= nil and (danger.actor.isBuilding or danger.isWaiting)

        return GetDamageOfTowerOnWay(danger, heroX, heroY, x, y, now, true) + (isOnWayBack and GetDamageOfTowerOnWay(danger, x, y, retreat.x, retreat.y, leavingTime) or 0)
    else
        -- The Hero Has To Walk Into The Reach Of A Tower And Out Of It Again, Which Takes Longer From Behind The Tower
        local reach, shortest = danger.range + danger.corner, danger.range - gap
        local beginning, ending = FindReachOnWay(heroX, heroY, x, y, danger.x, danger.y, reach)
        local entering, leaving = beginning ~= nil and max(shortest, ending - beginning) or shortest, shortest

        if retreat ~= nil then
            leaving = max(leaving, select(2, FindReachOnWay(x, y, retreat.x, retreat.y, danger.x, danger.y, reach)) or 0)
        end

        arrivalTime, leavingTime = max(now, arrivalTime - entering / heroSpeed), leavingTime + leaving / heroSpeed
    end

    -- Most Units Are Too Far Away, Whomever They Attack
    if max(now, arrivalTime) + walkingTime + danger.actionTime > leavingTime then
        return 0
    end

    local strikingTime = max(FindTurningTime(danger, gap), arrivalTime) + walkingTime
    local firstTime = max(strikingTime, danger.readyTime) + danger.actionTime
    local lastTime = min(leavingTime, danger.deathTime)

    if firstTime > lastTime then
        return 0
    end

    return danger.damage * (floor((lastTime - firstTime) / danger.cooldown) + 1)
end

-- Returns Whether A Tower Reaches A Place, Or What Is No Farther From It Than "tolerance", That Nobody Of The Team Sees
local function IsUnderUnseenTower(x, y, tolerance)
    for _, tower in ipairs(unseenTowers) do
        if (x - tower.x) ^ 2 + (y - tower.y) ^ 2 <= (tower.reach + tolerance) ^ 2 then
            return true
        end
    end

    return false
end

-- Returns Whether A Straight Way Leads Past A Tower That Nobody Of The Team Sees; A Hero That Is Already Under It Has To Get Away
local function PassesUnseenTower(fromX, fromY, toX, toY)
    for _, tower in ipairs(unseenTowers) do
        local beginning = FindReachOnWay(fromX, fromY, toX, toY, tower.x, tower.y, tower.reach)

        if beginning ~= nil and beginning > 0 then
            return true
        end
    end

    return false
end

-- Returns How Much Damage The Hero Takes At Most At A Place, From When It Arrives There Until It Leaves
function positioning.GetDamageAt(x, y, arrivalTime, leavingTime)
    local damage = IsUnderUnseenTower(x, y, 0) and huge or 0

    for _, danger in ipairs(dangers) do
        damage = damage + GetDamageOf(danger, x, y, arrivalTime, leavingTime, 0)
    end

    return damage
end

-- Returns What The Hero Loses At Most Near A Place, In Gold, Where Nothing Is Worth Its Death; Stops Counting Once It Is More Than "limit"
local function AddLosses(x, y, arrivalTime, leavingTime, tolerance, limit)
    local damage, loss = 0, 0

    if IsUnderUnseenTower(x, y, tolerance) or PassesUnseenTower(heroX, heroY, x, y) or retreat ~= nil and PassesUnseenTower(x, y, retreat.x, retreat.y) then
        return huge
    end

    for _, danger in ipairs(dangers) do
        local added = GetDamageOf(danger, x, y, arrivalTime, leavingTime, tolerance)

        if added > 0 then
            damage = damage + added
            loss = health.GetCost(damage)

            if loss > limit then
                break
            end
        end
    end

    return loss
end

-- Returns What The Hero Loses Exactly At A Place At Most, From When It Arrives There Until It Leaves
function positioning.GetLoss(x, y, arrivalTime, leavingTime)
    return AddLosses(x, y, arrivalTime, leavingTime, 0, huge)
end

-- Returns Whether Somebody Attacks The Hero Who Can Go Along With It, Or Did So A Moment Ago
function positioning.IsChased()
    return now - chasedTime < chasingTime
end

-- Returns How Long The Hero Is In The Reach Of Towers That Nobody Of The Team Sees While It Walks Straight From One Place To Another
local function GetTimeUnderUnseenTowers(fromX, fromY, toX, toY)
    local time = 0

    for _, tower in ipairs(unseenTowers) do
        local beginning, ending = FindReachOnWay(fromX, fromY, toX, toY, tower.x, tower.y, tower.reach)

        time = time + (beginning ~= nil and (ending - beginning) / heroSpeed or 0)
    end

    return time
end

-- Returns How Much Damage The Hero Takes At Most On A Way That It Begins At This Time, From Corner To Corner, And How Much It Takes On Average, Which Tells Two Ways Apart That Are Both Deadly
-- It Can Take More If A Player Kills A Guard, Since Guards Count As If No Player Struck Again
-- Whoever Goes Along With The Hero Counts For No Longer Than "chasingDuration", In Milliseconds, If It Is Given, Wherever The Way Leads
-- Nobody Knows How Much A Tower Does That Nobody Sees, So The Way Is Deadly Then, And Every Millisecond In The Reach Of The Tower Counts For A Point Of Damage On Average
function positioning.GetDamageOnWay(way, startTime, chasingDuration)
    local highest, average = 0, 0
    local unseenTime, count, time = 0, 0, startTime

    -- The Same For Every Danger, And Plain Numbers, Since Vectors Would Be Dear Here
    for corner = 2, #way do
        local fromX, fromY, toX, toY = way[corner - 1].x, way[corner - 1].y, way[corner].x, way[corner].y
        local distance = sqrt((toX - fromX) ^ 2 + (toY - fromY) ^ 2)
        local pieceCount = max(1, ceil(distance / pieceLength))
        local pieceTime = distance / pieceCount / heroSpeed
        local stepX, stepY = (toX - fromX) / pieceCount, (toY - fromY) / pieceCount

        for index = 1, pieceCount do
            count, time = count + 1, time + pieceTime
            piecesX[count], piecesY[count], pieceTimes[count], pieceDurations[count] = fromX + stepX * index, fromY + stepY * index, time, pieceTime
        end

        unseenTime = unseenTime + GetTimeUnderUnseenTowers(fromX, fromY, toX, toY)
    end

    for _, danger in ipairs(dangers) do
        local noticedTime = 0

        -- Whoever Attacks The Hero Already Goes Along With It, Wherever It Turns
        local isFollowing = danger.isAttacking and not danger.actor.isBuilding
        local nearestGap = isFollowing and max(0, sqrt((heroX - danger.x) ^ 2 + (heroY - danger.y) ^ 2) - danger.corner) or huge
        local endingTime = isFollowing and chasingDuration ~= nil and startTime + chasingDuration or huge

        for index = 1, count do
            local pieceTime = pieceTimes[index]
            local gap = max(0, sqrt((piecesX[index] - danger.x - danger.speedX * (pieceTime - now)) ^ 2 + (piecesY[index] - danger.y - danger.speedY * (pieceTime - now)) ^ 2) - danger.corner)

            gap = min(gap, nearestGap)

            if gap <= danger.limit and FindTurningTime(danger, gap) <= pieceTime then
                noticedTime = noticedTime + max(0, min(pieceDurations[index], pieceDurations[index] + endingTime - pieceTime))
            end
        end

        -- The Damage Can Be Endless, Since Nobody Knows It Of Some Units, And No Time At All Of That Would Be No Number
        if noticedTime > 0 then
            highest = highest + danger.damage * ceil(noticedTime / danger.cooldown)
            average = average + danger.damage * noticedTime / danger.cooldown
        end
    end

    return unseenTime > 0 and huge or highest, average + unseenTime
end

-- Takes In Who Could Attack The Hero, Which Is To Be Called In Every Frame Before The Questions About Places
function positioning.Update()
    local scene = forecast.GetScene()

    hero = object:GetHeroUnit()

    if scene == nil or scene.byUnit[hero] == nil then
        hero, dangers, unseenTowers, towerFronts, chosen, place, focus, retreat, isDeadly, nextLookingTime, chasedTime = nil, {}, {}, {}, nil, nil, nil, nil, false, 0, -huge

        return
    end

    local count = 0

    for _, actor in ipairs(scene.actors) do
        count = count + (actor.targetUnit == hero and not actor.isOwn and 1 or 0)
    end

    -- Whoever Turns To The Hero Changes Everything At Once
    if scene.time < nextLookingTime and count <= attackerCount then
        return
    end

    local heroActor = scene.byUnit[hero]

    now, nextLookingTime = scene.time, scene.time + weighingInterval
    heroX, heroY, heroSpeed = heroActor.startX, heroActor.startY, hero:GetMoveSpeed() / 1000
    lookCount = lookCount + 1
    LookAtDangers(scene, heroActor)
end

-- Returns The Number Of The Last Look, After Which All Answers About Losses Can Be Others
function positioning.GetLookCount()
    return lookCount
end

-----------------------------------------------------------------------------
-- Where It Is Best To Stand
-----------------------------------------------------------------------------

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

        return 0, 0
    end

    retreat = map.GetLanePosition(lane, max(0, distance - retreatingDistance))

    local here, behind = map.GetLanePosition(lane, distance), map.GetLanePosition(lane, max(0, distance - safeDistance))

    -- The Lane Does Not Lead Any Farther Back Than To Where It Begins, But The Creeps Of The Enemy Can Come Farther
    if distance == 0 and well then
        here, behind, retreat = Vector3.Create(position.x, position.y), well.position, well.position
    end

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
    local gain = (candidate.isKept and positioning.movingWorth or 0) - health.secondWorth * missing / heroSpeed / 1000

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
            worth = worth - AddLosses(candidate.x, candidate.y, arrivalTime, leavingTime, positioning.tolerance, worth - bestWorth)
        end

        candidate.gain, candidate.worth, candidate.blockingCost, candidate.arrivalTime, candidate.leavingTime = gain, worth, blockingCost, arrivalTime, leavingTime

        if worth > bestWorth then
            candidate.isBlocked = not HoN.IsWalkable(Vector3.Create(candidate.x, candidate.y))

            if not candidate.isBlocked then
                best, bestWorth = candidate, worth
            end
        end
    end

    object.journal.NotePlace(best, places, dangers, GetDamageOf, positioning.tolerance)

    return best, bestWorth
end

-- Returns Where The Hero Stands That Judges The Chosen Place As Badly As Its Level Does, Which Is Only Beside It If The Hero Loses Nothing More There
local function Misjudge()
    local offset = levels.GetDistanceError(act)
    local x, y = chosen.x + offset.x, chosen.y + offset.y
    local leavingTime = now + longestStay

    if AddLosses(x, y, now, leavingTime, positioning.tolerance, huge) > AddLosses(chosen.x, chosen.y, now, leavingTime, positioning.tolerance, huge) then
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
        -- A Hero That Stays Knows Where It Is
        chosen, act = best, not best.isHere and (targets[1] ~= nil and targets[1].unit or positioning) or nil
    end

    -- What The Hero Loses Beside The Place Can Change While It Is On Its Way
    place = act ~= nil and Misjudge() or Vector3.Create(chosen.x, chosen.y)

    return place
end

-- Returns Whether The Hero Dies Wherever It Stands On The Lane
function positioning.IsDeadly()
    return isDeadly
end

-- Returns Whether Anybody But A Creep Hits The Hero Within This Time, Where It Is Or Where It Goes
local function IsHitByOthers(duration)
    for _, danger in ipairs(dangers) do
        if not danger.actor.isCreep and (GetDamageOf(danger, heroX, heroY, now, now + duration, 0) > 0 or place ~= nil and GetDamageOf(danger, place.x, place.y, now, now + duration, positioning.tolerance) > 0) then
            return true
        end
    end

    return false
end

-- Returns About How Long It Takes, At Most This Long, Until Anybody But A Creep Hits The Hero
function positioning.GetQuietTime(duration)
    for _, share in ipairs(quietShares) do
        if not IsHitByOthers(duration * share) then
            return duration * share
        end
    end

    return 0
end
