-- What Counts Of Somebody Who Fights In A Camp Of The Jungle, Noted While The Bots Can Ask For It

-- "clearing.lua" Runs This File And Plays Through The Fights Of Those Who Are Described Here
-- A Description Of A Hero Tells How It Is When It Is On Its Own Out There, Without What A Well, A Rune, A Potion, Or A Friend Lends It For A While; What Weakens It Counts, Although It Can Be Over Soon Too
-- "strikes" And "heals" Are What Comes With The Hits Of The Hero, Each With These Fields:
--     source          The Name Of The Ability Or The Item, By Which The Same One Is Found Again
--     amount, share   What It Takes Or Gives, And Which Share Of The Health That The Creep Has Left Comes On Top
--     chance          How Likely It Comes With A Hit
--     cooldown        How Long It Does Not Come Again After That, Or Nothing If Every Hit Can Have It
--     duration        The Time Over Which The Amount Is Spread, Which A New Hit Begins Again Instead Of Adding To It, Or Nothing If It Comes At Once
--     isMagic, isPure Which Armour Counts Against It, If Any Does
-- "missChance" And "uphillMissChance" Are How Likely A Hit Of The Hero Misses A Target On Level Ground, And One That Stands At Least "clearing.uphillHeight" Higher

local object = getfenv(0).object

local attack, clearing, knowledge, map = object.attack, object.clearing, object.knowledge, object.map

local abs, huge, max = math.abs, math.huge, math.max

-- The Last Place Of An Ability Of A Hero
local lastAbilitySlot = 8

-- Which Share Of A Value Of A Hero Can Change Before Its Fights Are Others, Where Values Below One Count Like One
local valueTolerance = 0.01

-- What Counts Of A Hero In A Fight, With 1 Where More Of It Is Better And -1 Where Less Of It Is, And The Same For Each Of Its Strikes And Heals
local worths = {
    damage = 1, cooldown = -1, duration = -1, actionTime = -1, attackRange = 1, speed = 1, maximumHealth = 1, healthRegen = 1, resistance = 1, evasionMelee = 1, evasionRanged = 1,
    lifeSteal = 1, criticalFactor = 1, deflection = 1, deflectionChance = 1, missChance = -1, uphillMissChance = -1
}
local strikeWorths = { amount = 1, share = 1, chance = 1, cooldown = -1, duration = -1 }

-- What A State Can Strengthen That Nobody Can Tell Apart Afterwards From What The Hero Has By Itself
local blendedStrengths = {
    'agility', 'armormultiplier', 'attackspeedmultiplier', 'evasion', 'healthregenmultiplier', 'intelligence', 'maxhealthmultiplier', 'maxmovespeed', 'movespeedmultiplier', 'strength', 'totaldamagemultiplier'
}

-- Rules Of The Game That The Match Server Tells Only For Units In Sight: What A Point Of Armour Adds To The Hits That It Takes To Kill Somebody, As A Share Of Them, And Which Part Of Its Damage A Creep Of The Jungle Does To A Hero
local armourWorth, jungleMultiplier = 0.06, 0.6

-- How Much Higher A Target Has To Stand For Shots To Miss It More Often, Which The Match Server Does Not Tell
clearing.uphillHeight = 65

-- How Likely A Shot Uphill Misses Where The Match Server Cannot Be Asked, Since The Team Has No Building That Stands So High Above A Lane
local usualUphillMissChance = 0.25

-- What The Team Looks For To Find Its Buildings
local buildings, alive = 0x02, 0x20

-- How Far Apart The Places On The Lanes Are Among Which The Lowest One Is Looked For
local placeDistance = 250

-- The "building" Of The Team On The Highest Ground, And The Lowest "place" On The Lanes, If That Is Far Enough Below It
local hill

-- What The Abilities Of Each Kind Of Creep Do To Its Attacks And To Its Friends
local talents = {}

-- Returns Which Share Of Each Hit An Armour Keeps Away, Which Is Below Zero For One Below Zero
local function GetResistance(armour)
    return armour >= 0 and armourWorth * armour / (1 + armourWorth * armour) or (1 - armourWorth) ^ -armour - 1
end

