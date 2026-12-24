-- What Happens To The Creeps Around The Hero In The Next Seconds If The Hero Does Not Help: What Health Each Of Them Has, And When Others Kill It

local object = getfenv(0).object

object.forecast = {}

local forecast = object.forecast

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, buildings, heroes, alive = 0x01, 0x02, 0x04, 0x20

-- The Match Goes On In Steps, And Everything Here Is Counted In Them, From The Present One, Which Is The Step 0
local stepLength = object.attack.stepLength

-- How Far Ahead The Forecast Reaches
local horizon = 6000
local stepCount = horizon / stepLength

-- A Unit Without A Target In Its Reach Looks Around Again After This Many Steps, And Nobody Sees When It Did So Last
local lookingSteps = 11

-- Bots Whose Heroes Are No Farther Apart Than This Share A Forecast, In Game Units
local sharedDistance = 500

-- An Attack Reaches From The Corner Of The Square Around One Unit To That Of The Other
local cornerDistance = math.sqrt(2)

local ceil, floor, max, min, sqrt = math.ceil, math.floor, math.max, math.min, math.sqrt

-- What This Bot Works Out While It Has No Team Brain
local ownForecasts = {}

-- What Is Known At Present, Or Nothing While The Hero Is Dead
local present

-----------------------------------------------------------------------------
-- What The Bot Sees
-----------------------------------------------------------------------------

local function CountSteps(duration)
    return max(0, ceil(duration / stepLength))
end

-- Returns What Is Known About A Unit, With What Never Changes About It
local function GetActor(known, unit)
    local uniqueID = unit:GetUniqueID()

    if known[uniqueID] ~= nil then
        return known[uniqueID]
    end

    local isBuilding = unit:IsBuilding()
    local isPlayers = not isBuilding and (unit:IsHero() or unit:GetOwnerPlayerID() ~= nil)
    local projectileSpeed = object.attack.GetProjectileSpeed(unit)
    local projectileName, forwardOffset = object.attack.GetProjectile(unit)

    known[uniqueID] = {
        unit = unit,
        team = unit:GetTeam(),
        isBuilding = isBuilding,
        -- What A Player Controls Does What The Player Wants
        isPlayers = isPlayers,
        isCreep = not isBuilding and not isPlayers,
        corner = unit:GetBoundsRadius() * cornerDistance,
        aggroRange = object.attack.GetAggroRange(unit) or 0,
        projectileDistance = projectileSpeed ~= nil and projectileSpeed * stepLength / 1000 or nil,
        forwardOffset = forwardOffset,
        projectileName = projectileName,
        damages = {}
    }

    return known[uniqueID]
end

-- Counts From The Beginning Of A Unit's Last Swing When It Strikes, When It Can Do Something Else, And When It Can Swing Again
local function CountFromSwing(actor, swingTime, time)
    local impactTime = swingTime + actor.actionTime

    actor.swingTime = swingTime
    actor.firstSwingStep = floor((swingTime - time) / stepLength + 0.5)

    -- What Is Due Between Two Steps Happens In The Later One
    if impactTime > time - stepLength then
        actor.hitStep = CountSteps(impactTime - time)
    else
        actor.hitStep = nil
        actor.launchTime, actor.launchTargetUnit = impactTime, actor.targetUnit
    end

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

    -- Between Two Swings A Unit May Name No Target, But Goes On With The One It Had If It Goes On At All
    if targetUnit ~= actor.targetUnit and (targetUnit ~= nil or timing.readyTime == nil) then
        actor.targetUnit, actor.nextUnit = targetUnit, nil
    end

    if timing.impactTime ~= nil then
        CountFromSwing(actor, timing.impactTime - actor.actionTime, time)
    elseif timing.readyTime ~= nil then
        CountFromSwing(actor, timing.readyTime - actor.cooldown, time)
    else
        CountFromSwing(actor, time - max(actor.duration, actor.cooldown), time)
    end

    return true
end

-- Takes A Unit That Went Out Of Sight For Still Attacking, And Returns Whether That Makes Sense
local function Remember(actor, time)
    if actor.isPlayers or actor.unit:GetHealth() ~= nil then
        return false
    end

    local cycle = max(actor.duration, actor.cooldown)

    CountFromSwing(actor, actor.swingTime + floor((time - actor.swingTime) / cycle) * cycle, time)

    return true
end

