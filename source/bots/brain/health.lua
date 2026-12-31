-- What The Health Of The Hero Is Worth, And What The Hero Does For It: When It Uses A Healing Item, When It Goes Home, And When It Comes Back

local object = getfenv(0).object

object.health = { shared = {} }

local health = object.health
local shared = health.shared
local levels = object.levels

runfile '/bots/brain/health_home.lua'

-- A Hero At Home Is Healthy With This Share Of Its Health
health.healthyShare = 0.95

-- How Much Longer Than A Straight Walk The Way To A Tree Can Take, As A Share Of It
local longestTrip = 2

-- Weighing What To Do For The Health In Every Frame Would Only Take Time, In Milliseconds
local weighingInterval = 250
local nextWeighingTime = 0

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

-- Which Item The Hero Uses As Soon As It Has The Time, And For Which One It Is On Its Way To A Tree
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

-- Returns What An Item Brings If The Hero Uses It Now Instead Of Keeping It, What It Costs That A Part Of It Would Be Wasted, Which Is That Share Of Its Price, And How Much Health The Hero Gets From It
local function GetWorthOfEffect(effect, expected)
    local workingSeconds = GetWorkingTime(effect, effect.duration) / 1000

    -- The Hero Also Heals On Its Own Meanwhile
    local healed = math.max(0, math.min(effect.rate * workingSeconds, maximum - expected - healing * workingSeconds))
    local usedShare = healed / (effect.rate * effect.duration / 1000)

    return object.worth.GetHealthWorth((expected + healed) / maximum, expected / maximum), effect.price * (1 - usedShare), healed
end

-- Returns How Much More It Brings To Use An Item Than To Go On Without It, As The Bot Judges That, Who Can Misjudge What The Item Brings, But Not What It Costs, Nor How Long The Hero Walks For It
local function GetGainOfItem(worth, cost, walkingTime)
    return worth * levels.GetJudgement('plan', 'item') - cost - object.worth.GetSecondWorth() * walkingTime / 1000
end

-- Returns What It Costs To Walk To A Tree, To Use An Item There, And To Walk Back, Except For The Time
local function GetCostOfTree(place, effect, now)
    local position = hero:GetPosition()
    local walkingTime = Vector3.Distance2D(position, place) / hero:GetMoveSpeed() * 1000
    local arrivalTime = now + walkingTime
    local leavingTime = arrivalTime + effect.usingTime
    local damage = object.danger.GetDamageOnWay({ position, place }, now)
        + object.danger.GetDamageAt(place.x, place.y, arrivalTime, leavingTime)
        + object.danger.GetDamageOnWay({ place, position }, leavingTime)

    return health.GetCost(damage), walkingTime
end

-- Returns The Tree That Costs The Hero The Least, With What It Costs Except For The Time, And How Long It Walks There, If There Is One From Where It Is Back As Long As It Is Free
local function FindTree(effect, now, freeTime)
    local position, speed = hero:GetPosition(), hero:GetMoveSpeed() / 1000
    local latestWalk = (freeTime - now - effect.usingTime - weighingInterval) / 2
    local best, bestCost, bestSum, bestTime = nil, 0, math.huge, 0

    if next(lostTrees) ~= nil and now - losingTime > health.growingTime then
        lostTrees = {}
    end

    for _, tree in pairs(HoN.GetTreesInRadius(position, searchingRadius)) do
        local walkingTime = Vector3.Distance2D(position, tree:GetPosition()) / speed
        local costOfTime = object.worth.GetSecondWorth() * 2 * walkingTime / 1000

        -- The Walk Alone Can Cost Too Much Already
        if not lostTrees[tree] and walkingTime < latestWalk and costOfTime < bestSum then
            local cost = GetCostOfTree(tree:GetPosition(), effect, now)

            if cost + costOfTime < bestSum then
                best, bestCost, bestSum, bestTime = tree, cost, cost + costOfTime, walkingTime
            end
        end
    end

    return best, bestCost, bestTime
end

