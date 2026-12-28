-- What "knowledge.lua" Reads From The Areas, The Projectiles, And The Units That An Ability Brings

local object = getfenv(0).object
local shared = object.knowledge.shared

local Calculate, Copy, IsSame, IsZero, MakeList, MakeSet, MakeUnknown = shared.Calculate, shared.Copy, shared.IsSame, shared.IsZero, shared.MakeList, shared.MakeSet, shared.MakeUnknown
local MakeValue, ReadNumbers, ReadOrNothing, ReadTexts, Split = shared.MakeValue, shared.ReadNumbers, shared.ReadOrNothing, shared.ReadTexts, shared.Split
local ApplyModifiers = shared.ApplyModifiers
local AddEffect, AddUnread, IsInScheme, MakeArea, Put, user = shared.AddEffect, shared.AddUnread, shared.IsInScheme, shared.MakeArea, shared.Put, shared.user
local AddCondition, AddUnreadEvents, Appear, Change, Delay, ForEach, GetPlace = shared.AddCondition, shared.AddUnreadEvents, shared.Appear, shared.Change, shared.Delay, shared.ForEach, shared.GetPlace
local HoldsForWalk, Later, MakeEnvironment, Multiply, ReadLevels, ReadResult, ReadValue = shared.HoldsForWalk, shared.Later, shared.MakeEnvironment, shared.Multiply, shared.ReadLevels, shared.ReadResult, shared.ReadValue
local Repeat, Resolve, RunEvent, RunWaiting = shared.Repeat, shared.Resolve, shared.RunEvent, shared.RunWaiting
local ApplyAuras, ApplyState = shared.ApplyAuras, shared.ApplyState

-- From This Distance On, It Matters How Close A Projectile Has To Come, In Game Units
local leastImpactDistance = 100

-- The Events Of Each Kind Of Definition That Are Run One By One; What Else Does Something Is Noted As Unread
local affectorEvents = MakeSet('onspawn onframe oninterval onimpact onframeimpact onexpired onchannelend')
local projectileEvents = MakeSet('onspawn ontouch onimpact ondeath onexpired')
local unitEvents = MakeSet('onspawn onframe onexpired ondeath onkilled')

-- Returns How Long Something Goes On That Is There As Long As The Ability Is Channelled, Or Switched On, And Otherwise The Duration, Or Nothing If It Has No End
local function ReadLifetime(node, environment, duration)
    if node.attributes.ischannel == 'true' then
        return environment.context.channelTime
    elseif duration ~= nil and duration.unknown == nil and duration.known[1] < 0 then
        return nil
    end

    return duration
end

-- Returns The Radius Of Something That Can Grow Or Shrink While It Is There
local function ReadRadius(attributes, levels)
    local radius = ReadNumbers(attributes.radius, levels)

    if radius ~= nil then
        return radius
    end

    local first, last = ReadNumbers(attributes.radiusstart, levels), ReadNumbers(attributes.radiusend, levels)

    if first == nil or last == nil or IsSame(first, last) then
        return first or last
    end

    local largest = Calculate('max', first, last)

    return largest, not IsSame(first, largest) and first or nil
end

-- Returns Whether The One Who Is Left Out Would Be Met Otherwise
local function IsLeftOut(ignored, met)
    return ignored ~= nil and met ~= nil and (ignored.role == 'target' and (met.around == 'target' or met.role == 'line') or ignored.role == 'self' and met.role == 'allies')
end

-- Returns When An Area Meets Those Who Are In It: For How Long, From When On, After What Time Again, And How Often At Most
local function ReadTiming(node, environment, own, lifetime, levels)
    local isKept = node.attributes.istoggle == 'true'
    local delay, interval = ReadNumbers(own.impactdelay, levels) or MakeValue(0), ReadNumbers(own.impactinterval, levels) or MakeValue(0)
    local count = ReadOrNothing(own.maxintervals, levels)
    local isEndless = isKept or lifetime ~= nil and lifetime.unknown == nil and lifetime.known[1] < 0 and node.attributes.ischannel ~= 'true'
    local span = ReadLifetime(node, environment, lifetime)

    -- One Without A Time Of Its Own Ends With Its Last Hit
    if not isEndless and (span == nil or IsZero(span)) then
        span = count ~= nil and Calculate('add', delay, Calculate('mult', Calculate('sub', count, MakeValue(1)), interval)) or nil

        if span ~= nil and IsZero(span) then
            span = nil
        end
    end

    return { span = span, isEndless = isEndless, delay = delay, interval = interval, count = count }
