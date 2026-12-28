-- What "knowledge.lua" Reads From The States And The Auras That An Ability Brings

local object = getfenv(0).object
local shared = object.knowledge.shared

local Calculate, Copy, IsAlike, IsBelowZero, IsZero, MakeList, MakeSet, MakeUnknown, MakeValue, ReadNumbers = shared.Calculate, shared.Copy, shared.IsAlike, shared.IsBelowZero, shared.IsZero, shared.MakeList, shared.MakeSet, shared.MakeUnknown, shared.MakeValue, shared.ReadNumbers
local ReadTexts, Split = shared.ReadTexts, shared.Split
local ApplyModifiers = shared.ApplyModifiers
local AddEffect, AddUnread, MakeArea, Put, ReadChanges, user = shared.AddEffect, shared.AddUnread, shared.MakeArea, shared.Put, shared.ReadChanges, shared.user
local AddCondition, Appear, Change, Delay, ForEach, HasDeeds, HoldsForWalk = shared.AddCondition, shared.Appear, shared.Change, shared.Delay, shared.ForEach, shared.HasDeeds, shared.HoldsForWalk
local Later, MakeEnvironment, Multiply, RunEvent, RunTriggers, RunWaiting = shared.Later, shared.MakeEnvironment, shared.Multiply, shared.RunEvent, shared.RunTriggers, shared.RunWaiting

-- The Events Of A State That Are Run One By One
local stateEvents = MakeSet('onspawn oninflict onframe onimpact onexpired onrefresh onchannelstart onchannelend')

local ApplyAuras

-- Returns What A State Does To Somebody Who Is In It Already When It Is Renewed For The First Time, Which Is Not Told
local function ReadRenewal(event, this, target, context, levels)
    local walk, aside = shared.walk, {}

    for name, value in pairs(walk) do
        aside[name] = type(value) == 'table' and Copy(value, {}) or value
    end

    aside.effects = {}
    shared.walk = aside

    local environment = MakeEnvironment(Copy(this, { proxies = Copy(this.proxies, {}) }), user, target, target, context, levels)

    shared.Execute(event.children, environment)
    RunWaiting(environment)
    shared.walk = walk

    return aside.effects
end

-- Returns Whether One Of These Effects Is The Same As Another One, And Whether One Of Them Is At Least As Much
local function FindAsMuch(effects, sought)
    local soughtAmount = { known = sought.amount, unknown = (sought.unknown or {}).amount }
    local hasAmount = sought.amount ~= nil
    local isSame, isAsMuch = false, false

    for _, effect in ipairs(effects) do
        if effect.kind == sought.kind and (effect.amount ~= nil) == hasAmount and (hasAmount or effect.state == sought.state) then
            local amount = { known = effect.amount, unknown = (effect.unknown or {}).amount }
            local isAlike = IsAlike(amount, soughtAmount)

            isSame = isSame or isAlike
            isAsMuch = isAsMuch or isAlike or IsBelowZero(Calculate('sub', soughtAmount, amount))
        end
    end

    return isSame, isAsMuch
end

-- Returns Whether Whoever Is In A State Already Gets Less Than At First When It Is Renewed, And Whether There Is Something That Can Be More
local function CompareRenewal(first, renewed)
    local isLess, isMore = false, false

    for _, effect in ipairs(first) do
        isLess = isLess or effect.amount ~= nil and not FindAsMuch(renewed, effect)
    end

    for _, effect in ipairs(renewed) do
        local _, isAsMuch = FindAsMuch(first, effect)

        isMore = isMore or not isAsMuch
    end

    return isLess and not isMore, isMore
end

