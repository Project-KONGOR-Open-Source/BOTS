-- What The Bot Sees Of The Fights Around Its Hero, And Remembers Of Them: Who Attacks Whom, When Everybody Strikes, And What Is In The Air

local object = getfenv(0).object

object.sight = {}

local sight = object.sight

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, buildings, heroes, alive = 0x01, 0x02, 0x04, 0x20

-- The Match Goes On In Steps, And Everything Here Is Counted In Them, From The Present One, Which Is The Step 0
local stepLength, CountSteps = object.attack.stepLength, object.attack.CountSteps

-- How Far Ahead The Forecast Reaches, And How Long The Bot Remembers Who Went Out Of Sight
local horizon = 6000

sight.horizon = horizon

-- Bots Whose Heroes Are No Farther Apart Than This Share A Forecast, In Game Units
local sharedDistance = 500

local ceil, floor, max, sqrt = math.ceil, math.floor, math.max, math.sqrt

-- Returns What Is Known About A Unit, With What Never Changes About It
local function GetActor(known, unit)
    local uniqueID = unit:GetUniqueID()

    if known[uniqueID] ~= nil then
        return known[uniqueID]
    end

    local projectileSpeed = object.attack.GetProjectileSpeed(unit)
    local projectileName, forwardOffset = object.attack.GetProjectile(unit)

    known[uniqueID] = {
        unit = unit,
        isBuilding = unit:IsBuilding(),
        corner = unit:GetBoundsRadius() * object.attack.cornerDistance,
        aggroRange = object.attack.GetAggroRange(unit) or 0,
        projectileDistance = projectileSpeed ~= nil and projectileSpeed * stepLength / 1000 or nil,
        forwardOffset = forwardOffset,
        projectileName = projectileName,
        damages = {},
        -- What Is In The Air On Its Way To The Unit
        flights = {}
    }

    return known[uniqueID]
end

-- Counts From The Beginning Of A Unit's Last Swing When It Strikes, If It Has Not Done So Yet, When It Can Do Something Else, And When It Can Swing Again
local function CountFromSwing(actor, swingTime, time, isSwinging)
    actor.countedTime = time
    actor.swingTime = swingTime
    actor.firstSwingStep = floor((swingTime - time) / stepLength + 0.5)
    actor.hitStep = isSwinging and CountSteps(swingTime + actor.actionTime - time) or nil
    actor.freeStep = CountSteps(swingTime + actor.duration - time)
    actor.firstReadyStep = CountSteps(swingTime + actor.cooldown - time)
end

