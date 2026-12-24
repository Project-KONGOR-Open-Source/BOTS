-- How The Hero Takes The Creeps On A Lane, By Last Hits And By Denies: When It Can Take Each Of Them, In Which Order It Takes The Most, And The Orders For It

local object = getfenv(0).object

object.farming = {}

local farming = object.farming
local attack, forecast, levels, map = object.attack, object.forecast, object.levels, object.map

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, alive = 0x01, 0x20

-- The Match Goes On In Steps, And All Times Here Are Counted In Them, From The Present One, Which Is The Step 0
local stepLength = attack.stepLength

-- How Far Ahead The Hero Plans, Which Is As Far As The Forecast Reaches
local horizon = 6000
local stepCount = horizon / stepLength

-- An Own Creep Can Be Denied Once Its Health Is Below This Share, Which No Call Tells
local deniableShare = 0.5

-- An Attack Reaches From The Corner Of The Square Around One Unit To That Of The Other
local cornerDistance = math.sqrt(2)

-- How Likely The Hero Is To Take A Creep When It Strikes Together With Those Who Would Kill It
local drawShare = 0.35

-- How Much Less A Creep Counts At The End Of The Forecast Than Now, Since The Forecast Grows Less Certain And Somebody Else Can Come First
local doubt = 0.05

-- Which Share Of A Creep's Worth A Hit Costs That Only Prepares It; This Is More Than What Is Gained By Taking The Creep Earlier, So A Hit That Wins Nothing Else Is Never Made
local preparingCost = 0.1

-- How Many Swings Are Planned, How Many Hits Can Prepare One Creep, And How Many Orders Of Swings Are Tried In A Frame At Most
local swingLimit, preparingLimit, searchLimit = 4, 3, 150

local ceil, floor, max, min, sqrt = math.ceil, math.floor, math.max, math.min, math.sqrt

-- What Is Known About Each Creep That The Hero Can Reach, By Its Unit
local known = {}

-----------------------------------------------------------------------------
-- When The Hero Can Take A Creep
-----------------------------------------------------------------------------

-- What Holds For The Hero In This Frame
local now, hero, heroX, heroY, stride, forwardOffset, projectileDistance
local actionSteps, cooldownSteps, readyStep, swungAtUnit

local function CountSteps(duration)
    return max(0, ceil(duration / stepLength))
end

-- Notes How The Hero Is At Present, And Returns Whether It Can Attack
local function LookAtHero()
    hero, now = object:GetHeroUnit(), HoN.GetGameTime()

    if hero == nil or not hero:IsAlive() or not hero:GetCanAttack() then
        return false
    end

    local position, timing, projectileSpeed = hero:GetPosition(), hero:GetAttackTiming(), attack.GetProjectileSpeed(hero)
    local _, offset = attack.GetProjectile(hero)

    heroX, heroY = position.x, position.y
    stride = hero:GetMoveSpeed() * stepLength / 1000
    forwardOffset, projectileDistance = offset, projectileSpeed ~= nil and projectileSpeed * stepLength / 1000 or nil
    actionSteps, cooldownSteps = CountSteps(hero:GetAdjustedAttackActionTime()), CountSteps(hero:GetAdjustedAttackCooldown())
    readyStep = timing.readyTime ~= nil and CountSteps(timing.readyTime - now) or 0
    swungAtUnit = timing.impactTime ~= nil and hero:GetAttackTarget() or nil

    return true
end

-- Returns Whether The Hero Would Stand Under An Enemy Tower Once It Has Walked This Far Towards A Creep, Which No Creep Is Worth Here
local function IsBehindTower(position, walkingShare)
    return map.IsUnderEnemyTower(Vector3.Create(heroX + (position.x - heroX) * walkingShare, heroY + (position.y - heroY) * walkingShare), hero)
end

