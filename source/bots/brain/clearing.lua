-- Plays Through How A Hero Clears A Camp Of The Jungle Before It Does So: Who Hits Whom, When Each Of The Creeps Dies, And How Much Health That Costs

-- This File Remembers Nothing About A Match, So That Whoever Looks For The Best Order Of The Creeps Can Play As Many Fights As It Likes
-- "DescribeCreep" And "DescribeHero" Note Everything That Counts Of Somebody In Sight, Since Nobody Can Ask A Creep Any More Once It Is Out Of Sight; All Times Are In Milliseconds
-- "Play" Goes By These Descriptions Alone, So Whoever Changes One Can Ask What Would Be If

local object = getfenv(0).object

object.clearing = {}

local attack, knowledge, clearing = object.attack, object.knowledge, object.clearing

local huge, ceil, max, min, sqrt = math.huge, math.ceil, math.max, math.min, math.sqrt

local stepLength, cornerDistance = attack.stepLength, attack.cornerDistance

-- Rules Of The Game That The Match Server Does Not Tell: How Near A Creep Has To Be To One That Is Hit, Or That Notices The Hero, To Come As Well; How Near To Its Place A Creep On Its Way Back Turns Around When It Is Hit; And For How Long It Follows Then
local helpingRange, returningRange, returningChaseTime = 500, 500, 3000

-- Somebody Who Follows Somebody Else Goes Where The Other One Is Now, So Nobody Walks For Longer Than This At A Time
local longestWalk = 200

-- No Fight With A Camp Takes As Long As This
local longestFight = 240000

-- The Last Place Of An Ability Of A Hero
local lastAbilitySlot = 8

-- What The Abilities Of Each Kind Of Creep Do To Its Attacks And To Its Friends
local talents = {}

-- Returns The First Step At Or After This Time
local function RoundUp(time)
    return ceil(time / stepLength - 0.001) * stepLength
end

local function GetDistance(x, y, otherX, otherY)
    local offsetX, offsetY = x - otherX, y - otherY

    return sqrt(offsetX * offsetX + offsetY * offsetY)
end

-----------------------------------------------------------------------------
-- Who Fights
-----------------------------------------------------------------------------

-- Returns What The Abilities Of A Kind Of Creep Do All The Time: How Much Harder It Hits On Average, And What It Gives To The Creeps Around It; Until They Have Been Read, They Do Nothing, And Each Answer Is Another Table
-- A Creep Uses None Of Its Other Abilities On A Single Hero, Unless A Player Controls It
local function GetTalents(unit, kind)
    if talents[kind] ~= nil then
        return talents[kind]
    end

    local talent = { criticalFactor = 1, auras = {} }
    local isComplete = true

    for _, name in ipairs(attack.GetAbilityNames(unit)) do
        if not knowledge.IsRead(name) then
            knowledge.ReadAhead(name)
            isComplete = false
        else
            for _, effect in ipairs((knowledge.Read(name) or { effects = {} }).effects) do
                local strengths = effect.trigger == 'always' and effect.condition == nil and effect.strengthens or nil

                if strengths ~= nil and effect.on == 'allies' then
                    table.insert(talent.auras, { state = effect.state, radius = effect.radius[1], strengths = strengths })
                elseif strengths ~= nil and strengths.criticalchance ~= nil and strengths.criticalmultiplier ~= nil then
                    talent.criticalFactor = 1 + strengths.criticalchance[1] * (strengths.criticalmultiplier[1] - 1)
                end
            end
        end
    end

    if isComplete then
        talents[kind] = talent
    end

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
        talents = GetTalents(unit, kind)
    }
end

-- Returns How Likely Something Is That Comes With An Attack, Or Nothing If It Depends On What Only The Match Decides
local function GetChance(effect)
    return effect.condition == nil and 1 or effect.chance
end

