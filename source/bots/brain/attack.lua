-- What An Attack Does: How Much It Takes From Its Target, And When It Would Do So If It Were Ordered Now, For Any Two Units That The Bot Sees

local object = getfenv(0).object

object.attack = {}

local attack = object.attack

-- The Match Goes On In Steps Of This Length, In Milliseconds, And Units Do Nothing Between Them
local stepLength = HoN.GetFrameLength()

attack.stepLength = stepLength

-- An Attack Reaches From The Corner Of The Square Around One Unit To That Of The Other
local cornerDistance = math.sqrt(2)

attack.cornerDistance = cornerDistance

-- The Last Place Of An Ability In The Definition Of A Unit
local lastAbilitySlot = 8

-- What This Bot Has Read From Definitions While It Had No Team Brain, With FALSE For What Could Not Be Read
local ownReadings = {}

-- Returns What Is Known From The Definitions Of Units And Projectiles, By Their Names; The Match Server Reads A File For Each Definition, So The Bots Of A Team Keep What They Have Read For Each Other
local function GetReadings()
    -- Only The Team's Brain Has Readings Itself, Which Are Those Of Its Bots, And It Must Not Ask For Itself
    return object.readings or (HoN.GetTeamBotBrain() or {}).readings or ownReadings
end

-- Returns The Values Of An Attribute, Which Can Have One For Each Level
local function ReadLevels(text, Read)
    local values = {}

    for part in (text or ''):gmatch('[^,]+') do
        table.insert(values, Read(part))
    end

    return values
end

