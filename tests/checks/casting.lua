-- Checks Of How The Brain Uses Abilities: Where It Aims, Whom It Meets, How It Gives The Order, And How A Use Ends

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, ReplaceHero, ClearMap, ResetHeroes = checking.Expect, checking.WaitFor, checking.Replace, checking.ReplaceHero, checking.ClearMap, checking.ResetHeroes
local GetBots, GetEnemyTeam, GetHeroID = checking.GetBots, checking.GetEnemyTeam, checking.GetHeroID

-- What "HoN.GetUnitsInRadius" Is Asked For
local creeps, buildings, heroes, alive = 0x01, 0x02, 0x04, 0x20

local stepLength = object.attack.stepLength

-- Even Ground Without Trees, Away From The Lanes And From The Camps Of The Jungle, With Room To The East
local arena = Vector3.Create(11100, 6200)

-- The Highest Level At Which Every Ability Can Be Learned To The End
local heroLevel = 25

-- For How Long A Use Is Watched At Most, In Seconds
local longestUse = 20

-- A Turn By This Angle, Again And Again, Spreads Directions Evenly Over A Circle, In Degrees
local evenTurn = 137.5

-- Returns A Place So Far East And North Of The Arena
local function At(east, north)
    return Vector3.Create(arena.x + east, arena.y + north)
end

local function GetDirection(angle)
    return Vector3.Create(math.cos(math.rad(angle)), math.sin(math.rad(angle)))
end

local function ExpectWithin(what, actual, lowest, highest)
    if type(actual) ~= 'number' or actual < lowest or actual > highest then
        error(what .. ': expected ' .. lowest .. ' to ' .. highest .. ', got ' .. tostring(actual), 2)
    end
end

local function WaitSteps(count)
    for _ = 1, count do
        coroutine.yield()
    end
end

-- Returns The Bot Of A Team With Its Hero, Which Only Does What "Do" Says In Each Frame From Now On, And The Number By Which "Testing" Knows The Hero
local function TakeOver(team, index)
    local bot = GetBots(team)[index or 1]
    local side = { bot = bot, team = team }

    WaitFor('the hero of ' .. bot:GetName(), 30, function() return bot:GetHeroUnit() end)

    function side.Refresh()
        side.hero, side.entityID = bot:GetHeroUnit(), GetHeroID(bot)
    end

    -- Also While Nobody Of The Other Team Sees It
    function side.GetHealth()
        return Testing.GetEntityInfo(side.entityID).health.health
    end

    side.Refresh()
    Replace(bot.brain, 'Act', function()
        if side.Do ~= nil then
            side.Do()
        end
    end)

    -- Has The Bot Itself Do Something, And Returns What It Returned, Since Nobody Else May Look Into Its Abilities
    function side.Run(Do)
        local answer

        side.Do = function()
            answer = answer or { Do() }
        end
        WaitFor(bot:GetName() .. ' to act', 1, function() return answer end)
        side.Do = nil

        return unpack(answer)
    end

    return side
end

local function Put(side, position)
    if not side.hero:IsAlive() then
        Testing.RespawnHero(side.entityID)
        coroutine.yield()
    end

    Testing.SetPosition(side.entityID, position.x, position.y)
    Testing.OrderHold(side.entityID)
end

-- Gives A Bot This Hero Until The Check Is Over, With Everything Learned
local function GiveHero(side, heroName)
    if side.hero:GetTypeName() ~= heroName then
        ReplaceHero(side.bot, heroName)
        coroutine.yield()
        side.Refresh()
    end

    for _ = side.hero:GetLevel(), heroLevel - 1 do
        Testing.LevelUp(side.entityID)
    end

    coroutine.yield()
end

local function LearnAll(side)
    local function LearnOne()
        for slot = 0, 8 do
            local ability = side.hero:GetAbility(slot)

            if slot ~= 4 and ability ~= nil and ability:CanLevelUp() then
                ability:LevelUp()

                return true
            end
        end
    end

    while side.Run(LearnOne) do
        coroutine.yield()
    end
end

local function FindAbility(side, typeName)
    for slot = 0, 8 do
        local ability = side.hero:GetAbility(slot)

        if ability ~= nil and ability:GetTypeName() == typeName then
            return ability
        end
    end

    error('"' .. side.hero:GetTypeName() .. '" has no "' .. typeName .. '"', 2)
end

local function FindWell(team)
    for _, building in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, buildings + alive)) do
        if building:IsUnitType('Well') and building:GetTeam() == team then
            return building:GetPosition()
        end
    end
end

-- Leaves The Arena To The Bot's Hero, Which Is Given To It And Carries Nothing, While All Others Are At Home
local function Begin(heroName)
    ClearMap()
    ResetHeroes { items = {} }

    local own, enemies = TakeOver(object:GetTeam()), {}

    for index in ipairs(GetBots(GetEnemyTeam())) do
        enemies[index] = TakeOver(GetEnemyTeam(), index)

        for _ = enemies[index].hero:GetLevel(), heroLevel - 1 do
            Testing.LevelUp(enemies[index].entityID)
        end
    end

    GiveHero(own, heroName)
    LearnAll(own)
    Put(own, arena)
    Testing.ClearStates(own.entityID)
    Testing.Refresh(own.entityID)
    WaitSteps(5)

    return own, enemies
end

-- Puts Enemies Around The Hero, And Waits Until The Team Sees Them
local function Meet(sides, positions)
    for index, position in ipairs(positions) do
        Put(sides[index], position)
        Testing.Refresh(sides[index].entityID)
    end

    for index in ipairs(positions) do
        WaitFor('enemy ' .. index .. ' to come into sight', 5, function() return sides[index].hero:GetPosition() end)
    end

    WaitSteps(3)
end

-- Has The Bot Ask For The Uses Of An Ability, As It Would In A Match
local function Ask(own, ability)
    return own.Run(function() return object.casting.FindUses(ability) end)
end

-- Has The Bot Look For The Use Of An Ability On One Unit
local function FindUseOn(own, ability, unit)
    for _, use in ipairs(Ask(own, ability)) do
        if use.target == unit then
            return use
        end
    end
end

-- Has The Bot Carry Out A Use To Its End, And Returns How It Ended, Why, And How Many Steps The Hero Took; "EachStep" Gets The Number Of The Step, From The Order On, And What "Cast" Has Said In It
local function Follow(own, use, EachStep)
    local ending, reason, orderStep
    local step = 0

    own.Do = function()
        if ending == nil or ending == 'waiting' or ending == 'casting' then
            ending, reason = object.casting.Cast(use)
            orderStep = orderStep or ending ~= 'waiting' and step or nil
        end
    end

    WaitFor('the use to end', longestUse, function()
        if ending ~= nil and EachStep ~= nil and orderStep ~= nil then
            EachStep(step - orderStep, ending)
        end

        step = step + 1

        return ending == 'done' or ending == 'failed'
    end)
    own.Do = nil

    return ending, reason, step
end

-- Does The Same, And Has The Hero Stay Where It Is Afterwards, Since It Would Attack Whoever Is Near With No Order
local function Play(own, use, EachStep)
    local ending, reason, stepCount = Follow(own, use, EachStep)

    object:Order(own.hero, 'Hold')

    return ending, reason, stepCount
end

-- Has The Bot Find The Best Use Of An Ability And Begin With It In The Same Frame
local function StartUse(own, ability)
    return own.Run(function()
        local use = object.casting.FindUses(ability)[1]

        object.casting.Cast(use)

        return use
    end)
end

-- Returns Whether The Hero Winds Something Up, And Whether It Is Still Busy With It After The Moment Of The Effect
local function GetWindUp(own)
    local behaviour = own.hero:GetBehavior()
    local actionState = behaviour ~= nil and behaviour:IsValid() and behaviour:GetCastingActionState() or nil
    local isActive = actionState ~= nil and actionState:IsActive()

    return isActive and not actionState:IsCompleted(), isActive and actionState:IsCompleted()
end

-- Has The Hero Look To The East, As It Does Not After Its Last Use, Or To The West
local function LookEast(own, isWest)
    Testing.OrderMove(own.entityID, arena.x + (isWest and -5 or 5), arena.y)
    WaitSteps(20)
    Testing.SetPosition(own.entityID, arena.x, arena.y)
    Testing.OrderHold(own.entityID)
    WaitSteps(2)
end

-- Gives The Hero An Item, And Returns It Once It Can Be Used; Some Come With A Cooldown That They Share With Others, And Some Without The Charges That They Need
local function FindGivenItem(own, itemName, chargeCount)
    Testing.GiveItem(own.entityID, itemName)
    WaitSteps(1)

    if chargeCount ~= nil then
        Testing.SetToolCharges(own.entityID, chargeCount)
    end

    Testing.Refresh(own.entityID)

    return WaitFor(itemName .. ' to be ready', 60, function()
        return own.Run(function()
            for _, item in pairs(own.hero:GetInventory()) do
                if item:GetTypeName() == itemName then
                    return item:CanActivate() and item
                end
            end

            return false
        end)
    end)
end

-- Returns The Chance That The Use Meets This Unit, As The Brain Judges It, And What Else It Expects
local function FindHit(use, unit)
    for _, hit in ipairs(use.hits) do
        if hit.unit == unit then
            return hit.chance, hit
        end
    end

    return 0
end

-- Follows The Health Of Some Heroes, And Returns When One Of Them First Lost Any, How Much, Which It Can Have Got Back By Now, And How Much It Has Lost Altogether
local function WatchHealth(sides)
    local former, times, losses, sums = {}, {}, {}, {}

    for _, side in ipairs(sides) do
        former[side] = side.GetHealth()
        side.Do = function()
            local health = side.GetHealth()

            if times[side] == nil and health < former[side] then
                times[side], losses[side] = HoN.GetGameTime(), former[side] - health
            end

            sums[side] = (sums[side] or 0) + math.max(0, former[side] - health)
            former[side] = health
        end
    end

    return function(side)
        return times[side], losses[side], sums[side]
    end
end

