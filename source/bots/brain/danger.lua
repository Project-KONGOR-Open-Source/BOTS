-- What The Hero Loses At A Place And On A Way: Who Could Attack It There, And When

local object = getfenv(0).object

object.danger = {}

local forecast, health, map, sight = object.forecast, object.health, object.map, object.sight

-- Looking At Everybody In Every Frame Would Only Take Time, In Milliseconds
local lookingInterval = 250
local nextLookingTime = 0

-- How Nearly A Creep Of The Jungle Has To Walk Towards The Hero To Come After It, As The Cosine Of The Angle Between The Two Directions
local comingShare = 0.5

-- For How Long A Creep Of The Own Team Is Taken To Walk On, In Milliseconds
local blockingTime = 1000

-- Towers And Camps Of The Jungle Farther Away Than This Do Not Matter Yet, In Game Units
local seeingDistance = 3000

-- Into Which Pieces The Hero Divides A Way, In Game Units
local pieceLength = 200

-- Whoever Has Attacked The Hero Can Turn Away For A Moment, And Still Chases It For This Long, In Milliseconds
local chasingTime = 2000

-- Which Shares Of A Time Are Tried When The Bot Asks How Long Nobody Hits The Hero
local quietShares = { 1, 0.5, 0.25 }

local ceil, floor, huge, max, min, sqrt = math.ceil, math.floor, math.huge, math.max, math.min, math.sqrt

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

-- Where The Hero Goes Back To From Every Place Sooner Or Later
local retreat

-- Where The Hero Is After Each Piece Of The Way That Is Judged, When, And How Long It Walks On That Piece
local piecesX, piecesY, pieceTimes, pieceDurations = {}, {}, {}, {}

-- What Everybody Else Can Ask For Of All That, Which Is Another Table After Each Look
local look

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

-- Returns Until When Somebody Keeps Others Busy Who Would Attack The Hero Otherwise; Nobody Can Rely On A Creep Of Which The Forecast Cannot Tell When It Dies, Such As One That Has Gone Out Of Sight
local function GetGuardDeath(guard, future)
    local deathTime = guard.isCreep and forecast.GetDeathTime(guard.unit, future)

    if guard.isCreep and deathTime == false then
        return now
    end

    return deathTime or now + sight.horizon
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
                if deathTimes[other] == nil then
                    deathTimes[other] = GetGuardDeath(other, future)
                end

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
                table.insert(towerFronts, map.GetLanePosition(object.brain.lane, max(0, distance - reach - 2 * object.positioning.tolerance)))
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
                -- Whoever Can Outlive The Forecast, Or Of Whom It Cannot Tell, Is Dangerous For As Long As The Hero Is There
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

object.danger.GetDamageOf = GetDamageOf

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
function object.danger.GetDamageAt(x, y, arrivalTime, leavingTime)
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

object.danger.AddLosses = AddLosses

-- Returns What The Hero Loses Exactly At A Place At Most, From When It Arrives There Until It Leaves
function object.danger.GetLoss(x, y, arrivalTime, leavingTime)
    return AddLosses(x, y, arrivalTime, leavingTime, 0, huge)
end

-- Returns Whether Somebody Attacks The Hero Who Can Go Along With It, Or Did So A Moment Ago
function object.danger.IsChased()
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
function object.danger.GetDamageOnWay(way, startTime, chasingDuration)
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

-- Returns Whether Anybody But A Creep Hits The Hero Within This Time, Where It Is Or Where It Goes
local function IsHitByOthers(duration)
    local place = object.brain.destination

    for _, danger in ipairs(dangers) do
        if not danger.actor.isCreep and (GetDamageOf(danger, heroX, heroY, now, now + duration, 0) > 0 or place ~= nil and GetDamageOf(danger, place.x, place.y, now, now + duration, object.positioning.tolerance) > 0) then
            return true
        end
    end

    return false
end

-- Returns About How Long It Takes, At Most This Long, Until Anybody But A Creep Hits The Hero
function object.danger.GetQuietTime(duration)
    for _, share in ipairs(quietShares) do
        if not IsHitByOthers(duration * share) then
            return duration * share
        end
    end

    return 0
end

-- Takes In Who Could Attack The Hero, Which Is To Be Called In Every Frame Before The Questions About Places
function object.danger.Update()
    local scene = forecast.GetScene()

    hero = object:GetHeroUnit()

    if scene == nil or scene.byUnit[hero] == nil then
        hero, dangers, unseenTowers, towerFronts, retreat, look, nextLookingTime, chasedTime = nil, {}, {}, {}, nil, nil, 0, -huge

        return
    end

    local count = 0

    for _, actor in ipairs(scene.actors) do
        count = count + (actor.targetUnit == hero and not actor.isOwn and 1 or 0)
    end

    -- Whoever Turns To The Hero Changes Everything At Once, And So Does Another Hero
    if look ~= nil and look.hero == hero and scene.time < nextLookingTime and count <= attackerCount then
        return
    end

    local heroActor = scene.byUnit[hero]

    now, nextLookingTime = scene.time, scene.time + lookingInterval
    heroX, heroY, heroSpeed = heroActor.startX, heroActor.startY, hero:GetMoveSpeed() / 1000
    lookCount = lookCount + 1
    LookAtDangers(scene, heroActor)
    look = { time = now, hero = hero, x = heroX, y = heroY, speed = heroSpeed, dangers = dangers, towerFronts = towerFronts, walkers = walkers }
end

-- Returns What Holds At The Last Look: Its "time", The "hero", Where It Is, And Its "speed", The "dangers" As "AddDanger" Notes Them, And The "towerFronts" And The "walkers" Nearby, Or Nothing Without A Hero
function object.danger.GetLook()
    return look
end

-- Notes Where The Hero Goes Back To From Every Place Sooner Or Later, If That Is Known
function object.danger.SetRetreat(position)
    retreat = position
end

-- Returns The Number Of The Last Look, After Which All Answers About Losses Can Be Others
function object.danger.GetLookCount()
    return lookCount
end
