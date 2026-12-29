-- Checks Of What The Brain Forecasts About The Creeps Around A Hero

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, ReplaceSetting, ClearMap, ResetHeroes = checking.Expect, checking.WaitFor, checking.Replace, checking.ReplaceSetting, checking.ClearMap, checking.ResetHeroes
local SpawnCreep, GetBots, GetEnemyTeam, GetHeroID, arena = checking.SpawnCreep, checking.GetBots, checking.GetEnemyTeam, checking.GetHeroID, checking.arena

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, buildings, alive = 0x01, 0x02, 0x20

-- What Rounding Alone May Change In The Health Of A Creep
local rounding = 0.5

-- How Far The Middle Of A Forecast May Be Off On Average, Three Seconds Ahead, As A Share Of An Average Hit
local largestError = 0.35

local east = Vector3.Create(1, 0)

-- A Place In The River, And One On The Hill Beside It Within The Reach Of A Hero That Shoots
local riverbed, hillEdge, hilltop = Vector3.Create(3900, 10900), Vector3.Create(3900, 11210), Vector3.Create(3900, 11420)

-- Puts The Hero Of A Bot Beside The Place Where The Creeps Of A Lane Meet, Near Enough To Forecast Them, And Too Far Away To Disturb Them
local function PutBesideLane(bot, lane)
    local meeting = bot.map.GetCreepMeeting(lane)

    if meeting == nil then
        return
    end

    local distance = bot.map.GetLaneDistance(lane, meeting)
    local direction = Vector3.Normalize(bot.map.GetLanePosition(lane, distance + 100) - bot.map.GetLanePosition(lane, distance - 100))

    Testing.SetPosition(GetHeroID(bot), meeting.x - direction.y * 1300, meeting.y + direction.x * 1300)
end

local function PutHero(bot, position)
    Testing.SetPosition(GetHeroID(bot), position.x, position.y)
end

local function WaitForEnemyHero()
    return WaitFor('the enemy hero to come into sight', 5, function()
        for _, hero in pairs(HoN.GetHeroes(GetEnemyTeam())) do
            if hero:GetPosition() ~= nil then
                return hero
            end
        end
    end)
end

-- A Hero That Has Just Been Killed Is Seen For A Moment Wherever It Is, And May Go Out Of Sight Again Before The Creeps Beside It See It
local function IsSwinging(unit)
    local timing = unit:GetAttackTiming()

    return timing ~= nil and timing.impactTime ~= nil
end

-- Tells Whether A Unit In Sight Can Begin A Swing At Once
local function IsReady(unit)
    local timing = unit:GetAttackTiming()

    return timing ~= nil and timing.impactTime == nil and timing.readyTime == nil
end

-- Lets A Unit Attack Another One, And Waits Until It Swings; Its Team May Not See The Other One Yet When Both Have Just Been Put There, And Then The Order Comes To Nothing
local function StartAttackOnceSeen(attacker, attackerID, target, targetID)
    WaitFor('the swing at the target', 5, function()
        if attacker:GetAttackTarget() ~= target then
            Testing.OrderAttack(attackerID, targetID)

            return false
        end

        return IsSwinging(attacker)
    end)
end

-- The Same, And The Bot Looks At It At Once
local function StartAttack(attacker, attackerID, target, targetID)
    StartAttackOnceSeen(attacker, attackerID, target, targetID)
    object.forecast.Look()
end

-- Has A Creep Walk To Another One To Attack It, And Waits Until It Is On Its Way; The Order Is Repeated, Since It Comes To Nothing As Long As The Team Of The Creep Does Not See The Other One, And The Game Tells Whom A Creep Attacks Only Once It Has Arrived
local function WalkToAttack(walker, walkerID, targetID)
    local start = walker:GetPosition()

    WaitFor('the walk to the target', 3, function()
        Testing.OrderAttack(walkerID, targetID)

        return Vector3.Distance2D(walker:GetPosition(), start) > 50
    end)
    object.forecast.Look()
end

-- Has A Creep Attack Its Way To A Place, As Those Of A Lane Do, Since Only Then It Chooses Another Target By Itself, And Waits Until It Swings At The First One
local function AttackOnTheWay(bot, creep, creepID, place, target, targetID)
    -- The Creep Would Walk On Until Its Team Sees The Other One
    StartAttackOnceSeen(creep, creepID, target, targetID)
    Testing.OrderHold(creepID)
    WaitFor('the end of the swing', 5, function() return not IsSwinging(creep) end)

    Testing.SetEntityOwner(creepID, bot:GetPlayerID())
    coroutine.yield()
    bot:OrderPosition(creep, 'Attack', place)
    WaitFor('the swing', 5, function() return creep:GetAttackTarget() == target and IsSwinging(creep) end)
    Testing.SetEntityOwner(creepID, -1)
end

-- Returns The Outermost Tower Of A Team On The Middle Lane
local function GetTower(team)
    for _, building in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, buildings + alive)) do
        if building:IsTower() and building:GetTeam() == team and building:GetLevel() == 1 then
            local place = building:GetPosition()

            if Vector3.Distance2D(object.map.GetLanePosition('middle', object.map.GetLaneDistance('middle', place)), place) < 500 then
                return building
            end
        end
    end
end

local function WaitUntil(time)
    WaitFor('the time to pass', 10, function() return HoN.GetGameTime() >= time end)
end

local function DeleteAll(uniqueIDs)
    for _, uniqueID in ipairs(uniqueIDs) do
        Testing.Delete(uniqueID)
    end
end

-- Has An Enemy Siege Creep On The Hill Attack A Creep In The Riverbed, And Returns The Creep, The Attacker's ID, And The IDs Of All That Has To Be Deleted Afterwards
local function AttackFromTheFog(place)
    local creep, creepID = SpawnCreep(object:GetTeam(), 'Melee', riverbed)

    -- The Enemy Sees Down Through A Courier, And Nobody On The Bot's Team Sees Up The Hill, But Whoever Strikes Comes Into Sight For A Moment
    local courierID = Testing.SpawnUnit('Pet_FlyngCourier', -1, GetEnemyTeam(), riverbed.x, riverbed.y)
    local attackerID = Testing.SpawnUnit(GetEnemyTeam() == HoN.GetLegionTeam() and 'Creep_LegionSiege' or 'Creep_HellbourneSiege', -1, GetEnemyTeam(), place.x, place.y)

    Testing.Stun(creepID, 60000)

    -- An Order To Attack What The Enemy Does Not See Yet Is Lost
    WaitUntil(HoN.GetGameTime() + 500)
    Testing.OrderAttack(attackerID, creepID)

    return creep, attackerID, { attackerID, courierID, creepID }
end

-- Waits Until The Bot Sees An Enemy Siege Creep At The Place, And Returns It
local function WaitForSiegeCreep(place)
    return WaitFor('the attacker to strike', 10, function()
        for _, unit in pairs(HoN.GetUnitsInRadius(place, 100, units + alive)) do
            if unit:GetTypeName():find('Siege') then
                return unit
            end
        end
    end)
end

-- Returns The Health Of A Creep That Was In Sight Before, Or Nothing If The Bot Cannot See Any More How It Is
local function GetTrueHealth(creep)
    if not creep:IsValid() or creep:IsAlive() == false then
        return 0
    end

    return creep:GetHealth()
end

local function ExpectHealthBetween(what, creep, lowest, highest)
    local health = GetTrueHealth(creep)

    if health == nil or health < lowest - rounding or health > highest + rounding then
        error(what .. ': expected ' .. lowest .. ' to ' .. highest .. ', got ' .. tostring(health), 2)
    end
end

local function ExpectAtLeast(what, value, limit)
    if value < limit then
        error(what .. ': expected at least ' .. limit .. ', got ' .. value, 2)
    end
end

local function ExpectAtMost(what, value, limit)
    if value > limit then
        error(what .. ': expected at most ' .. limit .. ', got ' .. value, 2)
    end
end

-- Returns How Far Apart The Lowest And The Highest Health Of A Creep Are At Most Within This Time If No Player Strikes, By The Last Look
local function GetWidestGap(creep, duration)
    local future, now, widest = object.forecast.LeaveOutPlayers(), HoN.GetGameTime(), 0

    for delay = 0, duration, object.attack.stepLength do
        local lowest, highest = object.forecast.GetHealth(creep, now + delay, future)

        widest = math.max(widest, highest - lowest)
    end

    return widest
end

