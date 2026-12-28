-- Checks Of What The Brain Works Out About Attacks: When They Land, And How Much They Take

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, ClearMap, GetBots, ReloadScripts = checking.Expect, checking.WaitFor, checking.Replace, checking.ClearMap, checking.GetBots, checking.ReloadScripts

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, buildings, heroes, gadgets, alive = 0x01, 0x02, 0x04, 0x10, 0x20

-- How Far The Time Of A Hit May Be Off, Which Is Two Steps Of The Match Server For A Hero On Its Way And None For A Unit That Stands, And In Which Part Of The Cases It Has To Be That Close
local walkingTolerance, standingTolerance = 100, 0
local closeShare = 0.95

-- Every Hit In These Checks Takes More Than This, And No Unit Heals As Much In One Step
local smallestHit = 5

-- What Units Heal In The Step Of A Hit Makes It Look Smaller
local healing = 0.1

-- The Checks Replace It
local GetDefinition = HoN.GetDefinition

-- Even Ground Away From The Lanes And From The Camps Of The Jungle, With Room To The East, Where Nobody Disturbs A Duel
local arena = Vector3.Create(11700, 6300)
local east, north = Vector3.Create(1, 0), Vector3.Create(0, 1)

local function GetEnemyTeam()
    return object:GetTeam() == HoN.GetLegionTeam() and HoN.GetHellbourneTeam() or HoN.GetLegionTeam()
end

local function GetCreepName(team, kind)
    return (team == HoN.GetLegionTeam() and 'Creep_Legion' or 'Creep_Hellbourne') .. kind
end

-- Returns The Hero, Which Does Only What The Check Orders From Now On, And The Number By Which "Testing" Knows It
local function TakeHero()
    local hero = WaitFor('the hero', 30, function() return object:GetHeroUnit() end)
    local heroID = Testing.GetPlayerHeroIndex(object:GetPlayerID())

    Replace(object.brain, 'Act', function() end)

    -- An Earlier Check Can Have Stunned The Hero For Longer Than It Lasted
    Testing.Kill(heroID)
    coroutine.yield()
    Testing.RespawnHero(heroID)

    -- It Can Also Have Taught The Hero Something; One That Forgets While It Is Dead Comes Back Hurt
    Testing.ResetExperience(heroID)
    coroutine.yield()

    return hero, heroID
end

-- Sends The Hero Where It Does Not Join In A Duel
local function SendHeroHome(heroID)
    local home = object.map.GetLanePosition('middle', 0)

    Testing.SetPosition(heroID, home.x, home.y)
end

-- Returns A Tower Of The Enemy Of This Level On A Side Lane, Where No Enemy Hero Comes, Since The Only One Goes To The Middle
local function FindTower(level)
    local map = object.map

    for _, building in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, buildings + alive)) do
        if building:IsTower() and building:GetTeam() == GetEnemyTeam() and building:GetLevel() == level then
            local inMiddle = map.GetLanePosition('middle', map.GetLaneDistance('middle', building:GetPosition()))

            if Vector3.Distance2D(inMiddle, building:GetPosition()) > 1500 then
                return building
            end
        end
    end
end

-- Puts A Unit Where It Stays, And Returns It Once The Bot Sees It, With The Number By Which "Testing" Knows It
local function SpawnUnit(team, typeName, position)
    local entityID = Testing.SpawnUnit(typeName, -1, team, position.x, position.y)

    -- A Hero That Nobody Plays Comes To Life Only When It Is Told To, And Then At Its Base
    if typeName:find('Hero_', 1, true) then
        coroutine.yield()
        Testing.RespawnHero(entityID)
        Testing.SetPosition(entityID, position.x, position.y)
    end

    Testing.OrderHold(entityID)

    local unit = WaitFor('"' .. typeName .. '" to come into sight', 5, function()
        for _, unit in pairs(HoN.GetUnitsInRadius(position, 50, units + heroes + gadgets + alive)) do
            if unit:GetTypeName() == typeName then
                return unit
            end
        end
    end)

    return unit, entityID
end

local function SpawnCreep(team, kind, position)
    return SpawnUnit(team, GetCreepName(team, kind), position)
end

-- Deletes Units That "Testing" Has Put There, And Waits Until They Are Gone
local function Delete(...)
    for _, entityID in ipairs { ... } do
        Testing.Delete(entityID)
    end

    coroutine.yield()
    coroutine.yield()
end

