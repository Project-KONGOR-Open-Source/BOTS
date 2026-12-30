-- How To Use An Ability Or An Item Right Now: Where To Aim It, Whom That Meets, And How To Carry It Out; Whether To Use It Is Decided Elsewhere

-- "FindUses" Returns The Best Uses From Where The Hero Stands, Of Which The First Is Expected To Meet The Most; At A Place, One That Is Worse Than Another For Everybody Is Left Out
-- If There Is None, It Returns An Empty List, And Why As A Second Value:
--     "unreadable", "passive", "notLearned"
--                     It Has No Use
--     "notByUse"      All That Is Known Of It Comes By Itself, With An Attack, Or With A Hit, And Not From Its Use
--     "noKnownEffect" Nothing Is Known That Its Use Does To Anybody, And "knowledge.lua" Has What It Could Not Read
--     "notForHeroes"  It Can Be Used On A Unit, But On No Hero
--     "onlySight"     It Shows A Place, But Does Nothing To Anybody
--     "nobodyInReach" It Could Be Used, But Would Meet Nobody Whom It Is For
--     What Keeps The Hero From It, As "casting_orders.lua" Tells
--
-- Each Use Is A Table With:
--     ability         The Ability Or The Item
--     way             How It Is Ordered: "unit", "position", "line", "unitAndLine", "self", Or "toggle"
--     target          The Unit It Is Used On
--     position        The Place It Is Used At, Which "Cast" Works Out Again When It Gives The Order
--     direction       Of A Line That Does Not Begin At The Hero, As A Vector Of The Length 1
--     isOff           TRUE If It Switches Something Off
--     impactTime      When It Meets The First Of Those In "hits", On The Clock Of "HoN.GetGameTime", Or When It Takes Effect If It Meets Nobody
--     hits            Whom It Meets, The Most Likely First, Then Those Whom It Harms By The Way, And The Hero Itself Last
--     cost            In Mana
--     goal            Where The Hero Is Afterwards, If The Use Moves It, Or A Building Beside Which It Is Then
--     summons         TRUE If Somebody Comes To Help, Whose Attacks Nobody Has Counted
--     later           The Effects That Something Else Has To Set Off Soon After The Use, Such As The Next Attack, As "knowledge.lua" Tells Them; Nobody Knows Yet Whom They Meet
--     isNoticed       Whether The Enemies See The Cast From Its Beginning, So That They Can Turn Away From It
--     unread          The Names Of What The Ability Does Besides That Nobody Has Read, As "knowledge.lua" Tells
--     doubts          What Is Not Known Of The Effects On Those In "hits", As A Sorted List Of Texts Like "damage,amount,charges": The Kind Of The Effect, The Field, And What It Depends On
--     state, reason   How Far "Cast" Has Come With It, And Why It Has Failed
--     making          What Only The Files Of This Module Need
--
-- Each Of The "hits" Is A Table With:
--     unit            The Hero That Is Met
--     typeName        Its Name, Which Can Still Be Told When The Unit Is Gone
--     chance          How Likely That Is, From 0 To 1; Everything Below Is For The Case That It Happens
--     damage          What It Takes From The Unit After Its Armour, As Far As That Is Known, With The Error Of The Level
--     healing         How Much Health The Unit Gets
--     disables        For How Long The Unit Is Under Each Disable, By The Names That "knowledge.lua" Has For Them, In Milliseconds, Where 0 Means That Nobody Knows How Long
--     effects         All Effects That Count For It, As "knowledge.lua" Tells Them
--     possible        Those That Only Come If Something Holds That Nobody Knows, Which "damage", "healing", And "disables" Leave Out
--     time            When The First Of Them Comes
--     distance        From The Hero
--     movement        How The Unit Is Expected To Go On, Because It "walks", "stands", "swings", "casts", Or Is "held"
--     isGuess         TRUE If The Unit Can Be A Copy Of The Hero That The Team Takes It For
--     isHarmed        TRUE For One Of The Hero's Own Team Whom The Use Does Rather Harm Than Good, Which The Order Of The Uses Counts Against It, And Nothing Else
--
-- "Cast" Is Called In Every Frame With The Same Use Until It Is Over, As "casting_orders.lua" Tells
-- "Describe" Returns A Use As One Line For The Journal
-- With Many Enemies In Reach, "FindUses" Is Dear, So Ask For One Ability In A Frame; What It Found Stays Good For Some Frames, Since "Cast" Aims Anew
--
-- Only Heroes Are Counted, Because "knowledge.lua" Tells What An Ability Does To Heroes; Creeps Only Stand In The Way
-- The Bot Does Not Know That It Is Late, Or That It Aims Beside The Target, So No Chance Has The Errors Of Its Level In It

