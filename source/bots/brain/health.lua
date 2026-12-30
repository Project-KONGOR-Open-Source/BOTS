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
health.healthyShare = 0.95

-- How Much Longer Than A Straight Walk The Way To A Tree Can Take, As A Share Of It
local longestTrip = 2

-- Looking Through The Items, And For The Way Home, In Every Frame Would Only Take Time, In Milliseconds
local usingInterval, waySearchingInterval = 250, 500
local nextUsingTime, nextWaySearchingTime = 0, 0

-- How Far Away The Hero Looks For Something That An Item Needs, Such As A Tree, How Far It Walks Aside At Most On Its Way Home, How Much Less It Tries Where It Cannot Walk That Far, And How Near It Comes To The End Of Such A Detour, In Game Units
local searchingRadius, detour, detourStep, arrivingDistance = 600, 900, 150, 100

-- Which Share Of The Damage On Its Way Another Way Has To Have At Most, Until The Hero Turns Around Although It Would Die On Both
local turningShare = 0.5

-- A Hero That Is Chased Does Not Turn Away From Its Home, Or From Where It Was Going, By More Than This Angle, Of Which This Is The Cosine
local sharpestTurn = math.cos(math.rad(120))

-- Whoever Has Hit The Hero May Do So Again For This Long, In Milliseconds
local hitTime = 5000

-- Hits That Follow Each Other No Later Than This Count As One, In Milliseconds
local joiningTime = 100

-- How The Hero Is In This Frame, How Much Of Its Health Is Left Once Everything Has Landed That Is In The Air, And Whether Anybody But A Creep Has Shot Any Of That
local hero, current, maximum, healing = nil, 0, 0, 0
local remaining, isShotAt = 0, false

-- When Anybody But A Creep Has Hit The Hero Last, And How Long After The Hit Before It
local lastHitTime, hitInterval

-- What The Hero Uses As Soon As It Is Not Busy, And For Which Item It Is On Its Way To A Tree
local choice, trip

-- After How Long All Felled Trees Have Grown Again, In Milliseconds
health.growingTime = 300000

-- Trees That The Hero Has Not Reached In Time, And Does Not Try Again Until All Trees Have Grown Again, And When It Has Lost The Last One
local lostTrees, losingTime = {}, 0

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
            price = (tonumber(definition.attributes.cost) or 0) / (tonumber(definition.attributes.initialcharges) or 1),
            usingTime = tonumber(definition.attributes.casttime) or 0,
            endsWhenHit = endsWhenHit,
            needsTree = definition.attributes.targetscheme == 'trees'
        } or false
    end

    return effects[typeName]
end

-- Returns Whether The Hero Can Use An Item Now, And Whether That Does More Than To Begin An Effect Anew That Still Works
local function IsUseful(item, effect)
    return item:IsValid() and item:CanActivate() and item:GetCharges() > 0 and not hero:HasState(effect.stateName)
end

-- Returns The Items That Heal The Hero And That It Can Use Now, Each With Its "effect"
local function FindItems()
    local items = {}

    for slot, item in pairs(hero:GetInventory()) do
        local effect = GetEffect(item:GetTypeName())

        if effect and IsUseful(item, effect) then
            table.insert(items, { item = item, effect = effect })
        end
    end

    return items
end

-- Returns How Long An Effect Works At Most This Long, Which Is Until The Next Hit If That Ends It; Whoever Hits The Hero Again And Again Does So About As Often As Before, And The Longer Nobody Has, The Longer It Takes
local function GetWorkingTime(effect, duration)
    if not effect.endsWhenHit then
        return duration
    elseif isShotAt then
        return 0
    end

    local quietTime = object.danger.GetQuietTime(duration)
    local sinceHit = lastHitTime ~= nil and HoN.GetGameTime() - lastHitTime or hitTime

    if sinceHit < hitTime then
        quietTime = math.min(quietTime, math.max(hitInterval - sinceHit, sinceHit))
    end

    return quietTime
end

-- Returns How Much Health The Hero Still Gets From The Items That It Has Used
local function GetPendingHealth()
    local pending = 0

    for _, state in ipairs(hero:GetStates()) do
        for _, effect in pairs(effects) do
            if effect and effect.stateName == state.name then
                pending = pending + effect.rate * GetWorkingTime(effect, state.remainingTime or 0) / 1000
            end
        end
    end

    return pending
end

-- Returns What It Is Worth To Use An Item Now Instead Of Keeping It, And How Much Health The Hero Gets From It; What Would Be Wasted Costs Its Share Of The Price
local function GetWorthOfEffect(effect, expected)
    local workingSeconds = GetWorkingTime(effect, effect.duration) / 1000

    -- The Hero Also Heals On Its Own Meanwhile
    local healed = math.max(0, math.min(effect.rate * workingSeconds, maximum - expected - healing * workingSeconds))
    local usedShare = healed / (effect.rate * effect.duration / 1000)

    return healthWorth * math.log((expected + healed) / expected) - effect.price * (1 - usedShare), healed
end

