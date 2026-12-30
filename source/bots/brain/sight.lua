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

-- In One Of How Many Steps The Bots Of A Team Look Around, So If More Lie Between Two Looks At A Unit, It Was Out Of Sight, And The Bot Does Not Know What It Has Done Meanwhile
local lookingInterval = 2

sight.lookingInterval = lookingInterval

-- How Long A Creep Of The Jungle That Is Ready For Its Next Swing Can Name No Target Before It Goes On With The One It Had, In Milliseconds, With The Time Between Two Looks
local hesitatingTime = 450

-- How Often The Bot Looks How Strong A Unit Is That No Player Controls, In Milliseconds
local readingInterval = 400

local ceil, floor, max, min, sqrt = math.ceil, math.floor, math.max, math.min, math.sqrt

local neutralTeam = HoN.GetNeutralTeam()

-- How A Unit Ranks Its Targets While The Game Does Not Tell It, Since The Bot Does Not See Them: The Nearest Creep Comes First, Then A Tower, And A Player's Unit Never
local unknownRanksOfCreeps = { aggro = 0, attack = 0, current = 1, proximity = 0 }
local unknownRanksOfBuildings = { aggro = -2, attack = -2, current = -2, proximity = -2 }
local unknownRanksOfPlayers = { aggro = -math.huge, attack = -math.huge, current = -math.huge, proximity = -math.huge }

-- What The Match Server Does, But No Call Tells: Towers And Ranged Creeps Help A Hero Against Whoever Attacks It, Whom They Rank Higher By This Much From The Beginning Of A Swing Until So Many Steps After Its End
local helpingRank = 30
local helpingStepsOfTowers, helpingStepsOfCreeps = CountSteps(1000), CountSteps(2000)