-- Adds What The Attributes Of A State Do To Its Unit, For As Long As It Is There
local function AddChanges(definition, attributes, target, span, context, former, levels)
    local effect, unread = ReadChanges(attributes, levels)

    -- What Is Only For Its Own Helpers Matters To Nobody
    for _, name in ipairs(target.role ~= 'unit' and unread or {}) do
        AddUnread(name)
    end

    -- A Slow That Falls Or Rises Can Be Over With That Before The State Is
    local slowDuration = effect ~= nil and effect.slowAtEnd ~= nil and ReadNumbers(attributes.movespeedslowduration, levels) or nil

    if slowDuration ~= nil and not IsZero(slowDuration) and (span == nil or not IsAlike(span, slowDuration)) then
        AddUnread('movespeedslowduration')
    end

    if effect ~= nil then
        if span ~= nil then
            Put(effect, 'duration', span)
        elseif context.trigger ~= 'always' then
            Put(effect, 'duration', { known = MakeList(0), unknown = { removal = false } })
        end

        -- What Does Not Come From An Area Can Still Come Several Times
        if former.hits ~= nil and former.hits.unknown == nil and not former.isInArea then
            Put(effect, 'hits', former.hits)
            Put(effect, 'interval', Calculate('div', former.hitDuration, Calculate('max', Calculate('sub', former.hits, MakeValue(1)), MakeValue(1))))
        end

        AddEffect('state', target, context, effect)
    end

    local modifierKey = definition.attributes.modifierkey or ''

    for _, key in ipairs(Split(modifierKey)) do
        shared.walk.gives[key] = true
    end

    if effect == nil and target.role == 'self' and modifierKey ~= '' and #definition.order == 0 and #definition.auras == 0 then
        -- It Only Tells The Hero's Other Abilities To Do Something Else
        AddUnread('modifierkey')
    end
end

-- Runs What A State Does Again And Again While It Is There
local function RunImpacts(changed, this, target, span, context, levels)
    local interval = ReadNumbers(changed.attributes.impactinterval, levels)

    if interval == nil or IsZero(interval) or changed.events.onimpact == nil then
        return
    end

    local hits = span ~= nil and Calculate('floor', Calculate('div', span, interval), interval) or MakeUnknown('hits')

    if not IsZero(hits) then
        local hitDuration = Calculate('mult', Calculate('sub', hits, MakeValue(1)), interval)

        RunEvent(changed, 'onimpact', this, user, target, target, Multiply(Delay(context, interval), hits, hitDuration), levels)
    end
end

-- Returns How Long After The Use A State Can Be There, Which Is For Ever If That Depends On The Match
local function GetLatestEnding(span, context)
    if span == nil or context.trigger ~= nil or context.speed ~= nil or context.isByDeath then
        return math.huge
    end

    local ending = Calculate('add', context.delay, span)

    for name in pairs(ending.unknown or {}) do
        if name ~= 'removal' then
            return math.huge
        end
    end

    return math.max(unpack(ending.known))
end

-- Notes The Modifiers That A State Brings Without Anybody Seeing It, With How Long After The Use They Can Hold
local function NoteModifiers(definition, span, context)
    if definition.attributes.ishidden ~= 'true' then
        return
    end

    local latest = GetLatestEnding(span, context)

    for index = 0, #definition.modifiers do
        local attributes = index == 0 and definition.attributes or definition.modifiers[index].attributes

        for _, name in ipairs({ 'modifierkey', 'modifierkey2' }) do
            for _, key in ipairs(Split(attributes[name] or '')) do
                shared.walk.brings[key] = math.max(shared.walk.brings[key] or 0, latest)
            end
        end
    end
end