-- Takes Away From Somebody What A State Has Given To It, By The Names That The Game's Definitions Have
function clearing.Weaken(fighter, strengths)
    local function Get(name)
        return strengths[name] or 0
    end

    fighter.damage = fighter.damage - Get('damage') - Get('basedamagemultiplier') * fighter.baseDamage
    fighter.healthRegen = fighter.healthRegen - Get('healthregen') - Get('healthregenpercent') * fighter.maximumHealth
    fighter.lifeSteal = (fighter.lifeSteal or 0) - Get('lifesteal')

    local lostSpeed = Get('attackspeed') + Get('attackspeedmultiplier')

    if lostSpeed ~= 0 and fighter.attackSpeed > lostSpeed then
        local factor = fighter.attackSpeed / (fighter.attackSpeed - lostSpeed)

        fighter.attackSpeed = fighter.attackSpeed - lostSpeed
        fighter.cooldown, fighter.duration, fighter.actionTime = fighter.cooldown * factor, fighter.duration * factor, fighter.actionTime * factor
    end

    if Get('armor') ~= 0 then
        fighter.armour = fighter.armour - Get('armor')
        fighter.resistance = GetResistance(fighter.armour)
    end
end

-----------------------------------------------------------------------------
-- Creeps
-----------------------------------------------------------------------------

-- Returns The Strengths Of An Effect Of A Creep, Whose Abilities Have Only One Level
local function GetStrengths(effect)
    local strengths = {}

    for name, values in pairs(effect.strengthens) do
        strengths[name] = type(values) == 'table' and values[1] or values
    end

    return strengths
end

-- Returns What The Abilities Of A Kind Of Creep Do All The Time: How Much Harder It Hits On Average, And What It Gives To The Creeps Around It
-- Until All Of Them Have Been Read, They Do Nothing, And Then The Answer Is Another Table
-- A Creep Uses None Of Its Other Abilities On A Single Hero, Unless A Player Controls It
function clearing.GetTalents(kind)
    if talents[kind] ~= nil and talents[kind].isComplete then
        return talents[kind]
    end

    local names, talent = attack.GetAbilityNames(kind), { criticalFactor = 1, auras = {}, isComplete = true }

    for _, name in ipairs(names) do
        if not knowledge.IsRead(name) then
            knowledge.ReadAhead(name)
            talent.isComplete = false
        end
    end

    if not talent.isComplete then
        talents[kind] = talents[kind] or talent

        return talents[kind]
    end

    for _, name in ipairs(names) do
        for _, effect in ipairs((knowledge.Read(name) or { effects = {} }).effects) do
            local strengths = effect.trigger == 'always' and effect.condition == nil and effect.strengthens ~= nil and GetStrengths(effect) or nil

            if strengths ~= nil and effect.on == 'allies' then
                -- What It Gives Only To Heroes Is Nothing For Its Friends
                table.insert(talent.auras, { state = effect.state, strengths = (knowledge.GetStrengths(effect.state, function() return false end)) })
            elseif strengths ~= nil and strengths.criticalchance ~= nil and strengths.criticalmultiplier ~= nil then
                talent.criticalFactor = 1 + strengths.criticalchance * (strengths.criticalmultiplier - 1)
            end
        end
    end

    talents[kind] = talent

    return talent
end

-- Returns What Counts Of A Creep In Sight For A Fight With One Of The Team's Heroes, All Of Whom Are Alike To It; "experience" Is What Each Of So Many Heroes Gets For Its Death
function clearing.DescribeCreep(unit, hero, heroCount)
    local kind, position = unit:GetTypeName(), unit:GetPosition()
    local experience, states = {}, {}

    for count = 1, heroCount do
        experience[count] = unit:GetDeathExperience(hero, count).killed
    end

    -- An Aura Does Not Reach All Friends, And These Tell Whom It Reaches
    for _, state in ipairs(unit:GetStates() or {}) do
        states[state.name] = true
    end

    return {
        unit = unit,
        kind = kind,
        x = position.x,
        y = position.y,
        health = unit:GetHealth(),
        maximumHealth = unit:GetMaxHealth(),
        healthRegen = unit:GetHealthRegen(),
        boundsRadius = unit:GetBoundsRadius(),
        speed = unit:GetMoveSpeed(),
        damage = (unit:GetFinalAttackDamageMin() + unit:GetFinalAttackDamageMax()) / 2,
        baseDamage = (unit:GetAttackDamageMin() + unit:GetAttackDamageMax()) / 2,
        damageMultiplier = unit:GetAttackMultiplier(hero),
        attackRange = attack.GetWakingRange(unit),
        attackSpeed = unit:GetAttackSpeed(),
        cooldown = unit:GetAdjustedAttackCooldown(),
        duration = unit:GetAdjustedAttackDuration(),
        actionTime = unit:GetAdjustedAttackActionTime(),
        projectileSpeed = attack.GetProjectileSpeed(unit),
        noticingRange = attack.GetNoticingRanges(unit) or 0,
        armour = unit:GetArmor(),
        resistance = unit:GetPhysicalResistance(),
        magicResistance = unit:GetMagicResistance(),
        vulnerability = hero:GetAttackMultiplier(unit),
        gold = (attack.GetBounty(unit)),
        experience = experience,
        states = states,
        talents = clearing.GetTalents(kind)
    }