-- Notes How A Unit Is At Present, And Returns Whether The Bot Can Tell
local function LookAt(actor, time)
    local unit = actor.unit
    local timing = unit:GetAttackTiming()

    -- A Tower Out Of Sight Is On The Map, But Tells Nothing
    if timing == nil then
        return false
    end

    local position, heading, targetUnit = unit:GetPosition(), unit:GetHeading(), unit:GetAttackTarget()

    -- What It Has Walked Since The Last Step Tells Where It Is Going
    local isKnown = actor.time ~= nil and time - actor.time == stepLength

    actor.movementX, actor.movementY = isKnown and position.x - actor.startX or 0, isKnown and position.y - actor.startY or 0
    actor.time = time

    -- A Player Can Take Over A Creep, And What A Player Controls Does What The Player Wants
    actor.team = unit:GetTeam()
    actor.isOwn = actor.team == object:GetTeam()
    actor.isPlayers = not actor.isBuilding and (unit:IsHero() or unit:GetOwnerPlayerID() ~= nil)
    actor.isCreep = not actor.isBuilding and not actor.isPlayers

    actor.startX, actor.startY = position.x, position.y
    actor.headingX, actor.headingY = heading.x, heading.y
    actor.stride = (actor.isBuilding or unit:IsImmobilized()) and 0 or unit:GetMoveSpeed() * stepLength / 1000
    actor.health, actor.maxHealth = unit:GetHealth(), unit:GetMaxHealth()
    actor.healing = unit:GetHealthRegen() * stepLength / 1000
    actor.reach = unit:GetAttackRange() + actor.corner
    actor.actionTime, actor.duration, actor.cooldown = unit:GetAdjustedAttackActionTime(), unit:GetAdjustedAttackDuration(), unit:GetAdjustedAttackCooldown()
    actor.actionSteps, actor.durationSteps, actor.cooldownSteps = CountSteps(actor.actionTime), CountSteps(actor.duration), CountSteps(actor.cooldown)
    actor.canStrike = not unit:IsStunned() and not unit:IsDisarmed()
    actor.damages = {}

    -- Only A Swing That Has Struck Costs A Cooldown, So This Is Whom The Unit Has Struck, Or Launched Its Projectile At, In The Last Step
    local hasStruck = isKnown and actor.hitStep ~= nil and timing.impactTime == nil and timing.readyTime ~= nil

    actor.struckUnit = hasStruck and actor.targetUnit or nil

    -- Between Two Swings A Unit May Name No Target, But Goes On With The One It Had If It Goes On At All
    if targetUnit ~= actor.targetUnit and (targetUnit ~= nil or timing.readyTime == nil) then
        actor.targetUnit, actor.nextUnit = targetUnit, nil
    end

    if timing.impactTime ~= nil then
        CountFromSwing(actor, timing.impactTime - actor.actionTime, time, true)
        actor.nextUnit = nil
    elseif timing.readyTime ~= nil then
        CountFromSwing(actor, timing.readyTime - actor.cooldown, time, false)
    else
        CountFromSwing(actor, time - max(actor.duration, actor.cooldown), time, false)
    end

    -- Whoever Attacks Is Seen Again With Its Next Hit, Or At Least Its Projectile Is, So A Player's Unit That Is Not Has Stopped
    actor.nextHitTime = actor.swingTime + (actor.hitStep == nil and max(actor.duration, actor.cooldown) or 0) + actor.actionTime

    return true
end

-- Takes A Unit That Went Out Of Sight For Still Attacking, And Returns Whether That Makes Sense
local function Remember(actor, time)
    if actor.countedTime == time then
        return true
    elseif actor.unit:GetHealth() ~= nil or actor.isPlayers and time - 2 * stepLength >= actor.nextHitTime then
        return false
    end

    actor.struckUnit = actor.hitStep == 0 and time - actor.countedTime == stepLength and actor.targetUnit or nil

    local cycle = max(actor.durationSteps, actor.cooldownSteps) * stepLength
    local swingTime = actor.swingTime + floor((time - actor.swingTime) / cycle) * cycle

    CountFromSwing(actor, swingTime, time, swingTime + actor.actionTime > time - stepLength)

    return true
end

-- Returns The Lowest And The Highest Damage That A Hit Does, Where One That Cannot Be Known Goes From Nothing To The Most That The Unit Was Seen To Do, Or To Any Damage At All
function sight.GetHit(actor, foe)
    local damage = actor.damages[foe]

    if damage == nil then
        local lowest, highest = object.attack.GetDamage(actor.unit, foe.unit)

        if lowest ~= nil then
            actor.highestDamage = max(actor.highestDamage or 0, highest)
        else
            lowest, highest = 0, actor.highestDamage or math.huge
        end

        damage = { lowest, highest }
        actor.damages[foe] = damage
    end

    return damage[1], damage[2]
end

-- Returns Where A Unit Is Once The Units Have Walked In A Step
function sight.GetPlace(actor, step)
    local walkStep = actor.walkStep

    if walkStep == nil or walkStep > step then
        return actor.x, actor.y
    end

    local count = step - walkStep + 1

    return actor.x + actor.strideX * count, actor.y + actor.strideY * count
end

