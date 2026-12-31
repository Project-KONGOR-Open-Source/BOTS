-- Which Hits Take A Creep: How Likely One Of The Hero Is To Do So In Each Step Of The Forecast, And After How Many Others

local object = getfenv(0).object
local shared = object.farming.shared

local forecast, stepLength, stepCount = object.forecast, object.attack.stepLength, shared.stepCount

-- How Likely The Hero Is To Take A Creep When It Strikes Together With Those Who Would Kill It
local drawShare = 0.35

-- How Many Hits Can Prepare One Creep At Most
local preparingLimit = 3

shared.preparingLimit = preparingLimit

local ceil, max, min = math.ceil, math.max, math.min

-- Returns In How Many Steps The Projectile Of A Hero Reaches A Target, If It Has One
function shared.CountFlight(shooter, distance)
    if shooter.projectileDistance == nil then
        return 0
    end

    return max(1, ceil(math.abs(distance - shooter.forwardOffset) / shooter.projectileDistance))
end

-- Has The Hero Go By Another Future Of A Creep
function shared.SetFuture(creep, future)
    creep.future, creep.lowestHealths, creep.highestHealths, creep.openings = future, {}, {}, {}
end

-- Returns The Lowest And The Highest Health Of A Creep Before The Hits Of A Step
local function GetHealth(creep, step)
    local lowest = creep.lowestHealths[step]

    if lowest == nil then
        lowest, creep.highestHealths[step] = forecast.GetHealth(creep.unit, shared.now + step * stepLength, creep.future)
        creep.lowestHealths[step] = lowest
    end

    return lowest, creep.highestHealths[step]
end

-- Returns The First Step In Which The Lowest Health Of A Creep, Or Its Highest, Is No More Than This, Or "math.huge" If That Is After The Forecast
local function FindFall(creep, isHighest, health)
    local time = forecast.GetFallTime(creep.unit, health, isHighest, creep.future)

    return time ~= nil and (time - shared.now) / stepLength or math.huge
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

-- Returns Whether The Enemy Heroes, With One Hit Of Each, Could Take A Creep That The Hero Has Hit This Often From The First Step On, And Before The Last One
local function IsLostToRivals(creep, hitCount, firstStep, lastStep)
    local rivalDamage = 0

    for _, threat in ipairs(creep.threats) do
        if threat.step < lastStep then
            rivalDamage = rivalDamage + threat.damage
        end
    end

    return rivalDamage > 0 and max(firstStep, FindFall(creep, false, rivalDamage + creep.highest * hitCount)) < lastStep
end

-- Returns Whether A Hit That Lands In A Step And Only Prepares A Creep Lets The Hero Take It With One Of The Swings That Are Left After It, Either The Next One Or One After More Such Hits
function shared.IsPreparing(creep, preparingCount, landingStep, swingsLeft)
    for hitCount = preparingCount + 1, min(preparingLimit, preparingCount + swingsLeft) do
        local nextStep = landingStep + shared.fighter.cooldownSteps

        if IsLostToRivals(creep, hitCount, landingStep, nextStep) then
            return false
        elseif FindTakingStep(creep, hitCount, nextStep) ~= nil then
            return true
        end

        landingStep = nextStep
    end

    return false
end

-- Returns In Which Step A Hit Of An Enemy Hero Could Take A Creep At The Earliest, Or Nothing If None Could Within The Forecast
function shared.FindRivalStep(creep)
    local first = stepCount

    for _, threat in ipairs(creep.threats) do
        local step = max(threat.step, FindFall(creep, false, threat.damage))

        -- Nobody Takes A Creep That Is Dead In Any Case By Then
        if step < first and select(2, GetHealth(creep, step)) > 0 then
            first = step
        end
    end

    return first < stepCount and first or nil
end

-- Returns In Which Step A Hit That Does This Much Damage Can Take A Creep First, If None Can Land Before The Given Step, Or "math.huge" If The Creep Is Dead By Then
function shared.FindFirstStep(creep, landingStep, damage)
    local step = max(landingStep, FindFall(creep, true, damage))

    if step >= stepCount or select(2, GetHealth(creep, step)) <= 0 then
        return math.huge
    end

    return step
end

-- Returns Whether A Creep Is Weak Enough Within The Forecast To Be Taken After As Many Hits In Advance As There Can Be, Which Most Are Not
function shared.IsWeak(creep)
    return FindFall(creep, false, creep.highest * (preparingLimit + 1)) < stepCount
end

shared.FindFall, shared.FindTakingStep, shared.GetHealth, shared.GetOpenings = FindFall, FindTakingStep, GetHealth, GetOpenings
