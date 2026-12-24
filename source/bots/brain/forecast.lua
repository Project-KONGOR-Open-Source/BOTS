-- What Happens To The Creeps Around The Hero In The Next Seconds If The Hero Does Not Help: What Health Each Of Them Has, And When Others Kill It

local object = getfenv(0).object

object.forecast = {}

local forecast = object.forecast

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, buildings, heroes, alive = 0x01, 0x02, 0x04, 0x20

-- The Match Goes On In Steps, And Everything Here Is Counted In Them, From The Present One, Which Is The Step 0
local stepLength, CountSteps = object.attack.stepLength, object.attack.CountSteps

-- How Far Ahead The Forecast Reaches
local horizon = 6000
local stepCount = horizon / stepLength

-- A Unit Without A Target In Its Reach Looks Around Again After This Many Steps, And Nobody Sees When It Did So Last
local lookingSteps = 11

-- Bots Whose Heroes Are No Farther Apart Than This Share A Forecast, In Game Units
local sharedDistance = 500

local ceil, floor, max, min, sqrt = math.ceil, math.floor, math.max, math.min, math.sqrt

-- What This Bot Works Out While It Has No Team Brain
local ownForecasts = {}

-- What Can Happen If The Hero Does Not Help, Or Nothing While It Is Dead
local present

-----------------------------------------------------------------------------
-- What The Bot Sees
-----------------------------------------------------------------------------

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
local function GetHit(actor, foe)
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

-- Returns How Many Steps A Projectile Needs That Follows Its Target
local function CountFlight(fromX, fromY, toX, toY, movementX, movementY, forwardOffset, speed)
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