-- Returns What It Costs To Walk To A Tree, To Use An Item There, And To Walk Back
local function GetCostOfTree(place, effect, now)
    local position = hero:GetPosition()
    local walkingTime = Vector3.Distance2D(position, place) / hero:GetMoveSpeed() * 1000
    local arrivalTime = now + walkingTime
    local leavingTime = arrivalTime + effect.usingTime
    local damage = object.danger.GetDamageOnWay({ position, place }, now)
        + object.danger.GetDamageAt(place.x, place.y, arrivalTime, leavingTime)
        + object.danger.GetDamageOnWay({ place, position }, leavingTime)

    return health.secondWorth * 2 * walkingTime / 1000 + health.GetCost(damage)
end

-- Returns The Tree That Costs The Hero The Least, With What It Costs, If There Is One From Where It Is Back In Time For Its Next Swing
local function FindTree(effect, now)
    local position, swing = hero:GetPosition(), object.brain.plan[1]
    local speed = hero:GetMoveSpeed() / 1000
    local latestWalk = swing ~= nil and (swing.time - now - usingInterval) / 2 or math.huge
    local best, bestCost = nil, math.huge

    if next(lostTrees) ~= nil and now - losingTime > health.growingTime then
        lostTrees = {}
    end

    for _, tree in pairs(HoN.GetTreesInRadius(position, searchingRadius)) do
        local walkingTime = Vector3.Distance2D(position, tree:GetPosition()) / speed

        -- The Walk Alone Can Cost Too Much Already
        if not lostTrees[tree] and walkingTime < latestWalk and health.secondWorth * 2 * walkingTime / 1000 < bestCost then
            local cost = GetCostOfTree(tree:GetPosition(), effect, now)

            if cost < bestCost then
                best, bestCost = tree, cost
            end
        end
    end

    return best, bestCost
end

-- Returns The Item That Is Worth The Most If The Hero Uses It Now, With Its "worth", How Much Health It Gives Back, As "healed", And At Which "tree", Or Nothing If It Is Better To Keep Them All
local function ChooseItem(now, expected)
    local best

    for _, item in ipairs(FindItems()) do
        local worth, healed = GetWorthOfEffect(item.effect, expected)
        local tree, cost = nil, 0

        -- On Its Way Home, The Hero Does Not Turn Around For A Tree
        if worth > 0 and item.effect.needsTree then
            tree, cost = FindTree(item.effect, now)
            worth = tree ~= nil and not health.IsGoingHome() and worth - cost or 0
        end

        if worth > (best ~= nil and best.worth or 0) then
            best = { item = item.item, effect = item.effect, worth = worth, healed = healed, tree = tree }
        end
    end

    return best
end

-- Returns Whether The Hero Is Busy With An Item, Which It Gives Up On Its Way To A Tree Once That Costs More Than It Brings
local function IsUsingItem(now)
    local behaviour = hero:GetBehavior()

    if behaviour == nil or behaviour:GetType() ~= 'Ability' then
        trip = nil

        return false
    elseif trip == nil or now < trip.nextTime then
        return true
    end

    trip.nextTime = now + usingInterval

    if now > trip.latestTime then
        lostTrees[trip.tree], losingTime = true, now
    elseif GetWorthOfEffect(trip.effect, remaining + GetPendingHealth()) > GetCostOfTree(trip.place, trip.effect, now) then
        return true
    end

    choice, trip = nil, nil
    object.orders.Give('Order', hero, 'Hold')

    return false
end

-- Uses The Item That Was Chosen, And Returns Whether The Hero Is Busy With One
function health.UseItem()
    local now = HoN.GetGameTime()

    if IsUsingItem(now) then
        return true
    end

    -- Somebody Can Have Felled The Tree Since The Choice
    local place = choice ~= nil and choice.tree ~= nil and choice.tree:GetPosition() or nil

    if choice == nil or choice.tree ~= nil and place == nil or not IsUseful(choice.item, choice.effect) then
        choice = nil

        return false
    end

    object.orders.Give('OrderItemEntity', choice.item, choice.tree or hero)

    if place ~= nil then
        local walkingTime = Vector3.Distance2D(hero:GetPosition(), place) / hero:GetMoveSpeed() * 1000

        trip = { tree = choice.tree, place = place, effect = choice.effect, nextTime = now + usingInterval, latestTime = now + longestTrip * walkingTime + choice.effect.usingTime + usingInterval }
    end

    choice = nil

    return trip ~= nil
end

-----------------------------------------------------------------------------
-- The Way Home
-----------------------------------------------------------------------------

-- Whether The Hero Goes Home Or Heals There, Whether It Does So Only Because Its Place Was Deadly, By Which Place It Goes, Where Its Detour Began, And What That Way Cost When It Was Chosen
local isGoingHome, isFleeing = false, false
local wayPoint, wayStart, wayCost

-- The Corners Of The Walk Home From Where The Hero Was At The Last Look, Without A Detour And By The Place It Goes By; They Are Kept, Since Asking For A Long Walk Is Dear
local homeWalk, detourWalk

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

