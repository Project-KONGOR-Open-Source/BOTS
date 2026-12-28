-- Through Which The Brain Gives Every Order To Its Hero, So That Whoever Waits For One To Be Carried Out Can Tell Whether Another Has Come Since

local object = getfenv(0).object

object.orders = { count = 0 }

local orders = object.orders

-- Gives An Order By The Function Of The Bot With This Name, And Counts It In "count"; A Switch Does Not Count, Because It Leaves Alone What The Hero Does
function orders.Give(name, target, ...)
    if name ~= 'OrderAbility' and name ~= 'OrderItem' or object.knowledge.GetUse(target) ~= 'toggle' then
        orders.count = orders.count + 1
    end

    return object[name](object, target, ...)
end