-- Returns What Is Known About A Unit, With What Never Changes About It
local function GetActor(known, unit)
    local uniqueID = unit:GetUniqueID()

    if known[uniqueID] ~= nil then
        return known[uniqueID]
    end

    local projectileSpeed = object.attack.GetProjectileSpeed(unit)
    local _, forwardOffset = object.attack.GetProjectile(unit)
    local aggroRange, proximityRange = object.attack.GetNoticingRanges(unit)

    known[uniqueID] = {
        unit = unit,
        typeName = unit:GetTypeName(),
        isBuilding = unit:IsBuilding(),
        corner = unit:GetBoundsRadius() * object.attack.cornerDistance,
        aggroRange = aggroRange or 0,
        proximityRange = proximityRange or 0,
        helpingSteps = unit:IsBuilding() and helpingStepsOfTowers or object.attack.IsRangedLaneCreep(unit) and helpingStepsOfCreeps or 0,
        projectileDistance = projectileSpeed ~= nil and projectileSpeed * stepLength / 1000 or nil,
        forwardOffset = forwardOffset,
        projectileNames = object.attack.GetProjectileNames(unit),
        -- Under Which Other Names Its Attacks Were Seen, Which An Ability Or An Item Can Give Them
        otherNames = {},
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

-- Notes What Hardly Ever Changes About A Unit That No Player Controls: Whose It Is, And How Strong It Is
local function ReadStrength(actor, team)
    local unit = actor.unit

    -- A Player Can Take Over A Creep, And What A Player Controls Does What The Player Wants
    actor.team = team
    actor.isOwn = team == object:GetTeam()
    actor.isPlayers = not actor.isBuilding and (unit:IsHero() or unit:GetOwnerPlayerID() ~= nil)
    actor.isCreep = not actor.isBuilding and not actor.isPlayers
    actor.isOfLane = actor.isCreep and team ~= neutralTeam

    -- Units Of A Kind Rank Their Targets In The Same Way, And Are Ranked In The Same Way, But What A Player Controls Is Of Another Kind
    actor.kind = actor.isPlayers and actor.typeName .. ' Of A Player' or actor.typeName

    actor.fullStride = actor.isBuilding and 0 or unit:GetMoveSpeed() * stepLength / 1000
    actor.maxHealth = unit:GetMaxHealth()
    actor.healing = unit:GetHealthRegen() * stepLength / 1000
    actor.attackRange = unit:GetAttackRange()
    actor.reach = actor.attackRange + actor.corner
    actor.actionTime, actor.duration, actor.cooldown = unit:GetAdjustedAttackActionTime(), unit:GetAdjustedAttackDuration(), unit:GetAdjustedAttackCooldown()
    actor.actionSteps, actor.durationSteps, actor.cooldownSteps = CountSteps(actor.actionTime), CountSteps(actor.duration), CountSteps(actor.cooldown)
    actor.damages = {}
end

-- Returns Whether A Creep Of The Jungle That Names No Target Has Only Not Chosen Its Last One Again Yet
local function IsHesitating(actor, time)
    local target = actor.targetUnit

    return actor.isCreep and not actor.isOfLane and target ~= nil and time - actor.busyTime <= hesitatingTime and target:IsValid() and target:IsAlive() ~= false
end

-- Notes How A Unit Is At Present, And Returns Whether The Bot Can Tell
local function LookAt(actor, time)
    local unit = actor.unit
    local timing = unit:GetAttackTiming()

    -- A Tower Out Of Sight Is On The Map, But Tells Nothing
    if timing == nil then
        return false
    end

    local position, targetUnit = unit:GetPosition(), unit:GetAttackTarget()

    -- What It Has Walked Since The Last Look Tells Where It Is Going
    local gap = actor.time ~= nil and floor((time - actor.time) / stepLength + 0.5) or math.huge
    local isKnown = gap <= lookingInterval

    actor.movementX, actor.movementY = isKnown and (position.x - actor.startX) / gap or 0, isKnown and (position.y - actor.startY) / gap or 0
    actor.time = time

    local team = unit:GetTeam()

    if actor.isPlayers or team ~= actor.team or time >= actor.nextReadingTime then
        ReadStrength(actor, team)
        actor.nextReadingTime = time + readingInterval
    end

    actor.startX, actor.startY = position.x, position.y
    actor.stride = unit:IsImmobilized() and 0 or actor.fullStride
    -- Whoever Dashes Or Is Pushed Moves Faster Than It Walks
    actor.longestStride = max(actor.stride, sqrt(actor.movementX * actor.movementX + actor.movementY * actor.movementY))
    actor.health = unit:GetHealth()
    actor.canStrike = object.attack.CanStrike(unit)

    local readyTime, turningSteps = timing.readyTime, nil

    if timing.impactTime ~= nil or readyTime ~= nil then
        actor.hiddenReadyTime = nil
    elseif targetUnit ~= nil then
        turningSteps = object.attack.CountStepsOfTurning(unit, targetUnit)
    end

    -- Whoever Can Swing Does So At Once, So An Enemy That Comes Into Sight Without A Swing Has Just Struck From The Fog, And The Game Does Not Tell When It Is Ready Again
    -- One That Was Out Of Sight Only For A Moment Is Still Not Ready After The Same Strike
    local isStillWaiting = actor.hiddenReadyTime ~= nil and actor.hiddenReadyTime > time
    local hasStruckUnseen = turningSteps == 0 and not isKnown and not isStillWaiting and not actor.isOwn and actor.canStrike

    if hasStruckUnseen then
        -- The Game Shows Whoever Has Struck Only In The Step After Its Shot
        actor.hiddenReadyTime = time - 2 * stepLength - actor.actionTime + actor.cooldown
    end

    if actor.hiddenReadyTime ~= nil and actor.hiddenReadyTime > time then
        readyTime = actor.hiddenReadyTime
    end

    -- Only A Swing That Has Struck Costs A Cooldown, So This Is Whom The Unit Has Struck, Or Launched Its Projectile At, Since The Last Look, And How Many Steps Before The Last One
    local hasStruck = isKnown and actor.hitStep ~= nil and timing.impactTime == nil and readyTime ~= nil

    actor.hasStruckUnseen = hasStruckUnseen
    actor.struckAge = hasStruckUnseen and 1 or hasStruck and max(0, min(gap - 1, gap - 1 - actor.hitStep)) or 0
    actor.struckUnit = hasStruckUnseen and targetUnit or hasStruck and actor.targetUnit or nil

    if targetUnit ~= nil or readyTime ~= nil then
        actor.busyTime = time
    end

    -- Between Two Swings A Unit May Name No Target, But Goes On With The One It Had If It Goes On At All
    if targetUnit ~= actor.targetUnit and (targetUnit ~= nil or readyTime == nil and not IsHesitating(actor, time)) then
        actor.targetUnit, actor.nextUnit = targetUnit, nil
    end

    if timing.impactTime ~= nil then
        CountFromSwing(actor, timing.impactTime - actor.actionTime, time, true)
        actor.nextUnit = nil
    elseif readyTime ~= nil then
        CountFromSwing(actor, readyTime - actor.cooldown, time, false)
    else
        CountFromSwing(actor, time - max(actor.duration, actor.cooldown), time, false)

        -- A Unit Begins To Swing In The Very Step In Which It Has Turned Far Enough
        actor.firstReadyStep = max(actor.firstReadyStep, (turningSteps or 0) - 1)
    end

    -- The Bot Sees What Happened In The Last Step
    if actor.isPlayers and actor.freeStep > 0 and targetUnit ~= nil and targetUnit:IsHero() then
        actor.heroAttackTime = time - stepLength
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

    local gap = floor((time - actor.countedTime) / stepLength + 0.5)

    actor.struckUnit = actor.hitStep ~= nil and actor.hitStep < gap and gap <= lookingInterval and actor.targetUnit or nil
    actor.struckAge = actor.struckUnit ~= nil and gap - 1 - actor.hitStep or 0

    local cycle = max(actor.durationSteps, actor.cooldownSteps) * stepLength
    local swingTime = actor.swingTime + floor((time - actor.swingTime) / cycle) * cycle

    CountFromSwing(actor, swingTime, time, swingTime + actor.actionTime > time - stepLength)

    return true
end

-- Returns Whether A Hit Can Miss, As A Shot Does Now And Then That Goes Uphill; Creeps Of A Lane Never Miss Each Other
-- The Chance Is That From Where Both Stand Now, Even For A Hit That Lands Much Later
local function CanMiss(actor, foe)
    local missChance = not (actor.isOfLane and foe.isOfLane) and actor.unit:GetMissChance(foe.unit) or 0

    return missChance > 0
end

-- Returns The Lowest And The Highest Damage That A Hit Does, Where One That Cannot Be Known Goes From Nothing To The Most That The Unit Was Seen To Do, Or To Any Damage At All
function sight.GetHit(actor, foe)
    local damage = actor.damages[foe]

    if damage == nil then
        local lowest, highest = object.attack.GetDamage(actor.unit, foe.unit)

        if lowest ~= nil then
            actor.highestDamage = max(actor.highestDamage or 0, highest)
            lowest = CanMiss(actor, foe) and 0 or lowest
        else
            lowest, highest = 0, actor.highestDamage or math.huge
        end

        damage = { lowest, highest }
        actor.damages[foe] = damage
    end

    return damage[1], damage[2]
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

sight.GetPlace = GetPlace

-- Returns How A Unit Ranks Another One As A Target, Which The Game Is Asked Only Once For Every Two Kinds
local function GetRanks(actor, other)
    local ranks = actor.ranks[other.kind]

    if ranks == nil and actor.isInSight and other.isInSight then
        ranks = actor.unit:GetTargetPriorities(other.unit)
        actor.ranks[other.kind] = ranks
    end

    return ranks or other.isBuilding and unknownRanksOfBuildings or other.isPlayers and unknownRanksOfPlayers or unknownRanksOfCreeps
end

-- Returns Whether A Unit Goes On With Its Target As Long As That Is In Reach, Since Nobody Around Can Have A Higher Rank For It
function sight.IsFaithful(actor, target)
    return GetRanks(actor, target).current >= actor.enemies.highestRank
end

-- Returns Whom A Unit Attacks By Itself When It Looks Around, And How Far Away That Is, Or Nothing And How Many Steps It Takes Until A Creep Can Be Near Enough, Whether That Depends On How Long A Player Goes On Attacking A Hero, And In How Many Steps Anybody At All Can Be Near Enough
-- Each Rank Counts Within A Range Of Its Own, And Loses The Share Of That Range Which Lies Between The Two, But The One Of The Present Target Loses Nothing
function sight.FindFoe(actor, target, x, y, step)
    local enemies, corner, helpingSteps = actor.enemies, actor.corner, actor.helpingSteps
    local attackRange, aggroRange, proximityRange = actor.attackRange, actor.aggroRange, actor.proximityRange
    local limit = actor.isBuilding and attackRange or aggroRange
    local foe, foeDistance, highestRank = nil, nil, -math.huge
    local nextCreep, nextDistance = nil, math.huge
    local nearestGap, highestStride = math.huge, 0
    local isOpen = false

    for index = 1, #enemies, 2 do
        local other, ranks = enemies[index], enemies[index + 1]

        if other.deathStep == nil then
            local otherX, otherY, walkStep = other.x, other.y, other.walkStep

            -- Most Stand, And A Call For Each Of Them Would Take Time
            if walkStep ~= nil and walkStep <= step then
                otherX, otherY = GetPlace(other, step)
            end

            local distance = sqrt((otherX - x) * (otherX - x) + (otherY - y) * (otherY - y)) - other.corner
            local gap = distance - corner

            if gap <= limit then
                local rank = -math.huge

                if gap < 0 then
                    gap = 0
                end

                if gap <= aggroRange then
                    rank = ranks.aggro - gap / aggroRange
                end

                if gap <= attackRange then
                    local attackRank = ranks.attack - gap / attackRange

                    if other == target and ranks.current > attackRank then
                        attackRank = ranks.current
                    end

                    if attackRank > rank then
                        rank = attackRank
                    end
                end

                if gap <= proximityRange and ranks.proximity - gap / proximityRange > rank then
                    rank = ranks.proximity - gap / proximityRange
                end

                if helpingSteps > 0 and other.heroAttackStep ~= nil then
                    isOpen = isOpen or other.isAttackingHero

                    if step - other.heroAttackStep < helpingSteps then
                        rank = rank + helpingRank
                    end
                end

                if rank > highestRank then
                    foe, foeDistance, highestRank = other, distance, rank
                end
            else
                if other.isCreep and distance < nextDistance then
                    nextCreep, nextDistance = other, distance
                end

                if gap < nearestGap then
                    nearestGap = gap
                end

                if other.longestStride > highestStride then
                    highestStride = other.longestStride
                end
            end
        end
    end

    if foe ~= nil then
        return foe, foeDistance, isOpen
    end

    return nil, nextCreep ~= nil and ceil((nextDistance - corner - limit) / (actor.stride + nextCreep.stride)) or math.huge, isOpen, (nearestGap - limit) / (actor.stride + highestStride)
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

-- Returns How Far It Is From A Place To A Target
local function GetRemainder(target, x, y)
    return sqrt((target.startX - x) * (target.startX - x) + (target.startY - y) * (target.startY - y))
end

-- Notes A Projectile That A Unit Has Launched Since The Last Look, Since When Neither Of The Two Has Moved Much
local function Launch(actor, target, time)
    local lowest, highest = sight.GetHit(actor, target)
    local isSeen = actor.time == time

    for index = #target.flights, 1, -1 do
        local flight = target.flights[index]

        if isSeen and flight.source == actor then
            if not flight.isSeen then
                -- What The Same Unit Was Supposed To Have Launched A Little Earlier Is This Very Shot
                table.remove(target.flights, index)
            elseif actor.hasStruckUnseen then
                -- The Bot Has Seen This Very Shot Before The Unit
                return
            end
        end
    end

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
        isSeen = isSeen,
        isListed = false
    }

    Fly(flight, target, actor.forwardOffset + actor.struckAge * flight.distance)
    table.insert(target.flights, flight)