-- Adds What An Ability Or An Item Of The Hero Does To The Attacks Of The Hero And To Those Of The Creeps; What Stands In The Hero's Values Already, Such As More Damage, Is Not Counted Again
-- Reading It Can Take Longer Than A Frame Should, So Until It Has Been Read, It Does Nothing
local function AddTalents(description, ability)
    if not knowledge.HasEffects(ability) then
        return
    end

    for _, effect in ipairs(knowledge.GetEffects(ability)) do
        local chance, strengths = GetChance(effect), effect.strengthens or {}
        local comesWithAttack = effect.trigger == 'attack' or effect.trigger == 'hitting'

        if chance ~= nil and comesWithAttack and (effect.kind == 'damage' and effect.on == 'target' or effect.kind == 'heal' and effect.on == 'self') then
            local shares = effect.unknown ~= nil and effect.unknown.amount or {}

            table.insert(effect.kind == 'heal' and description.heals or description.strikes, {
                amount = effect.amount * chance,
                share = (shares.target_health or 0) * chance,
                isMagic = effect.type ~= nil and effect.type:find('Magic') ~= nil,
                isPure = effect.type == 'None'
            })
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

-- Returns What Counts Of A Hero Of The Team For A Fight With A Camp
-- What Its Abilities Do When It Uses Them Is Not In Here Yet: It Belongs Into "strikes", Each With The Mana That It Costs, Once The Bots Can Use Abilities
function clearing.DescribeHero(hero)
    local position = hero:GetPosition()
    local lowest, highest = hero:GetFinalAttackDamageMin(), hero:GetFinalAttackDamageMax()
    local turningAwayTime, turningBackTime = attack.GetTurningTimes(hero)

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
        damage = (lowest + highest) / 2,
        attackRange = hero:GetAttackRange(),
        cooldown = hero:GetAdjustedAttackCooldown(),
        duration = hero:GetAdjustedAttackDuration(),
        actionTime = hero:GetAdjustedAttackActionTime(),
        projectileSpeed = attack.GetProjectileSpeed(hero),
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

    for slot = 0, lastAbilitySlot do
        local ability = hero:GetAbility(slot)

        if ability ~= nil and ability:GetLevel() > 0 then
            AddTalents(description, ability)
        end
    end

    for _, item in pairs(hero:GetInventory()) do
        AddTalents(description, item)
    end

    return description
end

-----------------------------------------------------------------------------
-- The Fight
-----------------------------------------------------------------------------

-- Returns What A Hit Of The Hero Takes From A Creep On Average, Apart From A Share Of The Health That The Creep Has Left, Which Comes Second
local function GetHit(hero, creep)
    local amount = hero.damage * creep.vulnerability * hero.criticalFactor * (1 - creep.resistance)
    local share = 0

    for _, strike in ipairs(hero.strikes) do
        local part = strike.isPure and 1 or 1 - (strike.isMagic and creep.magicResistance or creep.resistance)

        amount, share = amount + strike.amount * part, share + strike.share * part
    end

    return amount, share
end

-- Returns What A Hit Of A Creep Takes From The Hero On Average
local function GetHurt(hero, creep, damage)
    local hurt = damage * creep.talents.criticalFactor
    local evasion = creep.projectileSpeed ~= nil and hero.evasionRanged or hero.evasionMelee

    -- What Is Deflected Comes Off Before Anything Else
    hurt = max(0, hurt - hero.deflection) * hero.deflectionChance + hurt * (1 - hero.deflectionChance)

    return hurt * creep.damageMultiplier * (1 - hero.resistance) * (1 - evasion)
end

-- Returns The Order In Which A Hero Loses The Least Health To A Camp If All Of Its Creeps Hit It From Beginning To End: Those Come First Whose Hits Cost The Most For The Time That It Takes To Kill Them
-- What A Creep Gives To Its Friends Counts As Its Own
function clearing.GetOrder(hero, creeps)
    local order, worth = {}, {}

    for index, creep in ipairs(creeps) do
        local strength = GetHurt(hero, creep, creep.damage) / creep.cooldown

        for _, aura in ipairs(creep.talents.auras) do
            for _, friend in ipairs(creeps) do
                if friend ~= creep and friend.states[aura.state] then
                    local base, speed = aura.strengths.basedamagemultiplier or { 0 }, aura.strengths.attackspeed or aura.strengths.attackspeedmultiplier or { 0 }

                    strength = strength + GetHurt(hero, friend, friend.damage) / friend.cooldown * (base[1] / (1 + base[1]) + speed[1] / friend.attackSpeed)
                end
            end
        end

        local amount, share = GetHit(hero, creep)

        order[index] = index
        worth[index] = strength / ceil(creep.health / (amount + share * creep.health / 2))
    end

    table.sort(order, function(first, second)
        if worth[first] ~= worth[second] then
            return worth[first] > worth[second]
        end

        return first < second
    end)

    return order
