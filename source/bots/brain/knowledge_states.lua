-- What "knowledge.lua" Reads From The States And The Auras That An Ability Brings

local object = getfenv(0).object
local shared = object.knowledge.shared

local Calculate, IsAlike, IsZero, MakeList, MakeSet, MakeUnknown, MakeValue, ReadNumbers = shared.Calculate, shared.IsAlike, shared.IsZero, shared.MakeList, shared.MakeSet, shared.MakeUnknown, shared.MakeValue, shared.ReadNumbers
local ReadTexts, Split = shared.ReadTexts, shared.Split
local ApplyModifiers = shared.ApplyModifiers
local AddEffect, AddUnread, MakeArea, Put, ReadChanges, user = shared.AddEffect, shared.AddUnread, shared.MakeArea, shared.Put, shared.ReadChanges, shared.user
local AddCondition, Appear, Change, Delay, ForEach, HasDeeds, HoldsForWalk = shared.AddCondition, shared.Appear, shared.Change, shared.Delay, shared.ForEach, shared.HasDeeds, shared.HoldsForWalk
local Later, MakeEnvironment, Multiply, RunEvent, RunTriggers, RunWaiting = shared.Later, shared.MakeEnvironment, shared.Multiply, shared.RunEvent, shared.RunTriggers, shared.RunWaiting

-- The Events Of A State That Are Run One By One
local stateEvents = MakeSet('onspawn oninflict onframe onimpact onexpired onrefresh onchannelstart onchannelend')

local ApplyAuras

-- The Actions Whose Amount Can Be Another One When A State Is Renewed
local amountActions = MakeSet('changehealth damage givemana heal manaburn push takemana')

-- Returns Whether A Script Has An Action That Is Just The Same
local function HasSameAction(children, action)
    for _, node in ipairs(children) do
        if node.name == action.name and IsAlike(node.attributes, action.attributes) or HasSameAction(node.children, action) then
            return true
        end
    end

    return false
end

-- Returns Whether Each Amount Of A Script Comes From Another One As Well
local function HasSameAmounts(children, others)
    for _, node in ipairs(children) do
        if amountActions[node.name:lower()] and not HasSameAction(others, node) or not HasSameAmounts(node.children, others) then
            return false
        end
    end

    return true
end

-- Returns Whether Somebody Who Is In A State Already Gets Its Amounts In Full Again When It Is Renewed; What Comes With An Attack Is Read As It Is Then As Well
local function RenewsAmounts(events, trigger)
    return events.onrefresh ~= nil and HasDeeds(events.onrefresh.children) and (trigger ~= nil or events.oninflict == nil or HasSameAmounts(events.oninflict.children, events.onrefresh.children))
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
        local canRepeat = node ~= nil and node.attributes.stack == 'true' or RenewsAmounts(definition.events, context.trigger)

        context = Change(context, {
            span = span or false, hits = false, isEachStep = false, isInArea = false,
            state = { name = typeName:lower(), environment = environment, canRepeat = canRepeat }, stateName = typeName
        })

        RunEvent(definition, 'onspawn', this, user, target, target, context, levels)
        RunEvent(definition, 'oninflict', this, user, target, target, context, levels)

        local changed = ApplyModifiers(definition, HoldsForWalk(this, target))

        -- One Without Any Duration Ends In The Next Step, So Nothing Counts But What It Does At Its Beginning And At Its End; Some Scripts Only Use It To Look At The One That Is There Already
        if duration ~= nil and IsZero(duration) then
            RunEvent(changed, 'onexpired', this, user, target, target, Change(context, { span = false, state = false, stateName = false }), levels)

            return
        end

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

        -- An Attack Can Find Its State There Already, Which Only Repeats What It Did At First Otherwise
        if context.trigger ~= nil then
            RunEvent(changed, 'onrefresh', this, user, target, target, context, levels)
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
