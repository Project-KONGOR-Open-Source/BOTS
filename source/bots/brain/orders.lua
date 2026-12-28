-- Through Which The Brain Gives Every Order To Its Hero, So That Whoever Waits For One To Be Carried Out Can Tell Whether Another Has Come Since

local object = getfenv(0).object

object.orders = { count = 0 }

local orders, shared = object.orders, object.knowledge.shared

-- Returns Whether The Order To Use An Ability Or An Item Lets What The Hero Does Go On, A Channel Included, As The Definition Says With The Modifiers That Hold
function orders.LeavesAlone(ability)
    local function Holds(modifier)
        return modifier.attributes.key ~= nil and ability:HasModifierKey(modifier.attributes.key)
    end

    local attributes = shared.ApplyModifiers(shared.GetDefinition(ability:GetTypeName()), Holds).attributes

    return attributes.frontqueue == 'true' and attributes.noninterrupting == 'true' and attributes.nobreakchannel == 'true'
end

-- Gives An Order By The Function Of The Bot With This Name, And Counts It In "count" Unless It Leaves The Hero Alone
function orders.Give(name, target, ...)
    local isUse = name:find('^OrderAbility') ~= nil or name:find('^OrderItem') ~= nil

    if not isUse or not orders.LeavesAlone(target) then
        orders.count = orders.count + 1
    end

    return object[name](object, target, ...)
end