-- Returns Whom A Unit Attacks By Itself, Which Is The Nearest Enemy Creep Or Else A Tower, And How Far Away That Is, Or Nothing And How Many Steps It Takes Until Somebody Can Be Near Enough
function sight.FindFoe(actors, actor, x, y, step)
    local team = actor.team
    local limit = actor.isBuilding and actor.reach or actor.aggroRange + actor.corner
    local creep, creepDistance = nil, math.huge
    local tower, towerDistance = nil, math.huge

    for index = 1, #actors do
        local other = actors[index]

        -- Nobody Attacks What Is Out Of The Sight Of Its Team
        if other.team ~= team and other.deathStep == nil and not other.isPlayers and (other.isInSight or not actor.isOwn) then
            local otherX, otherY = sight.GetPlace(other, step)
            local distance = sqrt((otherX - x) * (otherX - x) + (otherY - y) * (otherY - y)) - other.corner

            if other.isBuilding then
                if distance < towerDistance then
                    tower, towerDistance = other, distance
                end
            elseif distance < creepDistance then
                creep, creepDistance = other, distance
            end
        end
    end

    if creepDistance <= limit then
        return creep, creepDistance
    elseif towerDistance <= limit and actor.isCreep then
        return tower, towerDistance
    end

    return nil, creep ~= nil and ceil((creepDistance - limit) / (actor.stride + creep.stride)) or math.huge
end

-- Returns How Many Steps A Projectile Needs That Follows Its Target
function sight.CountFlight(fromX, fromY, toX, toY, movementX, movementY, forwardOffset, speed)
    local width = sqrt((toX - fromX) * (toX - fromX) + (toY - fromY) * (toY - fromY))

    if width == 0 then
        return 1
    end

    local leaving = ((toX - fromX) * movementX + (toY - fromY) * movementY) / width

    -- A Projectile That Starts Behind A Close Target Flies Back To It
    return max(1, ceil(math.abs(width - forwardOffset) / max(1, speed - leaving)))
end

-- Moves A Projectile That The Bot Does Not See On To The Present Step, And Returns Whether It Has Not Reached Its Target Yet
local function Fly(flight, target, distance)
    local deltaX, deltaY = target.startX - flight.x, target.startY - flight.y
    local width = sqrt(deltaX * deltaX + deltaY * deltaY)

    if width > 0 then
        flight.x, flight.y = flight.x + deltaX * distance / width, flight.y + deltaY * distance / width
    end

    return distance < width
end

-- Returns How Far A Projectile Is From Where It Would Be If It Were This Flight, Or Nothing If That Is Too Far
local function GetDeviation(flight, projectile)
    local deltaX, deltaY = projectile.position.x - flight.x, projectile.position.y - flight.y
    local deviation = sqrt(deltaX * deltaX + deltaY * deltaY)

    -- Where Exactly A Projectile Starts, And How Its Target Has Walked Meanwhile, Is Known Only Roughly
    return deviation <= 2 * flight.distance and deviation or nil
end

-- Notes A Projectile That A Unit Has Launched In The Last Step, In Which Neither Of The Two Has Moved Since
local function Launch(actor, target, projectiles, time)
    local lowest, highest = sight.GetHit(actor, target)
    local flight = {
        source = actor,
        isOwn = actor.isOwn,
        x = actor.startX,
        y = actor.startY,
        time = time,
        distance = actor.projectileDistance,
        lowest = lowest,
        highest = highest,
        -- What Was Launched Out Of Sight Is Only Supposed To Be There
        isSeen = actor.time == time,
        isListed = false
    }

    Fly(flight, target, actor.forwardOffset)

    -- The Look Of A Hero Can Change Its Projectile, Which Then Has Another Name
    local launchedName

    for _, projectile in ipairs(projectiles or {}) do
        if projectile.source == actor.unit and launchedName ~= actor.projectileName and GetDeviation(flight, projectile) ~= nil then
            launchedName = projectile.typeName
        end
    end

    actor.projectileName = launchedName or actor.projectileName
    flight.typeName = actor.projectileName
    table.insert(target.flights, flight)
