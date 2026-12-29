-- What Every Ability And Every Item Does, Read From The Game's Own Definitions, So That No Other File Has To Know One By Name

-- "Read" Returns A Table That Holds Nothing About A Match, And FALSE For What Has No Definition; It Is Shared, So Nobody May Change It:
--     use             How It Is Used: "unit", "position", "line", "unitAndLine", "self", "toggle", Or "passive"
--     targets         The Target Scheme Of The Units It Can Be Used On, In Lower Case, Or Nothing
--     levels          The Highest Level
--     cooldown, manaCost, range, castTime, castActionTime, channelTime
--                     What The API Calls By These Names, Or Nothing Where The Definition Has None; What Something Else Than Its Use Sets Off Does Not Come Again Before Its Cooldown Is Over Either
--     requiredLevel   The Level That The Hero Needs For Each Of Its Levels, Or Nothing For One That Is Not Learned
--     effects         What It Does To A Hero That It Meets; The Order Only Counts For "isAgain"
--     unread          The Names Of Whatever Else It Does, Which No Effect Tells: Of Actions, Events, And Attributes; That A Unit Walks Through Something, Or Can Be Killed By Its Friends, Is Left Out
--                     Further "repetition" If It Begins Again And Again, "depth" If It Is Too Long To Follow, And "error" If It Could Not Be Read At All
--     projectiles, areas
--                     Lists Of The Names Of The Projectiles And The Areas That Come From It, By Which Somebody Who Sees One Can Tell What Was Used
--     ignoresCooldown TRUE If It Can Be Used Although Its Cooldown Runs, As Many Can That Are Used A Second Time
--     shortens        A Set Of The Abilities Whose Cooldowns It Can Shorten Or End, With "any" In It Where That Can Be All That The Hero Has
--     brings          The Modifiers That It Lets Hold Without Anybody Seeing It, By A Hidden State Or By A Script, Each With How Long After The Use That Can Be, Which Is "math.huge" If Nobody Knows
--     bringsBack      Whom It Can Bring Back To Life Where They Died, "self" Or "allies", Or Nothing
--     returnDelay     How Long After The Death That Is At Most, As One Number For All Levels, Which Is "math.huge" If Nobody Knows; Is There With "bringsBack"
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
--     side            "enemy" Or "ally" If It Only Comes When The Ability Is Used On One Of Them, Or Meets One Of Them First And Nobody Else, Although It Could Be Either; What Comes For One Never Comes With What Comes For The Other
--                     It Names Whom The Use Meets First, And Never Who Is Hurt, Which "on" Tells: Damage To The Enemies In An Area Can Come Because An Ally Was Met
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
--     isAgain         TRUE If Whoever Has Got The Same State From One Of The Effects Before It In The List Gets Less Than The Amount, Or Nothing
--     disables        A Set Of "stunned", "silenced", "disarmed", "immobilised", "perplexed", And "restrained"
--     slow            The Part Of Its Speed That A Unit Loses, Which Falls Or Rises To "slowAtEnd" If That Is There
--     strengthens, weakens
--                     What Else The State Changes For Its Unit, By The Name And With The Value That The Definition Has; "incomingdamagemultiplier" And "outgoingdamagemultiplier" Are The Change Of All Damage
--                     "revealed" In "weakens" Means That No Invisibility Hides The Unit, And "sighted" That The Hero's Team Sees It Wherever It Is
--     removes         The Type Of States That Are Dispelled
--     unit            The Name Of The Definition Of A Summoned Unit, Whose Own Attacks And Abilities Are Not Told; "count" Is How Many Come
--     isIllusion      TRUE For A Summoned Copy Of A Hero Or Of Another Unit
--     canAct          TRUE If Such A Copy Can Use Abilities, Or Goes On With What The Hero Was About To Do
--     copyOf          Whose Copy It Is: "self" For The Hero's Own, "ally" Or "enemy" For That Of Another Hero, "any" If It Can Be Either, "unit" For That Of Something Else Than A Hero, Or Nothing If Nobody Knows
--     trigger         What Sets It Off If It Does Not Come From The Use: "always", "attack", "attacked", "hitting" With An Attack Or A Spell, "hit" By One, "damage", "damaged", "kill", "death", Or The Name Of Another Event Without Its "on"
--     within          For How Long After The Use The Trigger Counts
--     isByDeath       TRUE If It Only Comes When Something Has Died, Such As A Trap That Somebody Has Stepped On, Of Which Nobody Knows The Time Without "within"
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
-- To Add Up What One Unit Gets, Go Through "effects" In Their Order: The First One Of A State And A Kind That Reaches The Unit Counts In Full, And Each Later One With "isAgain" Adds Between Nothing And Its Amount
-- Such Later Ones Cannot Be Left Out Either, Because Some Units Are Reached By Nothing Else
-- With A "trigger", Two Effects With The Same "trigger", "state", "kind", "on", And "delay" Are What A State Does At First And What It Does To Somebody Who Is In It Already, Of Which A Unit Only Gets One Each Time; All Others Come Together
-- Without One, "onrefresh" Stands In "unread" If A State Can Do More, Or Something Else, To Somebody Who Is In It Already
--
-- "ShortensCooldowns" Tells Of A State Whether It Can Shorten Or End Cooldowns Of The Hero That Has It
-- "GetEffects" And "GetUse" Tell The Same For An Ability Or An Item Of The Bot As It Is Now, With A Number In The Place Of Each List
-- "Update" Reads Ahead In Each Frame What Will Be Asked For, And First Of All What "ReadAhead" Was Given; Whatever "Read" Is Asked For Earlier Is Read At Once, Which Can Take Longer Than A Frame Should