-- Returns How Many Steps A Projectile Needs, Which Follows Its Target
local function CountFlight(fromX, fromY, toX, toY, movementX, movementY, forwardOffset, speed)
    local width = sqrt((toX - fromX) * (toX - fromX) + (toY - fromY) * (toY - fromY))

    if width == 0 then
        return 1
    end

    local leaving = ((toX - fromX) * movementX + (toY - fromY) * movementY) / width

    -- A Projectile That Starts Behind A Close Target Flies Back To It
    return max(1, ceil(math.abs(width - forwardOffset) / max(1, speed - leaving)))
end

-- Returns The Lowest And The Highest Damage That A Hit Does
local function GetHit(actor, foe)
    local damages = actor.damages
    local damage = damages[foe]

    if damage == nil then
        damage = { object.attack.GetDamage(actor.unit, foe.unit) }
        damages[foe] = damage
    end

    return damage[1] or 0, damage[2] or 0
end

local function AddLanding(scene, step, target, source)
    local lowest, highest = GetHit(source, target)

    table.insert(scene.landings, { step = step, target = target, lowest = lowest, highest = highest })
end

-- Looks At Everybody Who Can Take Part In The Fights Around A Place
local function LookAround(shared, centre, radius)
    local time, neutralTeam = HoN.GetGameTime(), HoN.GetNeutralTeam()
    local scene = { time = time, x = centre.x, y = centre.y, radius = radius, actors = {}, byUnit = {}, landings = {}, courses = {} }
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
            if actor.time == nil or time - actor.time > horizon or not actor.unit:IsValid() or actor.unit:IsAlive() == false then
                known[uniqueID] = nil
            elseif scene.byUnit[actor.targetUnit] ~= nil and Remember(actor, time) then
                table.insert(scene.actors, actor)
                scene.byUnit[actor.unit] = actor
            end
        end
    end

    -- What Is In The Air Lands, Whatever Happens To Whoever Has Launched It
    local launched = {}

    for _, projectile in ipairs(HoN.GetProjectiles(centre, radius)) do
        local source, target = projectile.source, projectile.target and scene.byUnit[projectile.target]

        if source ~= nil and target ~= nil and target.isCreep then
            local actor = GetActor(known, source)

            -- An Ability Has Projectiles Of Its Own
            if projectile.typeName == actor.projectileName then
                local position = projectile.position

                launched[actor] = true
                AddLanding(scene, CountFlight(position.x, position.y, target.startX, target.startY, target.movementX, target.movementY, 0, actor.projectileDistance) - 1, target, actor)
            end
        end
    end

    -- A Projectile Can Be Out Of Sight While The Bot Knows That It Was Launched
    for _, actor in ipairs(scene.actors) do
        local target = scene.byUnit[actor.launchTargetUnit]

        if actor.projectileDistance ~= nil and target ~= nil and target.isCreep and not launched[actor] then
            local flight = CountFlight(actor.startX, actor.startY, target.startX, target.startY, target.movementX, target.movementY, actor.forwardOffset, actor.projectileDistance)
            local step = ceil((actor.launchTime - time) / stepLength) + flight

            if step >= 0 then
                AddLanding(scene, step, target, actor)
            end
        end
    end

    return scene
end

-----------------------------------------------------------------------------
-- What Comes Of It
-----------------------------------------------------------------------------

-- The Actors Of The Course That Is Being Worked Out, And In Which Step Each Of Them Does Something, And What Lands
local actors, turns, landings

-- Whether It Is The Course In Which Everything Strikes That May, And Whether The Other Course Would Be The Same
local isStrongest, isCertain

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

        if other.team ~= team and other.deathStep == nil and not other.isPlayers then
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
        if actor.isIdle and not isStrongest then
            actor.isIdle, isCertain = false, false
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
    local isLate = actor.walkStep ~= nil and not isStrongest

    Stand(actor, x, y)

    if isLate then
        isCertain = false
        Schedule(actor, step + lookingSteps)
    elseif actor.readyStep > step then
        Schedule(actor, actor.readyStep)
    else
        Swing(actor, step)
    end
end

local function ChooseDamage(lowest, highest)
    if lowest ~= highest then
        isCertain = false
    end

    return isStrongest and highest or lowest
end

-- Lets A Swing Do Its Damage, Or Launch Its Projectile
local function Hit(actor, step)
    local foe = actor.foe

    if foe.isCreep then
        local damage, flight = ChooseDamage(GetHit(actor, foe)), 0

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

        if actor.foe == creep and actor.deathStep == nil then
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