end

-- Returns The Same For A Creep That Nobody Sees, As The Definition Of Its Kind Tells It
local function DescribeKind(kind, x, y, heroCount)
    local function Get(name)
        return attack.GetKindNumber(kind, name) or 0
    end

    local gold, bounty = attack.GetKindBounty(kind, 1)
    local damage, experience = (Get('attackdamagemin') + Get('attackdamagemax')) / 2, {}

    for count = 1, heroCount do
        experience[count] = bounty / count
    end

    return {
        kind = kind,
        x = x,
        y = y,
        health = Get('maxhealth'),
        maximumHealth = Get('maxhealth'),
        healthRegen = Get('healthregen'),
        boundsRadius = Get('boundsradius'),
        speed = Get('movespeed'),
        damage = damage,
        baseDamage = damage,
        damageMultiplier = jungleMultiplier,
        attackRange = Get('attackrange'),
        attackSpeed = 1,
        cooldown = Get('attackcooldown'),
        duration = Get('attackduration'),
        actionTime = Get('attackactiontime'),
        projectileSpeed = attack.GetKindProjectileSpeed(kind, 1),
        noticingRange = Get('aggrorange'),
        armour = Get('armor'),
        resistance = GetResistance(Get('armor')),
        magicResistance = GetResistance(Get('magicarmor')),
        vulnerability = 1,
        gold = gold,
        experience = experience,
        states = {},
        talents = clearing.GetTalents(kind)
    }
end

-- Returns The Creeps Of These Kinds That Stand Together At A Place Where Nobody Has Seen Them, Maybe With Others Whom Somebody Has Seen There
-- An Aura That Reaches Only Some Of Its Friends, Such As Those That Shoot, Counts For All Of Them, Which Makes A Few Stronger Than They Are
function clearing.DescribeGroup(kinds, x, y, heroCount, others)
    local creeps, auras = {}, {}

    local function CollectAuras(creep)
        for _, aura in ipairs(creep.talents.auras) do
            auras[aura.state] = aura.strengths
        end
    end

    for index, kind in ipairs(kinds) do
        creeps[index] = DescribeKind(kind, x, y, heroCount)
        CollectAuras(creeps[index])
    end

    for _, creep in ipairs(others or {}) do
        CollectAuras(creep)
    end

    for state, strengths in pairs(auras) do
        local losses = {}

        for name, value in pairs(strengths) do
            losses[name] = type(value) == 'number' and -value or nil
        end

        for _, creep in ipairs(creeps) do
            creep.states[state] = true
            creep.speed = creep.speed * (1 + (strengths.movespeedmultiplier or 0))
            creep.maximumHealth = creep.maximumHealth * (1 + (strengths.maxhealthmultiplier or 0))
            creep.health = creep.maximumHealth
            clearing.Weaken(creep, losses)
        end
    end

    return creeps
end

-----------------------------------------------------------------------------
-- Heroes
-----------------------------------------------------------------------------

-- Returns How Likely Something Is That Comes With An Attack, Or Nothing If It Depends On What Only The Match Decides
local function GetChance(effect)
    return effect.condition == nil and 1 or effect.chance
end

local function ComesWithAttack(effect)
    return effect.trigger == 'attack' or effect.trigger == 'hitting'
end

