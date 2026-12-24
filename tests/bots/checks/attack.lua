-- Checks Of What The Brain Works Out About Attacks: When They Land, And How Much They Take

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, GetBots = checking.Expect, checking.WaitFor, checking.Replace, checking.GetBots

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, buildings, alive = 0x01, 0x02, 0x20

-- How Far The Time Of A Hit May Be Off, Which Is Two Steps Of The Match Server, And In Which Part Of The Cases It Has To Be That Close
local tolerance = 100
local closeShare = 0.95

-- Every Hit In These Checks Takes More Than This, And No Unit Heals As Much In One Step
local smallestHit = 5

-- What Units Heal In The Step Of A Hit Makes It Look Smaller
local healing = 0.1

-- Even Ground Away From The Lanes, With Room To The East, Where Nobody Disturbs A Duel
local arena = Vector3.Create(9600, 3500)
local east = Vector3.Create(1, 0)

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

    if not hero:IsAlive() then
        Testing.RespawnHero(heroID)
        coroutine.yield()
    end

    return hero, heroID
end

-- Sends The Hero Where It Does Not Join In A Duel
local function SendHeroHome(heroID)
    local home = object.map.GetLanePosition('middle', 0)

    Testing.SetPosition(heroID, home.x, home.y)
end

-- Puts A Creep Where It Stays, And Returns It Once The Bot Sees It, With The Number By Which "Testing" Knows It
local function SpawnCreep(team, kind, position)
    local entityID = Testing.SpawnUnit(GetCreepName(team, kind), -1, team, position.x, position.y)

    Testing.OrderHold(entityID)

    local creep = WaitFor('the creep to come into sight', 5, function()
        for _, unit in pairs(HoN.GetUnitsInRadius(position, 50, units + alive)) do
            if unit:GetTypeName() == GetCreepName(team, kind) then
                return unit
            end
        end
    end)

    return creep, entityID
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

local function ExpectSmallErrors(who, errors)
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

-- Lets A Unit Strike Another One Time After Time, And Compares What Happens With What Is Worked Out In Each Step
local function CheckHits(who, attacker, target, targetID, hitCount)
    local times, expectedTimes, errors = {}, {}, {}

    -- What An Enemy Has Struck Out Of Sight, Nobody Tells The Bot, So It Can Seem Ready When It Is Not
    WaitForHit(target)
    Testing.Refresh(targetID)

    while #times < hitCount do
        local lowest, highest

        local time, lost = WaitForHit(target, function()
            lowest, highest = object.attack.GetDamage(attacker, target)
            table.insert(expectedTimes, object.attack.GetLandingTime(attacker, target))
        end)

        ExpectBetween('what a hit of ' .. who .. ' takes', lost, lowest, highest)
        table.insert(times, time)
        Testing.Refresh(targetID)
    end

    -- While One Projectile Flies, The Next Swing Is Worked Out, So Each Answer Belongs To The Hit That Is Closest To It, And The Last Ones Belong To A Hit That Nobody Has Waited For
    for _, expectedTime in ipairs(expectedTimes) do
        if expectedTime <= times[#times] + tolerance then
            local closest = math.huge

            for _, time in ipairs(times) do
                if math.abs(time - expectedTime) < math.abs(closest) then
                    closest = time - expectedTime
                end
            end

            table.insert(errors, closest)
        end
    end

    Expect('whether the hits of ' .. who .. ' were worked out in time', #errors > hitCount, true)
    ExpectSmallErrors(who, errors)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainMagmusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainFlintBeastwoodBot@5 bots2:BrainGlaciusBot@5
function checks.Swing_Lands_When_Worked_Out()
    local hero, heroID = TakeHero()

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

        local expectedTime = object.attack.GetLandingTime(hero, creep)

        object:OrderEntity(hero, 'Attack', creep)
        table.insert(errors, WaitForHit(creep) - expectedTime)
    end

    Delete(creepID)
    ExpectSmallErrors('the hero', errors)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainMagmusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Swing_In_Progress_Goes_On_Only_For_The_Same_Target()
    local hero, heroID = TakeHero()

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
    ExpectSmallErrors('the hero', errors)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainMagmusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainFlintBeastwoodBot@5 bots2:BrainGlaciusBot@5
function checks.Damage_Lies_Between_Lowest_And_Highest()
    local hero, heroID = TakeHero()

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

    for level = 1, 2 do
        local tower

        SendHeroHome(heroID)

        for _, building in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, buildings + alive)) do
            if building:IsTower() and building:GetTeam() == GetEnemyTeam() and building:GetLevel() == level then
                tower = building
            end
        end

        local place = tower:GetPosition() + Vector3.Normalize(arena - tower:GetPosition()) * 400

        -- The Creeps Of The Lane Would Disturb The Duels
        Testing.KillCreeps()

        local creep, creepID = SpawnCreep(object:GetTeam(), 'Melee', place)

        CheckHits('a tower of level ' .. level .. ' on a creep', tower, creep, creepID, 4)
        Delete(creepID)
        Testing.KillCreeps()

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

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainMagmusBot@5 bots2:BrainGlaciusBot@5
function checks.Melee_Unit_Has_No_Projectile()
    Expect('the speed of the projectile', object.attack.GetProjectileSpeed(TakeHero()), nil)
end

function checks.Nothing_Is_Worked_Out_That_A_Bot_Cannot_Know()
    local attack = object.attack
    local hero, heroID = TakeHero()
    local tower, peacefulBuilding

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