-- Returns The Value That Counts At A Level, Where The Last One Is Also That Of All Higher Levels, Or Nothing If It Depends On A Level That The Bot Cannot Know
local function GetAtLevel(values, level)
    if #values < 2 then
        return values[1]
    end

    return level ~= nil and values[math.max(1, math.min(level, #values))] or nil
end

local function GetForLevel(values, unit)
    return GetAtLevel(values, #values > 1 and unit:GetLevel() or nil)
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

-- Reads An Action Of A Script, Whose Two Values Can Be Numbers, Each With One For Each Level, Or Names Of Variables
local function ReadAction(node)
    return {
        name = node.name,
        operation = node.attributes.op,
        first = ReadLevels(node.attributes.a, ReadName),
        second = ReadLevels(node.attributes.b, ReadName)
    }
end

-- Collects The Names Of All Projectiles That A Definition Gives To The Attacks Of A Unit, Whose Looks And Modifiers Can Each Have Their Own
local function CollectProjectiles(node, names)
    for _, name in ipairs(ReadLevels(node.attributes.attackprojectile, ReadName)) do
        names[name] = true
    end

    for _, child in ipairs(node.children) do
        CollectProjectiles(child, names)
    end

    return names
end

-- Collects The Names Of The Abilities That A Unit Has From The Beginning
local function CollectAbilities(attributes)
    local names = {}

    for slot = 0, lastAbilitySlot do
        local name = attributes['inventory' .. slot] or ''

        if name ~= '' then
            table.insert(names, name)
        end
    end

    return names
end

local function ReadUnitAttack(definition)
    local attributes = definition.attributes
    local piercing = FindChild(FindChild(definition, 'onattackingdamageevent'), 'setvalue', 'name', 'damage_armorpiercepercent')
    local againstHeroes = FindChild(FindChild(definition, 'onattackpreimpact'), 'cantarget', 'targetscheme', 'enemy_heroes')
    local actionsAgainstHeroes = {}

    for _, action in ipairs(againstHeroes ~= nil and againstHeroes.children or {}) do
        table.insert(actionsAgainstHeroes, ReadAction(action))
    end

    return {
        attributes = attributes,
        projectiles = ReadLevels(attributes.attackprojectile, ReadName),
        projectileNames = CollectProjectiles(definition, {}),
        forwardOffsets = ReadLevels(attributes.attackoffset, ReadForwardOffset),
        turningPerStep = (tonumber(attributes.turnrate) or 0) * stepLength / 1000,
        canWalk = attributes.movespeed ~= nil and attributes.ismobile ~= 'false',
        aggroRange = tonumber(attributes.aggrorange),
        proximityRange = tonumber(attributes.proximityrange),
        attackRange = tonumber(attributes.attackrange),
        combatType = attributes.combattype,
        abilityNames = CollectAbilities(attributes),
        lowestGold = ReadLevels(attributes.goldbountymin, tonumber),
        highestGold = ReadLevels(attributes.goldbountymax, tonumber),
        experience = ReadLevels(attributes.experiencebounty, tonumber),
        piercing = piercing ~= nil and ReadAction(piercing) or nil,
        actionsAgainstHeroes = actionsAgainstHeroes
    }
end

-- Returns What The Definition Of A Kind Of Unit Says About Its Attacks, Or Nothing If It Cannot Be Read
local function GetKindAttack(typeName)
    local readings = GetReadings()

    if readings[typeName] == nil then
        local definition = HoN.GetDefinition(typeName)

        readings[typeName] = definition ~= nil and ReadUnitAttack(definition)
    end

    return readings[typeName] or nil
end

local function GetUnitAttack(unit)
    return GetKindAttack(unit:GetTypeName())
end

-- Works Out An Action Of A Unit's Script, Or Returns Nothing If It Has An Operation Or A Variable That Is Not Known Here
local function WorkOut(action, unit, variables)
    local first, second = GetForLevel(action.first, unit), GetForLevel(action.second, unit)

    first, second = variables[first] or tonumber(first), variables[second] or tonumber(second)

    if action.operation == nil then
        return first
    elseif first == nil or second == nil then
        return nil
    elseif action.operation == 'add' then
        return first + second
    elseif action.operation == 'mult' then
        return first * second
    end
end

-- Returns The Share Of The Target's Armour That A Unit, Such As A Tower, Ignores, Or Nothing If It Cannot Be Worked Out
local function GetIgnoredArmour(unit, unitAttack)
    if unitAttack.piercing == nil then
        return 0
    end

    return WorkOut(unitAttack.piercing, unit, { damage_armorpiercepercent = 0 })
end

-- Returns What The Script Of A Unit, Such As A Tower, Adds To Its Hits On Enemy Heroes, Or Nothing If It Cannot Be Worked Out
local function GetDamageAgainstHeroes(unit, unitAttack)
    local variables = { time = HoN.GetMatchTime(), result = 0 }
    local damage = 0

    for _, action in ipairs(unitAttack.actionsAgainstHeroes) do
        if action.name == 'evaluate' or action.name == 'bonusdamageadd' then
            variables.result = WorkOut(action, unit, variables)
        else
            -- Every Action Leaves A Result, But That Of Any Other One Is Not Known Here
            variables.result = nil
        end

        if action.name == 'bonusdamageadd' then
            if variables.result == nil then
                return nil
            end

            damage = damage + variables.result
        end
    end

    return damage
end

-- Returns In How Many Steps Something Happens That Is Due After This Time, In Milliseconds
local function CountSteps(duration)
    return math.max(0, math.ceil(duration / stepLength))
end

attack.CountSteps = CountSteps

-- Returns In How Many Steps A Unit Turns Until It Looks No Farther Away From The Target Than It May
local function CountTurningSteps(angle, allowedAngle, turningPerStep)
    -- Where A Unit Looks Is Not Exact To The Last Digit, So A Tiny Part Of A Step Is None
    return math.max(0, math.ceil((angle - allowedAngle) / turningPerStep - 0.001))
end

-- Returns How Many Degrees Lie Between Two Directions
local function GetAngleBetween(headingX, headingY, directionX, directionY)
    return math.deg(math.abs(math.atan2(headingX * directionY - headingY * directionX, headingX * directionX + headingY * directionY)))
end

-- Returns How Many Degrees Lie Between Where A Unit Looks And Where The Target Is
local function GetAngle(unit, position, targetPosition)
    local heading = unit:GetHeading()
    local direction = targetPosition - position

    return GetAngleBetween(heading.x, heading.y, direction.x, direction.y)
end

-- Returns The Speed Of The Projectile That Units Of A Kind Have At A Level, In Game Units Per Second, Or Nothing For Those Without One And If The Bot Cannot Know It
function attack.GetKindProjectileSpeed(typeName, level)
    local readings, unitAttack = GetReadings(), GetKindAttack(typeName)
    local projectile = unitAttack ~= nil and GetAtLevel(unitAttack.projectiles, level) or nil

    if projectile == nil then
        return nil
    end

    if readings[projectile] == nil then
        local definition = HoN.GetDefinition(projectile)

        readings[projectile] = definition ~= nil and tonumber(definition.attributes.speed) or false
    end

    return readings[projectile] or nil
end

function attack.GetProjectileSpeed(unit)
    return attack.GetKindProjectileSpeed(unit:GetTypeName(), unit:GetLevel())
end

-- Returns The Lowest And The Highest Damage Of A Hit After The Multiplier And The Armour, Or Nothing If The Bot Cannot Know It
function attack.GetDamage(attacker, target)
    local lowest, highest = attacker:GetFinalAttackDamageMin(), attacker:GetFinalAttackDamageMax()
    local multiplier, resistance = attacker:GetAttackMultiplier(target), target:GetPhysicalResistance()

    if lowest == nil or multiplier == nil or resistance == nil or not attacker:GetCanAttack() then
        return nil
    end

    local unitAttack = GetUnitAttack(attacker)

    if unitAttack == nil then
        return nil
    end

    local ignoredArmour = GetIgnoredArmour(attacker, unitAttack)
    local bonus = 0

    if target:IsHero() and target:GetTeam() ~= attacker:GetTeam() then
        bonus = GetDamageAgainstHeroes(attacker, unitAttack)
    end

    if ignoredArmour == nil or bonus == nil then
        return nil
    end

    -- Armour Below Zero Helps The Attacker, So It Is Never Ignored
    if resistance > 0 then
        resistance = resistance * (1 - ignoredArmour) / (1 - resistance * ignoredArmour)
    end

    local share = multiplier * (1 - resistance)

    return (lowest + bonus) * share, (highest + bonus) * share
end

-- Returns How Far A Unit Has To Walk Until A Target Is In Its Reach, Which Is Not Above Zero If It Is There Already
local function GetMissingDistance(attacker, target, distance)
    return distance - attacker:GetAttackRange() - (attacker:GetBoundsRadius() + target:GetBoundsRadius()) * cornerDistance
end

-- Returns In How Many Steps A Unit Has Turned Far Enough To Swing At A Target In Its Reach, Or Nothing If The Target Is Not In Its Reach, Or If The Bot Cannot Know It
function attack.CountStepsOfTurning(attacker, target)
    local unitAttack, position, targetPosition = GetUnitAttack(attacker), attacker:GetPosition(), target:GetPosition()

    if unitAttack == nil or position == nil or targetPosition == nil or GetMissingDistance(attacker, target, Vector3.Distance2D(position, targetPosition)) > 0 then
        return nil
    end

    return CountTurningSteps(GetAngle(attacker, position, targetPosition), attacker:GetActionAngle(), unitAttack.turningPerStep)
end

-- Returns How Long A Unit That Looks At Its Target Turns Until It Can Walk Away From It, And How Long It Then Turns Back Until It Can Swing Again, In Milliseconds, Or Nothing If The Bot Cannot Know It
function attack.GetTurningTimes(unit)
    local unitAttack = GetUnitAttack(unit)

    if unitAttack == nil or unitAttack.turningPerStep <= 0 then
        return nil
    end

    return CountTurningSteps(180, unit:GetMoveAngle(), unitAttack.turningPerStep) * stepLength, CountTurningSteps(180, unit:GetActionAngle(), unitAttack.turningPerStep) * stepLength
end

-- Returns A Function That Tells In How Many Steps A Unit, From How It Stands Now, Has Turned Far Enough To Do Something At A Place, Which Is None If The Bot Cannot Know It
function attack.GetTurningCounter(unit)
    local unitAttack, position, heading = GetUnitAttack(unit), unit:GetPosition(), unit:GetHeading()

    if unitAttack == nil or position == nil or unitAttack.turningPerStep <= 0 then
        return function() return 0 end
    end

    local x, y, headingX, headingY, allowedAngle = position.x, position.y, heading.x, heading.y, unit:GetActionAngle()

    return function(targetX, targetY)
        return CountTurningSteps(GetAngleBetween(headingX, headingY, targetX - x, targetY - y), allowedAngle, unitAttack.turningPerStep)
    end
end

-- Returns When A Hit Would Do Its Damage If The Attack Were Ordered Now And The Target Stayed Where It Is, Or Nothing If The Bot Cannot Know It
function attack.GetLandingTime(attacker, target)
    local timing, targetPosition = attacker:GetAttackTiming(), target:GetPosition()

    if timing == nil or targetPosition == nil or not attacker:GetCanAttack() or attacker:IsStunned() or attacker:IsDisarmed() then
        return nil
    end

    local unitAttack, projectileSpeed = GetUnitAttack(attacker), attack.GetProjectileSpeed(attacker)

    -- Without The Speed Of Its Projectile, A Unit Would Seem To Strike From Nearby
    if unitAttack == nil or #unitAttack.projectiles > 0 and projectileSpeed == nil then
        return nil
    end

    local now = HoN.GetGameTime()
    local position = attacker:GetPosition()
    local angle = GetAngle(attacker, position, targetPosition)
    local distance = Vector3.Distance2D(position, targetPosition)
    local turningPerStep = unitAttack.turningPerStep
    local steps

    if timing.impactTime ~= nil and attacker:GetAttackTarget() == target then
        -- The Order Would Not Interrupt This Swing
        steps = CountSteps(timing.impactTime - now)
    else
        -- A Swing At Another Target Would Be Broken Off, After Which The Unit Is Ready
        local waitingSteps = timing.impactTime == nil and timing.readyTime ~= nil and CountSteps(timing.readyTime - now) or 0
        local missingDistance = GetMissingDistance(attacker, target, distance)

        if missingDistance > 0 then
            if not unitAttack.canWalk or attacker:IsImmobilized() then
                return nil
            end

            -- The Unit Turns While It Walks, Starts In The Present Step, And Begins To Swing In The One In Which It Arrives
            local distancePerStep = attacker:GetMoveSpeed() * stepLength / 1000
            local walkingSteps = math.ceil(missingDistance / distancePerStep)
            local approachSteps = math.max(0, CountTurningSteps(angle, attacker:GetMoveAngle(), turningPerStep) - 1) + walkingSteps

            waitingSteps = math.max(waitingSteps, approachSteps - 1)
            distance = distance - walkingSteps * distancePerStep
            angle = math.max(0, angle - approachSteps * turningPerStep)
        end

        -- A Unit That Stands In Range Only Turns Once It Is Ready
        waitingSteps = waitingSteps + CountTurningSteps(angle, attacker:GetActionAngle(), turningPerStep)
        steps = CountSteps(waitingSteps * stepLength + attacker:GetAdjustedAttackActionTime())
    end

    if projectileSpeed ~= nil then
        -- Nearly Every Unit Has Turned To The Target By The Time Its Projectile Starts In Front Of It, From Where It Flies Back To A Closer Target
        local forwardOffset = GetForLevel(unitAttack.forwardOffsets, attacker) or 0

        steps = steps + math.max(1, CountSteps(math.abs(distance - forwardOffset) / projectileSpeed * 1000))
    end

    return now + steps * stepLength
end

-- Returns The Type Names Of All Projectiles That The Definition Of A Unit Gives To Its Attacks As Keys Of A Table, Since A Bot Does Not Know Which Of Its Looks A Unit Has
function attack.GetProjectileNames(unit)
    local unitAttack = GetUnitAttack(unit)

    return unitAttack ~= nil and unitAttack.projectileNames or {}
end

-- Returns How Far Away A Unit Notices An Enemy By Itself, And How Far Away One Counts As Near, In Game Units, Measured Between The Corners Of The Two, Or Nothing If The Unit Has No Such Range, Or The Bot Cannot Know It
function attack.GetNoticingRanges(unit)
    local unitAttack = GetUnitAttack(unit)

    if unitAttack == nil then
        return nil
    end

    return unitAttack.aggroRange, unitAttack.proximityRange
end

-- Returns Whether A Unit In Sight Can Attack Anybody At This Moment; One That Sleeps, Like The Creeps Of The Jungle At Night, Neither Reaches Nor Notices Anybody, Whatever Its Definition Says
function attack.CanStrike(unit)
    return not unit:IsStunned() and not unit:IsDisarmed() and unit:GetAttackRange() > 0
end

-- Returns The Range Of A Unit's Attack, And For One That Sleeps The Range That It Has When It Wakes Up
function attack.GetWakingRange(unit)
    local range, unitAttack = unit:GetAttackRange(), GetUnitAttack(unit)

    return range == 0 and unitAttack ~= nil and unitAttack.attackRange or range
end

-- Returns Whether A Unit Is One Of The Creeps Of A Lane That Shoot, Of Which Siege Creeps Are None
function attack.IsRangedLaneCreep(unit)
    local unitAttack = GetUnitAttack(unit)

    return unitAttack ~= nil and unitAttack.combatType == 'LaneCreepRanged'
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

-- Returns The Names Of The Abilities That Units Of A Kind Have From The Beginning, Which Are None If The Bot Cannot Know Them
function attack.GetAbilityNames(typeName)
    local unitAttack = GetKindAttack(typeName)

    return unitAttack ~= nil and unitAttack.abilityNames or {}
end

-- Returns A Number That The Definition Of A Kind Of Unit Has For The First Level, Or Nothing If There Is None
function attack.GetKindNumber(typeName, name)
    local unitAttack = GetKindAttack(typeName)

    return unitAttack ~= nil and ReadLevels(unitAttack.attributes[name], tonumber)[1] or nil
end

-- Returns The Gold That Whoever Kills A Unit Of A Kind At A Level Gets On Average, And The Experience That The Heroes Nearby Get, Which Are Nothing If The Bot Cannot Know Them
function attack.GetKindBounty(typeName, level)
    local unitAttack = GetKindAttack(typeName)

    if unitAttack == nil then
        return 0, 0
    end

    local lowest, highest = GetAtLevel(unitAttack.lowestGold, level) or 0, GetAtLevel(unitAttack.highestGold, level) or 0

    return (lowest + highest) / 2, GetAtLevel(unitAttack.experience, level) or 0
end

function attack.GetBounty(unit)
    return attack.GetKindBounty(unit:GetTypeName(), unit:GetLevel())
end
