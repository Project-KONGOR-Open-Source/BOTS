-- How The Hero Takes The Creeps On A Lane, By Last Hits And By Denies: When It Can Take Each Of Them, In Which Order It Takes The Most, And The Orders For It

local object = getfenv(0).object

object.farming = {}

local farming = object.farming
local attack, forecast, levels, positioning = object.attack, object.forecast, object.levels, object.positioning

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, heroes, alive = 0x01, 0x04, 0x20

-- The Match Goes On In Steps, And All Times Here Are Counted In Them, From The Present One, Which Is The Step 0
local stepLength, CountSteps = attack.stepLength, attack.CountSteps

-- How Far Ahead The Hero Plans, Which Is As Far As The Forecast Reaches
local horizon = object.sight.horizon
local stepCount = horizon / stepLength

-- An Own Creep Can Be Denied Once Its Health Is Below This Share, Which No Call Tells
local deniableShare = 0.5

-- How Likely The Hero Is To Take A Creep When It Strikes Together With Those Who Would Kill It
local drawShare = 0.35

-- How Much Less A Creep Counts At The End Of The Forecast Than Now, Since The Forecast Grows Less Certain And Somebody Else Can Come First
local doubt = 0.05

-- Which Share Of A Creep's Worth A Hit Costs That Only Prepares It; This Is More Than What Is Gained By Taking The Creep Earlier, So A Hit That Wins Nothing Else Is Never Begun
local preparingCost = 0.1

-- Which Share Of A Creep's Worth Another Plan Has To Be Better To Break Off A Swing At It; The Forecast Changes A Little Whenever An Enemy Hero Begins A Swing Or Breaks One Off, Which Must Not Turn The Plan Over
local stayingShare = 0.2

-- How Many Swings Are Planned, How Many Hits Can Prepare One Creep, And How Many Orders Of Swings Each Of The Two Searches Of A Frame Tries At Most
local swingLimit, preparingLimit, searchLimit = 4, 3, 150

-- In One Of How Many Steps The Hero Plans Anew As Long As Everything Comes As Forecast, Which Are Some Of Those In Which Its Team Looks Around Anyway, And How Many Steps Before It May Have To Begin A Swing It Does So In Any Case
local turnCount, urgentSteps = 4 * object.sight.lookingInterval, 2

local ceil, floor, max, min, sqrt = math.ceil, math.floor, math.max, math.min, math.sqrt

-- What Is Known About Each Creep That The Hero Can Reach, By Its Unit
local known = {}

-----------------------------------------------------------------------------
-- When The Hero Can Take A Creep
-----------------------------------------------------------------------------

-- What Holds In This Frame: The Hero, What It Tells About Its Swings, In How Many Steps It Can Swing, And The Unit That It Swings At
local now, hero, timing, readyStep, swungAtUnit

-- What Held When The Hero Has Planned Last, Counted From Then: How It Fought, And How The Enemy Heroes Did That The Bot Saw, Who Can Take The Creeps As Well
local fighter
local rivals = {}

-- What Comes If No Hero Strikes Again; Nobody Can Rely On An Enemy Hero To Finish Its Swing And To Attack On, Which It Does Only As Long As It Likes
local quietFuture

-- Returns In How Many Steps A Hero Can Swing; A Swing Costs Nothing Until It Strikes, So One That Is In A Swing Can Begin Another At Once
local function CountReadySteps(isSwinging, readyTime)
    return not isSwinging and readyTime ~= nil and CountSteps(readyTime - now) or 0
end

-- Returns From Where, How Soon, And How Far A Hero Can Strike That Is Ready Again At This Time, If It Is Not Already
local function GetFighter(unit, isSwinging, readyTime)
    local position, projectileSpeed = unit:GetPosition(), attack.GetProjectileSpeed(unit)
    local _, forwardOffset = attack.GetProjectile(unit)

    return {
        unit = unit,
        x = position.x,
        y = position.y,
        stride = unit:GetMoveSpeed() * stepLength / 1000,
        reach = unit:GetAttackRange() + unit:GetBoundsRadius() * attack.cornerDistance,
        forwardOffset = forwardOffset,
        projectileDistance = projectileSpeed ~= nil and projectileSpeed * stepLength / 1000 or nil,
        actionSteps = CountSteps(unit:GetAdjustedAttackActionTime()),
        cooldownSteps = CountSteps(unit:GetAdjustedAttackCooldown()),
        readyStep = CountReadySteps(isSwinging, readyTime)
    }
