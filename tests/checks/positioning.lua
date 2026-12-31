-- Checks Of Where A Hero Stands Until Its Next Swing

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, ReplaceHealth, ReplaceHero, ClearMap, ResetHeroes = checking.Expect, checking.WaitFor, checking.Replace, checking.ReplaceHealth, checking.ReplaceHero, checking.ClearMap, checking.ResetHeroes
local WaitForLook, SpawnCreep, LowerHealth, GetBots, GetEnemyTeam, GetHeroID, arena = checking.WaitForLook, checking.SpawnCreep, checking.LowerHealth, checking.GetBots, checking.GetEnemyTeam, checking.GetHeroID, checking.arena

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, buildings, alive = 0x01, 0x02, 0x20

local east, north = Vector3.Create(1, 0), Vector3.Create(0, 1)

-- Clears The Map For This Bot, Whose Hero Then Stands Somewhere With All Its Health, While All Other Heroes Stay In Their Bases, And Has It Take The Creeps To Meet Where The Check Says
local function PutHero(player, position, GetMeeting)
    ClearMap()
    Replace(player.map, 'GetCreepMeeting', GetMeeting)

    return (ResetHeroes { player = player, position = position })
end

-- Returns The Outermost Tower Of The Enemy On The Middle Lane, And The Direction From It Along The Lane To The Bot's Own Base
local function GetEnemyTower()
    local map = object.map

    for _, building in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, buildings + alive)) do
        if building:IsTower() and building:GetTeam() == GetEnemyTeam() and building:GetLevel() == 1 then
            local distance = map.GetLaneDistance('middle', building:GetPosition())

            if Vector3.Distance2D(map.GetLanePosition('middle', distance), building:GetPosition()) < 500 then
                return building, Vector3.Normalize(map.GetLanePosition('middle', distance - 1000) - building:GetPosition())
            end
        end
    end
end

local function WaitUntil(time)
    WaitFor('the time to pass', 30, function() return HoN.GetGameTime() >= time end)
end

-- Waits Until The Bot Has Weighed What Has Just Changed, Since Its Next Look Can Still Go By What It Saw A Moment Before
local function LookAround()
    WaitForLook(object)
    WaitForLook(object)
end

-- Expects That It Costs The Hero Something To Be At A Place For This Long, In Milliseconds, Although Nobody Would Hit It There At First
local function ExpectLoss(name, place, duration)
    LookAround()

    local now = HoN.GetGameTime()

    Expect('whether it costs something ' .. name, object.danger.GetLoss(place.x, place.y, now, now + (duration or 2000)) > 0, true)
end

-- Returns How Far From The Middle Of A Creep Of The Jungle The Middle Of The Hero Is When The Creep Just Notices It
local function GetNoticingReach(creep, hero)
    return object.attack.GetNoticingRanges(creep) + (creep:GetBoundsRadius() + hero:GetBoundsRadius()) * object.attack.cornerDistance
end

-- Puts The Hero Where A Creep Of The Jungle That Stands At A Place Just Notices It, And Waits Until The Bot Knows That The Creep Comes
local function LureCreep(hero, creep, post)
    local reach = GetNoticingReach(creep, hero)

    -- The Bot Has To See The Creep Before It Can Tell That The Creep Walks, Which Would Take Too Long Once The Creep Is On Its Way
    Testing.SetPosition(GetHeroID(object), post.x - reach - 100, post.y)
    WaitFor('the creep to come into sight', 5, function() return creep:GetHealth() ~= nil end)
    LookAround()
    Testing.SetPosition(GetHeroID(object), post.x - reach + 20, post.y)
    WaitFor('the creep to notice the hero', 2, function() return creep:GetHealth() ~= nil and Vector3.Distance2D(creep:GetPosition(), post) > 10 end)
    WaitFor('the hero to notice the creep', 0.5, function() return object.danger.IsChased() end)
end