-- Compares The Forecasts Of Three Bots On Three Lanes With What Happens, For As Many Milliseconds As Are Given
-- Three Seconds Ahead, Most Forecasts Are Exact, And The Others Are Off By A Whole Hit, Which Takes More If A Siege Creep Strikes, So The Average Hit Of The Creeps That Fight Is The Measure
local function ExpectForecastToMatch(duration)
    local bots = GetBots(object:GetTeam())
    local lanes = object.map.GetLanes()
    local samples = {}
    local hitSum, hitCount = 0, 0
    local figures = { [1000] = {}, [2000] = {}, [3000] = {} }

    for _, figure in pairs(figures) do
        figure.count, figure.insideCount, figure.error = 0, 0, 0
    end

    local deadline = HoN.GetGameTime() + duration

    while HoN.GetGameTime() < deadline do
        local now = HoN.GetGameTime()

        for index, lane in ipairs(lanes) do
            local bot = bots[index]

            if now % 1000 == 0 then
                PutBesideLane(bot, lane)
            end

            if now % 250 == 0 then
                -- The Bot Of The Lane May Think Only After This One
                bot.forecast.Look()

                for _, creep in pairs(HoN.GetUnitsInRadius(bot:GetHeroUnit():GetPosition(), 2000, units + alive)) do
                    local target = creep:GetAttackTarget()

                    if target ~= nil and target:GetTypeName():find('Creep') then
                        local lowest, highest = object.attack.GetDamage(creep, target)

                        if lowest ~= nil then
                            hitSum, hitCount = hitSum + (lowest + highest) / 2, hitCount + 1
                        end
                    end

                    for ahead in pairs(figures) do
                        local lowest, highest = bot.forecast.GetHealth(creep, now + ahead)

                        if lowest ~= nil then
                            samples[now + ahead] = samples[now + ahead] or {}
                            table.insert(samples[now + ahead], { creep = creep, figure = figures[ahead], health = creep:GetHealth(), lowest = lowest, highest = highest })
                        end
                    end
                end
            end
        end

        for _, sample in ipairs(samples[now] or {}) do
            local health = GetTrueHealth(sample.creep)

            -- A Creep That Nobody Strikes Is Easy To Forecast, So It Does Not Count
            if health ~= nil and math.min(health, sample.lowest) < sample.health - rounding then
                local figure = sample.figure

                figure.count = figure.count + 1
                figure.error = figure.error + math.abs((sample.lowest + sample.highest) / 2 - health)

                if health >= sample.lowest - rounding and health <= sample.highest + rounding then
                    figure.insideCount = figure.insideCount + 1
                end
            end
        end

        samples[now] = nil
        coroutine.yield()
    end

    for ahead, figure in pairs(figures) do
        Expect('whether there were enough samples ' .. ahead .. ' milliseconds ahead', figure.count > 1000, true)
    end

    ExpectAtLeast('the share of healths between the lowest and the highest, one second ahead', figures[1000].insideCount / figures[1000].count, 0.95)
    ExpectAtMost('how far the middle is off, three seconds ahead', figures[3000].error / figures[3000].count, largestError * hitSum / hitCount)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@5|BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Forecast_Matches_What_Happens()
    ResetHeroes()
    WaitFor('the first wave', 200, function() return HoN.GetMatchTime() > 0 end)

    -- On Three Lanes, This Is The Time Of Ten Fights
    ExpectForecastToMatch(150000)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@5|BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Siege_Waves_Go_As_Forecast()
    ResetHeroes()

    -- A Siege Creep Comes With One Wave In Several, And With Every Wave But The First From Here On
    ReplaceSetting('g_creepSiegeInterval', '1')
    Testing.KillCreeps()

    WaitFor('a wave with siege creeps', 200, function()
        for _, creep in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, units + alive)) do
            if creep:GetTypeName():find('Siege') then
                return true
            end
        end
    end)

    ExpectForecastToMatch(150000)
end

function checks.Shots_Uphill_Can_Leave_A_Creep_Alive()
    local enemy = GetBots(GetEnemyTeam())[1]

    ClearMap()
    ResetHeroes()
    PutHero(object, hilltop + Vector3.Create(0, 300))

    local creep, creepID = SpawnCreep(object:GetTeam(), 'Siege', hilltop)

    -- From Below, The Enemy Sees The Hill Only Through A Courier In The Air
    local courierID = Testing.SpawnUnit('Pet_FlyngCourier', -1, GetEnemyTeam(), hilltop.x, hilltop.y)

    PutHero(enemy, riverbed)

    local attacker = WaitForEnemyHero()
    local hitCount, missCount = 0, 0

    StartAttack(attacker, GetHeroID(enemy), creep, creepID)
    Expect('whether the hero can miss', attacker:GetMissChance(creep) > 0, true)

    -- One Shot In Several Misses
    WaitFor('a hit and a miss', 120, function()
        WaitFor('the launch', 5, function() return not IsSwinging(attacker) end)
        object.forecast.Look()

        local health, time = creep:GetHealth(), HoN.GetGameTime() + 1000
        local lowest, highest = object.forecast.GetHealth(creep, time)

        ExpectAtMost('the lowest health after a shot uphill', lowest, health - rounding)
        WaitUntil(time)
        ExpectHealthBetween('the health after a shot uphill', creep, lowest, highest)

        if creep:GetHealth() < health - rounding then
            hitCount = hitCount + 1
        else
            missCount = missCount + 1
        end

        Testing.Refresh(creepID)
        WaitFor('the next swing', 5, function() return IsSwinging(attacker) end)

        return hitCount > 0 and missCount > 0
    end)

    Testing.Delete(creepID)
    Testing.Delete(courierID)
end

function checks.Own_Projectile_Is_Forecast_And_Own_Swing_Is_Not()
    local hero = object:GetHeroUnit()

    ClearMap()
    ResetHeroes()
    PutHero(object, arena)

    local creep, creepID = SpawnCreep(GetEnemyTeam(), 'Siege', arena + east * 500)

    StartAttack(hero, GetHeroID(object), creep, creepID)

    while hero:GetAttackTiming().impactTime ~= nil do
        object.forecast.Look()

        ExpectAtLeast('the lowest health while the hero swings', object.forecast.GetHealth(creep, HoN.GetGameTime() + 3000), creep:GetHealth() - rounding)
        coroutine.yield()
    end

    object.forecast.Look()

    local health, time = creep:GetHealth(), HoN.GetGameTime() + 1000
    local lowest, highest = object.forecast.GetHealth(creep, time)

    ExpectAtMost('the highest health once the projectile flies', highest, health - rounding)
    object:Order(hero, 'Stop')
    WaitUntil(time)
    ExpectHealthBetween('the health after the projectile has landed', creep, lowest, highest)
    Testing.Delete(creepID)
end

function checks.Enemy_Hero_May_Stop_Attacking()
    local enemy = GetBots(GetEnemyTeam())[1]

    ClearMap()
    ResetHeroes()
    PutHero(object, arena - east * 1000)

    local creep, creepID = SpawnCreep(object:GetTeam(), 'Siege', arena)

    PutHero(enemy, arena + east * 400)

    local attacker = WaitForEnemyHero()

    StartAttack(attacker, GetHeroID(enemy), creep, creepID)

    local lowestDamage = object.attack.GetDamage(attacker, creep)
    local lowest, highest = object.forecast.GetHealth(creep, HoN.GetGameTime() + 3000)

    ExpectAtMost('the lowest health', lowest, creep:GetHealth() - lowestDamage)
    ExpectAtLeast('the highest health', highest, creep:GetHealth() - rounding)
    Testing.Delete(creepID)
end

function checks.Players_Can_Be_Left_Out()
    local enemy = GetBots(GetEnemyTeam())[1]

    ClearMap()
    ResetHeroes()
    PutHero(object, arena - east * 1000)

    local creep, creepID = SpawnCreep(object:GetTeam(), 'Siege', arena)
    local attacker, attackerID = SpawnCreep(GetEnemyTeam(), 'Melee', arena - east * 90)

    StartAttack(attacker, attackerID, creep, creepID)
    PutHero(enemy, arena + east * 400)

    local enemyHero, enemyID = WaitForEnemyHero(), GetHeroID(enemy)

    StartAttack(enemyHero, enemyID, creep, creepID)

    local forecast = object.forecast
    local time = HoN.GetGameTime()
    local later = time + 3000
    local quietFuture = forecast.LeaveOutPlayers()
    local lowest, highest = forecast.GetHealth(creep, later, quietFuture)

    ExpectAtLeast('the lowest health without the enemy hero', lowest, forecast.GetHealth(creep, later) + object.attack.GetDamage(enemyHero, creep))
    ExpectAtMost('the highest health with the enemy creep', highest, creep:GetHealth() - object.attack.GetDamage(attacker, creep))

    local future = forecast.TryHits({ { target = creep, time = time + 1000, lowest = 10, highest = 10 } }, quietFuture)

    ExpectAtMost('how far the lowest health is off after a hit on top of that', math.abs(forecast.GetHealth(creep, later, future) - (lowest - 10)), rounding)

    -- The Enemy Hero Breaks Off Its Swing, And Does Nothing Any More
    Testing.Stun(enemyID, 60000)
    WaitUntil(later)
    ExpectHealthBetween('the health of the creep when the enemy hero has stopped', creep, lowest, highest)

    Testing.Delete(attackerID)
    Testing.Delete(creepID)
end

-- Compares When The Bot Is Told That A Creep Falls To A Health With The Healths That It Is Told For Each Step, In A Future
local function ExpectFallsToMatch(creep, damage, future, futureName)
    local forecast, stepLength = object.forecast, object.attack.stepLength
    local now, stepCount = HoN.GetGameTime(), object.sight.horizon / stepLength

    local healing = creep:GetHealthRegen() * object.sight.horizon / 1000

    for index, name in ipairs { 'lowest', 'highest' } do
        local isHighest = name == 'highest'
        local what = 'the ' .. name .. ' health of a ' .. creep:GetTypeName() .. ' ' .. futureName
        local healths = {}

        for step = 0, stepCount do
            healths[step] = select(index, forecast.GetHealth(creep, now + step * stepLength, future))
        end

        ExpectAtLeast('how much ' .. what .. ' falls', healths[0] - healths[stepCount], damage)

        for share = 0, 1, 0.1 do
            local health = healths[0] + (healths[stepCount] - healths[0]) * share
            local time = forecast.GetFallTime(creep, health, isHighest, future)

            if time == nil then
                error('nobody tells when ' .. what .. ' falls to ' .. health)
            end

            local step, firstStep = (time - now) / stepLength, 0

            while healths[firstStep] > health do
                firstStep = firstStep + 1
            end

            -- What A Creep Heals Between Two Hits May Be Left Out, But Not That It Has So Little Health From The Start
            if healing == 0 or firstStep == 0 then
                Expect('in how many steps ' .. what .. ' falls to ' .. health, step, firstStep)
            else
                ExpectAtMost(what .. ' when it has fallen to ' .. health, healths[step], health + healing)

                if step > 0 then
                    ExpectAtLeast(what .. ' a step before it has fallen to ' .. health, healths[step - 1], health - healing)
                end
            end
        end

        Expect('when ' .. what .. ' falls below that at the end of the forecast', forecast.GetFallTime(creep, healths[stepCount] - 1, isHighest, future), nil)
    end
