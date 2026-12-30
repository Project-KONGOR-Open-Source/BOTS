-- What The Health Of The Hero Is Worth, And What The Hero Does For It: When It Uses A Healing Item, When It Goes Home, And When It Comes Back

local object = getfenv(0).object

object.health = { shared = {} }

local health = object.health
local shared = health.shared

runfile '/bots/brain/health_home.lua'

-- A Hero At Home Is Healthy With This Share Of Its Health
health.healthyShare = 0.95

-- How Much Longer Than A Straight Walk The Way To A Tree Can Take, As A Share Of It
local longestTrip = 2

-- Looking Through The Items In Every Frame Would Only Take Time, In Milliseconds
local usingInterval = 250
local nextUsingTime = 0

-- How Far Away The Hero Looks For Something That An Item Needs, Such As A Tree, In Game Units
local searchingRadius = 600

-- Whoever Has Hit The Hero May Do So Again For This Long, In Milliseconds
local hitTime = 5000

-- Hits That Follow Each Other No Later Than This Count As One, In Milliseconds
local joiningTime = 100

-- How The Hero Is In This Frame, How Much Of Its Health Is Left Once Everything Has Landed That Is In The Air, And Whether Anybody But A Creep Has Shot Any Of That
local hero, current, maximum, healing = nil, 0, 1, 0
local remaining, isShotAt = 0, false

-- When Anybody But A Creep Has Hit The Hero Last, And How Long After The Hit Before It
local lastHitTime, hitInterval

-- What The Hero Uses As Soon As It Is Not Busy, And For Which Item It Is On Its Way To A Tree
local choice, trip

-- After How Long All Felled Trees Have Grown Again, In Milliseconds
health.growingTime = 300000

-- Trees That The Hero Has Not Reached In Time, And Does Not Try Again Until All Trees Have Grown Again, And When It Has Lost The Last One
local lostTrees, losingTime = {}, 0

-- What Each Kind Of Item Does, Which Never Changes In A Match
local effects = {}

-----------------------------------------------------------------------------
-- What Health Is Worth
-----------------------------------------------------------------------------

-- Returns Which Share Of All Its Health The Hero Has Once Everything Has Landed That Is In The Air
function health.GetShare()
    return remaining / maximum
end

-- Returns What It Costs The Hero To Take This Much Damage, Which Is More Than Anything If The Hero Dies Of It
function health.GetCost(damage)
    return -object.worth.GetHealthWorth((remaining - damage) / maximum)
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

    return object.worth.GetHealthWorth((expected + healed) / maximum, expected / maximum) - effect.price * (1 - usedShare), healed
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

    return object.worth.GetSecondWorth() * 2 * walkingTime / 1000 + health.GetCost(damage)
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
        if not lostTrees[tree] and walkingTime < latestWalk and object.worth.GetSecondWorth() * 2 * walkingTime / 1000 < bestCost then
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
-- When The Hero Goes Home
-----------------------------------------------------------------------------

-- Whether The Hero Goes Home Or Heals There, And Whether It Does So Only Because Its Place Was Deadly
local isGoingHome, isFleeing = false, false

-- Returns What It Is Worth To Go Home And To Come Back Healthy, Less What The Hero Can Take On The Lane Until Then
local function GetWorthOfGoingHome(expected)
    local share, well = math.min(1, expected / maximum), health.GetWell()
    local walkingSeconds = Vector3.Distance2D(hero:GetPosition(), well.position) / hero:GetMoveSpeed()

    return object.worth.GetHealthWorth(1, share) - object.worth.GetSecondWorth() * (2 * walkingSeconds + (1 - share) / well.rate)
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
        local well = health.GetWell()

        pending = GetPendingHealth()
        expected = remaining + pending
        nextUsingTime = now + usingInterval
        isGoingHome, isFleeing = isGoingHome and not isFleeing, false

        -- At Home, The Well Heals The Hero For Nothing
        choice = not (well and Vector3.Distance2D(hero:GetPosition(), well.position) < well.radius) and ChooseItem(now, expected) or nil
        isGoingHome = well and IsHomeBest(expected)

        if isGoingHome then
            choice = nil
        end
    else
        hasDecided = false
    end

    if not isGoingHome then
        isFleeing = false
        shared.EndTrip()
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
