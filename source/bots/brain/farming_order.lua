-- In Which Order Of Swings The Hero Takes The Most

local object = getfenv(0).object
local shared = object.farming.shared

local CountFlight, FindTakingStep, IsPreparing = shared.CountFlight, shared.FindTakingStep, shared.IsPreparing
local stepCount, preparingLimit = shared.stepCount, shared.preparingLimit

-- How Much Less A Creep Counts At The End Of The Forecast Than Now, Since The Forecast Grows Less Certain And Somebody Else Can Come First
local doubt = 0.05

-- Which Share Of A Creep's Worth A Hit Costs That Only Prepares It; This Is More Than What Is Gained By Taking The Creep Earlier, So A Hit That Wins Nothing Else Is Never Begun
local preparingCost = 0.1

-- Which Share Of A Creep's Worth Another Plan Has To Be Better To Break Off A Swing At It; The Forecast Changes A Little Whenever An Enemy Hero Begins A Swing Or Breaks One Off, Which Must Not Turn The Plan Over
local stayingShare = 0.2

-- How Many Swings Are Planned, And How Many Orders Of Swings Each Of The Two Searches Of A Frame Tries At Most
local swingLimit, searchLimit = 4, 150

local ceil, max, sqrt = math.ceil, math.max, math.sqrt

-- Who Swings, At Which Unit It Swings Already, If At Any, The Creeps That It Could Take, From The One That Others Kill First To The One That They Kill Last, And The One That Is Planned For Alone, If Any
local fighter, swungAtUnit
local creeps, onlyCreep = {}, nil

-- The Swings That Are Being Tried, And The Best Ones So Far
local triedCreeps, triedSteps, triedTakes = {}, {}, {}
local bestCreeps, bestSteps, bestTakes = {}, {}, {}
local bestWorth, bestCount, searchCount

local Search

-- Adds A Swing To The Ones That Are Being Tried, Keeps Them If They Are The Best So Far, And Tries What Can Follow Once The Hero Can Walk And Swing Again
local function AddSwing(depth, creep, takes, landingStep, startStep, x, y, worth, worthLeft)
    searchCount = searchCount + 1
    triedCreeps[depth], triedSteps[depth], triedTakes[depth] = creep, landingStep, takes

    -- Of Two Plans That Are Worth The Same, The Longer One Has A Hit That Wins Nothing
    if worth > bestWorth or worth == bestWorth and depth < bestCount then
        bestWorth, bestCount = worth, depth

        for index = 1, depth do
            bestCreeps[index], bestSteps[index], bestTakes[index] = triedCreeps[index], triedSteps[index], triedTakes[index]
        end
    end

    Search(depth + 1, x, y, startStep + fighter.actionSteps + 1, startStep + fighter.cooldownSteps, worth, worthLeft)
end

-- Tries To Take Or To Prepare A Creep With The Next Swing
local function TryCreep(depth, creep, x, y, walkingStep, swingStep, worth, worthLeft)
    local offsetX, offsetY = creep.x - x, creep.y - y
    local distance = sqrt(offsetX * offsetX + offsetY * offsetY)
    local missing = max(0, distance - creep.reach)
    local swingSteps = fighter.actionSteps + CountFlight(fighter, distance - missing)
    local isSwungAt = depth == 1 and creep.unit == swungAtUnit
    local landingStep = depth == 1 and creep.landingStep or max(swingStep, walkingStep + ceil(missing / fighter.stride)) + swingSteps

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

    -- What Speaks For The Swing That The Hero Has Begun
    local stayingWorth = isSwungAt and stayingShare * creep.judgedWorth or 0

    if takingStep ~= nil then
        -- The Hits In Advance Must Not Miss Either
        local hitsShare = creep.hitShare ^ (preparingCount + 1)
        local takingWorth = creep.judgedWorth * share * hitsShare * (1 - doubt * takingStep / stepCount) + (takingStep == landingStep and stayingWorth or 0)

        creep.isTaken = true
        AddSwing(depth, creep, true, takingStep, takingStep - swingSteps, x, y, worth + takingWorth - creep.loss, worthLeft - creep.judgedWorth)
        creep.isTaken = false
    end

    -- A Hit In Advance Is Of Use When It Does Not Take The Creep Yet, But Lets The Hero Take It Later; A Creep That Can Wait Is Left Alone, Unless The Swing At It Has Begun Already
    if depth == swingLimit or preparingCount == preparingLimit or creep.canWait and not isSwungAt or (takingStep == landingStep and share == 1) then
        return
    end

    if IsPreparing(creep, preparingCount, landingStep, swingLimit - depth) then
        -- The Margin For A Swing That Has Begun Makes Up For The Cost, But The Hit Is No Gain By Itself
        local cost = max(0, preparingCost * creep.judgedWorth - stayingWorth)

        creep.preparingCount = preparingCount + 1
        AddSwing(depth, creep, false, landingStep, landingStep - swingSteps, x, y, worth - cost - creep.loss, worthLeft)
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

        if not creep.isTaken and (onlyCreep == nil or creep == onlyCreep) then
            TryCreep(depth, creep, x, y, walkingStep, swingStep, worth, worthLeft)
        end
    end
end

-- Tries Every Order Of Swings At One Creep Alone, And Returns What The Creep Can Count For At Most
local function SearchAlone(creep)
    -- With The Margin For A Swing That Has Begun, A Creep Can Count For More Than Its Worth
    local highestWorth = (creep.unit == swungAtUnit and 1 + stayingShare or 1) * creep.judgedWorth

    onlyCreep = creep
    Search(1, fighter.x, fighter.y, 0, fighter.readyStep, 0, highestWorth)
    onlyCreep = nil

    return highestWorth
end

local function Begin(candidates, swinger, begunUnit)
    creeps, fighter, swungAtUnit = candidates, swinger, begunUnit
    bestWorth, bestCount, searchCount = 0, 0, 0
end

-- Returns The Best Order Of Swings, Each With The "creep", The "step" In Which The Hit Lands, And Whether It "takes" The Creep, And What They Are Worth Together
function shared.FindOrder(candidates, swinger, begunUnit)
    local order, worthLeft = {}, 0

    Begin(candidates, swinger, begunUnit)

    -- Plans For Each Creep Alone Before It Plans For All Of Them, With The Hits In Advance That The Creep Needs, So That The Best One Is Not Left Out If The Search Has To Stop Early
    for _, creep in ipairs(creeps) do
        worthLeft = worthLeft + SearchAlone(creep)
    end

    searchCount = 0
    Search(1, fighter.x, fighter.y, 0, fighter.readyStep, 0, worthLeft)

    for index = 1, bestCount do
        order[index] = { creep = bestCreeps[index], step = bestSteps[index], takes = bestTakes[index] }
    end

    return order, bestWorth
end

-- Returns Whether The Hero Would Swing At A Creep If There Were No Other
function shared.IsWorthSwinging(creep, swinger, begunUnit)
    Begin({ creep }, swinger, begunUnit)
    SearchAlone(creep)

    return bestCount > 0
end
