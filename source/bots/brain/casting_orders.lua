-- Carries Out Uses: Gives The Order Once, Watches What Becomes Of It, And Has The Hero Stop As Soon As Nobody Is Left For Whom It Was Meant, Or Nothing Comes Of It

-- "Cast" Is Called In Every Frame With The Same Use, Until It Says That It Is Over:
--     "waiting"       The Bot Needs A Moment Longer, As Its Level Demands
--     "casting"       The Order Was Given, And The Hero Turns, Winds Up, Or Channels
--     "done"          The Use Has Taken Effect, And Whatever Had To Be Channelled Has Been
--     "failed"        Nothing Comes Of It, Or Not All, And The Hero Does No More For It; The Second Value Says Why
--
-- Why A Use Fails Is One Of These:
--     "dead", "forced", "stunned", "silenced", "perplexed", "noMana", "notReady"
--                     What Keeps The Hero From It; "forced" Means That It Has To Attack Or Walk And Takes No Such Order, As Under A Taunt
--     "targetDead", "targetUnseen", "targetIsCopy", "targetImmune", "outOfRange"
--                     What Has Become Of The Target, Or Of The Last One Of Those Whom A Use At A Place Was Meant For, Or That The Place Is Too Far Away Now
--     "noAim"         There Is No Place Any More At Which The Order Could Be Given
--     "otherOrder"    The Hero Was Told To Do Something Else In Between, Which Goes On
--     "neverBegun"    The Hero Has Not Begun With It In All The Time That It Can Have Needed To Turn, Or To End What It Was Winding Up Before
--     "channelEnded"  It Has Taken Effect, But The Hero Has Stopped Channelling Before The End
--     "ended"         The Game Has Ended It, And Nothing That The Bot Sees Tells Why
--
-- The Use Keeps Both Answers In "state" And "reason", So That "Describe" Can Tell Them Later
-- Whoever Gives Up A Use Before Its End Has To Order Something Else Through "orders.lua", And Only The Order "Stop" Before It Ends A Wind-Up At Once
-- The Bot Goes On With What It Channels When Those Whom It Was Meant For Are Gone, Because Stopping Would Be A Decision Of Its Own

local object = getfenv(0).object
local casting = object.casting
local shared = casting.shared
local levels, orders = object.levels, object.orders

local stepLength = object.attack.stepLength

local concat, insert = table.concat, table.insert
local floor, max, min = math.floor, math.max, math.min

-- What A Hero Does By Itself Once It Has No Order
local idleTypes = { Aggro = true, Guard = true }

-- How Far From The Hero The Direction Of A Push Is Given, In Game Units
local shortestDelta = 100

-- How Much Longer Than It Needs To Turn And To Wind Up The Hero Has For A Use, In Milliseconds
local patience = 1000

-- How Long A Use Waits At Most For What The Hero Was Winding Up Before It, In Milliseconds, Which Is Far Longer Than Any Wind-Up That Comes To An End
local longestWait = 10000

-----------------------------------------------------------------------------
-- What Can Go Wrong
-----------------------------------------------------------------------------

-- Returns What Keeps A Hero From Using An Ability Or An Item Right Now, If Anything Does
function shared.FindObstacle(context)
    local user, ability = context.user, context.ability

    if not user:IsAlive() then
        return 'dead'
    end

    local behaviour = user:GetBehavior()

    if behaviour ~= nil and behaviour:IsValid() and behaviour:IsForced() and not context.ignoresForce then
        return 'forced'
    elseif user:IsStunned() and not ability:GetNoStun() then
        return 'stunned'
    elseif not context.isItem and user:IsSilenced() and ability:IsDisabled() then
        return 'silenced'
    elseif context.isItem and user:IsPerplexed() and not ability:GetNoPerplex() then
        return 'perplexed'
    elseif not ability:CanActivate() then
        -- The Game Knows What It Costs Now, Which Can Be Less Than Its Definition Says
        return shared.GetCooldown(ability) <= 0 and user:GetMana() < ability:GetManaCost() and 'noMana' or 'notReady'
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

