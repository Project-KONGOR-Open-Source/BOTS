-- Carries Out Uses: Gives The Order Once, Watches What Becomes Of It, And Has The Hero Stop As Soon As Nobody Is Left For Whom It Was Meant

-- "Cast" Is Called In Every Frame With The Same Use, Until It Says That It Is Over:
--     "waiting"       The Bot Needs A Moment Longer, As Its Level Demands
--     "casting"       The Order Was Given, And The Hero Turns, Winds Up, Or Channels
--     "done"          The Use Has Taken Effect, And Whatever Had To Be Channelled Has Been
--     "failed"        Nothing Comes Of It, Or Not All, And The Hero Is Free; The Second Value Says Why
--
-- Why A Use Fails Is One Of These:
--     "dead", "stunned", "silenced", "perplexed", "noMana", "notReady"
--                     What Keeps The Hero From It
--     "targetDead", "targetUnseen", "targetIsCopy", "targetImmune", "outOfRange"
--                     What Has Become Of The Target, Or Of The Last One Of Those Whom A Use At A Place Was Meant For
--     "noAim"         There Is No Place Any More At Which The Order Could Be Given
--     "otherOrder"    The Hero Was Told To Do Something Else In Between
--     "channelEnded"  It Has Taken Effect, But The Hero Has Stopped Channelling Before The End
--     "ended"         The Game Has Ended It, And Nothing That The Bot Sees Tells Why
--
-- The Use Keeps Both Answers In "state" And "reason", So That "Describe" Can Tell Them Later
-- Whoever Gives Up A Use Before Its End Has To Order Something Else, And Only The Order "Stop" Before It Ends A Wind-Up At Once
-- The Bot Goes On With What It Channels When Those Whom It Was Meant For Are Gone, Because Stopping Would Be A Decision Of Its Own

local object = getfenv(0).object
local casting = object.casting
local shared = casting.shared
local levels = object.levels

local stepLength, cornerDistance = object.attack.stepLength, object.attack.cornerDistance

local concat, insert = table.concat, table.insert
local floor, max, sqrt = math.floor, math.max, math.sqrt

-- What A Hero Does By Itself Once It Has No Order
local idleTypes = { Aggro = true, Guard = true }

-- How Far From The Hero The Direction Of A Push Is Given, In Game Units
local shortestDelta = 100

-- The Use That Was Ordered Last
local lastUse

-----------------------------------------------------------------------------
-- What Can Go Wrong
-----------------------------------------------------------------------------

-- Returns What Keeps A Hero From Using An Ability Or An Item Right Now, If Anything Does
function shared.FindObstacle(context)
    local user, ability = context.user, context.ability

    if not user:IsAlive() then
        return 'dead'
    elseif user:IsStunned() then
        return 'stunned'
    elseif not context.isItem and user:IsSilenced() then
        return 'silenced'
    elseif context.isItem and user:IsPerplexed() then
        return 'perplexed'
    elseif user:GetMana() < ability:GetManaCost() then
        return 'noMana'
    elseif not ability:CanActivate() or ability:GetChargeCost() > ability:GetCharges() then
        return 'notReady'
    end
end

-- Returns Why A Unit Is Lost For A Use, If It Is
local function FindLossOf(unit)
    if not unit:IsValid() or not unit:IsAlive() then
        return 'targetDead'
    elseif unit:GetPosition() == nil then
        return 'targetUnseen'
    elseif shared.IsKnownCopy(unit) then
        return 'targetIsCopy'
    end
end

-- Returns Why Nobody Is Left For Whom A Use Was Meant, If That Is So
local function FindLoss(use)
    local loss

    for _, unit in ipairs(use.making.meant) do
        loss = FindLossOf(unit)

        if loss == nil then
            break
        end
    end

    local target, context = use.target, use.making.context

    if loss == nil and target ~= nil and target ~= context.user and shared.IsProtected(context, target:IsInvulnerable(), target:IsMagicImmune(), target:IsPhysicalImmune()) then
        return 'targetImmune'
    end

    return loss
end

-- Returns Whether The Target Of A Use Is Farther Away Than The Hero Can Reach
local function IsOutOfRange(use, buffer)
    local target, context = use.target, use.making.context

    if target == nil or target == context.user then
        return false
    end

    return Vector3.Distance2D(target:GetPosition(), context.user:GetPosition()) > context.range + buffer + (context.user:GetBoundsRadius() + target:GetBoundsRadius()) * cornerDistance
end

-----------------------------------------------------------------------------
-- The Order
-----------------------------------------------------------------------------

-- Returns The Place Beside The One That The Bot Aims At, At Which It Points Instead Because Of The Error Of Its Level
local function Blur(context, act, x, y)
    local distanceError = levels.GetDistanceError(act)
    local blurredX, blurredY = shared.PullIntoRange(context, x + distanceError.x, y + distanceError.y)

    -- The Match Server Would Refuse Such An Order
    if shared.CanAimAt(context, blurredX, blurredY) then
        return blurredX, blurredY
    end

    return x, y
end

local function GetOrder(context, name)
    return object[(context.isItem and 'OrderItem' or 'OrderAbility') .. name]
