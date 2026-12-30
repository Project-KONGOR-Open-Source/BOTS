-- Through Which The Brain Gives Every Order To Its Hero And To Its Other Units, So That Whoever Waits For One To Be Carried Out Can Tell Whether Another Has Come Since

local object = getfenv(0).object

object.orders = {}

local orders, shared = object.orders, object.knowledge.shared

local counts = {}

-- After How Long A Walk That Has Come To Nothing, Such As One To Where Somebody Else Stands, Is Ordered Again, In Milliseconds, Since One Order After Another Would Hold The Unit Up
local repeatingInterval = 500

-- Where Each Unit Was Told To Walk The Last Time, When, And How Many Orders It Had Got By Then
local walks = {}

-- Returns How Many Orders A Unit Has Got So Far, Without Those That Leave It Alone
function orders.GetCount(unit)
    return counts[unit] or 0
end

-- Returns Whether The Order To Use An Ability Or An Item Lets What Its Owner Does Go On, A Channel Included, As The Definition Says With The Modifiers That Hold
function orders.LeavesAlone(ability)
    local function Holds(modifier)
        return modifier.attributes.key ~= nil and ability:HasModifierKey(modifier.attributes.key)
    end

    local attributes = shared.ApplyModifiers(shared.GetDefinition(ability:GetTypeName()), Holds).attributes

    return attributes.frontqueue == 'true' and attributes.noninterrupting == 'true' and attributes.nobreakchannel == 'true'
end

-- Gives An Order By The Function Of The Bot With This Name, And Counts It For Whoever Gets It, Unless It Leaves That Unit Alone
function orders.Give(name, target, ...)
    local isUse = name:find('^OrderAbility') ~= nil or name:find('^OrderItem') ~= nil

    if not isUse or not orders.LeavesAlone(target) then
        local unit = isUse and target:GetOwnerUnit() or target

        counts[unit] = orders.GetCount(unit) + 1
    end

    return object[name](object, target, ...)
end

-- Has A Unit Walk To A Place, Unless It Is Near Enough Already, Or On Its Way There
function orders.Walk(unit, destination)
    local tolerance = object.positioning.tolerance

    if destination == nil or Vector3.Distance2D(unit:GetPosition(), destination) <= tolerance then
        return
    end

    local now, walk, behaviour = HoN.GetGameTime(), walks[unit], unit:GetBehavior()
    local goal = behaviour ~= nil and behaviour:GetType() == 'Move' and behaviour:GetGoalPosition() or nil

    if goal ~= nil and Vector3.Distance2D(goal, destination) <= tolerance then
        return
    elseif walk ~= nil and walk.count == orders.GetCount(unit) and now < walk.time + repeatingInterval and Vector3.Distance2D(walk.destination, destination) <= tolerance then
        return
    end

    orders.Give('OrderPosition', unit, 'Move', destination)
    walks[unit] = { destination = destination, time = now, count = orders.GetCount(unit) }
end