local object = getfenv(0).object

object.casting = { shared = {} }

local casting = object.casting
local shared = casting.shared

shared.GetDefinition = object.knowledge.shared.GetDefinition

runfile '/bots/brain/casting_courses.lua'
runfile '/bots/brain/casting_effects.lua'
runfile '/bots/brain/casting_ways.lua'
runfile '/bots/brain/casting_orders.lua'

local attack, knowledge, levels = object.attack, object.knowledge, object.levels
local stepLength = attack.stepLength

local max, sqrt = math.max, math.sqrt
local insert = table.insert

-- An Order Is Carried Out In The Step After It
local orderSteps = 1

-- Two Uses Whose Chances Differ By No More Than This Are As Good As Each Other
local equalChance = 0.001

-- More Than Any Hero Needs To Turn Around, In Milliseconds
local longestTurn = 1000

-- The Ways To Use Something That Takes A Unit As Well As A Position
local dualTypes = { target_dual = true, target_dual_position = true }

-----------------------------------------------------------------------------
-- What Holds For Every Use Of An Ability
-----------------------------------------------------------------------------

-- Returns The Value Of An Attribute At A Level, Where The Last One Holds For Any Level Above As Well
local function GetAtLevel(text, level)
    local value

    for part in (text or ''):gmatch('[^,]+') do
        value, level = part, level - 1

        if level <= 0 then
            break
        end
    end

    return value or ''
end

-- Returns How Long The Cooldown Of An Ability Or An Item Still Runs
function shared.GetCooldown(ability)
    if ability.GetActualRemainingCooldownTime ~= nil then
        return ability:GetActualRemainingCooldownTime()
    end

    return ability:GetRemainingCooldownTime()
end

-- Takes In Where The Hero Is Now, And How Fast It Casts, And Forgets Where The Others Were Expected Before
function shared.Refresh(context)
    local ability, position = context.ability, context.user:GetPosition()
    local actionTime = context.isItem and ability:GetCastActionTime() or not context.isItem and ability:GetAdjustedActionTime() or 0

    context.x, context.y = position.x, position.y
    context.CountTurningSteps = attack.GetTurningCounter(context.user)
    context.castSteps = orderSteps + attack.CountSteps(actionTime)
    context.places = {}
end

-- Returns What Holds For All Uses Of An Ability In This Step, Or Nothing And Why It Cannot Be Used
local function Prepare(ability)
    local typeName, level = ability:GetTypeName(), ability:GetLevel() or 0
    local reading, way = knowledge.Read(typeName), knowledge.GetUse(ability)

    if not reading or way == nil then
        return nil, 'unreadable'
    elseif way == 'passive' then
        return nil, 'passive'
    elseif level < 1 then
        return nil, 'notLearned'
    end

    local attributes = shared.GetDefinition(typeName).attributes
    local context = { ability = ability, typeName = typeName, user = ability:GetOwnerUnit(), way = way, isItem = ability.GetItemDefinition ~= nil, ignoresForce = GetAtLevel(attributes.noforce, level) == 'true' }
    local obstacle = shared.FindObstacle(context)

    if obstacle ~= nil then
        return nil, obstacle
    end

    local effects, unread = knowledge.GetEffects(ability)
    local castType = ' ' .. GetAtLevel(attributes.casteffecttype, level) .. ' '

    shared.Refresh(context)
    context.plan, context.unread = shared.GetPlan(effects), unread
    context.isDual = dualTypes[GetAtLevel(attributes.actiontype, level)] == true
    context.scheme = reading.targets ~= nil and knowledge.shared.GetScheme(reading.targets) or nil
    context.isForNoHero = context.scheme ~= nil and not (context.scheme.enemy or context.scheme.ally or context.scheme.self)
    context.isForHeroesOnly = (reading.targets or ''):find('heroes', 1, true) ~= nil
    context.isMagic, context.isPhysical = castType:find(' Magic ', 1, true) ~= nil, castType:find(' Physical ', 1, true) ~= nil
    context.ignoresInvulnerability = ability:GetIgnoreInvulnerable()
    context.range, context.rangeBuffer, context.minimumRange = ability:GetRange(), ability:GetRangeBuffer(), ability:GetMinRange()
    context.forcedRange = ability:GetForceMaxRange() and context.range or ability:GetForceRange()
    context.isChannelled, context.isDeferred = ability:GetIsChanneling(), ability:GetDeferChannelImpact()
    context.countsWay, context.reachesAll, context.reachesAnyPlace = ability:GetUsePathForRange(), ability:GetAllowOutOfRangeCast(), ability:GetAllowOutOfRangeCastOnPosition()
    context.turns, context.needsSight, context.userSize = not ability:GetNoTurnToTarget(), ability:GetNeedVision(), context.user:GetBoundsRadius()

    return context
