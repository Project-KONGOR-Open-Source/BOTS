-- Whom An Ability Meets, And The Effects That "knowledge.lua" Has Found

local object = getfenv(0).object
local shared = object.knowledge.shared

local Calculate, Copy, IsBelowZero, IsSame, IsZero, MakeList, MakeSet = shared.Calculate, shared.Copy, shared.IsBelowZero, shared.IsSame, shared.IsZero, shared.MakeList, shared.MakeSet
local MakeUnknown, MakeValue, ReadNumbers = shared.MakeUnknown, shared.MakeValue, shared.ReadNumbers

-- Everybody Who Can Be Met Has A "role", Which Is What "on" Says Of An Effect, And A "side": "self", "ally", "enemy", Or "any"; A Place Has The Role "place"
-- Whatever Is No Hero Has The Role "unit", And "isUnknown" If It Could Be One After All, Because Nobody Knows The Name Of The Target Scheme

local user = { role = 'self', side = 'self', around = 'self' }

-- Returns The Heroes To Whom A Target Scheme Applies, As Seen By The One Who Uses It, By The Words Of Which The Names Of All Schemes Are Made
local schemes = {}

local function GetScheme(name)
    local scheme = schemes[name]

    if scheme == nil then
        local words = {}

        -- Some Have Another One For Each Level
        for word in name:gmatch('[^_,]+') do
            words[word] = true
        end

        local meansOthers = words.targets and not words.willing and not words.teleport
        local meansHeroes = (meansOthers or words.units or words.heroes or words.objects or words.mainheroes or words.onlymainheroes or words.things or name == 'all')
            and not (words.nonhero or words.npc or words.summoned or words.neutral or words.nonvisible)

        scheme = { isKnown = meansHeroes or words.creeps or words.nonhero or words.npc or words.summoned or words.neutral or words.buildings or words.towers
            or words.trees or words.corpses or words.gadgets or words.gadget or words.illusions or words.well or words.structure or words.markers or words.nothing or words.null }
        scheme.isUncertain = words.melee or words.ranged or words.stationary or words.injured or words['not'] and words.rooted

        if name == 'self' or name == 'owner' or name == 'owned' then
            scheme.isKnown = true
            scheme.self = true
        elseif words.my then
            -- Some Leave Out The Hero Itself, And Mean Nothing But Its Creeps And Helpers
            scheme.self = meansHeroes and not words.other
        elseif meansHeroes then
            local isForAll = not (words.enemy or words.ally or words.allied or words.friendly) and not words.self
            local isWithFriends = isForAll or words.ally or words.allied or words.friendly or words.willing

            scheme.enemy = isForAll or words.enemy
            scheme.ally = isWithFriends
            scheme.self = words.self or isWithFriends and not words.other and not meansOthers
        end

        schemes[name] = scheme
    end

    return scheme
end

-- Returns What The Target Is To The Source, And Nothing If That Depends On Whom The Ability Is Used On
local function GetRelation(source, target)
    if target.side == 'any' then
        return nil
    elseif source == target or source.side == 'self' and target.side == 'self' then
        return 'self'
    end

    return (source.side == 'enemy') == (target.side == 'enemy') and 'ally' or 'enemy'
end

-- Returns Whether Two Friends Can Be One And The Same, Which Nobody Knows Of Those Who Are Met By Different Areas
local function CanBeSame(source, target)
    return source ~= target and source.side == target.side and source.side ~= 'self'
end

-- Returns Whether A Target Scheme Applies, Or Nothing If A Match Decides It
local function IsInScheme(name, source, target)
    if name == nil or name == '' then
        return true
    end

    local scheme = GetScheme(name:lower())
    local relation = GetRelation(source, target)

    if target.role == 'unit' then
        return nil
    elseif not scheme.isKnown then
        return nil
    elseif relation == nil then
        if scheme.enemy and scheme.ally then
            return not scheme.isUncertain or nil
        elseif scheme.enemy or scheme.ally then
            return nil
        end

        return false
    elseif not scheme[relation] then
        return false
    end

    return not scheme.isUncertain or nil
end

-- Notes That The Ability Does Something Which No Effect Tells
local function AddUnread(name)
    if not shared.walk.isUnread[name] then
        shared.walk.isUnread[name] = true
        table.insert(shared.walk.unread, name)
    end
end

