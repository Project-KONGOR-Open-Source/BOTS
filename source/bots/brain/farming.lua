-- How The Hero Takes The Creeps On A Lane, By Last Hits And By Denies: When It Can Take Each Of Them, In Which Order It Takes The Most, And The Orders For It

local object = getfenv(0).object

object.farming = { shared = {} }

local farming = object.farming
local shared = farming.shared
local attack, danger, forecast, levels = object.attack, object.danger, object.forecast, object.levels

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, heroes, alive = 0x01, 0x04, 0x20

-- The Match Goes On In Steps, And All Times Here Are Counted In Them, From The Present One, Which Is The Step 0
local stepLength, CountSteps = attack.stepLength, attack.CountSteps

-- How Far Ahead The Hero Plans, Which Is As Far As The Forecast Reaches
local horizon = object.sight.horizon
local stepCount = horizon / stepLength

shared.stepCount = stepCount

runfile '/bots/brain/farming_hits.lua'
runfile '/bots/brain/farming_order.lua'
runfile '/bots/brain/farming_worth.lua'

local CountFlight, FindFall, FindFirstStep, FindTakingStep = shared.CountFlight, shared.FindFall, shared.FindFirstStep, shared.FindTakingStep
local GetHealth, GetOpenings, IsWeak, SetFuture = shared.GetHealth, shared.GetOpenings, shared.IsWeak, shared.SetFuture

-- An Own Creep Can Be Denied Once Its Health Is Below This Share, Which No Call Tells
local deniableShare = 0.5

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

-- The Enemy Heroes That The Bot Saw Then, Whether Or Not They Could Attack, And All Heroes Of Its Own Team That Were Alive
local enemies, ownHeroes = {}, {}

-- The First Weak Creep Of The Last Plan At Which The Hero Could Not Strike, If There Was One
local unreachableUnit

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
    shared.now = now

    if hero == nil or not hero:IsAlive() or not hero:GetCanAttack() then
        return false
    end

    timing = hero:GetAttackTiming()
    readyStep = CountReadySteps(timing.impactTime ~= nil, timing.readyTime)
    swungAtUnit = timing.impactTime ~= nil and hero:GetAttackTarget() or nil

    return true
end

-- Notes How The Heroes Are At Present
local function LookAtHeroes(seenUnits)
    local scene = forecast.GetScene()

    rivals, enemies, ownHeroes = {}, {}, {}

    -- A Copy Of A Hero Gets No Experience, But The Bot Cannot Tell One From An Enemy Hero
    for _, unit in pairs(HoN.GetHeroes(object:GetTeam())) do
        if unit:IsAlive() then
            table.insert(ownHeroes, unit)
        end
    end

    for _, unit in pairs(seenUnits) do
        if unit:IsHero() and unit:GetTeam() ~= object:GetTeam() then
            table.insert(enemies, unit)

            if unit:GetCanAttack() then
                local actor, timing = scene ~= nil and scene.byUnit[unit] or nil, unit:GetAttackTiming()

                -- The Game Does Not Tell When A Hero Is Ready That Has Struck Out Of The Fog, But The Bot Can Work It Out
                table.insert(rivals, GetFighter(unit, timing.impactTime ~= nil, timing.readyTime or actor ~= nil and actor.hiddenReadyTime or nil))
            end
        end
    end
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

-- Notes How Hard The Hero Hits A Creep, And Returns Whether It Could Take It If It Were Weak Enough
local function LookAtDamage(creep, isOwn)
    local unit = creep.unit
    local lowest, highest = attack.GetDamage(hero, unit)

    SetFuture(creep, quietFuture)

    if lowest == nil or GetHealth(creep, 0) == nil or isOwn and not unit:HasDeniablePotential() then
        return false
    end

    -- Taking The Damage For Smaller Is The Same As Taking The Health For Higher, So The Hits Of Enemy Heroes Are Misjudged Like The Own Ones
    creep.misjudgement = 1 + levels.GetDamageError('swing', unit)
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
        unreachableUnit = unreachableUnit or unit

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

-- Returns What The Hero Loses Where It Strikes At A Creep, Until It Has Struck
local function GetLoss(creep)
    if creep.lookCount ~= danger.GetLookCount() then
        local opening = GetOpenings(creep, 0)[1]
        local strikingTime = now + ((opening < stepCount and max(opening, creep.landingStep) or creep.landingStep) - creep.flightSteps) * stepLength

        creep.lookCount = danger.GetLookCount()
        creep.loss = danger.GetLoss(creep.strikingX, creep.strikingY, strikingTime - fighter.actionSteps * stepLength, strikingTime)
    end

    return creep.loss
end

-----------------------------------------------------------------------------
-- Which Creeps The Hero Takes
-----------------------------------------------------------------------------

-- The Creeps That The Hero Could Take, From The One That Others Kill First To The One That They Kill Last, And Those That Are Not Worth What They Cost
local creeps, refused = {}, {}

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

-- Notes All That Decides Whether A Weak Creep Is Worth A Thought, And Returns Whether It Is
local function JudgeCreep(creep)
    creep.worth = shared.GetWorth(creep, ownHeroes, enemies)
    creep.judgedWorth = creep.worth * levels.GetJudgement('swing', creep.unit)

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

    LookAtHeroes(seenUnits)
    creeps, refused, unreachableUnit, quietFuture = {}, {}, nil, forecast.LeaveOutPlayers()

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

-- The Swings Of The Last Plan, What They Bring Together, And Whom The Hero Swung At When It Was Made
local plan, planWorth, plannedSwungAtUnit = {}, 0, nil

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