end

-- Takes The Flight Of A Projectile Out Of Those Before, Which Is The Nearest One With Its Name And Source, Either Among Those That Were Listed Already Or Among Those That Were Not
local function TakeFlight(flights, projectile, isListed)
    local nearestIndex, nearestDeviation = nil, math.huge

    for index, flight in ipairs(flights) do
        local isSameSource = projectile.source == nil or flight.source ~= nil and projectile.source == flight.source.unit

        if flight.isListed == isListed and flight.typeName == projectile.typeName and isSameSource then
            local deviation = GetDeviation(flight, projectile)

            if deviation ~= nil and deviation < nearestDeviation then
                nearestIndex, nearestDeviation = index, deviation
            end
        end
    end

    return nearestIndex ~= nil and table.remove(flights, nearestIndex) or nil
end

-- Returns What A Projectile Does Whose Launch The Bot Has Not Seen
local function Identify(known, projectile, target, time)
    local source = projectile.source ~= nil and GetActor(known, projectile.source) or nil
    local lowest, highest = 0, nil

    if source == nil then
        -- Any Unit Out Of Sight With Such Projectiles Can Have Launched It
        for _, actor in pairs(known) do
            if actor.time ~= time and actor.projectileName == projectile.typeName and actor.team == projectile.team then
                highest = max(highest or 0, actor.highestDamage or math.huge)
            end
        end
    elseif source.projectileName == projectile.typeName then
        lowest, highest = sight.GetHit(source, target)
    end

    -- Nobody Knows What Else Is In The Air, Such As The Projectile Of An Ability
    return { source = source, isOwn = projectile.team == object:GetTeam(), lowest = lowest, highest = highest or math.huge }
end

-- Finds Out What Is On Its Way To A Creep, From What The Bot Sees In The Air, And From What It Knows To Have Been Launched
local function FollowFlights(known, target, projectiles, time)
    local former, flights = target.flights, {}

    for _, flight in ipairs(former) do
        flight.isFlying = flight.time == time or Fly(flight, target, flight.distance * (time - flight.time) / stepLength)
        flight.time = time
    end

    for _, projectile in ipairs(projectiles or {}) do
        local flight = TakeFlight(former, projectile, true) or TakeFlight(former, projectile, false) or Identify(known, projectile, target, time)

        -- The Launch Was Only Supposed Until Now
        if flight.isSeen == false then
            flight.lowest, flight.highest = sight.GetHit(flight.source, target)
        end

        flight.typeName, flight.distance = projectile.typeName, projectile.speed * stepLength / 1000
        flight.x, flight.y, flight.time = projectile.position.x, projectile.position.y, time
        flight.isSeen, flight.isListed = true, true
        table.insert(flights, flight)
    end

    for _, flight in ipairs(former) do
        -- What The Bot Would See If It Were Still There Has Landed
        if flight.isFlying and (flight.isSeen and not flight.isListed or not HoN.CanSeePosition(Vector3.Create(flight.x, flight.y))) then
            table.insert(flights, flight)
        end
    end

    for _, flight in ipairs(flights) do
        flight.step = sight.CountFlight(flight.x, flight.y, target.startX, target.startY, target.movementX, target.movementY, 0, flight.distance) - 1
    end

    target.flights, target.followedTime = flights, time
end

-- Returns All Projectiles That The Bot Sees, By Their Targets
local function GetProjectiles()
    local projectiles = {}

    for _, projectile in ipairs(HoN.GetProjectiles(Vector3.Create(), math.huge)) do
        local target = projectile.target

        -- What Circles Around A Unit Has No Speed, And Does Not Fly To It
        if target ~= nil and projectile.speed ~= nil then
            projectiles[target] = projectiles[target] or {}
            table.insert(projectiles[target], projectile)
        end
    end

    return projectiles