end

-- Notes How The Hero Is At Present, And Returns Whether It Can Attack
local function LookAtHero()
    hero, now = object:GetHeroUnit(), HoN.GetGameTime()

    if hero == nil or not hero:IsAlive() or not hero:GetCanAttack() then
        return false
    end

    timing = hero:GetAttackTiming()
    readyStep = CountReadySteps(timing.impactTime ~= nil, timing.readyTime)
    swungAtUnit = timing.impactTime ~= nil and hero:GetAttackTarget() or nil

    return true
end

-- Notes How The Enemy Heroes Are At Present
local function LookAtRivals(seenUnits)
    local scene = forecast.GetScene()

    rivals = {}

    for _, unit in pairs(seenUnits) do
        if unit:IsHero() and unit:GetTeam() ~= object:GetTeam() and unit:GetCanAttack() then
            local actor, timing = scene ~= nil and scene.byUnit[unit] or nil, unit:GetAttackTiming()

            -- The Game Does Not Tell When A Hero Is Ready That Has Struck Out Of The Fog, But The Bot Can Work It Out
            table.insert(rivals, GetFighter(unit, timing.impactTime ~= nil, timing.readyTime or actor ~= nil and actor.hiddenReadyTime or nil))
        end
    end
end

-- Returns In How Many Steps The Projectile Of A Hero Reaches A Target, If It Has One
local function CountFlight(shooter, distance)
    if shooter.projectileDistance == nil then
        return 0
    end

    return max(1, ceil(math.abs(distance - shooter.forwardOffset) / shooter.projectileDistance))
end

-- Returns Which Enemy Heroes Can Strike A Creep Within The Forecast, Each With The First "step" In Which Its Hit Can Land, And With The Highest "damage" Of It, As The Bot Misjudges It
-- A Hero That Stands Ready May Have Begun Its Swing Or Not, And May Break It Off Or Not, So It Counts As One That Can Strike At Once In Either Case
local function FindThreats(unit, position, misjudgement)
    local threats = {}

    for _, rival in ipairs(rivals) do
        local distance = sqrt((position.x - rival.x) ^ 2 + (position.y - rival.y) ^ 2)
        local missing = max(0, distance - rival.reach - unit:GetBoundsRadius() * attack.cornerDistance)
        local waitingSteps = max(rival.readyStep, missing > 0 and ceil(missing / rival.stride) or 0)
        local step = waitingSteps + (waitingSteps > 0 and rival.actionSteps or 0) + CountFlight(rival, distance - missing)

        if step < stepCount then
            local _, highest = attack.GetDamage(rival.unit, unit)

            -- A Hero Whose Damage Is Not Known Could Do Any
            table.insert(threats, { step = step, damage = (highest or math.huge) / misjudgement })
        end
    end

    return threats
end

-- Returns From Where The Hero Strikes At A Creep Once It Has Walked Up To It
local function GetStrikingPlace(position, distance, reach)
    local walkingShare = distance > reach and 1 - reach / distance or 0

    return Vector3.Create(fighter.x + (position.x - fighter.x) * walkingShare, fighter.y + (position.y - fighter.y) * walkingShare)
end

-- Has The Hero Go By Another Future Of A Creep
local function SetFuture(creep, future)
    creep.future, creep.lowestHealths, creep.highestHealths, creep.openings = future, {}, {}, {}
end

-- Returns The Lowest And The Highest Health Of A Creep Before The Hits Of A Step
local function GetHealth(creep, step)
    local lowest = creep.lowestHealths[step]

    if lowest == nil then
        lowest, creep.highestHealths[step] = forecast.GetHealth(creep.unit, now + step * stepLength, creep.future)
        creep.lowestHealths[step] = lowest
    end

    return lowest, creep.highestHealths[step]