end

-- Returns Where A Hero That Comes From Its Place Begins To Fight A Camp: Where It Reaches The First Of The Creeps, Or Where One Of Them Notices It
local function FindStart(hero, creeps)
    local x, y = 0, 0

    for _, creep in ipairs(creeps) do
        x, y = x + creep.x / #creeps, y + creep.y / #creeps
    end

    local distance = GetDistance(hero.x, hero.y, x, y)
    local directionX, directionY = (hero.x - x) / max(distance, 1), (hero.y - y) / max(distance, 1)
    local farthest = 0

    for _, creep in ipairs(creeps) do
        local reach = max(hero.attackRange, creep.noticingRange) + (hero.boundsRadius + creep.boundsRadius) * cornerDistance
        local along = (creep.x - x) * directionX + (creep.y - y) * directionY
        local beside = (creep.x - x) * directionY - (creep.y - y) * directionX

        if reach > math.abs(beside) then
            farthest = max(farthest, along + sqrt(reach * reach - beside * beside))
        end
    end

    distance = min(distance, farthest)

    return x + directionX * distance, y + directionY * distance
end

-- Returns Which Share Of The Damage That A Creep Deals Comes Back As Health Through The Auras Of Its Friends
local function GetLifeSteal(creep, creeps)
    local share, counted = 0, {}

    for _, friend in ipairs(creeps) do
        for _, aura in ipairs(friend.talents.auras) do
            if creep.states[aura.state] and not counted[aura.state] then
                share, counted[aura.state] = share + (aura.strengths.lifesteal or { 0 })[1], true
            end
        end
    end

    return share
end

-- Has A Creep Lose What One That Died Has Given To It
local function LoseAura(foe, aura)
    local strengths = aura.strengths

    local function Get(name)
        return strengths[name] ~= nil and strengths[name][1] or 0
    end

    foe.damage = foe.damage / (1 + Get('basedamagemultiplier'))
    foe.healthRegen = foe.healthRegen - Get('healthregen') / 1000
    foe.lifeSteal = foe.lifeSteal - Get('lifesteal')

    local lostSpeed = Get('attackspeed') + Get('attackspeedmultiplier')

    if lostSpeed ~= 0 then
        local factor = foe.attackSpeed / (foe.attackSpeed - lostSpeed)

        foe.attackSpeed = foe.attackSpeed - lostSpeed
        foe.cooldown, foe.duration, foe.actionTime = foe.cooldown * factor, foe.duration * factor, foe.actionTime * factor
    end

    -- The Resistance Tells How Much Each Point Of The Armour Is Worth
    if Get('armor') ~= 0 and foe.armour > 0 and foe.resistance < 1 then
        local pointWorth = foe.resistance / (1 - foe.resistance) / foe.armour

        foe.armour = foe.armour - Get('armor')
        foe.resistance = pointWorth * foe.armour / (1 + pointWorth * foe.armour)
    end
end

