-- What The Health Of The Hero Is Worth, And What The Hero Does For It: When It Uses A Healing Item, When It Goes Home, And When It Comes Back

local object = getfenv(0).object

object.health = {}

local health = object.health

-- What "HoN.GetUnitsInRadius" Is Asked For
local buildings, alive = 0x02, 0x20

-- What It Is Worth, In The Worth Of Creeps, To Keep All Of The Health Instead Of A Little More Than A Third Of It, Or Any Share Instead Of A Little More Than A Third Of That Share; Every Point Counts For More, The Fewer Of Them Are Left
local healthWorth = 400

-- What A Second Away From The Creeps Costs, In The Worth Of Creeps That Is Lost With It
health.secondWorth = 8

-- A Hero At Home Is Healthy With This Share Of Its Health
local healthyShare = 0.95

-- Looking Through The Items, And For The Way Home, In Every Frame Would Only Take Time, In Milliseconds
local usingInterval, waySearchingInterval = 250, 500
local nextUsingTime, nextWaySearchingTime = 0, 0

-- How Far Away The Hero Looks For Something That An Item Needs, Such As A Tree, How Far It Walks Around The Creeps Of The Enemy, And How Near It Comes To The End Of Such A Detour, In Game Units
local searchingRadius, detour, arrivingDistance = 600, 900, 100

-- How Much Longer Than A Straight Line The Walk To The End Of A Detour Can Be, As A Share Of It
local longestWalk = 1.2

-- Whoever Has Hit The Hero May Do So Again For This Long, In Milliseconds
local hitTime = 5000

-- How The Hero Is In This Frame, And How Much Of Its Health Is Left Once Everything Has Landed That Is In The Air
local hero, current, maximum, healing = nil, 0, 0, 0
local remaining = 0
local lastHitTime

-- What Never Changes In A Match: The Healing Well Of The Team, And What Each Kind Of Item Does
local well
local effects = {}

-----------------------------------------------------------------------------
-- What Health Is Worth
-----------------------------------------------------------------------------

-- Returns What It Costs The Hero To Take This Much Damage, Which Is More Than Anything If The Hero Dies Of It
function health.GetCost(damage)
    if damage >= remaining then
        return math.huge
    end

    return healthWorth * math.log(remaining / (remaining - damage))
end

-----------------------------------------------------------------------------
-- What Heals The Hero
-----------------------------------------------------------------------------

local function FindChild(node, name)
    for _, child in ipairs(node.children) do
        if child.name == name then
            return child
        end
    end
end

local function HasDescendant(node, name)
    for _, child in ipairs(node.children) do
        if child.name == name or HasDescendant(child, name) then
            return true
        end
    end

    return false
end

-- Returns How Much Health A State Gives Back In A Second, And Whether It Ends When Somebody Other Than A Creep Hits The Hero, Or Nothing If It Does Not Heal
local function ReadState(name)
    local definition = HoN.GetDefinition(name)
    local onFrame, onDamaged = definition ~= nil and FindChild(definition, 'onframe'), definition ~= nil and FindChild(definition, 'ondamaged')
    local heal = onFrame and FindChild(onFrame, 'heal')

    if not heal or heal.attributes.b ~= 'frametime' or heal.attributes.op ~= 'mult' then
        return nil
    end

    return tonumber(heal.attributes.a), onDamaged and HasDescendant(onDamaged, 'expire') or false
end

-- Returns How An Item Heals Whoever Uses It, Or FALSE If It Does Not
local function GetEffect(typeName)
    if effects[typeName] == nil then
        local definition = HoN.GetDefinition(typeName)
        local onImpact = definition ~= nil and FindChild(definition, 'onimpact')
        local state = onImpact and FindChild(onImpact, 'applystate')
        local rate, endsWhenHit

        if state then
            rate, endsWhenHit = ReadState(state.attributes.name)
        end

        local duration = state and tonumber(state.attributes.duration)

        effects[typeName] = rate and duration and definition.attributes.actiontype == 'target_entity' and {
            stateName = state.attributes.name,
            rate = rate,
            duration = duration,
            endsWhenHit = endsWhenHit,
            needsTree = definition.attributes.targetscheme == 'trees'
        } or false
    end

    return effects[typeName]
end