-- Returns What It Is Worth To Go Home And To Come Back Healthy, Less What The Hero Can Take On The Lane Until Then
local function GetWorthOfGoingHome(expected)
    local share = math.min(1, expected / maximum)
    local walkingSeconds = Vector3.Distance2D(hero:GetPosition(), well.position) / hero:GetMoveSpeed()

    return -healthWorth * math.log(share) - health.secondWorth * (2 * walkingSeconds + (1 - share) / well.rate)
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

    local speed = hero:GetMoveSpeed()
    local damage, average = object.danger.GetDamageOnWay(judged, now, (length - nextLeft) / speed * 1000)

    return health.secondWorth * (length - distance) / speed + health.GetCost(damage), average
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
    local now, position = HoN.GetGameTime(), hero:GetPosition()
    local distance = Vector3.Distance2D(position, well.position)

    if distance < well.radius / 2 then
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

-- Returns Whether The Hero Is On Its Way Home Or Heals There
function health.IsGoingHome()
    return isGoingHome
end

-- Returns Whether It Is Best To Go Home, Or To Go On Doing So, Instead Of Using The Item That Was Chosen Or Of Waiting
local function IsHomeBest(expected)
    local worth = GetWorthOfGoingHome(expected)

    if choice == nil then
        return isGoingHome or worth > 0
    end

    return worth > choice.worth + math.max(0, GetWorthOfGoingHome(expected + choice.healed))
end

-- Decides Whether The Hero Uses An Item, Goes Home, Or Comes Back, Which Is To Be Called Once In A Frame After The Place Was Chosen, With Whether The Hero Dies Wherever It Stands On The Lane
function health.Decide(isDeadly)
    local now = HoN.GetGameTime()
    local hasDecided, expected, pending = hero ~= nil, nil, nil

    if hero == nil then
        choice, isGoingHome = nil, false
    elseif isDeadly and health.GetWell() then
        isFleeing = isFleeing or not isGoingHome
        choice, isGoingHome = nil, true
    elseif current >= maximum * health.healthyShare then
        choice, isGoingHome = nil, false
    elseif now >= nextUsingTime then
        pending = GetPendingHealth()
        expected = remaining + pending
        nextUsingTime = now + usingInterval
        isGoingHome, isFleeing = isGoingHome and not isFleeing, false

        -- At Home, The Well Heals The Hero For Nothing
        choice = not (health.GetWell() and Vector3.Distance2D(hero:GetPosition(), well.position) < well.radius) and ChooseItem(now, expected) or nil
        isGoingHome = health.GetWell() and IsHomeBest(expected)

        if isGoingHome then
            choice = nil
        end
    else
        hasDecided = false
    end

    if not isGoingHome then
        wayPoint, homeWalk, detourWalk, isFleeing = nil, nil, nil, false
    end

    if hasDecided then
        object.journal.NoteHealth(isGoingHome, isFleeing, choice, expected, pending, GetWorthOfGoingHome)
    end
end

-- Returns How Much Damage Is On Its Way To The Hero, As Far As The Bot Can Know, From Attacks That Were Launched Already, And Whether Anybody But A Creep Has Launched One
local function GetComingDamage()
    local scene, damage, isDealtByOthers, sources = object.forecast.GetScene(), 0, false, {}
    local heroActor = scene ~= nil and scene.byUnit[hero] or nil

    for _, projectile in ipairs(heroActor ~= nil and scene.projectiles[hero] or {}) do
        local source = scene.byUnit[projectile.source]

        -- A Shot Can Be Shown As Several Projectiles
        if source ~= nil and source.projectileNames[projectile.typeName] and not sources[source] then
            local _, highest = object.sight.GetHit(source, heroActor)

            damage = damage + (highest < math.huge and highest or 0)
            isDealtByOthers = isDealtByOthers or not source.isCreep
            sources[source] = true
        end
    end

    return damage, isDealtByOthers
end

-- Takes In How The Hero Is, Which Is To Be Called In Every Frame Before The Questions Above
function health.Update()
    hero = object:GetHeroUnit()

    if hero == nil or not hero:IsAlive() then
        hero, lastHitTime, trip = nil, nil, nil

        return
    end

    current, maximum, healing = hero:GetHealth(), hero:GetMaxHealth(), hero:GetHealthRegen()

    local comingDamage, isDealtByOthers = GetComingDamage()

    remaining, isShotAt = math.max(1, current - comingDamage), isDealtByOthers

    for _, event in ipairs(object.brain.events) do
        local source = event.SourceUnit

        -- Whoever Is Gone By Now, Such As A Copy Of A Hero, Does Not Hit The Hero Again
        if event.Type == 'Damage' and (source == nil or source:IsValid() and (source:IsHero() or source:IsBuilding())) then
            local now = HoN.GetGameTime()

            if lastHitTime == nil or now - lastHitTime > joiningTime then
                hitInterval = lastHitTime ~= nil and math.min(hitTime, now - lastHitTime) or hitTime
                lastHitTime = now
            end
        end
    end
end
