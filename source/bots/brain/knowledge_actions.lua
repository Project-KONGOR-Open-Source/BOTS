-- What "knowledge.lua" Makes Of Each Action In A Script

local object = getfenv(0).object
local shared = object.knowledge.shared
local actions = shared.actions

local Calculate, Copy, IsBelowZero, IsZero, MakeList, MakeUnknown, MakeValue = shared.Calculate, shared.Copy, shared.IsBelowZero, shared.IsZero, shared.MakeList, shared.MakeUnknown, shared.MakeValue
local ReadNumbers, ReadTexts = shared.ReadNumbers, shared.ReadTexts
local AddAmount, AddEffect, AddUnread, GetRelation, GetScheme, MakeArea, Put, user = shared.AddAmount, shared.AddEffect, shared.AddUnread, shared.GetRelation, shared.GetScheme, shared.MakeArea, shared.Put, shared.user
local AddCondition, Appear, Change, Delay, ForEach, GetPlace, GetTarget = shared.AddCondition, shared.Appear, shared.Change, shared.Delay, shared.ForEach, shared.GetPlace, shared.GetTarget
local GetViewer, ReadLevels, ReadResult, ReadValue, Resolve, ResolveObject, RunEvent = shared.GetViewer, shared.ReadLevels, shared.ReadResult, shared.ReadValue, shared.Resolve, shared.ResolveObject, shared.RunEvent
local ApplyState = shared.ApplyState
local IsLeftOut, ReadLifetime, SpawnAffector, SpawnLinearAffector, SpawnProjectile, SpawnUnit = shared.IsLeftOut, shared.ReadLifetime, shared.SpawnAffector, shared.SpawnLinearAffector, shared.SpawnProjectile, shared.SpawnUnit
local Execute = shared.Execute

-- The Match Goes On In Steps Of This Length, In Milliseconds
local stepLength = HoN.GetFrameLength()

local function ReadDamageType(text)
    for word in (text or ''):gmatch('%S+') do
        if word == 'Magic' or word == 'Physical' or word == 'SuperiorMagic' or word == 'SuperiorPhysical' then
            return word
        end
    end

    return 'None'
end

local function SetVariable(name)
    return function(node, environment)
        local value = ReadResult(node, environment)

        environment.variables[name] = value
        environment.variables.result = value
    end
end

local function SetPlace(name)
    return function(node, environment)
        local attributes = node.attributes
        local place = Resolve(attributes.entity or attributes.position or 'target_position', environment)

        if place ~= nil and attributes.positionmodifier == 'pointonline' then
            local value = ReadValue(attributes.positionvalue, node, environment)
            local isAhead = place.role == 'self' and value ~= nil and value.unknown == nil and value.known[1] >= 0

            if value ~= nil and value.unknown ~= nil and value.unknown.random ~= nil then
                -- Somewhere Near It
                place = { role = 'place', around = place.around, reach = Calculate('add', { known = value.known }, { known = value.unknown.random }), isRandom = true }
            else
                place = { role = 'place', around = isAhead and 'self' or 'target', way = { length = isAhead and value or shared.walk.forceRange, isAhead = isAhead or nil } }
            end
        end

        environment.places[name] = place ~= nil and (place.role == 'unit' and GetPlace(place) or Copy(place, {})) or nil
    end
end

local function SetUnit(name)
    return function(node, environment)
        environment.places[name] = Resolve(node.attributes.entity or node.attributes.target or 'target_entity', environment)
    end
end

function actions.damage(node, environment)
    local attributes = node.attributes
    local amount = ReadResult(node, environment, 'amount')

    if attributes.amount == nil and attributes.min ~= nil then
        local lowest, highest = ReadValue(attributes.min, node, environment), ReadValue(attributes.max, node, environment) or MakeValue(0)

        amount = Calculate('add', lowest, Calculate('mult', Calculate('sub', highest, lowest), MakeUnknown('random')))
    end

    if not IsBelowZero(amount) then
        AddAmount('damage', GetTarget(node, environment), environment.context, amount, { type = ReadDamageType(attributes.effecttype) })
    end

    environment.variables.result = MakeUnknown('damage_applied')