-- Adds What A State Does To Its Unit From Now On; Without A Duration, It Stays Until Something Ends It
local function ApplyState(typeName, target, duration, node, environment, levels, fields)
    if target == nil or target.role == 'place' then
        return
    end

    local definition, this, context = Appear(typeName, node, environment, target, target)

    if not definition then
        return
    end

    Later(environment, function()
        if fields ~= nil then
            context = Change(context, fields)
        end

        local span = duration
        -- What Keeps Itself Up In Each Step Lasts As Long As Whatever Renews It
        if node ~= nil and duration == nil and node.attributes.continuous == 'true' then
            span = environment.context.span or nil
        end

        -- One That Is Stacked Comes Again Although It Is There
        local state = { name = typeName:lower(), environment = environment, canRepeat = node ~= nil and node.attributes.stack == 'true' }
        local onrefresh = definition.events.onrefresh
        local formerCount = #shared.walk.effects

        context = Change(context, { span = span or false, hits = false, isEachStep = false, isInArea = false, state = state, stateName = typeName })

        RunEvent(definition, 'onspawn', this, user, target, target, context, levels)
        RunEvent(definition, 'oninflict', this, user, target, target, context, levels)

        if onrefresh ~= nil and HasDeeds(onrefresh.children) then
            local first = { unpack(shared.walk.effects, formerCount + 1) }
            local isLess, isMore = CompareRenewal(first, ReadRenewal(onrefresh, this, target, context, levels))

            state.canRepeat = state.canRepeat or not isLess

            -- With A Trigger, It Is Told
            if isMore and context.trigger == nil then
                AddUnread('onrefresh')
            end
        end

        local changed = ApplyModifiers(definition, HoldsForWalk(this, target))

        -- One Without Any Duration Ends In The Next Step, So Nothing Counts But What It Does At Its Beginning And At Its End; Some Scripts Only Use It To Look At The One That Is There Already
        if duration ~= nil and IsZero(duration) then
            RunEvent(changed, 'onexpired', this, user, target, target, Change(context, { span = false, state = false, stateName = false }), levels)

            return
        end

        NoteModifiers(definition, span, context)
        AddChanges(definition, changed.attributes, target, span, context, environment.context, levels)
        RunEvent(changed, 'onframe', this, user, target, target, Change(context, { isEachStep = true }), levels)

        if changed.attributes.channeltime ~= nil then
            context = Change(context, { channelTime = ReadNumbers(changed.attributes.channeltime, levels) })
            RunEvent(changed, 'onchannelstart', this, user, target, target, context, levels)
            RunEvent(changed, 'onchannelend', this, user, target, target, Delay(context, context.channelTime), levels)
        end

        RunImpacts(changed, this, target, span, context, levels)

        if changed.events.onexpired ~= nil then
            local ending = span ~= nil and Delay(context, span) or Change(context, { delay = Calculate('add', context.delay, { known = MakeList(0), unknown = { removal = false } }) })

            RunEvent(changed, 'onexpired', this, user, target, target, Change(ending, { span = false, state = false, stateName = false, formerState = context.state }), levels)
        end

        -- What A Trigger Sets Off Can Find The State There Already, And What It Does Then Is Told As It Is, So It Needs No Mark
        if context.trigger ~= nil then
            RunEvent(changed, 'onrefresh', this, user, target, target, Change(context, { state = Copy(state, { canRepeat = true }) }), levels)
        end

        ApplyAuras(changed, this, target, context, levels)

        local lasting = span == nil and context.trigger ~= 'always' and { known = MakeList(0), unknown = { removal = false } } or span
        local given = { trigger = context.trigger, within = context.within, duration = lasting, stateName = context.stateName }

        context = Change(context, { given = given, giver = context.state, stateName = false, within = context.trigger == nil and lasting or nil })
        RunTriggers(changed, this, target, context, levels, stateEvents)
    end)
end

-- Adds The States Which Something Gives To Everybody Around It As Long As It Is There
function ApplyAuras(definition, this, bearer, context, levels)
    for _, aura in ipairs(definition.auras) do
        local states = ReadTexts(aura.attributes.state, levels)
        local gadgets = ReadTexts(aura.attributes.gadget, levels)

        if (aura.attributes.reflexivestate or '') ~= '' then
            AddUnread('reflexivestate')
        end

        if states[1] ~= '' or gadgets[1] ~= '' then
            local radius = ReadNumbers(aura.attributes.radius, levels) or MakeValue(0)
            local area = MakeArea(bearer, radius, aura.attributes.targetscheme, bearer, { areaDuration = context.span or nil })
            local given = Change(context, { span = false })
            local environment = MakeEnvironment(this, user, area, area, area ~= nil and ForEach(given, area) or given, levels)

            if (aura.attributes.condition or '') ~= '' then
                environment.context = AddCondition(environment.context, ReadTexts(aura.attributes.condition, levels)[shared.walk.levels])
            end

            if states[1] ~= '' then
                ApplyState(states[1], area, ReadNumbers(aura.attributes.duration, levels), nil, environment, levels)
            end

            -- It Goes Wherever The Unit Goes
            if gadgets[1] ~= '' and area ~= nil then
                shared.SpawnUnit({ name = 'spawnunit', attributes = { name = gadgets[1] }, children = {} }, environment, context.span or nil)
            end

            RunWaiting(environment)
        end
    end
end

shared.ApplyAuras = ApplyAuras
shared.ApplyState = ApplyState
shared.NoteModifiers = NoteModifiers