end

-- Returns Whether The Attacks Of A Unit Can Fly Under This Name
local function IsAttack(actor, typeName)
    return actor.projectileNames[typeName] or actor.otherNames[typeName] or false
end

-- Returns Whether A Projectile Can Be One That Was Listed In The Last Look, From Which Both Have Flown Equally Far, If Not In The Same Direction
local function IsListedFlight(flight, projectile, deviation)
    local isSameSource = projectile.source == nil or flight.source ~= nil and projectile.source == flight.source.unit

    return flight.isListed and flight.typeName == projectile.typeName and isSameSource and deviation <= 2 * flight.distance
end

-- Returns Whether A Projectile Can Be An Attack Whose Launch Is Known; Where Exactly It Starts Is Known Only Roughly, So The Place Counts Only If Nobody Knows Whose It Is
local function IsAttackFlight(flight, projectile, deviation)
    if flight.isListed or not IsAttack(flight.source, projectile.typeName) then
        return false
    end

    return projectile.source == flight.source.unit or projectile.source == nil and deviation <= 2 * flight.distance
end

-- Returns Whether A Projectile With An Unknown Name Can Be An Attack Whose Launch Is Known. It Has To Be As Far From The Target As That Attack, Which A Spell That Was Cast Before The Swing Is Not
local function IsChangedAttackFlight(flight, projectile)
    return not flight.isListed and projectile.source == flight.source.unit and math.abs(flight.remainder - projectile.remainder) < projectile.speed * stepLength / 1000