-- Returns The Item That Brings The Most If The Hero Uses It Now, As The Bot Judges That, Or Nothing If It Is Better To Keep Them All: What It Brings, As "worth", And What It Costs, As "cost", How Much More That Is Than To Go On Without It, As "gain", How Much Health It Gives Back, As "healed", How Long It Keeps The Hero, As "duration", And At Which "tree"
local function ChooseItem(now, expected, freeTime)
    local best

    for _, item in ipairs(FindItems()) do
        local effect = item.effect
        local worth, cost, healed = GetWorthOfEffect(effect, expected)
        local gain, tree, walkingTime = GetGainOfItem(worth, cost, 0), nil, 0

        -- On Its Way Home, The Hero Does Not Turn Around For A Tree
        if gain > 0 and effect.needsTree then
            local costOfTree

            tree, costOfTree, walkingTime = FindTree(effect, now, freeTime)
            cost = cost + costOfTree
            gain = tree ~= nil and not health.IsGoingHome() and GetGainOfItem(worth, cost, 2 * walkingTime) or 0
        end

        if gain > (best ~= nil and best.gain or 0) then
            best = { item = item.item, effect = effect, worth = worth, cost = cost, gain = gain, healed = healed, tree = tree, duration = 2 * walkingTime + effect.usingTime }
        end
    end

    return best
end

-- Returns Whether The Hero Is Still On Its Way To A Tree, Which Ends With Any Other Order
local function IsOnTrip()
    local behaviour = trip ~= nil and hero:GetBehavior() or nil

    if behaviour == nil or behaviour:GetType() ~= 'Ability' then
        trip = nil
    end

    return trip ~= nil
end

-- Goes On To A Tree, Or Gives That Up Once It Costs More Than It Brings, And Returns Whether The Hero Is Still Busy With It
local function GoOnTrip(now)
    if now < trip.nextTime then
        return true
    end

    trip.nextTime = now + weighingInterval

    if now > trip.latestTime then
        lostTrees[trip.tree], losingTime = true, now
    else
        local worth, cost = GetWorthOfEffect(trip.effect, remaining + GetPendingHealth())
        local costOfTree, walkingTime = GetCostOfTree(trip.place, trip.effect, now)

        if GetGainOfItem(worth, cost + costOfTree, 2 * walkingTime) > 0 then
            return true
        end
    end

    choice, trip = nil, nil
    object.orders.Give('Order', hero, 'Hold')

    return false
end

-- Uses The Item That Was Chosen, And Returns Whether The Hero Is Busy With One
function health.UseItem()
    local now = HoN.GetGameTime()

    if IsOnTrip() then
        return GoOnTrip(now)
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

        trip = {
            tree = choice.tree,
            place = place,
            effect = choice.effect,
            worth = choice.worth,
            cost = choice.cost,
            nextTime = now + weighingInterval,
            latestTime = now + longestTrip * walkingTime + choice.effect.usingTime + weighingInterval,
            endTime = now + choice.duration
        }
    end

    choice = nil

    return trip ~= nil
end

local function IsHealthy()
    return current >= maximum * health.healthyShare
end

-- Returns The Plan To Use An Item, Or To Go On To A Tree, Which Fills The Time That The Hero Has Left
local function MakeItemPlan(chosen, now)
    return {
        name = 'item',
        worth = chosen.worth,
        cost = chosen.cost,
        duration = chosen == trip and math.max(0, trip.endTime - now) or chosen.duration,
        risk = 0,
        canWait = true,
        Act = health.UseItem,
        IsOver = IsHealthy
    }
end

-----------------------------------------------------------------------------
-- When The Hero Goes Home
-----------------------------------------------------------------------------

-- The Plan To Go Home, As Long As There Is A Reason For It, The One That Is Worse For The Health Of The Hero, If There Were Two, And What They Were Made From: How Much Health The Hero Expects To Have Once Everything Has Landed And Its Items Have Worked, And How Much Of That They Still Give
local homePlan, beatenPlan
local expected, pending

-- Whether The Hero Has Thought About Its Health In This Frame, And Whether It Was Going Home When The Journal Was Told Last
local hasThought, wasGoingHome = false, false

-- Returns Whether The Hero Is On Its Way Home Or Heals There
function health.IsGoingHome()
    local plan = object.brain.plan

    return plan ~= nil and (plan.name == 'home' or plan.name == 'flee')
end

local function GoHome()
    object.orders.Walk(hero, health.GetWayHome())

    return true
end

-- Returns How Much More It Brings To Go Home Than To Stay, As The Bot Judges That, Which Compares The Two Like "deciding.lua"
local function GetGainOfTrip(worth, seconds)
    return worth * levels.GetJudgement('plan', 'home') - object.worth.GetSecondWorth() * levels.GetJudgement('plan', 'farming') * seconds