-- Adds What An Ability Or An Item Of The Hero Does To The Attacks Of The Hero And To Those Of The Creeps; What Stands In The Hero's Values Already, Such As More Damage, Is Not Counted Again
-- "ownStates" Gets The Name Of Every State That It Can Bring, With TRUE For One That Is There All The Time
-- Reading It Can Take Longer Than A Frame Should, So Until It Has Been Read, It Does Nothing
local function AddTalents(description, ability, ownStates)
    if not knowledge.HasEffects(ability) then
        return
    end

    local effects = knowledge.GetEffects(ability)
    local takesMana = false

    -- The Cooldown Of What Is Used Counts For Its Use, And Not For What It Does All The Time
    local cooldown = knowledge.GetUse(ability) == 'passive' and ability:GetCooldownTime() or 0

    for _, effect in ipairs(effects) do
        takesMana = takesMana or effect.kind == 'mana' and effect.on == 'target' and ComesWithAttack(effect)
    end

    for _, effect in ipairs(effects) do
        local chance, strengths = GetChance(effect), effect.strengthens or {}

        if effect.state ~= nil then
            ownStates[effect.state:lower()] = ownStates[effect.state:lower()] or effect.trigger == 'always'
        end

        if ComesWithAttack(effect) then
            local isStrike = effect.kind == 'damage' and effect.on == 'target'
            -- What Comes Only After A Use Is Left Out, Since The Bots Cannot Use Abilities Yet, And So Is What Comes With Burnt Mana, Of Which Many Creeps Have None
            local counts = chance ~= nil and effect.within == nil and not effect.isPerSecond and not takesMana

            if counts and (isStrike or effect.kind == 'heal' and effect.on == 'self' and effect.duration == nil and cooldown == 0) then
                table.insert(isStrike and description.strikes or description.heals, {
                    source = ability:GetTypeName(),
                    amount = effect.amount,
                    share = effect.unknown ~= nil and effect.unknown.amount ~= nil and effect.unknown.amount.target_health or 0,
                    chance = chance,
                    cooldown = cooldown > 0 and cooldown or nil,
                    duration = effect.duration ~= nil and effect.duration > 0 and effect.duration or nil,
                    isMagic = effect.type ~= nil and effect.type:find('Magic') ~= nil,
                    isPure = effect.type == 'None'
                })
            end
        elseif effect.trigger == 'always' and effect.condition == nil and effect.on ~= 'target' then
            if strengths.criticalchance ~= nil and strengths.criticalmultiplier ~= nil then
                description.criticalFactor = max(description.criticalFactor, 1 + strengths.criticalchance * (strengths.criticalmultiplier - 1))
            end

            if strengths.deflection ~= nil and strengths.deflection * (strengths.deflectionchance or 0) > description.deflection * description.deflectionChance then
                description.deflection, description.deflectionChance = strengths.deflection, strengths.deflectionchance
            end
        end
    end
end

-- Takes Back What The States Of The Hero Give To It That It Will Not Have For Long, Or Not Without A Friend, And Returns Whether Some Of It Cannot Be Told Apart
local function TakeBackLoans(description, hero, ownStates)
    local isBlended = false

    -- What Holds For The Hero Holds For Its Abilities And Its States Alike
    local function Holds(key)
        local ability = hero:GetAbility(0)

        return ability ~= nil and ability:HasModifierKey(key)
    end

    for _, state in ipairs(hero:GetStates() or {}) do
        local isOwn = ownStates[state.name:lower()]

        -- What The Hero Has Switched On Itself Stays As Well If It Has No End
        if not isOwn and (isOwn == nil or state.remainingTime ~= nil) then
            local strengths, hasMore = knowledge.GetStrengths(state.name, Holds)

            clearing.Weaken(description, strengths)
            description.maximumHealth = description.maximumHealth - (strengths.maxhealth or 0)
            description.attackRange = description.attackRange - (strengths.attackrange or 0)
            description.speed = description.speed - (strengths.movespeed or 0)
            isBlended = isBlended or hasMore

            for _, name in ipairs(blendedStrengths) do
                isBlended = isBlended or strengths[name] ~= nil
            end
        end
    end

    return isBlended
end

-- Returns The "building" And The "place", For Which The Team Looks Only Once As Long As The Building Stands
local function FindHill()
    if hill ~= nil and (hill.building == nil or hill.building:IsValid() and hill.building:IsAlive()) then
        return hill
    end

    local highest, lowest = -huge, huge

    hill = {}

    for _, building in pairs(HoN.GetUnitsInRadius(Vector3.Create(), huge, buildings + alive)) do
        local height = building:GetTeam() == object:GetTeam() and HoN.GetGroundHeight(building:GetPosition()) or -huge

        if height > highest then
            hill.building, highest = building, height
        end
    end

    for _, lane in ipairs(map.GetLanes()) do
        for distance = 0, map.GetLaneDistance(lane, map.GetLanePosition(lane, huge)), placeDistance do
            local place = map.GetLanePosition(lane, distance)
            local height = HoN.GetGroundHeight(place) or huge

            if height < lowest then
                hill.place, lowest = place, height
            end
        end
    end

    hill.place = highest - lowest >= clearing.uphillHeight and hill.place or nil

    return hill
end