end

-- Takes The Nearest Flight That A Projectile Can Be Out Of Those Before, Or Returns Nothing If There Is None
local function TakeFlight(flights, projectile, CanBe)
    local nearestIndex, nearestDeviation = nil, math.huge

    for index, flight in ipairs(flights) do
        local deltaX, deltaY = projectile.position.x - flight.x, projectile.position.y - flight.y
        local deviation = sqrt(deltaX * deltaX + deltaY * deltaY)

        if deviation < nearestDeviation and CanBe(flight, projectile, deviation) then
            nearestIndex, nearestDeviation = index, deviation
        end
    end

    return nearestIndex ~= nil and table.remove(flights, nearestIndex) or nil
end

-- Returns Whether A Projectile Belongs To A Shot That Another One Stands For Already, Since A Shot Can Be Shown As Several Projectiles Side By Side, While Those Of Two Launches Of A Unit Are Always Farther Apart
local function IsShownAlready(known, flights, projectile)
    for _, flight in ipairs(flights) do
        if flight.typeName == projectile.typeName and flight.sourceUnit == projectile.source and math.abs(flight.remainder - projectile.remainder) < flight.distance then
            if projectile.source ~= nil then
                return true
            end

            -- Two Units Out Of Sight Can Launch At The Same Time, And What A Definition Gives To An Attack Is Never Shown Twice
            for _, actor in pairs(known) do
                if actor.projectileNames[projectile.typeName] then
                    return false
                end
            end

            return true
        end
    end

    return false
