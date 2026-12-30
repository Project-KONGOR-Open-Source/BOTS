-- What Health, Mana, Time, And A Life Are Worth, All In The One Currency In Which The Brain Compares Its Plans: The Gold Of The Creeps, With Their Experience Counted Like Gold

local object = getfenv(0).object

object.worth = {}

local worth = object.worth

local huge, log, max = math.huge, math.log, math.max

-- What It Is Worth To Keep All Of The Health Instead Of A Little More Than A Third Of It, Or Any Share Instead Of A Little More Than A Third Of That Share; Every Point Counts For More, The Fewer Of Them Are Left
local healthWorth = 400

-- The Same For Mana, Which Is Worth Less, Since No Hero Dies Without It; A Hero With Less Than The Least Share Can Hardly Use Anything, So Losing The Rest Costs No More
local manaWorth, leastManaShare = 200, 0.05

-- What A Hero Usually Gets In A Second On A Lane
local usualRate = 8

-- Returns What It Is Worth To Have This Share Of All The Health More Than Now, Or More Than "from", If That Is Given, Which Is Less Than Nothing If It Is A Smaller Share; Nothing Makes Up For The Last Point
function worth.GetHealthWorth(share, from)
    return share <= 0 and -huge or healthWorth * log(share / (from or object.health.GetShare()))
end

-- Returns What It Is Worth To Have This Share Of All The Mana More Than Now, Or More Than "from", If That Is Given, Which Is Less Than Nothing If It Is A Smaller Share
function worth.GetManaWorth(share, from)
    if from == nil then
        local hero = object.brain.heroUnit

        from = hero:GetMana() / max(1, hero:GetMaxMana())
    end

    return manaWorth * log(max(leastManaShare, share) / max(leastManaShare, from))
end

-- Returns What The Hero Gets In A Second If It Goes On Taking Creeps, Which Is What Every Second Costs That It Spends On Something Else
function worth.GetSecondWorth()
    return usualRate
end

-- Returns What It Costs The Hero To Die Now: Its Gold, And The Time Until It Is Back
function worth.GetDeathCost()
    local cost = object.brain.heroUnit:GetDeathCost()

    return cost.gold + cost.respawnTime / 1000 * worth.GetSecondWorth()
end
