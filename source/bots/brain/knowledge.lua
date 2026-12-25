-- What Every Ability And Every Item Does, Read From The Game's Own Definitions, So That No Other File Has To Know One By Name

-- "Read" Returns A Table That Holds Nothing About A Match, And FALSE For What Has No Definition; It Is Shared, So Nobody May Change It:
--     use             How It Is Used: "unit", "position", "line", "unitAndLine", "self", "toggle", Or "passive"
--     targets         The Target Scheme Of The Units It Can Be Used On, In Lower Case, Or Nothing
--     levels          The Highest Level
--     cooldown, manaCost, range, castTime, castActionTime, channelTime
--                     What The API Calls By These Names, Or Nothing Where The Definition Has None; What Something Else Than Its Use Sets Off Does Not Come Again Before Its Cooldown Is Over Either
--     effects         What It Does To A Hero That It Meets, In No Particular Order
--     unread          The Names Of Whatever Else It Does, Which No Effect Tells: Of Actions, Events, And Attributes
--                     Further "repetition" If It Begins Again And Again, "depth" If It Is Too Long To Follow, And "error" If It Could Not Be Read At All
--     projectiles, areas
--                     Lists Of The Names Of The Projectiles And The Areas That Come From It, By Which Somebody Who Sees One Can Tell What Was Used
--     modifiers       A Set Of The Modifiers That Would Change Any Of This, Which "Read" Takes As Its Second Parameter To Tell What It Does With Them
--                     With One That Brings A Second Use, "target" Still Means The Unit That The First Use Was On
--                     One That Has No Effect But Makes Such A Modifier Hold For Others Has "modifierkey" In "unread"
--
-- Each Number Is A List With One Value For Each Level, Of Which The Last Holds For Any Level Above As Well; Times Are In Milliseconds, And Distances And Speeds Are Those Of The Map
--
-- An Ability Does Exactly What Its Effects Say If "unread" Is Empty And No Effect Has "unknown" Or "condition", And Does Nothing To A Hero If "effects" Is Empty Too
-- What It Does Only To Creeps, Bosses, Buildings, Trees, Copies, Or The Hero's Own Units Is Neither In "effects" Nor In "unread"
-- One That Is Disabled Is Told Like Any Other
--
-- An Effect Always Has The First Three Of These Fields, And The Others Where They Mean Something:
--     kind            "damage", "heal", "mana", "state", "push", "move" Of The Hero By Itself, "summon", "sight", "dispel" Of States, "interrupt" Of What Is Channelled, "disjoint" From The Projectiles On Their Way, Or "block" Of A Hit
--     on              "target", "area" And "line" For The Enemies In Them, "allies" For The Allies In Either, Or "self"
--     delay           From The Moment At Which The Cast Takes Effect, Without The Flight Of A Projectile
--     isForAll        TRUE If An Area Or A Line Meets Allies As Well As Enemies
--     isForOthers     TRUE If The Target Itself Is Left Out, Or The Hero Itself Where "on" Is "allies" And "around" Is "self"
--     side            "enemy" Or "ally" If It Only Comes When The Ability Is Used On One Of Them, Although It Can Be Used On Both
--     speed           Of The Projectile, The Area, Or The Hero That Has To Arrive First
--     impactDistance  How Close It Has To Come, If That Is Much
--     around          Where The Area Has Its Centre, Or The Line Its Beginning: "self" For Wherever The Hero Is By Then, Which Can Be Where A "move" Has Brought It, Or "target" For The Chosen Unit Or Position; For The Use "self" With A "range", That Is The Place So Far Ahead
--     radius          How Far It Reaches At Most, Which Is "math.huge" If That Is Everywhere, And For A Line Half Its Width; "radiusAtStart" Is There If It Changes
--     arc             The Angle In Which It Meets Anybody, Half Of It On Each Side Of Where The Hero Looks, If That Is Not Everywhere
--     length          Of A Line; Without It, The Line Ends At The Target, Or At The Hero Or At The Second Chosen Position If It Begins There
--     areaDuration    How Long An Area Stays To Catch Whoever Is In It Or Comes Into It
--     isOnce          TRUE If Such An Area Meets Everybody Only Once; Otherwise What It Does Begins Again As Long As Somebody Is There
--     targetCount     How Many Units It Meets At Most, Apart From Some That Stand Side By Side
--     amount          Of Damage, Healing, Or Mana Altogether, Where Mana That Is Taken Is Below Zero; For A Push The Distance, Which Is Below Zero Towards Its Source
--     type            Of The Damage: "Magic", "Physical", "SuperiorMagic", "SuperiorPhysical", Or "None" If No Armour Counts
--     duration        Of A State, A Push, A Summoned Unit, Or Sight, And For An Amount The Time Over Which It Is Spread
--     hits            In How Many Parts The Amount Comes, Or How Often A State Comes Again, Each Time After "interval"
--     isPerSecond     TRUE If The Amount Is That Of One Second, Because Nobody Knows For How Long It Goes On
--     state           The Name Of The State That Brings It
--     isAgain         TRUE If The Amount Is Not For Whoever Has Got The Same State From One Of The Effects Before It
--     disables        A Set Of "stunned", "silenced", "disarmed", "immobilised", "perplexed", And "restrained"
--     slow            The Part Of Its Speed That A Unit Loses, Which Falls Or Rises To "slowAtEnd" If That Is There
--     strengthens, weakens
--                     What Else The State Changes For Its Unit, By The Name And With The Value That The Definition Has; "incomingdamagemultiplier" And "outgoingdamagemultiplier" Are The Change Of All Damage
--                     "revealed" In "weakens" Means That No Invisibility Hides The Unit, And "sighted" That The Hero's Team Sees It Wherever It Is
--     removes         The Type Of States That Are Dispelled
--     unit            The Name Of The Definition Of A Summoned Unit, Whose Own Attacks And Abilities Are Not Told; "count" Is How Many Come
--     isIllusion      TRUE For A Summoned Copy Of A Hero
--     trigger         What Sets It Off If It Does Not Come From The Use: "always", "attack", "attacked", "hitting" With An Attack Or A Spell, "hit" By One, "damage", "damaged", "kill", "death", Or The Name Of Another Event Without Its "on"
--     within          For How Long After The Use The Trigger Counts
--     condition       A Text For People, There If It Only Happens When Something Holds That A Match Decides; "chance" Is How Likely, If The Definition Says So
--     unknown         The Fields With A Part That Is Worked Out During A Match
--
-- A Field In "unknown" Has What Must Be Added To The Known Part: The Name Of A Value Of The Match, With The Factors It Is Multiplied By, Or With FALSE If It Counts In Another Way
-- An "amount" Of 10 With "unknown.amount.target_health" Of 0.05 Is 10 And A Twentieth Of The Target's Health; "source_" Always Means Whoever Uses The Ability, And "target_" The Unit It Meets
-- "charges" There Means The Charges That Have Been Collected, "hits" How Often It Meets The Unit, "impacts" How Many Units It Meets, "arrival" The Time Until Something Has Got There, And "random" A Number From Nothing To One
-- "param" Means That The Known Part Is That For The First Unit It Meets, Or The First Time, And "accumulator" Something That It Has Counted
-- What "level" Has There Is The Name Of The Level At Which The Values Really Are, Such As "ability_level" For That Of Another Ability Of The Hero
-- "removal" Means That Something Else Ends A State: The Known Time Beside It Is The Longest, Or There Is None If It Is Zero, And An Amount Over This Time Is The Most
-- What Is Unknown In "strengthens" Or "weakens" Stands In "unknown" By The Name That It Has There
--
-- "GetEffects" And "GetUse" Tell The Same For An Ability Or An Item Of The Bot As It Is Now, With A Number In The Place Of Each List
-- "Update" Reads Ahead In Each Frame What Will Be Asked For; Whatever Is Asked For Earlier Is Read At Once, Which Can Take Longer Than A Frame Should

local object = getfenv(0).object

object.knowledge = {}

local knowledge = object.knowledge

-- How Many Definitions Are Followed From One To The Next
local deepest = 5

-- The Match Goes On In Steps Of This Length, In Milliseconds
local stepLength = HoN.GetFrameLength()

-- What A Bot Has Read While It Had No Team Brain
local ownReadings = {}

-- From This Distance On, It Matters How Close A Projectile Has To Come, In Game Units
local leastImpactDistance = 100

-- The Reading In Progress, With What It Has Found So Far
local walk = nil

-- Reading A Definition Takes As Long As Many Actions Of A Script, And In One Frame There Is Time For One Of Them
local stepsPerFrame = 30
local stepsPerDefinition = 30

-- How Often The Bots Look For Something That They Have Not Read Yet
local readingInterval = 1000

-- The Places Of A Hero's Abilities In Its Definition
local lastAbilitySlot = 8

-- The Coroutine That Reads Ahead, And The Steps Of This Frame
local reader, workDone = nil, 0

local uses = {
    target_entity = 'unit', attack = 'unit', target_dual = 'unit', target_dual_position = 'unit',
    target_position = 'position', target_cursor = 'position',
    target_vector = 'line',
    target_entity_vector = 'unitAndLine',
    no_target = 'self', target_self = 'self', self_position = 'self', facing = 'self', global = 'self',
    toggle = 'toggle', attack_toggle = 'toggle',
    passive = 'passive'
}