end

-- Notes How Hard The Hero Hits A Creep, And Returns Whether It Could Take It If It Were Weak Enough
local function LookAtDamage(creep, isOwn)
    local unit = creep.unit
    local lowest, highest = attack.GetDamage(hero, unit)

    SetFuture(creep, quietFuture)

    if lowest == nil or GetHealth(creep, 0) == nil or isOwn and not unit:HasDeniablePotential() then
        return false
    end

    -- Taking The Damage For Smaller Is The Same As Taking The Health For Higher, So The Hits Of Enemy Heroes Are Misjudged Like The Own Ones
    creep.misjudgement = 1 + levels.GetDamageError(unit)
    creep.lowest, creep.highest = lowest / creep.misjudgement, highest / creep.misjudgement
    creep.deniableHealth = isOwn and unit:GetMaxHealth() * deniableShare or nil

    return true
end

-- Notes How A Creep Is At Present, And Returns Whether The Hero Can Strike At It
local function LookAtCreep(creep)
    local unit = creep.unit
    local landingTime = attack.GetLandingTime(hero, unit)
    local position, reach = unit:GetPosition(), fighter.reach + unit:GetBoundsRadius() * attack.cornerDistance
    local distance = sqrt((position.x - fighter.x) ^ 2 + (position.y - fighter.y) ^ 2)
    local strikingPlace = GetStrikingPlace(position, distance, reach)

    creep.landingStep = landingTime ~= nil and floor((landingTime - now) / stepLength + 0.5) or nil

    if landingTime == nil then
        return false
    end

    creep.x, creep.y, creep.reach, creep.isInReach = position.x, position.y, reach, distance <= reach
    -- A Shot Can Miss That Goes Uphill
    creep.hitShare = 1 - (hero:GetMissChance(unit, strikingPlace) or 0)
    creep.strikingX, creep.strikingY = strikingPlace.x, strikingPlace.y
    creep.flightSteps = CountFlight(fighter, min(distance, reach))
    -- When A Swing Would Land That Began Only Now, Even If The Hero Swings At The Creep Already, Since Its Own Swing Must Not Change What Is Forecast
    creep.newLandingStep = max(fighter.readyStep, distance > reach and ceil((distance - reach) / fighter.stride) or 0) + fighter.actionSteps + creep.flightSteps
    creep.preparingCount, creep.isTaken = 0, false
    creep.threats = FindThreats(unit, position, creep.misjudgement)

    return true
end

-- Returns What The Hero Takes A Creep To Be Worth
local function JudgeWorth(creep)
    if creep.worth == nil then
        local gold, experience = attack.GetBounty(creep.unit)

        -- A Deny Only Keeps The Experience From The Enemy
        creep.worth = (creep.deniableHealth ~= nil and 0 or gold) + experience
    end

    return creep.worth * levels.GetJudgement(creep.unit)
end

-- Returns The First Step In Which The Lowest Health Of A Creep, Or Its Highest, Is No More Than This, Or "math.huge" If That Is After The Forecast
local function FindFall(creep, isHighest, health)
    local healths = isHighest and creep.highestHealths or creep.lowestHealths
    local first, last = 0, stepCount

    GetHealth(creep, first)
    GetHealth(creep, last)

    -- A Creep That Nobody Attacks Can Have Healed Above This By The End
    if healths[first] <= health then
        return first
    elseif healths[last] > health then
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
local function IsPreparing(creep, preparingCount, landingStep, swingsLeft)
    for hitCount = preparingCount + 1, min(preparingLimit, preparingCount + swingsLeft) do
        local nextStep = landingStep + fighter.cooldownSteps

        if IsLostToRivals(creep, hitCount, landingStep, nextStep) then
            return false
        elseif FindTakingStep(creep, hitCount, nextStep) ~= nil then
            return true
        end

        landingStep = nextStep
    end

    return false
end