-- Works Out What Happens, Either With Every Player's Unit Attacking On Except One And The Hardest Hits, Or With No Further Swing Of Theirs And The Weakest Hits, And With Hits That The Bot Thinks Of Adding
local function PlayOut(scene, strikesHardest, exceptUnit, hits)
    local course = {}

    actors, turns, landings, isStrongest, isCertain = scene.actors, {}, {}, strikesHardest, true

    for _, actor in ipairs(actors) do
        Begin(actor, scene)

        -- Nobody Knows How Long A Player Goes On Attacking
        if actor.isPlayers and actor.turnStep ~= nil then
            isCertain = isCertain and actor.foe == nil

            if actor.foe == nil or not isStrongest or actor.unit == exceptUnit then
                actor.turnStep = nil
            end
        end

        if actor.isCreep and actor.time == scene.time then
            course[actor.unit] = actor.record
        end
    end

    -- Who Has Lost His Target Between Two Swings Turns To The Nearest One At That Moment, And Not When He Can Swing Again
    for _, actor in ipairs(actors) do
        if actor.targetUnit ~= nil and actor.foe == nil and actor.firstReadyStep > 0 and not actor.isPlayers and (actor.isBuilding or actor.freeStep == 0) then
            actor.foe = FindFoe(actor, actor.x, actor.y, 0)
            actor.nextUnit = actor.foe ~= nil and actor.foe.unit or nil
        end
    end

    for _, landing in ipairs(scene.landings) do
        Land(landing.step, landing.target, ChooseDamage(landing.lowest, landing.highest))
    end

    for _, hit in ipairs(hits or {}) do
        local target = scene.byUnit[hit.target]

        if target ~= nil and target.isCreep then
            Land(CountSteps(hit.time - scene.time), target, ChooseDamage(hit.lowest, hit.highest))
        end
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

    return course
end

-- Returns What Can Happen Around A Hero, Which Is The Same For All Bots Of The Team Except Those That Attack
local function GetFuture(scene, hero, hits)
    local actor = scene.byUnit[hero]
    local key = actor ~= nil and scene.byUnit[actor.targetUnit] ~= nil and hero or scene
    local courses = hits == nil and scene.courses or {}

    if courses.weakest == nil then
        courses.weakest = PlayOut(scene, false, nil, hits)
        courses.isCertain = isCertain
    end

    if courses[key] == nil then
        courses[key] = courses.isCertain and courses.weakest or PlayOut(scene, true, hero, hits)
    end

    return { time = scene.time, scene = scene, weakest = courses.weakest, strongest = courses[key] }
end

-- Returns A Scene Of This Frame That Shows Everything Around A Place, Which Another Bot May Have Looked At Already
local function GetScene(shared, centre, radius)
    local time = HoN.GetGameTime()

    if shared.time ~= time then
        shared.time, shared.scenes, shared.actors = time, {}, shared.actors or {}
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

-- Looks Again, Which Is To Be Called Once In A Frame
function forecast.Update()
    local hero = object:GetHeroUnit()

    present = nil

    if hero ~= nil and hero:IsAlive() then
        local teamBrain = HoN.GetTeamBotBrain()

        -- What The Hero Can Reach Within The Forecast
        local radius = hero:GetMoveSpeed() * horizon / 1000 + hero:GetAttackRange()

        present = GetFuture(GetScene(teamBrain ~= nil and teamBrain.forecasts or ownForecasts, hero:GetPosition(), radius), hero)
    end
end

-- Returns What Would Come Of Hits Of The Bot's Own, Each With "target", "time", "lowest", And "highest", To Be Handed To The Questions Below In The Same Frame
function forecast.TryHits(hits)
    if present == nil then
        return nil
    end

    return GetFuture(present.scene, object:GetHeroUnit(), hits)
end

-- Returns The Lowest And The Highest Health That The Bot Would See A Creep Have At A Time, Before Whatever Lands At That Very Time, Or Nothing If It Cannot Tell
function forecast.GetHealth(creep, time, future)
    future = future or present

    if future == nil or future.weakest[creep] == nil or time > future.time + horizon then
        return nil
    end

    local step = max(0, (time - future.time) / stepLength)
    local first, second = GetRecordedHealth(future.strongest[creep], step), GetRecordedHealth(future.weakest[creep], step)

    return min(first, second), max(first, second)
end

-- Returns When Others Kill A Creep At The Earliest And At The Latest, Without The Latter If They May Not Do So Within The Forecast, And Nothing If They Do Not At All
function forecast.GetDeathTime(creep, future)
    future = future or present

    if future == nil or future.weakest[creep] == nil then
        return nil
    end

    local first, second = future.strongest[creep].deathStep, future.weakest[creep].deathStep

    if first == nil or second == nil then
        first = first or second

        return first ~= nil and future.time + first * stepLength or nil
    end

    return future.time + min(first, second) * stepLength, future.time + max(first, second) * stepLength
end
