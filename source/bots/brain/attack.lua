-- What An Attack Does: How Much It Takes From Its Target, And When It Would Do So If It Were Ordered Now, For Any Two Units That The Bot Sees

local object = getfenv(0).object

object.attack = {}

local attack = object.attack

-- What The Match Server Does, But No Call Tells
-- The Match Goes On In Steps Of This Length, In Milliseconds, And Units Do Nothing Between Them
local stepLength = 50

attack.stepLength = stepLength

-- A Unit Does Not Begin To Swing Or To Walk While It Looks Farther Away Than This, In Degrees, From Where The Target Is
local swingingAngle, walkingAngle = 90, 120

-- An Attack Reaches From The Corner Of The Square Around One Unit To That Of The Other
local cornerDistance = math.sqrt(2)

-- What This Bot Has Read From Definitions While It Had No Team Brain
local ownReadings = {}

-- Returns What Is Known From The Definitions Of Units And Projectiles, By Their Names; The Match Server Reads A File For Each Definition, So The Bots Of A Team Keep What They Have Read For Each Other
local function GetReadings()
    local teamBrain = HoN.GetTeamBotBrain()

    return teamBrain ~= nil and teamBrain.readings or ownReadings
end

-- Returns The Values Of An Attribute, Which Can Have One For Each Level
local function ReadLevels(text, Read)
    local values = {}

    for part in (text or ''):gmatch('[^,]+') do
        table.insert(values, Read(part))
    end

    return values
end