local function MakeSet(text)
    local set = {}

    for word in text:gmatch('%S+') do
        set[word] = true
    end

    return set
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

-- The Events Of An Ability Or An Item That Come From Its Use Are Read One By One, And Those Which Nobody Has To Know Are Left Out Here
local ignoredEvents = MakeSet([[
    activatecost checkcost checktriggeredcost ondoubleactivate onabilityfinish onassist oncancel onchannelbreak ondisjointed ondropped onimpactinvalid onmapexit onorderdisjointed
    onownerrespawn onpickup onprecost onpremove onready onrelease onrespawn onsold ontoggleoff onupgrade
]])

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

-- The Events That Are Read For Each Kind Of Definition, Besides Those Which Something Else Sets Off
local toolEvents = MakeSet('onstart onaction onpreimpact onimpact oncomplete ontoggleon onchannelstart onchannelframe onchannelend onspawn')
local stateEvents = MakeSet('onspawn oninflict onframe onimpact onexpired onrefresh onchannelstart onchannelend')
local affectorEvents = MakeSet('onspawn onframe oninterval onimpact onframeimpact onexpired onchannelend')
local projectileEvents = MakeSet('onspawn ontouch onimpact ondeath onexpired')
local unitEvents = MakeSet('onspawn onframe onexpired ondeath onkilled')

-- What Holds For The Units Of A Fight As Long As Nothing Else Is Known: The Hero Is Alive, Is No Copy, And Is In No State Yet
local certainTypes = MakeSet('alive all hero organic persistent player_controlled unit visible')
local uncertainTypes = MakeSet('agility full intelligence melee moving ranged strength owned')

-- The Values Of A Match That Are The Same As Long As Nothing Special Goes On, Such As An Attack That Is An Ability Itself, Or One That Has Bounced From Somebody Else
local usualValues = { bounce_count = 0, combat_attackability = 0, combat_negated = 0, dispelled = 0, player_mastery_level = 0, player_restrict_teleport_effect = 0 }

-- Counts The Work That Is Done, And Goes On In The Next Frame If That Was Enough For This One And The Reading Is One That Nobody Waits For
local function Work(steps)
    workDone = workDone + steps

    if workDone >= stepsPerFrame and reader ~= nil and coroutine.running() == reader then
        local current = walk

        coroutine.yield()
        -- Something Else Can Have Been Read In The Meantime
        walk = current
    end
end

local function GetReadings()
    -- The Team's Brain Has No Other One, And Uses Its Own Readings, Which Are Those Of Its Bots
    local readings = (HoN.GetTeamBotBrain() or object).readings or ownReadings

    -- No Definition Has This Name, So It Is Never Taken For A Unit's
    readings.knowledge = readings.knowledge or { definitions = {}, abilities = {}, readingTime = 0 }

    return readings.knowledge
end

-----------------------------------------------------------------------------
-- Definitions
-----------------------------------------------------------------------------

-- Returns A Definition Without Its Looks, With Its Events, Auras, And Modifiers Apart, Or FALSE
local function GetDefinition(typeName)
    local definitions = GetReadings().definitions
    local definition = definitions[typeName]

    if definition == nil then
        Work(stepsPerDefinition)

        local source = HoN.GetDefinition(typeName)

        definition = source ~= nil and { name = typeName, tag = source.name:lower(), attributes = source.attributes, events = {}, auras = {}, modifiers = {}, order = {} }
        definitions[typeName] = definition

        for _, child in ipairs(definition and source.children or {}) do
            local name = child.name:lower()

            if name == 'modifier' then
                table.insert(definition.modifiers, child)
            elseif name == 'aura' then
                table.insert(definition.auras, child)
            elseif name:sub(1, 2) == 'on' and not ignoredEvents[name] then
                if definition.events[name] == nil then
                    table.insert(definition.order, name)
                end

                definition.events[name] = child
            end
        end
    end

    return definition
end