end

-- Returns What A Projectile Does Whose Launch The Bot Has Not Seen
local function Identify(known, projectile, target, time)
    local source = projectile.source ~= nil and GetActor(known, projectile.source) or nil
    local lowest, highest = 0, nil

    if source == nil then
        -- Any Unit Out Of Sight With Such Projectiles Can Have Launched It
        for _, actor in pairs(known) do
            if actor.time ~= time and IsAttack(actor, projectile.typeName) and actor.team == projectile.team then
                highest = max(highest or 0, actor.highestDamage or math.huge)
            end
        end
    elseif IsAttack(source, projectile.typeName) then
        lowest, highest = sight.GetHit(source, target)
    end

    -- Nobody Knows What Else Is In The Air, Such As The Projectile Of An Ability
    return { source = source, isOwn = projectile.team == object:GetTeam(), lowest = lowest, highest = highest or math.huge }
end

-- Goes On With A Flight From Where The Bot Sees Its Projectile
local function Follow(flights, flight, projectile, target, time)
    -- The Launch Was Only Supposed Until Now
    if flight.isSeen == false then
        flight.lowest, flight.highest = sight.GetHit(flight.source, target)
    end

    flight.typeName, flight.sourceUnit, flight.distance = projectile.typeName, projectile.source, projectile.speed * stepLength / 1000
    flight.x, flight.y, flight.remainder, flight.time = projectile.position.x, projectile.position.y, projectile.remainder, time
    flight.isSeen, flight.isListed = true, true
    table.insert(flights, flight)