end

-- Returns The Place Around Which An Area Meets Somebody, Or All Of The Way That It Goes
local function GetOrigin(place, isAttached, speed, timing, context)
    local span = timing.span

    if place.way ~= nil and not isAttached and context.hits ~= nil then
        -- It Is Left Behind At One Of Many Places On The Way
        return Copy(place, { isRandom = true })
    elseif span == nil and not timing.isEndless then
        -- It Goes Off Where Something Has Got To, And Not On All Of Its Way
        local origin = Copy(place, {})

        origin.way = place.way ~= nil and place.way.isAhead and place.way or nil

        return origin
    elseif place.way ~= nil and span ~= nil and place.way.speed ~= nil and not place.way.endsAtUnit then
        local length = Calculate('div', Calculate('mult', place.way.speed, span), MakeValue(1000))

        return Copy(place, { way = { speed = place.way.speed, length = place.way.length ~= nil and Calculate('min', place.way.length, length) or length } })
    elseif not isAttached and speed ~= nil and not IsZero(speed) and span ~= nil then
        return { role = 'line', around = place.around, speed = speed, length = Calculate('div', Calculate('mult', speed, span), MakeValue(1000)) }
    end

    return place
end

-- Returns Whom An Area Chooses At Each Of Its Hits, And The Hero Second If It Belongs To Them But Has To Be Told Apart
local function Choose(own, place, origin, source, radius, radiusAtStart, timing, levels)
    local selection = (own.targetselection or ''):lower()
    local met, hero = nil, nil

    if selection == 'random_position' or selection == 'random_angle_distance' then
        met = { role = 'place', around = place.around, reach = radius, isRandom = true }
    elseif selection == '' then
        -- Without A Choice Of Targets, Only The One It Was Made For Is Hit
        met = place.role ~= 'place' and IsInScheme(own.targetscheme, source, place) ~= false and place or nil
    else
        local count = ReadNumbers(own.maxtotalimpacts, levels) or ReadNumbers(own.maximpactsperinterval, levels)

        met, hero = MakeArea(origin, radius, own.targetscheme, source, { radiusAtStart = radiusAtStart, targetCount = count ~= nil and not IsZero(count) and count or nil, arc = ReadOrNothing(own.arc, levels) })
    end

    if met ~= nil and (timing.span ~= nil or timing.isEndless) and met.role ~= 'line' then
        met = Copy(met, { areaDuration = timing.span })
        hero = hero and Copy(hero, { areaDuration = timing.span })
    end

    return met, hero
end

-- Runs What An Area Does At Each Of Its Hits
local function RunHits(changed, this, source, place, met, hero, timing, context, levels)
    local span, interval = timing.span, timing.interval
    local hits = MakeValue(1)
    local isEachStep = false

    if span ~= nil and IsZero(interval) then
        isEachStep = true
    elseif span ~= nil then
        hits = Calculate('add', Calculate('floor', Calculate('div', Calculate('sub', span, timing.delay), interval), interval), MakeValue(1))
    elseif timing.isEndless and not IsZero(interval) then
        hits = MakeUnknown('hits')
    end

    if timing.count ~= nil then
        hits = isEachStep and timing.count or Calculate('min', hits, timing.count)
        isEachStep = false
    end

    local hitting = Change(Delay(context, not IsZero(timing.delay) and timing.delay or nil), { isInArea = true })
    local hitDuration = Calculate('mult', Calculate('sub', hits, MakeValue(1)), interval)
    local often = isEachStep and Change(hitting, { span = span, isEachStep = true }) or Multiply(hitting, hits, hitDuration)

    RunEvent(changed, 'oninterval', this, source, place, place, often, levels)

    if met == nil then
        return
    end

    local perTarget = ReadNumbers(changed.attributes.maximpactspertarget, levels)
    local isOnce = perTarget ~= nil and IsSame(perTarget, MakeValue(1))

    met.isOnce = isOnce or nil

    if not isOnce and perTarget ~= nil and not IsZero(perTarget) then
        often = Multiply(hitting, isEachStep and perTarget or Calculate('min', hits, perTarget), hitDuration)
    end

    for _, unit in ipairs({ met, hero }) do
        local isSomebody = unit.role ~= 'place'

        RunEvent(changed, 'onimpact', this, source, isSomebody and unit or nil, unit, isSomebody and ForEach(isOnce and hitting or often, unit) or often, levels)
    end