end

function checks.Fall_Is_Told_For_The_First_Step_With_So_Little_Health()
    local enemy = GetBots(GetEnemyTeam())[1]
    local enemyID = GetHeroID(enemy)

    ClearMap()
    ResetHeroes()
    PutHero(object, arena - east * 1000)

    -- A Siege Creep Never Heals, And A Ranged One Heals The Most
    for _, kind in ipairs { 'Siege', 'Ranged' } do
        local creep, creepID = SpawnCreep(object:GetTeam(), kind, arena)
        local attacker, attackerID = SpawnCreep(GetEnemyTeam(), 'Melee', arena - east * 90)

        StartAttack(attacker, attackerID, creep, creepID)
        PutHero(enemy, arena + east * 400)

        -- Nobody Knows Whether The Enemy Hero Goes On, So The Lowest And The Highest Health Differ
        StartAttack(WaitForEnemyHero(), enemyID, creep, creepID)

        local damage = object.attack.GetDamage(attacker, creep)

        ExpectFallsToMatch(creep, damage, nil, 'as it is')
        ExpectFallsToMatch(creep, damage, object.forecast.LeaveOutPlayers(), 'without the enemy hero')

        DeleteAll { attackerID, creepID }
        Testing.OrderHold(enemyID)
        coroutine.yield()
        coroutine.yield()
    end
end

function checks.Creep_May_Lose_Health_Without_A_Hit()
    ClearMap()
    ResetHeroes()
    PutHero(object, arena - east * 1000)

    local creep, creepID = SpawnCreep(object:GetTeam(), 'Siege', arena)
    local forecast = object.forecast

    WaitUntil(HoN.GetGameTime() + 200)
    forecast.Look()

    -- No Creep Does So Today, But An Effect That Takes Health Shows In The Healing Of A Unit
    forecast.GetScene().byUnit[creep].healing = -1

    local horizon = object.sight.horizon
    local now, health = HoN.GetGameTime(), creep:GetHealth() - 10
    local fallTime = forecast.GetFallTime(creep, health, false)

    if fallTime == nil then
        error('nobody tells when the creep falls to ' .. health)
    end

    ExpectAtMost('the health of the creep at the time that is told', forecast.GetHealth(creep, fallTime), health)
    ExpectAtMost('how far away that time is', fallTime - now, horizon)

    Testing.Delete(creepID)
end

function checks.Hero_That_Is_Pushed_Can_Be_Near_Sooner_Than_It_Walks()
    local enemy = GetBots(GetEnemyTeam())[1]
    local sight, forecast = object.sight, object.forecast
    local pushed, distance = 100, 1400

    ClearMap()
    ResetHeroes()
    PutHero(object, arena + Vector3.Create(100, -300))

    local place = arena - east * 1000
    local creep, creepID = SpawnCreep(object:GetTeam(), 'Ranged', place)

    Testing.Stun(creepID, 60000)
    PutHero(enemy, place + east * distance)

    -- A Hero That Has Just Been Killed Is Seen For A Moment Wherever It Is
    WaitUntil(HoN.GetGameTime() + 1000)

    local enemyHero = WaitForEnemyHero()

    -- What The Hero Has Moved Since The Last Look Is All That Tells How Fast It Is
    for _ = 1, 5 do
        distance = distance - pushed
        PutHero(enemy, place + east * distance)
        coroutine.yield()
        forecast.Look()
    end

    local scene = forecast.GetScene()
    local actor, enemyActor = scene.byUnit[creep], scene.byUnit[enemyHero]

    sight.FindAllEnemies(scene)

    local function FindFoe()
        return sight.FindFoe(actor, nil, actor.startX, actor.startY, 0)
    end

    local foe, _, _, quietSteps = FindFoe()
    local noticingStep = 0

    Expect('whom the creep notices so far', foe, nil)

    -- The Hero Goes On As It Has Moved
    while foe == nil and noticingStep < 50 do
        noticingStep = noticingStep + 1
        enemyActor.x = enemyActor.startX - pushed * noticingStep
        foe = FindFoe()
    end

    Expect('whom the creep notices', foe, enemyActor)
    ExpectAtMost('in how many steps somebody is told to be near enough', quietSteps, noticingStep)

    Testing.Delete(creepID)
end

function checks.Spell_Is_Not_Taken_For_An_Attack()
    local enemy = GetBots(GetEnemyTeam())[1]
    local GetProjectiles = HoN.GetProjectiles

    ClearMap()
    ResetHeroes()
    PutHero(object, arena - east * 1000)

    local creep, creepID = SpawnCreep(object:GetTeam(), 'Siege', arena)

    PutHero(enemy, arena + east * 400)

    local attacker = WaitForEnemyHero()

    StartAttack(attacker, GetHeroID(enemy), creep, creepID)

    -- The Hero Casts It In The Step In Which It Attacks, And It Flies So Slowly That It Can Stay Where It Is For The Check
    local spell = { typeName = 'Projectile_Check', position = attacker:GetPosition(), team = GetEnemyTeam(), source = attacker, target = creep, speed = 200 }

    Replace(HoN, 'GetProjectiles', function(...)
        local projectiles = GetProjectiles(...)

        if not IsSwinging(attacker) then
            table.insert(projectiles, 1, spell)
        end

        return projectiles
    end)

    WaitFor('the launch', 5, function() return not IsSwinging(attacker) end)

    for _ = 1, 3 do
        object.forecast.Look()

        Expect('the lowest health while a spell flies whose damage nobody knows', object.forecast.GetHealth(creep, HoN.GetGameTime() + 3000), 0)
        coroutine.yield()
    end

    Testing.Delete(creepID)
end

function checks.Hit_That_Has_Landed_Is_Not_Forecast_Again()
    local hero = object:GetHeroUnit()

    ClearMap()
    ResetHeroes()
    PutHero(object, arena)

    local creep, creepID = SpawnCreep(GetEnemyTeam(), 'Siege', arena + east * 550)
    local formerHealth = creep:GetHealth()

    StartAttack(hero, GetHeroID(object), creep, creepID)
    WaitFor('the launch', 5, function() return hero:GetAttackTiming().impactTime == nil end)
    Testing.OrderMove(GetHeroID(object), arena.x - 1000, arena.y)

    local deadline = HoN.GetGameTime() + 1500

    while HoN.GetGameTime() < deadline do
        object.forecast.Look()

        local health, lowestDamage, highestDamage = creep:GetHealth(), object.attack.GetDamage(hero, creep)
        local lowest, highest = object.forecast.GetHealth(creep, HoN.GetGameTime() + 1000)

        if health < formerHealth then
            ExpectAtLeast('the lowest health after the hit', lowest, health - rounding)
        else
            ExpectAtLeast('the lowest health before the hit', lowest, health - highestDamage - rounding)
            ExpectAtMost('the highest health before the hit', highest, health - lowestDamage + rounding)
        end

        coroutine.yield()
    end

    Expect('whether the projectile has landed', creep:GetHealth() < formerHealth, true)
    Testing.Delete(creepID)
end

function checks.Projectile_Lands_Though_Its_Hero_Is_Out_Of_Sight()
    local enemy = GetBots(GetEnemyTeam())[1]

    ClearMap()
    ResetHeroes()
    PutHero(object, arena - east * 1000)

    local creep, creepID = SpawnCreep(object:GetTeam(), 'Siege', arena)
    local formerHealth = creep:GetHealth()

    PutHero(enemy, arena + east * 550)

    local attacker = WaitForEnemyHero()

    StartAttack(attacker, GetHeroID(enemy), creep, creepID)

    local lowestDamage, highestDamage = object.attack.GetDamage(attacker, creep)

    WaitFor('the launch', 5, function() return attacker:GetAttackTiming().impactTime == nil end)
    Testing.ApplyState(GetHeroID(enemy), 'State_PowerupStealth', 5000)
    Testing.OrderMove(GetHeroID(enemy), arena.x + 3000, arena.y)
    WaitFor('the enemy hero to go out of sight', 1, function() return attacker:GetPosition() == nil end)

    local count = 0

    while creep:GetHealth() == formerHealth do
        object.forecast.Look()

        local lowest, highest = object.forecast.GetHealth(creep, HoN.GetGameTime() + 1000)

        ExpectAtLeast('the lowest health while the projectile flies', lowest, formerHealth - highestDamage - rounding)
        ExpectAtMost('the highest health while the projectile flies', highest, formerHealth - lowestDamage + rounding)

        count = count + 1
        coroutine.yield()
    end

    ExpectAtLeast('for how many steps the projectile flew without its hero', count, 5)
    Testing.Delete(creepID)
end

