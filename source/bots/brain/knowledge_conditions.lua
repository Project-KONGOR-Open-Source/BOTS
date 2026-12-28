-- What "knowledge.lua" Can Say Without A Match About The Conditions In A Script, And How It Runs A Script With Them

local object = getfenv(0).object
local shared = object.knowledge.shared
local tests, actions = shared.tests, shared.actions

local CalculateLists, Copy, IsAlike, IsSame, IsZero, MakeList, MakeSet = shared.CalculateLists, shared.Copy, shared.IsAlike, shared.IsSame, shared.IsZero, shared.MakeList, shared.MakeSet
local MakeValue = shared.MakeValue
local GetDefinition, Work = shared.GetDefinition, shared.Work
local AddUnread, CanBeSame, GetRelation, GetScheme, IsInScheme, user = shared.AddUnread, shared.CanBeSame, shared.GetRelation, shared.GetScheme, shared.IsInScheme, shared.user
local AddCondition, Change, GetTarget, GetValueName, GetViewer, harmless, HasAction = shared.AddCondition, shared.Change, shared.GetTarget, shared.GetValueName, shared.GetViewer, shared.harmless, shared.HasAction
local NoteModifiers = shared.NoteModifiers
local HasDeeds, parameterActions, ReadValue, Resolve = shared.HasDeeds, shared.parameterActions, shared.ReadValue, shared.Resolve

-- What Holds For The Units Of A Fight As Long As Nothing Else Is Known: The Hero Is Alive, Is No Copy, And Is In No State Yet
local certainTypes = MakeSet('alive all hero organic persistent player_controlled unit visible')
local uncertainTypes = MakeSet('agility full intelligence melee moving ranged strength owned')

local shorteningActions = MakeSet('reducecooldown resetcooldown refreshabilities refreshinventoryitems')

local Execute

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
    return value.unknown == nil and value.known[1] >= 0 and value.known[1] <= 1 and value.known[shared.walk.levels] <= 1
end

-- Returns What A Test Says About The Enemies And About The Allies Among Those Who Are Met, If It Lets Only One Side Pass
local function SplitSides(target, environment, Test)
    if target ~= environment.target or target.side ~= 'any' or target.role == 'allies' then
        return nil
    end

    -- Whoever Sets Off An Event Is Not The One That The Ability Is Used On
    if target.role == 'target' and environment.context.event ~= nil then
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

-- Each Returns TRUE Or FALSE, Or Nothing With A Text About What A Match Decides, And With The Chance If There Is One; FALSE With A Text Means That It Seldom Holds
-- One That Only Tells Those Apart Who Are Met Returns Both Parts Of Them As Well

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

        for level = 1, shared.walk.levels do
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

    if relation == nil or CanBeSame(source, target) and name ~= 'ally' and name ~= 'enemy' then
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
        shared.walk.modifiers['condition melee'], shared.walk.modifiers['condition ranged'] = true, true

        if shared.walk.keys['condition melee'] or shared.walk.keys['condition ranged'] then
            return shared.walk.keys['condition ' .. name] == true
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

    shared.walk.modifiers[key] = true

    if environment.this.keys[key] == true or shared.walk.keys[key] == true and (holder == nil or holder.side ~= 'enemy') then
        return true
    elseif shared.walk.given[key] and environment.context.depth > 0 then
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
    return target.typeName == name or target.role == 'self' and name:sub(1, 5) == 'Hero_' and shared.walk.typeName:find(name:sub(6), 1, true) ~= nil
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

    local isOnlyOne = target ~= nil and (target.role == 'target' or target.targetCount ~= nil and IsSame(target.targetCount, MakeValue(1)))

    -- What Follows From The Side Of The Ability's Target, Or Of The Only One Who Is Met, Comes With It, Whoever It Is Done To
    if isOnlyOne and formerTarget.side == 'any' and target.side ~= 'any' then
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

-- Notes Whose Cooldowns A Script Shortens, And Which Modifiers It Brings, Where It Does Nothing That Counts For Anybody Else, Because It Meets The Hero Itself Or A Building, Or Because Something Unusual Has To Hold
local function NoteAside(children, environment)
    for _, node in ipairs(children) do
        Work(1)

        local name = node.name:lower()
        local definition = name == 'applystate' and GetDefinition(node.attributes.name or '')

        if name == 'pushability' or shorteningActions[name] then
            actions[name](node, environment)
        elseif name == 'activatemodifierkey' or name == 'setactivemodifierkey' then
            actions.activatemodifierkey(node, environment)
        elseif definition then
            NoteModifiers(definition, ReadValue(node.attributes.duration, node, environment), environment.context)
        end

        NoteAside(node.children, environment)
    end
end

-- Notes The Same Of A Part Of A Script That Is Left Out, After Which The Rest Goes On As Before
local function NoteLeftOut(children, environment)
    local stack = environment.stack

    environment.stack = Copy(stack, {})
    NoteAside(children, environment)
    environment.stack = stack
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
            NoteLeftOut(node.children, environment)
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
            elseif verdict == false and name ~= 'hasmodifier' then
                NoteLeftOut(node.children, environment)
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

shared.Execute = Execute
shared.NoteAside = NoteAside