end

function actions.splashdamage(node, environment)
    local centre = Resolve(node.attributes.center or 'target_position', environment)
    local radius = ReadValue(node.attributes.radius, node, environment)

    if centre ~= nil and radius ~= nil then
        AddAmount('damage', MakeArea(centre, radius, node.attributes.targetscheme, GetViewer(node, environment)), environment.context, ReadResult(node, environment), { type = ReadDamageType(node.attributes.effecttype) })
    end
end

function actions.heal(node, environment)
    local amount = ReadResult(node, environment)

    AddAmount('heal', GetTarget(node, environment), environment.context, amount)
    environment.variables.result = amount
end

function actions.changehealth(node, environment)
    local amount = ReadResult(node, environment)

    if IsBelowZero(amount) then
        AddAmount('damage', GetTarget(node, environment), environment.context, Calculate('mult', amount, MakeValue(-1)), { type = 'None' })
    else
        AddAmount('heal', GetTarget(node, environment), environment.context, amount)
    end

    environment.variables.result = amount
end

function actions.givemana(node, environment)
    local amount = ReadResult(node, environment, 'amount')

    AddAmount('mana', GetTarget(node, environment), environment.context, amount)
    environment.variables.result = amount
end

function actions.takemana(node, environment)
    local amount = ReadResult(node, environment, 'amount')

    AddAmount('mana', GetTarget(node, environment), environment.context, Calculate('mult', amount, MakeValue(-1)))
    environment.variables.result = amount
end

actions.manaburn = actions.takemana

-- Adds To The Damage Of The Attack That Runs The Script
function actions.bonusdamageadd(node, environment)
    AddAmount('damage', environment.target, environment.context, ReadResult(node, environment), { type = 'Physical' })
end

function actions.applystate(node, environment)
    local attributes = node.attributes
    local target = GetTarget(node, environment)
    local levels, unknownLevel = ReadLevels(attributes.statelevel or attributes.level, node, environment)
    local duration = ReadLifetime(node, environment, ReadValue(attributes.duration, node, environment))
    local names = ReadTexts(attributes.name, environment.levels)

    if attributes.istoggle == 'true' then
        duration = nil
    end

    if names[1] ~= '' then
        ApplyState(names[1], target, duration, node, environment, levels, unknownLevel and { unknownLevel = unknownLevel } or nil)
    end

    environment.variables.result = MakeValue(1)
end

-- Reads That The Damage Which Its Unit Takes Or Deals Is Multiplied, As If An Attribute Of A State Said So
local function ScaleDamage(node, environment, scale)
    local context, bearer = environment.context, environment.source
    local isTaken = context.event == 'onattackeddamageevent' or context.event == 'ondamaged'

    if scale == nil or not isTaken and context.event ~= 'onattackingdamageevent' and context.event ~= 'ondamage' then
        AddUnread(node.name:lower())

        return
    end

    local name = isTaken and 'incomingdamagemultiplier' or 'outgoingdamagemultiplier'
    local change = Calculate('sub', scale, MakeValue(1))
    local known = { known = change.known }
    -- The Known Part Says On Which Side It Is, If There Is One
    local isLess = IsBelowZero(IsZero(known) and change or known)
    local effect = { [isLess == isTaken and 'strengthens' or 'weakens'] = { [name] = change.known } }

    if change.unknown ~= nil then
        effect.unknown = { [name] = change.unknown }
    end

    -- It Holds For As Long As The State That Has This Event, Which Can Have Been Set Off By Something Itself
    local given = context.given or { trigger = 'always' }

    Put(effect, 'duration', given.duration)
    AddEffect('state', bearer, Change(context, { trigger = given.trigger or false, within = given.within or false, stateName = given.stateName or false }), effect)
end

function actions.scaledamage(node, environment)
    ScaleDamage(node, environment, ReadValue(node.attributes.scale, node, environment))
end

function actions.changedamage(node, environment)
    local value = ReadValue(node.attributes.b, node, environment)

    -- What Leaves Nothing Of The Damage Is The Same As A Multiplication By Nothing
    ScaleDamage(node, environment, value ~= nil and (node.attributes.op == 'mult' or node.attributes.op == 'min' and IsZero(value)) and value or nil)