-- Returns Whoever Is Met Within A Radius Of A Place, Or Nothing If That Cannot Be A Hero; The Hero Itself Comes Second If It Is Met Besides Its Enemies, But Without Its Friends
local function MakeArea(place, radius, schemeName, source, fields)
    local scheme = GetScheme((schemeName or ''):lower())
    local isTurned = source.side == 'enemy'
    local isEnemy, isAlly = scheme.enemy, scheme.ally

    if isTurned then
        isEnemy, isAlly = scheme.ally or scheme.self, scheme.enemy
    end

    if not isEnemy and not isAlly and not (scheme.self and not isTurned) then
        -- The Names That Say Nothing Are Mostly Those Of Helpers That An Ability Makes For Itself
        if not scheme.isKnown and (schemeName or '') ~= '' then
            AddUnread('units: ' .. schemeName)
        end

        return nil
    end

    -- An Area Around Each Unit In Another One, Or Somewhere In It, Reaches Further
    local reach = place.reach ~= nil and Calculate('add', place.reach, radius) or radius
    local area = Copy(fields or {}, { around = place.around or 'target', radius = reach, reach = reach, isRandom = place.isRandom or fields ~= nil and fields.isRandom or nil })
    local hero = nil

    if isEnemy then
        local way = place.role == 'line' and place or place.way

        area.role = way ~= nil and 'line' or 'area'
        area.side = isAlly and 'any' or 'enemy'

        if way ~= nil then
            area.length = way.length
            area.speed = way.speed
        end

        if scheme.self and not isAlly and not isTurned then
            hero = Copy(user, { areaDuration = area.areaDuration })
        end
    elseif isAlly then
        area.role = 'allies'
        area.side = 'ally'
        area.isForOthers = area.around == 'self' and not isTurned and not scheme.self or nil
    else
        return Copy(user, { areaDuration = area.areaDuration })
    end

    return area, hero
end

-- What The Attributes Of A State, An Ability, Or An Item Do To Its Unit: The First Strengthen It When They Are Above Zero, And The Second When They Are Below
local strengths = MakeSet([[
    agility armor armormultiplier attackrange attackspeed basedamagemultiplier castspeed criticalchance damage deflection deflectionchance evasion
    healthregen healthregenmultiplier healthregenpercent incominghealmultiplier intelligence lifesteal magicarmor magicarmormultiplier manaregen
    attackspeedmultiplier criticalmultiplier manaregenmultiplier manaregenpercent maxhealth maxhealthmultiplier maxmana maxmovespeed movespeed
    movespeedmultiplier slowresistance strength totaldamagemultiplier totalhealmultiplier
]])
local weaknesses = MakeSet('attackspeedslow debuffdurationmultiplier healthregenreduction incomingdamagemultiplier manaregenreduction misschance stunneddurationmultiplier')
local protections = MakeSet('invulnerable truestrike unkillable')
local exposures = MakeSet('revealed sighted')

local disables = {
    stunned = 'stunned', silenced = 'silenced', disarmed = 'disarmed', perplexed = 'perplexed', restrained = 'restrained',
    immobilized = 'immobilised', immobilized2 = 'immobilised'
}

-- Many Immunities Only Keep An Effect From Coming Twice; These Keep Others Away
local immunities = MakeSet('MagicImmunity1 PhysicalImmunity AttackImmunity DisableImmunity AllImmunity')