-- Notes How A Creep Is At Present, And Returns Whether The Hero Could Take It
local function LookAtCreep(creep, isOwn)
    local unit = creep.unit
    local lastHealth = forecast.GetHealth(unit, now + horizon)
    local lowest, highest = attack.GetDamage(hero, unit)

    -- Most Creeps Have Too Much Health Until The End Of The Forecast, However Often The Hero Would Hit Them
    if lastHealth == nil or lowest == nil or lastHealth > highest * (preparingLimit + 1) or isOwn and not unit:HasDeniablePotential() then
        return false
    end

    local landingTime = attack.GetLandingTime(hero, unit)
    local position, reach = unit:GetPosition(), hero:GetAttackRange() + (hero:GetBoundsRadius() + unit:GetBoundsRadius()) * cornerDistance
    local distance = sqrt((position.x - heroX) ^ 2 + (position.y - heroY) ^ 2)

    if landingTime == nil or distance > reach and IsBehindTower(position, 1 - reach / distance) then
        return false
    end

    -- Taking The Damage For Smaller Is The Same As Taking The Health For Higher
    local misjudgement = 1 + levels.GetDamageError(unit)

    creep.x, creep.y, creep.reach, creep.isInReach = position.x, position.y, reach, distance <= reach
    creep.lowest, creep.highest = lowest / misjudgement, highest / misjudgement
    creep.landingStep = floor((landingTime - now) / stepLength + 0.5)
    creep.lowestHealths, creep.highestHealths, creep.openings = {}, {}, {}
    creep.preparingCount, creep.isTaken = 0, false

    -- Others Are Still Wearing The Creep Down When The Forecast Ends, So A Single Hit Will Take It Then, And A Hit In Advance Would Only Push The Lane
    creep.canWait = lastHealth > 0 and lastHealth < forecast.GetHealth(unit, now)

    if creep.worth == nil then
        local gold, experience = attack.GetBounty(unit)

        -- A Deny Only Keeps The Experience From The Enemy
        creep.worth = (isOwn and 0 or gold) + experience
    end

    creep.judgedWorth = creep.worth * levels.GetJudgement(unit)
    creep.deniableHealth = isOwn and unit:GetMaxHealth() * deniableShare or nil

    return true
end

-- Returns The Lowest And The Highest Health Of A Creep Before The Hits Of A Step
local function GetHealth(creep, step)
    local lowest = creep.lowestHealths[step]

    if lowest == nil then
        lowest, creep.highestHealths[step] = forecast.GetHealth(creep.unit, now + step * stepLength)
        creep.lowestHealths[step] = lowest
    end

    return lowest, creep.highestHealths[step]
end

-- Returns The First Step In Which The Lowest Health Of A Creep, Or Its Highest, Is No More Than This, Or "math.huge" If That Is After The Forecast
local function FindFall(creep, isHighest, health)
    local healths = isHighest and creep.highestHealths or creep.lowestHealths
    local first, last = 0, stepCount

    GetHealth(creep, last)

    if healths[last] > health then
        return math.huge
    end

    -- Health Only Falls, Apart From What A Creep Heals
    while first < last do
        local middle = floor((first + last) / 2)

        GetHealth(creep, middle)

        if healths[middle] <= health then
            last = middle
        else
            first = middle + 1
        end
    end

    return last
end

-- Returns How Likely It Is That This Many Hits Of The Hero Do At Least This Much Damage Together
local function GetHitShare(creep, hitCount, health)
    local lowest, highest = creep.lowest * hitCount, creep.highest * hitCount

    if health <= lowest then
        return 1
    elseif health > highest then
        return 0
    end

    return (highest - health) / (highest - lowest)
end

-- Returns How Likely It Is That A Hit In A Step Takes A Creep Which The Hero Has Hit This Often Before, If Others Leave It This Health Before The Step And After It
local function GetShareForHealth(creep, preparingCount, health, nextHealth)
    local share = GetHitShare(creep, preparingCount + 1, health) - GetHitShare(creep, preparingCount, health)

    return GetHitShare(creep, preparingCount, nextHealth) == 1 and share * drawShare or share
end

-- Returns How Likely It Is That A Hit In A Step Takes A Creep Which The Hero Has Hit This Often Before
local function GetTakingShare(creep, preparingCount, step)
    local lowest, highest = GetHealth(creep, step)
    local nextLowest, nextHighest = GetHealth(creep, step + 1)

    return (GetShareForHealth(creep, preparingCount, lowest, nextLowest) + GetShareForHealth(creep, preparingCount, highest, nextHighest)) / 2
end

-- Returns The Steps From Which On The Hero Could Take A Creep That It Has Hit This Often Before, From The One With The Most Luck To The One That Needs None
local function GetOpenings(creep, preparingCount)
    local openings = creep.openings[preparingCount]

    if openings == nil then
        local lowest, highest = creep.lowest * (preparingCount + 1), creep.highest * (preparingCount + 1)

        openings = { FindFall(creep, false, highest), FindFall(creep, true, highest), FindFall(creep, false, lowest), FindFall(creep, true, lowest) }
        creep.openings[preparingCount] = openings
    end

    return openings
end