end

-- Aims Anew, Since Everybody Has Moved Since The Use Was Found, And Gives The Order; Returns Why It Cannot, If That Is So
local function Order(use)
    local making = use.making
    local context, ability, way = making.context, use.ability, use.way

    shared.Refresh(context)

    if way == 'self' or way == 'toggle' then
        GetOrder(context, '')(object, ability)
    elseif way == 'unit' or way == 'unitAndLine' then
        if IsOutOfRange(use, 0) then
            return 'outOfRange'
        elseif way == 'unit' then
            GetOrder(context, 'Entity')(object, ability, use.target)
        else
            local directionX, directionY, length = making.Aim(context)

            if directionX == nil then
                return 'noAim'
            end

            use.direction = Vector3.Create(directionX, directionY)
            object:OrderAbilityEntityVector(ability, use.target, use.direction * max(length, shortestDelta) + levels.GetDistanceError(making.act))
        end
    else
        local x, y, directionX, directionY, length = making.Aim(context)

        if x == nil then
            return 'noAim'
        end

        x, y = Blur(context, making.act, x, y)
        use.position = Vector3.Create(x, y)

        if way == 'position' then
            GetOrder(context, 'Position')(object, ability, use.position)
        else
            use.direction = Vector3.Create(directionX, directionY)
            GetOrder(context, 'Vector')(object, ability, use.position, use.position + use.direction * length)
        end
    end
end

-----------------------------------------------------------------------------
-- What Becomes Of It
-----------------------------------------------------------------------------

local function Finish(use, state, reason)
    levels.Forget(use.making.act)
    use.state, use.reason = state, reason

    return state, reason
end

-- Returns Whether A Use That Was Ordered Has Taken Effect, Which The Game Tells With An Event; If Something Blocks It, Only What It Has Cost Shows That It Is Over, And So It Does If The Effect Waits For The End Of The Channelling
local function HasTakenEffect(use, isChannelling)
    local ability, context = use.ability, use.making.context

    -- The Last Charge Of Some Items Takes Them Away
    if not ability:IsValid() then
        return true
    elseif use.way == 'toggle' then
        return ability:IsAutoCasting() ~= (use.isOff == true)
    end

    for _, event in ipairs(context.isDeferred and {} or object.brain.events) do
        if event.SourceUnit == context.user and event.InflictorName == context.typeName and (event.Type == 'Ability' or event.Type == 'Item') then
            return true
        end
    end

    return isChannelling and not context.isDeferred or not use.making.hadCooldown and shared.GetCooldown(ability) > 0 or ability:GetCharges() < use.making.charges
end

-- Returns The Order That The Hero Is Carrying Out By Its Name, Whether It Winds Up, And Whether The Moment Of The Effect Is Already Over
local function GetActivity(user)
    local behaviour = user:GetBehavior()

    if behaviour == nil or not behaviour:IsValid() then
        return nil, false, false
    end

    local actionState = behaviour:GetCastingActionState()
    local isActive, isCompleted = actionState:IsActive(), actionState:IsCompleted()

    return behaviour:GetType(), isActive and not isCompleted, isActive and isCompleted
end

-- Returns Why The Hero Does Not Go On With A Use, If Another Order Is The Reason
local function GetReasonOfEnd(activity)
    return activity ~= nil and activity ~= 'Ability' and not idleTypes[activity] and 'otherOrder' or nil
end

-- Returns Whether Channelling That Is Over Has Come To Its End; Some Items Do Not Say How Long That Takes, And Those That Move The Hero Show It By Where It Is
local function IsChannelComplete(use, now)
    local context, time = use.making.context, use.ability:IsValid() and use.ability:GetChannelTime() or 0

    if time > 0 then
        -- The Game Counts The Step Of The Effect And That Of The End
        return now - use.making.effectTime + 2 * stepLength >= time
    end

    local position = context.user:GetPosition()

    return use.goal == nil or Vector3.Distance2D(position, use.goal) < Vector3.Distance2D(position, Vector3.Create(context.x, context.y))
end

-- Follows A Use That Has Taken Effect To The End Of Its Channelling
local function WatchChannel(use, now)
    local making = use.making
    local context, user = making.context, making.context.user

    if not context.isChannelled or context.isDeferred then
        return Finish(use, 'done')
    elseif user:IsAlive() and (user:IsChanneling() or now - making.effectTime <= stepLength) then
        return 'casting'
    elseif IsChannelComplete(use, now) then
        return Finish(use, 'done')
    end

    local reason = not user:IsAlive() and 'dead' or user:IsStunned() and 'stunned' or user:IsSilenced() and 'silenced' or nil

    return Finish(use, 'failed', reason or GetReasonOfEnd(GetActivity(user)) or 'channelEnded')
end