-- Plays Through A Fight Of A Hero With The Creeps Of A Camp, Both As Described, And Returns How It Ends, Or Nothing If The Hero Dies
-- What "options" Can Have: "order" Is A List Of The Places Of The Creeps In Their List, In The Order In Which The Hero Takes Them; "isNight" Has The Creeps Sleep In Their Places Until One Of Them Is Hit; "harm" Is How Many Times As Hard As On Average The Creeps Hit; "stepsBack" Has The Hero Walk Away From Creeps Without A Projectile Between Its Swings, As Far As Its Target Stays In Reach, For Which There Has To Be Room Behind It; And "chaseTime" And "chaseDistance" Are Those Of The Camp
-- The Answer Has The "duration", The "healthCost", Which Is Below Zero If The Hero Has More Health Afterwards, The "lowestHealth" On The Way, "startX" And "startY" Where The Fight Begins, The "order", "deathTimes", One For Each Creep, And Whether A Creep "hasTurnedBack" On The Way, After Which A Little Decides How Often Each Of Them Strikes
function clearing.Play(hero, creeps, options)
    local order = options.order or clearing.GetOrder(hero, creeps)
    local chaseTime, chaseDistance, harm = options.chaseTime or huge, options.chaseDistance or huge, options.harm or 1
    local startX, startY = FindStart(hero, creeps)
    local heroX, heroY = startX, startY
    local heroSpeed, heroRegen = hero.speed / 1000, hero.healthRegen / 1000
    local heroActionTime, heroInterval = RoundUp(hero.actionTime), RoundUp(max(hero.cooldown, hero.duration))
    local health, lowestHealth = hero.health, hero.health
    local heroImpactTime, heroReadyTime, heroTurnedTime = nil, 0, 0
    local foes, shots, deathTimes = {}, {}, {}
    local time, place, remaining = 0, 1, #creeps
    local hasTurnedBack = false

    for index, creep in ipairs(creeps) do
        local corners = (hero.boundsRadius + creep.boundsRadius) * cornerDistance
        local amount, share = GetHit(hero, creep)

        foes[index] = {
            index = index,
            creep = creep,
            talents = creep.talents,
            projectileSpeed = creep.projectileSpeed,
            x = creep.x,
            y = creep.y,
            homeX = creep.homeX or creep.x,
            homeY = creep.homeY or creep.y,
            health = creep.health,
            maximumHealth = creep.maximumHealth,
            healthRegen = creep.healthRegen / 1000,
            regenTime = 0,
            lifeSteal = GetLifeSteal(creep, creeps),
            speed = creep.speed / 1000,
            damage = creep.damage,
            armour = creep.armour,
            resistance = creep.resistance,
            attackSpeed = creep.attackSpeed,
            cooldown = creep.cooldown,
            duration = creep.duration,
            actionTime = creep.actionTime,
            reach = creep.attackRange + corners,
            heroReach = hero.attackRange + corners,
            noticingReach = creep.noticingRange + corners,
            isAwake = not options.isNight,
            leash = chaseDistance + creep.boundsRadius * cornerDistance,
            hitAmount = amount,
            hitShare = share,
            state = 'holding',
            readyTime = 0,
            freeTime = 0
        }
    end

    -- Has A Creep Go For The Hero, Unless It Is Too Far On Its Way Back
    local function Rouse(foe)
        foe.isAwake = true

        if foe.state == 'holding' then
            foe.state, foe.chaseEnd = 'chasing', time + chaseTime
        elseif foe.state == 'returning' and GetDistance(foe.x, foe.y, foe.homeX, foe.homeY) <= returningRange then
            foe.state, foe.chaseEnd = 'chasing', time + returningChaseTime
        end
    end

    local function RouseAll(caller)
        Rouse(caller)

        for _, foe in ipairs(foes) do
            if foe ~= caller and foe.health > 0 and GetDistance(foe.x, foe.y, caller.x, caller.y) <= helpingRange then
                Rouse(foe)
            end
        end
    end

    local function Die(foe)
        foe.health = 0
        deathTimes[foe.index] = time
        remaining = remaining - 1

        for _, aura in ipairs(foe.talents.auras) do
            for _, other in ipairs(foes) do
                local hasAnother = false

                for _, giver in ipairs(foes) do
                    for _, otherAura in ipairs(giver.health > 0 and giver.talents.auras or {}) do
                        hasAnother = hasAnother or otherAura.state == aura.state
                    end
                end

                if other.health > 0 and other.creep.states[aura.state] and not hasAnother then
                    LoseAura(other, aura)
                    other.hurt = nil
                    other.hitAmount, other.hitShare = GetHit(hero, { vulnerability = other.creep.vulnerability, resistance = other.resistance, magicResistance = other.creep.magicResistance })
                end
            end
        end
    end

    local function Hit(foe)
        if foe.health <= 0 then
            return
        end

        foe.health = min(foe.maximumHealth, foe.health + (time - foe.regenTime) * foe.healthRegen)
        foe.regenTime = time

        local damage = min(foe.health, foe.hitAmount + foe.hitShare * foe.health)

        health = health + damage * hero.lifeSteal

        for _, heal in ipairs(hero.heals) do
            health = health + heal.amount + heal.share * foe.health
        end

        health = min(health, hero.maximumHealth)
        foe.health = foe.health - damage
        RouseAll(foe)

        if foe.health <= 0 then
            Die(foe)
        end
    end

    -- Has What A Creep Hits With Arrive At The Hero
    local function Hurt(foe, hurt)
        health = health - hurt

        if foe.health > 0 then
            foe.health = min(foe.maximumHealth, foe.health + hurt * foe.lifeSteal)
        end
    end

    -- Returns The Nearest Creep That The Hero Can Keep Away From
    local function FindPursuer()
        local pursuer, pursuerDistance = nil, hero.attackRange

        for _, foe in ipairs(foes) do
            if foe.health > 0 and foe.state == 'chasing' and foe.projectileSpeed == nil then
                local distance = GetDistance(heroX, heroY, foe.x, foe.y)

                if distance < pursuerDistance and distance > 0 then
                    pursuer, pursuerDistance = foe, distance
                end
            end
        end

        return pursuer, pursuerDistance
    end

    while remaining > 0 do
        if time > longestFight then
            return nil
        end

        local target = foes[order[place]]

        while target.health <= 0 do
            place = place + 1
            target = foes[order[place]]
        end

        local nextTime = time + longestWalk
        local isHeroWalking, pursuer, pursuerDistance, room = false, nil, nil, 0

        -- What The Hero Does From Now On
        if heroImpactTime == nil then
            local missing = GetDistance(heroX, heroY, target.x, target.y) - target.heroReach

            if options.stepsBack and time < heroReadyTime - hero.turningBackTime then
                pursuer, pursuerDistance = FindPursuer()
            end

            if pursuer ~= nil and time < heroTurnedTime then
                nextTime = min(nextTime, heroTurnedTime)
            elseif pursuer ~= nil then
                room = max(0, -missing)
                nextTime = min(nextTime, heroReadyTime - hero.turningBackTime, room > 1 and time + RoundUp(room / heroSpeed) or nextTime)
            elseif missing > 0.01 then
                isHeroWalking = true
                nextTime = min(nextTime, time + RoundUp(missing / heroSpeed))
            elseif time >= heroReadyTime then
                heroImpactTime, heroReadyTime = time + heroActionTime, time + heroInterval
            else
                nextTime = min(nextTime, heroReadyTime)
            end
        end

        if heroImpactTime ~= nil then
            nextTime = min(nextTime, heroImpactTime)
        end

        -- What Each Of The Creeps Does From Now On
        for _, foe in ipairs(foes) do
            if foe.health > 0 then
                local offsetX, offsetY = heroX - foe.x, heroY - foe.y
                local distance = sqrt(offsetX * offsetX + offsetY * offsetY)

                foe.goal = nil

                if foe.state == 'holding' and foe.isAwake and distance <= foe.noticingReach then
                    RouseAll(foe)
                elseif foe.state == 'chasing' and foe.impactTime == nil and time >= foe.freeTime and time >= foe.chaseEnd then
                    if GetDistance(foe.x, foe.y, foe.homeX, foe.homeY) > foe.leash then
                        foe.state, hasTurnedBack = 'returning', true
                    else
                        foe.state = 'holding'

                        if distance <= foe.noticingReach then
                            Rouse(foe)
                        else
                            hasTurnedBack = true
                        end
                    end
                end

                if foe.impactTime ~= nil then
                    nextTime = min(nextTime, foe.impactTime)
                elseif foe.state == 'chasing' then
                    local missing = distance - foe.reach

                    if time < foe.freeTime then
                        nextTime = min(nextTime, foe.freeTime)
                    elseif missing > 0.01 then
                        foe.goal, foe.goalDistance = 'hero', missing
                        nextTime = min(nextTime, time + RoundUp(missing / foe.speed))
                    elseif time >= foe.readyTime then
                        foe.impactTime = time + RoundUp(foe.actionTime)
                        foe.freeTime = time + RoundUp(foe.duration)
                        foe.readyTime = time + RoundUp(foe.cooldown)
                        nextTime = min(nextTime, foe.impactTime)
                    else
                        nextTime = min(nextTime, foe.readyTime)
                    end
                else
                    local missing = GetDistance(foe.x, foe.y, foe.homeX, foe.homeY)

                    if missing > 0.01 then
                        foe.goal, foe.goalDistance = 'home', missing
                        nextTime = min(nextTime, time + RoundUp(missing / foe.speed))
                    else
                        foe.state, foe.isAwake = 'holding', not options.isNight
                    end
                end
            end

            -- What Is In The Air Lands, Even If Whoever Has Launched It Is Dead
            if foe.landingTime ~= nil then
                nextTime = min(nextTime, foe.landingTime)
            end
        end

        for _, shot in ipairs(shots) do
            nextTime = min(nextTime, shot.time)
        end

        nextTime = max(nextTime, time + stepLength)

        -- Everybody Walks Until Then
        local duration = nextTime - time
        local formerX, formerY = heroX, heroY

        if isHeroWalking then
            local offsetX, offsetY = target.x - heroX, target.y - heroY
            local distance = sqrt(offsetX * offsetX + offsetY * offsetY)
            local share = min(duration * heroSpeed, distance - target.heroReach) / distance

            heroX, heroY = heroX + offsetX * share, heroY + offsetY * share
        elseif room > 0 then
            local share = min(duration * heroSpeed, room) / pursuerDistance

            heroX, heroY = heroX + (heroX - pursuer.x) * share, heroY + (heroY - pursuer.y) * share
        end

        for _, foe in ipairs(foes) do
            if foe.health > 0 and foe.goal ~= nil then
                local goalX, goalY = foe.goal == 'hero' and formerX or foe.homeX, foe.goal == 'hero' and formerY or foe.homeY
                local offsetX, offsetY = goalX - foe.x, goalY - foe.y
                local distance = sqrt(offsetX * offsetX + offsetY * offsetY)
                local share = min(duration * foe.speed, foe.goalDistance) / distance

                foe.x, foe.y = foe.x + offsetX * share, foe.y + offsetY * share
            end
        end

        time = nextTime
        health = min(hero.maximumHealth, health + duration * heroRegen)

        -- What Lands Then
        if heroImpactTime == time then
            heroImpactTime, heroTurnedTime = nil, time + hero.turningAwayTime

            if hero.projectileSpeed == nil then
                Hit(target)
            else
                table.insert(shots, { foe = target, time = time + max(stepLength, RoundUp(GetDistance(heroX, heroY, target.x, target.y) / hero.projectileSpeed * 1000)) })
            end
        end

        while #shots > 0 and shots[1].time <= time do
            Hit(table.remove(shots, 1).foe)
        end

        for _, foe in ipairs(foes) do
            if foe.landingTime ~= nil and foe.landingTime <= time then
                foe.landingTime = nil
                Hurt(foe, foe.landingHurt)
            end

            if foe.health > 0 and foe.impactTime == time then
                foe.impactTime = nil
                foe.hurt = foe.hurt or harm * GetHurt(hero, foe.creep, foe.damage)

                if foe.projectileSpeed == nil then
                    Hurt(foe, foe.hurt)
                else
                    foe.landingHurt = foe.hurt
                    foe.landingTime = time + max(stepLength, RoundUp(GetDistance(heroX, heroY, foe.x, foe.y) / foe.projectileSpeed * 1000))
                end
            end
        end

        lowestHealth = min(lowestHealth, health)

        if lowestHealth <= 0 then
            return nil
        end
    end

    return { duration = time, healthCost = hero.health - health, lowestHealth = lowestHealth, startX = startX, startY = startY, order = order, deathTimes = deathTimes, hasTurnedBack = hasTurnedBack }
end