-- Returns In Which Step, From The Given One On, A Hit Is The Most Likely To Take A Creep, And How Likely That Is, Or Nothing If None Can
local function FindTakingStep(creep, preparingCount, step)
    local bestStep, bestShare = nil, 0

    for _, opening in ipairs(GetOpenings(creep, preparingCount)) do
        local takingStep = max(step, opening)

        if takingStep < stepCount then
            local share = GetTakingShare(creep, preparingCount, takingStep)

            if share > bestShare then
                bestStep, bestShare = takingStep, share
            end
        end
    end

    -- A Hero That Has To Wait Anyway Strikes A Step Later, If Nothing Speaks Against It, Since The Hits Of Others Can Come A Step Late
    if bestStep ~= nil and bestStep > step and bestStep + 1 < stepCount and GetTakingShare(creep, preparingCount, bestStep + 1) >= bestShare then
        bestStep = bestStep + 1
    end

    return bestStep, bestShare
end

-----------------------------------------------------------------------------
-- In Which Order The Hero Takes The Most
-----------------------------------------------------------------------------

-- The Creeps That The Hero Could Take, From The One That Others Kill First To The One That They Kill Last
local creeps = {}

-- The Swings That Are Being Tried, And The Best Ones So Far
local triedCreeps, triedSteps, triedTakes = {}, {}, {}
local bestCreeps, bestSteps, bestTakes = {}, {}, {}
local bestWorth, bestCount, searchCount

-- Returns In How Many Steps The Hero's Projectile Reaches A Target
local function CountFlight(distance)
    if projectileDistance == nil then
        return 0
    end

    return max(1, ceil(math.abs(distance - forwardOffset) / projectileDistance))
end

local Search

-- Adds A Swing To The Ones That Are Being Tried, Keeps Them If They Are The Best So Far, And Tries What Can Follow Once The Hero Can Walk And Swing Again
local function AddSwing(depth, creep, takes, landingStep, startStep, x, y, worth, worthLeft)
    searchCount = searchCount + 1
    triedCreeps[depth], triedSteps[depth], triedTakes[depth] = creep, landingStep, takes

    if worth > bestWorth then
        bestWorth, bestCount = worth, depth

        for index = 1, depth do
            bestCreeps[index], bestSteps[index], bestTakes[index] = triedCreeps[index], triedSteps[index], triedTakes[index]
        end
    end

    Search(depth + 1, x, y, startStep + actionSteps + 1, startStep + cooldownSteps, worth, worthLeft)
end

-- Tries To Take Or To Prepare A Creep With The Next Swing
local function TryCreep(depth, creep, x, y, walkingStep, swingStep, worth, worthLeft)
    local offsetX, offsetY = creep.x - x, creep.y - y
    local distance = sqrt(offsetX * offsetX + offsetY * offsetY)
    local missing = max(0, distance - creep.reach)
    local swingSteps = actionSteps + CountFlight(distance - missing)
    local isSwungAt = depth == 1 and creep.unit == swungAtUnit
    local landingStep = depth == 1 and creep.landingStep or max(swingStep, walkingStep + ceil(missing / stride)) + swingSteps

    if creep.deniableHealth ~= nil and not isSwungAt then
        landingStep = max(landingStep, creep.deniableStep + swingSteps)
    end

    if missing > 0 then
        x, y = x + offsetX * missing / distance, y + offsetY * missing / distance
    end

    local preparingCount = creep.preparingCount
    local takingStep, share = FindTakingStep(creep, preparingCount, landingStep)

    -- The Hero Can Only Strike Later If It Breaks Off The Swing And Begins Again
    if isSwungAt and takingStep ~= nil and takingStep > landingStep and takingStep < swingSteps then
        takingStep, share = FindTakingStep(creep, preparingCount, swingSteps)
    end

    if takingStep ~= nil then
        creep.isTaken = true
        AddSwing(depth, creep, true, takingStep, takingStep - swingSteps, x, y, worth + creep.judgedWorth * share * (1 - doubt * takingStep / stepCount), worthLeft - creep.judgedWorth)
        creep.isTaken = false
    end

    -- A Hit In Advance Is Of Use When It Does Not Take The Creep Yet, But Lets The Hero Take It Later
    if depth == swingLimit or preparingCount == preparingLimit or creep.canWait or (takingStep == landingStep and share == 1) then
        return
    end

    if FindTakingStep(creep, preparingCount + 1, landingStep + cooldownSteps) ~= nil then
        creep.preparingCount = preparingCount + 1
        AddSwing(depth, creep, false, landingStep, landingStep - swingSteps, x, y, worth - preparingCost * creep.judgedWorth, worthLeft)
        creep.preparingCount = preparingCount
    end
end