-- Follows A Use That Was Ordered Until It Is Over
local function Watch(use, now)
    local making = use.making
    local context = making.context
    local isAlive = context.user:IsAlive()
    local isChannelling = isAlive and context.user:IsChanneling()

    if making.effectTime == nil and HasTakenEffect(use, isChannelling) then
        making.effectTime = now
    end

    if making.effectTime ~= nil then
        return WatchChannel(use, now)
    elseif lastUse ~= use then
        return Finish(use, 'failed', 'otherOrder')
    end

    local activity, isWindingUp, isTooLate = nil, false, false

    if isAlive then
        activity, isWindingUp, isTooLate = GetActivity(context.user)
    end

    local isRunning = activity == 'Ability'
    local reason = shared.FindObstacle(context) or FindLoss(use) or not isChannelling and IsOutOfRange(use, isWindingUp and context.rangeBuffer or 0) and 'outOfRange' or nil

    if reason ~= nil then
        -- The Hero Would Try Again After A Stun, Run After Its Target, Or Go On Until The Moment Of The Effect
        if isRunning or isWindingUp then
            object:Order(context.user, 'Stop')
        end

        return Finish(use, 'failed', reason)
    elseif isChannelling or not isTooLate and (isRunning or isWindingUp) or now - making.orderedTime <= stepLength then
        -- A Wind-Up Still Takes Effect After Another Order, And The Game Takes A Step To Begin
        return 'casting'
    elseif activity == nil and not making.isIdle then
        -- Between Two Orders There Is A Step Without Any
        making.isIdle = true

        return 'casting'
    end

    return Finish(use, 'failed', GetReasonOfEnd(activity) or 'ended')
end

-- Goes On With A Use, And Returns How Far It Is, With Why It Has Failed As A Second Value
function casting.Cast(use)
    local making, now = use.making, HoN.GetGameTime()

    if use.state == 'done' or use.state == 'failed' then
        return use.state, use.reason
    elseif use.state == 'casting' then
        return Watch(use, now)
    elseif use.state == nil then
        making.startTime = now + levels.GetDelay(making.act)
        use.state = 'waiting'
    end

    local reason = not use.ability:IsValid() and 'notReady' or shared.FindObstacle(making.context) or FindLoss(use)

    if reason == nil and now < making.startTime then
        return 'waiting'
    end

    reason = reason or Order(use)

    if reason ~= nil then
        return Finish(use, 'failed', reason)
    end

    -- Some Are Used A Second Time While Their Cooldown Runs
    making.hadCooldown, making.charges = shared.GetCooldown(use.ability) > 0, use.ability:GetCharges()
    making.orderedTime, lastUse = now, use
    use.state = 'casting'

    return 'casting'
end

-----------------------------------------------------------------------------
-- How It Is Written Down
-----------------------------------------------------------------------------

local function Round(number)
    return tostring(floor(number + 0.5))
end

-- Returns The Names Of A List In A Fixed Order, Without Changing The List Of Somebody Else
local function List(names)
    local list = { unpack(names) }

    table.sort(list)

    return concat(list, ',')
end

-- Returns Who Is Met, How Likely, In Percent, And What That Takes From It Or Gives It
local function DescribeHit(hit)
    local parts = { hit.typeName, Round(hit.chance * 100) .. '%', hit.movement }
    local disables = {}

    if hit.damage > 0 then
        insert(parts, 'damage=' .. Round(hit.damage))
    end

    if hit.healing > 0 then
        insert(parts, 'healing=' .. Round(hit.healing))
    end

    for disable, duration in pairs(hit.disables) do
        insert(disables, disable .. '=' .. Round(duration))
    end

    if #disables > 0 then
        insert(parts, List(disables))
    end

    if hit.isGuess then
        insert(parts, 'guess')
    end

    return concat(parts, ',')
end

-- Returns A Use With What It Rests On, And How It Went, As One Line For The Journal
function casting.Describe(use)
    local parts, hits = { 'way:' .. use.way .. (use.isOff and ',off' or ''), 'cost:' .. Round(use.cost), 'impact:' .. Round(use.impactTime) }, {}

    if use.position ~= nil then
        insert(parts, 'at:' .. Round(use.position.x) .. ',' .. Round(use.position.y))
    end

    if use.direction ~= nil then
        insert(parts, 'angle:' .. Round(math.deg(math.atan2(use.direction.y, use.direction.x))))
    end

    if use.target ~= nil then
        insert(parts, 'target:' .. use.making.targetName)
    end

    for _, hit in ipairs(use.hits) do
        insert(hits, DescribeHit(hit))
    end

    if #hits > 0 then
        insert(parts, 'hits:' .. concat(hits, ';'))
    end

    insert(parts, use.isNoticed and 'noticed:yes' or 'noticed:no')

    if use.goal ~= nil then
        insert(parts, 'goal:' .. Round(use.goal.x) .. ',' .. Round(use.goal.y))
    end

    if use.summons then
        insert(parts, 'summons:yes')
    end

    if #use.later > 0 then
        insert(parts, 'later:' .. #use.later)
    end

    if #use.unread > 0 then
        insert(parts, 'unread:' .. List(use.unread))
    end

    if #use.doubts > 0 then
        insert(parts, 'doubts:' .. concat(use.doubts, ';'))
    end

    if use.state ~= nil then
        insert(parts, 'state:' .. use.state .. (use.reason ~= nil and ',' .. use.reason or ''))
    end

    return concat(parts, ' ')
end