end

-- Adds Whom The Uses Of An Ability Can Meet, Whom They Are For, And Who Stands In The Way; The Hero Itself Stands Still For The Cast
local function LookAround(context)
    local plan, user = context.plan, context.user

    context.isNoticed = shared.IsWatched(user)
    context.people, context.wanted, context.others = {}, {}, {}

    -- What Decides Where To Aim
    context.mainGroup = { on = 'self', delay = 0 }

    for index = #plan.groups, 1, -1 do
        local group = plan.groups[index]

        if group.on == 'area' or group.on == 'line' or group.on == 'allies' then
            context.mainGroup = group
        end

        if group.targetCount ~= nil then
            context.others = shared.GetOthers(user:GetPosition(), max(context.range, group.length or 0) + (group.radius or 0), context.isForHeroesOnly)
        end
    end

    local mainGroup = context.mainGroup
    local reach = max(context.range, context.forcedRange, mainGroup.length or 0)
    local longestTime = context.castSteps * stepLength + longestTurn + mainGroup.delay + (mainGroup.speed ~= nil and reach / mainGroup.speed * 1000 or 0)

    -- Most Of Those In Sight Are On Other Lanes, Where Only A Hero That Moves Itself Has Anything To Look For
    local function CanBeReached(course)
        local distance = sqrt((course.x - context.x) ^ 2 + (course.y - context.y) ^ 2)

        return plan.moves or distance <= reach + (mainGroup.radius or 0) + context.userSize + course.size + course.stride * longestTime / stepLength
    end

    for index, person in ipairs(shared.GetHeroes()) do
        if person.unit == user then
            person = { unit = user, typeName = person.typeName, isOwn = true, isUser = true, course = { x = context.x, y = context.y, stepX = 0, stepY = 0, stride = 0, time = HoN.GetGameTime(), freeTime = 0, size = context.userSize, kind = 'casts', prospects = {} } }
        end

        context.people[index] = person

        if person.isUser and mainGroup.on == 'allies' and not mainGroup.isForOthers or not person.isUser and person.isOwn == (mainGroup.on == 'allies') and CanBeReached(person.course) then
            insert(context.wanted, person)
        end
    end

    shared.FindCandidates(context)
end

-----------------------------------------------------------------------------
-- Which Of Them Are Worth Telling
-----------------------------------------------------------------------------

-- Returns Whether A Use Does Anything That Somebody Could Want
local function IsOfUse(context, use)
    if use.isOff or use.isWayHome then
        return true
    end

    for _, one in ipairs(use.met) do
        if not one.person.isUser and one.balance > 0 then
            return true
        end
    end

    if not shared.MeetsNobodyElse(use) then
        return false
    end

    return context.plan.moves or context.plan.summons or #context.plan.later > 0 or #use.met > 0
end

-- Returns Whether A Use Is At Least As Good As Another One For Everybody
local function IsAsGood(use, other)
    for _, one in ipairs(other.met) do
        local same = use.metPeople[one.person]

        if (same ~= nil and same.balance or 0) + equalChance < one.balance then
            return false
        end
    end

    for _, one in ipairs(use.met) do
        if one.balance < 0 and other.metPeople[one.person] == nil then
            return false
        end
    end

    return true
end

