-- What The Names And The Values In A Script Mean, When Something In It Happens, And How "knowledge.lua" Runs An Event

local object = getfenv(0).object
local shared = object.knowledge.shared
local tests = shared.tests

local Calculate, Copy, IsSame, MakeList, MakeSet, MakeUnknown, MakeValue = shared.Calculate, shared.Copy, shared.IsSame, shared.MakeList, shared.MakeSet, shared.MakeUnknown, shared.MakeValue
local ReadNumbers, Split = shared.ReadNumbers, shared.Split
local GetDefinition = shared.GetDefinition
local AddUnread, user = shared.AddUnread, shared.user

-- How Many Definitions Are Followed From One To The Next
local deepest = 5

-- What Sets Off The Events Which Come From Something Else
local triggers = {
    onattackstart = 'attack', onattack = 'attack', onattackpreimpact = 'attack', onattackpredamage = 'attack', onattackimpact = 'attack',
    onattackdamageevent = 'attack', onattackedstart = 'attacked',
    onattackingpredamage = 'hitting', onattackingdamageevent = 'hitting', onattackingpostimpact = 'hitting',
    onattackedpreimpact = 'hit', onattackedpredamage = 'hit', onattackeddamageevent = 'hit', onattackedpostimpact = 'hit',
    ondamage = 'damage', ondamaged = 'damaged', onkill = 'kill', onindirectkill = 'kill', ondeath = 'death', onkilled = 'death', onunkillabledeath = 'death',
    onframe = 'always', ontimer = 'always', onlearn = 'always', oncreate = 'always', onspawn = 'always'
}

-- Actions That Change Nothing For A Fight: Looks, Sounds, Notes That The Game Takes For Itself, And What Ends Its Own Helpers
local harmless = MakeSet([[
    activatemodifierkey broadcastmessage cancel chatmessage clearproxy clearteamtarget clearvar clientuitrigger changeduration changetimer changetotallifetime
    deactivatemodifierkey delayannouncer delete dropitem forgetattacks getlevel getyaw giveexperience givegold hidechannelbar
    killillusions killtrees lookat pausetimer pausevoiceovers ping play2dsound playanim playeffect playeffectdynamic playsound playtauntsound popup popupmessage
    removecharge replaceinselectionsets resettimer retarget savehealth setattackactioneffect setattackimpacteffect setchannelvolume setdeathanim setgameplaystat
    setgameplaystate setlevel setprojectilebounds setprojectileorbitacceleration setprojectileorbitradius setprojectileorbitspeed setscriptvalue setselectedupgrademodifierkey
    setstr0 setstr1 setuseportraiticon showchannelbar startexpire startfade starttimer stopanim stopeffect stopeffectdynamic unbind updatehealth updatemana upgradeselected
    selectentity pushentitysearch pushentitybyname pushprojectiletarget invalidate toggleoff setattackeffecttype seteffecttype
]])

-- Actions That Only Take Notes For Those Which Follow
local notes = MakeSet([[
    addcharges changeaccumulator distance evaluate foreachproxy getcooldown getrange getremainingcooldown multcharges popentity pushability pushentity pushentityproxy
    random randomfloat setaccumulator setactivemodifierkey setcharges setent0 setent1 setent2 setent3 setparam setpos0 setpos1 setpos2 setpos3 setproxy
    setvar0 setvar1 setvar2 setvar3
]])

local noteActions = MakeSet('setaccumulator changeaccumulator accumulatedamage')
local parameterActions = MakeSet('setparam')

-- The Events That Come First For Anything That Has Them
local beginnings = MakeSet('oninflict onspawn')

-- The Values Of A Match That Are The Same As Long As Nothing Special Goes On, Such As An Attack That Is An Ability Itself, Or One That Has Bounced From Somebody Else
local usualValues = { bounce_count = 0, combat_attackability = 0, combat_negated = 0, dispelled = 0, player_mastery_level = 0, player_restrict_teleport_effect = 0 }

-- A Script Runs With Its "environment": Its Object, Its Source, Its Target, Its Variables, And The Context, Which Says What Has To Happen First; Contexts Are Never Changed, Only Copied

-- Returns The Name By Which A Value Of A Unit, Or Of Another Ability, Is Known To Whoever Reads The Effects
local function GetValueName(owner, name)
    if owner ~= nil and owner.isAbility then
        return 'ability_' .. name
    end

    return (owner ~= nil and owner.role == 'self' and 'source_' or 'target_') .. name
end