-- The Attributes That Change Nothing For A Fight, Or That Are Read Elsewhere; Any Other One That No Effect Tells Is Noted As Unread
local plainAttributes = MakeSet([[
    actiontype baselevel castactiontime casttime channeltime condition cooldowntime disabled forcerange impactdelay impactinterval ischanneling key manacost
    maxlevel modifierkey modifierkey2 modpriority modprioroity name projectile range radius targetradius targetscheme

    activatescheme allowautocast allowoutofboundscast allowoutofrangecast allowoutofrangecastonposition attackoffset autotoggleoffwhendisabled cooldowntype
    counter counterpercharge deferchannelcost deferchannelimpact dontspendmanacost doubleactivate exclusive frontqueue ignorecooldown ignoreinvulnerable
    ignorepets inheritmovement initialcharges keeptoggleonwhendead maxaccumulator maxcharges nobreakchannel noforce nonaggressive noninterrupting
    nopassivebroken noperplex norangeclamp noshuffle nosilence nostopanim nostun notargetignoreinvulnerable notargetradius notargetscheme noturntotarget
    proxyselectionmethod proxyselectionradius proxytargetscheme storepetsonplayer targetoffset targetpriorities usepathforrange useproxy

    allowtransfer alwaystransmitdata casteffecttype deathpersist duration effecttype frozen hidden inheritstatemodifierwhencopy inheritvisibilityfromowner
    life lifetime modifier noassist norefresh priority propagatetoillusions proxyeffecttype serverentity stunneddurationunmodifiable

    armorduration armormid armormidpos magicarmorduration magicarmorend magicarmormid magicarmormidpos movespeedduration movespeedmid movespeedmidpos
    movespeedslowduration movespeedslowend movespeedslowmid movespeedslowmidpos

    buildingwalking cliffwalking deniable treewalking unitwalking

    allowcomponentsubstitutes allowdisassemble allowsharing autoassemble bindonpickup canusewardslot carryscheme category chargecost clonescheme components
    cost destroyonempty dropondeath initialstock initialstockdelay maxowned maxstock new nodrop nopurchase nosell nostash nosteal passcharges rechargeable
    requiredlevel restockdelay shopaccess undestroyable unlockstash

    anim areacastmaterial bridgeeffect casteffect checkcostinvalidstr checkcostinvalidvoice conecastmaterial conecastrange conecastwidth description
    displaylevel displayname dontshowhovercast dontshowpersistentindicator dynamicprecache effectdescription effectinheritsstart effectkey0 effectkey1
    effectkey2 effectkey3 forceanim hidehealthbar hoverareacastrange icon impacteffect interface ishidden keyeffect1 keyslot linecastmaxrange linecastrange
    linecastwidth maxlinecastrange model negativeeffect norender noresponse notargetmaterial notooltooltip novoiceresponse passiveeffect persistareacast
    portraitcampos proxytargetmaterial renderonunitnotrendered responsetype shield showareacast showconecast showlinecast showneutralspawnblockrange
    showrangeandradiusintooltip statuseffectheader statuseffectheader2 statuseffecttooltip statuseffecttooltip2 statuseffecttooltip3 subslot targetmaterial
    usespamstyle visibility

    morphattackactioneffect morphattackimpacteffect morphattacknumanims morphattackoffset morpheffectscale morphmapicon morphmapiconsize morphmodel
    morphmodelscale morphpreglobalscale morphpriority
]])

local function Put(effect, field, value)
    if value == nil then
        return
    end

    effect[field] = value.known

    if value.unknown ~= nil then
        effect.unknown = effect.unknown or {}
        effect.unknown[field] = value.unknown
    end
end

-- Adds An Effect On Whoever Is Met, With What Its Context Says About When And Where
local function AddEffect(kind, target, context, fields)
    if target == nil or target.role == 'unit' or target.role == 'place' and kind ~= 'summon' then
        return nil
    end

    local effect = fields or {}

    effect.kind = kind
    effect.on = target.role == 'place' and (target.around == 'self' and 'self' or 'target') or target.role
    effect.trigger = context.trigger
    effect.condition = context.condition
    effect.isByDeath = context.isByDeath
    effect.chance = context.chance
    Put(effect, 'within', context.within)
    Put(effect, 'delay', context.delay)
    Put(effect, 'speed', context.speed or target.speed)
    Put(effect, 'impactDistance', context.impactDistance)

    if target.radius ~= nil and target.role ~= 'self' then
        Put(effect, 'length', target.length)
        Put(effect, 'radius', target.radius)
        Put(effect, 'radiusAtStart', target.radiusAtStart)
        Put(effect, 'arc', target.role ~= 'line' and target.arc or nil)
        Put(effect, 'targetCount', target.targetCount)

        effect.around = target.around
        effect.isForOthers = target.isForOthers
    end

    if target.areaDuration ~= nil and effect.duration ~= target.areaDuration.known and target.role ~= 'line' then
        Put(effect, 'areaDuration', target.areaDuration)
        effect.isOnce = target.isOnce
    end

    effect.state = context.stateName
    effect.side = context.side
    effect.isForAll = target.side == 'any' and target.role ~= 'target' and kind ~= 'sight' or nil

    if context.unknownLevel then
        effect.unknown = effect.unknown or {}
        effect.unknown.level = context.unknownLevel
    end

    local counted = kind == 'summon' and 'count' or effect.amount ~= nil and kind ~= 'push' and kind ~= 'move' and 'amount' or nil

    -- What Is Done To Somebody Else For Each One That Is Met Comes As Often As There Are Such Units
    if counted ~= nil and (context.isInLoops or context.loop ~= nil and target.loop ~= context.loop) then
        effect.unknown = effect.unknown or {}
        effect.unknown[counted] = Copy(effect.unknown[counted] or {}, { impacts = false })
    end

    table.insert(shared.walk.effects, effect)
    shared.walk.origins[effect] = { state = context.state, former = context.formerState, giver = context.giver }

    return effect
end