-- Returns How Much Less Damage The Hero Takes On Average When It Runs Away From A Creep In The East Than When It Runs Past It, And How Much It Takes Then
local function CompareWays(hero)
    local place = hero:GetPosition()
    local _, near = object.danger.GetDamageOnWay({ place, place + east * 900 }, HoN.GetGameTime())
    local _, away = object.danger.GetDamageOnWay({ place, place - east * 900 }, HoN.GetGameTime())

    return near - away, away
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Never_Stands_Under_An_Enemy_Tower_For_Nothing()
    local tower, direction = GetEnemyTower()
    local meeting = tower:GetPosition() + direction * 300

    for index, bot in ipairs(GetBots(object:GetTeam())) do
        local hero = PutHero(bot, tower:GetPosition() + direction * 1800, function() return Vector3.Create(meeting.x, meeting.y) end)
        local nearest = math.huge

        -- The Weaker Bot Would Stand As Much Nearer To The Tower As Its Level Allows
        if index == 2 then
            Replace(bot.levels, 'GetDistanceError', function() return direction * -300 end)
        end

        for _ = 1, 200 do
            coroutine.yield()
            nearest = math.min(nearest, Vector3.Distance2D(hero:GetPosition(), tower:GetPosition()))

            if bot.map.IsUnderEnemyTower(hero:GetPosition(), hero) then
                error(bot:GetName() .. ' walks under the tower, up to ' .. nearest .. ' away from it')
            elseif bot.brain.destination ~= nil and bot.map.IsUnderEnemyTower(bot.brain.destination, hero) then
                error(bot:GetName() .. ' wants to stand under the tower')
            end
        end

        if nearest > 1500 then
            error(bot:GetName() .. ' comes no nearer to the tower than ' .. nearest)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Never_Walks_Past_An_Enemy_Tower_For_Nothing()
    local tower, direction = GetEnemyTower()
    local position = tower:GetPosition()

    -- Behind The Tower, Where It Does Not Reach The Hero Any More
    local meeting = position - direction * 1500
    local hero = PutHero(object, position + direction * 1400, function() return Vector3.Create(meeting.x, meeting.y) end)

    for _ = 1, 160 do
        coroutine.yield()

        if object.map.IsUnderEnemyTower(hero:GetPosition(), hero) then
            error('the hero walks under the tower on its way to a place behind it')
        end
    end

    local front, beyond = position + direction * 950, position - direction * 950
    local side

    for angle = 80, 120, 10 do
        for _, turn in ipairs { math.rad(angle), math.rad(-angle) } do
            local place = position + Vector3.Create(direction.x * math.cos(turn) - direction.y * math.sin(turn), direction.y * math.cos(turn) + direction.x * math.sin(turn)) * 950

            side = side or HoN.IsWalkable(place) and place or nil
        end
    end

    ExpectLoss('to go behind the tower', beyond)
    PutHero(object, beyond, function() return Vector3.Create(beyond.x, beyond.y) end)
    ExpectLoss('to stay behind the tower', beyond)

    -- On Its Way, The Hero Would Soon Be Where It Can Go On Without A Loss
    ResetHeroes { position = side }
    ExpectLoss('to walk from the side of the tower to its front', front)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Does_Not_Go_Behind_A_Tower_That_Creeps_Keep_Busy()
    local tower, direction = GetEnemyTower()
    local position = tower:GetPosition()
    local behind = position - direction * 900

    -- Behind The Tower, With No Place In Front Of It That Is Near
    local meeting = position - direction * 700

    -- Returns The Hero At This Place, And Two Creeps That The Tower Attacks First
    local function PutHeroAndGuards(place)
        local hero, guards = PutHero(object, position + direction * 1400, function() return Vector3.Create(meeting.x, meeting.y) end), {}

        for index = 1, 2 do
            guards[index] = SpawnCreep(object:GetTeam(), 'Melee', position + direction * 450 + Vector3.Create(-direction.y, direction.x) * (index * 200 - 300))
        end

        -- The Tower Goes On With Whom It Attacks First, And Would Take The Hero If It Looked Around Before The Creeps Are There
        WaitFor('the tower to attack one of the creeps', 5, function() return tower:GetAttackTarget() == guards[1] or tower:GetAttackTarget() == guards[2] end)
        Testing.SetPosition(GetHeroID(object), place.x, place.y)
        coroutine.yield()
        coroutine.yield()

        return hero, guards
    end

    -- The Creeps Do Not Live For Ever, And Then The Hero Would Not Get Away Any More
    PutHeroAndGuards(behind)
    ExpectLoss('to stay behind the busy tower for no time at all', behind, 0)

    local hero, guards = PutHeroAndGuards(position + direction * 300)
    local health = hero:GetHealth()

    ExpectLoss('to go behind the busy tower', behind)
    ExpectLoss('to go behind the busy tower where it still reaches the hero', position - direction * 650)

    local function IsBusy()
        for _, guard in ipairs(guards) do
            if guard:IsValid() and guard:IsAlive() then
                return true
            end
        end

        return false
    end

    -- The Tower Kills The Creeps One After The Other, And Then Nobody Keeps It Busy Any More
    WaitFor('the tower to kill the creeps', 40, function()
        local place = hero:GetPosition()

        if Vector3.Dot(place - position, direction) < 0 then
            error('the hero goes behind the tower')
        end

        return not IsBusy()
    end)

    WaitUntil(HoN.GetGameTime() + 3000)
    Expect('whether the hero is under the tower', object.map.IsUnderEnemyTower(hero:GetPosition(), hero), false)
    Expect('whether the tower has hit the hero more than once', hero:GetHealth() < health - 120, false)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_Is_Worth_A_Hit_From_A_Tower_But_Not_Death()
    local tower, direction = GetEnemyTower()
    local start = tower:GetPosition() + direction * 1000

    -- The Hero Never Goes Home, As On A Map Where Nothing Heals It
    Replace(object.health, 'GetWell', function() return false end)

    -- The Gold Of A Creep Alone Is Not Worth A Hit Of A Tower
    Replace(object.farming.shared, 'GetWorth', function() return 105 end)

    -- The Hero Reaches The Creep Only From Under The Tower, Which Has Nobody Else To Attack; A Hit Of The Tower Leaves The Hero Some Health In The First Case, And None In The Second One
    for _, case in ipairs { { health = 1, isTaken = true }, { health = 0.1, isTaken = false } } do
        local hero = PutHero(object, start, function() return start end)
        local creep, creepID = SpawnCreep(GetEnemyTeam(), 'Melee', tower:GetPosition() + direction * 150)
        local kills = hero:GetCreepKills()

        LowerHealth(hero, GetHeroID(object), hero:GetMaxHealth() * case.health)
        LowerHealth(creep, creepID, object.attack.GetDamage(hero, creep) * 0.8)

        for _ = 1, 120 do
            coroutine.yield()

            if not case.isTaken and object.map.IsUnderEnemyTower(hero:GetPosition(), hero) then
                error('a hero that has ' .. hero:GetHealth() .. ' health left walks under a tower')
            end
        end

        Expect('how many creeps a hero takes with a share of its health of ' .. case.health, hero:GetCreepKills() - kills, case.isTaken and 1 or 0)
        Expect('whether it lives', hero:IsAlive(), true)
        Expect('whether it is still under the tower', object.map.IsUnderEnemyTower(hero:GetPosition(), hero), false)

        if not case.isTaken then
            Testing.Delete(creepID)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Place_Under_A_Tower_Is_Judged_For_The_Whole_Stay()
    local tower, direction = GetEnemyTower()
    local start = tower:GetPosition() + direction * 1500
    local place = tower:GetPosition() + direction * 600
    local GetDeathTime = object.forecast.GetDeathTime
    local deathTime

    PutHero(object, start, function() return start end)

    local creep, creepID = SpawnCreep(object:GetTeam(), 'Melee', tower:GetPosition() + direction * 300)

    Replace(object.forecast, 'GetDeathTime', function(unit)
        if unit == creep and deathTime == nil then
            return false
        elseif unit == creep then
            return deathTime, deathTime
        end

        return GetDeathTime(unit)
    end)

    WaitFor('the tower to attack the creep', 5, function() return tower:GetAttackTarget() == creep end)

    -- The Tower Is Busy With The Creep, And Turns To The Hero Once The Creep Is Dead, Which It Can Be At Any Moment If The Forecast Cannot Tell About It
    for _, case in ipairs { { life = 5000, isHit = false }, { life = 1000, isHit = true }, { isHit = true } } do
        local now = HoN.GetGameTime()

        local fate = case.life ~= nil and 'lives for ' .. case.life .. ' milliseconds' or 'dies at a time that nobody knows'

        deathTime = case.life ~= nil and now + case.life or nil
        WaitUntil(now + 300)
        now = HoN.GetGameTime()
        Expect('whether a stay of two seconds costs something, when the creep ' .. fate, object.danger.GetLoss(place.x, place.y, now, now + 2000) > 0, case.isHit)

        -- The Hero Gets To The Tower As Late When The Way Has A Corner
        local _, straight = object.danger.GetDamageOnWay({ start, tower:GetPosition() + direction * 500 }, now)
        local _, cornered = object.danger.GetDamageOnWay({ start, tower:GetPosition() + direction * 900, tower:GetPosition() + direction * 500 }, now)

        Expect('whether a corner on a straight way changes the damage, when the creep ' .. fate, math.abs(straight - cornered) < 1, true)
        Expect('whether the tower turns to the hero on its way', straight > 0, case.isHit)

        -- A Tower Does Not Go Along With The Hero
        local _, limited = object.danger.GetDamageOnWay({ start, tower:GetPosition() + direction * 500 }, now, 0)

        Expect('how much less damage the tower does when nobody goes along with the hero for long', straight - limited, 0)
        Expect('whether the tower hits the hero where it stands, far away', object.danger.GetQuietTime(2000) < 2000, false)
    end

    -- A Place Out Of The Reach Of The Tower Costs Nothing
    Expect('what it costs to stand far away', object.danger.GetLoss(start.x, start.y, HoN.GetGameTime(), HoN.GetGameTime() + 5000), 0)
    Testing.Delete(creepID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@5|BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Tower_Counts_For_Every_Bot_Around_It()
    local tower, direction = GetEnemyTower()
    local position = tower:GetPosition()
    local front = position + direction * 1000
    local bots = GetBots(object:GetTeam())
    local far

    -- From Here, The Second Bot Sees The Tower Too, But Does Not Take The Two Others Into Account
    for angle = 100, 170, 10 do
        for _, turn in ipairs { math.rad(angle), math.rad(-angle) } do
            local place = position + Vector3.Create(direction.x * math.cos(turn) - direction.y * math.sin(turn), direction.y * math.cos(turn) + direction.x * math.sin(turn)) * 2500

            if HoN.IsWalkable(place) and Vector3.Distance2D(place, front) > 3000 and not object.map.IsUnderEnemyTower(place, object:GetHeroUnit()) then
                far = far or place
            end
        end
    end

    PutHero(object, front, function() return Vector3.Create(front.x, front.y) end)
    Testing.SetPosition(GetHeroID(bots[2]), far.x, far.y)
    Testing.SetPosition(GetHeroID(bots[3]), front.x + direction.x * 150, front.y + direction.y * 150)

    -- All Of Them Look In The Same Step, One After The Other, And The First And The Third One Share What They See
    local start = HoN.GetGameTime() + 1000

    for _, bot in ipairs(bots) do
        local Update = bot.danger.Update

        Replace(bot.danger, 'Update', function()
            if HoN.GetGameTime() >= start then
                Update()
            end
        end)
    end

    WaitUntil(start + 200)

    for index, bot in ipairs(bots) do
        Expect('whether it costs bot ' .. index .. ' something to stand at the tower', bot.danger.GetLoss(position.x, position.y, start, start + 2000) > 0, true)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Tower_That_Nobody_Sees_Counts_Too()
    local tower, direction = GetEnemyTower()
    local start = tower:GetPosition() + direction * 2600
    local place = tower:GetPosition() + direction * 500

    PutHero(object, start, function() return Vector3.Create(start.x, start.y) end)

    -- What The Bot Has Seen Of The Tower Before Would Still Tell It How Hard That Hits
    WaitFor('the bot to forget the tower', 10, function() return object.forecast.GetScene().byUnit[tower] == nil end)
    WaitForLook(object)

    local now = HoN.GetGameTime()

    Expect('what it costs to stand under the tower', object.danger.GetLoss(place.x, place.y, now, now), math.huge)
    Expect('what it costs to walk past the tower', object.health.GetCost(object.danger.GetDamageOnWay({ start, tower:GetPosition() - direction * 1500 }, now)), math.huge)
    Expect('what it costs to stand far away', object.danger.GetLoss(start.x, start.y, now, now), 0)

    -- How Long The Hero Is In The Reach Of The Tower Tells Two Deadly Ways Apart
    local position = tower:GetPosition()
    local _, across = object.danger.GetDamageOnWay({ start, position - direction * 1500 }, now)
    local _, cornered = object.danger.GetDamageOnWay({ start, position + direction * 300, position - direction * 1500 }, now)
    local highest, out = object.danger.GetDamageOnWay({ place, start }, now)
    local _, onwards = object.danger.GetDamageOnWay({ place, position - direction * 1500 }, now)

    Expect('whether it takes time to walk past the tower', across > 0, true)
    Expect('whether a corner on a straight way changes that', math.abs(across - cornered) < 1, true)
    Expect('what it costs to walk away from under the tower', highest, math.huge)
    Expect('whether the hero is out of its reach sooner on the short way', out < onwards / 2, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Runs_Although_It_Would_Die_Everywhere()
    local tower, direction = GetEnemyTower()
    local position = tower:GetPosition()
    local start = position + direction * 150
    local hero = PutHero(object, position + direction * 1500, function() return position + direction * 300 end)
    local Act = object.brain.Act
    local guardIDs = {}

    Replace(object.health, 'UseItem', function() return false end)
    object.brain.Act = function() end
    object:Order(hero, 'Hold')

    for index = 1, 2 do
        guardIDs[index] = select(2, SpawnCreep(object:GetTeam(), 'Melee', position + direction * 450 + Vector3.Create(-direction.y, direction.x) * (index * 200 - 300)))
    end

    -- The Hero Is Under The Tower While That Is Busy With Creeps, Which Die Sooner Than Anybody Could Foresee
    WaitFor('the tower to be busy', 5, function() return tower:GetAttackTarget() ~= nil end)
    Testing.SetPosition(GetHeroID(object), start.x, start.y)

    local damage = WaitFor('the tower to come into sight', 2, function() return select(2, object.attack.GetDamage(tower, hero)) end)

    LowerHealth(hero, GetHeroID(object), damage * 1.5)
    WaitUntil(HoN.GetGameTime() + 400)
    start = hero:GetPosition()

    for _, guardID in ipairs(guardIDs) do
        Testing.Delete(guardID)
    end

    object.brain.Act = Act
    WaitUntil(HoN.GetGameTime() + 1000)

    if Vector3.Distance2D(hero:GetPosition(), start) < 150 then
        error('the hero has walked only ' .. Vector3.Distance2D(hero:GetPosition(), start) .. ' away from where it dies')
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_That_Attacks_The_Hero_Goes_Along_With_It()
    -- Open Ground With Room On All Sides
    local place = Vector3.Create(7600, 4500)
    local hero = PutHero(object, place, function() return place end)

    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')
    place = hero:GetPosition()

    -- An Earlier Check Can Have Ended In The Middle Of A Chase
    WaitFor('nobody to chase the hero any more while it is alone', 5, function() return not object.danger.IsChased() end)

    local creep, creepID = SpawnCreep(GetEnemyTeam(), 'Melee', place + north * 150)

    WaitFor('the creep to attack the hero', 5, function()
        if creep:GetAttackTarget() == hero then
            return true
        end

        Testing.OrderAttack(creepID, GetHeroID(object))
    end)

    WaitUntil(HoN.GetGameTime() + 300)

    local now = HoN.GetGameTime()
    local _, near = object.danger.GetDamageOnWay({ place, place + north * 900 }, now)
    local _, away = object.danger.GetDamageOnWay({ place, place - north * 900 }, now)

    local straight = object.danger.GetDamageOnWay({ place, place + north * 900 }, now)
    local cornered = object.danger.GetDamageOnWay({ place, place + north * 200, place + north * 400, place + north * 900 }, now)

    -- The Creep Can Count For Less Time Than The Whole Way Takes, But Not For More
    local duration = 900 / hero:GetMoveSpeed() * 1000
    local _, limited = object.danger.GetDamageOnWay({ place, place + north * 900 }, now, duration / 2)
    local _, unlimited = object.danger.GetDamageOnWay({ place, place + north * 900 }, now, duration * 2)

    Expect('how much less damage the hero takes when it runs away from the creep', near - away, 0)
    Expect('whether it takes half the damage when the creep counts for half the time', math.abs(limited / near - 0.5) < 0.01, true)
    Expect('how much more damage it takes when the creep counts for twice the time', unlimited - near, 0)
    Expect('how much more damage it takes at most when a straight way has corners', cornered - straight, 0)
    Expect('whether it takes any', away > 0, true)
    Expect('whether the creep chases the hero', object.danger.IsChased(), true)
    Testing.Delete(creepID)
    WaitUntil(HoN.GetGameTime() + 1000)
    Expect('whether somebody still does so a moment later', object.danger.IsChased(), true)
    WaitUntil(HoN.GetGameTime() + 2000)
    Expect('whether somebody still does so in the end', object.danger.IsChased(), false)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_Of_The_Jungle_Counts_Where_It_Notices_The_Hero()
    local danger = object.danger
    local hero = PutHero(object, arena, function() return arena end)
    local heroID = GetHeroID(object)
    local post = arena + east * 800

    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')

    local creep, creepID, reach

    local function PutCreep(typeName)
        creepID = Testing.SpawnUnit(typeName, -1, HoN.GetNeutralTeam(), post.x, post.y)
        creep = WaitFor('the creep to come into sight', 5, function()
            for _, unit in pairs(HoN.GetUnitsInRadius(post, 50, units + alive)) do
                return unit:GetTypeName() == typeName and unit
            end
        end)
        reach = GetNoticingReach(creep, hero)
    end

    local function GetLossAt(distance)
        local now = HoN.GetGameTime()

        return danger.GetLoss(post.x - distance, post.y, now, now + 4000)
    end

    local function GetDamagePast(distance)
        return (danger.GetDamageOnWay({ arena - north * distance, arena - north * distance + east * 1600 }, HoN.GetGameTime()))
    end

    -- One That Shoots Farther Than It Notices Somebody, And One That Has To Come Near
    for _, typeName in ipairs { 'Neutral_Dragon', 'Neutral_Catman' } do
        if creepID ~= nil then
            Testing.Delete(creepID)
            coroutine.yield()
        end

        PutCreep(typeName)
        LookAround()
        Expect('whether the forecast counts ' .. typeName, object.forecast.GetScene().byUnit[creep] ~= nil, false)
        Expect('whether it costs something to stand where ' .. typeName .. ' notices the hero', GetLossAt(reach - 50) > 0, true)
        Expect('what it costs to stand a little farther away from ' .. typeName, GetLossAt(reach + 50), 0)
        Expect('whether the hero is hit on a way that leads past ' .. typeName, GetDamagePast(reach - 50) > 0, true)
        Expect('how much damage it takes on one that leads by a little farther away from ' .. typeName, GetDamagePast(reach + 50), 0)
    end

    -- Nobody Of The Team Sees The Creep Any More, Which The Bot Remembers For A Moment, But It Matters Only To Heroes Nearby
    Testing.SetPosition(heroID, arena.x - 6000, arena.y)
    WaitFor('the creep to go out of sight', 1, function() return creep:GetHealth() == nil end)
    LookAround()
    Expect('how many creeps the bot remembers', #object.forecast.GetScene().bystanders, 1)
    Expect('what it costs a hero far away', GetLossAt(reach - 50), 0)
    Testing.SetPosition(heroID, arena.x - 1500, arena.y)
    LookAround()
    Expect('whether the creep is out of the sight of the hero', creep:GetHealth() == nil, true)
    Expect('whether it still costs something to stand at the creep a moment later', GetLossAt(reach - 50) > 0, true)
    WaitUntil(HoN.GetGameTime() + object.sight.horizon + 500)
    Expect('what it costs in the end', GetLossAt(reach - 50), 0)

    -- A Creep On Its Way To The Hero Names No Target Until It Swings
    LureCreep(hero, creep, post)
    Expect('whether the creep already aims at the hero', creep:GetAttackTarget() ~= nil, false)

    local difference, damage = CompareWays(hero)

    Expect('whether the hero takes damage when it runs away from the creep', damage > 0, true)
    Expect('how much less that is than when it runs past the creep', difference, 0)

    Testing.Delete(creepID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_Of_The_Jungle_That_Gives_Up_Is_Not_Back_In_Its_Camp_At_Once()
    local danger = object.danger
    local hero = PutHero(object, arena, function() return arena end)
    local post = arena + east * 800

    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')

    local creepID = Testing.SpawnUnit('Neutral_Catman', -1, HoN.GetNeutralTeam(), post.x, post.y)

    LureCreep(hero, WaitFor('the creep to come into sight', 5, function() return select(2, next(HoN.GetUnitsInRadius(post, 50, units + alive))) end), post)

    -- It Stands Still Before It Is Near Enough To Strike
    Testing.ApplyState(creepID, 'State_SkeletonBoss_Ability1', 60000)

    LookAround()
    WaitForLook(object)

    local difference, damage = CompareWays(hero)

    Expect('whether the hero takes damage when it runs away from the creep at first', damage > 0, true)
    Expect('how much less that is than when it runs past the creep at first', difference, 0)
    WaitFor('the bot to believe that nobody chases the hero any more', 5, function() return not danger.IsChased() end)
    Expect('whether it is better in the end to run away from the creep than past it', CompareWays(hero) > 0, true)
    Testing.Delete(creepID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_Out_Of_Sight_Does_Not_Go_On_Coming()
    local danger = object.danger
    local hero = PutHero(object, arena, function() return arena end)
    local post = arena + east * 800

    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')

    local creepID = Testing.SpawnUnit('Neutral_Catman', -1, HoN.GetNeutralTeam(), post.x, post.y)
    local creep = WaitFor('the creep to come into sight', 5, function() return select(2, next(HoN.GetUnitsInRadius(post, 50, units + alive))) end)

    LureCreep(hero, creep, post)
    Testing.SetPosition(creepID, arena.x + 6000, arena.y)
    WaitFor('the creep to go out of sight', 1, function() return creep:GetHealth() == nil end)

    -- The Bot Remembers The Creep For Longer
    WaitFor('the bot to believe that nobody chases the hero any more', (object.sight.horizon - 2000) / 1000, function() return not danger.IsChased() end)
    Expect('how many creeps the bot still remembers', #object.forecast.GetScene().bystanders, 1)
    Testing.Delete(creepID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_Of_The_Jungle_Stays_Busy_From_One_Swing_To_The_Next()
    local hero = PutHero(object, arena, function() return arena end)
    local post = arena + east * 800

    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')

    local neutralID = Testing.SpawnUnit('Neutral_Catman', -1, HoN.GetNeutralTeam(), post.x, post.y)
    local neutral = WaitFor('the creep of the jungle to come into sight', 5, function() return select(2, next(HoN.GetUnitsInRadius(post, 50, units + alive))) end)
    local creep, creepID = SpawnCreep(object:GetTeam(), 'Melee', post + north * 110)
    local swingCount, isSwinging = 0, false

    local function IsKnownAsBusy()
        local actor = object.forecast.GetScene().byUnit[neutral]

        return actor ~= nil and actor.targetUnit == creep
    end

    Testing.OrderAttack(creepID, neutralID)
    WaitFor('the bot to see the creeps fight', 5, IsKnownAsBusy)

    -- Now And Then, The Creep Of The Jungle Takes Longer Until It Goes On, And The Bot Looks Only In Every Other Step
    while swingCount < 12 do
        local isSwingingNow = neutral:GetAttackTiming().impactTime ~= nil

        swingCount = swingCount + (isSwingingNow and not isSwinging and 1 or 0)
        isSwinging = isSwingingNow
        Expect('whether the bot knows during swing ' .. swingCount .. ' whom the creep of the jungle attacks', IsKnownAsBusy(), true)
        coroutine.yield()
    end

    Testing.Delete(creepID)
    Testing.Delete(neutralID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_Of_The_Jungle_Turns_To_The_Hero_Once_Nobody_Else_Is_Left()
    local danger = object.danger
    local hero = PutHero(object, arena, function() return arena end)
    local post = arena + east * 800

    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')

    local neutralID = Testing.SpawnUnit('Neutral_Catman', -1, HoN.GetNeutralTeam(), post.x, post.y)
    local neutral = WaitFor('the creep of the jungle to come into sight', 5, function() return select(2, next(HoN.GetUnitsInRadius(post, 50, units + alive))) end)
    local creep, creepID = SpawnCreep(object:GetTeam(), 'Melee', post + north * 110)
    local reach = GetNoticingReach(neutral, hero)

    Testing.OrderAttack(creepID, neutralID)

    -- Expects Whether It Costs Something To Stand Where The Creep Of The Jungle Would Notice The Hero, And To Walk Past It There, While It Still Attacks Somebody Else
    local function ExpectDanger(name, isDangerous)
        LookAround()

        local now, actor = HoN.GetGameTime(), object.forecast.GetScene().byUnit[neutral]
        local function GetDamagePast(distance) return (danger.GetDamageOnWay({ arena - north * distance, arena - north * distance + east * 1600 }, now)) end

        -- Between Two Swings A Unit Names No Target, Which The Bot Knows Nevertheless
        Expect('whether the creep of the jungle attacks the other one ' .. name, actor ~= nil and actor.targetUnit == creep and creep:IsAlive(), true)
        Expect('whether it costs something to stand beside them ' .. name, danger.GetLoss(post.x, post.y - 200, now, now + 4000) > 0, isDangerous)
        Expect('whether the hero is hit on a way that leads past them ' .. name, GetDamagePast(200) > 0, isDangerous)
        Expect('what it costs to stand a little farther away than it notices the hero ' .. name, danger.GetLoss(post.x - reach - 50, post.y, now, now + 4000), 0)
        Expect('how much damage the hero takes on a way a little farther away ' .. name, GetDamagePast(reach + 50), 0)
    end

    WaitFor('the creeps to fight', 5, function() return neutral:GetAttackTarget() == creep end)
    ExpectDanger('while both are healthy', false)

    -- The Other One Dies From The Second Hit
    LowerHealth(creep, creepID, select(2, object.attack.GetDamage(neutral, creep)) * 1.5)
    ExpectDanger('when the other one is nearly dead', true)

    Testing.Delete(creepID)
    Testing.Delete(neutralID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Unit_Of_Unknown_Strength_Is_Deadly_Only_Where_It_Reaches()
    local danger = object.danger
    local hero = PutHero(object, arena, function() return arena end)
    local GetHit = object.sight.GetHit
    local enemy = GetBots(GetEnemyTeam())[1]

    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')

    -- Nobody Has Ever Seen What Any Of Them Does
    Replace(object.sight, 'GetHit', function(actor, foe)
        if actor.team ~= object:GetTeam() then
            return 0, math.huge
        end

        return GetHit(actor, foe)
    end)

    local function ExpectDamage(name, way, isDeadly)
        LookAround()

        local now = HoN.GetGameTime()
        local highest, average = danger.GetDamageOnWay(way, now)
        local loss = danger.GetLoss(way[2].x, way[2].y, now, now + 3000)

        Expect('the highest damage on a way ' .. name, highest, isDeadly and math.huge or 0)
        Expect('the average damage on a way ' .. name, average, isDeadly and math.huge or 0)
        Expect('what the hero loses at the end of a way ' .. name, loss, isDeadly and math.huge or 0)
    end

    for _, typeName in ipairs { 'Neutral_Catman', GetEnemyTeam() == HoN.GetLegionTeam() and 'Creep_LegionMelee' or 'Creep_HellbourneMelee' } do
        local place = arena + east * 1200
        local creepID = Testing.SpawnUnit(typeName, -1, typeName == 'Neutral_Catman' and HoN.GetNeutralTeam() or GetEnemyTeam(), place.x, place.y)

        Testing.OrderHold(creepID)
        ExpectDamage('away from ' .. typeName, { arena, arena - east * 600 }, false)
        ExpectDamage('to ' .. typeName, { arena, place }, true)
        Testing.Delete(creepID)
    end

    -- A Hero Of The Enemy Goes Along With The Hero, So Only A Way That Is Over At Once Costs Nothing
    Testing.SetPosition(GetHeroID(enemy), arena.x + 300, arena.y)
    Testing.OrderAttack(GetHeroID(enemy), GetHeroID(object))
    WaitFor('the enemy to attack the hero', 5, function() return danger.IsChased() end)

    local place = hero:GetPosition()
    local highest, average = danger.GetDamageOnWay({ place, place }, HoN.GetGameTime())

    Expect('the highest damage of a hero on no way at all', highest, 0)
    Expect('the average damage of a hero on no way at all', average, 0)
    Expect('the highest damage of a hero on a way', danger.GetDamageOnWay({ place, place - east * 600 }, HoN.GetGameTime()), math.huge)
    Testing.Kill(GetHeroID(enemy))

    -- A Tower That Nobody Sees Would Count In Another Way
    local tower, direction = GetEnemyTower()
    local place = tower:GetPosition() + direction * 950

    Testing.SetPosition(GetHeroID(object), place.x, place.y)
    WaitFor('the tower to come into sight', 5, function() return tower:GetHealth() ~= nil end)
    ExpectDamage('away from a tower', { place, place + direction * 400 }, false)
    ExpectDamage('to a tower', { place, tower:GetPosition() + direction * 100 }, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_That_Sleeps_Is_No_Danger()
    local danger = object.danger
    local hero = PutHero(object, arena, function() return arena end)

    -- So Near That The Hero Sees The Creep At Night Too
    local post = arena + east * 600

    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')

    local creepID = Testing.SpawnUnit('Neutral_Catman', -1, HoN.GetNeutralTeam(), post.x, post.y)

    WaitFor('the creep to come into sight', 5, function() return next(HoN.GetUnitsInRadius(post, 50, units + alive)) ~= nil end)

    for _, case in ipairs { { name = 'by day', isDangerous = true }, { name = 'at night', isDangerous = false }, { name = 'on the next day', isDangerous = true } } do
        LookAround()

        local now = HoN.GetGameTime()
        local damage = danger.GetDamageOnWay({ arena, arena + east * 1600 }, now)

        Expect('whether it costs something to stand beside the creep ' .. case.name, danger.GetLoss(post.x - 100, post.y, now, now + 4000) > 0, case.isDangerous)
        Expect('whether the hero is hit on a way that leads past the creep ' .. case.name, damage > 0, case.isDangerous)
        Testing.ToggleDayNight()
    end

    -- Whoever Attacks A Creep Wakes It
    Testing.OrderAttack(GetHeroID(object), creepID)
    WaitFor('the creep to come after the hero', 10, function() return danger.IsChased() end)
    Testing.ToggleDayNight()
    Testing.Delete(creepID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Shot_In_The_Air_Counts_As_A_Hit()
    local tower, direction = GetEnemyTower()
    local place = tower:GetPosition() + direction * 600
    local hero = PutHero(object, place, function() return place end)

    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')

    WaitFor('a shot at the hero', 10, function()
        for _, projectile in ipairs(HoN.GetProjectiles(place, 1500)) do
            if projectile.target == hero then
                return true
            end
        end
    end)

    -- A Tower Hits The Hero Only As Long As That Stays
    Expect('whether the tower chases the hero', object.danger.IsChased(), false)

    local _, damage = object.attack.GetDamage(tower, hero)

    -- The Shot Takes Away About One Hit Of The Tower, And Not Two
    for _, case in ipairs { { hits = 0.5, isSurvived = false }, { hits = 2, isSurvived = true } } do
        Expect('whether the hero survives a damage that would leave it as much health as ' .. case.hits .. ' hits of the tower', object.health.GetCost(hero:GetHealth() - damage * case.hits) < math.huge, case.isSurvived)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Defends_Its_Own_Base()
    local well

    for _, building in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, buildings + alive)) do
        if building:GetTeam() == object:GetTeam() and building:IsUnitType('Well') then
            well = building:GetPosition()
        end
    end

    local spawner, meeting = object.map.GetLanePosition('middle', 0), nil

    -- Behind The Place Where The Lane Begins
    for share = 0.5, 0.9, 0.05 do
        local place = well + (spawner - well) * share

        if object.map.GetLaneDistance('middle', place) == 0 and HoN.IsWalkable(place) then
            meeting = place
        end
    end

    PutHero(object, object.map.GetLanePosition('middle', 1500), function() return Vector3.Create(meeting.x, meeting.y) end)

    local creepIDs = {}

    for index = 1, 4 do
        creepIDs[index] = select(2, SpawnCreep(GetEnemyTeam(), 'Melee', meeting + north * (index * 100 - 250)))
    end

    WaitUntil(HoN.GetGameTime() + 1000)

    -- Near Enough To Reach The Creeps, But Not Among Them
    for _ = 1, 30 do
        coroutine.yield()

        local distance = Vector3.Distance2D(object.brain.destination, meeting)

        if distance < 300 or distance > 900 then
            error('the hero wants to stand ' .. distance .. ' away from the middle of the creeps')
        end
    end

    for _, creepID in ipairs(creepIDs) do
        Testing.Delete(creepID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Walks_To_The_Next_Creep_Before_It_Needs_The_Hit()
    local hero = PutHero(object, arena, function() return Vector3.Create(arena.x, arena.y) end)
    local denies = hero:GetCreepDenies()
    local creep, creepID = SpawnCreep(object:GetTeam(), 'Melee', arena + east * 1500)
    local damage = object.attack.GetDamage(hero, creep)
    local weakTime = HoN.GetGameTime() + 5000

    -- An Own Creep Can Be Attacked Only With Less Than Half Of Its Health, However Strong The Hero Is
    local startingHealth = math.min(damage * 5, creep:GetMaxHealth() * 0.45)

    -- No Enemy Hero Is There Who Would Lose Anything By The Deny
    Replace(object.farming.shared, 'GetWorth', function() return 60 end)

    -- The Creep Can Be Taken Only After Some Time, And Only For A Moment
    ReplaceHealth { [creep] = function(time) return time < weakTime and startingHealth or time < weakTime + 600 and damage * 0.8 or 0 end }

    local arrivalTime

    LowerHealth(creep, creepID, damage * 0.8)

    WaitFor('the swing', 10, function()
        local swing = object.farming.GetSwings()[1]

        -- The Hero Does Not Walk On When It Is As Near To Its Place As This, Which Can Leave It A Little Out Of Reach
        if arrivalTime == nil and swing ~= nil and Vector3.Distance2D(hero:GetPosition(), creep:GetPosition()) <= swing.reach + object.positioning.tolerance then
            arrivalTime = HoN.GetGameTime()
        end

        return hero:GetAttackTiming().impactTime ~= nil
    end)

    -- Longer Than The Hero Needs For The Rest Of The Way
    if arrivalTime == nil or HoN.GetGameTime() - arrivalTime < 300 then
        error('the hero comes only ' .. (arrivalTime ~= nil and HoN.GetGameTime() - arrivalTime or 0) .. ' milliseconds before it swings')
    end

    WaitFor('the death of the creep', 3, function() return not creep:IsValid() or creep:IsAlive() == false end)
    coroutine.yield()
    Expect('how many creeps the hero has taken', hero:GetCreepDenies() - denies, 1)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainMagmusBot@5 bots2:BrainGlaciusBot@5
function checks.Stays_Out_Of_The_Reach_Of_Enemy_Creeps()
    local place = arena + east * 1200
    local hero = PutHero(object, arena, function() return Vector3.Create(place.x, place.y) end)
    local enemy = GetBots(GetEnemyTeam())[1]
    local creeps, creepIDs, nearest = {}, {}, math.huge

    -- Nobody Stands Between The Creeps And The Hero, Which Can Take None Of Them Yet
    for index = 1, 3 do
        creeps[index], creepIDs[index] = SpawnCreep(GetEnemyTeam(), 'Melee', place + north * (index * 120 - 240))
        Testing.SetEntityOwner(creepIDs[index], enemy:GetPlayerID())
    end

    coroutine.yield()

    -- Creeps Attack Whoever Comes Near By Themselves Only When They Attack Their Way To A Place, As Those Of A Lane Do
    for index, creep in ipairs(creeps) do
        enemy:OrderPosition(creep, 'Attack', creep:GetPosition())
    end

    coroutine.yield()

    for _, creepID in ipairs(creepIDs) do
        Testing.SetEntityOwner(creepID, -1)
    end

    local health = hero:GetHealth()

    for _ = 1, 160 do
        coroutine.yield()
        nearest = math.min(nearest, Vector3.Distance2D(hero:GetPosition(), place))

        if hero:GetHealth() < health then
            error('the hero is hit, ' .. nearest .. ' away from the middle of the creeps')
        end
    end

    if nearest > 1300 then
        error('the hero comes no nearer than ' .. nearest)
    end

    for _, creepID in ipairs(creepIDs) do
        Testing.Delete(creepID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Does_Not_Stand_In_The_Way_Of_Own_Creeps()
    local hero = PutHero(object, arena, function() return arena + east * 500 end)

    WaitFor('the hero to stand still', 5, function() return hero:GetBehavior() == nil or hero:GetBehavior():GetType() ~= 'Move' end)

    -- The Creep Walks Right Through The Place Where The Hero Stands
    local position = hero:GetPosition()
    local creep, creepID = SpawnCreep(object:GetTeam(), 'Melee', position - east * 700)

    Testing.OrderMove(creepID, position.x + 1500, position.y)
    WaitFor('the creep to reach the place of the hero', 6, function() return creep:GetPosition().x >= position.x - 20 end)

    local width = math.abs(hero:GetPosition().y - position.y)

    if width < 40 then
        error('the hero stands ' .. width .. ' beside the way of the creep')
    end

    Testing.Delete(creepID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Does_Not_Run_After_A_Meeting_That_Jumps()
    local first, second = arena, arena + east * 1400
    local meeting = function() return first end
    local hero = PutHero(object, arena, function() return meeting() end)
    local walked, last = 0, nil

    WaitFor('the hero to stand still', 10, function() return hero:GetBehavior() == nil or hero:GetBehavior():GetType() ~= 'Move' end)

    -- The Meeting Is Now Here And Now There, And Sometimes Nowhere
    meeting = function()
        local phase = math.floor(HoN.GetGameTime() / 700) % 3

        return phase == 0 and first or phase == 1 and second or nil
    end

    last = hero:GetPosition()

    for _ = 1, 160 do
        coroutine.yield()
        walked = walked + Vector3.Distance2D(hero:GetPosition(), last)
        last = hero:GetPosition()
    end

    if walked > 200 then
        error('the hero has walked ' .. walked)
    end

    -- Once It Stays Somewhere Else, The Hero Follows
    meeting = function() return second end
    WaitFor('the hero to follow', 15, function() return Vector3.Distance2D(hero:GetPosition(), second) < 900 end)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Hero_Walks_To_A_New_Place_At_Once()
    local hero = PutHero(object, arena, function() return arena end)
    local place, orderCount = arena + east * 800, 0
    local Give = object.orders.Give

    Replace(object.positioning, 'GetPlace', function() return place end)
    Replace(object.orders, 'Give', function(...)
        orderCount = orderCount + 1

        return Give(...)
    end)

    local function IsWalkingThere()
        local behaviour = hero:GetBehavior()

        return behaviour ~= nil and behaviour:GetType() == 'Move' and Vector3.Distance2D(behaviour:GetGoalPosition(), place) <= object.positioning.tolerance
    end

    WaitFor('the hero to walk', 5, IsWalkingThere)

    for _, direction in ipairs { north, -north, -east, north } do
        place, orderCount = arena + direction * 800, 0

        for _ = 1, 4 do
            coroutine.yield()
        end

        Expect('whether the hero walks to the new place', IsWalkingThere(), true)
        Expect('how many orders that has taken', orderCount, 1)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Walk_That_Comes_To_Nothing_Is_Not_Ordered_In_Every_Frame()
    local hero, heroID = PutHero(object, arena, function() return arena end), GetHeroID(object)
    local place = arena + east * 800
    local Give, orderCount = object.orders.Give, 0

    Replace(object.positioning, 'GetPlace', function() return place end)
    Replace(object.orders, 'Give', function(...)
        orderCount = orderCount + 1

        return Give(...)
    end)
    WaitFor('the hero to walk', 5, function() return hero:GetBehavior() ~= nil and hero:GetBehavior():GetType() == 'Move' end)

    orderCount = 0

    -- Something That The Bot Knows Nothing Of Stops The Hero Again And Again
    for _ = 1, 40 do
        Testing.OrderHold(heroID)
        coroutine.yield()
    end

    if orderCount < 1 or orderCount > 5 then
        error('the hero was told to walk ' .. orderCount .. ' times')
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Weaker_Bot_Errs_In_Another_Way_After_A_Creep()
    local meeting = arena

    PutHero(object, arena, function() return meeting end)

    local levels = object.levels
    local GetDistanceError, subject, offset = levels.GetDistanceError, nil, nil

    Replace(object.brain, 'TakeLevel', function() levels.Set(1) end)
    Replace(levels, 'GetDistanceError', function(word, asked)
        subject, offset = asked, GetDistanceError(word, asked)

        return offset
    end)

    -- Returns How The Hero Errs On Its Way To A Place Without A Creep
    local function GoTo(place)
        meeting, subject = place, nil
        WaitFor('the hero to want to go where no creep is', 20, function()
            return subject == object.positioning and Vector3.Distance2D(object.brain.destination, place) < 1400
        end)

        return offset.x .. ' ' .. offset.y
    end

    local first = GoTo(arena + east * 2000)

    Expect('the error on the way to another place', GoTo(arena), first)

    -- Anywhere Else, It Could Stand Out Of The Sight Of A Hero That Waits On The Other Side Of The Meeting
    local creep, creepID = SpawnCreep(GetEnemyTeam(), 'Ranged', meeting)

    Testing.Stun(creepID, 60000)
    LowerHealth(creep, creepID, 20)
    WaitFor('the hero to take the creep', 10, function() return not creep:IsValid() or creep:IsAlive() == false end)
    Expect('whether the hero errs in the same way after the creep', GoTo(arena + east * 2000) == first, false)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.No_Look_At_A_Former_Hero_Is_Kept()
    local staleCount, frameCount = 0, 0

    ResetHeroes()

    Replace(object.brain, 'Act', function()
        local look = object.danger.GetLook()

        frameCount = frameCount + 1
        staleCount = staleCount + (look ~= nil and look.hero ~= object.brain.heroUnit and 1 or 0)
    end)

    -- The Hero Changes Sooner Or Later After A Look
    for count = 1, 8 do
        ReplaceHero(object, count % 2 == 0 and 'Hero_Frosty' or 'Hero_Magmar')

        local lastFrame = frameCount + 10 + count

        WaitFor('some frames with another hero', 5, function() return frameCount >= lastFrame end)
    end

    Expect('in how many frames the bot went by a look at a hero that it no longer had', staleCount, 0)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Weaker_Bot_Stands_Beside_The_Best_Place()
    local places = {}

    for index, offset in ipairs { Vector3.Create(), north * 120 } do
        local hero = PutHero(object, arena, function() return arena + east * 1000 end)

        Replace(object.levels, 'GetDistanceError', function() return offset end)
        WaitFor('the hero to walk', 5, function() return hero:GetPosition().x > arena.x + 200 end)
        WaitFor('the hero to stand still', 10, function() return hero:GetBehavior() == nil or hero:GetBehavior():GetType() ~= 'Move' end)
        places[index] = hero:GetPosition()
    end

    local distance = Vector3.Distance2D(places[1], places[2])

    if distance < 50 or distance > 300 then
        error('a hero that misjudges its place stands ' .. distance .. ' away from it')
    end
end