end

-- Finds Out What Is On Its Way To A Creep, From What The Bot Sees In The Air, And From What It Knows To Have Been Launched
local function FollowFlights(known, target, projectiles, time)
    target.followedTime = time

    if projectiles == nil and #target.flights == 0 then
        return
    end

    local former, flights, unnamed = target.flights, {}, {}

    for _, flight in ipairs(former) do
        flight.isFlying = flight.time == time or Fly(flight, target, flight.distance * (time - flight.time) / stepLength)
        flight.time, flight.remainder = time, GetRemainder(target, flight.x, flight.y)
    end

    for _, projectile in ipairs(projectiles or {}) do
        projectile.remainder = GetRemainder(target, projectile.position.x, projectile.position.y)

        local flight = TakeFlight(former, projectile, IsListedFlight)

        if flight == nil and not IsShownAlready(known, flights, projectile) then
            flight = TakeFlight(former, projectile, IsAttackFlight)

            if flight == nil then
                table.insert(unnamed, projectile)
            end
        end

        if flight ~= nil then
            Follow(flights, flight, projectile, target, time)
        end
    end

    -- An Attack That Flies Under Its Own Name Comes Before One That May Fly Under Another One
    for _, projectile in ipairs(unnamed) do
        if not IsShownAlready(known, flights, projectile) then
            local flight = TakeFlight(former, projectile, IsChangedAttackFlight)

            if flight ~= nil then
                flight.source.otherNames[projectile.typeName] = true
            end

            Follow(flights, flight or Identify(known, projectile, target, time), projectile, target, time)
        end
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

    target.flights = flights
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

-- Returns Whether A Scene Shows Everybody Whom A Unit Can Notice, Whose Corners Are Taken To Be Like Its Own
local function ShowsSurroundings(scene, actor)
    local deltaX, deltaY = actor.startX - scene.x, actor.startY - scene.y

    return sqrt(deltaX * deltaX + deltaY * deltaY) + actor.aggroRange + 2 * actor.corner <= scene.radius
end