-- Returns Whether The Target Of A Use, Or Its Place, Is Farther Away Than The Hero Can Reach, So That It Would Walk There
local function IsOutOfRange(use, isWindingUp)
    local target, context = use.target, use.making.context

    if target == context.user or context.reachesAll then
        return false
    elseif target ~= nil then
        return shared.GetWayOutOfRange(context, target:GetPosition(), target:GetBoundsRadius()) > (isWindingUp and context.rangeBuffer or 0)
    end

    -- Once It Winds Up, What Is Used At A Place Gets There From Anywhere
    return use.position ~= nil and not isWindingUp and not context.reachesAnyPlace and shared.GetWayOutOfRange(context, use.position) > 0
end

-----------------------------------------------------------------------------
-- The Order
-----------------------------------------------------------------------------

-- Returns The Place Beside The One That The Bot Aims At, At Which It Points Instead Because Of The Error Of Its Level
local function Blur(context, act, x, y)
    local distanceError = levels.GetDistanceError('use', act)

    -- Where The Match Server Would Refuse The Order, Half Of The Error Has To Do
    for _, part in ipairs({ 1, 0.5 }) do
        local blurredX, blurredY = shared.PullIntoRange(context, x + distanceError.x * part, y + distanceError.y * part)

        if shared.CanAimAt(context, blurredX, blurredY) then
            return blurredX, blurredY
        end
    end

    return x, y
end

local function Give(context, name, ...)
    orders.Give((context.isItem and 'OrderItem' or 'OrderAbility') .. name, context.ability, ...)
end

-- Aims Anew, Since Everybody Has Moved Since The Use Was Found, And Gives The Order; Returns Why It Cannot, If That Is So
local function Order(use)
    local making = use.making
    local context, way = making.context, use.way

    shared.Refresh(context)

    if way == 'self' or way == 'toggle' then
        Give(context, '')
    elseif way == 'unit' or way == 'unitAndLine' then
        if IsOutOfRange(use, false) then
            return 'outOfRange'
        elseif way == 'unit' then
            Give(context, 'Entity', use.target)
        else
            local directionX, directionY, length = making.Aim(context)

            if directionX == nil then
                return 'noAim'
            end

            use.direction = Vector3.Create(directionX, directionY)
            Give(context, 'EntityVector', use.target, use.direction * max(length, shortestDelta) + levels.GetDistanceError('use', making.act))
        end
    else
        local x, y, directionX, directionY, length = making.Aim(context)

        if x == nil then
            return 'noAim'
        end

        x, y = Blur(context, making.act, x, y)
        use.position = Vector3.Create(x, y)

        if way == 'position' then
            Give(context, 'Position', use.position)
        else
            use.direction = Vector3.Create(directionX, directionY)
            Give(context, 'Vector', use.position, use.position + use.direction * length)
        end
    end
end

-----------------------------------------------------------------------------
-- What Becomes Of It
-----------------------------------------------------------------------------

local function Finish(use, state, reason)
    levels.Forget('use', use.making.act)
    use.state, use.reason = state, reason

    return state, reason
end

-- Returns Whether The Hero Has Got Another Order Since That For A Use, From Which On Nothing That It Does Has To Be This Use
local function IsReplaced(use)
    return orders.GetCount(use.making.context.user) ~= use.making.order
end

-- Returns Whether The Hero Channels This Very Use: Every Order That Counts Breaks Off What Was Channelled Before, But The Next Channel Can Follow Without A Step Between
-- If The Hero Was Still Busy With An Earlier Use At The Order, It May Channel That One Now, Which Shows By The Order For This One Still Standing First Without Being Channelled
local function IsChannelling(use)
    local context = use.making.context
    local user = context.user

    if not context.isChannelled or IsReplaced(use) or not user:IsAlive() or not user:IsChanneling() then
        return false
    end

    local behaviour = use.making.followsAnother and user:GetBehavior() or nil

    return behaviour == nil or not behaviour:IsValid() or behaviour:GetType() ~= 'Ability' or behaviour:IsChanneling()