end

local function SpawnAffector(node, environment)
    local attributes = node.attributes
    local typeName = ReadTexts(attributes.name, environment.levels)[1]
    local place = Resolve(attributes.target or 'target_position', environment)

    if place == nil or typeName == '' then
        return
    end

    local levels, unknownLevel = ReadLevels(attributes.level, node, environment)
    local source = Resolve(attributes.owner or 'source_entity', environment) or user
    local definition, this, context = Appear(typeName, node, environment, place, source)

    if not definition then
        return
    end

    local lifetime = ReadValue(attributes.lifetime, node, environment)
    local radius, radiusAtStart = ReadValue(attributes.radius, node, environment), nil
    local speed = ReadValue(attributes.speed, node, environment)
    local ignored = attributes.ignore ~= nil and Resolve(attributes.ignore, environment) or nil
    -- What Is Made For A Unit Or A Projectile Goes Where It Goes, And Only What Is Made For A Position Moves By Itself
    local isAttached = (attributes.target or ''):lower():match('_entity%d?$') ~= nil

    Later(environment, function()
        if unknownLevel then
            context = Change(context, { unknownLevel = unknownLevel })
        end

        context = Repeat(context)
        RunEvent(definition, 'onspawn', this, source, place, place, context, levels)

        local changed = ApplyModifiers(definition, HoldsForWalk(this, place))
        local own = changed.attributes

        if radius == nil then
            radius, radiusAtStart = ReadRadius(own, levels)
        end

        radius = radius or MakeValue(0)

        local timing = ReadTiming(node, environment, own, lifetime or ReadNumbers(own.lifetime, levels), levels)
        local span = timing.span
        local origin = GetOrigin(place, isAttached, speed or ReadNumbers(own.speed, levels), timing, context)
        local met, hero = Choose(own, place, origin, source, radius, radiusAtStart, timing, levels)
        local staying = Change(context, { span = span or false, isEachStep = true, isInArea = true })

        if IsLeftOut(ignored, met) then
            met = Copy(met, { isForOthers = true })
        end

        RunEvent(changed, 'onframe', this, source, place, place, staying, levels)

        if changed.events.oninterval ~= nil or changed.events.onimpact ~= nil then
            RunHits(changed, this, source, place, met, hero, timing, context, levels)
        end

        if changed.events.onframeimpact ~= nil then
            for _, unit in ipairs({ MakeArea(origin, radius, own.targetscheme, source, { radiusAtStart = radiusAtStart, areaDuration = span, arc = ReadOrNothing(own.arc, levels) }) }) do
                RunEvent(changed, 'onframeimpact', this, source, unit, unit, ForEach(staying, unit), levels)
            end
        end

        if span ~= nil or timing.isEndless then
            RunEvent(changed, 'onexpired', this, source, place, place, Change(Delay(context, span or { known = MakeList(0), unknown = { removal = false } }), { span = false }), levels)
        end

        if attributes.ischannel == 'true' then
            RunEvent(changed, 'onchannelend', this, source, place, place, Change(Delay(context, context.channelTime), { span = false }), levels)
        end

        ApplyAuras(changed, this, place, Change(context, { span = span or false }), levels)
        AddUnreadEvents(changed, affectorEvents)
    end)
end