end

function actions.setvalue(node, environment)
    local attributes = node.attributes
    local isScale = attributes.name == 'damage_attempted' and attributes.a == 'damage_attempted' and attributes.op == 'mult'

    ScaleDamage(node, environment, isScale and ReadValue(attributes.b, node, environment) or nil)
end

function actions.dispel(node, environment)
    AddEffect('dispel', GetTarget(node, environment), environment.context, { removes = node.attributes.type })
end

function actions.breakchannel(node, environment)
    local target = Resolve(node.attributes.entity or 'target_entity', environment)

    if target ~= nil and target.role ~= 'self' then
        AddEffect('interrupt', target, environment.context)
    end
end

function actions.push(node, environment)
    local attributes = node.attributes
    local context = environment.context
    local force = ReadResult(node, environment, 'force', 'forceb', 'forceop')
    local duration = ReadValue(attributes.duration, node, environment)

    if attributes.frame == 'true' then
        duration = context.span or nil
    end

    local target = GetTarget(node, environment)
    local effect = {}

    if duration ~= nil and not (context.isEachStep and duration.unknown == nil and duration.known[1] <= stepLength) then
        Put(effect, 'duration', duration)
        Put(effect, 'amount', Calculate('div', Calculate('mult', force, duration), MakeValue(1000)))
    else
        Put(effect, 'amount', force)
        effect.isPerSecond = true
    end

    AddEffect(target ~= nil and target.role == 'self' and 'move' or 'push', target, context, effect)
end

function actions.teleport(node, environment)
    local moved = Resolve(node.attributes.source or 'source_entity', environment)

    if moved ~= nil and moved.role == 'unit' then
        local place = Resolve(node.attributes.target, environment)

        if place ~= nil then
            moved.around, moved.reach, moved.isRandom = place.around, place.reach, place.isRandom
        end
    elseif moved == nil or moved.role == 'place' then
        return
    elseif moved.role == 'self' then
        AddEffect('move', moved, environment.context)
    else
        AddEffect('push', moved, environment.context, { amount = MakeList(0), unknown = { amount = { distance = false } } })
    end
end

-- Returns Whose Copy Somebody Gets From This Unit, Or Nothing If Nobody Knows
local function GetCopied(unit)
    if unit ~= nil and unit.role == 'unit' then
        return not unit.isUnknown and 'unit' or nil
    end

    return unit ~= nil and unit.side or nil
end

local function SummonCopies(node, environment)
    local place = GetTarget(node, environment)
    local canAct = node.name:lower() == 'spawnmimic' or node.attributes.inheritactions == 'true'
    local effect = { isIllusion = true, canAct = canAct or nil, copyOf = GetCopied(Resolve(node.attributes.source or 'source_entity', environment)) }

    Put(effect, 'count', ReadValue(node.attributes.count, node, environment) or MakeValue(1))
    Put(effect, 'duration', ReadLifetime(node, environment, ReadValue(node.attributes.lifetime, node, environment)) or { known = MakeList(0), unknown = { removal = false } })
    AddEffect('summon', { role = 'place', around = place ~= nil and place.around or 'self' }, environment.context, effect)
end

actions.spawnillusion = SummonCopies
actions.spawnmimic = SummonCopies
actions.spawnaffector = SpawnAffector
actions.spawnlinearaffector = SpawnLinearAffector

function actions.spawnprojectile(node, environment)
    SpawnProjectile(node, environment)
end

function actions.spawnunit(node, environment)
    SpawnUnit(node, environment)
    environment.variables.result = MakeValue(1)
end

-- Does What Stands Within A Loop To Whoever It Meets
local function RunLoop(node, environment, met)
    local formerContext, formerTarget, formerPlace = environment.context, environment.target, environment.places.target_entity

    environment.context, environment.target, environment.places.target_entity = ForEach(formerContext, met), met, met
    Execute(node.children, environment)
    environment.context, environment.target, environment.places.target_entity = formerContext, formerTarget, formerPlace

    -- Only One Of Them Is Still Known By A Name That The Loop Has Given
    for _, names in ipairs({ environment.this.proxies, environment.places }) do
        for name, unit in pairs(names) do
            if unit == met and met.radius ~= nil and name ~= 'target_entity' then
                names[name] = Copy(met, { targetCount = MakeValue(1), loop = false })
            end
        end
    end