-- Adds An Effect With An Amount, Which Is That Of All Its Hits Together, Or Of All The Time For Which It Goes On
local function AddAmount(kind, target, context, amount, fields)
    if target == nil or IsZero(amount) then
        return
    end

    local effect = fields or {}
    local isSpread = false

    if amount.isPerSecond then
        if context.span ~= nil and not IsZero(context.span) then
            amount = Calculate('mult', amount, Calculate('div', context.span, MakeValue(1000)))
            Put(effect, 'duration', context.span)
            isSpread = true
        else
            effect.isPerSecond = true
        end
    elseif context.isEachStep then
        -- What Happens In A Step Without Regard To Its Length Is Kept From Happening In Each Of Them By Something That A Match Decides
        amount = Calculate('mult', amount, MakeUnknown('hits'))
        Put(effect, 'duration', context.span)
        isSpread = true
    elseif context.hits ~= nil then
        amount = Calculate('mult', amount, target.isRandom and MakeUnknown('hits') or context.hits)

        if context.hits.unknown == nil then
            Put(effect, 'hits', context.hits)
            Put(effect, 'duration', context.hitDuration)
        end

        isSpread = true
    elseif target.isRandom then
        amount = Calculate('mult', amount, MakeUnknown('hits'))
    end

    Put(effect, 'amount', amount)

    if isSpread and target.areaDuration ~= nil and context.isInArea then
        target = Copy(target, {})
        target.areaDuration = nil
    end

    AddEffect(kind, target, context, effect)
end

-- Returns What Attributes Do To The Unit Of A State, An Ability, Or An Item, Or Nothing If They Do Nothing To It; The Names Of Those That Are Not Read Come Second
local function ReadChanges(attributes, levels)
    local effect, unread = {}, {}
    local hasFound = false

    local function PutInto(field, name, content)
        effect[field] = effect[field] or {}
        effect[field][name] = content
        hasFound = true
    end

    for name, text in pairs(attributes) do
        local isPerCharge = name:sub(-9) == 'percharge'
        local field = isPerCharge and name:sub(1, -10) or name:match('^(.-)start$') or name

        if disables[name] ~= nil then
            if text == 'true' then
                PutInto('disables', disables[name], true)
            end
        elseif protections[name] then
            if text == 'true' then
                PutInto('strengthens', name, true)
            end
        elseif exposures[name] then
            if text == 'true' then
                PutInto('weakens', name, true)
            end
        elseif name == 'stealthtype' and text ~= '' or name == 'immunitytype' and immunities[text] then
            PutInto('strengthens', name, text)
        elseif field == 'movespeedslow' or strengths[field] or weaknesses[field] then
            local value = ReadNumbers(text, levels)

            -- Of What Changes As Time Goes By, Only The Beginning Is Told, Except For A Slow
            if name:sub(-5) == 'start' and field ~= 'movespeedslow' then
                table.insert(unread, name)
            end

            if value ~= nil and not IsZero(value) then
                local known = isPerCharge and MakeList(0) or value.known

                if field == 'movespeedslow' then
                    field = 'slow'
                    effect.slow = effect.slow or known
                    hasFound = true
                else
                    PutInto((strengths[field] ~= nil) == IsBelowZero(value) and 'weakens' or 'strengthens', field, known)
                end

                if isPerCharge then
                    effect.unknown = effect.unknown or {}
                    effect.unknown[field] = { charges = value.known }

                    -- The Same Attribute Can Have A Part That Does Not Depend On Charges
                    local whole = ReadNumbers(attributes[name:sub(1, -10)], levels)

                    if whole ~= nil then
                        if field == 'slow' then
                            effect.slow = whole.known
                        else
                            PutInto((strengths[field] ~= nil) == IsBelowZero(value) and 'weakens' or 'strengthens', field, whole.known)
                        end
                    end
                end
            end
        elseif not plainAttributes[name] and text ~= '' and text ~= 'false' and tonumber(text) ~= 0 then
            table.insert(unread, name)
        end
    end

    if effect.slow ~= nil and attributes.movespeedslowstart ~= nil and attributes.movespeedslowend ~= nil then
        local first, last = ReadNumbers(attributes.movespeedslowstart, levels), ReadNumbers(attributes.movespeedslowend, levels)

        if not IsSame(first, last) then
            effect.slowAtEnd = last.known
        end
    end

    return hasFound and effect or nil, unread
end

shared.AddAmount = AddAmount
shared.AddEffect = AddEffect
shared.AddUnread = AddUnread
shared.CanBeSame = CanBeSame
shared.GetRelation = GetRelation
shared.GetScheme = GetScheme
shared.IsInScheme = IsInScheme
shared.MakeArea = MakeArea
shared.Put = Put
shared.ReadChanges = ReadChanges
shared.user = user