-- Returns Whether Two Uses Only Differ In Whom They Meet, And Not In A Choice That Has To Be Made Elsewhere: On Whom To Use Something, Or Where To Go
local function CanCompare(context, use, other)
    if use.target ~= other.target or use.isWayHome or other.isWayHome then
        return false
    end

    return not context.plan.moves or not shared.MeetsNobodyElse(use)
end

-- Returns The Uses That No Other One Outdoes, The Best First
local function Sift(context, uses)
    local kept = {}

    table.sort(uses, function(first, second)
        if first.count ~= second.count then
            return first.count > second.count
        end

        return first.shape.time < second.shape.time
    end)

    for _, use in ipairs(uses) do
        local isNeeded = true

        for _, better in ipairs(kept) do
            isNeeded = isNeeded and not (CanCompare(context, use, better) and IsAsGood(better, use))
        end

        if isNeeded then
            insert(kept, use)
        end
    end

    return kept
end

-- Returns A Use With All That Is Told About One, And Without What Only Finding It Needed
local function Complete(context, use)
    local shape, ability, plan = use.shape, context.ability, context.plan
    local doubts, meant = {}, {}

    for doubt in pairs(plan.doubts) do
        doubts[doubt] = true
    end

    local firstPerson = use.people ~= nil and use.people[1] or nil

    -- The Same Act Is Weighed In Many Frames, And Must Not Get Another Error Each Time
    local act = context.typeName .. ' ' .. (firstPerson ~= nil and firstPerson.typeName or use.way)
    local hits = shared.DescribeHits(plan, shape, use.met, levels.GetDamageError('use', act), doubts)

    -- A Use On A Unit Is Meant For That One, The Way Home For Nobody Else, And Any Other For All Whom It Meets, Besides The Hero Itself And Those Whom It Only Harms By The Way
    for _, one in ipairs((use.target ~= nil or use.isWayHome) and {} or use.met) do
        if not one.person.isUser and one.balance > 0 then
            insert(meant, one.person.unit)
        end
    end

    for _, person in ipairs(#meant == 0 and use.people or {}) do
        insert(meant, person.unit)
    end

    local names = {}

    for doubt in pairs(doubts) do
        insert(names, doubt)
    end

    table.sort(names)

    return {
        ability = ability,
        way = use.way,
        target = use.target,
        position = use.position,
        direction = use.direction,
        isOff = use.isOff,
        impactTime = hits[1] ~= nil and hits[1].time or shape.time + plan.moveDelay,
        hits = hits,
        cost = use.isOff and ability:GetToggleOffManaCost() or ability:GetManaCost(),
        goal = plan.moves and not use.isOff and Vector3.Create(shape.aimX, shape.aimY) or nil,
        summons = plan.summons,
        later = use.isOff and {} or plan.later,
        isNoticed = context.isNoticed,
        unread = context.unread,
        doubts = names,
        making = { context = context, act = act, meant = meant, targetName = use.target ~= nil and use.target:GetTypeName() or nil, Aim = use.Aim }
    }
end

-- Returns The Best Uses Of An Ability Or An Item Of The Bot From Where Its Hero Stands, Or An Empty List And Why There Is None
function casting.FindUses(ability)
    local context, reason = Prepare(ability)

    if context == nil then
        return {}, reason
    end

    local plan = context.plan

    if context.way == 'unit' and context.isForNoHero then
        return {}, 'notForHeroes'
    elseif #plan.effects == 0 and #plan.later == 0 and not plan.moves and not plan.summons then
        return {}, plan.hasTriggers and 'notByUse' or plan.isForSight and 'onlySight' or 'noKnownEffect'
    end

    LookAround(context)

    -- What Takes A Position As Well Can Be Aimed Ahead, Unless It Does Something To The Unit Itself
    if context.way == 'unit' and context.isDual and not plan.isForTarget then
        context.way = 'position'
    end

    local found, uses = {}, {}

    shared.finders[context.way](context, found)

    for _, use in ipairs(found) do
        if IsOfUse(context, use) then
            insert(uses, use)
        end
    end

    if #uses == 0 then
        return {}, 'nobodyInReach'
    end

    uses = Sift(context, uses)

    for index, use in ipairs(uses) do
        uses[index] = Complete(context, use)
    end

    return uses
end