-- Returns The Definition As It Is With The Modifiers That Hold, In The Order Of Their Priorities
-- An Attribute Is Only Replaced By One With A Higher Priority, And So Is An Aura By One Of The Same Name, While Of Two Scripts For The Same Event The Later One Counts
local function ApplyModifiers(definition, Holds)
    local holding = {}

    for index, modifier in ipairs(definition.modifiers) do
        if Holds(modifier) then
            table.insert(holding, { modifier = modifier, index = index, priority = math.floor(tonumber(modifier.attributes.modpriority) or 1) })
        end
    end

    if #holding == 0 then
        return definition
    end

    table.sort(holding, function(first, second)
        if first.priority ~= second.priority then
            return first.priority < second.priority
        end

        return first.index < second.index
    end)

    local changed = { name = definition.name, tag = definition.tag, attributes = {}, events = {}, auras = {}, order = {} }
    local priorities, auraPriorities = {}, {}

    for name, value in pairs(definition.attributes) do
        changed.attributes[name] = value
    end

    for _, name in ipairs(definition.order) do
        changed.events[name] = definition.events[name]
        table.insert(changed.order, name)
    end

    for _, aura in ipairs(definition.auras) do
        table.insert(changed.auras, aura)
    end

    for _, held in ipairs(holding) do
        for name, value in pairs(held.modifier.attributes) do
            if held.priority > (priorities[name] or definition.attributes[name] ~= nil and 0 or -1) then
                changed.attributes[name] = value
                priorities[name] = held.priority
            end
        end

        for _, child in ipairs(held.modifier.children) do
            local name = child.name:lower()

            if name == 'aura' then
                local auraName = child.attributes.name or ''
                local former = nil

                -- One Without A Name Never Takes The Place Of Another
                for index, aura in ipairs(auraName ~= '' and changed.auras or {}) do
                    former = aura.attributes.name == auraName and index or former
                end

                if former == nil or held.priority > (auraPriorities[auraName] or 0) then
                    table.remove(changed.auras, former or #changed.auras + 1)
                    table.insert(changed.auras, child)
                    auraPriorities[auraName] = held.priority
                end
            elseif name:sub(1, 2) == 'on' and not ignoredEvents[name] then
                if changed.events[name] == nil then
                    table.insert(changed.order, name)
                end

                changed.events[name] = child
            end
        end
    end

    return changed
end

-----------------------------------------------------------------------------
-- Values
-----------------------------------------------------------------------------

-- A Value Has Its Known Part For Each Level, And For Each Value Of The Match That Counts Too, The Factors For Each Level, Or FALSE If It Counts In Another Way
-- "isPerSecond" Marks A Value Which Counts Again In Each Step By The Length Of The Step, And "assumed" Is What A Condition May Expect Of An Unknown One

local function MakeList(number)
    local list = {}

    for level = 1, walk.levels do
        list[level] = number
    end

    return list
end

local function MakeValue(number)
    return { known = MakeList(number) }
end

local function MakeUnknown(name)
    return { known = MakeList(0), unknown = { [name] = MakeList(1) } }
end

local calculations = {
    add = function(first, second) return first + second end,
    sub = function(first, second) return first - second end,
    mult = function(first, second) return first * second end,
    div = function(first, second) return second ~= 0 and first / second or 0 end,
    min = math.min,
    max = math.max,
    pow = function(first, second) return first ^ second end,
    mod = function(first, second) return second ~= 0 and first % second or 0 end,
    set = function(_, second) return second end,
    sqrt = function(first) return math.sqrt(math.max(first, 0)) end,
    log = function(first) return first > 0 and math.log(first) or 0 end,
    floor = math.floor,
    ceil = math.ceil,
    round = function(first) return math.floor(first + 0.5) end
}

local function CalculateLists(Calculate, first, second)
    local list = {}

    for level = 1, walk.levels do
        list[level] = Calculate(first[level], second[level])
    end

    return list
end

local function Calculate(operation, first, second)
    local operate = calculations[operation]

    if operate == nil then
        return first
    end

    local result = { known = CalculateLists(operate, first.known, second.known), isPerSecond = first.isPerSecond or second.isPerSecond }

    if (first.assumed ~= nil or second.assumed ~= nil) and not first.isAtMost and not second.isAtMost then
        result.assumed = CalculateLists(operate, first.assumed or first.known, second.assumed or second.known)
    end

    if first.unknown == nil and second.unknown == nil then
        return result
    end

    result.unknown = {}

    if operation == 'add' or operation == 'sub' then
        for name, factors in pairs(first.unknown or {}) do
            result.unknown[name] = factors
        end

        for name, factors in pairs(second.unknown or {}) do
            local former = result.unknown[name]

            if former == nil then
                result.unknown[name] = factors and CalculateLists(operate, MakeList(0), factors)
            else
                result.unknown[name] = former and factors and CalculateLists(operate, former, factors)
            end
        end
    elseif second.unknown == nil and (operation == 'mult' or operation == 'div') or first.unknown == nil and operation == 'mult' then
        local scaled, scale = first, second.known

        if first.unknown == nil then
            scaled, scale = second, first.known
        end

        for name, factors in pairs(scaled.unknown) do
            result.unknown[name] = factors and CalculateLists(operate, factors, scale)
        end
    else
        result.known = operation == 'mult' and result.known or MakeList(0)

        for _, value in ipairs({ first, second }) do
            for name in pairs(value.unknown or {}) do
                result.unknown[name] = false
            end
        end
    end

    return result
end

local function IsZero(value)
    if value.unknown ~= nil then
        return false
    end

    for level = 1, walk.levels do
        if value.known[level] ~= 0 then
            return false
        end
    end

    return true
end

-- The Values Of A Match Are Never Below Zero Themselves
local function IsBelowZero(value)
    local lists = { value.known }
    local isBelow = false

    for _, factors in pairs(value.unknown or {}) do
        if not factors then
            return false
        end

        table.insert(lists, factors)
    end

    for _, list in ipairs(lists) do
        for level = 1, walk.levels do
            if list[level] > 0 then
                return false
            end

            isBelow = isBelow or list[level] < 0
        end
    end

    return isBelow
end

local function IsAlike(first, second)
    if type(first) ~= 'table' or type(second) ~= 'table' then
        return first == second
    end

    for name, value in pairs(first) do
        if not IsAlike(value, second[name]) then
            return false
        end
    end

    for name in pairs(second) do
        if first[name] == nil then
            return false
        end
    end

    return true
end

local function IsSame(first, second)
    for level = 1, walk.levels do
        if first.known[level] ~= second.known[level] then
            return false
        end
    end

    return first.unknown == nil and second.unknown == nil and first.isPerSecond == second.isPerSecond
end

-- Splits A Text That Has A Part For Each Level
local function Split(text)
    local parts = {}

    for part in text:gmatch('[^,]+') do
        table.insert(parts, part:match('^%s*(.-)%s*$'))
    end

    return parts
end

-- Returns The Part Of A Text That Counts At Each Level, Where The Last One Is Also That Of All Higher Levels, And There Is None At Level Zero
local function ReadTexts(text, levels)
    local parts = Split(text or '')
    local texts = {}

    for level = 1, walk.levels do
        texts[level] = levels[level] >= 1 and parts[math.min(levels[level], #parts)] or ''
    end

    return texts
end

-- Returns The Value Of An Attribute That Can Only Have Numbers, Or Nothing If It Is Not There
local function ReadNumbers(text, levels)
    if text == nil or text == '' then
        return nil
    end

    local numbers = ReadTexts(text, levels)

    for level = 1, walk.levels do
        numbers[level] = tonumber(numbers[level]) or 0
    end

    return { known = numbers }
end

-- Returns The Same, But Nothing If It Is Zero
local function ReadOrNothing(text, levels)
    local value = ReadNumbers(text, levels)

    return value ~= nil and not IsZero(value) and value or nil
end

-----------------------------------------------------------------------------
-- Who Is Met
-----------------------------------------------------------------------------

-- Everybody Who Can Be Met Has A "role", Which Is What "on" Says Of An Effect, And A "side": "self", "ally", "enemy", Or "any"; A Place Has The Role "place"

local user = { role = 'self', side = 'self', around = 'self' }

local function Copy(source, changes)
    local copy = {}

    for name, value in pairs(source) do
        copy[name] = value
    end

    for name, value in pairs(changes) do
        copy[name] = value
    end

    return copy
end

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
        local meansHeroes = (meansOthers or words.units or words.heroes or words.objects or words.mainheroes or words.things or name == 'all')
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
    if not walk.isUnread[name] then
        walk.isUnread[name] = true
        table.insert(walk.unread, name)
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

-----------------------------------------------------------------------------
-- What Has Been Found
-----------------------------------------------------------------------------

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

    table.insert(walk.effects, effect)
    walk.origins[effect] = { state = context.state, former = context.formerState, giver = context.giver }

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

-----------------------------------------------------------------------------
-- Following What Is Done
-----------------------------------------------------------------------------

-- A Script Runs With Its "environment": Its Object, Its Source, Its Target, Its Variables, And The Context, Which Says What Has To Happen First; Contexts Are Never Changed, Only Copied

local Execute, RunEvent, ApplyState, ApplyAuras, SpawnUnit

local tests = {}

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
                walk.modifiers['condition ' .. condition] = true

                return walk.keys['condition ' .. condition] == true
            end

            return condition == 'hero' and bearer ~= nil and bearer.role ~= 'unit'
        elseif key ~= '' then
            walk.modifiers[key] = true
        end

        return key ~= '' and (walk.keys[key] == true or this.keys[key] == true)
    end
end

-- Returns The Definition Of Something That Appears Because Of The Ability, With The Object Which Its Scripts See, And The Context In Which They Run
local function Appear(typeName, node, environment, unit, owner)
    local context = Enter(environment.context, typeName)
    local definition = context ~= nil and GetDefinition(typeName)
    local isNew = not walk.appeared[typeName:lower()]

    walk.appeared[typeName:lower()] = true

    if not definition then
        return nil
    end

    local names = definition.tag == 'projectile' and walk.projectiles or definition.tag:match('affector$') and walk.areas or nil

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

-- Runs Whatever Waits Until A Script Is Over, Because The Script Goes On To Change The Objects It Has Made
local function Later(environment, Run)
    table.insert(environment.waiting, Run)
end

local function RunWaiting(environment)
    for _, Run in ipairs(environment.waiting) do
        Run()
    end
end

local function MakeEnvironment(this, source, target, place, context, levels)
    return {
        this = this, source = source, target = target, context = context, levels = levels, stack = {}, waiting = {},
        places = { target_entity = place, pos0 = nil },
        variables = { var0 = MakeValue(0), var1 = MakeValue(0), var2 = MakeValue(0), var3 = MakeValue(0), result = MakeValue(0) }
    }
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

-- Runs An Event Of A Definition, If It Has One
function RunEvent(definition, name, this, source, target, place, context, levels)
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

    Execute(event.children, environment)
    RunWaiting(environment)
end

-- Runs The Events Of A State, An Ability, Or An Item That Do Not Come By Themselves
local function RunTriggers(definition, this, bearer, context, levels, known)
    for _, name in ipairs(definition.order) do
        local trigger = triggers[name]

        if trigger ~= nil and trigger ~= 'always' then
            local isDeath = trigger == 'death'
            local other = bearer.side == 'enemy' and Copy(user, { role = 'allies', side = 'ally' }) or { role = 'target', side = 'enemy', around = 'target' }
            local inner = isDeath and context.trigger ~= 'always' and AddCondition(context, name) or Change(context, { trigger = trigger, event = name })

            other.around = bearer.side == 'enemy' and 'target' or other.around
            RunEvent(definition, name, this, bearer, other, other, Change(inner, { span = false, hits = false, isEachStep = false, loop = false, isInLoops = false }), levels)
        elseif trigger == nil and name:sub(1, 10) == 'onactivate' or name == 'onabilityimpact' then
            RunEvent(definition, name, this, bearer, bearer, bearer, Change(context, { trigger = name:sub(3), span = false, hits = false, isEachStep = false, loop = false, isInLoops = false }), levels)
        elseif trigger == nil and not known[name] and HasDeeds(definition.events[name].children) then
            AddUnread(name)
        end
    end
end

-- Adds What A State Does To Its Unit From Now On; Without A Duration, It Stays Until Something Ends It
function ApplyState(typeName, target, duration, node, environment, levels, fields)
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

        local isEndless = span == nil

        -- One That Is Stacked Comes Again Although It Is There, And Some Do Something Each Time That They Are Renewed
        local canRepeat = node ~= nil and node.attributes.stack == 'true' or definition.events.onrefresh ~= nil and HasDeeds(definition.events.onrefresh.children)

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

        local effect, unread = ReadChanges(changed.attributes, levels)

        -- What Is Only For Its Own Helpers Matters To Nobody
        for _, name in ipairs(target.role ~= 'unit' and unread or {}) do
            AddUnread(name)
        end

        if effect ~= nil then
            if not isEndless then
                Put(effect, 'duration', span)
            elseif context.trigger ~= 'always' then
                Put(effect, 'duration', { known = MakeList(0), unknown = { removal = false } })
            end

            local former = environment.context

            -- What Does Not Come From An Area Can Still Come Several Times
            if former.hits ~= nil and former.hits.unknown == nil and not former.isInArea then
                Put(effect, 'hits', former.hits)
                Put(effect, 'interval', Calculate('div', former.hitDuration, Calculate('max', Calculate('sub', former.hits, MakeValue(1)), MakeValue(1))))
            end

            AddEffect('state', target, context, effect)
        end

        for _, key in ipairs(Split(definition.attributes.modifierkey or '')) do
            walk.gives[key] = true
        end

        if effect == nil and target.role == 'self' and (definition.attributes.modifierkey or '') ~= '' and #definition.order == 0 and #definition.auras == 0 then
            -- It Only Tells The Hero's Other Abilities To Do Something Else
            AddUnread('modifierkey')
        end

        RunEvent(changed, 'onframe', this, user, target, target, Change(context, { isEachStep = true }), levels)

        if changed.attributes.channeltime ~= nil then
            context = Change(context, { channelTime = ReadNumbers(changed.attributes.channeltime, levels) })
            RunEvent(changed, 'onchannelstart', this, user, target, target, context, levels)
            RunEvent(changed, 'onchannelend', this, user, target, target, Delay(context, context.channelTime), levels)
        end

        local interval = ReadNumbers(changed.attributes.impactinterval, levels)

        if interval ~= nil and not IsZero(interval) and changed.events.onimpact ~= nil then
            local hits = span ~= nil and Calculate('floor', Calculate('div', span, interval), interval) or MakeUnknown('hits')

            if not IsZero(hits) then
                local hitDuration = Calculate('mult', Calculate('sub', hits, MakeValue(1)), interval)

                RunEvent(changed, 'onimpact', this, user, target, target, Multiply(Delay(context, interval), hits, hitDuration), levels)
            end
        end

        if changed.events.onexpired ~= nil then
            local ending = span ~= nil and Delay(context, span) or Change(context, { delay = Calculate('add', context.delay, { known = MakeList(0), unknown = { removal = false } }) })

            RunEvent(changed, 'onexpired', this, user, target, target, Change(ending, { span = false, state = false, stateName = false, formerState = context.state }), levels)
        end

        -- An Attack Can Find Its State There Already, Which Only Repeats What It Did At First Otherwise
        if context.trigger ~= nil then
            RunEvent(changed, 'onrefresh', this, user, target, target, context, levels)
        end

        ApplyAuras(changed, this, target, context, levels)

        local lasting = isEndless and context.trigger ~= 'always' and { known = MakeList(0), unknown = { removal = false } } or span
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
                environment.context = AddCondition(environment.context, ReadTexts(aura.attributes.condition, levels)[walk.levels])
            end

            if states[1] ~= '' then
                ApplyState(states[1], area, ReadNumbers(aura.attributes.duration, levels), nil, environment, levels)
            end

            -- It Goes Wherever The Unit Goes
            if gadgets[1] ~= '' and area ~= nil then
                SpawnUnit({ name = 'spawnunit', attributes = { name = gadgets[1] }, children = {} }, environment, context.span or nil)
            end

            RunWaiting(environment)
        end
    end
end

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
    local radius = ReadValue(attributes.radius, node, environment)
    local speed = ReadValue(attributes.speed, node, environment)
    local isKept = attributes.istoggle == 'true'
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

        lifetime = lifetime or ReadNumbers(own.lifetime, levels)
        speed = speed or ReadNumbers(own.speed, levels)

        local isEndless = isKept or lifetime ~= nil and lifetime.unknown == nil and lifetime.known[1] < 0 and attributes.ischannel ~= 'true'
        local span = ReadLifetime(node, environment, lifetime)
        local interval = ReadNumbers(own.impactinterval, levels) or MakeValue(0)
        local delay = ReadNumbers(own.impactdelay, levels) or MakeValue(0)
        local intervals = ReadNumbers(own.maxintervals, levels)
        local perTarget = ReadNumbers(own.maximpactspertarget, levels)

        if intervals ~= nil and IsZero(intervals) then
            intervals = nil
        end

        -- An Area Without A Time Of Its Own Ends With Its Last Hit
        if not isEndless and (span == nil or IsZero(span)) then
            span = intervals ~= nil and Calculate('add', delay, Calculate('mult', Calculate('sub', intervals, MakeValue(1)), interval)) or nil

            if span ~= nil and IsZero(span) then
                span = nil
            end
        end

        local radiusAtStart = nil

        if radius == nil then
            radius, radiusAtStart = ReadRadius(own, levels)
        end

        local selection = (own.targetselection or ''):lower()
        local isRandom = selection == 'random_position' or selection == 'random_angle_distance'
        local count = ReadNumbers(own.maxtotalimpacts, levels) or ReadNumbers(own.maximpactsperinterval, levels)
        local from = place

        if place.way ~= nil and not isAttached and context.hits ~= nil then
            -- It Is Left Behind At One Of Many Places On The Way
            from = Copy(place, { isRandom = true })
        elseif span == nil and not isEndless then
            -- It Goes Off Where Something Has Got To, And Not On All Of Its Way
            from = Copy(place, {})
            from.way = place.way ~= nil and place.way.isAhead and place.way or nil
        elseif place.way ~= nil and span ~= nil and place.way.speed ~= nil and not place.way.endsAtUnit then
            local length = Calculate('div', Calculate('mult', place.way.speed, span), MakeValue(1000))

            from = Copy(place, { way = { speed = place.way.speed, length = place.way.length ~= nil and Calculate('min', place.way.length, length) or length } })
        elseif not isAttached and speed ~= nil and not IsZero(speed) and span ~= nil then
            from = { role = 'line', around = place.around, speed = speed, length = Calculate('div', Calculate('mult', speed, span), MakeValue(1000)) }
        end

        local met, hero = nil, nil

        radius = radius or MakeValue(0)

        if isRandom then
            met = { role = 'place', around = place.around, reach = radius, isRandom = true }
        elseif selection == '' then
            -- Without A Choice Of Targets, Only The One It Was Made For Is Hit
            met = place.role ~= 'place' and IsInScheme(own.targetscheme, source, place) ~= false and place or nil
        else
            met, hero = MakeArea(from, radius, own.targetscheme, source, { radiusAtStart = radiusAtStart, targetCount = count ~= nil and not IsZero(count) and count or nil, arc = ReadOrNothing(own.arc, levels) })
        end

        if met ~= nil and (span ~= nil or isEndless) and met.role ~= 'line' then
            met = Copy(met, { areaDuration = span })
            hero = hero and Copy(hero, { areaDuration = span })
        end

        if IsLeftOut(ignored, met) then
            met = Copy(met, { isForOthers = true })
        end

        RunEvent(changed, 'onframe', this, source, place, place, Change(context, { span = span or false, isEachStep = true, isInArea = true }), levels)

        if changed.events.oninterval ~= nil or changed.events.onimpact ~= nil then
            local hits = MakeValue(1)
            local isEachStep = false

            if span ~= nil and IsZero(interval) then
                isEachStep = true
            elseif span ~= nil then
                hits = Calculate('add', Calculate('floor', Calculate('div', Calculate('sub', span, delay), interval), interval), MakeValue(1))
            elseif isEndless and not IsZero(interval) then
                hits = MakeUnknown('hits')
            end

            if intervals ~= nil then
                hits = isEachStep and intervals or Calculate('min', hits, intervals)
                isEachStep = false
            end

            local hitting = Change(Delay(context, not IsZero(delay) and delay or nil), { isInArea = true })
            local hitDuration = Calculate('mult', Calculate('sub', hits, MakeValue(1)), interval)
            local often = isEachStep and Change(hitting, { span = span, isEachStep = true }) or Multiply(hitting, hits, hitDuration)

            RunEvent(changed, 'oninterval', this, source, place, place, often, levels)

            if met ~= nil then
                local isOnce = perTarget ~= nil and IsSame(perTarget, MakeValue(1))

                met.isOnce = isOnce or nil

                if not isOnce and perTarget ~= nil and not IsZero(perTarget) then
                    often = Multiply(hitting, isEachStep and perTarget or Calculate('min', hits, perTarget), hitDuration)
                end

                for _, unit in ipairs({ met, hero }) do
                    RunEvent(changed, 'onimpact', this, source, not isRandom and unit or nil, unit, not isRandom and ForEach(isOnce and hitting or often, unit) or often, levels)
                end
            end
        end

        if changed.events.onframeimpact ~= nil then
            met, hero = MakeArea(from, radius, own.targetscheme, source, { radiusAtStart = radiusAtStart, areaDuration = span, arc = ReadOrNothing(own.arc, levels) })
        end

        for _, unit in ipairs({ met, hero }) do
            RunEvent(changed, 'onframeimpact', this, source, unit, unit, ForEach(Change(context, { span = span or false, isEachStep = true, isInArea = true }), unit), levels)
        end

        if span ~= nil or isEndless then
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

-- Returns Where Somebody Is
local function GetPlace(unit)
    return unit ~= nil and { role = 'place', around = unit.around, reach = unit.reach, way = unit.way, isRandom = unit.isRandom } or nil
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

    local way = {
        speed = ReadNumbers(definition.attributes.speed, levels), length = target ~= nil and target.role == 'place' and walk.forceRange or nil,
        endsAtUnit = target ~= nil and target.role ~= 'place' or nil
    }
    local hasExactTime = definition.attributes.useexactlifetime == 'true'

    -- One That Flies For A Fixed Time Is As Fast As It Has To Be
    if hasExactTime then
        local time = ReadNumbers(definition.attributes.lifetime, levels)

        way.speed = way.length ~= nil and time ~= nil and not IsZero(time) and Calculate('div', Calculate('mult', way.length, MakeValue(1000)), time) or nil
    end

    -- What Is Bound To It Is Carried Along
    if bound ~= nil and bound.role == 'unit' then
        bound.way = way
    end

    local isInPlace = target ~= nil and (bound == target or source == target)

    this.unit = GetPlace(source)

    if this.unit ~= nil and not isInPlace and way.speed ~= nil and not IsZero(way.speed) then
        this.unit.way = way
    end

    Later(environment, function()
        if unknownLevel then
            context = Change(context, { unknownLevel = unknownLevel })
        end

        context = Repeat(context)
        RunEvent(definition, 'onspawn', this, owner, target, target, context, levels)

        local changed = ApplyModifiers(definition, HoldsForWalk(this, nil))
        local own = changed.attributes
        local lifetime = ReadNumbers(own.lifetime, levels)
        local flying = context

        if hasExactTime and lifetime ~= nil then
            flying = Delay(context, lifetime)
        elseif not isInPlace then
            local speed, impactDistance = ReadNumbers(own.speed, levels), ReadNumbers(own.impactdistance, levels)

            flying = Change(context, {
                speed = speed ~= nil and context.speed ~= nil and Calculate('min', speed, context.speed) or speed or context.speed,
                impactDistance = impactDistance ~= nil and impactDistance.known[1] >= leastImpactDistance and impactDistance or nil
            })

            if ReadOrNothing(own.acceleration, levels) ~= nil then
                AddUnread('acceleration')
            end

            -- One That Begins Beside The Place To Which It Flies Does Not Come From The Hero
            if attributes.offset ~= nil and source ~= nil and source.around == 'target' and target ~= nil and target.around == 'target' then
                AddUnread('offset')
            end
        end

        if bound ~= nil and bound.role ~= 'unit' and not isInPlace then
            local movement = Change(context, { speed = flying.speed })

            if bound.role == 'self' then
                AddEffect('move', bound, movement)
            else
                AddEffect('push', bound, movement, { amount = MakeList(0), unknown = { amount = { distance = false } } })
            end
        end

        if bound ~= nil and boundState ~= '' then
            local bindingEnvironment = MakeEnvironment(this, owner, bound, bound, context, levels)

            ApplyState(boundState, bound, nil, nil, bindingEnvironment, levels)

            RunWaiting(bindingEnvironment)
        end

        if own.touchradius ~= nil then
            local touchRadius = ReadNumbers(own.touchradius, levels)
            local isAround = own.orbit == 'true' or source ~= nil and source == target
            local from = { role = 'line', around = 'self', speed = hasExactTime and way.speed or flying.speed, length = ReadNumbers(own.range, levels) or target ~= nil and target.role == 'place' and walk.forceRange or nil }

            if isAround then
                from = { role = 'place', around = 'self', reach = ReadNumbers(own.orbitradius, levels) }
            end

            local touched = MakeArea(from, touchRadius or MakeValue(0), own.touchtargetscheme, owner, { areaDuration = isAround and lifetime or nil, isOnce = own.maxtouchespertarget == '1' or nil, targetCount = ReadOrNothing(own.maxtouches, levels) })

            if touched ~= nil then
                local touching = isAround and context or Change(context, { speed = from.speed })

                if not isAround and hasExactTime and from.speed == nil then
                    touching = Delay(touching, { known = MakeList(0), unknown = { arrival = false } })
                end

                touched.loop = { isOfProjectile = true }
                this.unit = GetPlace(touched)
                RunEvent(changed, 'ontouch', this, owner, touched, touched, ForEach(touching, touched), levels)
            end
        end

        local met = target ~= nil and target.role ~= 'place' and target or nil

        this.unit = GetPlace(target)
        RunEvent(changed, 'onimpact', this, owner, met, target, flying, levels)
        RunEvent(changed, 'ondeath', this, owner, nil, target, flying, levels)

        if lifetime ~= nil then
            local ending = Delay(context, lifetime)

            -- One That Flies To Its Target Does Not Live So Long, Unless It Has To
            if not hasExactTime and not isInPlace then
                ending = AddCondition(ending, 'onexpired')
            end

            RunEvent(changed, 'onexpired', this, owner, met, target, ending, levels)
        end

        AddUnreadEvents(changed, projectileEvents)
    end)
end

-- Without A Lifetime Of Its Own, It Is There As Long As Whatever It Belongs To
function SpawnUnit(node, environment, keptSpan)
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

        RunEvent(changed, 'ondeath', this, unit, nil, unit, Change(AddCondition(context, 'ondeath'), { span = false }), levels)
        RunEvent(changed, 'onkilled', this, unit, nil, unit, Change(AddCondition(context, 'onkilled'), { span = false }), levels)
        AddUnreadEvents(changed, unitEvents)
    end)
end

-----------------------------------------------------------------------------
-- Actions
-----------------------------------------------------------------------------

local function ReadDamageType(text)
    for word in (text or ''):gmatch('%S+') do
        if word == 'Magic' or word == 'Physical' or word == 'SuperiorMagic' or word == 'SuperiorPhysical' then
            return word
        end
    end

    return 'None'
end

local function GetTarget(node, environment)
    local name = node.attributes.target or 'target_entity'
    local target = Resolve(name, environment)

    if target == nil and name ~= 'target_entity' and name ~= '' and not notes[node.name:lower()] then
        AddUnread(node.name:lower())
    end

    return target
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
                place = { role = 'place', around = isAhead and 'self' or 'target', way = { length = isAhead and value or walk.forceRange, isAhead = isAhead or nil } }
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

local actions = {}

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
    local effect = { [IsBelowZero(change) == isTaken and 'strengthens' or 'weakens'] = { [name] = change.known } }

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

local function SummonCopies(node, environment)
    local place = GetTarget(node, environment)
    local effect = { isIllusion = true }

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
    end

    -- Creeps, Trees, And Helpers Are Met As Well; What Is Done To Them Is Left Out, And What They Do To A Hero Needs Them To Be There
    if met == nil then
        environment.context = AddCondition(formerContext, attributes.targetscheme)
        met = { role = 'unit', side = 'enemy', around = centre.around, reach = radius, way = centre.way }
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

function actions.setactivemodifierkey(node, environment)
    local changed = ResolveObject(node.attributes.entity, environment)
    local key = node.attributes.name or ''

    walk.isSwitch = true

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
    table.insert(environment.stack, { proxies = {}, keys = {}, role = 'place', around = 'self', isAbility = true })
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
    table.insert(walk.endings, { name = node.attributes.name or '', environment = environment })
end

-- A State Can Also End Itself
function actions.expire(node, environment)
    local ended = ResolveObject(node.attributes.entity or node.attributes.target, environment)

    if ended ~= nil and ended.definition ~= nil then
        table.insert(walk.endings, { name = ended.definition.name, environment = environment })
    end
end

-- One That Is Not Its Usual Cooldown Keeps It From Being Used, Whoever Brings That About
function actions.startcooldown(node, environment)
    if node.attributes.duration ~= nil and environment.context.trigger ~= nil and environment.context.trigger ~= 'always' then
        AddUnread('startcooldown')
    end
end

function actions.random(node, environment)
    local lowest, highest = ReadValue(node.attributes.min, node, environment) or MakeValue(0), ReadValue(node.attributes.max, node, environment) or MakeValue(1)

    environment.variables.result = Calculate('add', lowest, Calculate('mult', Calculate('sub', highest, lowest), MakeUnknown('random')))
end

actions.randomfloat = actions.random

function actions.getrange(_, environment)
    environment.variables.result = walk.range or MakeValue(0)
end

-- The Target Is At Most As Far Away As The Ability Reaches
function actions.distance(_, environment)
    local hasArrived = environment.context.hasArrived

    environment.variables.result = Copy(MakeUnknown('distance'), { assumed = hasArrived and MakeList(0) or walk.range ~= nil and walk.range.known or nil, isAtMost = not hasArrived or nil })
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

-----------------------------------------------------------------------------
-- Conditions
-----------------------------------------------------------------------------

-- Each Returns TRUE Or FALSE, Or Nothing With A Text About What A Match Decides, And With The Chance If There Is One; FALSE With A Text Means That It Seldom Holds
-- One That Only Tells Those Apart Who Are Met Returns Both Parts Of Them As Well

-- Returns A Value In Words, For The Text Of A Condition
local function DescribeValue(value, text, environment)
    local function DescribeNumbers(numbers)
        return IsAlike(numbers, MakeList(numbers[1])) and ('%g'):format(numbers[1]) or table.concat(numbers, ',')
    end

    local name, factors = next(value.unknown or {})

    if name == nil then
        return environment.variables[text] ~= nil and DescribeNumbers(value.known) or text
    elseif next(value.unknown, name) ~= nil then
        return text
    end

    name = factors and factors[1] ~= 1 and DescribeNumbers(factors) .. ' * ' .. name or name

    return IsZero({ known = value.known }) and name or name .. ' + ' .. DescribeNumbers(value.known)
end

local comparisons = {
    eq = function(first, second) return first == second end,
    ne = function(first, second) return first ~= second end,
    lt = function(first, second) return first < second end,
    le = function(first, second) return first <= second end,
    gt = function(first, second) return first > second end,
    ge = function(first, second) return first >= second end
}

-- Whoever Is In A Fight Has Some Health And Mana, And What Hits Somebody Takes Something
local function IsMoreThanNothing(value)
    local name = value.unknown ~= nil and next(value.unknown) or ''

    return IsZero({ known = value.known }) and (name:match('_health$') or name:match('_mana$') or name:match('^damage_') or name:match('_damage$')) ~= nil
end

local function IsNextToNothing(value)
    return value.unknown == nil and value.known[1] >= 0 and value.known[1] <= 1 and value.known[walk.levels] <= 1
end

-- Returns What A Test Says About The Enemies And About The Allies Among Those Who Are Met, If It Lets Only One Side Pass
local function SplitSides(target, environment, Test)
    if target ~= environment.target or target.side ~= 'any' then
        return nil
    end

    if target.role == 'allies' then
        return nil
    end

    local enemy = Copy(target, { side = 'enemy' })
    local ally = Copy(target, { side = 'ally', role = target.role ~= 'target' and 'allies' or target.role })
    local forEnemy, forAlly = Test(enemy), Test(ally)

    if forEnemy ~= false and forAlly ~= false or forEnemy == forAlly then
        return nil
    end

    return { met = forAlly == false and enemy or ally, others = forAlly == false and ally or enemy, isCertain = forEnemy == true or forAlly == true }
end

-- Returns The Hero Apart From The Others In An Area, For A Test That Only The Hero Passes, Although Nobody Knows Whether It Is In There
local function SplitHero(target, environment, viewer)
    if viewer ~= user or target ~= environment.target or target.radius == nil or target.side == 'enemy' or target.isForOthers then
        return nil
    end

    return { met = Copy(user, { areaDuration = target.areaDuration, speed = target.speed, loop = target.loop }) }
end

function tests.compare(node, environment)
    local attributes = node.attributes
    local compare = comparisons[(attributes.op or ''):lower()]
    local firstText, secondText = attributes.a or '', attributes.b or ''

    if compare == nil then
        return false
    end

    -- Units Can Be Compared With Each Other, And With Nothing
    if firstText:match('_entity%d?$') or firstText:match('^ent%d$') then
        local first, second = Resolve(firstText, environment), Resolve(secondText, environment)

        if secondText == '' or tonumber(secondText) ~= nil then
            return compare(first ~= nil and 1 or 0, 0)
        elseif first == nil or second == nil or first ~= second and GetRelation(first, second) ~= 'enemy' then
            return nil, firstText .. ' ' .. attributes.op .. ' ' .. secondText
        end

        return compare(first == second and 0 or 1, 0)
    end

    local first, second = ReadValue(firstText, node, environment) or MakeValue(0), ReadValue(secondText, node, environment) or MakeValue(0)

    if IsMoreThanNothing(first) and IsNextToNothing(second) then
        return compare(2, 1)
    end

    if first.unknown ~= nil and first.unknown.random ~= nil or second.unknown ~= nil and second.unknown.random ~= nil then
        return nil, 'random'
    end

    local firstList, secondList = first.unknown == nil and first.known or first.assumed, second.unknown == nil and second.known or second.assumed

    local text = DescribeValue(first, firstText, environment) .. ' ' .. attributes.op .. ' ' .. DescribeValue(second, secondText, environment)

    if firstList ~= nil and secondList ~= nil then
        local verdict = compare(firstList[1], secondList[1])

        for level = 1, walk.levels do
            local firstNumber, secondNumber = firstList[level], secondList[level]

            -- What Is At Most So Much Can Also Be Nothing
            if compare(firstNumber, secondNumber) ~= verdict or first.isAtMost and compare(0, secondNumber) ~= verdict or second.isAtMost and compare(firstNumber, 0) ~= verdict then
                return nil, text
            end
        end

        -- For A Later Time, It Can Be The Other Way Round
        return verdict, first.unknown ~= nil and first.unknown.param ~= nil and text or nil
    end

    return nil, text
end

function tests.cantarget(node, environment)
    local target = GetTarget(node, environment)

    if target == nil then
        return false
    end

    local function Test(unit)
        return IsInScheme(node.attributes.targetscheme, GetViewer(node, environment), unit)
    end

    local verdict = Test(target)
    local scheme = GetScheme((node.attributes.targetscheme or ''):lower())
    local hero = scheme.self and not scheme.ally and not scheme.enemy and SplitHero(target, environment, GetViewer(node, environment)) or nil

    if hero ~= nil then
        return nil, node.attributes.targetscheme, nil, hero
    end

    -- One For Heroes That Does Not Hold For This One Never Does, But One For Others Can Hold For Whoever Else Is Met, And The Hero Can Be Among Its Friends
    if verdict == false and (scheme.enemy or scheme.ally or scheme.self and target.side == 'enemy' and not target.canBeSelf) then
        return false
    end

    return verdict, node.attributes.targetscheme, nil, verdict == nil and SplitSides(target, environment, Test) or nil
end

local function IsOfRelation(name, source, target)
    local relation = GetRelation(source, target)

    if relation == nil then
        return nil
    elseif name == 'ally' then
        return relation ~= 'enemy'
    elseif name == 'friendly' then
        return relation == 'ally'
    end

    return relation == (name == 'mine' and 'self' or name)
end

function tests.targettype(node, environment)
    local target = GetTarget(node, environment)
    local name = (node.attributes.type or ''):lower()

    if target == nil or target.role == 'place' then
        return false
    elseif name == 'enemy' or name == 'ally' or name == 'friendly' or name == 'self' or name == 'mine' then
        local function Test(unit)
            return IsOfRelation(name, GetViewer(node, environment), unit)
        end

        local verdict = Test(target)
        local hero = (name == 'self' or name == 'mine') and SplitHero(target, environment, GetViewer(node, environment)) or nil

        if hero ~= nil then
            return nil, name, nil, hero
        end

        local canHold = verdict == nil or (name == 'self' or name == 'mine') and (target.side ~= 'enemy' or target.canBeSelf)

        return verdict, canHold and name or nil, nil, verdict == nil and SplitSides(target, environment, Test) or nil
    elseif target.role == 'unit' then
        return name == 'alive'
    elseif target.role == 'self' and (name == 'melee' or name == 'ranged') then
        -- Whoever Asks For An Ability Of A Hero Knows How It Attacks
        walk.modifiers['condition melee'], walk.modifiers['condition ranged'] = true, true

        if walk.keys['condition melee'] or walk.keys['condition ranged'] then
            return walk.keys['condition ' .. name] == true
        end

        return nil, GetValueName(target, name)
    elseif certainTypes[name] then
        return true
    elseif uncertainTypes[name] then
        return nil, GetValueName(target, name)
    end

    return false
end

function tests.hasmodifier(node, environment)
    local key = node.attributes.name or ''
    local holder = Resolve(node.attributes.entity or 'this_entity', environment)

    walk.modifiers[key] = true

    if environment.this.keys[key] == true or walk.keys[key] == true and (holder == nil or holder.side ~= 'enemy') then
        return true
    elseif walk.given[key] and environment.context.depth > 0 then
        -- The Ability Itself Has Put It There By Then, Or Has Not Yet
        return nil, 'hasmodifier ' .. key
    end

    -- Nobody Can Name The Modifiers Of Somebody Else
    return false, holder ~= nil and (holder.radius ~= nil or holder.role == 'target') and 'hasmodifier ' .. key or nil
end

function tests.condition(node, _)
    local text = (node.attributes.test or ''):lower()
    local isOne = not text:match(' and ') and not text:match(' or ')

    if isOne and text:match('^hasstate ') then
        return false, text
    elseif isOne and text:match('^not_hasstate ') or text == 'not_redirect' then
        return true
    elseif text == 'redirect' then
        return false
    end

    -- A Projectile Meets Whom Nothing Holds Yet
    if text == 'not_bound' then
        return true
    end

    return nil, text
end

function tests.scriptcondition(node)
    return nil, (node.attributes.name or '') .. ' is ' .. (node.attributes.value or '')
end

function tests.chance(node, environment)
    local threshold = ReadValue(node.attributes.threshold, node, environment)

    return nil, 'chance', threshold
end

function tests.hasavatarkey()
    return false
end

-- Returns Whether Something Comes From An Attack Or From A Spell, Where It Follows A Hit That Can Be Either
local function TestKindOfHit(environment, isAttack, name)
    local trigger = environment.context.trigger

    if trigger == 'hit' or trigger == 'hitting' then
        return nil, isAttack and 'attack' or name
    end

    return isAttack
end

function tests.combateffecttype(node, environment)
    local effectType = node.attributes.effecttype or ''

    -- The Projectile Of A Spell Is Left Out Where Its Hit Would Count Twice
    if effectType:match('Projectile') then
        return false
    end

    return TestKindOfHit(environment, effectType:match('Attack') ~= nil, 'hit of ' .. effectType)
end

function tests.damageeffecttype(node)
    return nil, 'damage of ' .. (node.attributes.effecttype or '')
end

tests.currentdamageeffecttype = tests.damageeffecttype

function tests.casteffecttype(node)
    return nil, 'cast of ' .. (node.attributes.effecttype or '')
end

function tests.combatsupertype(node, environment)
    return TestKindOfHit(environment, (node.attributes.supertype or 'attack'):lower() == 'attack', 'spell')
end

tests.damagesupertype = tests.combatsupertype

function tests.entitytype(node, environment)
    local name = node.attributes.type or ''

    if node.attributes.target == 'inflictor_entity' then
        return nil, 'done by ' .. name
    end

    local target = GetTarget(node, environment)

    if target == nil then
        return false
    end

    -- An Ability Has The Name Of Its Hero, And Some Ask For Another Who Can Copy Them
    return target.typeName == name or target.role == 'self' and name:sub(1, 5) == 'Hero_' and walk.typeName:find(name:sub(6), 1, true) ~= nil
end

function tests.isitem(node)
    if node.attributes.entity == 'inflictor_entity' then
        return nil, 'done by an item'
    end

    return false
end

local function NeverHolds()
    return false
end

tests.issplitprojectile = NeverHolds
tests.isterminated = NeverHolds
tests.comparestrings = NeverHolds

function tests.isready()
    return true
end

tests.canactivate = tests.isready

function tests.isstealthed(node, environment)
    return nil, GetValueName(GetTarget(node, environment), 'stealth')
end

-- Returns What Is Known Of A Value That Can Be Either Of Two
local function MergeValues(name, first, second)
    if second ~= nil and (first == second or IsSame(first, second)) then
        return first
    end

    local unknown = {}

    for _, value in pairs({ first, second }) do
        for part in pairs(value.unknown or {}) do
            unknown[part] = false
        end
    end

    if next(unknown) == nil then
        unknown[name] = false
    end

    return { known = second ~= nil and CalculateLists(math.min, first.known, second.known) or MakeList(0), unknown = unknown }
end

-- Returns What Holds Whether Or Not A Condition Did, With What It Changed In Between Marked As Unknown
local function Merge(first, second)
    local merged = {}

    for name, value in pairs(first) do
        merged[name] = MergeValues(name, value, second[name])
    end

    return merged
end

-- Runs Part Of A Script As If A Condition Held Which A Match Decides
local function ExecuteUnderCondition(children, environment, condition, chance, target)
    local this = environment.this
    local formerContext, wasUncertain, formerAccumulator, formerParameter, formerTarget = environment.context, environment.isUncertain, this.accumulator, this.param, environment.target

    environment.context = AddCondition(formerContext, condition, chance)

    -- What Follows From The Side Of The Ability's Target Comes With It, Whoever It Is Done To
    if target ~= nil and target.role == 'target' and formerTarget.side == 'any' and formerTarget.role == 'target' then
        environment.context = Change(environment.context, { side = target.side })
    end

    local formerPlace, formerOwner, formerUnit = environment.places.target_entity, this.owner, this.unit

    environment.isUncertain = true
    environment.target = target or formerTarget
    environment.places.target_entity = formerPlace == formerTarget and environment.target or formerPlace

    -- Whoever Has A State Is Often Its Target As Well
    if formerTarget ~= nil then
        this.owner = formerOwner == formerTarget and environment.target or formerOwner
        this.unit = formerUnit == formerTarget and environment.target or formerUnit
    end

    Execute(children, environment)
    environment.context, environment.isUncertain, environment.target, environment.places.target_entity = formerContext, wasUncertain, formerTarget, formerPlace
    this.owner, this.unit = formerOwner, formerUnit

    if formerParameter ~= nil and this.param ~= formerParameter then
        this.param = MergeValues('param', formerParameter, this.param)
    end

    if environment.this.accumulator ~= formerAccumulator then
        environment.this.accumulator = nil
    end
end

-- Reads What A Script Does When Something Unusual Holds, And Goes On As If Nothing Of That Had Been Done
local function ExecuteAside(children, environment, condition)
    local this = environment.this
    local formerVariables, formerAccumulator, formerParameter = environment.variables, this.accumulator, this.param

    environment.variables = Copy(formerVariables, {})
    ExecuteUnderCondition(children, environment, condition)
    environment.variables, this.accumulator, this.param = formerVariables, formerAccumulator, formerParameter
end

-- Returns Whether Nobody Else Who Is Met Gets Any Of These Actions, Because They End The Projectile That Runs Them, Or Note That They Have Been Done
-- An Area That Ends Itself Still Meets Everybody Who Is In It At That Moment
local function HappenOnlyOnce(children, condition, loop)
    for _, node in ipairs(loop.isOfProjectile and children or {}) do
        local name = node.name:lower()

        if (name == 'delete' or name == 'kill') and node.attributes.target == 'this_entity' then
            return true
        end
    end

    return condition ~= nil and condition.name:lower() == 'compare' and condition.attributes.a == 'param' and condition.attributes.op == 'eq' and HasAction(children, parameterActions)
end

-- Runs The Actions Of A Script, Which Can Stand Within A Condition That Holds
function Execute(children, environment, condition)
    local verdict, text, split = true, nil, nil
    local before = nil
    local context, target = environment.context, environment.target

    if context.loop ~= nil and target ~= nil and target.loop == context.loop and HappenOnlyOnce(children, condition, context.loop) then
        environment.context = Change(context, { loop = false })
        environment.target = Copy(target, { targetCount = MakeValue(1), loop = false })
        environment.places.target_entity = environment.places.target_entity == target and environment.target or environment.places.target_entity
        Execute(children, environment, condition)
        environment.places.target_entity = environment.places.target_entity == environment.target and target or environment.places.target_entity
        environment.context, environment.target = context, target

        return
    end

    for _, node in ipairs(children) do
        Work(1)

        local name = node.name:lower()
        local Test = tests[name]
        local isElse = name == 'else' or name == 'elsecondition'

        if isElse and verdict == true then
            Test = nil
        elseif isElse then
            local isUncertain = verdict == nil
            local after = environment.variables

            if isUncertain then
                environment.variables = Copy(before, {})
                local isSplit = split ~= nil and split.isCertain

                ExecuteUnderCondition(node.children, environment, not isSplit and (text == 'random' and text or 'not (' .. tostring(text) .. ')') or nil, nil, isSplit and split.others or nil)
                environment.variables = Merge(after, environment.variables)
            else
                Execute(node.children, environment)
            end

            verdict = true
        elseif Test ~= nil then
            local chance

            before = environment.variables
            verdict, text, chance, split = Test(node, environment)

            if verdict == false and text ~= nil and HasDeeds(node.children) then
                ExecuteAside(node.children, environment, text)
            end

            if verdict then
                Execute(node.children, environment, node)
            elseif verdict == nil then
                environment.variables = Copy(before, {})
                ExecuteUnderCondition(node.children, environment, (split == nil or not split.isCertain) and text or nil, chance, split ~= nil and split.met or nil)
                environment.variables = Merge(before, environment.variables)
            end
        elseif actions[name] ~= nil then
            actions[name](node, environment)
            verdict = true
        else
            if not harmless[name] then
                AddUnread(name)
            end

            verdict = true
        end
    end
end

-----------------------------------------------------------------------------
-- Reading
-----------------------------------------------------------------------------

-- Marks The Amounts Of A State That Is Given Several Times, Although Whoever Is In It Already Does Not Get Them Again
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

-- Reads An Ability Or An Item As It Is With These Modifiers
-- The Modifiers That The Ability Has Been Found To Give Are Handed Over When It Is Read For The Second Time
local function ReadAbility(typeName, keys, proxies, given)
    local definition = GetDefinition(typeName)

    if not definition or definition.attributes.actiontype == nil then
        return false
    end

    -- Some Modifiers Bring Another Level
    local named = ApplyModifiers(definition, function(modifier) return keys[modifier.attributes.key or ''] == true end)
    local levelCount = math.max(1, tonumber(named.attributes.maxlevel) or 1)

    walk = { typeName = typeName, levels = levelCount, effects = {}, unread = {}, isUnread = {}, keys = keys, modifiers = {}, given = given or {}, gives = {}, origins = {}, endings = {}, appeared = {}, projectiles = {}, areas = {} }

    local levels = {}

    for level = 1, levelCount do
        levels[level] = level
    end

    local this = { unit = user, owner = user, proxies = Copy(proxies, {}), keys = {}, isAbility = true, param = MakeValue(0), definition = definition }
    local start = { delay = MakeValue(0), depth = 0, path = { typeName = typeName } }
    local always = Change(start, { trigger = 'always' })

    -- Some Get The Modifier With Which They Begin When They Are Learned Or Bought
    RunEvent(definition, 'onlearn', this, user, user, user, always, levels)
    RunEvent(definition, 'oncreate', this, user, user, user, always, levels)
    RunEvent(definition, 'onspawn', this, user, user, user, always, levels)

    local changed = ApplyModifiers(definition, HoldsForWalk(this, user))
    local attributes = changed.attributes
    -- Some Have Another Use At Their First Level, Which Stands For Not Being Learned Yet
    local actionTypes = ReadTexts(attributes.actiontype:lower(), levels)
    local actionType = actionTypes[levelCount]
    local use = uses[actionType] or 'passive'
    local scheme = attributes.targetscheme ~= nil and attributes.targetscheme ~= '' and attributes.targetscheme:lower() or nil
    local isChannelling = attributes.ischanneling == 'true'

    walk.range = ReadOrNothing(attributes.range, levels)
    walk.channelTime = isChannelling and ReadNumbers(attributes.channeltime, levels) or nil
    walk.forceRange = ReadOrNothing(attributes.forcerange, levels)
    start.channelTime = walk.channelTime

    local reading = {
        use = use, actionTypes = actionTypes, targets = scheme, levels = levelCount, effects = walk.effects, unread = walk.unread, modifiers = walk.modifiers, proxies = {},
        projectiles = walk.projectiles, areas = walk.areas,
        range = walk.range ~= nil and walk.range.known or nil,
        channelTime = walk.channelTime ~= nil and walk.channelTime.known or nil
    }

    for field, name in pairs({ cooldown = 'cooldowntime', manaCost = 'manacost', castTime = 'casttime', castActionTime = 'castactiontime' }) do
        local value = ReadNumbers(attributes[name], levels)

        reading[field] = value ~= nil and value.known or nil
    end

    -- Whoever Carries It Has This All The Time
    local carried, unread = ReadChanges(attributes, levels)

    for _, name in ipairs(unread) do
        AddUnread(name)
    end

    if carried ~= nil then
        AddEffect('state', user, always, carried)
    end

    local target, place = user, user
    local using = start

    if use == 'unit' or use == 'unitAndLine' then
        local side = GetScheme(scheme or 'all')

        target = { role = 'target', around = 'target', side = side.enemy and (side.ally and 'any' or 'enemy') or 'ally', canBeSelf = side.self }

        if not side.enemy and not side.ally then
            target = side.self and user or { role = 'unit', side = 'enemy', around = 'target' }
        end

        place = target
    elseif use == 'position' or use == 'line' then
        target, place = nil, { role = 'place', around = 'target' }
    elseif actionType == 'facing' then
        -- It Goes Off Straight Ahead, As If The Hero Had Chosen A Position There
        target, place = nil, { role = 'place', around = 'target' }
    elseif actionType == 'global' then
        target = MakeArea(user, MakeValue(math.huge), scheme, user)
        place = target
    end

    if actionType == 'attack_toggle' then
        target = { role = 'target', around = 'target', side = 'enemy' }
        place = target
        using = Change(start, { trigger = 'attack' })
    end

    if use ~= 'passive' then
        local impact = using

        RunEvent(changed, 'onstart', this, user, target, place, using, levels)
        RunEvent(changed, 'onaction', this, user, target, place, using, levels)

        if isChannelling and attributes.deferchannelimpact == 'true' then
            impact = Delay(impact, walk.channelTime)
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
            RunEvent(changed, 'onchannelframe', this, user, target, place, Change(using, { span = walk.channelTime or false, isEachStep = true }), levels)
            RunEvent(changed, 'onchannelend', this, user, target, place, Delay(using, walk.channelTime), levels)
        end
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

    -- What Only Tells Other Abilities Or Itself To Do Something Else Does Not Do Nothing
    if #walk.effects == 0 and #walk.unread == 0 and (walk.isSwitch or next(walk.gives) ~= nil or (attributes.modifierkey or '') ~= '' or next(walk.modifiers) ~= nil) then
        AddUnread('modifierkey')
    end

    MarkRepeated(walk.effects, walk.origins)
    walk = nil

    for index, target in pairs(this.proxies) do
        if target.role == 'target' or target.role == 'self' then
            reading.proxies[index] = target
        end
    end

    return reading
end

-- Returns The Name By Which A Reading Is Kept
local function GetTitle(typeName, keys)
    local names = {}

    for key in pairs(keys) do
        table.insert(names, key)
    end

    table.sort(names)

    return #names > 0 and typeName .. ' with ' .. table.concat(names, ', ') or typeName
end

-- Returns The Reading For An Ability Or An Item With These Modifiers, Which Is Made Only Once
local function GetReading(typeName, keys)
    local abilities = GetReadings().abilities
    local name = GetTitle(typeName, keys)

    if abilities[name] == nil then
        -- A Second Use Still Means The Unit That The First One Was Used On
        local former = next(keys) ~= nil and GetReading(typeName, {})
        local reading = ReadAbility(typeName, keys, former and former.proxies or {})

        -- Somebody Who Could Not Wait Can Have Read It In The Meantime
        if abilities[name] == nil then
            abilities[name] = reading
        end
    end

    return abilities[name]
end

-- Returns What An Ability Or An Item Does At Each Of Its Levels When No Modifier Changes It, Or FALSE If It Has No Definition
-- Whoever Knows That Some Of Its "modifiers" Hold Can Name Them In A Set, And Gets What It Does With These
function knowledge.Read(typeName, modifiers)
    return GetReading(typeName, modifiers or {})
end

-- Returns The Reading For An Ability Or An Item As It Is Now, With The Modifiers That Hold
local function ReadPresent(ability)
    local typeName = ability:GetTypeName()
    local reading = GetReading(typeName, {})
    local keys = {}
    local hasNew = reading ~= false

    -- What A Modifier Brings With It Can Ask For Other Modifiers
    while hasNew do
        hasNew = false

        for key in pairs(reading.modifiers) do
            if keys[key] == nil then
                local condition = key:match('^condition (.+)$')
                local holds

                if condition == nil then
                    holds = ability:HasModifierKey(key)
                elseif condition == 'toggle_active' then
                    holds = reading.use == 'toggle'
                else
                    local owner = ability:GetOwnerUnit()

                    holds = owner ~= nil and owner:GetAttackType() == condition
                end

                if holds then
                    keys[key] = true
                    hasNew = true
                end
            end
        end

        if hasNew then
            reading = GetReading(typeName, keys)
        end
    end

    return reading, keys
end

-- Reads What The Heroes Of Both Teams Can Do, And The Items That The Bots See Them Carry
local function ReadAhead()
    local ownAbilities, enemyNames, names = {}, {}, {}

    for _, team in ipairs({ HoN.GetLegionTeam(), HoN.GetHellbourneTeam() }) do
        for _, hero in pairs(HoN.GetHeroes(team)) do
            local isOwn = team == object:GetTeam()

            for _, item in pairs(hero:GetInventory() or {}) do
                table.insert(isOwn and ownAbilities or names, isOwn and item or item:GetTypeName())
            end

            for slot = 0, isOwn and lastAbilitySlot or -1 do
                local ability = hero:GetAbility(slot)

                table.insert(ownAbilities, ability)
            end

            if not isOwn then
                table.insert(enemyNames, hero:GetTypeName())
            end
        end
    end

    for _, ability in ipairs(ownAbilities) do
        Work(1)

        if ability:IsValid() then
            -- An Item Can Be Used Up While It Is Read
            local typeName = ability:GetTypeName()
            local reading, keys = ReadPresent(ability)

            -- Each Of The Others Can Hold From One Moment To The Next, But A Condition Hardly Ever Changes
            for key in pairs(reading and reading.modifiers or {}) do
                if keys[key] == nil and not key:match('^condition ') then
                    GetReading(typeName, Copy(keys, { [key] = true }))
                end
            end
        end
    end

    -- Nobody Can Ask An Enemy For Its Abilities
    for _, enemyName in ipairs(enemyNames) do
        local definition = GetDefinition(enemyName)

        for slot = 0, definition and lastAbilitySlot or -1 do
            table.insert(names, definition.attributes['inventory' .. slot] or '')
        end
    end

    for _, name in ipairs(names) do
        if name ~= '' then
            GetReading(name, {})
        end
    end
end

-- Reads Bit By Bit In Each Frame What Will Be Asked For, Because Nobody Can Wait For All Of It In A Fight; One Of The Team's Bots Does It For All
function knowledge.Update()
    local readings, time = GetReadings(), HoN.GetGameTime()

    if readings.updatingTime == time then
        return
    end

    readings.updatingTime = time

    if reader == nil and time >= readings.readingTime then
        readings.readingTime = time + readingInterval
        reader = coroutine.create(ReadAhead)
    end

    if reader == nil then
        return
    end

    workDone = 0
    walk = nil

    local succeeded, message = coroutine.resume(reader)

    if coroutine.status(reader) == 'dead' then
        reader = nil
    end

    if not succeeded then
        -- What Raises An Error Would Do So Again, And Keep The Rest From Being Read
        if walk ~= nil then
            readings.abilities[GetTitle(walk.typeName, walk.keys)] = {
                use = 'passive', actionTypes = { 'passive' }, levels = 1, effects = {}, unread = { 'error' }, modifiers = {}, proxies = {}, projectiles = {}, areas = {}
            }
        end

        error(message, 0)
    end
end

-- Returns A Value With Its Number For The Level In The Place Of Every List
local function TakeLevel(value, level)
    if type(value) ~= 'table' then
        return value
    elseif #value > 0 then
        return value[math.min(level, #value)]
    end

    local taken = {}

    for name, content in pairs(value) do
        taken[name] = TakeLevel(content, level)
    end

    return taken
end

-- Returns The Effects Of An Ability Or An Item Of The Bot As It Is Now, With One Number In The Place Of Each List, And None At All If It Is Not Learned Yet
-- What "unread" Would Have For It Comes Second, Without Which Nobody Could Tell Whether It Does Nothing Else
function knowledge.GetEffects(ability)
    local reading = ReadPresent(ability)
    local level = ability:GetLevel() or 0

    if not reading or level < 1 then
        return {}, {}
    end

    reading.effectsAtLevel = reading.effectsAtLevel or {}

    if reading.effectsAtLevel[level] == nil then
        local effects = {}

        for index, effect in ipairs(reading.effects) do
            effects[index] = TakeLevel(effect, level)
        end

        reading.effectsAtLevel[level] = effects
    end

    return reading.effectsAtLevel[level], reading.unread
end

-- Returns How An Ability Or An Item Is Used At The Moment, Or Nothing If It Has No Definition
function knowledge.GetUse(ability)
    local reading = ReadPresent(ability)

    return reading and uses[TakeLevel(reading.actionTypes, math.max(1, ability:GetLevel() or 1))] or nil
end