function checks.Creep_That_Has_To_Turn_Strikes_Later()
    ClearMap()
    ResetHeroes()
    PutHero(object, arena - Vector3.Create(0, 1000))

    local creep, creepID = SpawnCreep(object:GetTeam(), 'Melee', arena - east * 200)
    local attacker, attackerID = SpawnCreep(GetEnemyTeam(), 'Siege', arena)
    local landingTimes = {}

    Testing.Stun(creepID, 60000)

    -- Walks Until It Looks Away From The Creep
    Testing.OrderMove(attackerID, arena.x + 1000, arena.y)
    WaitFor('the attacker to turn away', 5, function() return attacker:GetHeading().x > 0.99 end)
    Testing.OrderAttack(attackerID, creepID)
    WaitFor('the attacker to name the creep', 1, function() return attacker:GetAttackTarget() == creep end)

    local health, damage = creep:GetHealth(), object.attack.GetDamage(attacker, creep)

    while not IsSwinging(attacker) do
        object.forecast.Look()

        local time = HoN.GetGameTime()

        repeat
            time = time + object.attack.stepLength
        until object.forecast.GetHealth(creep, time) < health - damage / 2

        table.insert(landingTimes, time)
        coroutine.yield()
    end

    ExpectAtLeast('for how many steps the attacker turns', #landingTimes, 5)
    WaitFor('the hit', 5, function() return creep:GetHealth() < health - damage / 2 end)

    for step, time in ipairs(landingTimes) do
        Expect('when the hit was forecast in step ' .. step .. ' of turning', time, HoN.GetGameTime())
    end

    Testing.Delete(attackerID)
    Testing.Delete(creepID)
end

function checks.Attacker_That_Strikes_From_The_Fog_Is_Not_Ready_Again()
    ClearMap()
    ResetHeroes()
    PutHero(object, riverbed - Vector3.Create(0, 600))

    local creep, _, created = AttackFromTheFog(hilltop)
    local attacker = WaitForSiegeCreep(hilltop)
    local damage, health, time = object.attack.GetDamage(attacker, creep), creep:GetHealth(), HoN.GetGameTime()

    Expect('whether the game tells that the attacker is not ready', attacker:GetAttackTiming().readyTime, nil)

    -- The First Shot Has Landed At The One Time, And The Second One At The Other
    local cooldown = attacker:GetAdjustedAttackCooldown()
    local soon, later = time + cooldown - 300, time + cooldown + 1300
    local count = 0

    while attacker:GetAttackTarget() == creep do
        object.forecast.Look()

        local lowest, highest = object.forecast.GetHealth(creep, soon)
        local laterLowest, laterHighest = object.forecast.GetHealth(creep, later)

        ExpectAtLeast('the lowest health after the first shot', lowest, health - 1.5 * damage)
        ExpectAtMost('the highest health after the first shot', highest, health - 0.5 * damage)
        ExpectAtLeast('the lowest health after the second shot', laterLowest, health - 2.5 * damage)
        ExpectAtMost('the highest health after the second shot', laterHighest, health - 1.5 * damage)
        count = count + 1
        coroutine.yield()
    end

    ExpectAtLeast('for how many steps the attacker was seen without a swing', count, 5)
    WaitUntil(soon)
    ExpectHealthBetween('the health after the first shot', creep, health - 1.5 * damage, health - 0.5 * damage)
    WaitUntil(later)
    ExpectHealthBetween('the health after the second shot', creep, health - 2.5 * damage, health - 1.5 * damage)

    DeleteAll(created)
end

function checks.Shot_That_Is_Seen_Before_Its_Attacker_Counts_Once()
    ClearMap()
    ResetHeroes()
    PutHero(object, riverbed - Vector3.Create(0, 600))

    -- The Attacker Stands Right Behind The Edge Of What The Bot's Team Sees, So Its Shot Leaves The Fog At Once
    local creep, _, created = AttackFromTheFog(hillEdge)
    local damage, count = nil, 0

    WaitFor('three shots that are seen before their attacker', 20, function()
        for _, projectile in ipairs(HoN.GetProjectiles(riverbed, 1000)) do
            local attacker = projectile.source

            if attacker == nil then
                count = count + 1
            else
                damage = object.attack.GetDamage(attacker, creep)
            end

            object.forecast.Look()

            -- The Attacker Is Not Ready Again Before This Shot Has Landed, And What Its Hit Does Is Known Only Once It Was Seen
            if damage ~= nil then
                local health = creep:GetHealth()
                local lowest, highest = object.forecast.GetHealth(creep, HoN.GetGameTime() + 1500)

                ExpectAtLeast('the lowest health after shot ' .. count, lowest, health - 1.5 * damage)
                ExpectAtMost('the highest health after shot ' .. count, highest, health - 0.5 * damage)
            end
        end

        return count == 4
    end)

    DeleteAll(created)
end

function checks.Attacker_That_Is_Out_Of_Sight_For_A_Moment_Has_Not_Struck_Again()
    ClearMap()
    ResetHeroes()
    PutHero(object, riverbed - Vector3.Create(0, 600))

    local creep, attackerID, created = AttackFromTheFog(hillEdge)
    local attacker = WaitForSiegeCreep(hillEdge)
    local damage, health = object.attack.GetDamage(attacker, creep), creep:GetHealth()

    -- After The Hit, The Attacker Still Rests For A While
    WaitFor('the hit', 5, function() return creep:GetHealth() < health - damage / 2 end)
    Testing.ApplyState(attackerID, 'State_Pet_Stealth', 2 * object.attack.stepLength)
    WaitFor('the attacker to go out of sight', 1, function() return attacker:GetPosition() == nil end)
    WaitFor('the attacker to be seen again', 1, function() return attacker:GetPosition() ~= nil end)
    Expect('whom the attacker still attacks', attacker:GetAttackTarget(), creep)
    Expect('whether the game tells that the attacker is not ready', attacker:GetAttackTiming().readyTime, nil)
    object.forecast.Look()

    -- The Attacker Is Not Ready Again Until Long After That
    ExpectAtLeast('the lowest health soon after', object.forecast.GetHealth(creep, HoN.GetGameTime() + 1000), creep:GetHealth() - rounding)

    DeleteAll(created)
end

function checks.Attacker_Out_Of_Sight_Goes_On()
    ClearMap()
    ResetHeroes()
    PutHero(object, arena - east * 1000)

    local creep, creepID = SpawnCreep(object:GetTeam(), 'Siege', arena)
    local attacker, attackerID = SpawnCreep(GetEnemyTeam(), 'Ranged', arena + east * 450)

    -- The Forecast Has A Creep Without A Target Walk On, But Not While It Is Stunned
    Testing.Stun(creepID, 20000)
    StartAttack(attacker, attackerID, creep, creepID)

    local damage = object.attack.GetDamage(attacker, creep)

    Testing.ApplyState(attackerID, 'State_Pet_Stealth', 20000)
    WaitFor('the attacker to go out of sight', 1, function() return attacker:GetPosition() == nil end)

    local forecasts = {}
    local deadline = HoN.GetGameTime() + 5000

    while HoN.GetGameTime() < deadline do
        local now = HoN.GetGameTime()

        object.forecast.Look()

        local lowest, highest = object.forecast.GetHealth(creep, now + 2500)

        ExpectAtMost('the highest health while the attacker is out of sight', highest, creep:GetHealth() - 2 * damage + rounding)
        forecasts[now + 2500] = { lowest, highest }

        if forecasts[now] ~= nil then
            ExpectHealthBetween('the health after the attacker went out of sight', creep, unpack(forecasts[now]))
        end

        coroutine.yield()
    end

    Testing.Delete(attackerID)
    Testing.Delete(creepID)
end

function checks.Creep_That_Is_Taken_Over_Is_None_Of_The_Lane_Any_More()
    ClearMap()
    ResetHeroes()
    PutHero(object, arena - east * 1000)

    local creep, creepID = SpawnCreep(object:GetTeam(), 'Melee', arena)
    local enemy, enemyID = SpawnCreep(GetEnemyTeam(), 'Siege', arena + east * 90)

    StartAttack(creep, creepID, enemy, enemyID)
    ExpectAtMost('the highest health of the enemy creep before', object.forecast.GetHealth(enemy, HoN.GetGameTime() + 3000), enemy:GetHealth() - rounding)

    Testing.SetEntityTeam(creepID, GetEnemyTeam())
    Testing.SetEntityOwner(creepID, GetBots(GetEnemyTeam())[1]:GetPlayerID())
    Testing.OrderHold(creepID)
    WaitFor('the creep to stop', 1, function() return creep:GetAttackTarget() == nil end)
    object.forecast.Look()

    Expect('the health of the creep that a player has taken over', object.forecast.GetHealth(creep, HoN.GetGameTime() + 3000), nil)
    ExpectAtLeast('the lowest health of the enemy creep after', object.forecast.GetHealth(enemy, HoN.GetGameTime() + 3000), enemy:GetHealth() - rounding)

    Testing.Delete(creepID)
    Testing.Delete(enemyID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Heroes_Of_Either_Side_May_Stop_Attacking()
    local ally, enemy = GetBots(object:GetTeam())[2], GetBots(GetEnemyTeam())[1]
    local allyID, enemyID = GetHeroID(ally), GetHeroID(enemy)

    ClearMap()
    ResetHeroes()

    -- One Of The Two Goes On, And The Other One Walks Away
    for _, stoppingID in ipairs { allyID, enemyID } do
        PutHero(object, arena - Vector3.Create(0, 1000))

        local creep, creepID = SpawnCreep(object:GetTeam(), 'Melee', arena)
        local target, targetID = SpawnCreep(GetEnemyTeam(), 'Melee', arena + east * 90)

        PutHero(ally, arena - east * 400)
        PutHero(enemy, arena + east * 500)

        local attacker = WaitForEnemyHero()

        -- Two Hits Of The Enemy Hero Kill The Own Creep, Which The Enemy Creep Alone Does Not Do Within The Forecast
        Testing.DamageEntity(creepID, creep:GetHealth() - 2 * object.attack.GetDamage(attacker, creep))
        Testing.DamageEntity(targetID, 100)
        StartAttack(creep, creepID, target, targetID)
        Testing.OrderAttack(allyID, targetID)
        Testing.OrderAttack(enemyID, creepID)
        WaitFor('the swings of the heroes', 5, function() return IsSwinging(attacker) and IsSwinging(ally:GetHeroUnit()) end)
        object.forecast.Look()

        local later = HoN.GetGameTime() + 4500
        local lowest, highest = object.forecast.GetHealth(target, later)

        Testing.OrderMove(stoppingID, arena.x, arena.y + 3000)
        WaitUntil(later)
        ExpectHealthBetween('the health of the target when ' .. (stoppingID == allyID and 'the own' or 'the enemy') .. ' hero has stopped', target, lowest, highest)

        Testing.Delete(creepID)
        Testing.Delete(targetID)
        ResetHeroes()
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Heroes_Who_Attack_Each_Other_Leave_The_Forecast_Certain()
    local ally, enemy = GetBots(object:GetTeam())[2], GetBots(GetEnemyTeam())[1]
    local allyID, enemyID = GetHeroID(ally), GetHeroID(enemy)

    ClearMap()
    ResetHeroes()
    PutHero(object, arena - Vector3.Create(0, 1000))

    local creep, creepID = SpawnCreep(object:GetTeam(), 'Melee', arena)
    local target, targetID = SpawnCreep(GetEnemyTeam(), 'Melee', arena + east * 90)

    PutHero(ally, arena + Vector3.Create(-250, -350))
    PutHero(enemy, arena + Vector3.Create(250, -350))

    local attacker = WaitForEnemyHero()

    StartAttack(creep, creepID, target, targetID)
    Testing.OrderAttack(allyID, enemyID)
    Testing.OrderAttack(enemyID, allyID)
    WaitFor('the swings of the heroes', 5, function() return IsSwinging(attacker) and IsSwinging(ally:GetHeroUnit()) end)
    object.forecast.Look()
    object.forecast.GetHealth(target, HoN.GetGameTime() + 3000)

    local courseCount = 0

    for _, scene in ipairs(HoN.GetTeamBotBrain().forecasts.scenes) do
        for _, courses in pairs(scene.courses) do
            for _ in pairs(courses) do
                courseCount = courseCount + 1
            end
        end
    end

    Expect('how many courses are played', courseCount, 1)

    Testing.Delete(creepID)
    Testing.Delete(targetID)
end

function checks.Hits_Of_The_Bot_Change_What_Others_Do()
    ClearMap()
    ResetHeroes()
    PutHero(object, arena - east * 1000)

    local attacker, attackerID = SpawnCreep(object:GetTeam(), 'Melee', arena)
    local first, firstID = SpawnCreep(GetEnemyTeam(), 'Melee', arena + east * 90)
    local second, secondID = SpawnCreep(GetEnemyTeam(), 'Melee', arena - east * 90)

    StartAttack(attacker, attackerID, first, firstID)

    local forecast, stepLength = object.forecast, object.attack.stepLength

    -- The Attacker Is In Its Second Swing Then, Which Is Broken Off
    local deathTime = HoN.GetGameTime() + 1300
    local future = forecast.TryHits { { target = first, time = deathTime, lowest = 1000, highest = 1000 } }
    local landingTime = deathTime + 2 * stepLength + attacker:GetAdjustedAttackActionTime()

    Expect('when others kill the first creep', forecast.GetDeathTime(first), nil)
    Expect('when the first creep dies of the hit', forecast.GetDeathTime(first, future), deathTime)
    Expect('the health of the first creep after the hit', forecast.GetHealth(first, landingTime, future), 0)

    ExpectAtLeast('the lowest health of the second creep without the hit', forecast.GetHealth(second, landingTime + stepLength), second:GetHealth() - rounding)
    ExpectAtLeast('the lowest health of the second creep before it is struck', forecast.GetHealth(second, landingTime, future), second:GetHealth() - rounding)
    ExpectAtMost('the lowest health of the second creep once it is struck', forecast.GetHealth(second, landingTime + stepLength, future), second:GetHealth() - object.attack.GetDamage(attacker, second))

    -- Between Two Swings, A Stunned Unit Is Still Known To Have Attacked The First Creep
    WaitFor('the hit', 5, function() return attacker:GetAttackTiming().impactTime == nil end)
    Testing.Stun(attackerID, 10000)
    coroutine.yield()
    Expect('whether the attacker is stunned', attacker:IsStunned(), true)
    forecast.Look()

    deathTime = HoN.GetGameTime() + 1000
    future = forecast.TryHits { { target = first, time = deathTime, lowest = 1000, highest = 1000 } }

    ExpectAtLeast('the lowest health of the second creep if the attacker is stunned', forecast.GetHealth(second, deathTime + 4000, future), second:GetHealth() - rounding)

    Testing.Delete(secondID)
    Testing.Delete(firstID)
    Testing.Delete(attackerID)
end

function checks.Tower_Kills_A_Creep_When_Forecast()
    ClearMap()
    ResetHeroes()

    local tower = GetTower(GetEnemyTeam())
    local direction = Vector3.Normalize(arena - tower:GetPosition())

    PutHero(object, tower:GetPosition() + direction * 1500)

    local place = tower:GetPosition() + direction * 400
    local creep, creepID = SpawnCreep(object:GetTeam(), 'Melee', place)
    local enemy, enemyID = SpawnCreep(GetEnemyTeam(), 'Melee', place + direction * 90)

    StartAttack(creep, creepID, enemy, enemyID)
    StartAttack(enemy, enemyID, creep, creepID)

    -- A Tower That Struck Before The Bot Saw It Looks Ready When It Is Not
    WaitFor('a swing of the tower that the bot sees', 5, function() return tower:GetAttackTarget() == creep and tower:GetAttackTiming().readyTime ~= nil end)

    local deathTimes = {}

    -- A Bot Sees In One Step What Has Happened In The One Before
    local seenTime = WaitFor('the death of the creep', 20, function()
        if GetTrueHealth(creep) == 0 then
            return HoN.GetGameTime()
        end

        object.forecast.Look()

        local deathTime = object.forecast.GetDeathTime(creep)

        table.insert(deathTimes, deathTime)
    end)

    ExpectAtLeast('how often the death was forecast', #deathTimes, 40)

    for _, deathTime in ipairs(deathTimes) do
        ExpectAtMost('how far the forecast death is off', math.abs(deathTime - (seenTime - object.attack.stepLength)), object.attack.stepLength)
    end

    Testing.Delete(enemyID)
end

function checks.Siege_Creep_Goes_On_With_Its_Target()
    ClearMap()
    ResetHeroes()
    PutHero(object, arena - east * 1000)

    local first, firstID = SpawnCreep(object:GetTeam(), 'Ranged', arena)
    local attacker, attackerID = SpawnCreep(GetEnemyTeam(), 'Siege', arena + east * 600)

    StartAttack(first, firstID, attacker, attackerID)
    StartAttack(attacker, attackerID, first, firstID)

    local second, secondID = SpawnCreep(object:GetTeam(), 'Melee', arena + east * 300)

    WaitFor('the attacker to name no target', 5, function() return attacker:GetAttackTarget() == nil end)
    object.forecast.Look()

    -- By Then, The Next Projectile Has Reached Either Of Them
    local later = attacker:GetAttackTiming().readyTime + 1500
    local lowest, highest = object.forecast.GetHealth(first, later)

    ExpectAtMost('the highest health of the target', highest, first:GetHealth() - rounding)
    ExpectAtLeast('the lowest health of the closer creep', object.forecast.GetHealth(second, later), second:GetHealth() - rounding)
    WaitUntil(later)
    ExpectHealthBetween('the health of the target after the next swing', first, lowest, highest)

    Testing.Delete(attackerID)
    Testing.Delete(firstID)
    Testing.Delete(secondID)
end

function checks.Next_Target_Is_The_Same_Whenever_A_Bot_Asks()
    ClearMap()
    ResetHeroes()
    PutHero(object, arena - Vector3.Create(0, 1000))

    local target, targetID = SpawnCreep(GetEnemyTeam(), 'Melee', arena + east * 400)
    local attacker, attackerID = SpawnCreep(object:GetTeam(), 'Siege', arena)

    Testing.Stun(targetID, 60000)

    -- A Creep Chooses Another Target By Itself Only If It Attacks Its Way To A Place, As Those Of A Lane Do
    Testing.SetEntityOwner(attackerID, object:GetPlayerID())
    coroutine.yield()
    object:OrderPosition(attacker, 'Attack', arena + east * 2000)
    WaitFor('the swing', 5, function() return IsSwinging(attacker) end)
    Testing.SetEntityOwner(attackerID, -1)

    local first, firstID = SpawnCreep(GetEnemyTeam(), 'Melee', arena + Vector3.Create(480, 150))

    Testing.Stun(firstID, 60000)
    WaitFor('the attacker to name no target', 5, function() return attacker:GetAttackTarget() == nil end)
    Testing.Kill(targetID)
    WaitFor('the death of the target', 1, function() return GetTrueHealth(target) == 0 end)

    -- The Attacker Chooses One Step Later
    coroutine.yield()
    coroutine.yield()

    local second, secondID = SpawnCreep(GetEnemyTeam(), 'Melee', arena + Vector3.Create(300, -60))

    Testing.Stun(secondID, 60000)

    -- The Bots Have Looked Already In The Step In Which It Appears
    coroutine.yield()
    object.forecast.Look()

    -- By Then, The Next Projectile Has Reached Either Of Them
    local later = attacker:GetAttackTiming().readyTime + 1500
    local lowest, highest = object.forecast.GetHealth(first, later)

    ExpectAtMost('the highest health of the creep that was nearest when the attacker chose', highest, first:GetHealth() - rounding)
    ExpectAtLeast('the lowest health of the creep that is nearest now', object.forecast.GetHealth(second, later), second:GetHealth() - rounding)
    WaitUntil(later)
    ExpectHealthBetween('the health of the former after the next swing', first, lowest, highest)

    Testing.Delete(attackerID)
    Testing.Delete(firstID)
    Testing.Delete(secondID)
end

function checks.Tower_Chooses_Its_Next_Target_When_It_Can_Swing_Again()
    ClearMap()
    ResetHeroes()

    local tower = GetTower(GetEnemyTeam())
    local place = tower:GetPosition()
    local direction = Vector3.Normalize(arena - place)
    local side = Vector3.Create(-direction.y, direction.x)

    PutHero(object, place + direction * 1500)

    local target, targetID = SpawnCreep(object:GetTeam(), 'Melee', place + direction * 400)

    WaitFor('a swing at the target', 5, function() return tower:GetAttackTarget() == target and IsSwinging(tower) end)

    local first, firstID = SpawnCreep(object:GetTeam(), 'Melee', place + direction * 480 + side * 150)

    Testing.Stun(firstID, 60000)
    WaitFor('another swing', 5, function() return IsSwinging(tower) end)
    WaitFor('the launch', 5, function() return not IsSwinging(tower) end)
    Testing.Kill(targetID)
    WaitFor('the death of the target', 1, function() return GetTrueHealth(target) == 0 end)
    object.forecast.Look()

    -- By Then, The Next Projectile Has Reached Either Of Them
    local later = tower:GetAttackTiming().readyTime + 900

    ExpectAtMost('the highest health of the only creep', select(2, object.forecast.GetHealth(first, later)), first:GetHealth() - rounding)

    local second, secondID = SpawnCreep(object:GetTeam(), 'Melee', place + direction * 300 - side * 60)

    Testing.Stun(secondID, 60000)

    -- The Bots Have Looked Already In The Step In Which It Appears
    coroutine.yield()
    object.forecast.Look()

    local lowest, highest = object.forecast.GetHealth(second, later)

    ExpectAtMost('the highest health of the creep that is nearest now', highest, second:GetHealth() - rounding)
    ExpectAtLeast('the lowest health of the creep that was nearest before', object.forecast.GetHealth(first, later), first:GetHealth() - rounding)
    WaitUntil(later)
    ExpectHealthBetween('the health of the nearest creep after the next swing', second, lowest, highest)

    Testing.Delete(firstID)
    Testing.Delete(secondID)
end

function checks.Tower_Waits_For_Its_Next_Look_When_Its_Target_Is_Gone()
    ClearMap()
    ResetHeroes()

    local tower = GetTower(GetEnemyTeam())
    local place = tower:GetPosition()
    local direction = Vector3.Normalize(arena - place)

    PutHero(object, place + direction * 1500)

    local target, targetID = SpawnCreep(object:GetTeam(), 'Melee', place + direction * 400)

    Testing.Stun(targetID, 60000)
    WaitFor('a swing at the target', 5, function() return tower:GetAttackTarget() == target and IsSwinging(tower) end)

    local nextTarget, nextTargetID = SpawnCreep(object:GetTeam(), 'Melee', place + direction * 480 + Vector3.Create(-direction.y, direction.x) * 150)

    Testing.Stun(nextTargetID, 60000)
    WaitFor('the next swing at the target', 5, function() return tower:GetAttackTarget() == target and IsSwinging(tower) end)
    WaitFor('the launch', 5, function() return not IsSwinging(tower) end)
    object.forecast.Look()

    -- The Target Dies Between The Beginning Of The Next Swing And Its Launch, So The Tower Breaks Off, And Has Just Looked Around
    local readyTime = tower:GetAttackTiming().readyTime
    local future = object.forecast.TryHits { { target = target, time = readyTime, lowest = 1000, highest = 1000 } }
    local limit = nextTarget:GetHealth() - object.attack.GetDamage(tower, nextTarget) / 2
    local landingTime = readyTime

    while landingTime < readyTime + 3000 and object.forecast.GetHealth(nextTarget, landingTime, future) > limit do
        landingTime = landingTime + object.attack.stepLength
    end

    -- Whoever Is Killed Like This Dies Only After The Units Have Acted In This Step
    WaitUntil(readyTime)
    Testing.Kill(targetID)
    WaitFor('the hit on the next target', 5, function() return nextTarget:GetHealth() < limit end)
    Expect('when the hit on the next target was forecast', landingTime, HoN.GetGameTime())

    Testing.Delete(nextTargetID)
end

function checks.Tower_Turns_To_A_Hero_Who_Attacks_A_Hero()
    local hero, enemy = object:GetHeroUnit(), GetBots(GetEnemyTeam())[1]
    local tower = GetTower(GetEnemyTeam())
    local place = tower:GetPosition()
    local distance = object.map.GetLaneDistance('middle', place)
    local direction = Vector3.Normalize(object.map.GetLanePosition('middle', distance - 400) - place)

    ClearMap()
    ResetHeroes()

    PutHero(object, object.map.GetLanePosition('middle', distance - 900))
    PutHero(enemy, place - direction * 200)
    Testing.Stun(GetHeroID(enemy), 60000)

    local creep, creepID = SpawnCreep(object:GetTeam(), 'Melee', place + direction * 400 + Vector3.Create(-direction.y, direction.x) * 150)

    WaitFor('a swing at the creep', 5, function() return tower:GetAttackTarget() == creep and IsSwinging(tower) end)
    WaitForEnemyHero()
    StartAttack(hero, GetHeroID(object), enemy:GetHeroUnit(), GetHeroID(enemy))

    local later = HoN.GetGameTime() + 3000
    local lowest, highest = object.forecast.GetHealth(creep, later)

    -- The Tower Has Another Two Swings Until Then
    ExpectAtLeast('the highest health of the creep', highest, creep:GetHealth() - 1.5 * object.attack.GetDamage(tower, creep))
    WaitUntil(later)
    ExpectHealthBetween('the health of the creep that the tower has left', creep, lowest, highest)

    Testing.Delete(creepID)
end

function checks.Ranged_Creep_Turns_To_A_Hero_Who_Attacks_A_Hero_For_A_While()
    local hero, enemy = object:GetHeroUnit(), GetBots(GetEnemyTeam())[1]

    ClearMap()
    ResetHeroes()
    PutHero(object, arena + Vector3.Create(200, -600))
    PutHero(enemy, arena + Vector3.Create(400, 200))
    Testing.Stun(GetHeroID(enemy), 60000)

    local creep, creepID = SpawnCreep(object:GetTeam(), 'Melee', arena)
    local attacker, attackerID = SpawnCreep(GetEnemyTeam(), 'Ranged', arena + east * 400)

    Testing.Stun(creepID, 60000)

    AttackOnTheWay(enemy, attacker, attackerID, arena - east * 2000, creep, creepID)
    WaitForEnemyHero()
    StartAttack(hero, GetHeroID(object), enemy:GetHeroUnit(), GetHeroID(enemy))

    local damage, health, time = object.attack.GetDamage(attacker, creep), creep:GetHealth(), HoN.GetGameTime()
    local soon, later = time + 3000, time + 6000
    local lowest, highest = object.forecast.GetHealth(creep, soon)
    local laterLowest, laterHighest = object.forecast.GetHealth(creep, later)
    local _, quietHighest = object.forecast.GetHealth(creep, later, object.forecast.LeaveOutPlayers())

    ExpectAtLeast('the highest health of the creep while the hero draws the attacker', highest, health - 1.5 * damage)
    ExpectAtMost('the lowest health of the creep once the attacker is back', laterLowest, health - 1.5 * damage)
    ExpectAtMost('the highest health of the creep if the hero does not strike again', quietHighest, health - 1.5 * damage)

    -- The Hero Attacks Only Once
    WaitFor('the launch', 5, function() return not IsSwinging(hero) end)
    Testing.Stun(GetHeroID(object), 60000)
    WaitUntil(soon)
    ExpectHealthBetween('the health of the creep that the attacker has left', creep, lowest, highest)
    WaitUntil(later)
    ExpectHealthBetween('the health of the creep that the attacker has come back to', creep, laterLowest, laterHighest)

    -- By Now, What The Hero Did Is Too Long Ago To Draw Anybody
    Testing.Refresh(creepID)
    coroutine.yield()
    object.forecast.Look()
    health, later = creep:GetHealth(), HoN.GetGameTime() + 3000
    lowest, highest = object.forecast.GetHealth(creep, later)
    ExpectAtMost('the highest health of the creep long after the attack of the hero', highest, health - 1.5 * damage)
    WaitUntil(later)
    ExpectHealthBetween('the health of the creep long after the attack of the hero', creep, lowest, highest)

    Testing.Delete(attackerID)
    Testing.Delete(creepID)
end

-- From Here, A Hero Does Not Draw A Ranged Creep In The East With Its Swing, And The Creep Hardly Has To Turn To It; The Forecast Knows Of Neither
local drawingPlace = arena + Vector3.Create(-80, -120)

function checks.Hero_Who_Attacks_A_Hero_May_Stop_Or_Go_On_Whatever_The_Other_One_Does()
    local hero, enemy = object:GetHeroUnit(), GetBots(GetEnemyTeam())[1]
    local heroID, enemyID = GetHeroID(object), GetHeroID(enemy)

    ClearMap()

    -- One Of The Two Goes On, And The Other One Stops
    for _, stoppingID in ipairs { enemyID, heroID } do
        ResetHeroes()

        local creep, creepID = SpawnCreep(object:GetTeam(), 'Melee', arena)
        local attacker, attackerID = SpawnCreep(GetEnemyTeam(), 'Ranged', arena + east * 400)

        Testing.Stun(creepID, 60000)
        AttackOnTheWay(enemy, attacker, attackerID, arena - east * 2000, creep, creepID)

        PutHero(object, drawingPlace)
        PutHero(enemy, arena + Vector3.Create(400, 200))

        local enemyHero = WaitForEnemyHero()

        -- Else One Of Them Swings Later, And The Two Never Swing At The Same Time
        WaitFor('both heroes to be ready', 5, function() return IsReady(hero) and IsReady(enemyHero) end)

        -- The Enemy Hero Attacks The Same Creep, And The Own Hero Has The Ranged Creep Turn To It
        Testing.OrderAttack(heroID, enemyID)
        Testing.OrderAttack(enemyID, creepID)
        WaitFor('the swings of the heroes', 5, function() return IsSwinging(hero) and IsSwinging(enemyHero) end)
        object.forecast.Look()

        local later = HoN.GetGameTime() + 5500
        local lowest, highest = object.forecast.GetHealth(creep, later)

        Testing.Stun(stoppingID, 60000)
        WaitUntil(later)
        ExpectHealthBetween('the health of the creep when ' .. (stoppingID == heroID and 'the own' or 'the enemy') .. ' hero has stopped', creep, lowest, highest)

        Testing.Delete(attackerID)
        Testing.Delete(creepID)
    end
end

function checks.Hits_Of_The_Bot_Count_Whether_Or_Not_An_Enemy_Goes_On_Attacking_It()
    local enemy = GetBots(GetEnemyTeam())[1]
    local heroID, enemyID = GetHeroID(object), GetHeroID(enemy)

    ClearMap()

    -- The Weakest Hit Lands While The Enemy Hero Goes On, Or The Hardest One After It Has Stopped
    for _, isStopping in ipairs { false, true } do
        ResetHeroes()
        PutHero(object, arena + Vector3.Create(400, 200))

        local target, targetID = SpawnCreep(GetEnemyTeam(), 'Melee', arena)
        local attacker, attackerID = SpawnCreep(object:GetTeam(), 'Ranged', arena + east * 400)

        Testing.Stun(targetID, 60000)
        Testing.Stun(heroID, 60000)
        AttackOnTheWay(object, attacker, attackerID, arena - east * 2000, target, targetID)

        PutHero(enemy, drawingPlace)

        local enemyHero = WaitForEnemyHero()

        -- The Enemy Hero Has The Ranged Creep Turn Away From The Creep That The Bot Thinks Of Hitting
        Testing.OrderAttack(enemyID, heroID)
        WaitFor('the swing of the enemy hero', 5, function() return IsSwinging(enemyHero) end)
        object.forecast.Look()

        local time = HoN.GetGameTime()
        local later = time + 5500
        local future = object.forecast.TryHits { { target = target, time = time + 1000, lowest = 20, highest = 80 } }
        local lowest, highest = object.forecast.GetHealth(target, later, future)

        if isStopping then
            Testing.Stun(enemyID, 60000)
        end

        WaitUntil(time + 1000)
        Testing.DamageEntity(targetID, isStopping and 80 or 20)
        WaitUntil(later)
        ExpectHealthBetween('the health of the target when the enemy hero has ' .. (isStopping and 'stopped' or 'gone on'), target, lowest, highest)

        Testing.Delete(attackerID)
        Testing.Delete(targetID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainFlintBeastwoodBot@5 bots2:BrainGlaciusBot@5
function checks.Shot_That_Is_Shown_As_Two_Projectiles_Is_One_Hit()
    ClearMap()
    ResetHeroes()
    PutHero(object, arena)

    local hero, heroID = object:GetHeroUnit(), GetHeroID(object)

    -- With The Hollowpoint Shells, Some Of The Hero's Shots Are Shown As Two Projectiles
    local shells = hero:GetAbility(1)

    Testing.LevelUp(heroID)
    coroutine.yield()
    shells:LevelUp()
    WaitFor('the hero to learn the shells', 5, function() return shells:GetLevel() > 0 end)

    local creep, creepID = SpawnCreep(GetEnemyTeam(), 'Siege', arena + east * 500)
    local doubleCount = 0

    Testing.Stun(creepID, 600000)
    StartAttack(hero, heroID, creep, creepID)

    for _ = 1, 40 do
        WaitFor('the launch', 5, function() return not IsSwinging(hero) end)

        local formerHealth, shownCount, forecasts = creep:GetHealth(), 0, {}

        WaitFor('the hit', 5, function()
            if creep:GetHealth() < formerHealth - rounding then
                return true
            end

            local count = 0

            for _, projectile in ipairs(HoN.GetProjectiles(arena, 1000)) do
                count = projectile.target == creep and count + 1 or count
            end

            shownCount = math.max(shownCount, count)
            object.forecast.Look()
            table.insert(forecasts, { object.forecast.GetHealth(creep, HoN.GetGameTime() + 500) })
        end)

        local lowestDamage, highestDamage = object.attack.GetDamage(hero, creep)

        -- The Shells Add Something To The Hit That No Call Tells, But Far Less Than Another Hit Would
        local added = shownCount > 1 and lowestDamage / 2 or 0

        for _, bounds in ipairs(forecasts) do
            ExpectAtLeast('the lowest health that is forecast after a shot', bounds[1], formerHealth - highestDamage - rounding)
            ExpectHealthBetween('the health after a shot that was shown as ' .. shownCount .. ' at most', creep, bounds[1] - added, bounds[2])
        end

        doubleCount = shownCount > 1 and doubleCount + 1 or doubleCount

        if doubleCount == 3 then
            break
        end

        Testing.Refresh(creepID)
        WaitFor('the next swing', 5, function() return IsSwinging(hero) end)
    end

    Expect('how many shots were shown as more than one projectile', doubleCount, 3)
    Testing.Delete(creepID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Own_Swing_Does_Not_Change_What_Comes_Without_Players()
    ClearMap()
    ResetHeroes()
    PutHero(object, arena - Vector3.Create(0, 300))

    local hero, forecast = object:GetHeroUnit(), object.forecast
    local walker, walkerID = SpawnCreep(object:GetTeam(), 'Melee', arena - east * 600)
    local target, targetID = SpawnCreep(GetEnemyTeam(), 'Melee', arena + east * 150)

    Testing.Stun(targetID, 60000)
    WalkToAttack(walker, walkerID, targetID)

    local later = HoN.GetGameTime() + 3500
    local lowest, highest = forecast.GetHealth(target, later, forecast.LeaveOutPlayers())

    StartAttack(hero, GetHeroID(object), target, targetID)

    local swingingLowest, swingingHighest = forecast.GetHealth(target, later, forecast.LeaveOutPlayers())

    DeleteAll { walkerID, targetID }
    ExpectAtMost('the lowest health after the hits of the walker', lowest, target:GetMaxHealth() - 10)
    ExpectAtMost('how far apart the lowest healths are', math.abs(lowest - swingingLowest), 3)
    ExpectAtMost('how far apart the highest healths are', math.abs(highest - swingingHighest), 3)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_Of_Either_Side_May_Arrive_Late()
    ClearMap()
    ResetHeroes()
    PutHero(object, arena - Vector3.Create(0, 300))

    for _, team in ipairs { object:GetTeam(), GetEnemyTeam() } do
        local otherTeam = team == object:GetTeam() and GetEnemyTeam() or object:GetTeam()
        local walker, walkerID = SpawnCreep(team, 'Melee', arena - east * 400)
        local target, targetID = SpawnCreep(otherTeam, 'Melee', arena + east * 150)

        Testing.Stun(targetID, 60000)
        WalkToAttack(walker, walkerID, targetID)
        ExpectAtLeast('how open the health of a creep is while one of team ' .. team .. ' walks to it', GetWidestGap(target, 5000), object.attack.GetDamage(walker, target) - 1)
        DeleteAll { walkerID, targetID }
        coroutine.yield()
        coroutine.yield()
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Tower_Of_Either_Side_May_Notice_A_Creep_Late()
    ClearMap()
    ResetHeroes()

    for _, team in ipairs { object:GetTeam(), GetEnemyTeam() } do
        local otherTeam = team == object:GetTeam() and GetEnemyTeam() or object:GetTeam()
        local tower = GetTower(team)
        local place = tower:GetPosition()
        local direction = Vector3.Normalize(arena - place)

        PutHero(object, place + direction * 1500)

        local creep, creepID = SpawnCreep(otherTeam, 'Siege', place + direction * 1100)

        Testing.Stun(creepID, 60000)

        -- The Tower Looks Around Now And Then, Which Can Happen Before The Bot Sees The Creep Beside It
        WaitFor('the tower of team ' .. team .. ' not to have noticed the creep that stands by it', 10, function()
            Testing.SetPosition(creepID, place.x + direction.x * 1100, place.y + direction.y * 1100)
            WaitUntil(HoN.GetGameTime() + 2000)
            Testing.SetPosition(creepID, place.x + direction.x * 400, place.y + direction.y * 400)

            -- The Bot Takes The Leap For Walking Until It Has Looked Twice Since
            for _ = 1, 4 do
                coroutine.yield()
            end

            object.forecast.Look()

            return tower:GetAttackTiming() ~= nil and tower:GetAttackTarget() == nil
        end)

        ExpectAtLeast('how open the health of a creep is when it comes to a tower of team ' .. team, GetWidestGap(creep, 3000), object.attack.GetDamage(tower, creep) - 1)
        Testing.Delete(creepID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Shot_At_A_Creep_That_Walks_Away_Lands_When_Forecast()
    ClearMap()
    ResetHeroes()
    PutHero(object, arena - Vector3.Create(0, 600))

    local creep, creepID = SpawnCreep(object:GetTeam(), 'Siege', arena)
    local attacker, attackerID = SpawnCreep(GetEnemyTeam(), 'Ranged', arena - east * 400)

    StartAttackOnceSeen(attacker, attackerID, creep, creepID)
    Testing.OrderMove(creepID, arena.x + 2000, arena.y)
    WaitFor('the launch', 5, function() return not IsSwinging(attacker) end)

    local health, damage, landingTimes = creep:GetHealth(), object.attack.GetDamage(attacker, creep), {}

    -- Goes Only By The Looks That The Bot Takes By Itself, Between Which Two Steps Lie
    for _ = 1, 3 do
        coroutine.yield()
    end

    while creep:GetHealth() > health - damage / 2 do
        local time = HoN.GetGameTime()

        repeat
            time = time + object.attack.stepLength
        until object.forecast.GetHealth(creep, time) < health - damage / 2

        table.insert(landingTimes, time)
        coroutine.yield()
    end

    ExpectAtLeast('for how many steps the shot flies', #landingTimes, 5)

    for step, time in ipairs(landingTimes) do
        ExpectAtMost('how far off the forecast in step ' .. step .. ' was', math.abs(time - HoN.GetGameTime()), object.attack.stepLength)
    end

    Testing.Delete(attackerID)
    Testing.Delete(creepID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Shot_Under_Another_Name_Counts_Once_Between_Two_Looks()
    local GetProjectiles = HoN.GetProjectiles

    ClearMap()
    ResetHeroes()
    PutHero(object, arena - Vector3.Create(0, 600))

    local creep, creepID = SpawnCreep(object:GetTeam(), 'Siege', arena)

    Testing.Stun(creepID, 60000)

    -- An Item Or An Ability Can Give An Attack Another Projectile
    Replace(HoN, 'GetProjectiles', function(...)
        local projectiles = GetProjectiles(...)

        for _, projectile in ipairs(projectiles) do
            projectile.typeName = 'Projectile_Of_The_Check'
        end

        return projectiles
    end)

    -- The Launch Can Fall On A Step In Which The Bot Looks Around, Or On One Before It, And An Attacker Whose Projectile Is Known By Its New Name Proves Nothing
    for index = 1, 6 do
        local attacker, attackerID = SpawnCreep(GetEnemyTeam(), 'Ranged', arena + east * 450)

        for _ = 1, index do
            coroutine.yield()
        end

        StartAttackOnceSeen(attacker, attackerID, creep, creepID)
        WaitFor('launch ' .. index, 5, function() return not IsSwinging(attacker) end)

        local health, damage = creep:GetHealth(), object.attack.GetDamage(attacker, creep)

        for _ = 1, 3 do
            coroutine.yield()
            ExpectAtLeast('the lowest health after launch ' .. index, object.forecast.GetHealth(creep, HoN.GetGameTime() + 700), health - 1.5 * damage)
        end

        Testing.Delete(attackerID)
        WaitUntil(HoN.GetGameTime() + 1000)
    end

    Testing.Delete(creepID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Bots_Look_Together_In_Every_Second_Step_Unless_Their_Hero_Is_Attacked()
    local bots = GetBots(object:GetTeam())
    local enemy = GetBots(GetEnemyTeam())[1]
    local frameCount = 20
    local counts, turns

    -- Counts For Some Frames How Often Each Bot Looks, And Notes Whether That Is In The Even Or In The Odd Ones
    local function CountLooks()
        counts, turns = { 0, 0 }, {}

        for _ = 1, frameCount do
            coroutine.yield()
        end
    end

    ClearMap()
    ResetHeroes()

    -- The Hero That Is Attacked Is Out Of The Way Of The Other One
    PutHero(bots[1], arena)
    PutHero(bots[2], arena + Vector3.Create(0, 300))

    for index, bot in ipairs(bots) do
        local Look = bot.forecast.Look

        Replace(bot.brain, 'Plan', function() end)

        Replace(bot.forecast, 'Look', function()
            counts[index] = counts[index] + 1
            turns[HoN.GetGameTime() % (2 * bot.attack.stepLength)] = true
            Look()
        end)
    end

    CountLooks()
    CountLooks()

    Expect('how often the first bot looks while nothing happens', counts[1], frameCount / 2)
    Expect('how often the second bot looks while nothing happens', counts[2], frameCount / 2)
    Expect('whether they look in different frames', next(turns, next(turns)) ~= nil, false)

    PutHero(enemy, arena + east * 400)
    StartAttack(enemy:GetHeroUnit(), GetHeroID(enemy), bots[1]:GetHeroUnit(), GetHeroID(bots[1]))
    CountLooks()
    CountLooks()

    Expect('how often the bot looks whose hero is attacked', counts[1], frameCount)
    Expect('how often the other one looks, which sees the same units', counts[2], frameCount)

    PutHero(bots[2], object.map.GetLanePosition('middle', 0))
    CountLooks()
    CountLooks()

    Expect('how often the bot looks whose hero is attacked, far away from the other one', counts[1], frameCount)
    Expect('how often the other one looks far away', counts[2], frameCount / 2)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Scene_Is_Over_Once_A_Partner_Has_Looked_At_The_Same_Units()
    local first, second = unpack(GetBots(object:GetTeam()))

    ClearMap()
    ResetHeroes()

    -- The Bots Look Only When The Check Has Them Do So
    for _, bot in ipairs { first, second } do
        Replace(bot.brain, 'Observe', function() end)
        Replace(bot.brain, 'Plan', function() end)
    end

    -- Two Heroes That Are Farther Apart Than Those Who Share A Scene Can See The Same Units, Until One Of Them Is On The Other Side Of The Map
    for _, case in ipairs { { place = arena + east * 1000, isKnown = false }, { place = object.map.GetLanePosition('middle', 0), isKnown = true } } do
        PutHero(first, arena)
        PutHero(second, case.place)

        local distance = Vector3.Distance2D(arena, case.place)

        first.forecast.Look()
        Expect('whether the bot knows what it has just seen, with a partner ' .. distance .. ' away', first.forecast.GetScene() ~= nil, true)
        coroutine.yield()
        Expect('whether it still knows that a step later', first.forecast.GetScene() ~= nil, true)
        second.forecast.Look()
        Expect('whether it still knows that once the partner has looked, ' .. distance .. ' away', first.forecast.GetScene() ~= nil, case.isKnown)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainPredatorBot@5|BrainGlaciusBot@4|BrainFlintBeastwoodBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Bots_Near_Each_Other_Share_A_Forecast()
    local bots = GetBots(object:GetTeam())
    local GetUnitsInRadius = HoN.GetUnitsInRadius
    local lookCount = 0

    Replace(HoN, 'GetUnitsInRadius', function(...)
        lookCount = lookCount + 1

        return GetUnitsInRadius(...)
    end)

    local function CountLooks()
        lookCount = 0

        for _, bot in ipairs(bots) do
            bot.forecast.Look()
        end

        return lookCount
    end

    ClearMap()
    ResetHeroes()

    -- The Bots Look Only When The Check Has Them Do So
    for index, bot in ipairs(bots) do
        PutHero(bot, arena + east * 50 * index)
        Replace(bot.brain, 'Observe', function() end)
        Replace(bot.brain, 'Plan', function() end)
    end

    coroutine.yield()
    Expect('how often five bots at one place look around', CountLooks(), 1)

    local creep, creepID = SpawnCreep(GetEnemyTeam(), 'Melee', arena + east * 800)

    coroutine.yield()
    CountLooks()

    for _, bot in ipairs(bots) do
        ExpectAtLeast('the health that ' .. bot:GetName() .. ' forecasts', bot.forecast.GetHealth(creep, HoN.GetGameTime() + 1000), creep:GetHealth() - rounding)
    end

    Testing.Delete(creepID)

    PutHero(bots[1], object.map.GetLanePosition('middle', 0))
    coroutine.yield()
    Expect('how often they look around once one of them is far away', CountLooks(), 2)
end

function checks.Nothing_Is_Forecast_That_A_Bot_Cannot_Know()
    local forecast = object.forecast
    local tower

    ClearMap()
    ResetHeroes()
    PutHero(object, arena)

    local creep, creepID = SpawnCreep(GetEnemyTeam(), 'Ranged', arena + east * 400)

    for _, building in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, buildings + alive)) do
        if building:IsTower() then
            tower = building
        end
    end

    local function GetHealthIn(unit, duration)
        forecast.Look()

        return forecast.GetHealth(unit, HoN.GetGameTime() + duration)
    end

    Expect('whether the health of the creep is known', GetHealthIn(creep, 1000) ~= nil, true)
    Expect('when the creep dies that nobody attacks', forecast.GetDeathTime(creep), nil)
    Expect('the health of the creep after the forecast', GetHealthIn(creep, 6050), nil)
    Expect('the health of a tower', GetHealthIn(tower, 1000), nil)

    -- A Hit On A Tower Is In No Forecast, And The Forecast Without It Is Not The Answer
    local impossible = forecast.TryHits { { target = tower, time = HoN.GetGameTime() + 1000, lowest = 10, highest = 10 } }

    Expect('the health of the creep after a hit on a tower', forecast.GetHealth(creep, HoN.GetGameTime() + 1000, impossible), nil)
    Expect('when the creep dies after a hit on a tower', forecast.GetDeathTime(creep, impossible), false)

    local future = forecast.TryHits { { target = creep, time = HoN.GetGameTime() + 1000, lowest = 10, highest = 10 } }

    Expect('whether the health after a hit is known', forecast.GetHealth(creep, HoN.GetGameTime() + 1000, future) ~= nil, true)

    -- Even If The Bot Has Not Looked Again Since
    Replace(object.brain, 'Observe', function() end)
    Replace(object.brain, 'Plan', function() end)
    coroutine.yield()
    coroutine.yield()
    Expect('the health after no hit at all without another look', forecast.GetHealth(creep, HoN.GetGameTime() + 1000, forecast.TryHits {}), nil)
    Expect('the health after a hit that was tried in an earlier step', forecast.GetHealth(creep, HoN.GetGameTime() + 1000, future), nil)
    Expect('the death after a hit that was tried in an earlier step', forecast.GetDeathTime(creep, future), false)

    -- The Forecast Remembers Whom An Attacker Attacked That Has Gone Out Of Sight
    StartAttack(creep, creepID, object:GetHeroUnit(), GetHeroID(object))
    PutHero(object, object.map.GetLanePosition('middle', 0))
    WaitFor('the creep to go out of sight', 5, function() return creep:GetPosition() == nil end)
    Expect('the health of a creep that nobody sees', GetHealthIn(creep, 1000), nil)
    Expect('when a creep that nobody sees dies', forecast.GetDeathTime(creep), false)

    PutHero(object, arena)
    WaitFor('the creep to come into sight', 5, function() return creep:GetPosition() ~= nil end)
    Testing.Kill(GetHeroID(object))
    WaitFor('the hero to die', 1, function() return not object:GetHeroUnit():IsAlive() end)
    Expect('the health of a creep while the hero is dead', GetHealthIn(creep, 1000), nil)
    Expect('the health after no hit at all while the hero is dead', forecast.GetHealth(creep, HoN.GetGameTime() + 1000, forecast.TryHits {}), nil)

    Testing.RespawnHero(GetHeroID(object))
    Testing.Delete(creepID)
end