end

-- Returns What It Is Worth To A Hero That Expects To Have This Much Health To Have It All, And How Long The Trip Takes To The Well And Back, With The Time There, In Seconds
-- What The Hero Can Take On The Lane In That Time Is Asked For First With The Shortest Way That There Could Be, Since Asking For The Real One Is Dear
local function WeighTrip(left)
    local share, speed = math.min(1, left / maximum), shared.GetUsualSpeed()
    local worth, healingSeconds = object.worth.GetHealthWorth(1, share), (1 - share) / health.GetWell().rate
    local seconds = 2 * shared.GetStraightDistance() / speed + healingSeconds

    if health.IsGoingHome() or GetGainOfTrip(worth, seconds) > 0 then
        seconds = 2 * shared.GetWalkingDistance() / speed + healingSeconds
    end

    return worth, seconds
end

-- Returns Whether It Is Better To Go Home Than To Use The Item That Was Chosen, After Which The Hero Could Still Go
local function IsHomeBetter()
    return GetGainOfTrip(WeighTrip(expected)) > choice.gain + math.max(0, GetGainOfTrip(WeighTrip(expected + choice.healed)))
end

-- Returns The Plan To Go Home And To Come Back Healthy, Which Can Bring More Than Health
local function MakeHomePlan(name, addedWorth)
    local worth, seconds = WeighTrip(expected or remaining)

    return {
        name = name,
        worth = worth + addedWorth,
        duration = seconds * 1000,
        risk = 0,
        Act = GoHome,
        IsOver = IsHealthy
    }
end

-- Returns What The Hero Can Do For Its Health, Which Is To Use An Item Or To Go Home, Whichever Is Better, If It Needs Either; This Is To Be Called Once In A Frame After The Place Was Chosen, With Whether The Hero Dies Wherever It Stands On The Lane, And With Until When It Is Free
function health.GetPlan(isDeadly, freeTime)
    local now = HoN.GetGameTime()

    hasThought = true

    if not health.IsGoingHome() then
        shared.EndTrip()
    end

    if hero ~= nil and isDeadly and health.GetWell() then
        local plan = object.brain.plan

        -- To Leave Saves The Life Of The Hero, But One That Was On Its Way Already Goes On Once Its Place Is Not Deadly Any More
        choice, beatenPlan, expected = nil, nil, nil
        homePlan = MakeHomePlan(plan ~= nil and plan.name == 'home' and 'home' or 'flee', object.worth.GetDeathCost())
    elseif hero == nil or IsHealthy() then
        choice, homePlan, beatenPlan, expected = nil, nil, nil, nil
    elseif now >= nextWeighingTime then
        local well = health.GetWell()

        nextWeighingTime = now + weighingInterval
        pending = GetPendingHealth()
        expected = remaining + pending

        -- At Home, The Well Heals The Hero For Nothing
        choice = not (well and Vector3.Distance2D(hero:GetPosition(), well.position) < well.radius) and ChooseItem(now, expected, freeTime) or nil

        homePlan, beatenPlan = well and MakeHomePlan('home', 0) or nil, nil

        if homePlan ~= nil and choice ~= nil then
            if IsHomeBetter() then
                beatenPlan, choice = MakeItemPlan(choice, now), nil
            else
                beatenPlan, homePlan = homePlan, nil
            end

            beatenPlan.isBeaten = true
        end
    else
        hasThought = false
    end

    local chosen = hero ~= nil and (IsOnTrip() and trip or choice) or nil

    -- Once The Item Has Been Used, Nothing Beats The Way Home Any More
    if homePlan == nil and chosen == nil then
        beatenPlan = nil
    end

    return homePlan or chosen ~= nil and MakeItemPlan(chosen, now) or nil
end

-- Returns What The Hero Could Do For Its Health Instead, And Does Not Because The Other Is Better, If It Has Weighed Two Things
function health.GetBeatenPlan()
    return beatenPlan
end

-- Tells The Journal What The Hero Does For Its Health, Which Is To Be Called Once In A Frame After The Plan Was Chosen
function health.TellChoice()
    local isGoingHome = health.IsGoingHome()

    if hero ~= nil and (hasThought or isGoingHome ~= wasGoingHome) then
        wasGoingHome = isGoingHome
        object.journal.NoteHealth(object.brain.plan, choice, expected, pending)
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
    shared.NoteSpeed()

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