-- Returns How Likely A Hit Of A Hero Misses On Level Ground And Uphill
-- The Match Server Tells That Only For A Target In Sight, And Only For Where It Stands Now, Which Fits Neither A Camp That Nobody Sees Nor A Creep That Walks Up To The Hero, So The Target Is A Building Of The Team
local function GetMissChances(hero, isShooter)
    local found = FindHill()
    local building, place = found.building, found.place
    local missChance = building ~= nil and hero:GetMissChance(building, building:GetPosition()) or 0

    if place ~= nil then
        return missChance, hero:GetMissChance(building, place)
    end

    return missChance, isShooter and 1 - (1 - missChance) * (1 - usualUphillMissChance) or missChance
end

-- Returns What Counts Of A Hero Of The Team For A Fight With A Camp; "former" Is What It Was Before If That Is Known, Than Which It Gets No Better While A State Strengthens It In A Way That Nobody Can Tell Apart
-- What Its Abilities Do When It Uses Them Is Not In Here Yet: It Belongs Into "strikes", Each With The Mana That It Costs, Once The Bots Can Use Abilities
function clearing.DescribeHero(hero, former)
    local position = hero:GetPosition()
    local turningAwayTime, turningBackTime = attack.GetTurningTimes(hero)
    local ownStates = {}

    local description = {
        x = position.x,
        y = position.y,
        health = hero:GetHealth(),
        maximumHealth = hero:GetMaxHealth(),
        healthRegen = hero:GetHealthRegen(),
        boundsRadius = hero:GetBoundsRadius(),
        speed = hero:GetMoveSpeed(),
        turningAwayTime = turningAwayTime or huge,
        turningBackTime = turningBackTime or huge,
        damage = (hero:GetFinalAttackDamageMin() + hero:GetFinalAttackDamageMax()) / 2,
        baseDamage = (hero:GetAttackDamageMin() + hero:GetAttackDamageMax()) / 2,
        attackRange = hero:GetAttackRange(),
        attackSpeed = hero:GetAttackSpeed(),
        cooldown = hero:GetAdjustedAttackCooldown(),
        duration = hero:GetAdjustedAttackDuration(),
        actionTime = hero:GetAdjustedAttackActionTime(),
        projectileSpeed = attack.GetProjectileSpeed(hero),
        armour = hero:GetArmor(),
        resistance = hero:GetPhysicalResistance(),
        evasionMelee = hero:GetEvasionMelee(),
        evasionRanged = hero:GetEvasionRanged(),
        lifeSteal = hero:GetLifeSteal(),
        criticalFactor = 1,
        deflection = 0,
        deflectionChance = 0,
        strikes = {},
        heals = {}
    }

    description.missChance, description.uphillMissChance = GetMissChances(hero, description.projectileSpeed ~= nil)

    for slot = 0, lastAbilitySlot do
        local ability = hero:GetAbility(slot)

        if ability ~= nil and ability:GetLevel() > 0 then
            AddTalents(description, ability, ownStates)
        end
    end

    for _, item in pairs(hero:GetInventory()) do
        AddTalents(description, item, ownStates)
    end

    if TakeBackLoans(description, hero, ownStates) and former ~= nil then
        for name, worth in pairs(worths) do
            if description[name] * worth > former[name] * worth then
                description[name] = former[name]
            end
        end
    end

    return description
end

-- Returns Whether A Hero Fights In Another Way Than It Did, And Whether It Is Weaker In Anything
function clearing.Compare(description, former)
    local hasChanged, isWeaker = false, false

    local function CompareValues(values, formerValues, signs)
        for name, sign in pairs(signs) do
            local value, formerValue = values[name] or 0, formerValues[name] or 0

            if abs(value - formerValue) > valueTolerance * max(1, abs(formerValue)) then
                hasChanged, isWeaker = true, isWeaker or value * sign < formerValue * sign
            end
        end
    end

    CompareValues(description, former, worths)

    for _, list in ipairs { 'strikes', 'heals' } do
        local places, count = {}, 0

        for _, strike in ipairs(description[list]) do
            places[strike.source] = places[strike.source] or {}
            table.insert(places[strike.source], strike)
        end

        for _, formerStrike in ipairs(former[list]) do
            local strike = table.remove(places[formerStrike.source] or {}, 1)

            if strike == nil then
                hasChanged, isWeaker = true, true
            else
                count = count + 1
                CompareValues(strike, formerStrike, strikeWorths)
            end
        end

        hasChanged = hasChanged or count < #description[list]
    end

    return hasChanged, isWeaker
end