-- Returns Whom A Unit Can Attack, Each Followed By How The Unit Ranks It, With The Highest Of These Ranks
local function FindEnemies(actors, actor)
    local enemies, highestRank = {}, -math.huge

    for _, other in ipairs(actors) do
        -- Nobody Attacks What Is Out Of The Sight Of Its Team
        if other.team ~= actor.team and (other.isInSight or not actor.isOwn) then
            local ranks = GetRanks(actor, other)

            enemies[#enemies + 1] = other
            enemies[#enemies + 1] = ranks
            highestRank = max(highestRank, ranks.aggro, ranks.attack, ranks.proximity)

            -- Whoever Attacks A Hero Can Come Before Everybody Else
            if actor.helpingSteps > 0 and other.heroAttackStep ~= nil then
                highestRank = math.huge
            end
        end
    end

    enemies.highestRank = highestRank

    return enemies
end

-- Finds The Enemies Of Everybody Who Chooses Targets By Itself, Which Are The Same For All Units Of A Kind; Whoever Needs Them Calls This, And Only The First Call For A Scene Does Anything
function sight.FindAllEnemies(scene)
    if scene.areEnemiesFound then
        return
    end

    scene.areEnemiesFound = true

    local kinds = {}

    -- The Game Tells How A Unit Ranks Another One Only If The Bot Sees Both
    for _, actor in ipairs(scene.actors) do
        kinds[actor.team] = kinds[actor.team] or {}

        if kinds[actor.team][actor.kind] == nil or actor.isInSight then
            kinds[actor.team][actor.kind] = actor
        end
    end

    for _, actor in ipairs(scene.actors) do
        if not actor.isPlayers then
            local like = kinds[actor.team][actor.kind]

            scene.enemies[like] = scene.enemies[like] or FindEnemies(scene.actors, like)
            scene.enemies[actor] = scene.enemies[like]
            actor.enemies = scene.enemies[actor]
        end
    end
end

-- Returns Whether A Unit Is A Creep Of The Jungle That Aims At Nobody
local function IsBystander(actor)
    return actor.team == neutralTeam and actor.targetUnit == nil
end

-- Notes How Hard An Enemy Hits The Hero As Soon As It Is Seen, Since Nobody Can Tell Any More Once It Is Out Of Sight
local function NoteStrength(scene, actor, heroActor)
    if actor.highestDamage == nil and actor.time == scene.time and heroActor ~= nil and not actor.isOwn and actor.canStrike then
        sight.GetHit(actor, heroActor)
    end
end

-- Looks At Everybody Who Can Take Part In The Fights Around A Place
local function LookAround(shared, centre, radius)
    local time = HoN.GetGameTime()
    local scene = { time = time, x = centre.x, y = centre.y, radius = radius, actors = {}, bystanders = {}, byUnit = {}, enemies = {}, courses = {} }
    local known = shared.actors

    for _, unit in pairs(HoN.GetUnitsInRadius(centre, radius, units + buildings + heroes + alive)) do
        if unit:GetCanAttack() then
            local actor = GetActor(known, unit)

            if actor.time == time or LookAt(actor, time) then
                -- Creeps Of The Jungle Attack Whoever Comes Near Them, But Take No Part In The Fights Of Others Until They Aim At Somebody
                if IsBystander(actor) then
                    table.insert(scene.bystanders, actor)
                else
                    table.insert(scene.actors, actor)
                    scene.byUnit[unit] = actor
                end
            end
        end
    end

    for uniqueID, actor in pairs(known) do
        if actor.time ~= time then
            if actor.time == nil or time - actor.time > horizon or not actor.unit:IsValid() then
                known[uniqueID] = nil
            elseif IsBystander(actor) then
                -- A Camp Is Still There When The Trees Hide It
                if actor.unit:GetHealth() == nil and actor.unit:IsAlive() ~= false then
                    table.insert(scene.bystanders, actor)
                end
            elseif actor.unit:IsAlive() ~= false and scene.byUnit[actor.targetUnit] ~= nil and Remember(actor, time) then
                table.insert(scene.actors, actor)
                scene.byUnit[actor.unit] = actor
            end
        end
    end

    local heroActor = scene.byUnit[object:GetHeroUnit()]

    for _, actor in ipairs(scene.bystanders) do
        NoteStrength(scene, actor, heroActor)
    end

    for _, actor in ipairs(scene.actors) do
        local target, struck = scene.byUnit[actor.targetUnit], scene.byUnit[actor.struckUnit]

        -- What A Hit Does Can Be Told Only Before The Unit Dies Or Goes Out Of Sight, But Its Projectile May Land Later
        if target ~= nil and target.isCreep then
            sight.GetHit(actor, target)
        elseif target ~= nil then
            NoteStrength(scene, actor, heroActor)
        end

        -- What Is In The Air Lands, Whatever Happens To Whoever Has Launched It
        if struck ~= nil then
            if struck.isCreep and struck.followedTime ~= time and actor.projectileDistance ~= nil then
                Launch(actor, struck, time)
            end

            actor.struckUnit = nil
        end

        -- From Here On, The Fight Is Played Forward
        actor.x, actor.y, actor.walkStep, actor.deathStep = actor.startX, actor.startY, nil, nil
        actor.isInSight = actor.time == time
        shared.ranks[actor.kind] = shared.ranks[actor.kind] or {}
        actor.ranks = shared.ranks[actor.kind]
        actor.isAttackingHero = actor.heroAttackTime == time - stepLength
        actor.lastHeroAttackStep = actor.heroAttackTime ~= nil and (actor.heroAttackTime - time) / stepLength or nil

        -- What Is Longer Ago Draws Nobody Any More
        if actor.lastHeroAttackStep ~= nil and actor.lastHeroAttackStep + max(helpingStepsOfTowers, helpingStepsOfCreeps) <= 0 then
            actor.heroAttackTime, actor.lastHeroAttackStep = nil, nil
        end

        actor.heroAttackStep = actor.lastHeroAttackStep
    end

    shared.projectiles = shared.projectiles or GetProjectiles()
    scene.projectiles = shared.projectiles

    for _, actor in ipairs(scene.actors) do
        -- A Unit That Has No Target Any More Chooses Another One As Soon As Its Swing Is Over, And Goes On With That Until It Can Swing Again, But Names It Only Then
        if actor.targetUnit ~= nil and scene.byUnit[actor.targetUnit] == nil and scene.byUnit[actor.nextUnit] == nil and actor.freeStep == 0 and actor.firstReadyStep > 0 and not actor.isPlayers and ShowsSurroundings(scene, actor) then
            sight.FindAllEnemies(scene)

            local foe = sight.FindFoe(actor, nil, actor.x, actor.y, 0)

            actor.nextUnit = foe ~= nil and foe.unit or nil
        end

        if actor.isCreep and actor.followedTime ~= time then
            FollowFlights(known, actor, shared.projectiles[actor.unit], time)
        end
    end

    return scene
end

-- Returns Whether Another Bot Of The Team Has Looked At Any Unit Of A Scene Since, Which Changes What The Scene Tells About That Unit, Since All Scenes Share What Is Known About Each One
function sight.IsOutdated(scene)
    for _, actor in ipairs(scene.actors) do
        if actor.countedTime > scene.time then
            return true
        end
    end

    return false
end

-- Returns A Scene Of This Step That Shows Everything Around A Place, Which Another Bot May Have Looked At Already
-- It Holds Only Until Anybody Looks At Its Units In A Later Step, So Whoever Needs Something Of It For Longer Has To Copy That
function sight.GetScene(shared, centre, radius)
    local time = HoN.GetGameTime()

    if shared.time ~= time then
        shared.time, shared.scenes, shared.actors, shared.projectiles = time, {}, shared.actors or {}, nil
        shared.ranks = shared.ranks or {}
    end

    for _, scene in ipairs(shared.scenes) do
        if sqrt((scene.x - centre.x) ^ 2 + (scene.y - centre.y) ^ 2) + radius <= scene.radius then
            return scene
        end
    end

    -- The Bots Whose Heroes Reach Farther Can Share It Too
    shared.radius = max(shared.radius or 0, radius)

    local scene = LookAround(shared, centre, shared.radius + sharedDistance)

    table.insert(shared.scenes, scene)

    return scene
end