local function SpawnLinearAffector(node, environment)
    local attributes = node.attributes
    local typeName = ReadTexts(attributes.name, environment.levels)[1]
    local definition, this, context = Appear(typeName, node, environment, nil, user)

    if not definition then
        return
    end

    local levels = environment.levels
    local source = Resolve(attributes.owner or 'source_entity', environment) or user
    local start = Resolve(attributes.target or 'target_position', environment)
    local around = start ~= nil and start.around or 'target'
    local length = ReadValue(attributes.minlength, node, environment) or ReadNumbers(definition.attributes.minlength, levels)

    -- One That Has No Length Yet Reaches From One Chosen Position To The Other
    if length ~= nil and IsZero(length) then
        length = nil
    end

    Later(environment, function()
        local changed = ApplyModifiers(definition, HoldsForWalk(this, nil))
        local own = changed.attributes
        local way = { length = length or ReadNumbers(own.maxlength, levels) }
        local segment = ReadNumbers(own.subsegmentlength, levels)

        context = Delay(Repeat(context), ReadNumbers(own.impactdelay, levels))

        if segment ~= nil and not IsZero(segment) then
            -- It Goes Off At Many Places Along The Line, Without Regard To Who Is There
            RunEvent(changed, 'onimpact', this, source, nil, { role = 'place', around = around, way = way }, context, levels)
        else
            local line = MakeArea({ role = 'place', around = around, way = way }, ReadRadius(own, levels) or MakeValue(0), own.targetscheme, source)

            if line ~= nil then
                RunEvent(changed, 'onimpact', this, source, line, line, ForEach(context, line), levels)
            end
        end

        AddUnreadEvents(changed, affectorEvents)
    end)
end

-- Returns How Fast A Projectile Flies, And How Far
local function MakeWay(attributes, target, levels)
    local isToUnit = target ~= nil and target.role ~= 'place'
    local way = { speed = ReadNumbers(attributes.speed, levels), length = target ~= nil and not isToUnit and shared.walk.forceRange or nil, endsAtUnit = isToUnit or nil }

    -- One That Flies For A Fixed Time Is As Fast As It Has To Be
    if attributes.useexactlifetime == 'true' then
        local time = ReadNumbers(attributes.lifetime, levels)

        way.speed = way.length ~= nil and time ~= nil and not IsZero(time) and Calculate('div', Calculate('mult', way.length, MakeValue(1000)), time) or nil
    end

    return way
end

-- Returns The Context For What A Projectile Does Where It Arrives
local function Fly(flight, own, context, levels)
    if flight.hasExactTime and flight.lifetime ~= nil then
        return Delay(context, flight.lifetime)
    elseif flight.isInPlace then
        return context
    end

    if ReadOrNothing(own.acceleration, levels) ~= nil then
        AddUnread('acceleration')
    end

    -- One That Begins Beside The Place To Which It Flies Does Not Come From The Hero
    if flight.hasOffset and flight.source ~= nil and flight.source.around == 'target' and flight.target ~= nil and flight.target.around == 'target' then
        AddUnread('offset')
    end

    local speed, impactDistance = ReadNumbers(own.speed, levels), ReadNumbers(own.impactdistance, levels)

    return Change(context, {
        speed = speed ~= nil and context.speed ~= nil and Calculate('min', speed, context.speed) or speed or context.speed,
        impactDistance = impactDistance ~= nil and impactDistance.known[1] >= leastImpactDistance and impactDistance or nil
    })
end

-- Adds What A Projectile Does To Whoever Is Bound To It
local function CarryAlong(flight, this, bound, boundState, speed, context, levels)
    if bound.role ~= 'unit' and not flight.isInPlace then
        local movement = Change(context, { speed = speed })

        if bound.role == 'self' then
            AddEffect('move', bound, movement)
        else
            AddEffect('push', bound, movement, { amount = MakeList(0), unknown = { amount = { distance = false } } })
        end
    end

    if boundState ~= '' then
        local environment = MakeEnvironment(this, flight.owner, bound, bound, context, levels)

        ApplyState(boundState, bound, nil, nil, environment, levels)
        RunWaiting(environment)
    end
end