-- Notes A Projectile That A Unit Has Launched In The Last Step, In Which Neither Of The Two Has Moved Since
local function Launch(actor, target, time)
    local lowest, highest = GetHit(actor, target)
    local flight = {
        source = actor,
        typeName = actor.projectileName,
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
    table.insert(target.flights, flight)
end

-- Takes The Flight Of A Projectile Out Of Those Before, The Newest First, Because The Oldest Can Have Landed Meanwhile
local function TakeFlight(flights, projectile)
    for index = #flights, 1, -1 do
        local flight = flights[index]
        local isSameSource = flight.source ~= nil and projectile.source == flight.source.unit

        -- The Look Of A Hero Can Change Its Projectile, Which Then Has Another Name
        if isSameSource and not flight.isListed or (isSameSource or projectile.source == nil) and projectile.typeName == flight.typeName then
            return table.remove(flights, index)
        end
    end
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
        lowest, highest = GetHit(source, target)
    end

    -- Nobody Knows What Else Is In The Air, Such As The Projectile Of An Ability
    return { source = source, isOwn = projectile.team == object:GetTeam(), lowest = lowest, highest = highest or math.huge }
end

-- Finds Out What Is On Its Way To A Creep, From What The Bot Sees In The Air, And From What It Knows To Have Been Launched
local function FollowFlights(known, target, projectiles, time)
    local former, flights = target.flights, {}

    for _, projectile in ipairs(projectiles or {}) do
        local flight = TakeFlight(former, projectile) or Identify(known, projectile, target, time)

        -- The Launch Was Only Supposed Until Now
        if flight.isSeen == false then
            flight.lowest, flight.highest = GetHit(flight.source, target)
        end

        flight.typeName, flight.distance = projectile.typeName, projectile.speed * stepLength / 1000
        flight.x, flight.y, flight.time = projectile.position.x, projectile.position.y, time
        flight.isSeen, flight.isListed = true, true
        table.insert(flights, flight)
    end

    for _, flight in ipairs(former) do
        local isFlying = flight.time == time or Fly(flight, target, flight.distance * (time - flight.time) / stepLength)

        flight.time = time

        -- What The Bot Would See If It Were Still There Has Landed
        if isFlying and (flight.isSeen and not flight.isListed or not HoN.CanSeePosition(Vector3.Create(flight.x, flight.y))) then
            table.insert(flights, flight)
        end
    end

    for _, flight in ipairs(flights) do
        flight.step = CountFlight(flight.x, flight.y, target.startX, target.startY, target.movementX, target.movementY, 0, flight.distance) - 1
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

    for _, actor in ipairs(scene.actors) do
        local target, struck = scene.byUnit[actor.targetUnit], scene.byUnit[actor.struckUnit]

        -- What A Hit Does Can Be Told Only Before The Unit Dies Or Goes Out Of Sight, But Its Projectile May Land Later
        if target ~= nil and target.isCreep then
            GetHit(actor, target)
        end

        -- What Is In The Air Lands, Whatever Happens To Whoever Has Launched It
        if struck ~= nil then
            if struck.isCreep and struck.followedTime ~= time and actor.projectileDistance ~= nil then
                Launch(actor, struck, time)
            end

            actor.struckUnit = nil
        end
    end

    shared.projectiles = shared.projectiles or GetProjectiles()

    for _, actor in ipairs(scene.actors) do
        if actor.isCreep and actor.followedTime ~= time then
            FollowFlights(known, actor, shared.projectiles[actor.unit], time)
        end
    end

    return scene
end

-----------------------------------------------------------------------------
-- What Comes Of It
-----------------------------------------------------------------------------

-- The Actors Of The Course That Is Being Worked Out, And In Which Step Each Of Them Does Something, And What Lands
local actors, turns, landings

-- The Course Itself, And Whether The Own Side And The Other One Are At Their Strongest In It, Or At Their Weakest
local playedCourse, isOwnStrongest, isOtherStrongest

local function IsStrongest(isOwn)
    if isOwn then
        return isOwnStrongest
    end

    return isOtherStrongest
end

local function Schedule(actor, step)
    actor.turnStep = step

    if step < stepCount then
        local turn = turns[step]

        if turn == nil then
            turns[step] = { actor }
        else
            turn[#turn + 1] = actor
        end
    end
end

local function Land(step, target, damage)
    if step < stepCount then
        local landing = landings[step]

        if landing == nil then
            landings[step] = { target, damage }
        else
            landing[#landing + 1] = target
            landing[#landing + 1] = damage
        end
    end
end

-- Returns Where A Unit Is Once The Units Have Walked In A Step
local function GetPlace(actor, step)
    local walkStep = actor.walkStep

    if walkStep == nil or walkStep > step then
        return actor.x, actor.y
    end

    local count = step - walkStep + 1

    return actor.x + actor.strideX * count, actor.y + actor.strideY * count
end

-- Returns Whom A Unit Attacks By Itself, Which Is The Nearest Enemy Creep Or Else A Tower, And How Far Away That Is, Or Nothing And How Many Steps It Takes Until Somebody Can Be Near Enough
local function FindFoe(actor, x, y, step)
    local team = actor.team
    local limit = actor.isBuilding and actor.reach or actor.aggroRange + actor.corner
    local creep, creepDistance = nil, math.huge
    local tower, towerDistance = nil, math.huge

    for index = 1, #actors do
        local other = actors[index]

        -- Nobody Attacks What Is Out Of The Sight Of Its Team
        if other.team ~= team and other.deathStep == nil and not other.isPlayers and (other.isInSight or not actor.isOwn) then
            local otherX, otherY = GetPlace(other, step)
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

    return nil, creep ~= nil and ceil((creepDistance - limit) / (actor.stride + creep.stride)) or stepCount
end

local function Stand(actor, x, y)
    actor.x, actor.y, actor.strideX, actor.strideY, actor.walkStep = x, y, 0, 0, nil
end

local function Walk(actor, x, y, step, directionX, directionY, count)
    actor.x, actor.y, actor.walkStep = x, y, step
    actor.strideX, actor.strideY = directionX * actor.stride, directionY * actor.stride
    Schedule(actor, step + count)
end

local function Swing(actor, step)
    actor.isSwinging = true
    actor.swingStep = step
    Schedule(actor, step + actor.actionSteps)
end

-- Lets A Unit Decide What It Does: It Goes On With Its Target As Long As That Is In Reach, And Turns To The Nearest One Otherwise
local function Decide(actor, step)
    local x, y = GetPlace(actor, step)
    local foe, distance = actor.foe, nil
    local reach = actor.reach
    local isResting = actor.isResting

    -- Whoever Walks Already Has Taken The Stride Of This Step
    local nextStep = actor.walkStep ~= nil and step + 1 or step

    actor.isResting = false

    if foe ~= nil and foe.deathStep == nil then
        local foeX, foeY = GetPlace(foe, step)

        distance = sqrt((foeX - x) * (foeX - x) + (foeY - y) * (foeY - y)) - foe.corner
    end

    if distance == nil or distance > reach or foe.isBuilding then
        -- Nobody Knows Whom A Player Attacks Next
        if actor.isPlayers then
            actor.foe = nil

            return
        end

        local former = foe

        foe, distance = FindFoe(actor, x, y, step)

        if foe == nil then
            actor.foe = nil
            Walk(actor, x, y, nextStep, actor.headingX, actor.headingY, max(1, min(lookingSteps, distance)) - 1)

            return
        end

        -- A Tower That Had Nothing To Do May Notice A Creep Only When It Looks Around The Next Time
        if actor.isIdle and not actor.isStrongest then
            actor.isIdle, playedCourse.isCertain = false, false
            Schedule(actor, step + lookingSteps)

            return
        end

        actor.foe = foe

        -- A Creep That Has Finished A Swing Begins With Another Target One Step Later
        if isResting and foe ~= former and not actor.isBuilding then
            Stand(actor, x, y)
            Schedule(actor, step + 1)

            return
        end
    end

    if distance > reach then
        if actor.stride == 0 then
            Schedule(actor, step + lookingSteps)

            return
        end

        local foeX, foeY = GetPlace(foe, step)
        local width = sqrt((foeX - x) * (foeX - x) + (foeY - y) * (foeY - y))
        local directionX, directionY = (foeX - x) / width, (foeY - y) / width
        local closing = max(1, actor.stride - directionX * foe.strideX - directionY * foe.strideY)
        local count = ceil((distance - reach) / closing)

        Walk(actor, x, y, nextStep, directionX, directionY, min(lookingSteps, count) - 1)

        return
    end

    -- Whoever Has To Walk Can Be Held Up By Others Who Stand In The Way
    local isLate = actor.walkStep ~= nil and actor.stride > 0 and not actor.isStrongest

    Stand(actor, x, y)

    if isLate then
        playedCourse.isCertain = false
        Schedule(actor, step + lookingSteps)
    elseif actor.readyStep > step then
        Schedule(actor, actor.readyStep)
    else
        Swing(actor, step)
    end
end

-- Returns The Damage Of A Hit In This Course, And Notes If It Is Another One In Other Courses
local function ChooseDamage(isOwn, lowest, highest)
    if lowest ~= highest then
        playedCourse.isCertain = false

        if isOwn then
            playedCourse.isOwnSideOpen = true
        else
            playedCourse.isOtherSideOpen = true
        end
    end

    return IsStrongest(isOwn) and highest or lowest
end

-- Lets A Swing Do Its Damage, Or Launch Its Projectile
local function Hit(actor, step)
    local foe = actor.foe

    if foe.isCreep then
        local damage, flight = ChooseDamage(actor.isOwn, GetHit(actor, foe)), 0

        if actor.projectileDistance ~= nil then
            local x, y = GetPlace(actor, step)
            local foeX, foeY = GetPlace(foe, step)

            flight = CountFlight(x, y, foeX, foeY, foe.strideX, foe.strideY, actor.forwardOffset, actor.projectileDistance)
        end

        Land(step + flight, foe, damage)
    end

    actor.isSwinging, actor.isResting = false, true
    actor.readyStep = actor.swingStep + actor.cooldownSteps
    Schedule(actor, max(step + 1, actor.swingStep + actor.durationSteps))
end

-- Lets A Creep Die, And Has Everybody Who Attacked It Look For Another Target
local function Die(creep, step)
    creep.deathStep, creep.record.deathStep = step, step

    for index = 1, #actors do
        local actor = actors[index]

        if actor.foe == creep and actor.deathStep == nil and actor.canStrike then
            if actor.isSwinging then
                -- A Swing That Is Broken Off Costs Nothing, But It Takes A Step To Notice
                actor.isSwinging, actor.readyStep = false, step
                Schedule(actor, step + (actor.isBuilding and 1 or 2))
            elseif actor.isBuilding or not actor.isResting then
                Schedule(actor, step + 1)
            end
        end
    end
end

-- Has A Unit Go On With What It Is Doing At Present
local function Begin(actor, scene)
    local targetUnit = actor.targetUnit
    local foe = scene.byUnit[targetUnit] or scene.byUnit[actor.nextUnit]

    actor.x, actor.y, actor.strideX, actor.strideY, actor.walkStep = actor.startX, actor.startY, 0, 0, nil
    actor.foe, actor.turnStep, actor.deathStep = foe, nil, nil
    actor.isInSight, actor.isStrongest = actor.time == scene.time, IsStrongest(actor.isOwn)
    actor.isSwinging, actor.isResting, actor.isIdle = false, false, actor.isBuilding and targetUnit == nil
    actor.readyStep = actor.firstReadyStep

    if targetUnit == nil and (actor.movementX ~= 0 or actor.movementY ~= 0) then
        actor.strideX, actor.strideY, actor.walkStep = actor.movementX, actor.movementY, 0
    end

    if actor.isCreep then
        actor.currentHealth, actor.healthStep = actor.health, 0

        -- The Steps From Which On A Health Counts, Each Followed By The Health
        actor.record = { 0, actor.health, healing = actor.healing, maxHealth = actor.maxHealth }
    end

    if not actor.canStrike then
        return
    end

    if foe ~= nil and actor.hitStep ~= nil then
        actor.isSwinging, actor.swingStep = true, actor.firstSwingStep
        Schedule(actor, actor.hitStep)
    elseif targetUnit ~= nil and foe == nil and actor.hitStep ~= nil then
        -- The Target Has Just Died, Which Breaks Off The Swing
        actor.readyStep = 0
        Schedule(actor, 1)
    elseif actor.isBuilding then
        Schedule(actor, 0)
    else
        actor.isResting = targetUnit ~= nil
        Schedule(actor, actor.freeStep)
    end
end

-- Adds Up What Strikes A Creep In A Step, As The Game Does Before It Lets Anybody Die
local function TakeHits(landing, step)
    for index = 1, #landing, 2 do
        local creep = landing[index]

        if creep.deathStep == nil then
            local record = creep.record
            local health = creep.currentHealth

            if creep.healthStep <= step then
                health = min(creep.maxHealth, health + creep.healing * (step + 1 - creep.healthStep))
            end

            health = health - landing[index + 1]
            creep.currentHealth, creep.healthStep = health, step + 1
            record[#record + 1] = step + 1
            record[#record + 1] = health
        end
    end

    for index = 1, #landing, 2 do
        local creep = landing[index]

        if creep.deathStep == nil and creep.currentHealth <= 0 then
            Die(creep, step)
        end
    end
end

-- Works Out What Happens If Each Side Is At Its Strongest, Where Its Players Attack On And All Its Hits Are The Hardest, Or At Its Weakest, Where They Do Not Swing Again And All Its Hits Are The Weakest
-- Leaves Out The Further Swings Of One Unit, And Adds Hits That The Bot Thinks Of
local function PlayOut(scene, isOwnSideStrongest, isOtherSideStrongest, exceptUnit, hits)
    actors, turns, landings = scene.actors, {}, {}
    isOwnStrongest, isOtherStrongest = isOwnSideStrongest, isOtherSideStrongest

    -- Whether All Other Courses Would Be The Same, And Of Which Sides The Hits Would Differ In Them
    playedCourse = { records = {}, isCertain = true, isOwnSideOpen = false, isOtherSideOpen = false }

    for _, actor in ipairs(actors) do
        Begin(actor, scene)

        -- Nobody Knows How Long A Player Goes On Attacking
        if actor.isPlayers and actor.turnStep ~= nil then
            playedCourse.isCertain = playedCourse.isCertain and actor.foe == nil

            if actor.foe == nil or not actor.isStrongest or actor.unit == exceptUnit then
                actor.turnStep = nil
            end
        end

        if actor.isCreep and actor.time == scene.time then
            playedCourse.records[actor.unit] = actor.record
        end
    end

    -- A Unit That Has Lost Its Target Between Two Swings Turns To The Nearest One At That Moment, And Not When It Can Swing Again
    for _, actor in ipairs(actors) do
        if actor.targetUnit ~= nil and actor.foe == nil and actor.firstReadyStep > 0 and not actor.isPlayers and (actor.isBuilding or actor.freeStep == 0) then
            actor.foe = FindFoe(actor, actor.x, actor.y, 0)
            actor.nextUnit = actor.foe ~= nil and actor.foe.unit or nil
        end
    end

    for _, actor in ipairs(actors) do
        if actor.isCreep then
            for _, flight in ipairs(actor.flights) do
                -- A Player May Have Stopped Before A Launch That Nobody Saw
                local lowest = (flight.isSeen or not flight.source.isPlayers) and flight.lowest or 0

                Land(flight.step, actor, ChooseDamage(flight.isOwn, lowest, flight.highest))
            end
        end
    end

    for _, hit in ipairs(hits or {}) do
        Land(hit.step, hit.target, ChooseDamage(true, hit.lowest, hit.highest))
    end

    for step = 0, stepCount - 1 do
        local turn, landing = turns[step], nil
        local index = 1

        -- Whoever Arrives In This Step Has Another Turn In It
        while turn ~= nil and turn[index] ~= nil do
            local actor = turn[index]

            if actor.turnStep == step and actor.deathStep == nil then
                if actor.isSwinging then
                    Hit(actor, step)
                else
                    Decide(actor, step)
                end
            end

            index = index + 1
        end

        landing = landings[step]

        if landing ~= nil then
            TakeHits(landing, step)
        end
    end

    return playedCourse
end

-- Returns Whether It Is Open On Both Sides How Much The Players Strike, Apart From The Bot's Own Hero, Whose Further Swings Are In No Course
local function AreBothSidesOpen(future, weakest)
    local isOwnSideOpen, isOtherSideOpen = weakest.isOwnSideOpen, weakest.isOtherSideOpen
    local scene = future.scene

    for _, actor in ipairs(scene.actors) do
        if actor.isPlayers and actor.canStrike and actor.unit ~= future.attackingHero and scene.byUnit[actor.targetUnit] ~= nil then
            isOwnSideOpen, isOtherSideOpen = isOwnSideOpen or actor.isOwn, isOtherSideOpen or not actor.isOwn
        end
    end

    return isOwnSideOpen and isOtherSideOpen
end

-- Returns A Course In Which Each Side Is At Its Strongest Or At Its Weakest, Which All Bots Of The Team Share Unless It Depends On Their Own Hero Or On Hits That They Try
local function GetCourse(future, isOwnSideStrongest, isOtherSideStrongest)
    local scene = future.scene
    local exceptUnit = isOwnSideStrongest and future.attackingHero or nil

    if future.hits ~= nil then
        return PlayOut(scene, isOwnSideStrongest, isOtherSideStrongest, exceptUnit, future.hits)
    end

    local name = tostring(isOwnSideStrongest) .. ' ' .. tostring(isOtherSideStrongest)
    local courses = scene.courses[exceptUnit or scene] or {}

    scene.courses[exceptUnit or scene] = courses
    courses[name] = courses[name] or PlayOut(scene, isOwnSideStrongest, isOtherSideStrongest, exceptUnit)

    return courses[name]
end

-- Returns The Courses Between Which The Truth Lies, Which Are Worked Out At The First Question About Them
local function GetCourses(future)
    if future.courses == nil then
        local weakest = GetCourse(future, false, false)

        future.courses = { weakest }

        if not weakest.isCertain then
            table.insert(future.courses, GetCourse(future, true, true))

            -- A Creep Lives Longest If Only Its Own Side Goes On, And Dies First If Only The Other One Does
            if AreBothSidesOpen(future, weakest) then
                table.insert(future.courses, GetCourse(future, true, false))
                table.insert(future.courses, GetCourse(future, false, true))
            end
        end
    end

    return future.courses
end

-- Returns A Scene Of This Step That Shows Everything Around A Place, Which Another Bot May Have Looked At Already
local function GetScene(shared, centre, radius)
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

local function GetRecordedHealth(record, step)
    local index = #record - 1

    while record[index] > step do
        index = index - 2
    end

    local health = record[index + 1]

    if health <= 0 then
        return 0
    end

    return min(record.maxHealth, health + record.healing * (step - record[index]))
end

-- Returns What Is Known About A Creep Whose Health Can Be Told
local function GetCreep(scene, unit)
    local actor = scene.byUnit[unit]

    return actor ~= nil and actor.isCreep and actor.time == scene.time and actor or nil
end

-- Returns Whether A Future Is One Of The Present Step, And Tells About A Creep
local function CanTell(future, creep)
    return future ~= nil and future.time == HoN.GetGameTime() and GetCreep(future.scene, creep) ~= nil
end

-- Looks Again, Which Is To Be Called Once In A Step, Before The Questions Below
function forecast.Update()
    local hero = object:GetHeroUnit()

    present = nil

    if hero ~= nil and hero:IsAlive() then
        local teamBrain = HoN.GetTeamBotBrain()

        -- What The Hero Can Reach Within The Forecast
        local radius = hero:GetMoveSpeed() * horizon / 1000 + hero:GetAttackRange()
        local scene = GetScene(teamBrain ~= nil and teamBrain.forecasts or ownForecasts, hero:GetPosition(), radius)
        local actor = scene.byUnit[hero]

        present = { time = scene.time, scene = scene, attackingHero = actor ~= nil and scene.byUnit[actor.targetUnit] ~= nil and hero or nil }
    end
end

-- Returns What Would Come Of Hits Of The Bot's Own, Each With "target", "time", "lowest", And "highest", To Be Handed To The Questions Below In The Same Step, Or Nothing If It Cannot Tell About One Of The Targets
-- A Swing Of The Bot's Own That Is In Progress Is In No Forecast, So It Has To Be One Of The Hits To Count
function forecast.TryHits(hits)
    if present == nil or present.time ~= HoN.GetGameTime() then
        return nil
    end

    local tried = {}

    for _, hit in ipairs(hits) do
        if not CanTell(present, hit.target) then
            return nil
        end

        table.insert(tried, { target = GetCreep(present.scene, hit.target), step = CountSteps(hit.time - present.time), lowest = hit.lowest, highest = hit.highest })
    end

    return { time = present.time, scene = present.scene, attackingHero = present.attackingHero, hits = tried }
end

-- Returns The Lowest And The Highest Health That The Bot Would See A Creep Have At A Time, Before Whatever Lands At That Very Time, Or Nothing If It Cannot Tell, As With A Future Of An Earlier Step
function forecast.GetHealth(creep, time, future)
    future = future or present

    if not CanTell(future, creep) or time > future.time + horizon then
        return nil
    end

    local step = max(0, (time - future.time) / stepLength)
    local lowest, highest = math.huge, 0

    for _, course in ipairs(GetCourses(future)) do
        local health = GetRecordedHealth(course.records[creep], step)

        lowest, highest = min(lowest, health), max(highest, health)
    end

    return lowest, highest
end

-- Returns When Others Kill A Creep At The Earliest And At The Latest, Without The Latter If They May Not Do So Within The Forecast, And Nothing If They Do Not At All, Or If The Bot Cannot Tell, As With A Future Of An Earlier Step
function forecast.GetDeathTime(creep, future)
    future = future or present

    if not CanTell(future, creep) then
        return nil
    end

    local earliest, latest = stepCount, 0

    for _, course in ipairs(GetCourses(future)) do
        local step = course.records[creep].deathStep or stepCount

        earliest, latest = min(earliest, step), max(latest, step)
    end

    if earliest == stepCount then
        return nil
    end

    return future.time + earliest * stepLength, latest < stepCount and future.time + latest * stepLength or nil
end
