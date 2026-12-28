-- How "knowledge.lua" Reads A Whole Ability Or Item

local object = getfenv(0).object
local shared = object.knowledge.shared

local Copy, IsAlike, MakeSet, MakeUnknown, MakeValue, ReadNumbers, ReadOrNothing = shared.Copy, shared.IsAlike, shared.MakeSet, shared.MakeUnknown, shared.MakeValue, shared.ReadNumbers, shared.ReadOrNothing
local ReadTexts = shared.ReadTexts
local ApplyModifiers, GetDefinition = shared.ApplyModifiers, shared.GetDefinition
local AddAmount, AddEffect, AddUnread, GetScheme, MakeArea, ReadChanges, user = shared.AddAmount, shared.AddEffect, shared.AddUnread, shared.GetScheme, shared.MakeArea, shared.ReadChanges, shared.user
local AddCondition, Change, Delay, HoldsForWalk, MakeEnvironment, RunEvent, RunTriggers = shared.AddCondition, shared.Change, shared.Delay, shared.HoldsForWalk, shared.MakeEnvironment, shared.RunEvent, shared.RunTriggers
local RunWaiting = shared.RunWaiting
local ApplyAuras = shared.ApplyAuras
local NoteAside = shared.NoteAside
local SpawnProjectile = shared.SpawnProjectile

local uses = {
    target_entity = 'unit', attack = 'unit', target_dual = 'unit', target_dual_position = 'unit',
    target_position = 'position', target_cursor = 'position',
    target_vector = 'line',
    target_entity_vector = 'unitAndLine',
    no_target = 'self', target_self = 'self', self_position = 'self', facing = 'self', global = 'self',
    toggle = 'toggle', attack_toggle = 'toggle',
    passive = 'passive'
}

-- The Events Of An Ability Or An Item That Are Run One By One
local toolEvents = MakeSet('onstart onaction onpreimpact onimpact oncomplete ontoggleon onchannelstart onchannelframe onchannelend onspawn')

-- Marks The Amounts Of A State That Is Given Several Times, Although Whoever Is In It Already Gets Less Of Them, Or Nothing
local function MarkRepeated(effects, origins)
    for index, effect in ipairs(effects) do
        local canRepeat = effect.amount == nil or effect.state == nil or origins[effect].state.canRepeat

        for former = 1, canRepeat and 0 or index - 1 do
            local other = effects[former]

            if other.state == effect.state and other.kind == effect.kind and IsAlike(other.amount, effect.amount) and IsAlike(other.duration, effect.duration) then
                effect.isAgain = true
            end
        end
    end
end

-- Returns Whether Something Ends A State Early; A Script Often Clears Away What Was There Before It Puts Something New There
local function IsEndedBy(state, ending)
    return state ~= nil and state.name:lower() == ending.name:lower() and state.environment ~= ending.environment
end

-- Notes That A Known Time Is Only The Longest
local function NoteRemoval(effect, field)
    effect.unknown = effect.unknown or {}
    effect.unknown[field] = effect.unknown[field] or { removal = false }
end

-- Marks The Times Which Another Script Of The Ability Ends Early
local function MarkRemovals(walk)
    for _, ending in ipairs(walk.endings) do
        local isFromBefore = ending.environment.context.trigger == nil and not walk.appeared[ending.name:lower()]
        local ended = isFromBefore and GetDefinition(ending.name)

        -- What A State From An Earlier Use Does When It Ends Is Not Followed
        if ended and ended.events.onexpired ~= nil then
            AddUnread('expirestate')
        end

        for effect, origin in pairs(walk.origins) do
            if IsEndedBy(origin.state, ending) and effect.duration ~= nil then
                NoteRemoval(effect, 'duration')
            end

            if IsEndedBy(origin.former, ending) then
                NoteRemoval(effect, 'delay')
            end

            if IsEndedBy(origin.giver, ending) and effect.within ~= nil then
                NoteRemoval(effect, 'within')
            end
        end
    end
end