-- Returns Where An Enemy Can Begin To Walk Straight On, And To Where, So That It Is So Far Away From The Hero After This Time, In Milliseconds, And In Sight All The While
local function FindWalk(own, number, distance, time)
    local position = own.hero:GetPosition()
    local speed = 300

    for try = 1, 200 do
        local middle = position + GetDirection((number * 200 + try) * evenTurn) * distance
        local direction = GetDirection((number * 200 + try) * evenTurn * 1.7)
        local isOpen = true
        local points = {}

        for way = -speed * time / 1000, speed * 3.5, 50 do
            table.insert(points, middle + direction * way)
            isOpen = isOpen and HoN.IsWalkable(points[#points])
        end

        for _, isSeen in ipairs(isOpen and HoN.WouldSee(position, 1700, points) or {}) do
            isOpen = isOpen and isSeen
        end

        if isOpen then
            return points[1], points[#points]
        end
    end

    error('found no open ground around the hero', 2)
end

-- Has The Bot Shoot Again And Again At An Enemy That Walks Straight On, And Returns How Many Of The Shots Met It
local function CountHits(own, enemy, ability, distance, count)
    local hitCount = 0

    for number = 1, count do
        local start, goal = FindWalk(own, number, distance, 500)

        Put(enemy, start)
        Testing.Refresh(enemy.entityID)
        Testing.Refresh(own.entityID)
        Testing.OrderMove(enemy.entityID, goal.x, goal.y)
        WaitSteps(10)

        local uses, why = Ask(own, ability)
        local use = uses[1]

        Expect('why there is no shot ' .. number, why, nil)

        local GetLoss = WatchHealth({ enemy })
        local ending, reason = Play(own, use)

        Expect('how shot ' .. number .. ' ended', ending .. ' ' .. tostring(reason), 'done nil')

        -- The Projectile Has To Arrive First
        WaitSteps(35)
        hitCount = hitCount + (GetLoss(enemy) ~= nil and 1 or 0)
    end

    return hitCount
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Aims_Where_The_Target_Will_Be()
    local own, enemies = Begin('Hero_Devourer')
    local ability = FindAbility(own, 'Ability_Devourer1')
    local hitCount = CountHits(own, enemies[1], ability, ability:GetRange() / 2, 100)

    Expect('whether a hero that walks straight on is hit ' .. hitCount .. ' times in 100', hitCount >= 95, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Area_Catches_The_Most_Units()
    local own, enemies = Begin('Hero_Frosty')
    local ability = FindAbility(own, 'Ability_Frosty1')

    -- The Best Place Between Two Is Halfway, And Between Three It Is Neither At One Of Them Nor Between Two
    for what, positions in pairs({ two = { At(300, 300), At(300, -300), At(1200, 0) }, three = { At(50, 330), At(50, -330), At(620, 0) } }) do
        Put(own, arena)
        Testing.Refresh(own.entityID)
        Meet(enemies, positions)

        local GetLoss = WatchHealth(enemies)
        local use = Ask(own, ability)[1]
        local wantedCount = what == 'two' and 2 or 3

        Expect('how many of ' .. what .. ' the best use is expected to meet', #use.hits, wantedCount)
        Expect('how the use for ' .. what .. ' ended', Play(own, use), 'done')
        WaitSteps(3)

        for index = 1, wantedCount do
            Expect('whether enemy ' .. index .. ' of ' .. what .. ' is hurt', GetLoss(enemies[index]) ~= nil, true)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.A_Late_Area_Goes_Between_Two_Enemies()
    -- Both Can Leave It, But It Covers Most Of Where They Can Be By Then, So Both Are Worth More Than One For Sure
    for _, names in ipairs({ { 'Hero_Engineer', 'Ability_Engineer1', 100 }, { 'Hero_Kraken', 'Ability_Kraken4', 150 } }) do
        local heroName, abilityName, side = unpack(names)
        local own, enemies = Begin(heroName)
        local ability = FindAbility(own, abilityName)

        Meet(enemies, { At(450, side), At(450, -side) })

        local GetLoss = WatchHealth({ enemies[1], enemies[2] })
        local use = Ask(own, ability)[1]

        ExpectWithin('how far from the middle of both the bot aims with ' .. abilityName, Vector3.Distance2D(use.position, At(450, 0)), 0, 20)

        for index = 1, 2 do
            ExpectWithin('how likely ' .. abilityName .. ' meets enemy ' .. index, FindHit(use, enemies[index].hero), 0.6, 0.9)
        end

        Expect('how ' .. abilityName .. ' ended', Play(own, use), 'done')
        WaitSteps(60)

        for index = 1, 2 do
            Expect('whether ' .. abilityName .. ' hurts enemy ' .. index, GetLoss(enemies[index]) ~= nil, true)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Line_Is_Laid_Through_Two_Enemies()
    -- A Line From The Hero, And One That Begins Where The Bot Wants It To
    for heroName, abilityName in pairs({ Hero_Ellonia = 'Ability_Ellonia1', Hero_Bombardier = 'Ability_Bombardier4' }) do
        local own, enemies = Begin(heroName)
        local ability = FindAbility(own, abilityName)

        -- A Line Straight At One Of The First Two Misses The Other, And The Third Stands Alone
        Meet(enemies, { At(450, 100), At(900, -140), At(100, -600) })

        -- Somebody Who Can Walk Away From The Edge Of A Line Is Not Met For Sure
        for index = 1, 3 do
            Testing.Stun(enemies[index].entityID, 10000)
        end

        WaitSteps(2)

        local GetLoss = WatchHealth(enemies)
        local use = Ask(own, ability)[1]

        Expect('how many a line of ' .. abilityName .. ' is expected to meet', #use.hits, 2)
        Expect('whether ' .. abilityName .. ' has a direction of its own', use.direction ~= nil, heroName == 'Hero_Bombardier')
        Expect('how the use of ' .. abilityName .. ' ended', Play(own, use), 'done')
        WaitSteps(80)

        for index = 1, 3 do
            Expect('whether ' .. abilityName .. ' hurts enemy ' .. index, GetLoss(enemies[index]) ~= nil, FindHit(use, enemies[index].hero) > 0)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.A_Push_Goes_Where_The_Others_Are_By_Then()
    local own, enemies = Begin('Hero_Grinex')

    Meet(enemies, { At(300, 0), At(300, 300) })
    Replace(object.levels, 'GetDelay', function() return 300 end)

    local use = Ask(own, FindAbility(own, 'Ability_Grinex1'))[1]
    local target = use.target == enemies[1].hero and enemies[1] or enemies[2]
    local other = target == enemies[1] and enemies[2] or enemies[1]

    ExpectWithin('how many the push is expected to meet', #use.hits, 2, 3)

    -- The Other One Goes To The Other Side Before The Order
    local place = target.hero:GetPosition() * 2 - other.hero:GetPosition()

    Testing.SetPosition(other.entityID, place.x, place.y)
    Testing.OrderHold(other.entityID)
    Expect('how a push ends', Play(own, use), 'done')

    local wanted = Vector3.Normalize(place - target.hero:GetPosition())

    ExpectWithin('how much the push points at where the other one is by then', use.direction.x * wanted.x + use.direction.y * wanted.y, 0.9, 1.001)
end

-- One Ability For Each Way In Which An Order Can Be Given, With Its Hero; An Attack Has No Cooldown, So Only An Event Tells Of Its Effect
local waysOfUse = {
    { 'attack', 'Hero_Arachna', 'Ability_Arachna1' },
    { 'no_target', 'Hero_WolfMan', 'Ability_WolfMan1' },
    { 'self_position', 'Hero_Apex', 'Ability_Apex4' },
    { 'target_self', 'Hero_Predator', 'Ability_Predator2' },
    { 'facing', 'Hero_Panda', 'Ability_Panda1' },
    { 'global', 'Hero_Kunas', 'Ability_Kunas4' },
    { 'toggle', 'Hero_Devourer', 'Ability_Devourer2' },
    { 'target_entity', 'Hero_Frosty', 'Ability_Frosty2' },
    { 'target_dual', 'Hero_SandWraith', 'Ability_SandWraith1' },
    { 'target_dual_position', 'Hero_WitchSlayer', 'Ability_WitchSlayer1' },
    { 'target_entity_vector', 'Hero_Grinex', 'Ability_Grinex1' },
    { 'target_position', 'Hero_FlintBeastwood', 'Ability_FlintBeastwood1' },
    { 'target_vector', 'Hero_Bombardier', 'Ability_Bombardier4' }
}

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Every_Use_Is_Ordered_In_Its_Own_Way()
    for _, names in ipairs(waysOfUse) do
        local way, heroName, abilityName = unpack(names)
        local own, enemies = Begin(heroName)
        local ability = FindAbility(own, abilityName)

        Expect('the way in which ' .. abilityName .. ' is used', HoN.GetDefinition(abilityName).attributes.actiontype, way)
        Meet(enemies, { At(150, 0) })

        local mana, charges = own.hero:GetMana(), ability:GetCharges()
        local uses, reason = Ask(own, ability)

        Expect('why there is no use of ' .. abilityName, reason, nil)

        local ending, why = Play(own, uses[1])

        Expect('how ' .. abilityName .. ' ended', ending .. ' ' .. tostring(why), 'done nil')

        if way == 'toggle' then
            Expect('whether ' .. abilityName .. ' is on', ability:IsAutoCasting(), true)

            -- Used Again, It Goes Off
            local use = Ask(own, ability)[1]

            Expect('whether the next use switches ' .. abilityName .. ' off', use.isOff, true)
            Expect('how switching ' .. abilityName .. ' off ended', Play(own, use), 'done')
            Expect('whether ' .. abilityName .. ' is still on', ability:IsAutoCasting(), false)
        else
            Expect('whether ' .. abilityName .. ' was used', ability:GetActualRemainingCooldownTime() > 0 or ability:GetCharges() < charges or own.hero:GetMana() < mana, true)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Uses_Are_Found_While_An_Enemy_Vanishes()
    local own, enemies = Begin('Hero_Frosty')
    local ability = FindAbility(own, 'Ability_Frosty1')

    -- What The Bot Remembers Of The Fight Is Not Renewed In Every Step, So Each Of Them Goes In Two Steps In A Row
    for index = 1, 2 do
        for delay = 0, 1 do
            local problem

            Put(own, arena)
            Testing.Refresh(own.entityID)
            Testing.ClearStates(enemies[1].entityID)
            Testing.ClearStates(enemies[2].entityID)
            Meet(enemies, { At(400, 0), At(400, 200) })
            WaitSteps(delay)

            own.Do = function()
                local isFine, message = pcall(object.casting.FindUses, ability)

                problem = problem or not isFine and message or nil
            end

            WaitSteps(4)
            Testing.ApplyState(enemies[index].entityID, 'State_Pet_Stealth', 1000)
            WaitSteps(6)
            own.Do = nil
            Expect('what goes wrong when enemy ' .. index .. ' vanishes, ' .. delay .. ' steps later', problem, nil)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Cast_Ends_When_The_Target_Vanishes()
    local own, enemies = Begin('Hero_Frosty')
    local enemy = enemies[1]
    local hidden = FindWell(GetEnemyTeam())

    local endings = {
        targetUnseen = function() Testing.ApplyState(enemy.entityID, 'State_Pet_Stealth', 5000) end,
        targetGone = function() Testing.SetPosition(enemy.entityID, hidden.x, hidden.y) end,
        targetDead = function() Testing.Kill(enemy.entityID) end
    }

    -- One Needs The Unit, And The Other Only A Place
    for _, abilityName in ipairs({ 'Ability_Frosty2', 'Ability_Frosty1' }) do
        local ability = FindAbility(own, abilityName)

        for what, Vanish in pairs(endings) do
            Put(own, arena)
            Testing.Refresh(own.entityID)
            Meet(enemies, { At(400, 0) })
            Testing.ClearStates(enemy.entityID)
            WaitSteps(2)

            local use = Ask(own, ability)[1]
            local vanishedStep, endStep

            local ending, reason = Play(own, use, function(step, state)
                -- In The Middle Of The Cast
                if step == 3 then
                    Expect('whether the hero casts ' .. abilityName, own.hero:GetActionState(), 'Casting')
                    Vanish()
                    vanishedStep = step
                elseif state == 'failed' then
                    endStep = endStep or step
                end
            end)

            Expect('how ' .. abilityName .. ' ended after ' .. what, ending, 'failed')
            Expect('why ' .. abilityName .. ' ended after ' .. what, reason, what == 'targetGone' and 'targetUnseen' or what)
            Expect('whether it ended in the step in which the bot could see it', endStep - vanishedStep <= 2, true)

            -- The Hero Can Do Something Else At Once, And Nothing Is Lost
            local place = own.hero:GetPosition()

            object:OrderPosition(own.hero, 'Move', At(200, 0))
            WaitSteps(3)
            Expect('whether the hero walks away at once', Vector3.Distance2D(own.hero:GetPosition(), place) > 0, true)
            WaitSteps(8)
            Expect('whether ' .. abilityName .. ' is still ready after ' .. what, ability:CanActivate(), true)
        end
    end
end

-- Returns The Units In Sight That Look Like The Hero Of An Enemy
local function FindLookalikes(enemy)
    local units = {}

    for _, unit in pairs(HoN.GetUnitsInRadius(arena, 2000, heroes + alive)) do
        if unit:GetTypeName() == enemy.hero:GetTypeName() and unit:GetTeam() == enemy.team then
            table.insert(units, unit)
        end
    end

    return units
end

-- Has An Enemy Make Copies Of Itself, And Returns All Units That Can Be The Hero
local function MakeCopies(enemy)
    Testing.GiveItem(enemy.entityID, 'Item_ManaBurn2')
    WaitSteps(3)

    enemy.Run(function()
        for _, item in pairs(enemy.hero:GetInventory()) do
            if item:GetTypeName() == 'Item_ManaBurn2' and item:CanActivate() then
                enemy.bot:OrderItem(item)
            end
        end
    end)

    return WaitFor('the copies', 5, function()
        local found = FindLookalikes(enemy)

        return #found == 3 and found
    end)
end

-- Returns Whether A Use Is On This Unit, Or Expected To Meet It
local function Concerns(use, unit)
    return use.target == unit or FindHit(use, unit) > 0
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Illusion_Is_Not_Taken_For_The_Hero_Once_It_Is_Known()
    local own, enemies = Begin('Hero_Frosty')
    local enemy = enemies[1]
    local single, area = FindAbility(own, 'Ability_Frosty2'), FindAbility(own, 'Ability_Frosty1')

    LearnAll(enemy)

    -- Only Then Can The Team Rule Out That Its Copies Can Act
    local abilityNames = enemy.Run(function()
        local names = {}

        for slot = 0, 3 do
            names[slot + 1] = enemy.hero:GetAbility(slot):GetTypeName()
        end

        return names
    end)

    for _, name in ipairs(abilityNames) do
        WaitFor(name .. ' to be read', 60, function() return HoN.GetTeamBotBrain().knowledge.IsRead(name) end)
    end

    for round = 1, 2 do
        -- The Copies Can Have Killed It
        Put(own, arena)
        Testing.Refresh(own.entityID)
        Meet(enemies, { At(400, 0) })

        local units = MakeCopies(enemy)

        WaitSteps(5)

        -- Nobody Knows The Hero Yet, So Each Of Them Is Offered, As No More Than A Guess
        local uses = Ask(own, single)

        for number, unit in ipairs(units) do
            local isOffered = false

            for _, use in ipairs(uses) do
                if use.target == unit then
                    isOffered = true
                    Expect('whether the use on unit ' .. number .. ' is a guess in round ' .. round, select(2, FindHit(use, unit)).isGuess, true)
                end
            end

            Expect('whether the use on unit ' .. number .. ' is offered in round ' .. round, isOffered, true)
        end

        -- The Hero Gives Itself Away While The Bot Already Casts On A Copy
        local onCopy

        for _, use in ipairs(uses) do
            onCopy = use.target ~= enemy.hero and use or onCopy
        end

        local ending, reason = Play(own, onCopy, function(step)
            if step == 1 then
                enemy.Do = function()
                    enemy.bot:OrderAbilityPosition(enemy.hero:GetAbility(0), arena)
                    enemy.Do = nil
                end
            end
        end)

        Expect('how the use on a copy ended in round ' .. round, ending .. ' ' .. tostring(reason), 'failed targetIsCopy')
        Expect('whether the hero is known in round ' .. round, HoN.GetTeamBotBrain().memory.GetEnemy(enemy.hero:GetTypeName()).isKnown, true)

        for _, ability in ipairs({ single, area }) do
            for _, use in ipairs(Ask(own, ability)) do
                for _, unit in ipairs(units) do
                    if unit ~= enemy.hero then
                        Expect('whether a copy is meant by a use of ' .. ability:GetTypeName() .. ' in round ' .. round, Concerns(use, unit), false)
                    end
                end

                Expect('whether the hero is meant by a use of ' .. ability:GetTypeName() .. ' in round ' .. round, Concerns(use, enemy.hero), true)
                Expect('whether the hero is still a guess in round ' .. round, select(2, FindHit(use, enemy.hero)).isGuess, false)
            end
        end

        for _, unit in ipairs(units) do
            if unit ~= enemy.hero and unit:IsValid() then
                WaitFor('the copies to be over', 60, function() return not unit:IsValid() or not unit:IsAlive() end)
            end
        end

        -- The Journal Can Still Tell Of A Use Whose Target Does Not Exist Any More
        WaitFor('the copy to be taken away', 60, function() return not onCopy.target:IsValid() end)
        Expect('whether a use can be written down whose target is gone', object.casting.Describe(onCopy):find('state:failed,targetIsCopy', 1, true) ~= nil, true)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.A_Use_Is_Written_Down_So_That_The_Tools_Can_Read_It()
    local function Hit(typeName, chance, movement, damage, healing, disables, isGuess, isHarmed)
        return { typeName = typeName, chance = chance, movement = movement, damage = damage, healing = healing, disables = disables, isGuess = isGuess, isHarmed = isHarmed }
    end

    local use = {
        way = 'unitAndLine', isOff = true, cost = 99.6, impactTime = 12345.4, position = Vector3.Create(100.4, -200.6), direction = Vector3.Create(0, 1), target = {}, making = { targetName = 'Hero_Frosty' }, isNoticed = true,
        hits = { Hit('Hero_Frosty', 0.874, 'walks', 120.2, 0, { stunned = 1500, silenced = 0 }, true, false), Hit('Hero_Magmar', 1, 'held', 0, 80, {}, false, true), Hit('Hero_Predator', 0.05, 'stands', 0, 0, { stunned = 900 }, false, false) },
        goal = Vector3.Create(1, 2), summons = true, later = { {}, {} }, unread = { 'second', 'the first' }, doubts = { 'damage,amount,charges', 'stun,condition,again' }, state = 'failed', reason = 'late'
    }

    Expect('what is written about a use of which there is everything to tell', object.casting.Describe(use), 'way:unitAndLine,off cost:100 impact:12345 at:100,-201 angle:90 target:Hero_Frosty '
        .. 'hits:Hero_Frosty,87,walks,120,,guess;Hero_Magmar,100,held,,80,harmed;Hero_Predator,5,stands disabled:Hero_Frosty,silenced,0;Hero_Frosty,stunned,1500;Hero_Predator,stunned,900 '
        .. 'noticed:yes goal:1,2 summons:yes later:2 unread:second;the_first doubts:damage,amount,charges;stun,condition,again state:failed,late')
    Expect('what is written about a use of which there is little to tell', object.casting.Describe({ way = 'self', cost = 0, impactTime = 1, hits = {}, isNoticed = false, later = {}, unread = {}, doubts = {} }), 'way:self cost:0 impact:1 noticed:no')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.A_Guess_Ends_With_The_Last_Copy()
    local own, enemies = Begin('Hero_Frosty')
    local enemy, ability = enemies[1], FindAbility(own, 'Ability_Frosty2')
    local memory = HoN.GetTeamBotBrain().memory.GetEnemy(enemy.hero:GetTypeName())

    local function IsGuess()
        Put(own, arena)
        Testing.Refresh(own.entityID)
        Testing.Refresh(enemy.entityID)
        WaitSteps(3)

        return select(2, FindHit(Ask(own, ability)[1], enemy.hero)).isGuess
    end

    -- Lets So Much Time Go By Since The Team Has Guessed, With Both Heroes Alive
    local function OutliveGuess()
        WaitFor('the longest life of a copy to be over', 100, function()
            Testing.Refresh(own.entityID)
            Testing.Refresh(enemy.entityID)

            return memory.guessTime == 0 or HoN.GetGameTime() - memory.guessTime > 76000
        end)
    end

    -- Another Check Can Have Made Copies Of It Shortly Before
    OutliveGuess()
    Meet(enemies, { At(400, 0) })
    Expect('whether a hero without copies is a guess', IsGuess(), false)
    MakeCopies(enemy)
    WaitFor('the team to guess', 5, function() return HoN.GetGameTime() - memory.guessTime < 1000 end)

    -- They Do Not All Come At Once, And The Team Guesses Again For Each
    WaitSteps(20)

    local guessTime = memory.guessTime

    -- Whoever Is Left Can Still Be A Copy, Since Nobody Saw How They Were Made
    WaitFor('the copies to be over', 60, function()
        Testing.Refresh(own.entityID)
        Testing.Refresh(enemy.entityID)

        return #FindLookalikes(enemy) == 1
    end)
    Expect('whether the last one is still a guess', IsGuess(), true)
    OutliveGuess()
    Expect('whether the team has guessed again', memory.guessTime - guessTime, 0)
    Expect('whether the team has seen the hero cast', memory.isKnown, false)
    Expect('whether the last one is a guess after that', IsGuess(), false)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Weaker_Levels_Miss_More()
    local own, enemies = Begin('Hero_Frosty')
    local ability, castCount = FindAbility(own, 'Ability_Frosty1'), 60
    local best

    -- Both Stand So Close To The Edge Of The Area That Even A Small Error Loses One Of Them
    local side = ability:GetTargetRadius() + enemies[1].hero:GetBoundsRadius() - 35

    Meet(enemies, { At(300, side), At(300, -side) })

    for _, level in ipairs({ 5, 3, 1 }) do
        local hitCount = 0

        -- The Game Would Give The Bot Its Own Level Again In Each Frame
        Replace(own.bot.brain, 'TakeLevel', function() object.levels.Set(level) end)

        for number = 1, castCount do
            for index = 1, 2 do
                Testing.Refresh(enemies[index].entityID)
            end

            Testing.Refresh(own.entityID)
            WaitSteps(1)

            local GetLoss = WatchHealth(enemies)
            local ending, reason = Play(own, Ask(own, ability)[1])

            Expect('how cast ' .. number .. ' of level ' .. level .. ' ended', ending .. ' ' .. tostring(reason), 'done nil')
            WaitSteps(2)
            hitCount = hitCount + (GetLoss(enemies[1]) ~= nil and GetLoss(enemies[2]) ~= nil and 1 or 0)
        end

        Expect('whether level ' .. level .. ' meets both less often, with ' .. hitCount .. ' times in ' .. castCount .. ' after ' .. tostring(best), hitCount < (best or castCount + 1), true)
        best = hitCount
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Use_Meets_When_And_As_Hard_As_Foretold()
    -- On A Unit, At A Place, And With A Projectile, Of Which The Damage Of The First Comes Bit By Bit
    for _, names in ipairs({ { 'Hero_Frosty', 'Ability_Frosty2', false }, { 'Hero_Frosty', 'Ability_Frosty1', true }, { 'Hero_Ellonia', 'Ability_Ellonia1', true } }) do
        local own, enemies = Begin(names[1])
        local ability = FindAbility(own, names[2])

        -- The Hero Has To Turn By So Much First
        for _, angle in ipairs({ 0, 60, 180 }) do
            local what = names[2] .. ' after a turn by ' .. angle .. ' degrees '

            Put(own, arena)
            LookEast(own)
            Testing.Refresh(own.entityID)
            Meet(enemies, { arena + GetDirection(angle) * 500 })

            local GetLoss = WatchHealth({ enemies[1] })
            local use = StartUse(own, ability)

            Expect('how ' .. what .. 'ends', Play(own, use), 'done')
            WaitSteps(40)

            local time, loss = GetLoss(enemies[1])

            -- A Shot Can Need One Step More Or Less, Since It Begins In Front Of The Hero
            ExpectWithin('how much later than foretold ' .. what .. 'meets the enemy', time and time - use.impactTime, names[2] == 'Ability_Ellonia1' and -100 or 0, 50)

            if names[3] then
                ExpectWithin('how much more than foretold ' .. what .. 'takes', loss - use.hits[1].damage, -3, 3)
            end
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.An_Area_Hurts_As_Long_As_Somebody_Stays()
    -- One That Anybody Can Leave, One That Slows Down With A State Which Begins Anew, And One That Holds Whoever Is In It Until It Is Over
    for _, names in ipairs({ { 'Hero_Ellonia', 'Ability_Ellonia2', { false, true } }, { 'Hero_Bephelgor', 'Ability_Bephelgor1', { true } }, { 'Hero_Tempest', 'Ability_Tempest4', { false } } }) do
        local own, enemies = Begin(names[1])
        local enemy, ability = enemies[1], FindAbility(own, names[2])

        for _, isStunned in ipairs(names[3]) do
            local what = names[2] .. ' on an enemy that is stunned before ' .. tostring(isStunned)

            Put(own, arena)
            LookEast(own)
            Testing.Refresh(own.entityID)
            Meet(enemies, { At(250, 0) })
            Testing.ClearStates(enemy.entityID)

            -- At Its Own Speed, It Would Leave At About The Same Time At Which The Next Part Of The Damage Comes
            if isStunned then
                Testing.Stun(enemy.entityID, 10000)
            else
                Testing.ApplyState(enemy.entityID, 'State_Chronos_Ability1_Enemy', 10000)
            end

            WaitSteps(2)

            local GetLoss = WatchHealth({ enemy })
            local use = StartUse(own, ability)
            local _, hit = FindHit(use, enemy.hero)
            local isLeaving = false

            Expect('how ' .. what .. ' ends', Play(own, use, function()
                -- By The Shortest Way As Soon As It Is Hurt, As Often As Its State Allows
                if not isStunned and GetLoss(enemy) ~= nil and not isLeaving then
                    isLeaving = true
                    Testing.OrderMove(enemy.entityID, arena.x + 1000, arena.y)
                end
            end), 'done')

            if not isStunned then
                WaitFor(what .. ' to hurt', 5, function() return GetLoss(enemy) end)
                Testing.OrderMove(enemy.entityID, arena.x + 1000, arena.y)
            end

            WaitSteps(100)

            local _, _, sum = GetLoss(enemy)

            ExpectWithin('which part of the damage foretold ' .. what .. ' takes', sum / hit.damage, 0.8, 1.25)

            if names[1] == 'Hero_Tempest' then
                Expect('for how long ' .. names[2] .. ' is said to stun', hit.disables.stunned, ability:GetChannelTime())
            end
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Only_A_Walking_Enemy_Is_Led()
    local own, enemies = Begin('Hero_Frosty')
    local enemy, ability = enemies[1], FindAbility(own, 'Ability_Frosty1')

    -- Whoever Walks Is Met Where It Will Be, Also If The Order Comes Long After The Use Was Found
    for _, delay in ipairs({ 0, 600 }) do
        local what = ' with an order that is ' .. delay .. ' ms late'

        Replace(object.levels, 'GetDelay', function() return delay end)
        Put(own, arena)
        Testing.Refresh(own.entityID)
        Meet(enemies, { At(400, -300) })
        Testing.OrderMove(enemy.entityID, arena.x + 400, arena.y + 600)
        WaitSteps(15)

        local use = Ask(own, ability)[1]
        local place, metPlace

        Expect('how a walking enemy goes on' .. what, use.hits[1].movement, 'walks')
        Expect('how the use ends' .. what, Play(own, use, function(step, state)
            place = place or step == 0 and enemy.hero:GetPosition()
            metPlace = metPlace or state == 'done' and enemy.hero:GetPosition()
        end), 'done')
        ExpectWithin('how far ahead of a walking enemy the bot aims' .. what, use.position.y - place.y, 60, 200)
        ExpectWithin('how far from the enemy the bot has aimed' .. what, Vector3.Distance2D(metPlace, use.position), 0, 40)
        WaitSteps(20)
    end

    -- A Jump Says Nothing About Where Somebody Goes Next
    Put(own, arena)
    Testing.Refresh(own.entityID)
    Meet(enemies, { At(400, -300) })
    Testing.OrderMove(enemy.entityID, arena.x + 400, arena.y + 600)
    WaitSteps(15)
    Testing.SetPosition(enemy.entityID, arena.x + 100, arena.y - 300)
    Testing.OrderMove(enemy.entityID, arena.x + 100, arena.y + 600)
    WaitSteps(1)

    local afterJump = Ask(own, ability)[1]

    ExpectWithin('how far from an enemy that has just jumped the bot aims', Vector3.Distance2D(enemy.hero:GetPosition(), afterJump.position), 0, 200)

    -- Whoever Swings Or Casts Stays Where It Is, Although It Looks Somewhere
    for movement, Act in pairs({
        swings = function() Testing.OrderAttack(enemy.entityID, own.entityID) end,
        casts = function() Testing.OrderTool(enemy.entityID, 0, enemy.entityID, arena.x, arena.y) end
    }) do
        LearnAll(enemy)
        Put(own, arena)
        Meet(enemies, { At(110, 0) })
        Testing.Refresh(own.entityID)
        Act()
        WaitFor('the enemy to act', 5, function() return enemy.hero:GetActionState() == (movement == 'swings' and 'Attacking' or 'Casting') end)

        local use = Ask(own, ability)[1]

        Expect('how an enemy goes on that ' .. movement, use.hits[1].movement, movement)
        ExpectWithin('how far from an enemy that ' .. movement .. ' the bot aims', Vector3.Distance2D(enemy.hero:GetPosition(), use.position), 0, 1)
        Put(enemy, At(400, 0))
        WaitSteps(10)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Nobody_Turns_Away_From_What_It_Does_Not_See()
    local own, enemies = Begin('Hero_Defiler')
    local ability = FindAbility(own, 'Ability_Defiler2')

    -- So Far Out Of Reach That Only The Edge Of The Area Covers It
    local distance = ability:GetRange() + ability:GetTargetRadius() - 20

    LookEast(own)
    Meet(enemies, { At(distance, 0) })

    local seen = Ask(own, ability)[1]

    -- A Turn Tells Nobody What Comes After It
    LookEast(own, true)

    local behind = Ask(own, ability)[1]

    LookEast(own)
    Testing.ApplyState(own.entityID, 'State_Pet_Stealth', 5000)
    WaitSteps(3)

    local hidden = Ask(own, ability)[1]

    Expect('whether the enemy notices a hero that it sees', seen.isNoticed, true)
    Expect('whether the enemy notices a hero that it does not see', hidden.isNoticed, false)
    ExpectWithin('how likely an enemy at the edge is met that sees the cast', seen.hits[1].chance, 0.75, 0.93)
    ExpectWithin('how much likelier it is met if the hero has to turn first', behind.hits[1].chance - seen.hits[1].chance, -0.03, 0.03)

    -- It Can Still Leave For A Reason Of Its Own
    ExpectWithin('how likely an enemy at the edge is met that does not see it', hidden.hits[1].chance, 0.94, 0.995)

    -- Nor Does Whoever Cannot Walk Until It Is Too Late
    Testing.ClearStates(own.entityID)

    for _, duration in ipairs({ 100, 3000 }) do
        WaitSteps(3)
        Testing.Stun(enemies[1].entityID, duration)
        WaitSteps(1)

        local use = Ask(own, ability)[1]

        Expect('whether the enemy notices the hero although it is stunned for ' .. duration .. ' ms', use.isNoticed, true)
        Expect('how an enemy goes on that is stunned for ' .. duration .. ' ms', use.hits[1].movement, 'held')
        Expect('whether an enemy at the edge is met for sure that is stunned for ' .. duration .. ' ms', use.hits[1].chance == 1, duration == 3000)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Creep_Of_The_Jungle_Tells_No_Enemy_About_The_Hero()
    local own, enemies = Begin('Hero_Defiler')
    local creepID = Testing.SpawnUnit('Neutral_Catman', -1, HoN.GetNeutralTeam(), arena.x + 300, arena.y)

    -- Such A Creep Is A Part Of The Scene Only While It Fights
    Testing.OrderAttack(creepID, own.entityID)
    WaitFor('the creep to be in the scene', 5, function()
        local scene = object.forecast.GetScene()

        for _, actor in ipairs(scene ~= nil and scene.actors or {}) do
            if actor.team == HoN.GetNeutralTeam() and actor.isInSight then
                return true
            end
        end
    end)

    -- Returns Whether The Enemy Would Notice What The Hero Uses Now
    local function IsWatched()
        return own.Run(function() return object.casting.shared.IsWatched(own.hero) end)
    end

    Expect('whether the enemy notices a hero that only a creep of the jungle sees', IsWatched(), false)
    Meet(enemies, { At(500, 0) })
    Expect('whether the enemy notices the hero once one of its own sees it too', IsWatched(), true)
    Testing.Delete(creepID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.At_Night_Only_An_Enemy_That_Is_Near_Notices_The_Hero()
    local own, enemies = Begin('Hero_Devourer')
    local ability = FindAbility(own, 'Ability_Devourer1')

    -- The Hero Itself Does Not See That Far At Night Either
    local creepID = Testing.SpawnUnit('Creep_LegionMelee', -1, object:GetTeam(), arena.x + 1000, arena.y + 300)

    Testing.Stun(creepID, 60000)

    -- The Day Comes First, Because It Takes A Moment After A Night Until The Team Sees That Far Again
    for _, case in ipairs({ { 'far away by day', 1000, true }, { 'far away at night', 1000, false }, { 'near at night', 500, true } }) do
        local what, distance, isNoticed = unpack(case)

        if what == 'far away at night' then
            Testing.ToggleDayNight()
        end

        Meet(enemies, { At(distance, 0) })

        local use = Ask(own, ability)[1]

        Expect('whether there is a use on an enemy ' .. what, use ~= nil, true)
        Expect('whether an enemy ' .. what .. ' notices the hero', use.isNoticed, isNoticed)
    end

    Testing.Delete(creepID)
    Testing.SetTimeOfDawn(HoN.GetMatchTime())
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Errors_Of_The_Level_Are_In_Every_Use()
    local own, enemies = Begin('Hero_Frosty')
    local ability = FindAbility(own, 'Ability_Frosty1')
    local acts, forgotten = {}, {}

    -- The Bot Also Asks For The Errors Of Its Swings At Creeps
    local function Remember(kind, word, act)
        if word == 'use' and act:find(ability:GetTypeName(), 1, true) then
            acts[kind] = act
        end
    end

    Meet(enemies, { At(300, 0) })

    local exact = Ask(own, ability)[1]

    Replace(object.levels, 'GetDelay', function(word, act)
        Remember('delay', word, act)

        return 300
    end)
    Replace(object.levels, 'GetDistanceError', function(word, act)
        Remember('distance', word, act)

        return Vector3.Create(0, 60)
    end)
    Replace(object.levels, 'GetDamageError', function(word, act)
        Remember('damage', word, act)

        return -0.25
    end)
    Replace(object.levels, 'Forget', function(_, act) forgotten[act] = true end)

    local use = Ask(own, ability)[1]

    ExpectWithin('the damage that a bot expects which takes it for a quarter less', use.hits[1].damage / exact.hits[1].damage, 0.745, 0.755)

    local wasForgotten = false
    local start = HoN.GetGameTime()
    local orderTime

    Expect('how a use with errors ends', Play(own, use, function(_, state)
        orderTime = orderTime or state == 'casting' and HoN.GetGameTime()
        wasForgotten = wasForgotten or state == 'casting' and forgotten[acts.delay] == true
    end), 'done')

    -- The Bot Asks In One Frame, And Begins In The Next
    ExpectWithin('after how long the order comes that is 300 ms late', orderTime - start, 300, 400)
    ExpectWithin('how far beside the enemy the bot aims to the north', use.position.y - enemies[1].hero:GetPosition().y, 59, 61)
    ExpectWithin('how far beside the enemy the bot aims to the east', use.position.x - enemies[1].hero:GetPosition().x, -1, 1)
    Expect('whether all errors belong to the same act', acts.delay ~= nil and acts.delay == acts.distance and acts.delay == acts.damage, true)
    Expect('whether the errors stay the same until the use is over', wasForgotten, false)
    Expect('whether the next use gets new errors', forgotten[acts.delay], true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Cast_Says_What_Went_Wrong()
    local own, enemies = Begin('Hero_Frosty')
    local ability = FindAbility(own, 'Ability_Frosty2')
    local place = At(-100, 0)

    -- What Happens In The Middle Of The Cast, And What The Bot Says About It
    local mishaps = {
        { 'stunned', function() Testing.Stun(own.entityID, 500) end },
        { 'silenced', function() Testing.Silence(own.entityID, 500) end },
        { 'dead', function() Testing.Kill(own.entityID) end },
        { 'outOfRange', function() Testing.SetPosition(enemies[1].entityID, arena.x + 1100, arena.y) end },
        { 'targetImmune', function() Testing.ApplyState(enemies[1].entityID, 'State_Predator_Ability2', 2000) end },
        { 'ended', function() object:Order(own.hero, 'Stop') end },
        { 'otherOrder', function()
            object.orders.Give('Order', own.hero, 'Stop')
            object.orders.Give('OrderPosition', own.hero, 'Move', place)
        end }
    }

    for _, mishap in ipairs(mishaps) do
        local reason, Happen = unpack(mishap)

        Put(own, arena)
        LookEast(own)
        Testing.ClearStates(own.entityID)
        Meet(enemies, { At(400, 0) })
        Testing.ClearStates(enemies[1].entityID)
        Testing.Refresh(own.entityID)
        WaitSteps(2)

        local use = Ask(own, ability)[1]
        local endStep
        local ending, why = Play(own, use, function(step, state)
            if step == 3 then
                Happen()
            elseif state == 'failed' then
                endStep = endStep or step
            end
        end)

        Expect('how a use ends that is ' .. reason, ending .. ' ' .. tostring(why), 'failed ' .. reason)
        Expect('whether the bot says at once that it is ' .. reason, endStep <= 6, true)
        Expect('whether the journal can write down that it is ' .. reason, object.casting.Describe(use):find('state:failed,' .. reason, 1, true) ~= nil, true)
        Expect('whether the use stays over that was ' .. reason, object.casting.Cast(use), 'failed')

        -- Nor Does The Hero Try It Again Once It Can
        if reason ~= 'dead' then
            WaitSteps(20)
            Expect('whether the ability is still ready after it was ' .. reason, ability:CanActivate(), true)
        end
    end

    -- What Keeps The Hero From Using It At All
    Put(own, arena)
    Meet(enemies, { At(400, 0) })
    Testing.Refresh(own.entityID)
    WaitSteps(2)

    for reason, Happen in pairs({ stunned = function() Testing.Stun(own.entityID, 200) end, silenced = function() Testing.Silence(own.entityID, 200) end }) do
        Happen()
        WaitSteps(1)
        Expect('why there is no use for a hero that is ' .. reason, select(2, Ask(own, ability)), reason)
        WaitSteps(10)
    end

    Expect('how a use ends that nothing disturbs', Play(own, Ask(own, ability)[1]), 'done')
    Expect('why there is no use while the cooldown runs', select(2, Ask(own, ability)), 'notReady')

    -- Without Any Mana Left, An Ability Is Of No Use Although It Is Ready
    local reason

    for _ = 1, 30 do
        Testing.Refresh(enemies[1].entityID)
        WaitFor('the cooldown to be over', 30, function() return ability:GetActualRemainingCooldownTime() <= 0 end)

        local uses, why = Ask(own, ability)

        reason = why

        if uses[1] == nil then
            break
        end

        Play(own, uses[1])
    end

    Expect('why there is no use without mana', reason, 'noMana')
    Testing.Refresh(own.entityID)
    Put(enemies[1], At(900, 0))
    WaitSteps(2)
    Expect('why there is no use on an enemy that is too far away', select(2, Ask(own, ability)), 'nobodyInReach')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Nobody_Walks_Back_To_A_Place_Out_Of_Reach()
    local own, enemies = Begin('Hero_Frosty')
    local ability = FindAbility(own, 'Ability_Frosty1')

    Meet(enemies, { At(400, 0) })
    Testing.Refresh(own.entityID)

    -- From The First Step Of The Wind-Up On, The Game Takes The Use From Anywhere, So This Has To Come In The Moment Of The Order
    local use = own.Run(function()
        local one = object.casting.FindUses(ability)[1]

        object.casting.Cast(one)
        Testing.SetPosition(own.entityID, arena.x + 1700, arena.y)

        return one
    end)
    local ending, reason = Play(own, use)

    Expect('how a use at a place ends from which the hero was pushed away', ending .. ' ' .. tostring(reason), 'failed outOfRange')

    local place = own.hero:GetPosition()

    WaitSteps(20)
    ExpectWithin('how far the hero has walked after that', Vector3.Distance2D(own.hero:GetPosition(), place), 0, 5)
    Expect('whether the ability is still ready', ability:CanActivate(), true)

    -- A Step Later, It Goes On; Somebody Else Watches The Enemy, Whom The Hero Itself Loses From Sight For A Moment
    local watcherID = Testing.SpawnUnit('Creep_LegionMelee', -1, object:GetTeam(), arena.x + 400, arena.y + 300)

    Testing.Stun(watcherID, 60000)
    Testing.Stun(enemies[1].entityID, 60000)
    Put(own, arena)
    LookEast(own)
    Meet(enemies, { At(400, 0) })
    ending, reason = Play(own, StartUse(own, ability), function(step)
        if step == 1 then
            Testing.SetPosition(own.entityID, arena.x - 900, arena.y)
        end
    end)
    Expect('how a use at a place ends during which the hero was pushed away', ending .. ' ' .. tostring(reason), 'done nil')
    Testing.Delete(watcherID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.An_Enemy_Beyond_A_Cliff_Is_Out_Of_Reach()
    -- These Two Only Work Where The Hero Could Walk
    for _, names in ipairs({ { 'Hero_Apex', 'Ability_Apex1' }, { 'Hero_Adrenaline', 'Ability_Adrenaline2' } }) do
        local own, enemies = Begin(names[1])
        local ability = FindAbility(own, names[2])

        for _, isBeyond in ipairs({ false, true }) do
            local start, place = At(90, 0), At(90, isBeyond and -450 or 450)

            Expect('whether the way to the enemy is long', HoN.GetPathLength(start, place) > 1000, isBeyond)
            Put(own, start)
            Testing.Refresh(own.entityID)
            Meet(enemies, { place })

            local isOffered = false

            for _, use in ipairs(Ask(own, ability)) do
                isOffered = isOffered or FindHit(use, enemies[1].hero) > 0
            end

            Expect('whether ' .. names[2] .. ' is offered on an enemy beyond a cliff ' .. tostring(isBeyond), isOffered, not isBeyond)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Half_Of_An_Error_Has_To_Do_Beside_A_Cliff()
    local own, enemies = Begin('Hero_Adrenaline')
    local ability = FindAbility(own, 'Ability_Adrenaline2')
    local distanceError = Vector3.Create(0, -660)

    Put(own, At(90, 100))
    Meet(enemies, { At(90, 320) })

    local exact = Ask(own, ability)[1].position

    Expect('whether the way to where the whole error leads is long', HoN.GetPathLength(own.hero:GetPosition(), exact + distanceError) > 1000, true)
    Replace(object.levels, 'GetDistanceError', function() return distanceError end)

    local use = Ask(own, ability)[1]

    Expect('how the use ends', Play(own, use), 'done')
    ExpectWithin('how far beside the exact place the bot aims', Vector3.Distance2D(use.position, exact), 329, 331)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.A_Use_That_Never_Begins_Is_Given_Up()
    local own, enemies = Begin('Hero_Monarch')
    local ability = FindAbility(own, 'Ability_Monarch3')
    local tree, nearest = nil, math.huge

    for _, one in pairs(HoN.GetTreesInRadius(arena, 3000)) do
        local distance = Vector3.Distance2D(one:GetPosition(), arena)

        if distance < nearest then
            tree, nearest = one:GetPosition(), distance
        end
    end

    -- This Ability Takes No Place Beside A Tree, Which Nothing In A Script Tells
    local direction = Vector3.Normalize(arena - tree)

    Put(own, tree + direction * 450)
    Meet(enemies, { tree + direction * 60 })

    local ending, reason, stepCount = Play(own, StartUse(own, ability))

    Expect('how a use ends that never begins', ending .. ' ' .. tostring(reason), 'failed neverBegun')
    ExpectWithin('how many steps the bot waits for it', stepCount, 15, 60)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.A_Long_Wind_Up_Is_Waited_For()
    local own, enemies = Begin('Hero_Soulstealer')

    Meet(enemies, { At(200, 0) })

    local ending, reason, stepCount = Play(own, StartUse(own, FindAbility(own, 'Ability_Soulstealer4')))

    Expect('how a use ends that winds up for long', ending .. ' ' .. tostring(reason), 'done nil')
    ExpectWithin('how many steps it lasts', stepCount, 25, 32)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.What_Is_Wound_Up_Instead_Is_Not_Waited_For()
    local own, enemies = Begin('Hero_Tempest')
    local ability, other = FindAbility(own, 'Ability_Tempest1'), FindAbility(own, 'Ability_Tempest3')

    LookEast(own)
    Meet(enemies, { At(-400, 0) })

    -- The Hero Has Not Turned Yet When The Enemy Vanishes, And Then Winds Up Something Else For Longer
    local ending, reason, stepCount = Follow(own, StartUse(own, ability), function(step)
        if step == 1 then
            Testing.ApplyState(enemies[1].entityID, 'State_Pet_Stealth', 5000)
            object.orders.Give('OrderAbilityPosition', other, At(-400, 0))
        end
    end)

    Expect('how a use ends when the hero winds up something else', ending .. ' ' .. tostring(reason), 'failed otherOrder')
    Expect('whether the effect of that is still to come', other:CanActivate(), true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.What_Another_Part_Of_The_Brain_Orders_Goes_On()
    local own, enemies = Begin('Hero_Frosty')
    local ability = FindAbility(own, 'Ability_Frosty2')

    -- A Wind-Up Goes On After Another Order, Unless Something Ends It, And What Was Ordered Comes After It
    for _, case in ipairs({
        { ' in the middle of the use', 'done nil', function() end },
        { ' when the enemy vanishes', 'failed otherOrder', function() Testing.ApplyState(enemies[1].entityID, 'State_Pet_Stealth', 5000) end },
        { ' after a stop', 'failed otherOrder', function() object.orders.Give('Order', own.hero, 'Stop') end }
    }) do
        local what, wantedEnding, Happen = unpack(case)

        Put(own, arena)
        Testing.ClearStates(enemies[1].entityID)

        local item = FindGivenItem(own, 'Item_HomecomingStone')

        Meet(enemies, { At(-400, 0) })
        LookEast(own)

        -- While The Hero Still Turns
        local ending, reason = Follow(own, StartUse(own, ability), function(step)
            if step == 1 then
                Happen()
                object.orders.Give('OrderItemPosition', item, FindWell(object:GetTeam()))
            end
        end)

        Expect('how a use ends when the hero is told to channel an item' .. what, ending .. ' ' .. tostring(reason), wantedEnding)
        WaitSteps(20)
        Expect('whether the hero channels the item' .. what, own.hero:IsChanneling(), true)
        object:Order(own.hero, 'Stop')
        WaitSteps(3)
        Expect('whether the ability is still ready' .. what, ability:CanActivate(), wantedEnding ~= 'done nil')
    end

    -- The Hero Goes On Channelling, But Not This Use
    ability = FindAbility(own, 'Ability_Frosty4')
    Put(own, arena)
    Testing.ClearStates(enemies[1].entityID)

    local item = FindGivenItem(own, 'Item_HomecomingStone')

    Meet(enemies, { At(200, 0) })

    local ending, reason, stepCount = Follow(own, StartUse(own, ability), function(step)
        if step == 40 then
            object.orders.Give('OrderItemPosition', item, FindWell(object:GetTeam()))
        end
    end)

    Expect('how a use ends when the hero channels an item instead', ending .. ' ' .. tostring(reason), 'failed otherOrder')
    ExpectWithin('how many steps it lasts when the hero channels an item instead', stepCount, 40, 46)
    WaitSteps(5)
    Expect('whether the hero channels the item instead', own.hero:IsChanneling(), true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.A_Use_Breaks_Off_What_The_Hero_Channels()
    local own, enemies = Begin('Hero_Frosty')
    local ability, well = FindAbility(own, 'Ability_Frosty4'), FindWell(object:GetTeam())

    -- Who Need Not Turn Channels The One Straight After The Other
    for _, hasToTurn in ipairs({ false, true }) do
        Put(own, arena)

        local item = FindGivenItem(own, 'Item_HomecomingStone')

        Testing.OrderMove(own.entityID, hasToTurn and 2 * arena.x - well.x or well.x, hasToTurn and 2 * arena.y - well.y or well.y)
        WaitSteps(20)
        Put(own, arena)
        WaitSteps(2)
        Meet(enemies, { At(200, 0) })
        StartUse(own, ability)
        WaitSteps(20)
        Expect('whether the hero channels an ability before the item, with a turn ' .. tostring(hasToTurn), own.hero:IsChanneling(), true)

        local ending, reason = Follow(own, StartUse(own, item))

        Expect('how the use of the item ends, with a turn ' .. tostring(hasToTurn), ending .. ' ' .. tostring(reason), 'done nil')
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Only_What_Breaks_Off_A_Channel_Ends_Its_Use()
    local own, enemies, items

    local function Find(name)
        if name:find('^Item') == nil then
            return FindAbility(own, name)
        end

        -- There Is No Room For One More Each Time
        items[name] = items[name] ~= nil and items[name]:IsValid() and items[name] or FindGivenItem(own, name)

        return items[name]
    end

    -- The Hero, What It Uses, What It Uses Meanwhile And When, Whether That Leaves The First Alone, And What Changes It Before
    for _, case in ipairs({
        { 'Hero_Devourer', 'Ability_Devourer4', 'Ability_Devourer2', 20, true },
        { 'Hero_Devourer', 'Item_HomecomingStone', 'Ability_Devourer2', 20, true },
        { 'Hero_Devourer', 'Ability_Devourer4', 'Item_Immunity', 1, true },
        { 'Hero_Devourer', 'Ability_Devourer4', 'Item_Freeze', 1, false },
        { 'Hero_Frosty', 'Ability_Frosty4', 'Item_Immunity', 20, true },
        { 'Hero_Frosty', 'Ability_Frosty4', 'Item_BarrierIdol', 20, true },
        { 'Hero_Frosty', 'Ability_Frosty4', 'Item_Freeze', 20, false },
        { 'Hero_Frosty', 'Ability_Frosty2', 'Item_Immunity', 1, true },
        { 'Hero_Frosty', 'Ability_Frosty2', 'Item_Immunity', 5, true },
        { 'Hero_Yogi', 'Item_HomecomingStone', 'Ability_Yogi4', 20, false },
        { 'Hero_Yogi', 'Item_HomecomingStone', 'Ability_Yogi1', 20, false },
        { 'Hero_Yogi', 'Item_HomecomingStone', 'Ability_Yogi1', 20, true, 'Yogi_BoobooAlive' }
    }) do
        local heroName, usedName, otherName, otherStep, leavesAlone, modifierKey = unpack(case)
        local what = ' of ' .. usedName .. ' with ' .. otherName .. ' in step ' .. otherStep .. ' and ' .. tostring(modifierKey)

        if own == nil or own.hero:GetTypeName() ~= heroName then
            own, enemies = Begin(heroName)
            items = {}
        end

        Put(own, arena)
        Testing.ClearStates(own.entityID)

        local used, other = Find(usedName), Find(otherName)

        if modifierKey ~= nil then
            Testing.SetPersistentModifier(own.entityID, modifierKey)
        end

        Testing.Refresh(own.entityID)
        Meet(enemies, { At(-150, 0) })
        LookEast(own)

        local wasOn, count = other:IsAutoCasting()
        local ending, reason = Follow(own, StartUse(own, used), function(step)
            if step == otherStep then
                count = object.orders.GetCount(own.hero)
                Expect('whether the other can be used in the middle' .. what, other:CanActivate(), true)
                object.orders.Give(otherName:find('^Item') and 'OrderItem' or 'OrderAbility', other)
                count = object.orders.GetCount(own.hero) - count
            end
        end)

        Expect('how the use ends' .. what, ending .. ' ' .. tostring(reason), leavesAlone and 'done nil' or 'failed otherOrder')
        Expect('how many orders count in the middle' .. what, count, leavesAlone and 0 or 1)

        -- In The Other Cases, The End Of The Channel Shows It, And A Wind-Up Comes First
        if leavesAlone then
            WaitFor(otherName .. ' to be used in the middle' .. what, 1, function() return other:IsAutoCasting() ~= wasOn or not other:CanActivate() end)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.An_Order_To_Another_Unit_Ends_No_Use()
    local own, enemies = Begin('Hero_Frosty')
    local creatureID = Testing.SpawnUnit('Creep_LegionMelee', own.bot:GetPlayerID(), object:GetTeam(), arena.x - 200, arena.y)

    Meet(enemies, { At(200, 0) })

    local creature = WaitFor('the creature to be there', 1, function()
        for _, unit in pairs(HoN.GetUnitsInRadius(At(-200, 0), 100, creeps + alive)) do
            return unit
        end
    end)
    local ending, reason = Follow(own, StartUse(own, FindAbility(own, 'Ability_Frosty4')), function(step)
        if step == 20 then
            object.orders.Give('OrderPosition', creature, 'Move', At(-600, 0))
        end
    end)

    Expect('how a use ends when another unit gets an order meanwhile', ending .. ' ' .. tostring(reason), 'done nil')
    Expect('whether the other unit has carried it out', creature:GetPosition().x < arena.x - 300, true)
    Testing.Delete(creatureID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.What_Leaves_The_Hero_Alone_Never_Stops_It()
    local own, enemies = Begin('Hero_Devourer')
    local switch, well = FindAbility(own, 'Ability_Devourer2'), FindWell(object:GetTeam())

    -- While The Hero Still Turns To Teleport, And While It Does
    for _, stepCount in ipairs({ 1, 20 }) do
        local what = ' ' .. stepCount .. ' steps after the order to teleport'

        Put(own, arena)
        Testing.ClearStates(own.entityID)

        local item = FindGivenItem(own, 'Item_HomecomingStone')

        Testing.OrderMove(own.entityID, 2 * arena.x - well.x, 2 * arena.y - well.y)
        WaitSteps(20)
        Put(own, arena)
        Meet(enemies, { At(150, 0) })

        local use = Ask(own, switch)[1]

        object.orders.Give('OrderItemPosition', item, well)
        WaitSteps(stepCount)

        local ending, reason = Follow(own, use, function(step)
            if step == 0 then
                Testing.Silence(own.entityID, 500)
            end
        end)

        Expect('how a switch ends that is silenced' .. what, ending .. ' ' .. tostring(reason), 'failed silenced')
        WaitFor('the hero to be at the well after a switch that is silenced' .. what, 5, function() return Vector3.Distance2D(own.hero:GetPosition(), well) < 400 end)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.A_Use_Waits_For_What_The_Hero_Winds_Up_Before_It()
    -- The Hero, What It Winds Up, What It Uses After That, Which Leaves It Alone Or Not, How Far It Is Pushed Then, And Whether It Only Uses That When The First Is "done"; One Winds Up For Longer Than A Use Has To Begin
    for _, case in ipairs({
        { 'Hero_Frosty', 'Ability_Frosty2', 'Item_BarrierIdol' },
        { 'Hero_Frosty', 'Ability_Frosty2', 'Ability_Frosty1' },
        { 'Hero_Soulstealer', 'Ability_Soulstealer4', 'Item_Immunity' },
        { 'Hero_Frosty', 'Ability_Frosty2', 'Ability_Frosty1', 1000 },
        { 'Hero_Frosty', 'Ability_Frosty1', 'Ability_Frosty2', 400, true }
    }) do
        local heroName, formerName, usedName, pushDistance, isAfterwards = unpack(case)
        local what = ' of ' .. usedName .. ' ends after ' .. formerName .. ' and a push by ' .. tostring(pushDistance)
        local own, enemies = Begin(heroName)
        local former = FindAbility(own, formerName)
        local used = usedName:find('^Item') and FindGivenItem(own, usedName) or FindAbility(own, usedName)

        -- Somebody Else Watches The Enemy, Whom The Hero Itself Can Lose From Sight
        local watcherID = Testing.SpawnUnit('Creep_LegionMelee', -1, object:GetTeam(), arena.x - 300, arena.y + 300)

        Testing.Stun(watcherID, 60000)
        Meet(enemies, { At(-300, 0) })
        LookEast(own)

        local use = StartUse(own, former)

        if isAfterwards then
            Follow(own, use)
            Expect('whether the hero is still busy with the former when the use' .. what, select(2, GetWindUp(own)), true)
        else
            WaitSteps(1)
        end

        local ending, reason = Follow(own, Ask(own, used)[1], function()
            -- From The First Step Of Its Own Wind-Up On, The Game Takes A Use At A Place From Anywhere, And One On A Unit From A Bit Farther Away
            if pushDistance ~= nil and not former:CanActivate() and GetWindUp(own) then
                Testing.SetPosition(own.entityID, arena.x + pushDistance, arena.y)
                pushDistance = nil
            end
        end)

        Expect('how the use' .. what, ending .. ' ' .. tostring(reason), 'done nil')
        Expect('whether the former has taken effect when the use' .. what, former:CanActivate(), false)
        Expect('whether it has been used when the use' .. what, used:CanActivate(), false)
        Expect('whether the hero still has to be pushed when the use' .. what, pushDistance, nil)
        Testing.Delete(watcherID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.The_Channel_Of_The_Use_Before_Is_Not_Its_Own()
    -- The Hero, What It Channels First, And How Far Away; One Ends The Wind-Up With The Effect, And The Other Goes On For A While
    for _, case in ipairs({ { 'Hero_Devourer', 'Ability_Devourer4', 140 }, { 'Hero_WitchSlayer', 'Ability_WitchSlayer3', 300 } }) do
        local heroName, formerName, distance = unpack(case)
        local own, enemies = Begin(heroName)
        local former, well = FindAbility(own, formerName), FindWell(object:GetTeam())

        for _, turns in ipairs({ true, false }) do
            local what = ' that is ordered while the hero winds up ' .. formerName .. ' and has to turn for ' .. tostring(turns)
            local item = FindGivenItem(own, 'Item_HomecomingStone')
            local towards = Vector3.Normalize(well - arena) * (turns and -1 or 1)

            Testing.Refresh(own.entityID)
            Testing.OrderMove(own.entityID, arena.x + towards.x * 60, arena.y + towards.y * 60)
            WaitSteps(20)
            Put(own, arena)
            Meet(enemies, { arena + towards * distance })

            local wayHome

            for _, use in ipairs(Ask(own, item)) do
                wayHome = Vector3.Distance2D(use.goal, well) < 1000 and use or wayHome
            end

            StartUse(own, former)

            local hasChannelledFormer = false
            local ending, reason = Follow(own, wayHome, function()
                hasChannelledFormer = hasChannelledFormer or own.hero:IsChanneling() and item:IsValid() and item:CanActivate()
            end)

            Expect('how a teleport ends' .. what, ending .. ' ' .. tostring(reason), 'done nil')
            Expect('whether the hero is home after a teleport' .. what, Vector3.Distance2D(own.hero:GetPosition(), well) < 400, true)
            Expect('whether the other was channelled before a teleport' .. what, hasChannelledFormer, true)
            Put(own, arena)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.A_Use_That_No_Event_Tells_Of_Shows_By_Its_Cooldown()
    local own, enemies = Begin('Hero_Frosty')

    -- The Same As When Something Blocks It
    Replace(own.bot, 'oncombatevent', function() end)

    for _, isReplaced in ipairs({ false, true }) do
        Put(own, arena)
        Testing.Refresh(own.entityID)
        Meet(enemies, { At(-400, 0) })
        LookEast(own)

        local ending, reason = Follow(own, StartUse(own, FindAbility(own, 'Ability_Frosty2')), function(step)
            if step == 1 and isReplaced then
                object.orders.Give('OrderPosition', own.hero, 'Move', At(600, 0))
            end
        end)

        Expect('how a use ends that no event tells of, with another order meanwhile ' .. tostring(isReplaced), ending .. ' ' .. tostring(reason), 'done nil')
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.A_Cooldown_That_Another_Item_Began_Is_No_Effect()
    local own, enemies = Begin('Hero_Devourer')

    local item, other = FindGivenItem(own, 'Item_Dreamcatcher', 1), FindGivenItem(own, 'Item_Soultrap', 1)

    Meet(enemies, { At(-400, 0), At(400, 0) })
    LookEast(own)

    local use = FindUseOn(own, item, enemies[1].hero)

    -- The Hero Has Not Turned Yet When The Enemy Vanishes, And Then Uses The Other Item On Somebody Else
    local ending, reason = Follow(own, use, function(step)
        if step == 1 then
            Testing.ApplyState(enemies[1].entityID, 'State_Pet_Stealth', 5000)
            object.orders.Give('OrderItemEntity', other, enemies[2].hero)
        end
    end)

    Expect('how the use of an item ends that shares its cooldown with the one that is used instead', ending .. ' ' .. tostring(reason), 'failed otherOrder')
    WaitFor('the other item to be used', 1, function() return own.Run(function() return other:GetRemainingCooldownTime() > 0 and item:GetRemainingCooldownTime() > 0 end) end)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.A_Cooldown_That_The_Use_Before_Began_Is_No_Effect()
    local own, enemies = Begin('Hero_Devourer')
    local former, item = FindGivenItem(own, 'Item_Soultrap', 1), FindGivenItem(own, 'Item_Dreamcatcher', 1)

    Meet(enemies, { At(-400, 0), At(400, 0) })
    LookEast(own)

    local formerUse, use = FindUseOn(own, former, enemies[1].hero), FindUseOn(own, item, enemies[2].hero)

    -- While The Hero Still Turns For The Other Item
    own.Run(function() object.casting.Cast(formerUse) return true end)
    WaitSteps(1)
    Expect('whether the hero is busy with the other item', (GetWindUp(own)), true)

    local ending, reason = Follow(own, use)

    Expect('how the use of an item ends that shares its cooldown with the one that is used before', ending .. ' ' .. tostring(reason), 'failed notReady')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.A_Use_That_Is_Given_Up_Before_It_Begins_Leaves_The_One_Before_It_Alone()
    local own, enemies = Begin('Hero_Frosty')
    local former, item = FindAbility(own, 'Ability_Frosty2'), FindGivenItem(own, 'Item_Dreamcatcher', 1)

    Meet(enemies, { At(400, 0), At(-400, 0) })
    LookEast(own)

    local formerUse, use = FindUseOn(own, former, enemies[2].hero), FindUseOn(own, item, enemies[1].hero)

    own.Run(function() object.casting.Cast(formerUse) return true end)
    WaitSteps(1)

    local ending, reason, stepCount = Follow(own, use, function(step)
        if step == 0 then
            Testing.ApplyState(enemies[1].entityID, 'State_Pet_Stealth', 5000)
        end
    end)

    Expect('how a use ends whose target vanishes before it begins', ending .. ' ' .. tostring(reason), 'failed targetUnseen')
    ExpectWithin('how many steps that takes', stepCount, 1, 4)
    Expect('whether the one before it is still to come', former:CanActivate(), true)
    WaitFor('the one before it to take effect', 2, function() return not former:CanActivate() end)
    Testing.ClearStates(enemies[1].entityID)
    WaitSteps(20)
    Expect('whether what was given up is still ready', item:CanActivate(), true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.No_Use_Waits_For_Ever_For_The_One_Before_It()
    local own, enemies = Begin('Hero_Frosty')
    local former, ability = FindAbility(own, 'Ability_Frosty2'), FindAbility(own, 'Ability_Frosty1')

    Meet(enemies, { At(-300, 0) })
    LookEast(own)

    local formerUse, use = Ask(own, former)[1], Ask(own, ability)[1]

    -- The Hero Turns For Ever After Somebody Who Is Always Behind It
    local function GoBehind()
        local heading = own.hero:GetHeading()

        Testing.SetPosition(enemies[1].entityID, arena.x - heading.x * 300, arena.y - heading.y * 300)
    end

    own.Run(function() object.casting.Cast(formerUse) return true end)
    GoBehind()
    WaitSteps(1)
    GoBehind()

    local ending, reason, stepCount = Follow(own, use, GoBehind)

    Expect('how a use ends that waits for a wind-up without an end', ending .. ' ' .. tostring(reason), 'failed neverBegun')

    -- No Wind-Up In The Game Takes Longer Than Four Seconds
    ExpectWithin('how many steps it waits', stepCount, 100, 300)
    WaitSteps(2)
    Expect('whether the hero is free after that', (GetWindUp(own)), false)
    Expect('whether the former is still ready', former:CanActivate(), true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.What_Works_Under_A_Stun_Is_Offered()
    local own, enemies = Begin('Hero_Berzerker')
    local ability = FindAbility(own, 'Ability_Berzerker4')

    Meet(enemies, { At(300, 0) })
    Testing.Stun(own.entityID, 5000)
    WaitSteps(2)

    local uses, reason = Ask(own, ability)

    Expect('why there is no use for a stunned hero', reason, nil)
    Expect('how the use of a stunned hero ends', Play(own, uses[1]), 'done')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Switching_Off_Takes_No_Mana()
    local own, enemies = Begin('Hero_Xalynx')
    local ability = FindAbility(own, 'Ability_Xalynx4')

    Meet(enemies, { At(150, 0) })
    Expect('how switching on ends', Play(own, Ask(own, ability)[1]), 'done')

    -- It Uses Up Mana As Long As It Is On
    WaitFor('the mana to be too little to switch it on', 60, function() return own.hero:GetMana() < ability:GetManaCost() end)
    Expect('whether it is still on', ability:IsAutoCasting(), true)

    local uses, reason = Ask(own, ability)

    Expect('why it cannot be switched off without mana', reason, nil)
    Expect('whether the use switches it off', uses[1].isOff, true)
    Expect('how switching off ends', Play(own, uses[1]), 'done')
    Expect('whether it is off after that', ability:IsAutoCasting(), false)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Channelling_Is_Followed_To_Its_End()
    local own, enemies = Begin('Hero_Frosty')
    local ability = FindAbility(own, 'Ability_Frosty4')

    for _, isCut in ipairs({ false, true }) do
        Put(own, arena)
        Testing.Refresh(own.entityID)
        Meet(enemies, { At(300, 0) })

        local ending, reason, stepCount = Play(own, Ask(own, ability)[1], function(step)
            if isCut and step == 40 then
                Testing.Stun(own.entityID, 500)
            end
        end)

        Expect('how channelling ends, cut short ' .. tostring(isCut), ending .. ' ' .. tostring(reason), isCut and 'failed stunned' or 'done nil')
        ExpectWithin('how many steps it lasts, cut short ' .. tostring(isCut), stepCount, isCut and 40 or ability:GetChannelTime() / stepLength, isCut and 44 or ability:GetChannelTime() / stepLength + 15)
        WaitSteps(20)
    end

    -- One Whose Effect Waits For The End Costs Nothing Before It
    own, enemies = Begin('Hero_FlintBeastwood')
    ability = FindAbility(own, 'Ability_FlintBeastwood4')

    -- Whether The Enemy Hides, And Whether The Hero Is Still Busy With Another Use When It Begins
    for _, case in ipairs({ { true, false }, { false, false }, { true, true }, { false, true } }) do
        local isGone, isAfterwards = unpack(case)
        local what = tostring(isGone) .. ', after another use ' .. tostring(isAfterwards)

        Put(own, arena)
        Meet(enemies, { At(600, 0) })
        Testing.ClearStates(enemies[1].entityID)
        Testing.Refresh(own.entityID)
        WaitSteps(2)

        if isAfterwards then
            Follow(own, StartUse(own, FindAbility(own, 'Ability_FlintBeastwood1')))
            Expect('whether the hero is still busy with another use', select(2, GetWindUp(own)), true)
        end

        local use = StartUse(own, ability)
        local GetLoss = WatchHealth({ enemies[1] })
        local ending, reason = Play(own, use, function(step)
            if isGone and step == 20 then
                Testing.ApplyState(enemies[1].entityID, 'State_Pet_Stealth', 5000)
            end
        end)

        Expect('how a shot ends that waits for the end of channelling, on an enemy that hides ' .. what, ending .. ' ' .. tostring(reason), isGone and 'failed targetUnseen' or 'done nil')
        WaitSteps(30)

        -- The Other Use Hurts Too
        Expect('whether the enemy was hurt that hides ' .. what, GetLoss(enemies[1]) ~= nil, not isGone or isAfterwards)
        Expect('whether it is still ready after the enemy hides ' .. what, ability:CanActivate(), isGone)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Says_Why_An_Ability_Has_No_Use()
    for _, names in ipairs({
        { 'Hero_Devourer', 'Ability_Devourer3', 'passive' },
        { 'Hero_Hammerstorm', 'Ability_Hammerstorm3', 'notByUse' },
        { 'Hero_Hunter', 'Ability_Hunter2', 'notForHeroes' }
    }) do
        local own, enemies = Begin(names[1])

        Meet(enemies, { At(150, 0) })

        local uses, reason = Ask(own, FindAbility(own, names[2]))

        Expect('how many uses ' .. names[2] .. ' has', #uses, 0)
        Expect('why ' .. names[2] .. ' has no use', reason, names[3])
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Damage_Without_A_Known_End_Is_Doubted()
    local own, enemies = Begin('Hero_Devourer')

    Meet(enemies, { At(150, 0) })

    local use = Ask(own, FindAbility(own, 'Ability_Devourer2'))[1]
    local isDoubted = false

    for _, doubt in ipairs(use.doubts) do
        isDoubted = isDoubted or doubt == 'damage,duration,removal'
    end

    Expect('whether the use says that it knows no end of the damage', isDoubted, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.A_Creep_Takes_The_Shot_In_Its_Way()
    local own, enemies = Begin('Hero_Devourer')
    local ability = FindAbility(own, 'Ability_Devourer1')

    Meet(enemies, { At(700, 0) })
    Testing.Stun(enemies[1].entityID, 60000)

    -- Of Either Team, And Also If The Shot Only Brushes It
    for _, case in ipairs({
        { 'an enemy creep on the line', GetEnemyTeam(), 0, true },
        { 'an own creep on the line', object:GetTeam(), 0, true },
        { 'an enemy creep a little beside the line', GetEnemyTeam(), 60, true },
        { 'an enemy creep far beside the line', GetEnemyTeam(), 400, false }
    }) do
        local what, team, side, isInTheWay = unpack(case)
        local creepID = Testing.SpawnUnit('Creep_HellbourneMelee', -1, team, arena.x + 350, arena.y + side)

        Testing.Stun(creepID, 60000)
        Put(own, arena)
        Testing.Refresh(own.entityID)
        WaitSteps(5)

        local use = Ask(own, ability)[1]
        local GetLoss = WatchHealth({ enemies[1] })

        Expect('how likely the shot meets the enemy with ' .. what, use and use.hits[1].chance or 0, isInTheWay and 0 or 1)

        -- The Shot Itself Agrees
        object:OrderAbilityPosition(ability, At(700, 0))
        WaitSteps(50)
        Expect('whether the shot meets the enemy with ' .. what, GetLoss(enemies[1]) ~= nil, not isInTheWay)
        enemies[1].Do = nil
        Testing.Delete(creepID)
        WaitSteps(2)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.A_Known_Copy_Takes_The_Shot_In_Its_Way()
    local own, enemies = Begin('Hero_Devourer')
    local ability, copy = FindAbility(own, 'Ability_Devourer1'), enemies[2].hero

    Meet(enemies, { At(700, 0), At(350, 0) })
    Testing.Stun(enemies[1].entityID, 60000)
    Testing.Stun(enemies[2].entityID, 60000)
    WaitSteps(5)

    local memory = HoN.GetTeamBotBrain().memory.GetEnemy(copy:GetTypeName())

    Replace(memory, 'isKnown', false)

    for _, isCopy in ipairs({ false, true }) do
        -- What The Team Takes It For Makes No Difference To The Shot
        Replace(memory, 'isCopy', { [copy] = isCopy })

        local target

        for _, use in ipairs(Ask(own, ability)) do
            Expect('how likely the shot meets the enemy behind another unit that is a copy ' .. tostring(isCopy), FindHit(use, enemies[1].hero), 0)
            target = target or use.hits[1].unit
        end

        Expect('whether the first one is aimed at that is a copy ' .. tostring(isCopy), target == copy, not isCopy)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.A_Hero_That_Moves_Itself_Knows_Where_To()
    local own, enemies = Begin('Hero_Chronos')
    local ability = FindAbility(own, 'Ability_Chronos1')

    -- Towards The Enemy, Although It Is Out Of Reach, And Towards The Well
    Meet(enemies, { At(ability:GetRange() + 300, 0) })

    local well = FindWell(object:GetTeam())
    local uses = Ask(own, ability)
    local isTowardsEnemy, isTowardsWell = false, false

    for index = 1, #uses do
        Put(own, arena)
        Testing.Refresh(own.entityID)
        WaitSteps(3)

        local use = Ask(own, ability)[index]
        local start = own.hero:GetPosition()

        Expect('how move ' .. index .. ' ended', Play(own, use), 'done')
        WaitSteps(20)

        local finish = own.hero:GetPosition()

        ExpectWithin('how far from its goal the hero is after move ' .. index, Vector3.Distance2D(finish, use.goal), 0, 30)
        isTowardsEnemy = isTowardsEnemy or finish.x - start.x > ability:GetRange() - 50
        isTowardsWell = isTowardsWell or Vector3.Distance2D(finish, well) < Vector3.Distance2D(start, well) - ability:GetRange() + 50
    end

    Expect('whether a use brings the hero to the enemy', isTowardsEnemy, true)
    Expect('whether a use brings the hero home', isTowardsWell, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.The_Way_Home_Can_Be_Shorter_Than_The_Range()
    local own, enemies = Begin('Hero_Adrenaline')
    local ability, well = FindAbility(own, 'Ability_Adrenaline2'), FindWell(object:GetTeam())
    local range = ability:GetRange()

    local function GetWay(from, distance)
        local place = from + Vector3.Normalize(well - from) * distance

        return HoN.IsWalkable(place) and HoN.GetPathLength(from, place) or math.huge
    end

    -- What Lies In The Way Makes It Too Long To Go As Far As The Range Allows, But Not To Go A Part Of That
    local start

    for number = 0, 440 do
        local place = At(-2000 + number % 21 * 200, -2000 + math.floor(number / 21) * 200)

        if start == nil and HoN.IsWalkable(place) and GetWay(place, range) > range * 1.2 and GetWay(place, range * 0.7) < range then
            start = place
        end
    end

    Put(own, start)
    Meet(enemies, { start + Vector3.Create(150, 0) })

    local wayHome

    for _, use in ipairs(Ask(own, ability)) do
        wayHome = Vector3.Distance2D(use.goal, well) < Vector3.Distance2D(start, well) and use.target == nil and use or wayHome
    end

    Expect('whether there is a way home from ' .. tostring(start), wayHome ~= nil, true)
    ExpectWithin('how far it leads', Vector3.Distance2D(start, wayHome.goal), range * 0.5, range)
    Expect('how the way home ends', Play(own, wayHome), 'done')
    WaitSteps(20)
    ExpectWithin('how far from its goal the hero is', Vector3.Distance2D(own.hero:GetPosition(), wayHome.goal), 0, 50)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Only_The_Way_Home_Goes_On_Without_The_Enemy()
    local own, enemies = Begin('Hero_Chronos')
    local enemy, ability = enemies[1], FindAbility(own, 'Ability_Chronos1')

    -- The Enemy Stands Beside The Place Where The Way Home Leads, So That Both Uses Meet It
    local direction = Vector3.Normalize(FindWell(object:GetTeam()) - arena)
    local place = arena + direction * ability:GetRange() + Vector3.Create(-direction.y, direction.x) * 120

    Replace(object.levels, 'GetDelay', function() return 500 end)

    for _, isHome in ipairs({ false, true }) do
        local what = isHome and 'the way home' or 'a move to the enemy'

        Put(own, arena)
        Testing.Refresh(own.entityID)
        Meet(enemies, { place })
        Testing.ClearStates(enemy.entityID)
        WaitSteps(2)

        local use

        for _, one in ipairs(Ask(own, ability)) do
            if (Vector3.Distance2D(one.goal, enemy.hero:GetPosition()) > 50) == isHome then
                use = use or one
            end
        end

        Expect('whether there is ' .. what, use ~= nil, true)
        Expect('whether ' .. what .. ' meets the enemy', FindHit(use, enemy.hero) > 0, true)
        Expect('whether ' .. what .. ' does something to the hero itself', FindHit(use, own.hero) > 0, true)
        Testing.ApplyState(enemy.entityID, 'State_Pet_Stealth', 5000)

        local ending, reason = Play(own, use)

        Expect('how ' .. what .. ' ends after the enemy has hidden', ending .. ' ' .. tostring(reason), isHome and 'done nil' or 'failed targetUnseen')
        WaitSteps(20)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainPredatorBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.An_Ally_Is_Helped()
    local own, enemies = Begin('Hero_Voodoo')
    local ally, ability = TakeOver(object:GetTeam(), 2), FindAbility(own, 'Ability_Voodoo2')

    Put(ally, At(200, 0))
    Testing.DamageEntity(ally.entityID, ally.hero:GetMaxHealth() / 2)
    Meet(enemies, { At(0, 250) })
    Testing.Refresh(own.entityID)
    WaitSteps(3)

    local isOnAlly, isOnEnemy = false, false

    for _, use in ipairs(Ask(own, ability)) do
        local _, hit = FindHit(use, ally.hero)

        isOnEnemy = isOnEnemy or use.target == enemies[1].hero

        if use.target == ally.hero then
            local health = ally.GetHealth()

            isOnAlly = true
            Expect('whether the bot expects to heal the ally', hit.healing > 0, true)
            Expect('how healing the ally ended', Play(own, use), 'done')
            WaitSteps(3)
            Expect('whether the ally is healed', ally.GetHealth() > health, true)
        end
    end

    Expect('whether the ability is offered on the ally', isOnAlly, true)
    Expect('whether the ability is offered on the enemy', isOnEnemy, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainPredatorBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.An_Ally_In_The_Area_Is_Told_But_Not_Meant()
    local own, enemies = Begin('Hero_Chronos')
    local ally, ability = TakeOver(object:GetTeam(), 2), FindAbility(own, 'Ability_Chronos4')

    -- One Enemy And One Ally Are For Somebody Else To Weigh
    Put(ally, At(400, 100))
    Testing.Refresh(ally.entityID)
    LookEast(own)
    Meet(enemies, { At(400, 0) })

    local uses, reason = Ask(own, ability)

    Expect('why there is no use on an enemy beside an ally', reason, nil)

    local use = uses[1]
    local allyChance, allyHit = FindHit(use, ally.hero)

    ExpectWithin('how likely the enemy is met', FindHit(use, enemies[1].hero), 0.8, 1)
    ExpectWithin('how likely the ally is met', allyChance, 0.8, 1)
    Expect('whether the ally is harmed', allyHit.isHarmed, true)
    Expect('whether the enemy comes first among those who are met', use.hits[1].unit == enemies[1].hero, true)

    -- Once Both Enemies Are Gone, Only The Ally Would Be Left
    Meet(enemies, { At(400, 0), At(400, -100) })

    local ending, why = Play(own, StartUse(own, ability), function(step)
        if step == 2 then
            Testing.ApplyState(enemies[1].entityID, 'State_Pet_Stealth', 5000)
            Testing.ApplyState(enemies[2].entityID, 'State_Pet_Stealth', 5000)
        end
    end)

    Expect('how a use ends when only an ally is left', ending .. ' ' .. tostring(why), 'failed targetUnseen')
    WaitSteps(10)
    Expect('whether it is still ready', ability:CanActivate(), true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainPredatorBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.A_Taunt_Is_Told_As_Such()
    local own, enemies = Begin('Hero_Frosty')
    local enemy, ability = enemies[1], FindAbility(own, 'Ability_Frosty2')

    GiveHero(enemy, 'Hero_Legionnaire')
    LearnAll(enemy)

    local taunt = enemy.Run(function() return FindAbility(enemy, 'Ability_Legionnaire1') end)

    local function StartTaunt()
        enemy.Do = function()
            enemy.bot:OrderAbility(taunt)
            enemy.Do = nil
        end
    end

    local function IsTaunted()
        local behaviour = own.hero:GetBehavior()

        return behaviour ~= nil and behaviour:IsValid() and behaviour:IsForced()
    end

    -- Before The Hero Begins
    Meet(enemies, { At(-150, 0) })
    StartTaunt()
    WaitFor('the taunt', 5, IsTaunted)
    Expect('why there is no use under a taunt', select(2, Ask(own, ability)), 'forced')

    -- While It Turns
    WaitFor('the taunt to be over', 10, function() return not IsTaunted() end)
    Put(own, arena)
    LookEast(own)
    Testing.Refresh(own.entityID)
    Meet(enemies, { At(-150, 0) })
    StartTaunt()
    WaitFor('the enemy to begin', 5, function() return enemy.hero:GetActionState() == 'Casting' end)

    local ending, reason = Play(own, StartUse(own, ability))

    -- The Taunt Silences As Well, A Step Before It Forces The Hero
    Expect('whether a use ends under a taunt because of it, and not because it ' .. ending .. ' ' .. tostring(reason), ending == 'failed' and (reason == 'forced' or reason == 'silenced'), true)

    -- One That Breaks The Taunt Can Be Used
    own, enemies = Begin('Hero_Berzerker')
    enemy = enemies[1]
    LearnAll(enemy)
    Meet(enemies, { At(-150, 0) })
    StartTaunt()
    WaitFor('the next taunt', 5, IsTaunted)

    local uses, why = Ask(own, FindAbility(own, 'Ability_Berzerker4'))

    Expect('why there is no use of what breaks a taunt', why, nil)
    Expect('how the use of what breaks a taunt ends', Play(own, uses[1]), 'done')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.An_Item_Is_Used_Like_An_Ability()
    local own, enemies = Begin('Hero_Frosty')

    -- On An Enemy, At A Place, On The Hero Itself, And With Its Last Charge, Which Takes It Away
    for _, names in ipairs({ { 'Item_Nuke', 'unit' }, { 'Item_PortalKey', 'position' }, { 'Item_Immunity', 'self' }, { 'Item_HealthPotion', 'unit' } }) do
        local itemName, way = unpack(names)

        Put(own, arena)
        Testing.ClearStates(own.entityID)
        Testing.Refresh(own.entityID)
        Meet(enemies, { At(400, 0) })

        local item, GetLoss = FindGivenItem(own, itemName), WatchHealth({ enemies[1] })

        if itemName == 'Item_HealthPotion' then
            Testing.DamageEntity(own.entityID, own.hero:GetMaxHealth() / 2)
            WaitSteps(1)
        end

        local uses, reason = Ask(own, item)

        Expect('why there is no use of ' .. itemName, reason, nil)
        Expect('how ' .. itemName .. ' is used', uses[1].way, way)
        Expect('how ' .. itemName .. ' ended', Play(own, uses[1]), 'done')
        WaitSteps(20)
        enemies[1].Do = nil

        if itemName == 'Item_Nuke' then
            local _, loss = GetLoss(enemies[1])

            ExpectWithin('how much more than foretold ' .. itemName .. ' takes', loss - uses[1].hits[1].damage, -3, 3)
        elseif itemName == 'Item_PortalKey' then
            ExpectWithin('how far from its goal the hero is after ' .. itemName, Vector3.Distance2D(own.hero:GetPosition(), uses[1].goal), 0, 60)
        elseif itemName == 'Item_Immunity' then
            Expect('whether ' .. itemName .. ' protects the hero', own.hero:IsMagicImmune(), true)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.A_Teleport_Home_Is_Followed_To_Its_End()
    local own, enemies = Begin('Hero_Frosty')
    local well = FindWell(object:GetTeam())

    for reason, Happen in pairs({ done = function() end, stunned = function() Testing.Stun(own.entityID, 500) end, channelEnded = function() object:Order(own.hero, 'Stop') end }) do
        Put(own, arena)
        Testing.Refresh(own.entityID)
        Meet(enemies, { At(600, 0) })

        local item = FindGivenItem(own, 'Item_HomecomingStone')
        local uses = Ask(own, item)

        -- It Only Goes To Buildings Of The Team, So There Is Nothing To Aim At An Enemy
        Expect('how many ways a teleport has', #uses, 1)
        ExpectWithin('how far from the well a teleport is said to end', Vector3.Distance2D(uses[1].goal, well), 0, 400)

        local arrival, lastSay
        local ending, why = Play(own, uses[1], function(step, state)
            if step == 30 then
                Happen()
            end

            if state == 'casting' then
                lastSay = HoN.GetGameTime()
            end

            arrival = arrival or Vector3.Distance2D(own.hero:GetPosition(), well) < 400 and HoN.GetGameTime()
        end)

        Expect('how a teleport ends that is ' .. reason, ending .. ' ' .. tostring(why), reason == 'done' and 'done nil' or 'failed ' .. reason)

        if reason == 'done' then
            Expect('whether the hero is at the well when the bot takes it for done', arrival ~= nil, true)
            ExpectWithin('how much later than foretold the hero arrives', arrival - uses[1].impactTime, 0, 100)
            ExpectWithin('how long after the arrival the bot takes the hero for busy', lastSay - arrival, -100, 50)
        end

        WaitSteps(20)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.The_Chance_Is_The_Share_Of_Where_Somebody_Can_Be()
    local own, enemies = Begin('Hero_Frosty')
    local shared, enemy = object.casting.shared, enemies[1].hero

    -- For How Long An Enemy That Has Noticed The Use Goes On As It Did, And For How Long It Can Leave Then
    local waitingTime, fleeingTime = 500, 1000

    for _, walks in ipairs({ false, true }) do
        Meet(enemies, { At(400, 0) })

        if walks then
            Testing.OrderMove(enemies[1].entityID, arena.x + 1100, arena.y)
            WaitSteps(10)
        end

        local now, place, course = HoN.GetGameTime(), enemy:GetPosition(), shared.GetCourse(enemy)
        local size = course.stride * fleeingTime / stepLength
        local time = now + waitingTime + fleeingTime

        Expect('whether the enemy walks', course.kind == 'walks', walks)
        Replace(course, 'freeTime', time - fleeingTime)

        -- Whoever Walks Has Got Further Until It Can Turn
        local middleX, middleY = place.x + course.stepX * waitingTime / stepLength, place.y + course.stepY * waitingTime / stepLength

        -- Returns Which Part Of The Circle That The Enemy Can Reach Is Met, By Counting Places In It
        local function Count(IsMet)
            local count, all = 0, 0

            for east = -50, 50 do
                for north = -50, 50 do
                    if east * east + north * north <= 50 * 50 then
                        all = all + 1
                        count = count + (IsMet(size * east / 50, size * north / 50) and 1 or 0)
                    end
                end
            end

            return count / all
        end

        -- Areas And Lines Smaller And Larger Than That Circle, In Its Middle And Beside It, Where The Enemy Would Be If It Walked On
        for _, reach in ipairs({ size * 0.3, size * 0.8, size * 1.5 }) do
            for _, side in ipairs({ 0, size * 0.5, size }) do
                local what = ' that reaches ' .. reach .. ' and lies ' .. side .. ' beside where an enemy can turn that can be ' .. size .. ' away from there, walking ' .. tostring(walks)

                -- Nobody Is Met More Often Because It Has Noticed Something
                local function ExpectShare(whom, share, ...)
                    local wanted = math.min(share, shared.GetChance(course, time, nil, ...))

                    ExpectWithin('how likely it is met by ' .. whom .. what, shared.GetChance(course, time, now, ...), wanted - 0.02, wanted + 0.02)
                end

                ExpectShare('an area', Count(function(east, north) return (east - side) ^ 2 + north ^ 2 <= reach * reach end), middleX + side, middleY, reach)
                ExpectShare('a line', Count(function(east) return math.abs(east - side) <= reach end), middleX + side, middleY - 3000, reach, 0, 1, 6000)
                ExpectShare('a line that ends there', Count(function(east, north) return math.abs(east - side) <= reach and north <= 0 end), middleX + side, middleY - 3000, reach, 0, 1, 3000)
            end
        end
    end

    -- Creeps Go On As They Do
    local creepID = Testing.SpawnUnit('Creep_HellbourneMelee', -1, GetEnemyTeam(), arena.x + 600, arena.y)

    Testing.Stun(creepID, 60000)
    WaitSteps(5)

    for _, unit in pairs(HoN.GetUnitsInRadius(At(600, 0), 100, creeps + alive)) do
        ExpectWithin('how likely a creep is still where it stands', shared.GetChance(shared.GetCourse(unit), HoN.GetGameTime() + 70000, nil, unit:GetPosition().x, unit:GetPosition().y, 20), 1, 1)
    end

    Testing.Delete(creepID)
end

-- Match From Its Beginning: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Heroes_Are_Met_As_Often_As_Foretold()
    local shared = object.casting.shared

    -- How Far An Area Or A Line Reaches To Each Side, And How Far Its Middle Is From Where The Hero Is Expected, As A Part Of That
    local times, reaches, sides = { 250, 500, 1000, 2000 }, { 100, 200, 400 }, { 0, 0.5, 0.8, 1.5 }
    local pending, foretold, met, counts = {}, {}, {}, {}
    local number = 0

    -- So Long That Nobody Comes To Its Ends
    local halfLength = 3000

    WaitFor('the bots to be on their lanes', 180, function() return HoN.GetMatchTime() > 60000 end)

    local ending = HoN.GetGameTime() + 300000

    local function Count(case, chance, isMet)
        foretold[case] = (foretold[case] or 0) + chance
        met[case] = (met[case] or 0) + (isMet and 1 or 0)
        counts[case] = (counts[case] or 0) + 1
    end

    -- A Brain Knows How A Hero Walks In Its Own Step Only, And Only Near Its Own Hero, So Each Bot Is Asked About That One
    for _, bot in ipairs(GetBots(object:GetTeam())) do
        local Act = bot.brain.Act

        Replace(bot.brain, 'Act', function()
            local hero, now = bot:GetHeroUnit(), HoN.GetGameTime()

            if hero ~= nil and hero:IsAlive() and now < ending and now / stepLength % 7 == 0 then
                local course = bot.casting.shared.GetCourse(hero)

                if course.kind == 'walks' or course.kind == 'stands' then
                    number = number + 1

                    for _, time in ipairs(times) do
                        table.insert(pending, { hero = hero, course = course, start = now, time = time, direction = GetDirection(number * evenTurn) })
                    end
                end
            end

            Act()
        end)
    end

    while HoN.GetGameTime() < ending do
        local now = HoN.GetGameTime()

        for index = #pending, 1, -1 do
            local item = pending[index]

            if now >= item.start + item.time then
                table.remove(pending, index)

                if item.hero:IsAlive() then
                    local position, direction = item.hero:GetPosition(), item.direction
                    local x, y = shared.Expect(item.course, now)

                    for _, reach in ipairs(reaches) do
                        for _, side in ipairs(sides) do
                            local middle = Vector3.Create(x, y) + direction * (side * reach)
                            local away = position - middle
                            local case = ' that reaches ' .. reach .. ' and lies ' .. side * reach .. ' beside the place, after ' .. item.time .. ' ms'

                            -- The Line Runs At A Right Angle To The Way From The Place To Its Middle
                            Count('hero that ' .. item.course.kind .. ' is met by an area' .. case, shared.GetChance(item.course, now, nil, middle.x, middle.y, reach), away.x * away.x + away.y * away.y <= reach * reach)
                            Count('hero that ' .. item.course.kind .. ' is met by a line' .. case, shared.GetChance(item.course, now, nil, middle.x + direction.y * halfLength, middle.y - direction.x * halfLength, reach, -direction.y, direction.x, 2 * halfLength), math.abs(away.x * direction.x + away.y * direction.y) <= reach)
                        end
                    end
                end
            end
        end

        coroutine.yield()
    end

    -- One Match Differs From Another By A Good Part Of This, Which Is Less Where Hardly Anybody Is Met, Or Nearly Everybody
    for case, count in pairs(counts) do
        local chance = foretold[case] / count
        local limit = 0.05 + 0.4 * math.min(chance, 1 - chance)

        ExpectWithin('how much more often than foretold, which is ' .. chance .. ', a ' .. case, met[case] / count - chance, -limit, limit)
    end
end