-- Returns What The Hero Loses Where It Strikes At A Creep, Until It Has Struck
local function GetLoss(creep)
    if creep.lookCount ~= positioning.GetLookCount() then
        local opening = GetOpenings(creep, 0)[1]
        local strikingTime = now + ((opening < stepCount and max(opening, creep.landingStep) or creep.landingStep) - creep.flightSteps) * stepLength

        creep.lookCount = positioning.GetLookCount()
        creep.loss = positioning.GetLoss(creep.strikingX, creep.strikingY, strikingTime - fighter.actionSteps * stepLength, strikingTime)
    end

    return creep.loss
end

-----------------------------------------------------------------------------
-- In Which Order The Hero Takes The Most
-----------------------------------------------------------------------------

-- The Creeps That The Hero Could Take, From The One That Others Kill First To The One That They Kill Last, Those That Are Not Worth What They Cost, And The One That Is Planned For Alone, If Any
local creeps, refused, onlyCreep = {}, {}, nil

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

-- Returns In Which Step A Hit That Does This Much Damage Can Take A Creep First, If None Can Land Before The Given Step, Or "math.huge" If The Creep Is Dead By Then
local function FindFirstStep(creep, landingStep, damage)
    local step = max(landingStep, FindFall(creep, true, damage))

    if step >= stepCount or select(2, GetHealth(creep, step)) <= 0 then
        return math.huge
    end

    return step
end

-- Returns The Creep That Any Hero Can Take First, And In Which Step, Or Nothing If None Can Take One
local function FindFirstTaking(candidates)
    local first, firstStep = nil, stepCount

    for _, creep in ipairs(candidates) do
        local step = FindFirstStep(creep, creep.newLandingStep, creep.highest)

        for _, threat in ipairs(creep.threats) do
            step = min(step, FindFirstStep(creep, threat.step, threat.damage))
        end

        if step < firstStep then
            first, firstStep = creep, step
        end
    end

    return first, firstStep
end

-- Returns What Comes Once Any Hero Has Taken The First Creep, After Which The Tower And The Creeps That Have Attacked It Turn To The Others, So That Those Die Earlier Than If No Hero Helped, And Which Creep That Is, Or Nothing If None Can Take One
local function LookBeyondFirstTaking(candidates)
    local first, firstStep = FindFirstTaking(candidates)

    if first == nil then
        return nil
    end

    local hit = { target = first.unit, time = now + firstStep * stepLength, lowest = math.huge, highest = math.huge }

    return forecast.TryHits({ hit }, quietFuture), first
end

-- Returns Whether A Creep Is Weak Enough Within The Forecast To Be Taken After As Many Hits In Advance As There Can Be, Which Most Are Not
local function IsWeak(creep)
    return FindFall(creep, false, creep.highest * (preparingLimit + 1)) < stepCount
end

-- Notes All That Decides Whether A Weak Creep Is Worth A Thought, And Returns Whether It Is
local function JudgeCreep(creep)
    creep.judgedWorth = JudgeWorth(creep)

    -- A Creep Can Be Worth A Hit From A Tower, But Not More Than It Brings
    if creep.judgedWorth <= 0 or GetLoss(creep) >= creep.judgedWorth then
        return false
    end

    local lastHealth = GetHealth(creep, stepCount)

    -- Others Are Still Wearing The Creep Down When The Forecast Ends, So A Single Hit Will Take It Then, And A Hit In Advance Would Only Push The Lane
    creep.canWait = lastHealth > 0 and lastHealth < GetHealth(creep, 0)
    creep.deathStep = FindFall(creep, false, 0)
    creep.deniableStep = creep.deniableHealth ~= nil and FindFall(creep, true, creep.deniableHealth - 1) or 0

    return true
end