-- Returns A Reading With What The API Knows Of An Ability Too, Some Of Which Its Scripts Ask For
local function MakeReading(walk, attributes, levels)
    -- Some Have Another Use At Their First Level, Which Stands For Not Being Learned Yet
    local actionTypes = ReadTexts(attributes.actiontype:lower(), levels)

    walk.range = ReadOrNothing(attributes.range, levels)
    walk.channelTime = attributes.ischanneling == 'true' and ReadNumbers(attributes.channeltime, levels) or nil
    walk.forceRange = ReadOrNothing(attributes.forcerange, levels)

    local reading = {
        use = uses[actionTypes[walk.levels]] or 'passive', actionTypes = actionTypes,
        targets = attributes.targetscheme ~= nil and attributes.targetscheme ~= '' and attributes.targetscheme:lower() or nil,
        levels = walk.levels, effects = walk.effects, unread = walk.unread, modifiers = walk.modifiers, proxies = {}, projectiles = walk.projectiles, areas = walk.areas, shortens = walk.shortens, brings = walk.brings,
        range = walk.range ~= nil and walk.range.known or nil,
        channelTime = walk.channelTime ~= nil and walk.channelTime.known or nil,
        ignoresCooldown = attributes.ignorecooldown == 'true' or nil
    }

    for field, name in pairs({ cooldown = 'cooldowntime', manaCost = 'manacost', castTime = 'casttime', castActionTime = 'castactiontime', requiredLevel = 'requiredlevel' }) do
        local value = ReadNumbers(attributes[name], levels)

        reading[field] = value ~= nil and value.known or nil
    end

    return reading
end

-- Returns Whom An Ability Is Used On, Or Nothing If That Is Only A Place, And The Place
local function GetUsedOn(reading, actionType)
    if reading.use == 'position' or reading.use == 'line' or actionType == 'facing' then
        -- One That Goes Off Straight Ahead Does So As If The Hero Had Chosen A Position There
        return nil, { role = 'place', around = 'target' }
    end

    local target = user

    if actionType == 'attack_toggle' then
        target = { role = 'target', around = 'target', side = 'enemy' }
    elseif actionType == 'global' then
        target = MakeArea(user, MakeValue(math.huge), reading.targets, user)
    elseif reading.use == 'unit' or reading.use == 'unitAndLine' then
        local side = GetScheme(reading.targets or 'all')

        target = { role = 'target', around = 'target', side = side.enemy and (side.ally and 'any' or 'enemy') or 'ally', canBeSelf = side.self }

        if not side.enemy and not side.ally then
            target = side.self and user or { role = 'unit', side = 'enemy', isUnknown = not side.isKnown or nil, around = 'target' }
        end
    end

    return target, target
end

-- Runs The Events That Come From The Use
local function RunUse(changed, this, reading, start, levels)
    local attributes = changed.attributes
    local actionType = reading.actionTypes[reading.levels]
    local target, place = GetUsedOn(reading, actionType)
    local using = actionType == 'attack_toggle' and Change(start, { trigger = 'attack' }) or start
    local isChannelling, channelTime = attributes.ischanneling == 'true', start.channelTime
    local impact = using

    RunEvent(changed, 'onstart', this, user, target, place, using, levels)
    RunEvent(changed, 'onaction', this, user, target, place, using, levels)

    if isChannelling and attributes.deferchannelimpact == 'true' then
        impact = Delay(impact, channelTime)
    end

    if (attributes.projectile or '') ~= '' then
        local projectile = GetDefinition(ReadTexts(attributes.projectile, levels)[1])
        local environment = MakeEnvironment(this, user, target, place, using, levels)

        SpawnProjectile({ name = 'spawnprojectile', attributes = { name = attributes.projectile }, children = {} }, environment)
        RunWaiting(environment)
        impact = Change(impact, { speed = projectile and ReadNumbers(projectile.attributes.speed, levels) or nil })
    end

    if actionType == 'attack' then
        AddAmount('damage', target, impact, MakeUnknown('source_attackdamage'), { type = 'Physical' })
    end

    RunEvent(changed, 'onpreimpact', this, user, target, place, impact, levels)
    RunEvent(changed, 'onimpact', this, user, target, place, impact, levels)
    RunEvent(changed, 'oncomplete', this, user, target, place, using, levels)
    RunEvent(changed, 'ontoggleon', this, user, user, user, using, levels)

    if isChannelling then
        RunEvent(changed, 'onchannelstart', this, user, target, place, using, levels)
        RunEvent(changed, 'onchannelframe', this, user, target, place, Change(using, { span = channelTime or false, isEachStep = true }), levels)
        RunEvent(changed, 'onchannelend', this, user, target, place, Delay(using, channelTime), levels)
    end
end

-- Returns Whom A Script Brings Back To Life Where They Died, The Hero Itself Or Others, And How Long That Takes At Most
local function FindReturn(children)
    local found
    local longest, returnDelay = 0, math.huge

    for _, node in ipairs(children) do
        if node.name:lower() == 'setrespawntime' then
            returnDelay = tonumber(node.attributes.a) or math.huge
        end
    end

    for _, node in ipairs(children) do
        local returning, time = FindReturn(node.children)

        if node.name:lower() == 'setrespawnposition' then
            returning, time = (node.attributes.target or ''):lower() == 'source_entity' and 'self' or 'allies', returnDelay
        end

        found = found == 'allies' and found or returning or found
        longest = math.max(longest, time)
    end

    return found, longest