-- Returns The Items That Heal The Hero And That It Can Use Now, Each With Its "effect"
local function FindItems()
    local items = {}

    for slot, item in pairs(hero:GetInventory()) do
        local effect = item:CanActivate() and item:GetCharges() > 0 and GetEffect(item:GetTypeName())

        if effect then
            table.insert(items, { item = item, effect = effect })
        end
    end

    return items
end

-- Returns How Much Health The Hero Still Gets From The Items That It Has Used
local function GetPendingHealth()
    local pending = 0

    for _, state in ipairs(hero:GetStates()) do
        for _, effect in pairs(effects) do
            if effect and effect.stateName == state.name then
                pending = pending + effect.rate * (state.remainingTime or 0) / 1000
            end
        end
    end

    return pending
end

-- Returns The Nearest Tree That The Hero Can Use An Item At Without Being Hit, If There Is One
local function FindTree(now)
    local position, speed = hero:GetPosition(), hero:GetMoveSpeed() / 1000
    local nearest, nearestDistance = nil, math.huge

    for _, tree in pairs(HoN.GetTreesInRadius(position, searchingRadius)) do
        local place = tree:GetPosition()
        local distance = Vector3.Distance2D(position, place)

        if distance < nearestDistance and object.positioning.GetLoss(place.x, place.y, now + distance / speed, now + distance / speed) == 0 then
            nearest, nearestDistance = tree, distance
        end
    end

    return nearest, nearestDistance / speed
end

-- Uses An Item That Heals The Hero As Soon As Nothing Of That Would Be Wasted, And Returns Whether The Hero Is Busy With It
function health.UseItem()
    local now, behaviour, swing = HoN.GetGameTime(), hero:GetBehavior(), object.brain.plan[1]

    if behaviour ~= nil and behaviour:GetType() == 'Ability' then
        return true
    elseif now < nextUsingTime then
        return false
    end

    nextUsingTime = now + usingInterval

    local missing = maximum - current - GetPendingHealth()

    for _, item in ipairs(FindItems()) do
        local effect = item.effect

        -- The Hero Also Heals On Its Own Meanwhile
        if missing >= (effect.rate + healing) * effect.duration / 1000 then
            if effect.needsTree then
                local tree, walkingTime = FindTree(now)

                -- The Hero Has To Be Back In Time For Its Next Swing
                if tree ~= nil and (swing == nil or swing.time > now + 2 * walkingTime + usingInterval) then
                    object:OrderItemEntity(item.item, tree)

                    return true
                end
            elseif not effect.endsWhenHit or (lastHitTime == nil or now >= lastHitTime + hitTime) and not object.positioning.IsHitByOthers(effect.duration) then
                object:OrderItemEntity(item.item, hero)

                return false
            end
        end
    end

    return false
end

-----------------------------------------------------------------------------
-- The Way Home
-----------------------------------------------------------------------------

-- Whether The Hero Goes Home Or Heals There, By Which Place It Goes, And What That Way Cost When It Was Chosen
local isGoingHome = false
local wayPoint, wayCost

-- Returns Where The Team Heals, With How Far Away That Works, As "radius", And Which Share Of All Its Health A Hero Gets There In A Second, As "rate", Or FALSE If There Is None
function health.GetWell()
    if well ~= nil then
        return well
    end

    -- Not Every Map Has One
    well = false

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

    return well
end

-- Returns Whether It Is Worth More To Be Healthy Again Than What The Hero Can Take On The Lane Until Then
local function IsWorthTheWay()
    local expected = current + GetPendingHealth()

    -- What The Hero Can Still Use On The Lane Heals It Sooner
    for _, item in ipairs(FindItems()) do
        expected = expected + item.effect.rate * item.effect.duration / 1000
    end

    local share = math.min(1, expected / maximum)
    local walkingSeconds = Vector3.Distance2D(hero:GetPosition(), well.position) / hero:GetMoveSpeed()

    return -healthWorth * math.log(share) > health.secondWorth * (2 * walkingSeconds + (1 - share) / well.rate)
end

-- Returns What It Costs To Go Home By A Place, With What The Hero Loses Until It Is Some Way Past It, And How Much Damage It Takes Until Then On Average
local function GetCostOfWay(place, now, position, distance)
    local length, left = Vector3.Distance2D(position, place), Vector3.Distance2D(place, well.position)
    local nextPlace = place + (well.position - place) * math.min(1, detour / math.max(1, left))
    local speed = hero:GetMoveSpeed()
    local damage, average = object.positioning.GetDamageOnWay(position, place, now)
    local nextDamage, nextAverage = object.positioning.GetDamageOnWay(place, nextPlace, now + length / speed * 1000)

    return health.secondWorth * (length + left - distance) / speed + health.GetCost(damage + nextDamage), average + nextAverage