-- Returns The Unit Or The Place For Which A Name Stands In A Script, Or Nothing
local function Resolve(name, environment)
    local this = environment.this

    name = (name or ''):lower()

    if name == 'target_position' then
        return environment.places.target_entity
    end

    name = name:gsub('_position$', '_entity')

    if name == 'source_entity' then
        return environment.source
    elseif name == 'target_entity' then
        return environment.target
    elseif name == 'this_entity' or name == 'this_spawner_entity' then
        return this.unit
    elseif name == 'this_owner_entity' then
        return this.owner
    elseif name == 'this_inflictor_entity' or name == 'source_owner_entity' then
        return user
    elseif name == 'stack_entity' then
        local top = environment.stack[#environment.stack]

        return top ~= nil and (top.unit or top) or nil
    elseif name == 'proxy_entity' or name == 'this_proxy_entity' then
        return this.proxies[0]
    elseif name:match('^this_proxy_entity%d$') then
        return this.proxies[tonumber(name:sub(-1))]
    end

    return environment.places[name]
end

-- Returns Whose Enemies And Friends An Action Means, Which Are Those Of The Script's Source Unless It Names Another
local function GetViewer(node, environment)
    return node.attributes.source ~= nil and Resolve(node.attributes.source, environment) or environment.source or user
end

-- Returns The Object Whose Notes An Action Changes, Which Is Its Own Unless It Names Another
local function ResolveObject(name, environment)
    name = (name or 'this_entity'):lower()

    if name == 'this_entity' then
        return environment.this
    elseif name == 'stack_entity' then
        local top = environment.stack[#environment.stack]

        return top ~= nil and top.proxies ~= nil and top or nil
    end

    return nil
end

-- Returns Where Somebody Is
local function GetPlace(unit)
    return unit ~= nil and { role = 'place', around = unit.around, reach = unit.reach, way = unit.way, isRandom = unit.isRandom } or nil
end

local function GetTarget(node, environment)
    local name = node.attributes.target or 'target_entity'
    local target = Resolve(name, environment)

    if target == nil and name ~= 'target_entity' and name ~= '' and not notes[node.name:lower()] then
        AddUnread(node.name:lower())
    end

    return target
end

local function ReadName(name, node, environment)
    local variable = environment.variables[name]

    if variable ~= nil then
        return variable
    elseif name == 'frametime' then
        return Copy(MakeValue(1), { isPerSecond = true })
    elseif name == 'accumulator' or name == 'param' then
        return environment.this[name] or MakeUnknown(name)
    elseif name == 'level' then
        return { known = environment.levels }
    elseif usualValues[name] ~= nil then
        return MakeValue(usualValues[name])
    end

    local prefix, rest = name:match('^(source)_(.+)$')

    if prefix == nil then
        prefix, rest = name:match('^(target)_(.+)$')
    end

    if prefix == nil then
        return MakeUnknown(name)
    end

    local owner = Resolve(node.attributes[prefix] or prefix .. '_entity', environment)

    if rest == 'team' then
        return owner ~= nil and owner.side ~= 'any' and MakeValue(owner.side == 'enemy' and 2 or 1) or MakeUnknown(name)
    end

    return MakeUnknown(GetValueName(owner, rest))
end

local function ReadValue(text, node, environment)
    if text == nil or text == '' then
        return nil
    end

    local parts = Split(text)
    local hasNames = false

    for _, part in ipairs(parts) do
        hasNames = hasNames or tonumber(part) == nil
    end

    if not hasNames then
        return ReadNumbers(text, environment.levels)
    elseif #parts == 1 then
        return ReadName(parts[1]:lower(), node, environment)
    end

    return { known = MakeList(0), unknown = { [text] = false } }
end

-- Returns The Value That An Action Works Out From Two Attributes And An Operation
local function ReadResult(node, environment, first, second, operation)
    local attributes = node.attributes
    local value = ReadValue(attributes[first or 'a'], node, environment)
    local other = ReadValue(attributes[second or 'b'], node, environment)
    local name = attributes[operation or 'op']

    if value == nil then
        value = MakeValue(0)
    end

    return name ~= nil and Calculate(name:lower(), value, other or MakeValue(0)) or value
end

-- Returns The Levels Of Something That Appears, Which Are Those Of The Ability Unless An Attribute Names Others; What Decides Them In A Match Comes Second
local function ReadLevels(text, node, environment)
    local value = ReadValue(text, node, environment)

    if value == nil then
        return environment.levels
    elseif value.unknown ~= nil then
        local names = {}

        for name in pairs(value.unknown) do
            names[name] = false
        end

        return environment.levels, names
    end

    return value.known
end

-- Returns Another Context, In Which The Effects Come Under Other Circumstances
local function Change(context, changes)
    local changed = Copy(context, changes)

    -- FALSE Takes Something Away, Which NIL Cannot Do In A Table
    for name in pairs(changes) do
        changed[name] = changed[name] or nil
    end

    return changed
end

local function Delay(context, delay)
    return delay ~= nil and Change(context, { delay = Calculate('add', context.delay, delay) }) or context
end

-- Returns The Context For Something That Appears, Which Appears As Often As The Script Runs That Makes It
local function Repeat(context)
    if not context.isEachStep then
        return Change(context, { span = false, state = false, stateName = false })
    end

    return Change(context, { span = false, state = false, stateName = false, isEachStep = false, hits = MakeUnknown('hits') })
end

-- Returns The Context For Something That Happens Several Times Each Time When The Context Holds
local function Multiply(context, hits, hitDuration)
    if hits.unknown == nil and IsSame(hits, MakeValue(1)) then
        return context
    elseif context.hits ~= nil then
        return Change(context, { hits = Calculate('mult', context.hits, hits) })
    end

    return Change(context, { hits = hits, hitDuration = hitDuration })
end

-- Returns The Context For What Is Done For Each One Of Those Who Are Met
local function ForEach(context, met)
    if met.role == 'self' or met.role == 'target' or met.targetCount ~= nil and IsSame(met.targetCount, MakeValue(1)) then
        return context
    end

    -- A Part Of Them, Such As The Enemies, Is Still Known By The Same Mark
    met.loop = met.loop or {}

    return Change(context, { loop = met.loop, isInLoops = context.isInLoops or context.loop ~= nil })
end

local function AddCondition(context, condition, chance)
    local isThere = condition ~= nil and chance == nil and (' and ' .. (context.condition or '') .. ' and '):find(' and ' .. condition .. ' and ', 1, true) ~= nil

    if condition == nil or isThere then
        return context
    end

    return Change(context, { condition = context.condition ~= nil and context.condition .. ' and ' .. condition or condition, chance = chance ~= nil and chance.unknown == nil and chance.known or context.chance })
end

-- Returns The Context For What Happens Within A Definition That Is Reached From Here, Or Nothing If It Was Reached On This Way Already And Begins Again, Or If The Way Is Too Long
local function Enter(context, typeName)
    local step = context.path

    while step ~= nil do
        if step.typeName == typeName then
            AddUnread('repetition')

            return nil
        end

        step = step.former
    end

    if context.depth >= deepest then
        AddUnread('depth')

        return nil
    end

    return Change(context, { depth = context.depth + 1, path = { typeName = typeName, former = context.path } })
end

-- Returns Whether One Of These Actions Is Somewhere In A Script
local function HasAction(children, names)
    for _, node in ipairs(children) do
        if names[node.name:lower()] or HasAction(node.children, names) then
            return true
        end
    end

    return false
end

-- Returns Whether Something Is Done Among These Actions That Counts In A Fight
local function HasDeeds(children)
    for _, node in ipairs(children) do
        local name = node.name:lower()

        if not harmless[name] and not notes[name] and name ~= 'else' and tests[name] == nil or HasDeeds(node.children) then
            return true
        end
    end

    return false
end

-- Notes The Events Of A Definition That Nobody Runs, If They Do Something
local function AddUnreadEvents(definition, known)
    for _, name in ipairs(definition.order) do
        if not known[name] and HasDeeds(definition.events[name].children) then
            AddUnread(name)
        end
    end
end

-- Returns Whether Something Changes Its Accumulator After It Has Begun
local function ChangesNotes(definition)
    if definition.changesNotes == nil then
        definition.changesNotes = false

        for name, event in pairs(definition.events) do
            if not beginnings[name] and HasAction(event.children, noteActions) then
                definition.changesNotes = true
            end
        end
    end

    return definition.changesNotes
end

local function MakeEnvironment(this, source, target, place, context, levels)
    return {
        this = this, source = source, target = target, context = context, levels = levels, stack = {}, waiting = {},
        places = { target_entity = place, pos0 = nil },
        variables = { var0 = MakeValue(0), var1 = MakeValue(0), var2 = MakeValue(0), var3 = MakeValue(0), result = MakeValue(0) }
    }
end

-- Runs Whatever Waits Until A Script Is Over, Because The Script Goes On To Change The Objects It Has Made
local function Later(environment, Run)
    table.insert(environment.waiting, Run)
end

local function RunWaiting(environment)
    for _, Run in ipairs(environment.waiting) do
        Run()
    end
end

-- Runs An Event Of A Definition, If It Has One
local function RunEvent(definition, name, this, source, target, place, context, levels)
    local event = definition.events[name]

    if event == nil then
        return
    end

    -- What Something Notes About Itself Later On Is Not Known When Its Other Events Come
    if not beginnings[name] and this.accumulator ~= nil and ChangesNotes(definition) then
        this.accumulator = nil
    end

    -- What It Notes Each Time Is Only Known For The First Time
    if (context.loop or context.isEachStep or context.hits) and this.param ~= nil and this.param.unknown == nil and HasAction(event.children, parameterActions) then
        this.param = { known = this.param.known, unknown = { param = false }, assumed = this.param.known }
    end

    local environment = MakeEnvironment(this, source, target, place or target, context, levels)

    shared.Execute(event.children, environment)
    RunWaiting(environment)
end

-- Runs The Events Of A State, An Ability, Or An Item That Do Not Come By Themselves
local function RunTriggers(definition, this, bearer, context, levels, known)
    for _, name in ipairs(definition.order) do
        local trigger = triggers[name]

        if trigger ~= nil and trigger ~= 'always' then
            local isDeath = trigger == 'death'
            local other = bearer.side == 'enemy' and Copy(user, { role = 'allies', side = 'ally' }) or { role = 'target', side = 'enemy', around = 'target' }
            local inner = isDeath and context.trigger ~= 'always' and Change(AddCondition(context, name), { isByDeath = true }) or Change(context, { trigger = trigger, event = name })

            other.around = bearer.side == 'enemy' and 'target' or other.around
            other.side = bearer.side == 'any' and 'any' or other.side
            RunEvent(definition, name, this, bearer, other, other, Change(inner, { span = false, hits = false, isEachStep = false, loop = false, isInLoops = false }), levels)
        elseif trigger == nil and name:sub(1, 10) == 'onactivate' or name == 'onabilityimpact' then
            RunEvent(definition, name, this, bearer, bearer, bearer, Change(context, { trigger = name:sub(3), span = false, hits = false, isEachStep = false, loop = false, isInLoops = false }), levels)
        elseif trigger == nil and not known[name] and HasDeeds(definition.events[name].children) then
            AddUnread(name)
        end
    end
end

local function HoldsForWalk(this, bearer)
    return function(modifier)
        -- Nothing But The Same Modifier Of Something Else That The Hero Carries Takes Such A One Away
        if modifier.attributes.exclusive == 'true' and (modifier.attributes.condition or '') == '' then
            return true
        end

        local key = modifier.attributes.key or ''
        local condition = (modifier.attributes.condition or ''):lower()

        if condition ~= '' then
            if condition == 'melee' or condition == 'ranged' or condition == 'toggle_active' then
                shared.walk.modifiers['condition ' .. condition] = true

                return shared.walk.keys['condition ' .. condition] == true
            end

            return condition == 'hero' and bearer ~= nil and bearer.role ~= 'unit'
        elseif key ~= '' then
            shared.walk.modifiers[key] = true
        end

        return key ~= '' and (shared.walk.keys[key] == true or this.keys[key] == true)
    end
end

-- Returns The Definition Of Something That Appears Because Of The Ability, With The Object Which Its Scripts See, And The Context In Which They Run
local function Appear(typeName, node, environment, unit, owner)
    local context = Enter(environment.context, typeName)
    local definition = context ~= nil and GetDefinition(typeName)
    local isNew = not shared.walk.appeared[typeName:lower()]

    shared.walk.appeared[typeName:lower()] = true

    if not definition then
        return nil
    end

    local names = definition.tag == 'projectile' and shared.walk.projectiles or definition.tag:match('affector$') and shared.walk.areas or nil

    if isNew and names ~= nil then
        table.insert(names, definition.attributes.name or typeName)
    end

    local proxies = {}

    if node ~= nil and node.attributes.proxy ~= nil then
        proxies[0] = Resolve(node.attributes.proxy, environment)
    end

    local this = { unit = unit, owner = owner, proxies = proxies, keys = {}, accumulator = MakeValue(0), definition = definition }

    if node ~= nil then
        this.param = ReadValue(node.attributes.param, node, environment) or MakeValue(0)
        this.accumulator = ReadValue(node.attributes.accumulator, node, environment) or this.accumulator

        if node.attributes.pushentity == 'true' then
            table.insert(environment.stack, this)
        end
    end

    return definition, this, context
end

shared.AddCondition = AddCondition
shared.AddUnreadEvents = AddUnreadEvents
shared.Appear = Appear
shared.Change = Change
shared.Delay = Delay
shared.ForEach = ForEach
shared.GetPlace = GetPlace
shared.GetTarget = GetTarget
shared.GetValueName = GetValueName
shared.GetViewer = GetViewer
shared.harmless = harmless
shared.HasAction = HasAction
shared.HasDeeds = HasDeeds
shared.HoldsForWalk = HoldsForWalk
shared.Later = Later
shared.MakeEnvironment = MakeEnvironment
shared.Multiply = Multiply
shared.parameterActions = parameterActions
shared.ReadLevels = ReadLevels
shared.ReadResult = ReadResult
shared.ReadValue = ReadValue
shared.Repeat = Repeat
shared.Resolve = Resolve
shared.ResolveObject = ResolveObject
shared.RunEvent = RunEvent
shared.RunTriggers = RunTriggers
shared.RunWaiting = RunWaiting