end

-- Returns The Abilities Whose Cooldowns A State Can Shorten Or End For The Unit That Has It, Like The Field "shortens" Of A Reading
local function ReadShortened(typeName)
    local definition = GetDefinition(typeName)
    local walk = { typeName = typeName, levels = 1, keys = {}, modifiers = {}, unread = {}, isUnread = {}, shortens = {}, brings = {} }
    local former = shared.walk

    shared.walk = walk

    if definition then
        local environment = MakeEnvironment({ proxies = {}, keys = {} }, user, user, user, { delay = MakeValue(0) }, { 1 })

        environment.isForBearer = true

        for _, event in pairs(definition.events) do
            NoteAside(event.children, environment)
        end

        for _, modifier in ipairs(definition.modifiers) do
            NoteAside(modifier.children, environment)
        end
    end

    shared.walk = former

    return walk.shortens
end

-- Reads An Ability Or An Item As It Is With These Modifiers
-- The Modifiers That The Ability Has Been Found To Give Are Handed Over When It Is Read For The Second Time
local function ReadAbility(typeName, keys, proxies, given)
    local definition = GetDefinition(typeName)

    if not definition or definition.attributes.actiontype == nil then
        return false
    end

    -- Some Modifiers Bring Another Level
    local named = ApplyModifiers(definition, function(modifier) return keys[modifier.attributes.key or ''] == true end)
    local levels = {}

    for level = 1, math.max(1, tonumber(named.attributes.maxlevel) or 1) do
        levels[level] = level
    end

    local walk = {
        typeName = typeName, levels = #levels, keys = keys, modifiers = {}, given = given or {}, gives = {}, appeared = {}, projectiles = {}, areas = {},
        effects = {}, origins = {}, endings = {}, unread = {}, isUnread = {}, shortens = {}, brings = {}
    }

    shared.walk = walk

    local this = { unit = user, owner = user, proxies = Copy(proxies, {}), keys = {}, isAbility = true, param = MakeValue(0), definition = definition }
    local start = { delay = MakeValue(0), depth = 0, path = { typeName = typeName } }
    local always = Change(start, { trigger = 'always' })

    -- Some Get The Modifier With Which They Begin When They Are Learned Or Bought
    RunEvent(definition, 'onlearn', this, user, user, user, always, levels)
    RunEvent(definition, 'oncreate', this, user, user, user, always, levels)
    RunEvent(definition, 'onspawn', this, user, user, user, always, levels)

    local changed = ApplyModifiers(definition, HoldsForWalk(this, user))
    local attributes = changed.attributes
    local reading = MakeReading(walk, attributes, levels)

    -- Whoever Carries It Has This All The Time
    local carried, unread = ReadChanges(attributes, levels)

    for _, name in ipairs(unread) do
        AddUnread(name)
    end

    if carried ~= nil then
        AddEffect('state', user, always, carried)
    end

    if reading.use ~= 'passive' then
        start.channelTime = walk.channelTime
        RunUse(changed, this, reading, start, levels)
    end

    RunEvent(changed, 'onframe', this, user, user, user, Change(always, { isEachStep = true }), levels)
    RunEvent(changed, 'ontimer', this, user, user, user, AddCondition(always, 'ontimer'), levels)
    ApplyAuras(changed, this, user, always, levels)
    RunTriggers(changed, this, user, always, levels, toolEvents)

    -- One That Asks For A Modifier Of Its Own Is Read Again, Now That This Is Known
    if given == nil then
        for key in pairs(walk.gives) do
            if walk.modifiers[key] then
                return ReadAbility(typeName, keys, proxies, walk.gives)
            end
        end
    end

    for _, event in pairs(changed.events) do
        local returning, time = FindReturn(event.children)

        if returning ~= nil then
            reading.bringsBack = reading.bringsBack == 'allies' and reading.bringsBack or returning
            reading.returnDelay = math.max(reading.returnDelay or 0, time)
        end
    end

    MarkRemovals(walk)

    -- What Only Tells Other Abilities Or Itself To Do Something Else Does Not Do Nothing
    if #walk.effects == 0 and #walk.unread == 0 and (walk.isSwitch or next(walk.gives) ~= nil or (attributes.modifierkey or '') ~= '' or next(walk.modifiers) ~= nil) then
        AddUnread('modifierkey')
    end

    MarkRepeated(walk.effects, walk.origins)
    shared.walk = nil

    for index, target in pairs(this.proxies) do
        if target.role == 'target' or target.role == 'self' then
            reading.proxies[index] = target
        end
    end

    return reading
end

shared.ReadAbility = ReadAbility
shared.ReadShortened = ReadShortened
shared.uses = uses