-- Runs What A Projectile Does To Those Whom It Touches On Its Way
local function RunTouch(flight, changed, this, speed, context, levels)
    local own = changed.attributes
    local isAround = own.orbit == 'true' or flight.source ~= nil and flight.source == flight.target
    local origin = { role = 'line', around = 'self', speed = flight.hasExactTime and flight.way.speed or speed, length = ReadNumbers(own.range, levels) or flight.way.length }

    if isAround then
        origin = { role = 'place', around = 'self', reach = ReadNumbers(own.orbitradius, levels) }
    end

    local touched = MakeArea(origin, ReadNumbers(own.touchradius, levels) or MakeValue(0), own.touchtargetscheme, flight.owner, {
        areaDuration = isAround and flight.lifetime or nil, isOnce = own.maxtouchespertarget == '1' or nil, targetCount = ReadOrNothing(own.maxtouches, levels)
    })

    if touched == nil then
        return
    end

    local touching = isAround and context or Change(context, { speed = origin.speed })

    if not isAround and flight.hasExactTime and origin.speed == nil then
        touching = Delay(touching, { known = MakeList(0), unknown = { arrival = false } })
    end

    touched.loop = { isOfProjectile = true }
    this.unit = GetPlace(touched)
    RunEvent(changed, 'ontouch', this, flight.owner, touched, touched, ForEach(touching, touched), levels)
end

local function SpawnProjectile(node, environment, typeName)
    local attributes = node.attributes
    local source = Resolve(attributes.source or 'source_entity', environment)
    local target = Resolve(attributes.target or 'target_position', environment)
    local bound = attributes.bind ~= nil and attributes.bind ~= '' and Resolve(attributes.bind, environment) or nil
    local boundState = ReadTexts(attributes.bindstate, environment.levels)[1]
    local levels, unknownLevel = ReadLevels(attributes.level, node, environment)
    -- It Belongs To Whoever Began The Script, Wherever It Sets Out
    local owner = environment.source or user
    local definition, this, context = Appear(typeName or ReadTexts(attributes.name, environment.levels)[1], node, environment, nil, owner)

    if not definition then
        return
    end

    if target == nil then
        AddUnread('spawnprojectile')
    end

    local flight = {
        source = source, target = target, owner = owner, way = MakeWay(definition.attributes, target, levels), hasExactTime = definition.attributes.useexactlifetime == 'true',
        hasOffset = attributes.offset ~= nil, isInPlace = target ~= nil and (bound == target or source == target)
    }

    -- What Is Bound To It Is Carried Along
    if bound ~= nil and bound.role == 'unit' then
        bound.way = flight.way
    end

    this.unit = GetPlace(source)

    if this.unit ~= nil and not flight.isInPlace and flight.way.speed ~= nil and not IsZero(flight.way.speed) then
        this.unit.way = flight.way
    end

    Later(environment, function()
        if unknownLevel then
            context = Change(context, { unknownLevel = unknownLevel })
        end

        context = Repeat(context)
        RunEvent(definition, 'onspawn', this, owner, target, target, context, levels)

        local changed = ApplyModifiers(definition, HoldsForWalk(this, nil))
        local own = changed.attributes

        flight.lifetime = ReadNumbers(own.lifetime, levels)

        local arriving = Fly(flight, own, context, levels)

        if bound ~= nil then
            CarryAlong(flight, this, bound, boundState, arriving.speed, context, levels)
        end

        if own.touchradius ~= nil then
            RunTouch(flight, changed, this, arriving.speed, context, levels)
        end

        local met = target ~= nil and target.role ~= 'place' and target or nil

        this.unit = GetPlace(target)
        RunEvent(changed, 'onimpact', this, owner, met, target, arriving, levels)
        RunEvent(changed, 'ondeath', this, owner, nil, target, arriving, levels)

        if flight.lifetime ~= nil then
            local ending = Delay(context, flight.lifetime)

            -- One That Flies To Its Target Does Not Live So Long, Unless It Has To
            if not flight.hasExactTime and not flight.isInPlace then
                ending = AddCondition(ending, 'onexpired')
            end

            RunEvent(changed, 'onexpired', this, owner, met, target, ending, levels)
        end

        AddUnreadEvents(changed, projectileEvents)
    end)