end

-- Returns Whether A Use That Was Ordered Has Taken Effect, Which The Game Tells With An Event; If Something Blocks It, Only What It Has Cost Shows That It Is Over, And So It Does If The Effect Waits For The End Of The Channelling
-- After Another Order, A Cooldown Of A Type That Several Can Share May Come From Something Else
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

    local isOwnCooldown = not IsReplaced(use) or (shared.GetDefinition(context.typeName).attributes.cooldowntype or '') == ''

    return isChannelling and not context.isDeferred or isOwnCooldown and not use.making.hadCooldown and shared.GetCooldown(ability) > 0 or ability:GetCharges() < use.making.charges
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
local function GetReasonOfEnd(use, activity)
    return (IsReplaced(use) or activity ~= nil and activity ~= 'Ability' and not idleTypes[activity]) and 'otherOrder' or nil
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
local function WatchChannel(use, isChannelling, now)
    local making = use.making
    local context, user = making.context, making.context.user

    if not context.isChannelled or context.isDeferred then
        return Finish(use, 'done')
    elseif isChannelling or user:IsAlive() and not IsReplaced(use) and now - making.effectTime <= stepLength then
        return 'casting'
    elseif IsChannelComplete(use, now) then
        return Finish(use, 'done')
    end

    local reason = not user:IsAlive() and 'dead' or user:IsStunned() and 'stunned' or user:IsSilenced() and 'silenced' or nil

    return Finish(use, 'failed', reason or GetReasonOfEnd(use, GetActivity(user)) or 'channelEnded')
end

-- Follows A Use That Was Ordered Until It Is Over
local function Watch(use, now)
    local making = use.making
    local context = making.context
    local user = context.user
    local activity, isWindingUp, isTooLate = nil, false, false

    if user:IsAlive() then
        activity, isWindingUp, isTooLate = GetActivity(user)
    end

    if making.waits then
        -- What The Hero Was Winding Up Before The Order Takes Effect At The End Of That, And May Begin A Cooldown That Both Share
        if not making.wasTooLate and use.ability:IsValid() then
            making.hadCooldown = shared.GetCooldown(use.ability) > 0
        end

        -- The Game Only Begins With This Use When The Hero Is Through With That
        making.waits = isTooLate or isWindingUp and not making.wasTooLate
        making.wasTooLate = isTooLate
    end

    local isChannelling = IsChannelling(use)

    if making.effectTime == nil and HasTakenEffect(use, isChannelling) then
        making.effectTime = now
    end

    -- Once It Is Under Way, Nothing That The Hero Did Before Goes On Any More
    if isChannelling or making.effectTime ~= nil then
        making.waits, making.followsAnother = false, false
    end

    if making.effectTime ~= nil then
        return WatchChannel(use, IsChannelling(use), now)
    end

    local obstacle = shared.FindObstacle(context)

    if IsReplaced(use) or obstacle == 'forced' then
        -- A Wind-Up, Of Which The Turn Is A Part, Goes On After Another Order And Still Takes Effect; What The Hero Winds Up Later Is Something Else
        if isWindingUp and now <= making.latestTime - patience + stepLength then
            return 'casting'
        end

        return Finish(use, 'failed', obstacle == 'forced' and obstacle or not user:IsAlive() and 'dead' or 'otherOrder')
    end

    local isRunning, isOwnWindUp = activity == 'Ability', isWindingUp and not making.waits

    making.hasBegun = making.hasBegun or isOwnWindUp or isChannelling

    if making.waits then
        making.earliestTime, making.latestTime = now, min(making.latestTime + stepLength, making.startTime + longestWait)
    elseif isChannelling then
        making.latestTime = now + patience
    end

    local reason = obstacle or FindLoss(use) or not isChannelling and IsOutOfRange(use, isOwnWindUp) and 'outOfRange' or nil

    if reason == nil and now > making.latestTime then
        reason = making.hasBegun and 'ended' or 'neverBegun'
    end

    if reason ~= nil then
        -- The Hero Would Try Again After A Stun, Run After Its Target, Or Go On Until The Moment Of The Effect, But Beside A Use That Leaves It Alone, It Can Be Busy With An Earlier Order
        if not making.leavesAlone and (isRunning or isWindingUp) then
            -- An Order To Hold Only Takes Back What Has Not Begun, And Lets An Earlier Wind-Up Go On, Unless That Has No End
            orders.Give('Order', user, making.waits and reason ~= 'neverBegun' and 'Hold' or 'Stop')
        end

        return Finish(use, 'failed', reason)
    elseif isChannelling or not isTooLate and (isRunning or isWindingUp) or now - making.earliestTime <= stepLength then
        -- The Game Takes A Step To Begin
        return 'casting'
    end

    return Finish(use, 'failed', GetReasonOfEnd(use, activity) or 'ended')