end

function actions.areaofeffect(node, environment)
    local attributes = node.attributes
    local centre = Resolve(attributes.center or 'target_position', environment)
    local radius = ReadValue(attributes.radius, node, environment)
    local count = ReadNumbers(attributes.maxtotalimpacts, environment.levels)

    if centre == nil or radius == nil and attributes.global ~= 'true' then
        return
    end

    local met = MakeArea(centre, radius or MakeValue(math.huge), attributes.targetscheme, GetViewer(node, environment), { targetCount = count ~= nil and not IsZero(count) and count or nil, areaDuration = centre.areaDuration })
    local ignored = attributes.ignore ~= nil and Resolve(attributes.ignore, environment) or nil
    local formerContext = environment.context

    if IsLeftOut(ignored, met) then
        met.isForOthers = true
    elseif ignored ~= nil and met ~= nil and ignored.radius ~= nil and GetRelation(ignored, met) ~= 'enemy' then
        -- Whoever Else Was Met Before Is Not Met Now, And Nobody Knows Who That Is
        environment.context = AddCondition(formerContext, 'is not ' .. attributes.ignore:lower())
    end

    -- Creeps, Trees, And Helpers Are Met As Well; What Is Done To Them Is Left Out, And What They Do To A Hero Needs Them To Be There
    if met == nil then
        environment.context = AddCondition(formerContext, attributes.targetscheme)
        met = { role = 'unit', side = 'enemy', isUnknown = not GetScheme((attributes.targetscheme or ''):lower()).isKnown or nil, around = centre.around, reach = radius, way = centre.way }
    end

    RunLoop(node, environment, met)
    environment.context = formerContext

    -- What It Does Is Read As If It Met Somebody
    environment.variables.result = Copy(MakeUnknown('impacts'), { assumed = MakeList(1) })
end

function actions.lineofeffect(node, environment)
    local attributes = node.attributes
    local start, finish = Resolve(attributes.start or 'source_position', environment), Resolve(attributes['end'] or 'target_position', environment)
    local radius = ReadValue(attributes.radius, node, environment)

    if start == nil or finish == nil or radius == nil then
        AddUnread('lineofeffect')

        return
    end

    local met = MakeArea({ role = 'line', around = start.around, length = finish.way ~= nil and finish.way.length or nil }, radius, attributes.targetscheme, GetViewer(node, environment))

    if met ~= nil then
        RunLoop(node, environment, met)
    end
end

function actions.combatevent(node, environment)
    if node.attributes.basedamage ~= nil then
        AddAmount('damage', GetTarget(node, environment), environment.context, ReadResult(node, environment, 'basedamage', 'basedamageb', 'basedamageop'), { type = ReadDamageType(node.attributes.damagetype or node.attributes.effecttype) })
    end

    local formerTarget = environment.target

    environment.target = GetTarget(node, environment)

    for _, child in ipairs(node.children) do
        if child.name:lower() ~= 'onimpactinvalid' then
            Execute(child.children, environment)
        end
    end

    environment.target = formerTarget
end

-- Notes That A Script Lets A Modifier Hold, Unless A State Or A Projectile Only Changes Itself; Nobody Can See That, Or How Long It Goes On
function actions.activatemodifierkey(node, environment)
    local changed = ResolveObject(node.attributes.entity, environment)
    local key = node.attributes.name or ''

    if key ~= '' and (changed == nil or changed.isAbility) then
        shared.walk.brings[key] = math.huge
    end
end

function actions.setactivemodifierkey(node, environment)
    local changed = ResolveObject(node.attributes.entity, environment)
    local key = node.attributes.name or ''

    actions.activatemodifierkey(node, environment)
    shared.walk.isSwitch = true

    -- A Modifier That Is Only Set When Something Holds Which A Match Decides Is Left To "GetEffects"
    if changed ~= nil and not environment.isUncertain then
        changed.keys = { [key] = key ~= '' or nil }
    end