-- Finds The Creeps That Are Worth A Thought
local function FindCreeps()
    local ownTeam, neutralTeam = object:GetTeam(), HoN.GetNeutralTeam()
    local all, weak, seen = {}, {}, {}
    local seenUnits = HoN.GetUnitsInRadius(hero:GetPosition(), fighter.stride * stepCount + hero:GetAttackRange(), units + heroes + alive)

    LookAtRivals(seenUnits)
    creeps, refused, quietFuture = {}, {}, forecast.LeaveOutPlayers()

    for _, unit in pairs(seenUnits) do
        local team = unit:GetTeam()

        if team ~= neutralTeam and unit:GetOwnerPlayerID() == nil and unit:GetCanAttack() then
            local creep = known[unit] or { unit = unit }

            seen[unit] = creep
            creep.isForeseen = LookAtDamage(creep, team == ownTeam)

            if creep.isForeseen then
                table.insert(all, creep)

                if IsWeak(creep) and LookAtCreep(creep) then
                    table.insert(weak, creep)
                end
            end
        end
    end

    local nextFuture, first = LookBeyondFirstTaking(weak)

    for _, creep in ipairs(all) do
        local wasWeak = IsWeak(creep)

        if nextFuture ~= nil and creep ~= first then
            SetFuture(creep, nextFuture)
        end

        if IsWeak(creep) and (wasWeak and creep.landingStep ~= nil or not wasWeak and LookAtCreep(creep)) then
            creep.isWorthwhile = JudgeCreep(creep)
            table.insert(creep.isWorthwhile and creeps or refused, creep)
        end
    end

    known = seen

    table.sort(creeps, function(first, second) return first.deathStep < second.deathStep end)
end

-- The Last Plan, And Whom The Hero Swung At When It Was Made
local plan, plannedSwungAtUnit = {}, nil

-- Returns Whether It Is The Hero's Turn To Plan; The Heroes Of A Team On The Same Lane Have Theirs Together, Since They Share What They Work Out, And All Others At Other Times
function farming.IsTurn()
    local lanePlace = 0

    for index, lane in ipairs(object.map.GetLanes()) do
        if lane == object.brain.lane then
            lanePlace = index
        end
    end

    return (floor(HoN.GetGameTime() / stepLength + 0.5) + object.sight.lookingInterval * lanePlace + object:GetTeam()) % turnCount == 0
end

-- Returns Whether An Enemy Hero Has Struck Since The Last Plan, After Which It Cannot Take A Creep For A While
local function HasRivalStruck()
    for _, rival in ipairs(rivals) do
        local rivalTiming = rival.readyStep == 0 and rival.unit:GetAttackTiming() or nil

        if rivalTiming ~= nil and rivalTiming.impactTime == nil and rivalTiming.readyTime ~= nil then
            return true
        end
    end

    return false
end

-- Returns Whether It Was Open When The Hero Can Take A Creep, And The Health Of The Creep Tells By Now; Even A Hit That Was Foreseen Can Be Known Only Once It Has Landed, Or Once It Has Not
local function HasShownMore(creep)
    local openings = GetOpenings(creep, 0)
    local lowest, highest = forecast.GetHealth(creep.unit, now, quietFuture)

    return (openings[1] ~= openings[2] or openings[3] ~= openings[4]) and lowest ~= nil and highest - lowest > 1
end

-- Returns Whether The Hero Can Go By Its Last Plan, Which It Can As Long As Everything Comes As Forecast, But Not When It May Have To Begin A Swing
-- A Swing That The Hero Has Begun As Planned Is No News, And Goes On Until There Is Some, Or It Would Be Broken Off For Nothing
local function IsPlanKept()
    local isSwingPlanned = swungAtUnit ~= nil and plan[1] ~= nil and swungAtUnit == plan[1].target

    if not isSwingPlanned and (farming.IsTurn() or swungAtUnit ~= plannedSwungAtUnit) or HasRivalStruck() or not forecast.IsFulfilled(quietFuture) then
        return false
    end

    for _, swing in ipairs(plan) do
        if swing.target:GetPosition() == nil then
            return false
        end
    end

    if plan[1] == nil then
        return true
    end

    local creep, landingTime = known[plan[1].target], attack.GetLandingTime(hero, plan[1].target)

    if landingTime == nil or not forecast.IsForeseen(quietFuture, creep.unit) or HasShownMore(creep) then
        return false
    end

    creep.landingStep = floor((landingTime - now) / stepLength + 0.5)

    -- The Shot Of A Swing Lands Sooner At A Creep That Comes Nearer, Which Is No Reason To Break It Off Before The Hero Has Thought About It
    if isSwingPlanned then
        plannedSwungAtUnit = swungAtUnit

        return plan[1].landingTime == now + creep.landingStep * stepLength
    end

    return swungAtUnit ~= nil or plan[1].landingTime > landingTime + urgentSteps * stepLength or creep.isInReach and readyStep > urgentSteps