-- Tries Every Order Of Swings That Can Follow The Ones Before It, From Where The Hero Is Then, Once It Can Walk And Once It Can Swing Again
function Search(depth, x, y, walkingStep, swingStep, worth, worthLeft)
    if depth > swingLimit or worth + worthLeft <= bestWorth then
        return
    end

    for _, creep in ipairs(creeps) do
        if searchCount >= searchLimit then
            return
        end

        if not creep.isTaken then
            TryCreep(depth, creep, x, y, walkingStep, swingStep, worth, worthLeft)
        end
    end
end

-- Finds The Creeps That Are Worth A Thought
local function FindCreeps()
    local ownTeam, neutralTeam = object:GetTeam(), HoN.GetNeutralTeam()
    local seen = {}

    creeps = {}

    for _, unit in pairs(HoN.GetUnitsInRadius(hero:GetPosition(), stride * stepCount + hero:GetAttackRange(), units + alive)) do
        local team = unit:GetTeam()

        if team ~= neutralTeam and unit:GetOwnerPlayerID() == nil and unit:GetCanAttack() then
            local creep = known[unit] or { unit = unit }

            seen[unit] = creep

            if LookAtCreep(creep, team == ownTeam) and GetOpenings(creep, preparingLimit)[1] < stepCount then
                creep.deathStep = FindFall(creep, false, 0)
                creep.deniableStep = creep.deniableHealth ~= nil and FindFall(creep, true, creep.deniableHealth - 1) or 0
                table.insert(creeps, creep)
            end
        end
    end

    known = seen

    table.sort(creeps, function(first, second) return first.deathStep < second.deathStep end)
end

-- Returns The Next Swings In Their Order, Each With Its "target", The "time" At Which It Starts, The "landingTime" Of Its Hit, Whether It "takes" The Creep Or Only Prepares It, And From How Far Away, As "reach"
function farming.Plan()
    local plan = {}

    if not LookAtHero() then
        return plan
    end

    FindCreeps()

    local worthLeft = 0

    for _, creep in ipairs(creeps) do
        worthLeft = worthLeft + creep.judgedWorth
    end

    bestWorth, bestCount, searchCount = 0, 0, 0
    Search(1, heroX, heroY, 0, readyStep, 0, worthLeft)

    for index = 1, bestCount do
        local creep, step = bestCreeps[index], bestSteps[index]
        local distance = sqrt((creep.x - heroX) ^ 2 + (creep.y - heroY) ^ 2)

        plan[index] = {
            target = creep.unit,
            time = now + (step - actionSteps - CountFlight(min(distance, creep.reach))) * stepLength,
            landingTime = now + step * stepLength,
            takes = bestTakes[index],
            reach = creep.reach
        }
    end

    return plan
end

-----------------------------------------------------------------------------
-- The Orders For It
-----------------------------------------------------------------------------

-- Whom The Hero Swung At In The Frame Before, Whom It Is To Attack Now, And Since When
local formerSwungAtUnit, dueUnit, dueTime

-- Has The Hero Make A New Error With Its Next Swing At A Creep, Once A Swing At It Has Struck
local function EndSwing()
    if formerSwungAtUnit ~= nil and swungAtUnit == nil and readyStep > 0 then
        levels.Forget(formerSwungAtUnit)
    end

    formerSwungAtUnit = swungAtUnit
end

-- Returns Whether A Swing Has To Begin Now, Or Has Begun
local function IsDue(swing)
    local creep = swing ~= nil and known[swing.target] or nil
    local isWanted = creep ~= nil and swing.landingTime <= now + creep.landingStep * stepLength

    if isWanted and swungAtUnit == swing.target then
        return true
    end

    -- A Hero That Cannot Swing Again Yet Has Nothing To Begin, Unless It Has To Walk
    if not isWanted or readyStep > 0 and creep.isInReach then
        dueUnit = nil

        return false
    end

    if swing.target ~= dueUnit then
        dueUnit, dueTime = swing.target, now
    end

    return now >= dueTime + levels.GetDelay(swing.target)
end

-- Gives The Order For The First Swing Of The Plan, If One Is Needed, And Returns Whether The Hero Is Busy With It; An Order To Attack Also Has The Hero Walk Up To The Creep
function farming.Act(plan)
    local behaviour, swing = hero:GetBehavior(), plan[1]
    local orderType = behaviour ~= nil and behaviour:GetType() or nil

    EndSwing()

    if IsDue(swing) then
        if orderType ~= 'Attack' or behaviour:GetTarget() ~= swing.target then
            object:OrderEntity(hero, 'Attack', swing.target)
        end

        return true
    end

    -- A Swing That Is Of No Use Any More Is Broken Off, And A Hero Without Orders After An Attack Would Attack By Itself
    if orderType ~= nil and orderType ~= 'Hold' and orderType ~= 'Move' then
        object:Order(hero, 'Hold')

        return true
    end

    return false
end