end

function actions.setproxy(node, environment)
    local changed = ResolveObject(node.attributes.entity, environment)

    if changed ~= nil then
        changed.proxies[tonumber(node.attributes.index) or 0] = GetTarget(node, environment)
    end
end

function actions.pushability(node, environment)
    table.insert(environment.stack, { proxies = {}, keys = {}, role = 'place', around = 'self', isAbility = true, name = node.attributes.name })
end

function actions.pushentity(node, environment)
    local pushed = Resolve(node.attributes.entity or node.attributes.target, environment)

    table.insert(environment.stack, pushed or { role = 'place', around = 'target' })
end

function actions.pushentityproxy(_, environment)
    table.insert(environment.stack, { role = 'place', around = 'target' })
end

function actions.popentity(_, environment)
    table.remove(environment.stack)
end

local function SetNote(name)
    return function(node, environment)
        local changed = ResolveObject(node.attributes.entity or node.attributes.target, environment)
        local value = node.attributes.value ~= nil and ReadResult(node, environment, 'value', 'valueb', 'valueop') or ReadResult(node, environment)

        if changed ~= nil then
            changed[name] = value
        end

        environment.variables.result = value
    end
end

actions.setaccumulator = SetNote('accumulator')
actions.setparam = SetNote('param')

function actions.changeaccumulator(node, environment)
    local changed = ResolveObject(node.attributes.entity, environment)

    if changed ~= nil then
        changed.accumulator = nil
    end
end

actions.accumulatedamage = actions.changeaccumulator

for index = 0, 3 do
    actions['setvar' .. index] = SetVariable('var' .. index)
    actions['setpos' .. index] = SetPlace('pos' .. index)
    actions['setent' .. index] = SetUnit('ent' .. index)
end

actions.evaluate = SetVariable('result')
actions.pushstack = actions.evaluate

-- What Takes A State Away Again Is Remembered, With The Script That Does It
function actions.expirestate(node, environment)
    table.insert(shared.walk.endings, { name = node.attributes.name or '', environment = environment })
end

-- A State Can Also End Itself
function actions.expire(node, environment)
    local ended = ResolveObject(node.attributes.entity or node.attributes.target, environment)

    if ended ~= nil and ended.definition ~= nil then
        table.insert(shared.walk.endings, { name = ended.definition.name, environment = environment })
    end
end

-- One That Is Not Its Usual Cooldown Keeps It From Being Used, Whoever Brings That About
function actions.startcooldown(node, environment)
    if node.attributes.duration ~= nil and environment.context.trigger ~= nil and environment.context.trigger ~= 'always' then
        AddUnread('startcooldown')
    end
end