end

-- Returns The Next Swings In Their Order, Each With Its "target", The "time" At Which It Starts, The "landingTime" Of Its Hit, Whether It "takes" The Creep Or Only Prepares It, From How Far Away, As "reach", And What The Creep Is Worth, As "worth"
function farming.Plan()
    if not LookAtHero() then
        plan, quietFuture = {}, nil

        return plan
    elseif IsPlanKept() then
        return plan
    end

    forecast.Look()
    plan, plannedSwungAtUnit = {}, swungAtUnit
    fighter = GetFighter(hero, timing.impactTime ~= nil, timing.readyTime)
    FindCreeps()

    local worthLeft = 0

    bestWorth, bestCount, searchCount = 0, 0, 0

    -- Plans For Each Creep Alone Before It Plans For All Of Them, With The Hits In Advance That The Creep Needs, So That The Best One Is Not Left Out If The Search Has To Stop Early
    for _, creep in ipairs(creeps) do
        worthLeft = worthLeft + SearchAlone(creep)
    end

    searchCount = 0
    Search(1, fighter.x, fighter.y, 0, fighter.readyStep, 0, worthLeft)

    for index = 1, bestCount do
        local creep, step = bestCreeps[index], bestSteps[index]
        local distance = sqrt((creep.x - fighter.x) ^ 2 + (creep.y - fighter.y) ^ 2)

        plan[index] = {
            target = creep.unit,
            time = now + (step - fighter.actionSteps - CountFlight(fighter, min(distance, creep.reach))) * stepLength,
            landingTime = now + step * stepLength,
            takes = bestTakes[index],
            reach = creep.reach,
            worth = creep.judgedWorth
        }
    end

    object.journal.NotePlan(plan, creeps, refused)

    return plan
end

-- Returns In How Many Milliseconds After The Last Plan A Hit Of An Enemy Hero Could Take A Creep At The Earliest, If One Could Within The Forecast, For The Journal
function farming.GetRivalTime(creep)
    local first = stepCount

    for _, threat in ipairs(creep.threats) do
        local step = max(threat.step, FindFall(creep, false, threat.damage))

        -- Nobody Takes A Creep That Is Dead In Any Case By Then
        if step < first and select(2, GetHealth(creep, step)) > 0 then
            first = step
        end
    end

    return first < stepCount and first * stepLength or nil
end

-- Returns What Keeps The Hero From Any Hit Now, For The Journal, If Anything Does: It Is Stunned ("stunned"), Or It Is Disarmed ("disarmed")
local function GetHeroHindrance()
    return hero:IsStunned() and 'stunned' or hero:IsDisarmed() and 'disarmed' or nil
end

-- Returns What Keeps The Hero From A Hit At A Weak Creep Without A "landingStep", For The Journal, If The Hero Could Hit Others: It Cannot Walk Up To The Creep ("immobilised"), Or Something Else Does ("unable")
local function GetWalkingHindrance()
    return hero:IsImmobilized() and 'immobilised' or 'unable'
end

-- Returns What Keeps The Hero From A Hit At Every Creep That Gets Weak Enough, For The Journal, Or Nothing If The Last Plan Has Weighed One, Or If There Is None
function farming.GetHindrance()
    local hindrance = GetHeroHindrance()

    if hindrance ~= nil or creeps[1] ~= nil or refused[1] ~= nil then
        return hindrance
    end

    for _, creep in pairs(known) do
        if creep.isForeseen and IsWeak(creep) then
            return GetWalkingHindrance()
        end
    end
