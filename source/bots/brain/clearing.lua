-- Plays Through How A Hero Clears A Camp Of The Jungle Before It Does So: Who Hits Whom, When Each Of The Creeps Dies, And How Much Health That Costs

-- This File Remembers Nothing About A Match, So That Whoever Looks For The Best Order Of The Creeps Can Play As Many Fights As It Likes
-- "DescribeCreep" And "DescribeHero" In "clearing_descriptions.lua" Note Everything That Counts Of Somebody In Sight, Since Nobody Can Ask A Creep Any More Once It Is Out Of Sight; All Times Are In Milliseconds
-- "Play" Goes By These Descriptions Alone, So Whoever Changes One Can Ask What Would Be If

local object = getfenv(0).object

object.clearing = {}

runfile '/bots/brain/clearing_descriptions.lua'

local attack, clearing = object.attack, object.clearing

local huge, ceil, max, min, sqrt = math.huge, math.ceil, math.max, math.min, math.sqrt

local stepLength, cornerDistance = attack.stepLength, attack.cornerDistance

-- Rules Of The Game That The Match Server Does Not Tell: How Near A Creep Has To Be To One That Is Hit, Or That Notices The Hero, To Come As Well; How Near To Its Place A Creep On Its Way Back Turns Around When It Is Hit; And For How Long It Follows Then
local helpingRange, returningRange, returningChaseTime = 500, 500, 3000

-- Somebody Who Follows Somebody Else Goes Where The Other One Is Now, So Nobody Walks For Longer Than This At A Time
local longestWalk = 200

-- How Much Higher The Target Has To Stand For A Shot To Miss More Often, And How Likely It Misses Then, Which The Match Server Does Not Tell Either
local uphillHeight, uphillMissChance = 65, 0.25

-- No Fight With A Camp Takes As Long As This
local longestFight = 240000

-- Returns The First Step At Or After This Time
local function RoundUp(time)
    return ceil(time / stepLength - 0.001) * stepLength
end

local function GetDistance(x, y, otherX, otherY)
    local offsetX, offsetY = x - otherX, y - otherY

    return sqrt(offsetX * offsetX + offsetY * offsetY)
end

-----------------------------------------------------------------------------
-- The Fight
-----------------------------------------------------------------------------

-- Returns Which Part Of A Strike Gets Through The Armour Of A Creep
local function GetPart(strike, creep)
    return strike.isPure and 1 or 1 - (strike.isMagic and creep.magicResistance or creep.resistance)
end

-- Returns What Each Hit Of The Hero Takes From A Creep On Average, Apart From A Share Of The Health That The Creep Has Left, Which Comes Second, And From The Strikes That Do Not Come At Once With Every Hit
local function GetHit(hero, creep)
    local amount = hero.damage * creep.vulnerability * hero.criticalFactor * (1 - creep.resistance)
    local share = 0

    for _, strike in ipairs(hero.strikes) do
        if strike.cooldown == nil and strike.duration == nil then
            local part = strike.chance * GetPart(strike, creep)

            amount, share = amount + strike.amount * part, share + strike.share * part
        end
    end

    return amount, share
end

-- Returns The Same With Those Strikes, As If Each Hit Had Its Share Of Them
local function GetAverageHit(hero, creep)
    local amount, share = GetHit(hero, creep)

    for _, strike in ipairs(hero.strikes) do
        if strike.cooldown ~= nil or strike.duration ~= nil then
            local hitCount = max((strike.cooldown or 0) / hero.cooldown + 1 / strike.chance - 1, (strike.duration or 0) / hero.cooldown, 1)
            local part = GetPart(strike, creep) / hitCount

            amount, share = amount + strike.amount * part, share + strike.share * part
        end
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
                    local base, speed = aura.strengths.basedamagemultiplier or 0, aura.strengths.attackspeed or aura.strengths.attackspeedmultiplier or 0

                    strength = strength + GetHurt(hero, friend, friend.damage) / friend.cooldown * (base / (1 + base) + speed / friend.attackSpeed)
                end
            end
        end

        local amount, share = GetAverageHit(hero, creep)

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
                share, counted[aura.state] = share + (aura.strengths.lifesteal or 0), true
            end
        end
    end

    return share
end