local object = getfenv(0).object

object.knowledge = { shared = { tests = {}, actions = {}, workDone = 0 } }

local knowledge = object.knowledge

-- What The Files Of This Module Share: Their Functions, "walk" With What The Reading In Progress Has Found So Far, "readingAhead" With The Coroutine That Reads Ahead, And "workDone" With The Steps Of This Frame
local shared = knowledge.shared

runfile '/bots/brain/knowledge_values.lua'
runfile '/bots/brain/knowledge_definitions.lua'
runfile '/bots/brain/knowledge_effects.lua'
runfile '/bots/brain/knowledge_scripts.lua'
runfile '/bots/brain/knowledge_states.lua'
runfile '/bots/brain/knowledge_objects.lua'
runfile '/bots/brain/knowledge_conditions.lua'
runfile '/bots/brain/knowledge_actions.lua'
runfile '/bots/brain/knowledge_reading.lua'

local Copy = shared.Copy
local ApplyModifiers, GetDefinition, GetReadings, Work = shared.ApplyModifiers, shared.GetDefinition, shared.GetReadings, shared.Work
local ReadAbility, ReadChanges, ReadShortened, uses = shared.ReadAbility, shared.ReadChanges, shared.ReadShortened, shared.uses

-- How Often The Bots Look For Something That They Have Not Read Yet
local readingInterval = 1000

-- The Places Of A Hero's Abilities In Its Definition
local lastAbilitySlot = 8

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

-- Returns Whether A State Can Shorten Or End Cooldowns Of The Hero That Has It, Whoever Has Brought It
function knowledge.ShortensCooldowns(stateName)
    return ReadShortened(stateName).any == true
end