end

-- Returns The Latest Time At Which A Use That Is Ordered Now Can Take Effect Or Begin To Be Channelled, After Which Nothing Comes Of It Any More
local function GetLatestTime(use, now)
    local context, place = use.making.context, use.target ~= nil and use.target:GetPosition() or use.position
    local turningSteps = context.turns and place ~= nil and context.CountTurningSteps(place.x, place.y) or 0

    return now + (turningSteps + context.castSteps) * stepLength + patience
end

-- Goes On With A Use, And Returns How Far It Is, With Why It Has Failed As A Second Value
function casting.Cast(use)
    local making, now = use.making, HoN.GetGameTime()

    if use.state == 'done' or use.state == 'failed' then
        return use.state, use.reason
    elseif use.state == 'casting' then
        return Watch(use, now)
    elseif use.state == nil then
        making.startTime = now + levels.GetDelay('use', making.act)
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
    making.order, making.earliestTime, making.latestTime = orders.GetCount(making.context.user), now, GetLatestTime(use, now)
    making.leavesAlone = orders.LeavesAlone(use.ability)

    local _, isWindingUp, isTooLate = GetActivity(making.context.user)

    making.waits, making.wasTooLate = isWindingUp or isTooLate, isTooLate
    making.followsAnother = making.waits
    use.state = 'casting'

    return 'casting'
end

-----------------------------------------------------------------------------
-- How It Is Written Down
-----------------------------------------------------------------------------

local function Round(number)
    return tostring(floor(number + 0.5))
end

-- Returns The Texts Of A List In A Fixed Order, Without Changing The List Of Somebody Else; A Blank Would End The Field
local function List(texts)
    local list = { unpack(texts) }

    table.sort(list)

    return (concat(list, ';'):gsub('%s+', '_'))
end

-- Returns Who Is Met, How Likely, In Percent, And What That Takes From It Or Gives It; Values That Are Missing At The End Leave No Commas, And Nobody Is A Guess And Harmed At Once
local function DescribeHit(hit)
    local values = { hit.typeName, Round(hit.chance * 100), hit.movement, hit.damage > 0 and Round(hit.damage) or '', hit.healing > 0 and Round(hit.healing) or '', hit.isGuess and 'guess' or hit.isHarmed and 'harmed' or '' }

    return (concat(values, ','):gsub(',+$', ''))
end

-- Returns A Use With What It Rests On, And How It Went, As One Line For The Journal
function casting.Describe(use)
    local parts, hits = { 'way:' .. use.way .. (use.isOff and ',off' or ''), 'cost:' .. Round(use.cost), 'impact:' .. Round(use.impactTime) }, {}
    local disabled = {}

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

        for disable, duration in pairs(hit.disables) do
            insert(disabled, hit.typeName .. ',' .. disable .. ',' .. Round(duration))
        end
    end

    if #hits > 0 then
        insert(parts, 'hits:' .. concat(hits, ';'))
    end

    if #disabled > 0 then
        insert(parts, 'disabled:' .. List(disabled))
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