-- Whatever Is Not Named Here Can Be Anything That The Hero Has, And What Has Made A State Or A Projectile Is The Ability Itself
local function ShortenCooldown(node, environment)
    local name = (node.attributes.entity or 'this_entity'):lower()
    local shortened = 'any'

    if name == 'stack_entity' then
        local top = environment.stack[#environment.stack]

        shortened = top ~= nil and top.isAbility and top.name or shortened
    elseif name:sub(1, 5) == 'this_' then
        shortened = shared.walk.typeName
    end

    shared.walk.shortens[shortened] = true
    AddUnread(node.name:lower())
end

actions.reducecooldown = ShortenCooldown
actions.resetcooldown = ShortenCooldown

local function ShortenAllCooldowns(node, environment)
    -- What A State Does For Whoever Has Brought It, The Reading Of The Ability Tells
    if environment.isForBearer and (node.attributes.target or ''):lower() == 'source_entity' then
        return
    end

    shared.walk.shortens.any = true
    AddUnread(node.name:lower())
end

actions.refreshabilities = ShortenAllCooldowns
actions.refreshinventoryitems = ShortenAllCooldowns

function actions.random(node, environment)
    local lowest, highest = ReadValue(node.attributes.min, node, environment) or MakeValue(0), ReadValue(node.attributes.max, node, environment) or MakeValue(1)

    environment.variables.result = Calculate('add', lowest, Calculate('mult', Calculate('sub', highest, lowest), MakeUnknown('random')))
end

actions.randomfloat = actions.random

function actions.getrange(_, environment)
    environment.variables.result = shared.walk.range or MakeValue(0)
end

-- The Target Is At Most As Far Away As The Ability Reaches
function actions.distance(_, environment)
    local hasArrived = environment.context.hasArrived

    environment.variables.result = Copy(MakeUnknown('distance'), { assumed = hasArrived and MakeList(0) or shared.walk.range ~= nil and shared.walk.range.known or nil, isAtMost = not hasArrived or nil })
end

-- Whoever Is Hit Takes Nothing From That Hit
function actions.negate(node, environment)
    if environment.context.trigger == 'hit' and environment.source ~= nil then
        AddEffect('block', environment.source, environment.context)
    else
        AddUnread('negate')
    end

    Execute(node.children, environment)
end

function actions.disjoint(node, environment)
    local target = GetTarget(node, environment)

    -- Only An Ally Has Projectiles To Fear
    if target ~= nil and (target.role == 'self' or target.side == 'ally') then
        AddEffect('disjoint', target, environment.context)
    end
end

function actions.attack(node, environment)
    local attacker = Resolve(node.attributes.source or 'source_entity', environment)

    if attacker == user then
        AddAmount('damage', GetTarget(node, environment), environment.context, MakeUnknown('source_attackdamage'), { type = 'Physical' })
    end
end

-- Whoever Is Bound To Something Goes Where It Goes
function actions.bind(node, environment)
    local target = GetTarget(node, environment)

    if target ~= nil and target.role == 'self' then
        AddEffect('move', target, environment.context)
    else
        AddEffect('push', target, environment.context, { amount = MakeList(0), unknown = { amount = { distance = false } } })
    end
end

local function SetUnknownResult(name)
    return function(_, environment)
        environment.variables.result = MakeUnknown(name)
    end
end

actions.calculatedamage = SetUnknownResult('damage_applied')
actions.getcooldown = SetUnknownResult('cooldown')
actions.getremainingcooldown = SetUnknownResult('cooldown')
actions.addcharges = SetUnknownResult('charges')
actions.setcharges = SetUnknownResult('charges')
actions.multcharges = SetUnknownResult('charges')
actions.getscriptvalue = SetUnknownResult('script_value')

-- What Is Made For The Ability Can Go Away Without A Word, But Not A Hero
function actions.kill(node, environment)
    local target = GetTarget(node, environment)

    if target ~= nil and target.proxies == nil and target.typeName == nil and target.role ~= 'place' and target ~= environment.this.proxies[0] then
        AddUnread('kill')
    end
end

-- The Hero Runs To The Target Before Something Happens
local function RunOrder(node, environment)
    local typeName = node.attributes.ordername
    local target = GetTarget(node, environment)
    local definition, this, context = Appear(typeName, node, environment, target, user)

    if not definition then
        return
    end

    local arrived = Change(Delay(context, { known = MakeList(0), unknown = { arrival = false } }), { hasArrived = true })

    AddEffect('move', user, context)
    RunEvent(definition, 'onbegin', this, user, target, target, context, environment.levels)
    RunEvent(definition, 'oncomplete', this, user, target, target, arrived, environment.levels)
    RunEvent(definition, 'onframe', this, user, target, target, arrived, environment.levels)
end

-- Orders To Its Own Units Belong To How An Ability Works
function actions.order(node, environment)
    local ordered = Resolve(node.attributes.source or 'source_entity', environment)

    if ordered == user and node.attributes.command == 'event' then
        RunOrder(node, environment)
    elseif ordered ~= nil and (ordered.role == 'target' or ordered.role == 'area' or ordered.role == 'line') then
        AddUnread('order')
    end
end

local function RunChildren(node, environment)
    Execute(node.children, environment)
end

actions.foreachproxy = RunChildren
actions.addattackimpactactions = RunChildren
actions.addattackpreimpactactions = RunChildren
actions['while'] = RunChildren