end

-- Looks At Everybody Who Can Take Part In The Fights Around A Place
local function LookAround(shared, centre, radius)
    local time, neutralTeam = HoN.GetGameTime(), HoN.GetNeutralTeam()
    local scene = { time = time, x = centre.x, y = centre.y, radius = radius, actors = {}, byUnit = {}, courses = {} }
    local known = shared.actors

    for _, unit in pairs(HoN.GetUnitsInRadius(centre, radius, units + buildings + heroes + alive)) do
        if unit:GetCanAttack() then
            local actor = GetActor(known, unit)

            -- Creeps Of The Jungle Do Nothing Until They Are Attacked
            if (actor.time == time or LookAt(actor, time)) and (actor.team ~= neutralTeam or actor.targetUnit ~= nil) then
                table.insert(scene.actors, actor)
                scene.byUnit[unit] = actor
            end
        end
    end

    for uniqueID, actor in pairs(known) do
        if actor.time ~= time then
            if actor.time == nil or time - actor.time > horizon or not actor.unit:IsValid() then
                known[uniqueID] = nil
            elseif actor.unit:IsAlive() ~= false and scene.byUnit[actor.targetUnit] ~= nil and Remember(actor, time) then
                table.insert(scene.actors, actor)
                scene.byUnit[actor.unit] = actor
            end
        end
    end

    shared.projectiles = shared.projectiles or GetProjectiles()

    for _, actor in ipairs(scene.actors) do
        local target, struck = scene.byUnit[actor.targetUnit], scene.byUnit[actor.struckUnit]

        -- What A Hit Does Can Be Told Only Before The Unit Dies Or Goes Out Of Sight, But Its Projectile May Land Later
        if target ~= nil and target.isCreep then
            sight.GetHit(actor, target)
        end

        -- What Is In The Air Lands, Whatever Happens To Whoever Has Launched It
        if struck ~= nil then
            if struck.isCreep and struck.followedTime ~= time and actor.projectileDistance ~= nil then
                Launch(actor, struck, shared.projectiles[struck.unit], time)
            end

            actor.struckUnit = nil
        end

        -- From Here On, The Fight Is Played Forward
        actor.x, actor.y, actor.walkStep, actor.deathStep = actor.startX, actor.startY, nil, nil
        actor.isInSight = actor.time == time
    end

    for _, actor in ipairs(scene.actors) do
        -- A Unit That Has No Target Any More Chooses Another One As Soon As Its Swing Is Over, And Goes On With That Until It Can Swing Again, But Names It Only Then
        if actor.targetUnit ~= nil and scene.byUnit[actor.targetUnit] == nil and scene.byUnit[actor.nextUnit] == nil and actor.freeStep == 0 and actor.firstReadyStep > 0 and not actor.isPlayers then
            local foe = sight.FindFoe(scene.actors, actor, actor.x, actor.y, 0)

            actor.nextUnit = foe ~= nil and foe.unit or nil
        end

        if actor.isCreep and actor.followedTime ~= time then
            FollowFlights(known, actor, shared.projectiles[actor.unit], time)
        end
    end

    return scene
end

-- Returns A Scene Of This Step That Shows Everything Around A Place, Which Another Bot May Have Looked At Already
function sight.GetScene(shared, centre, radius)
    local time = HoN.GetGameTime()

    if shared.time ~= time then
        shared.time, shared.scenes, shared.actors, shared.projectiles = time, {}, shared.actors or {}, nil
    end

    for _, scene in ipairs(shared.scenes) do
        if sqrt((scene.x - centre.x) ^ 2 + (scene.y - centre.y) ^ 2) + radius <= scene.radius then
            return scene
        end
    end

    local scene = LookAround(shared, centre, radius + sharedDistance)

    table.insert(shared.scenes, scene)

    return scene
end
