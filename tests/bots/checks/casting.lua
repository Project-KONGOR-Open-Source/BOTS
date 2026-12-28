-- Checks Of How The Brain Uses Abilities: Where It Aims, Whom It Meets, How It Gives The Order, And How A Use Ends

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, ClearMap, GetBots = checking.Expect, checking.WaitFor, checking.Replace, checking.ClearMap, checking.GetBots

-- What "HoN.GetUnitsInRadius" Is Asked For
local buildings, heroes, alive = 0x02, 0x04, 0x20

local stepLength = object.attack.stepLength

-- Even Ground Without Trees, Away From The Lanes And From The Camps Of The Jungle, With Room To The East
local arena = Vector3.Create(11100, 6200)

-- The Highest Level At Which Every Ability Can Be Learned To The End
local heroLevel = 25

-- For How Long A Use Is Watched At Most, In Seconds
local longestUse = 20

-- A Turn By This Angle, Again And Again, Spreads Directions Evenly Over A Circle, In Degrees
local evenTurn = 137.5

local function GetEnemyTeam()
    return object:GetTeam() == HoN.GetLegionTeam() and HoN.GetHellbourneTeam() or HoN.GetLegionTeam()
end

-- Returns A Place So Far East And North Of The Arena
local function At(east, north)
    return Vector3.Create(arena.x + east, arena.y + north)
end

local function GetDirection(angle)
    return Vector3.Create(math.cos(math.rad(angle)), math.sin(math.rad(angle)))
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
        side.hero, side.entityID = bot:GetHeroUnit(), Testing.GetPlayerHeroIndex(bot:GetPlayerID())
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

-- Gives A Bot Another Hero In The Place Of The One That It Has, With Everything Learned
local function GiveHero(side, heroName)
    if side.hero:GetTypeName() ~= heroName then
        local playerID, formerID = side.bot:GetPlayerID(), side.entityID

        Testing.SetPlayerHero(playerID, Testing.SpawnUnit(heroName, playerID, side.team, arena.x, arena.y))
        coroutine.yield()
        Testing.Delete(formerID)
        coroutine.yield()
        side.Refresh()
        Testing.RespawnHero(side.entityID)
        coroutine.yield()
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

-- Leaves The Arena To The Bot's Hero, Which Is Given To It, And Sends All Enemies Home
local function Begin(heroName)
    ClearMap()

    local own, enemies = TakeOver(object:GetTeam()), {}

    for index in ipairs(GetBots(GetEnemyTeam())) do
        enemies[index] = TakeOver(GetEnemyTeam(), index)
        Put(enemies[index], FindWell(GetEnemyTeam()))
        Testing.ClearStates(enemies[index].entityID)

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

-- Has The Bot Carry Out A Use To Its End, And Returns How It Ended, Why, And How Many Steps The Hero Took; "EachStep" Gets The Number Of The Step, From The Order On, And What "Cast" Has Said In It
local function Play(own, use, EachStep)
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

    -- With No Order, It Would Attack Whoever Is Near
    object:Order(own.hero, 'Hold')

    return ending, reason, step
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

-- Follows The Health Of Some Heroes, And Returns When One Of Them First Lost Any, And How Much, Which It Can Have Got Back By Now
local function WatchHealth(sides)
    local former, times, losses = {}, {}, {}

    for _, side in ipairs(sides) do
        former[side] = side.GetHealth()
        side.Do = function()
            local health = side.GetHealth()

            if times[side] == nil and health < former[side] then
                times[side], losses[side] = HoN.GetGameTime(), former[side] - health
            end

            former[side] = health
        end
    end

    return function(side)
        return times[side], losses[side]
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

-- One Ability For Each Way In Which An Order Can Be Given, With Its Hero; The First One Is The Hero That The Match Begins With, Because An Attack Has No Cooldown, And Only Such A Hero Gets The Events That Tell Of Its Effect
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

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainArachnaBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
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
        Testing.GiveItem(enemy.entityID, 'Item_ManaBurn2')
        WaitSteps(3)

        enemy.Run(function()
            for _, item in pairs(enemy.hero:GetInventory()) do
                if item:GetTypeName() == 'Item_ManaBurn2' and item:CanActivate() then
                    enemy.bot:OrderItem(item)
                end
            end
        end)

        local units = WaitFor('the copies', 5, function()
            local found = FindLookalikes(enemy)

            return #found == 3 and found
        end)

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
    end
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