end

-- Returns What Speaks Against A Hit At A Creep, As Of The Last Plan, For The Journal, Or Nothing If The Hero Would Take It If There Were No Other
-- Either Something Keeps The Hero From It, As Above, Or The Creep Is Too Far Away Or Out Of Sight ("away"), Nobody Can Tell How Its Health Goes On ("unknown"), It Does Not Get Weak Enough ("strong"), It Costs More Than It Brings ("danger"), It Is Dead Before The Hit Lands ("late"), Or The Hit Is Not Likely Enough To Take It ("unsure")
function farming.GetObstacle(unit)
    local creep, hindrance = known[unit], GetHeroHindrance()

    if hindrance ~= nil then
        return hindrance
    elseif creep == nil then
        return 'away'
    elseif not creep.isForeseen then
        return 'unknown'
    elseif not IsWeak(creep) then
        return 'strong'
    elseif creep.landingStep == nil then
        return GetWalkingHindrance()
    elseif not creep.isWorthwhile then
        return 'danger'
    end

    -- The Plan Is Made By Now, So Its Search Can Begin Anew
    bestWorth, bestCount, searchCount = 0, 0, 0
    SearchAlone(creep)

    if bestCount > 0 then
        return nil
    end

    local isSwungAt, landingStep, swingSteps = creep.unit == swungAtUnit, creep.landingStep, fighter.actionSteps + creep.flightSteps

    if creep.deniableHealth ~= nil and not isSwungAt then
        landingStep = max(landingStep, creep.deniableStep + swingSteps)
    end

    -- A Swing That Comes Too Early Has To Be Broken Off, And To Begin Again
    if isSwungAt and FindTakingStep(creep, 0, landingStep) ~= landingStep then
        landingStep = max(landingStep, swingSteps)
    end

    if FindTakingStep(creep, 0, landingStep) ~= nil then
        return 'unsure'
    end

    return creep.deathStep < math.huge and creep.deathStep <= landingStep and 'late' or 'strong'
end

-----------------------------------------------------------------------------
-- The Orders For It
-----------------------------------------------------------------------------

-- Whom The Hero Swung At In The Frame Before
local formerSwungAtUnit

-- Has The Hero Notice A Creep Anew, And Make A New Error With Its Next Swing At It, Once A Swing At It Has Struck
local function EndSwing()
    if formerSwungAtUnit ~= nil and swungAtUnit == nil and readyStep > 0 then
        levels.Forget(formerSwungAtUnit)

        if known[formerSwungAtUnit] ~= nil then
            known[formerSwungAtUnit].noticedTime = nil
        end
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
        return false
    end

    -- The Hero Notices A Creep Only Once, Even If The Plan Wants Something Else In Between
    creep.noticedTime = creep.noticedTime or now

    return now >= creep.noticedTime + levels.GetDelay(swing.target)
end

-- Returns Whether The Hero Attacks A Creep, Or Can Attack Whatever It Likes, As One Without Orders Does
local function IsAttackingCreep(behaviour)
    if behaviour == nil then
        return false
    end

    local orderType = behaviour:GetType()

    return orderType == 'Aggro' or orderType == 'Attack' and known[behaviour:GetTarget()] ~= nil
end

-- Gives The Order For The First Swing Of The Plan, If One Is Needed, And Returns Whether The Hero Is Busy With It; An Order To Attack Also Has The Hero Walk Up To The Creep
function farming.Act(plan)
    local behaviour, swing = hero:GetBehavior(), plan[1]

    EndSwing()

    if IsDue(swing) then
        if behaviour == nil or behaviour:GetType() ~= 'Attack' or behaviour:GetTarget() ~= swing.target then
            object:OrderEntity(hero, 'Attack', swing.target)
        end

        return true
    end

    -- A Swing That Is Of No Use Any More Is Broken Off
    if IsAttackingCreep(behaviour) then
        object:Order(hero, 'Hold')

        return true
    end

    return false
end