-- Returns Whether An Enemy Hero Has Struck Since The Last Plan, After Which It Cannot Take A Creep For A While; A Copy Of One Can Be Gone By Now
local function HasRivalStruck()
    for _, rival in ipairs(rivals) do
        local rivalTiming = rival.readyStep == 0 and rival.unit:IsValid() and rival.unit:GetAttackTiming() or nil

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
        if not swing.target:IsValid() or swing.target:GetPosition() == nil then
            return false
        end
    end

    -- That A Hero Wants Nothing Which Could Not Strike, Such As A Stunned One, Tells Nothing Any More Once It Can
    if plan[1] == nil then
        return unreachableUnit == nil or not unreachableUnit:IsValid() or attack.GetLandingTime(hero, unreachableUnit) == nil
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
        plan, planWorth, quietFuture = {}, 0, nil

        return plan
    elseif IsPlanKept() then
        return plan
    end

    forecast.Look()
    plan, planWorth, plannedSwungAtUnit = {}, 0, swungAtUnit
    fighter = GetFighter(hero, timing.impactTime ~= nil, timing.readyTime)
    shared.fighter = fighter
    FindCreeps()

    local order, orderWorth = shared.FindOrder(creeps, fighter, swungAtUnit)
    local worth, judgedWorth = 0, 0

    for index, swing in ipairs(order) do
        local creep, step = swing.creep, swing.step
        local distance = sqrt((creep.x - fighter.x) ^ 2 + (creep.y - fighter.y) ^ 2)

        plan[index] = {
            target = creep.unit,
            time = now + (step - fighter.actionSteps - CountFlight(fighter, min(distance, creep.reach))) * stepLength,
            landingTime = now + step * stepLength,
            takes = swing.takes,
            reach = creep.reach,
            worth = creep.judgedWorth
        }

        if swing.takes then
            worth, judgedWorth = worth + creep.worth, judgedWorth + creep.judgedWorth
        end
    end

    -- How Wrong The Bot Is About Its Creeps Decides Only Between Them, Since It Is Wrong About Taking Creeps At All In Another Way
    planWorth = judgedWorth > 0 and orderWorth * worth / judgedWorth or 0
    object.journal.NotePlan(plan, creeps, refused)

    return plan
end

-- The Swings That The Hero Means To Make Now
local swings = {}

-- Returns The Next Swings Of The Hero In Their Order, As "farming.Plan" Does, Without Planning Anew
function farming.GetSwings()
    return swings
end

-- Returns Which Creeps "positioning.lua" Has To Know, Which Are The First Two That The Hero Swings At
local function FindTargets()
    local targets = {}

    for _, swing in ipairs(swings) do
        if #targets < 2 and (targets[1] == nil or targets[1].unit ~= swing.target) then
            local position = swing.target:GetPosition()

            table.insert(targets, { unit = swing.target, x = position.x, y = position.y, reach = swing.reach, time = swing.time, worth = swing.worth })
        end
    end

    return targets
end

-- Returns When The Hero Has To Turn To Its Next Creep, Either To Swing At It Or To Walk Up To It
local function GetNextTime()
    local swing = swings[1]
    local creep = swing ~= nil and known[swing.target] or nil

    if swing == nil then
        return math.huge
    elseif creep == nil or creep.landingStep == nil or creep.isInReach then
        return swing.time
    end

    return swing.landingTime - creep.landingStep * stepLength
end

local function ActOnSwings()
    return farming.Act(swings)
end

-- A Hero On Its Lane Always Finds Something To Do There
local function IsOver()
    return false
end

-- Returns The Plan To Take The Creeps On The Lane, Which Brings What The Next Swings Do, But No Less Than A Hero Usually Gets There, Since Creeps Come Again
function farming.GetPlan()
    swings = farming.Plan()

    local usualWorth = object.worth.GetSecondWorth() * horizon / 1000

    return {
        name = 'farming',
        worth = swings == plan and max(planWorth, usualWorth) or usualWorth,
        duration = horizon,
        risk = 0,
        isIdle = swings[1] == nil,
        targets = FindTargets(),
        nextTime = GetNextTime(),
        Act = ActOnSwings,
        IsOver = IsOver
    }
end

-- Has The Hero Mean To Make No Swing Any More, Since Nobody Can Tell Which
function farming.Rest()
    swings = {}
end

-- Returns In How Many Milliseconds After The Last Plan A Hit Of An Enemy Hero Could Take A Creep At The Earliest, If One Could Within The Forecast, For The Journal
function farming.GetRivalTime(creep)
    local step = shared.FindRivalStep(creep)

    return step ~= nil and step * stepLength or nil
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
-- Either Something Keeps The Hero From It, As Above, Or The Creep Is Too Far Away Or Out Of Sight ("away"), Nobody Can Tell How Its Health Goes On ("unknown"), It Does Not Get Weak Enough ("strong"), No Enemy Hero Would Lose Anything By A Deny ("worthless"), It Costs More Than It Brings ("danger"), It Is Dead Before The Hit Lands ("late"), Or The Hit Is Not Likely Enough To Take It ("unsure")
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
        return creep.judgedWorth <= 0 and 'worthless' or 'danger'
    end

    if shared.IsWorthSwinging(creep, fighter, swungAtUnit) then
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
        levels.Forget('swing', formerSwungAtUnit)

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

    return now >= creep.noticedTime + levels.GetDelay('swing', swing.target)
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
            object.orders.Give('OrderEntity', hero, 'Attack', swing.target)
        end

        return true
    end

    -- A Swing That Is Of No Use Any More Is Broken Off
    if IsAttackingCreep(behaviour) then
        object.orders.Give('Order', hero, 'Hold')

        return true
    end

    return false
end