-- Returns What A State Strengthens Of A Unit That Has It, Whoever Has Brought It, By The Names That "strengthens" Has, Each With The Value At The Highest Level, Since Nobody Can Ask A State For Its Level
-- "Holds" Is Asked For The Modifiers Of The State, Each By Its Name; What Comes Second Is TRUE If The State Gives More With Each Charge That It Has Collected, Which Nobody Can Ask For Either
function knowledge.GetStrengths(stateName, Holds)
    local definition, strengths, hasMore = GetDefinition(stateName), {}, false

    if not definition then
        return strengths, hasMore
    end

    local changed = ApplyModifiers(definition, function(modifier)
        -- An Exclusive One Holds By Itself, Unless Something Else That The Unit Has Gives The Same
        return (modifier.attributes.condition or '') == '' and (modifier.attributes.exclusive == 'true' or Holds(modifier.attributes.key or ''))
    end)

    local former = shared.walk

    -- Of A List With A Value For Each Level, Nothing Is Beyond The Last One
    shared.walk = { levels = 1 }

    local effect = ReadChanges(changed.attributes, { math.huge }) or {}

    shared.walk = former

    for name, values in pairs(effect.strengthens or {}) do
        strengths[name] = type(values) == 'table' and values[1] or values
        hasMore = hasMore or effect.unknown ~= nil and effect.unknown[name] ~= nil
    end

    return strengths, hasMore
end

-- Returns Whether "Read" Would Answer At Once, For Whoever Can Wait Until It Was Read Ahead
function knowledge.IsRead(typeName, modifiers)
    return GetReadings().abilities[GetTitle(typeName, modifiers or {})] ~= nil
end

-- Has "Update" Read This Bit By Bit, Before Whatever It Reads Without Being Asked
function knowledge.ReadAhead(typeName, modifiers)
    local keys = Copy(modifiers or {}, {})

    GetReadings().wanted[GetTitle(typeName, keys)] = { typeName = typeName, keys = keys }
end

-- Returns A Reading If It Is There, And Otherwise Has It Read Ahead
local function ReadOrAsk(typeName, keys)
    if knowledge.IsRead(typeName, keys) then
        return GetReading(typeName, keys)
    end

    knowledge.ReadAhead(typeName, keys)

    return nil
end

-- Returns The Reading For An Ability Or An Item As It Is Now, With The Modifiers That Hold; With "ReadOrAsk" In The Place Of "GetReading", It Is Nothing Until All Of It Has Been Read
local function ReadPresent(ability, Read)
    Read = Read or GetReading

    local typeName = ability:GetTypeName()
    local reading = Read(typeName, {})
    local keys = {}
    local hasNew = reading ~= false and reading ~= nil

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
            reading = Read(typeName, keys)
            hasNew = reading ~= nil
        end
    end

    return reading, keys
end

-- Reads What "ReadAhead" Was Given
local function ReadWanted()
    local wanted = GetReadings().wanted
    local title, reading = next(wanted)

    while title ~= nil do
        wanted[title] = nil
        GetReading(reading.typeName, reading.keys)
        title, reading = next(wanted)
    end
end

-- Reads What The Heroes Of Both Teams Can Do, And The Items That The Bots See Them Carry
local function ReadHeroes()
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
        ReadWanted()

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
        ReadWanted()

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

    if shared.readingAhead == nil and next(readings.wanted) ~= nil then
        shared.readingAhead = coroutine.create(ReadWanted)
    elseif shared.readingAhead == nil and time >= readings.readingTime then
        readings.readingTime = time + readingInterval
        shared.readingAhead = coroutine.create(ReadHeroes)
    end

    if shared.readingAhead == nil then
        return
    end

    shared.workDone = 0
    shared.walk = nil

    local succeeded, message = coroutine.resume(shared.readingAhead)

    if coroutine.status(shared.readingAhead) == 'dead' then
        shared.readingAhead = nil
    end

    if not succeeded then
        -- What Raises An Error Would Do So Again, And Keep The Rest From Being Read
        if shared.walk ~= nil then
            readings.abilities[GetTitle(shared.walk.typeName, shared.walk.keys)] = {
                use = 'passive', actionTypes = { 'passive' }, levels = 1, effects = {}, unread = { 'error' }, modifiers = {}, proxies = {}, projectiles = {}, areas = {}, shortens = {}, brings = {}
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

-- Returns Whether "GetEffects" Would Answer At Once, And Has What Is Missing Read Ahead If Not
function knowledge.HasEffects(ability)
    return ReadPresent(ability, ReadOrAsk) ~= nil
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