-- Plays Through A Fight Of A Hero With The Creeps Of A Camp, Both As Described, And Returns How It Ends, Or Nothing If The Hero Dies
-- What "options" Can Have: "order" Is A List Of The Places Of The Creeps In Their List, In The Order In Which The Hero Takes Them; "isNight" Has The Creeps Sleep In Their Places Until One Of Them Is Hit; "harm" Is How Many Times As Hard As On Average The Creeps Hit; "stepsBack" Has The Hero Walk Away From Creeps Without A Projectile Between Its Swings, As Far As Its Target Stays In Reach, For Which There Has To Be Room Behind It; "GetHeight" Returns How High The Ground Is At A Place, Given As Two Numbers, Without Which All Of It Is Level; And "chaseTime" And "chaseDistance" Are Those Of The Camp
-- What Creeps Miss Because They Shoot Uphill Is Not Reckoned With, Which Can Only Help The Hero, And Neither Is What Any Friend Of The Hero Does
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
    local foes, shots, deathTimes, extras = {}, {}, {}, {}
    local time, place, remaining = 0, 1, #creeps
    local hasTurnedBack = false
    local swingTarget

    -- The Strikes That Do Not Come At Once With Every Hit; Luck Lets One With A Chance Wait As Long As On Average
    for _, strike in ipairs(hero.strikes) do
        if strike.cooldown ~= nil or strike.duration ~= nil then
            local wait = (1 / strike.chance - 1) * heroInterval

            table.insert(extras, { strike = strike, interval = (strike.cooldown or 0) + wait, readyTime = wait })
        end
    end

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
            healthRegen = creep.healthRegen,
            settledTime = 0,
            burns = {},
            lifeSteal = GetLifeSteal(creep, creeps),
            speed = creep.speed / 1000,
            damage = creep.damage,
            baseDamage = creep.baseDamage,
            armour = creep.armour,
            resistance = creep.resistance,
            magicResistance = creep.magicResistance,
            vulnerability = creep.vulnerability,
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
                    clearing.Weaken(other, aura.strengths)
                    other.hurt = nil
                    other.hitAmount, other.hitShare = GetHit(hero, other)
                end
            end
        end
    end

    -- Has A Creep Get And Lose What It Has Got And Lost By Itself Since The Last Time
    local function Settle(foe)
        local gain = (time - foe.settledTime) / 1000 * foe.healthRegen

        for index = 1, #extras do
            local burn = foe.burns[index]

            if burn ~= nil then
                gain = gain - burn.loss * max(0, min(time, burn.endTime) - foe.settledTime)
            end
        end

        foe.health, foe.settledTime = min(foe.maximumHealth, foe.health + gain), time
    end

    -- Notes When A Creep Burns To Death If Nobody Hits It Again
    local function NoteBurning(foe)
        local loss, endTime = -foe.healthRegen / 1000, huge

        for index = 1, #extras do
            local burn = foe.burns[index]

            if burn ~= nil and burn.endTime > time then
                loss, endTime = loss + burn.loss, min(endTime, burn.endTime)
            end
        end

        foe.burningTime = endTime < huge and time + max(stepLength, RoundUp(loss > 0 and min(foe.health / loss, endTime - time) or endTime - time)) or nil
    end

    -- Has The Hero Hit A Creep, With Which Part Of The Damage On Average
    local function Hit(foe, part)
        if foe.health <= 0 then
            return
        end

        Settle(foe)

        local damage = foe.hitAmount + foe.hitShare * foe.health

        for index, extra in ipairs(extras) do
            if time >= extra.readyTime then
                local strike = extra.strike
                local amount = (strike.amount + strike.share * foe.health) * GetPart(strike, foe)

                if strike.duration ~= nil then
                    foe.burns[index] = { loss = amount * part / strike.duration, endTime = time + strike.duration }
                else
                    damage = damage + amount
                end

                extra.readyTime = time + extra.interval
            end
        end

        damage = min(foe.health, damage * part)
        health = health + damage * hero.lifeSteal

        for _, heal in ipairs(hero.heals) do
            health = health + (heal.amount + heal.share * foe.health) * heal.chance * part
        end

        health = min(health, hero.maximumHealth)
        foe.health = foe.health - damage
        RouseAll(foe)

        if foe.health <= 0 then
            Die(foe)
        else
            NoteBurning(foe)
        end
    end

    -- Returns Which Part Of The Shots Of The Hero Hits A Creep From Where The Hero Stands
    local function GetAim(foe)
        local isUphill = options.GetHeight ~= nil and options.GetHeight(foe.x, foe.y) - options.GetHeight(heroX, heroY) >= uphillHeight

        return isUphill and 1 - uphillMissChance or 1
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

        -- Whoever Swings At Somebody Who Dies Meanwhile Can Begin Again At Once
        if heroImpactTime ~= nil and swingTarget ~= target then
            heroImpactTime, heroReadyTime = nil, time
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
                heroImpactTime, heroReadyTime, swingTarget = time + heroActionTime, time + heroInterval, target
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

            if foe.health > 0 and foe.burningTime ~= nil then
                nextTime = min(nextTime, foe.burningTime)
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
                Hit(target, 1)
            else
                table.insert(shots, { foe = target, part = GetAim(target), time = time + max(stepLength, RoundUp(GetDistance(heroX, heroY, target.x, target.y) / hero.projectileSpeed * 1000)) })
            end
        end

        while #shots > 0 and shots[1].time <= time do
            local shot = table.remove(shots, 1)

            Hit(shot.foe, shot.part)
        end

        for _, foe in ipairs(foes) do
            if foe.health > 0 and foe.burningTime ~= nil and foe.burningTime <= time then
                Settle(foe)

                if foe.health < 0.01 then
                    Die(foe)
                else
                    NoteBurning(foe)
                end
            end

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