-- Returns The Value That Counts For A Unit, Where The Last One Is Also That Of All Higher Levels, Or Nothing If It Depends On A Level That The Bot Cannot Know
local function GetForLevel(values, unit)
    if #values < 2 then
        return values[1]
    end

    local level = unit:GetLevel()

    return level ~= nil and values[math.max(1, math.min(level, #values))] or nil
end

local function ReadName(text)
    return text:match('%S+')
end

-- An Offset Has Three Numbers, And The Second One Is How Far In Front Of The Unit Its Projectile Starts
local function ReadForwardOffset(text)
    return tonumber(text:match('%S+%s+(%S+)'))
end

-- Returns The First Child With This Name, And With This Value In One Of Its Attributes, If One Is Given
local function FindChild(node, name, attribute, value)
    for _, child in ipairs(node ~= nil and node.children or {}) do
        if child.name == name and (attribute == nil or child.attributes[attribute] == value) then
            return child
        end
    end
end

-- Returns What The Definition Of A Unit Says About Its Attacks
local function GetUnitAttack(unit)
    local readings, typeName = GetReadings(), unit:GetTypeName()

    if readings[typeName] == nil then
        local definition = HoN.GetDefinition(typeName)
        local attributes = definition.attributes
        local piercing = FindChild(FindChild(definition, 'onattackingdamageevent'), 'setvalue', 'name', 'damage_armorpiercepercent')
        local againstHeroes = FindChild(FindChild(definition, 'onattackpreimpact'), 'cantarget', 'targetscheme', 'enemy_heroes')

        readings[typeName] = {
            projectiles = ReadLevels(attributes.attackprojectile, ReadName),
            forwardOffsets = ReadLevels(attributes.attackoffset, ReadForwardOffset),
            turningPerStep = (tonumber(attributes.turnrate) or 0) * stepLength / 1000,
            canWalk = attributes.movespeed ~= nil,
            aggroRange = tonumber(attributes.aggrorange),
            ignoredArmour = ReadLevels(piercing ~= nil and piercing.attributes.b or nil, tonumber),
            actionsAgainstHeroes = againstHeroes ~= nil and againstHeroes.children or {}
        }
    end

    return readings[typeName]
end

-- Works Out What The Script Of A Unit, Such As A Tower, Adds To Its Hits On Enemy Heroes
local function GetDamageAgainstHeroes(unitAttack)
    local variables = { time = HoN.GetMatchTime(), result = 0 }
    local damage = 0

    for _, action in ipairs(unitAttack.actionsAgainstHeroes) do
        local first = variables[action.attributes.a] or tonumber(action.attributes.a)
        local second = variables[action.attributes.b] or tonumber(action.attributes.b)
        local value = action.attributes.op == 'mult' and first * second or first + second

        if action.name == 'evaluate' then
            variables.result = value
        elseif action.name == 'bonusdamageadd' then
            damage = damage + value
        end
    end

    return damage
end

local function CountSteps(duration)
    return math.max(0, math.ceil(duration / stepLength))
end

-- Returns In How Many Steps A Unit Turns Until It Looks No Farther Away From The Target Than It May
local function CountTurningSteps(angle, allowedAngle, turningPerStep)
    -- What Cannot Turn, Such As An Immobilised Unit, Attacks In Every Direction
    if angle <= allowedAngle or turningPerStep == 0 then
        return 0
    end

    return math.ceil((angle - allowedAngle) / turningPerStep)
end

-- Returns How Many Degrees Lie Between Where A Unit Looks And Where The Target Is
local function GetAngle(unit, position, targetPosition)
    local heading = unit:GetHeading()
    local direction = targetPosition - position

    return math.deg(math.abs(math.atan2(heading.x * direction.y - heading.y * direction.x, heading.x * direction.x + heading.y * direction.y)))
end

-- Returns The Speed Of A Unit's Projectile, In Game Units Per Second, Or Nothing For A Unit Without One
function attack.GetProjectileSpeed(unit)
    local readings, projectile = GetReadings(), GetForLevel(GetUnitAttack(unit).projectiles, unit)

    if projectile == nil then
        return nil
    end

    readings[projectile] = readings[projectile] or tonumber(HoN.GetDefinition(projectile).attributes.speed)

    return readings[projectile]
end

-- Returns The Lowest And The Highest Damage Of A Hit After The Multiplier And The Armour, Or Nothing If The Bot Cannot Know It
function attack.GetDamage(attacker, target)
    local lowest, highest = attacker:GetFinalAttackDamageMin(), attacker:GetFinalAttackDamageMax()
    local multiplier, resistance = attacker:GetAttackMultiplier(target), target:GetPhysicalResistance()

    if lowest == nil or multiplier == nil or resistance == nil or not attacker:GetCanAttack() then
        return nil
    end

    local unitAttack = GetUnitAttack(attacker)
    local ignoredArmour = GetForLevel(unitAttack.ignoredArmour, attacker)

    -- Armour Below Zero Helps The Attacker, So It Is Never Ignored
    if ignoredArmour ~= nil and resistance > 0 then
        resistance = resistance * (1 - ignoredArmour) / (1 - resistance * ignoredArmour)
    end

    local share = multiplier * (1 - resistance)
    local bonus = target:IsHero() and target:GetTeam() ~= attacker:GetTeam() and GetDamageAgainstHeroes(unitAttack) or 0

    return (lowest + bonus) * share, (highest + bonus) * share
end

-- Returns When A Hit Would Do Its Damage If The Attack Were Ordered Now And The Target Stayed Where It Is, Or Nothing If The Bot Cannot Know It
function attack.GetLandingTime(attacker, target)
    local timing, targetPosition = attacker:GetAttackTiming(), target:GetPosition()

    if timing == nil or targetPosition == nil or not attacker:GetCanAttack() or attacker:IsStunned() or attacker:IsDisarmed() then
        return nil
    end

    local now = HoN.GetGameTime()
    local position = attacker:GetPosition()
    local unitAttack = GetUnitAttack(attacker)
    local angle = GetAngle(attacker, position, targetPosition)
    local distance = Vector3.Distance2D(position, targetPosition)
    local turningPerStep = attacker:IsImmobilized() and 0 or unitAttack.turningPerStep
    local steps

    if timing.impactTime ~= nil and attacker:GetAttackTarget() == target then
        -- The Order Would Not Interrupt This Swing
        steps = CountSteps(timing.impactTime - now)
    else
        -- A Swing At Another Target Would Be Broken Off, After Which The Unit Is Ready
        local waitingSteps = timing.impactTime == nil and timing.readyTime ~= nil and CountSteps(timing.readyTime - now) or 0
        local missingDistance = distance - attacker:GetAttackRange() - (attacker:GetBoundsRadius() + target:GetBoundsRadius()) * cornerDistance

        if missingDistance > 0 then
            if not unitAttack.canWalk or attacker:IsImmobilized() then
                return nil
            end

            -- The Unit Turns While It Walks, Starts In The Present Step, And Begins To Swing In The One In Which It Arrives
            local distancePerStep = attacker:GetMoveSpeed() * stepLength / 1000
            local walkingSteps = math.ceil(missingDistance / distancePerStep)
            local approachSteps = math.max(0, CountTurningSteps(angle, walkingAngle, turningPerStep) - 1) + walkingSteps

            waitingSteps = math.max(waitingSteps, approachSteps - 1)
            distance = distance - walkingSteps * distancePerStep
            angle = math.max(0, angle - approachSteps * turningPerStep)
        end

        -- A Unit That Stands In Range Only Turns Once It Is Ready
        waitingSteps = waitingSteps + CountTurningSteps(angle, swingingAngle, turningPerStep)
        steps = CountSteps(waitingSteps * stepLength + attacker:GetAdjustedAttackActionTime())
    end

    local projectileSpeed = attack.GetProjectileSpeed(attacker)

    if projectileSpeed ~= nil then
        -- Nearly Every Unit Has Turned To The Target By The Time Its Projectile Starts In Front Of It
        local forwardOffset = GetForLevel(unitAttack.forwardOffsets, attacker) or 0

        steps = steps + math.max(1, CountSteps((distance - forwardOffset) / projectileSpeed * 1000))
    end

    return now + steps * stepLength
end

-- Returns How Far Away A Unit Notices An Enemy By Itself, In Game Units, Measured Between The Edges Of The Two, Or Nothing If The Bot Cannot Know It
function attack.GetAggroRange(unit)
    local unitAttack = GetUnitAttack(unit)

    return unitAttack ~= nil and unitAttack.aggroRange or nil
end

-- Returns The Type Name Of A Unit's Projectile, And How Far In Front Of The Unit It Starts, Or Nothing For A Unit Without One And If The Bot Cannot Know It
function attack.GetProjectile(unit)
    local unitAttack = GetUnitAttack(unit)
    local projectile = unitAttack ~= nil and GetForLevel(unitAttack.projectiles, unit) or nil

    if projectile == nil then
        return nil
    end

    return projectile, GetForLevel(unitAttack.forwardOffsets, unit) or 0
end