-- Returns When The Next Hit On A Unit Lands, And How Much It Takes; The Function Is Called In Each Step Up To That
local function WaitForHit(target, Watch)
    local health, time

    local lost = WaitFor('a hit', 15, function()
        local lost = health ~= nil and health - target:GetHealth() or 0

        if lost > smallestHit then
            return lost
        end

        -- A Bot Thinks Before The Units Act, So It Sees In One Step What Has Happened In The One Before
        health, time = target:GetHealth(), HoN.GetGameTime()

        if Watch ~= nil then
            Watch()
        end
    end)

    return time, lost
end

local function CountProjectiles(unit)
    local count = 0

    for _, projectile in pairs(HoN.GetProjectiles(unit:GetPosition(), 3000)) do
        if projectile.source == unit then
            count = count + 1
        end
    end

    return count
end

local function ExpectSmallErrors(who, errors, tolerance)
    local closeCount = 0

    for _, difference in ipairs(errors) do
        if math.abs(difference) <= tolerance then
            closeCount = closeCount + 1
        end
    end

    if closeCount < #errors * closeShare then
        error('only ' .. closeCount .. ' of ' .. #errors .. ' hits of ' .. who .. ' landed when they should, and these are the errors in milliseconds: ' .. table.concat(errors, ', '), 2)
    end
end

local function ExpectBetween(what, value, lowest, highest)
    if value < lowest - healing or value > highest + healing then
        error(what .. ': expected ' .. lowest .. ' to ' .. highest .. ', got ' .. value, 2)
    end
end

-- Lets A Unit That Stands Strike Another One Time After Time, Expects Each Hit When It Was Worked Out In All The Steps Before It, And Returns The Hits
local function ExpectHitsInTime(who, attacker, target, targetID, hitCount)
    local hits, answers, errors = {}, {}, {}

    -- What An Enemy Has Struck Out Of Sight, Nobody Tells The Bot, So It Can Seem Ready When It Is Not, And Its First Projectile May Have Left Before The Bot Saw It
    WaitForHit(target)
    WaitForHit(target)
    Testing.Refresh(targetID)

    while #hits < hitCount do
        local hit = {}

        hit.time, hit.lost = WaitForHit(target, function()
            hit.lowest, hit.highest = object.attack.GetDamage(attacker, target)

            -- While A Projectile Flies, The Swing After It Is Worked Out
            table.insert(answers, { time = object.attack.GetLandingTime(attacker, target), hitNumber = #hits + CountProjectiles(attacker) + 1 })
        end)

        table.insert(hits, hit)
        Testing.Refresh(targetID)
    end

    -- The Last Answers Can Be About A Hit That Nobody Has Waited For
    for _, answer in ipairs(answers) do
        if hits[answer.hitNumber] ~= nil then
            table.insert(errors, hits[answer.hitNumber].time - answer.time)
        end
    end

    Expect('whether the hits of ' .. who .. ' were worked out in time', #errors > hitCount, true)
    ExpectSmallErrors(who, errors, standingTolerance)

    return hits
end

-- Expects The Hits Of A Unit That Stands When They Were Worked Out, And As Hard
local function CheckHits(who, attacker, target, targetID, hitCount)
    for _, hit in ipairs(ExpectHitsInTime(who, attacker, target, targetID, hitCount)) do
        ExpectBetween('what a hit of ' .. who .. ' takes', hit.lost, hit.lowest, hit.highest)
    end
end

-- Has The Brain Read All Definitions Again, With That Of One Unit Or Projectile Changed By A Function, And Returns A Function That Tells How Often That One Was Read
local function ChangeDefinition(typeName, Change)
    local readingCount = 0

    Replace(HoN.GetTeamBotBrain(), 'readings', {})
    Replace(HoN, 'GetDefinition', function(name)
        if name ~= typeName then
            return GetDefinition(name)
        end

        readingCount = readingCount + 1

        return Change(GetDefinition(name))
    end)

    return function() return readingCount end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainMagmusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainFlintBeastwoodBot@5 bots2:BrainGlaciusBot@5
function checks.Swing_Lands_When_Worked_Out()
    local hero, heroID = TakeHero()

    ClearMap()
    Testing.SetPosition(heroID, arena.x + 600, arena.y)

    local creep, creepID = SpawnCreep(GetEnemyTeam(), 'Melee', arena)
    local reach = hero:GetAttackRange() + (hero:GetBoundsRadius() + creep:GetBoundsRadius()) * math.sqrt(2)
    local distances = { reach / 2, reach + 100, reach + 300 }
    local errors = {}

    for swing = 1, 60 do
        local place = arena + east * distances[swing % #distances + 1]

        Testing.KillNeutrals()

        -- Walks Another Way Each Time, So That The Hero Looks Away From The Creep By Another Angle, And Another While, So That More Or Less Of The Time Until The Next Swing Is Left
        object:OrderPosition(hero, 'Move', hero:GetPosition() + Vector3.Create(math.cos(swing * 2.4), math.sin(swing * 2.4)) * 1000)

        for _ = 1, 5 + swing % 4 * 10 do
            coroutine.yield()
        end

        Testing.Refresh(heroID)
        Testing.Refresh(creepID)
        Testing.SetPosition(heroID, place.x, place.y)

        -- On Its Walk, The Hero May Have Lost Sight Of The Creep
        WaitFor('the hero to see the creep again', 1, function() return creep:GetPosition() ~= nil end)

        local expectedTime = object.attack.GetLandingTime(hero, creep)

        object:OrderEntity(hero, 'Attack', creep)
        table.insert(errors, WaitForHit(creep) - expectedTime)
    end

    Delete(creepID)
    ExpectSmallErrors('the hero', errors, walkingTolerance)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainMagmusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Swing_In_Progress_Goes_On_Only_For_The_Same_Target()
    local hero, heroID = TakeHero()

    ClearMap()
    Testing.SetPosition(heroID, arena.x, arena.y)

    local first, firstID = SpawnCreep(GetEnemyTeam(), 'Melee', arena + east * 100)
    local second, secondID = SpawnCreep(GetEnemyTeam(), 'Melee', arena - east * 100)
    local errors = {}

    for swing = 1, 20 do
        local target = swing % 2 == 0 and first or second

        Testing.KillNeutrals()
        object:OrderEntity(hero, 'Attack', first)
        WaitFor('the swing', 5, function() return hero:GetAttackTiming().impactTime ~= nil end)

        for _ = 1, swing % 5 do
            coroutine.yield()
        end

        local expectedTime = object.attack.GetLandingTime(hero, target)

        object:OrderEntity(hero, 'Attack', target)
        table.insert(errors, WaitForHit(target) - expectedTime)
        Testing.Refresh(firstID)
        Testing.Refresh(secondID)
        object:Order(hero, 'Stop')
        coroutine.yield()
    end

    Delete(firstID, secondID)
    ExpectSmallErrors('the hero', errors, walkingTolerance)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainMagmusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainFlintBeastwoodBot@5 bots2:BrainGlaciusBot@5
function checks.Damage_Lies_Between_Lowest_And_Highest()
    local hero, heroID = TakeHero()

    ClearMap()
    Testing.SetPosition(heroID, arena.x + 100, arena.y)

    for _, kind in ipairs { 'Melee', 'Ranged', 'Siege' } do
        local creep, creepID = SpawnCreep(GetEnemyTeam(), kind, arena)

        object:OrderEntity(hero, 'Attack', creep)

        for _ = 1, 10 do
            local lowest, highest = object.attack.GetDamage(hero, creep)
            local _, lost = WaitForHit(creep)

            ExpectBetween('what the hero takes from a creep', lost, lowest, highest)
            Testing.Refresh(creepID)
        end

        Delete(creepID)
    end
end

-- The Creeps Of Both Teams Are Not Quite The Same
function checks.Hits_Of_Creeps_Are_Worked_Out()
    local _, heroID = TakeHero()

    ClearMap()
    SendHeroHome(heroID)

    for kind, distance in pairs { Melee = 100, Ranged = 400, Siege = 600 } do
        for _, team in ipairs { object:GetTeam(), GetEnemyTeam() } do
            local attacker, attackerID, target, targetID

            Testing.KillNeutrals()

            -- The Own Creep Comes First, Since The Bot Sees The Other One Through It
            if team == object:GetTeam() then
                attacker, attackerID = SpawnCreep(team, kind, arena + east * distance)
                target, targetID = SpawnCreep(GetEnemyTeam(), 'Melee', arena)
            else
                target, targetID = SpawnCreep(object:GetTeam(), 'Melee', arena)
                attacker, attackerID = SpawnCreep(team, kind, arena + east * distance)
            end

            Testing.OrderAttack(attackerID, targetID)
            CheckHits(attacker:GetTypeName(), attacker, target, targetID, 6)
            Delete(attackerID, targetID)
        end
    end
end

-- A Tower Ignores A Part Of The Armour, And Strikes Heroes Harder The Longer The Match Lasts
function checks.Hits_Of_Towers_Are_Worked_Out()
    local hero, heroID = TakeHero()

    ClearMap()

    for level = 1, 2 do
        local tower = FindTower(level)

        SendHeroHome(heroID)

        local place = tower:GetPosition() + Vector3.Normalize(arena - tower:GetPosition()) * 410

        local creep, creepID = SpawnCreep(object:GetTeam(), 'Melee', place)

        CheckHits('a tower of level ' .. level .. ' on a creep', tower, creep, creepID, 4)
        Delete(creepID)

        -- The Tower Finds A Hero That Was Put Somewhere Only Once It Has Walked
        Testing.SetPosition(heroID, place.x + 50, place.y)
        object:OrderPosition(hero, 'Move', place)
        CheckHits('a tower of level ' .. level .. ' on a hero', tower, hero, heroID, 4)
    end

    SendHeroHome(heroID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Team_Reads_A_Definition_Once_For_All_Its_Bots()
    local hero = TakeHero()
    local GetDefinition = HoN.GetDefinition
    local readingCount = 0

    Replace(HoN, 'GetDefinition', function(typeName)
        readingCount = readingCount + 1

        return GetDefinition(typeName)
    end)

    for _, bot in ipairs(GetBots(object:GetTeam())) do
        Expect('the speed of the projectile that ' .. bot:GetName() .. ' knows', bot.attack.GetProjectileSpeed(hero), hero:GetAttackProjectileSpeed())
    end

    -- That Of The Hero, And That Of Its Projectile
    Expect('whether no definition was read twice', readingCount <= 2, true)
end

-- The Brain Reads The Script Of A Tower, Which Can Change With The Game
function checks.Script_Of_A_Tower_Is_Worked_Out_Or_Refused()
    local hero, heroID = TakeHero()
    local tower = FindTower(2)
    local towerType = tower:GetTypeName()
    local place = tower:GetPosition() + Vector3.Normalize(arena - tower:GetPosition()) * 1000

    local function FindNode(node, name)
        for _, child in ipairs(node.children) do
            local found = child.name == name and child or FindNode(child, name)

            if found ~= nil then
                return found
            end
        end
    end

    -- Returns What A Hit On The Hero Takes When An Action In The Script Has These Attributes
    local function GetDamageWith(event, action, attributes)
        ChangeDefinition(towerType, function(definition)
            FindNode(FindNode(definition, event), action).attributes = attributes

            return definition
        end)

        return (object.attack.GetDamage(tower, hero))
    end

    local function GetDamageWithBonus(attributes)
        return GetDamageWith('onattackpreimpact', 'bonusdamageadd', attributes)
    end

    local function GetDamageWithPiercing(attributes)
        attributes.name = 'damage_armorpiercepercent'

        return GetDamageWith('onattackingdamageevent', 'setvalue', attributes)
    end

    Testing.SetPosition(heroID, place.x, place.y)
    WaitFor('the hero to see the tower', 5, function() return object.attack.GetDamage(tower, hero) ~= nil end)

    local plainDamage = object.attack.GetDamage(tower, hero)

    Expect('whether a higher bonus takes more', GetDamageWithBonus({ a = '30', b = '0', op = 'add' }) > GetDamageWithBonus({ a = '20', b = '0', op = 'add' }), true)
    Expect('a bonus for each level', GetDamageWithBonus({ a = '20,30,40', b = '0', op = 'add' }), GetDamageWithBonus({ a = '30', b = '0', op = 'add' }))
    Expect('a bonus without an operation', GetDamageWithBonus({ a = '30' }), GetDamageWithBonus({ a = '30', b = '0', op = 'add' }))
    Expect('a bonus with an unknown operation', GetDamageWithBonus({ a = '30', b = '1', op = 'pow' }), nil)
    Expect('a bonus with an unknown variable', GetDamageWithBonus({ a = 'stack', b = '1', op = 'add' }), nil)
    Expect('a share of the armour for each level', GetDamageWithPiercing({ a = '0', b = '0.2,0.35,0.5', op = 'add' }), GetDamageWithPiercing({ a = '0', b = '0.35', op = 'add' }))
    Expect('a share of the armour without an operation', GetDamageWithPiercing({ a = '0.35' }), GetDamageWithPiercing({ a = '0', b = '0.35', op = 'add' }))
    Expect('a share of the armour with an unknown operation', GetDamageWithPiercing({ a = '0', b = '0.35', op = 'pow' }), nil)

    -- Creeps Have Such An Action, Which Changes No Damage, But Leaves Another Result Than The Action Before It
    local function GetDamageWithActionAt(position)
        ChangeDefinition(towerType, function(definition)
            table.insert(FindNode(definition, 'cantarget').children, position, { name = 'setvalue', attributes = { name = 'combat_truestrike', a = '1' }, children = {} })

            return definition
        end)

        return (object.attack.GetDamage(tower, hero))
    end

    Expect('the damage with an action that does not matter', GetDamageWithActionAt(1), plainDamage)
    Expect('the damage with an action right before the one that uses a result', GetDamageWithActionAt(3), nil)

    SendHeroHome(heroID)
end

function checks.Ward_Strikes_Only_Within_Its_Reach()
    local _, heroID = TakeHero()

    ClearMap()
    SendHeroHome(heroID)

    local ward, wardID = SpawnUnit(object:GetTeam(), 'Gadget_PollywogPriestWard', arena)
    local near, nearID = SpawnCreep(GetEnemyTeam(), 'Melee', arena + east * 400)
    local far, farID = SpawnCreep(GetEnemyTeam(), 'Melee', arena + east * 900)

    Testing.OrderAttack(wardID, nearID)
    ExpectHitsInTime('a ward', ward, near, nearID, 3)
    Expect('when a ward would hit what is out of its reach', object.attack.GetLandingTime(ward, far), nil)
    Delete(wardID, nearID, farID)
end

-- By Their Definitions, Neither Can Turn, But A Modifier Lets The Hero Do So While It Rides
function checks.Only_What_Turns_Takes_Time_For_It()
    local _, heroID = TakeHero()

    ClearMap()
    SendHeroHome(heroID)

    -- It Looks North When It Is Put There, And Goes On Doing So While It Strikes What Is Behind It, But It Does Not Last Long
    local turret, turretID = SpawnUnit(object:GetTeam(), 'Pet_Engineer_Ability4', arena + north * 300)
    local creep, creepID = SpawnCreep(GetEnemyTeam(), 'Melee', arena)

    Testing.OrderAttack(turretID, creepID)
    ExpectHitsInTime('a turret', turret, creep, creepID, 2)
    Delete(turretID)

    local rider, riderID = SpawnUnit(object:GetTeam(), 'Hero_Nitro', arena + east * 300)

    for _, name in ipairs { 'a hero that rides', 'the same hero on foot' } do
        local errors = {}

        for _ = 1, 3 do
            -- Walks Until It Looks Away From The Creep
            Testing.OrderMove(riderID, arena.x + 1200, arena.y)

            for _ = 1, 45 do
                coroutine.yield()
            end

            Testing.Refresh(creepID)
            Testing.SetPosition(riderID, arena.x + 300, arena.y)

            local expectedTime = object.attack.GetLandingTime(rider, creep)

            Testing.OrderAttack(riderID, creepID)
            table.insert(errors, WaitForHit(creep) - expectedTime)
        end

        ExpectSmallErrors(name, errors, standingTolerance)
        Testing.ClearActiveModifier(riderID)
        coroutine.yield()
    end

    Delete(riderID, creepID)
end

-- The Projectile Of This Unit Starts Far In Front Of It
function checks.Projectile_Flies_Back_To_A_Target_That_Is_Closer_Than_Its_Start()
    local _, heroID = TakeHero()

    ClearMap()
    SendHeroHome(heroID)

    local attacker, attackerID = SpawnUnit(object:GetTeam(), 'Neutral_AntloreKing', arena + east * 20)
    local creep, creepID = SpawnCreep(GetEnemyTeam(), 'Melee', arena)

    Testing.OrderAttack(attackerID, creepID)
    ExpectHitsInTime('a unit right beside its target', attacker, creep, creepID, 3)
    Delete(attackerID, creepID)
end

function checks.Attacks_Are_Worked_Out_Whatever_The_Team_Brain_Has_Read()
    local hero, heroID = TakeHero()

    ClearMap()
    Testing.SetPosition(heroID, arena.x + 600, arena.y)

    local creep, creepID = SpawnCreep(GetEnemyTeam(), 'Melee', arena)
    local expectedTime, expectedSpeed = object.attack.GetLandingTime(hero, creep), object.attack.GetProjectileSpeed(hero)
    local expectedLowest, expectedHighest = object.attack.GetDamage(hero, creep)

    local function ExpectTheSame(situation, attack)
        local lowest, highest = attack.GetDamage(hero, creep)

        Expect('the speed of the projectile ' .. situation, attack.GetProjectileSpeed(hero), expectedSpeed)
        Expect('the lowest damage ' .. situation, lowest, expectedLowest)
        Expect('the highest damage ' .. situation, highest, expectedHighest)
    end

    local GetTeamBotBrain = HoN.GetTeamBotBrain

    for situation, teamBrain in pairs { ['without a team brain'] = false, ['while the team brain has not read its scripts'] = {}, ['when the team brain has just read its scripts'] = { readings = {} } } do
        Replace(HoN, 'GetTeamBotBrain', function() return teamBrain or nil end)
        ExpectTheSame(situation, object.attack)
        Expect('when the hero would hit ' .. situation, object.attack.GetLandingTime(hero, creep), expectedTime)
    end

    Replace(HoN, 'GetTeamBotBrain', GetTeamBotBrain)
    ReloadScripts()
    ExpectTheSame('after a reload', GetBots(hero:GetTeam())[1].attack)
    Delete(creepID)
end

function checks.What_Cannot_Be_Read_Is_Not_Read_Again()
    local attack = object.attack
    local hero, heroID = TakeHero()

    ClearMap()
    Testing.SetPosition(heroID, arena.x + 600, arena.y)

    local creep, creepID = SpawnCreep(GetEnemyTeam(), 'Melee', arena)
    local projectile = GetDefinition(hero:GetTypeName()).attributes.attackprojectile

    local function ExpectNothing(what, GetReadingCount)
        for _ = 1, 3 do
            Expect('the speed of a projectile ' .. what, attack.GetProjectileSpeed(hero), nil)
            Expect('when a unit hits ' .. what, attack.GetLandingTime(hero, creep), nil)
        end

        Expect('how often a definition was read ' .. what, GetReadingCount(), 1)
    end

    ExpectNothing('without its definition', ChangeDefinition(projectile, function() return nil end))

    ExpectNothing('with a speed for each level', ChangeDefinition(projectile, function(definition)
        definition.attributes.speed = '1000,1100'

        return definition
    end))

    ExpectNothing('without the definition of the unit', ChangeDefinition(hero:GetTypeName(), function() return nil end))
    Expect('what a unit without its definition takes', attack.GetDamage(hero, creep), nil)

    Delete(creepID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainMagmusBot@5 bots2:BrainGlaciusBot@5
function checks.Melee_Unit_Has_No_Projectile()
    Expect('the speed of the projectile', object.attack.GetProjectileSpeed(TakeHero()), nil)
end

function checks.Nothing_Is_Worked_Out_That_A_Bot_Cannot_Know()
    local attack = object.attack
    local hero, heroID = TakeHero()
    local tower, peacefulBuilding

    ClearMap()
    Testing.SetPosition(heroID, arena.x + 600, arena.y)

    local creep, creepID = SpawnCreep(GetEnemyTeam(), 'Ranged', arena)

    for _, building in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, buildings + alive)) do
        if building:GetTeam() == object:GetTeam() then
            if building:IsTower() then
                tower = building
            elseif not building:GetCanAttack() then
                peacefulBuilding = building
            end
        end
    end

    Expect('when the hero would hit', attack.GetLandingTime(hero, creep) ~= nil, true)
    Expect('when a tower would hit what is out of its reach', attack.GetLandingTime(tower, creep), nil)
    Expect('when a unit without an attack would hit', attack.GetLandingTime(peacefulBuilding, creep), nil)
    Expect('what a unit without an attack would take', attack.GetDamage(peacefulBuilding, creep), nil)

    Testing.Stun(heroID, 1000)
    WaitFor('the hero to be stunned', 1, function() return hero:IsStunned() end)
    Expect('when a stunned hero would hit', attack.GetLandingTime(hero, creep), nil)

    SendHeroHome(heroID)
    WaitFor('the creep to go out of sight', 5, function() return creep:GetPosition() == nil end)
    Expect('when the hero would hit what it does not see', attack.GetLandingTime(hero, creep), nil)
    Expect('when a creep that nobody sees would hit', attack.GetLandingTime(creep, hero), nil)
    Expect('the speed of the projectile of a creep that nobody sees', attack.GetProjectileSpeed(creep), nil)
    Expect('what a creep that nobody sees would take', attack.GetDamage(creep, hero), nil)
    Expect('what the hero would take from a creep that nobody sees', attack.GetDamage(hero, creep), nil)

    Delete(creepID)
end