end

-- Without A Lifetime Of Its Own, It Is There As Long As Whatever It Belongs To
local function SpawnUnit(node, environment, keptSpan)
    local attributes = node.attributes
    local typeName = ReadTexts(attributes.name, environment.levels)[1]
    local place = Resolve(attributes.target or 'target_position', environment)
    local levels, unknownLevel = ReadLevels(attributes.level, node, environment)
    local owner = Resolve(attributes.source or 'source_entity', environment) or user
    local unit = { role = 'unit', typeName = typeName, side = owner.side == 'enemy' and 'enemy' or 'ally', around = place ~= nil and place.around or 'target', reach = place ~= nil and place.reach or nil }
    local definition, this, context = Appear(typeName, node, environment, unit, owner)

    if not definition then
        return
    end

    local lifetime = ReadResult(node, environment, 'lifetime', 'lifetimeb', 'lifetimeop')
    local count = ReadValue(attributes.count, node, environment)

    Later(environment, function()
        context = Change(Repeat(context), { unknownLevel = unknownLevel or context.unknownLevel })

        local changed = ApplyModifiers(definition, HoldsForWalk(this, unit))
        local own = changed.attributes

        if IsZero(lifetime) then
            lifetime = ReadNumbers(own.lifetime, levels)
        end

        if lifetime ~= nil and IsZero(lifetime) then
            lifetime = nil
        end

        local span = attributes.istoggle ~= 'true' and ReadLifetime(node, environment, lifetime) or keptSpan
        local canFight = (tonumber(Split(own.attackdamagemax or '')[1]) or 0) > 0 and own.canattack ~= 'false'
        local sight = ReadNumbers(own.sightrangeday, levels)
        local where = place ~= nil and place.role ~= 'place' and place or { role = 'place', around = unit.around }
        local effect = {}

        if span ~= nil then
            Put(effect, 'duration', span)
        elseif context.trigger ~= 'always' then
            Put(effect, 'duration', { known = MakeList(0), unknown = { removal = false } })
        end

        if canFight then
            effect.unit = typeName
            Put(effect, 'count', count or MakeValue(1))
            AddEffect('summon', { role = 'place', around = where.around }, context, effect)
        end

        -- One That Stands In The Way, Or That Is A Corpse For Those Who Need One
        if not canFight and ((tonumber(own.boundsradius) or 0) > 0 and own.unitwalking ~= 'true' or (own.unittype or ''):find('corpse', 1, true)) then
            AddUnread('spawnunit')
        end

        if not canFight and sight ~= nil and not IsZero(sight) then
            AddEffect('sight', { role = 'area', side = 'any', around = where.around, radius = sight }, context, effect)
        end

        -- Only When It Appears Is Its Owner The Source
        RunEvent(changed, 'onspawn', this, owner, unit, unit, Change(context, { span = false }), levels)
        RunEvent(changed, 'onframe', this, unit, unit, unit, Change(context, { span = span or false, isEachStep = true }), levels)
        ApplyAuras(changed, this, unit, Change(context, { span = span or false }), levels)

        if span ~= nil then
            RunEvent(changed, 'onexpired', this, unit, unit, unit, Change(Delay(context, span), { span = false }), levels)
        end

        RunEvent(changed, 'ondeath', this, unit, nil, unit, Change(AddCondition(context, 'ondeath'), { span = false, isByDeath = true }), levels)
        RunEvent(changed, 'onkilled', this, unit, nil, unit, Change(AddCondition(context, 'onkilled'), { span = false, isByDeath = true }), levels)
        AddUnreadEvents(changed, unitEvents)
    end)
end

shared.IsLeftOut = IsLeftOut
shared.ReadLifetime = ReadLifetime
shared.SpawnAffector = SpawnAffector
shared.SpawnLinearAffector = SpawnLinearAffector
shared.SpawnProjectile = SpawnProjectile
shared.SpawnUnit = SpawnUnit