end

-- Returns Whether The Hero Can Walk To A Place Without Going Around Much
local function IsReachable(place, position)
    local length = HoN.GetPathLength(position, place)

    return length ~= nil and length <= Vector3.Distance2D(position, place) * longestWalk
end

-- Returns Where The Hero Goes To Get Home, Which Is Around The Creeps Of The Enemy If They Stand In Its Way, And Where It Stays Once It Is There; If It Would Die On Every Way, It Takes The One With The Least Damage
function health.GetWayHome()
    local now, position = HoN.GetGameTime(), hero:GetPosition()
    local distance = Vector3.Distance2D(position, well.position)

    if distance < well.radius / 2 then
        wayPoint = nil

        return position
    elseif wayPoint ~= nil and now < nextWaySearchingTime then
        return wayPoint
    end

    nextWaySearchingTime = now + waySearchingInterval

    -- Two Ways Can Cost Nearly The Same, And The Hero Must Not Turn Around Between Them
    if wayPoint ~= nil and wayPoint ~= well.position and wayCost < math.huge and Vector3.Distance2D(position, wayPoint) > arrivingDistance and GetCostOfWay(wayPoint, now, position, distance) <= wayCost then
        return wayPoint
    end

    local direction = (well.position - position) / distance
    local length = math.min(distance, detour)
    local leastAverage

    for _, angle in ipairs { 0, 45, -45, 90, -90, 135, -135 } do
        local cosine, sine = math.cos(math.rad(angle)), math.sin(math.rad(angle))
        local place = position + Vector3.Create(direction.x * cosine - direction.y * sine, direction.y * cosine + direction.x * sine) * length
        local cost, average = GetCostOfWay(place, now, position, distance)

        if angle == 0 or (cost < wayCost or cost == wayCost and average < leastAverage) and IsReachable(place, position) then
            wayPoint, wayCost, leastAverage = angle == 0 and well.position or place, cost, average
        end

        -- Nothing Is Shorter Than The Straight Way
        if angle == 0 and cost < 1 then
            break
        end
    end

    return wayPoint
end

-- Returns Whether The Hero Is On Its Way Home Or Heals There
function health.IsGoingHome()
    return isGoingHome
end

-- Decides Whether The Hero Goes Home, Or Comes Back, Which Is To Be Called Once In A Frame After The Place Was Chosen
function health.Decide()
    if hero == nil or not health.GetWell() then
        isGoingHome = false
    elseif object.positioning.IsDeadly() then
        isGoingHome = true
    elseif isGoingHome then
        isGoingHome = current < maximum * healthyShare
    elseif current < maximum * healthyShare then
        isGoingHome = IsWorthTheWay()
    end

    if not isGoingHome then
        wayPoint = nil
    end
end

-- Returns How Much Damage Is On Its Way To The Hero, As Far As The Bot Can Know, From Attacks That Were Launched Already
local function GetComingDamage()
    local scene, damage, sources = object.forecast.GetScene(), 0, {}
    local heroActor = scene ~= nil and scene.byUnit[hero] or nil

    for _, projectile in ipairs(heroActor ~= nil and scene.projectiles[hero] or {}) do
        local source = scene.byUnit[projectile.source]

        -- A Shot Can Be Shown As Several Projectiles
        if source ~= nil and source.projectileNames[projectile.typeName] and not sources[source] then
            local _, highest = object.sight.GetHit(source, heroActor)

            damage = damage + (highest < math.huge and highest or 0)
            sources[source] = true
        end
    end

    return damage
end

-- Takes In How The Hero Is, Which Is To Be Called In Every Frame Before The Questions Above
function health.Update()
    hero = object:GetHeroUnit()

    if hero == nil or not hero:IsAlive() then
        hero, lastHitTime = nil, nil

        return
    end

    current, maximum, healing = hero:GetHealth(), hero:GetMaxHealth(), hero:GetHealthRegen()
    remaining = math.max(1, current - GetComingDamage())

    for _, event in ipairs(object.brain.events) do
        if event.Type == 'Damage' and (event.SourceUnit == nil or event.SourceUnit:IsHero() or event.SourceUnit:IsBuilding()) then
            lastHitTime = HoN.GetGameTime()
        end
    end
end
