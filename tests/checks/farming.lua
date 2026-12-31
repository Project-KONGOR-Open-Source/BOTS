-- Checks Of How A Bot Takes Creeps, By Last Hits And By Denies

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, ReplaceHealth, ClearMap, ResetHeroes, ReloadScripts = checking.Expect, checking.WaitFor, checking.Replace, checking.ReplaceHealth, checking.ClearMap, checking.ResetHeroes, checking.ReloadScripts
local SpawnCreeps, LowerHealth, GetBots, GetEnemyTeam, GetHeroID, CatchErrors, arena = checking.SpawnCreeps, checking.LowerHealth, checking.GetBots, checking.GetEnemyTeam, checking.GetHeroID, checking.CatchErrors, checking.arena

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, alive = 0x01, 0x20

local east, north = Vector3.Create(1, 0), Vector3.Create(0, 1)

-- A Bed Of The River, And The Top Of The Hill Beside It
local riverbed, hilltop = Vector3.Create(3900, 10900), Vector3.Create(3900, 11420)

-- Who Attacks A Creep, From The Slowest Loss Of Health To The Fastest
local attackerGroups = {
    { 'Melee' },
    { 'Ranged' },
    { 'Melee', 'Melee' },
    { 'Melee', 'Ranged' },
    { 'Melee', 'Melee', 'Melee' },
    { 'Melee', 'Melee', 'Ranged' },
    { 'Melee', 'Melee', 'Melee', 'Melee' },
    { 'Melee', 'Melee', 'Melee', 'Ranged' }
}

-- Has This Bot Stand In The Arena And Take The Creeps That The Check Puts There, While All Other Heroes Stay In Their Bases, And Returns Its Hero
local function SendToArena(player)
    ClearMap()

    -- The Hero Stands Where The Lane Tells It To
    Replace(player.map, 'GetCreepMeeting', function() return Vector3.Create(arena.x, arena.y) end)

    return (ResetHeroes { player = player, position = arena })
end

-- Has A Hero Of The Enemy, Which Is The First One If No "index" Is Given, Stand Somewhere In The Arena Without Doing Anything, And Returns Its Bot And The Number By Which "Testing" Knows It
local function BringEnemy(position, index)
    local enemy = GetBots(GetEnemyTeam())[index or 1]
    local enemyID = GetHeroID(enemy)

    Testing.SetPosition(enemyID, position.x, position.y)
    Testing.OrderHold(enemyID)
    WaitFor('the enemy hero to come into sight', 5, function() return enemy:GetHeroUnit():GetAttackTiming() ~= nil end)

    return enemy, enemyID
end

-- Lets Creeps Attack A Creep Of This Team At A Place, Either All At Once Or One After Another, And Returns The Creep And A Function That Takes All Of Them Away
local function StartFight(place, team, kind, health, attackerKinds, isTogether)
    local attackerTeam = team == HoN.GetLegionTeam() and HoN.GetHellbourneTeam() or HoN.GetLegionTeam()
    local descriptions = { { team = team, kind = kind, position = place } }

    for index, attackerKind in ipairs(attackerKinds) do
        local direction = 2 * math.pi * index / #attackerKinds
        local distance = attackerKind == 'Melee' and 100 or 350

        table.insert(descriptions, { team = attackerTeam, kind = attackerKind, position = place + Vector3.Create(math.cos(direction), math.sin(direction)) * distance })
    end

    local creeps, entityIDs = SpawnCreeps(descriptions)

    -- An Order To Attack Is Dropped While The Team Of The Attacker Does Not See The Target Yet
    local function Attack(index, targetIndex)
        WaitFor('creep ' .. index .. ' of a fight to attack', 5, function()
            if creeps[index]:GetAttackTarget() == nil then
                Testing.OrderAttack(entityIDs[index], entityIDs[targetIndex])
            end

            return creeps[index]:GetAttackTarget() ~= nil
        end)
    end

    LowerHealth(creeps[1], entityIDs[1], health)

    if isTogether then
        for index = 2, #entityIDs do
            Testing.OrderAttack(entityIDs[index], entityIDs[1])
        end
    end

    -- The Forecast Has A Creep Without A Target Walk On, As One Of A Lane Does, So The First Creep Attacks Too
    for index = 1, #entityIDs do
        Attack(index, index == 1 and 2 or 1)
    end

    return creeps[1], entityIDs[1], function()
        for _, entityID in ipairs(entityIDs) do
            if Testing.GameEntityExists(entityID) then
                Testing.Delete(entityID)
            end
        end

        coroutine.yield()
        coroutine.yield()
    end
end

-- Has This Bot Plan With Healths That The Check Chooses, As "ReplaceHealth" Takes Them
local function ControlHealth(healths)
    -- The Bot Does Not See That The Check Changes Its Mind
    Replace(object.farming, 'IsTurn', function() return true end)
    ReplaceHealth(healths)
end

-- Returns A Health For "ControlHealth" That Stays The Same Until The Creep Dies, Always As Far Ahead
local function DieIn(delay, health)
    return function(time) return time < HoN.GetGameTime() + delay and health or 0 end
end

-- Returns A Function That Tells Which Creep Is Hit In A Future, If Any
local function FollowHits()
    local TryHits, targets = object.forecast.TryHits, {}

    Replace(object.forecast, 'TryHits', function(hits, future)
        local tried = TryHits(hits, future)

        targets[tried] = hits[1].target

        return tried
    end)

    return function(future) return future ~= nil and targets[future] or nil end
end

-- Has Each Enemy Hero Do A Little More Than Half Of The Damage That This Hero Does At Most, Which The Function Returns
local function WeakenEnemies(hero, creep)
    local GetDamage = object.attack.GetDamage
    local _, damage = GetDamage(hero, creep)

    Replace(object.attack, 'GetDamage', function(attacker, target)
        if attacker ~= hero and attacker:IsHero() then
            return damage * 0.6, damage * 0.6
        end

        return GetDamage(attacker, target)
    end)

    return damage
end

-- Has This Bot Plan Nothing Until The Function Is Called That This One Returns, Since It Can See A Creep Before The Check Does, And Asks Only Once What The Creep Is Worth
local function HoldPlan()
    local Plan = object.farming.Plan

    Replace(object.farming, 'Plan', function() return {} end)

    return function() Replace(object.farming, 'Plan', Plan) end
end

-- Has The Hero Of This Bot Begin A Swing At The First Of Several Ranged Creeps That Are Worth This Much, And Returns Them, With The Numbers By Which "Testing" Knows Them, The Healths That The Check Chooses, And A Health That One Hit Takes
local function BeginSwing(worths)
    local hero = SendToArena(object)
    local healths, descriptions, worthsByCreep = {}, {}, {}

    ControlHealth(healths)
    Replace(object.brain, 'Act', function() end)
    Replace(object.attack, 'GetBounty', function(creep) return worthsByCreep[creep], 0 end)

    for index = 0, #worths - 1 do
        table.insert(descriptions, { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * (200 + index % 5 * 80) + north * (math.floor(index / 5) * 80 - 160) })
    end

    local LetPlan = HoldPlan()
    local creeps, entityIDs = SpawnCreeps(descriptions)

    for index, creep in ipairs(creeps) do
        worthsByCreep[creep] = worths[index]
    end

    LetPlan()
    object:OrderEntity(hero, 'Attack', creeps[1])
    WaitFor('the swing', 5, function() return hero:GetAttackTiming().impactTime ~= nil and hero:GetAttackTarget() == creeps[1] end)

    return creeps, entityIDs, healths, object.attack.GetDamage(hero, creeps[1]) * 0.8
end

local function IsDead(creep)
    return not creep:IsValid() or creep:IsAlive() == false
end

-- Returns A Function That Lets The Match Go On For Some Frames, And Returns How Often The Bot Has Planned Since The Last Call, And When It Did So Last
local function WatchPlans()
    local LeaveOutPlayers = object.forecast.LeaveOutPlayers
    local planCount, planTime = 0, nil

    -- Only The Planner Asks For It Anew
    Replace(object.forecast, 'LeaveOutPlayers', function(isEarlierEnough)
        if not isEarlierEnough then
            planCount, planTime = planCount + 1, HoN.GetGameTime()
        end

        return LeaveOutPlayers(isEarlierEnough)
    end)

    return function(frameCount)
        for _ = 1, frameCount do
            coroutine.yield()
        end

        local count = planCount

        planCount = 0

        return count, planTime
    end
end

-- Has This Bot Plan Only When Something Has Happened, And Never Because It Is Its Turn, While Its Hero Does Nothing, And Returns What "WatchPlans" Does
local function PlanOnlyWithReason()
    -- What The Check Has Put There Is In The Last Plan
    coroutine.yield()
    WaitFor('the turn of the hero', 2, object.farming.IsTurn)
    Replace(object.farming, 'IsTurn', function() return false end)
    Replace(object.brain, 'Act', function() end)

    return WatchPlans()
end

-- Has The Bot Take The Hits Of Creeps For Less Certain Than They Are, From This Share Of Their Damage To The Whole Of It
local function WidenDamage(share)
    local GetDamage = object.attack.GetDamage

    Replace(object.attack, 'GetDamage', function(attacker, target)
        local lowest, highest = GetDamage(attacker, target)

        if lowest ~= nil and not attacker:IsHero() then
            lowest = lowest * share
        end

        return lowest, highest
    end)
end

-- Has A Hero Meet One Creep After Another, Each Of Which Loses Health In Its Own Way And Comes After "Prepare", If It Is Given, And Returns Which Of Them Others Have Killed
local function MissCreeps(hero, count, Prepare)
    local missed = {}

    for index = 1, count do
        local group = attackerGroups[index % #attackerGroups + 1]
        local kind = index % 3 == 0 and 'Ranged' or 'Melee'
        local health = 100 + 50 * #group + index * 37 % 100
        local kills = hero:GetCreepKills()

        if Prepare ~= nil then
            Prepare()
        end

        local creep, _, End = StartFight(arena + east * 350, GetEnemyTeam(), kind, health, group, index % 2 == 0)

        WaitFor('the death of creep ' .. index, 30, function() return IsDead(creep) end)
        coroutine.yield()

        if hero:GetCreepKills() == kills then
            table.insert(missed, index)
        end

        End()
    end

    return missed
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Single_Creep_Is_Always_Taken()
    Expect('the creeps that others have killed', table.concat(MissCreeps(SendToArena(object), 40), ' '), '')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Two_Creeps_At_Once_Are_Both_Taken()
    local hero = SendToArena(object)
    local missed = {}

    -- Both Creeps Of A Pair Lose The Same Health At The Same Time, So Both Can Only Be Taken If One Of Them Is Hit Before
    for index = 1, 8 do
        local health = 260 + index * 20
        local kills = hero:GetCreepKills()
        local first, _, EndFirst = StartFight(arena + east * 300 + north * 250, GetEnemyTeam(), 'Melee', health, { 'Melee', 'Melee', 'Melee' }, true)
        local second, _, EndSecond = StartFight(arena + east * 300 - north * 250, GetEnemyTeam(), 'Melee', first:GetHealth(), { 'Melee', 'Melee', 'Melee' }, true)

        WaitFor('the death of both creeps', 30, function() return IsDead(first) and IsDead(second) end)
        coroutine.yield()

        if hero:GetCreepKills() - kills < 2 then
            table.insert(missed, health)
        end

        EndFirst()
        EndSecond()
    end

    -- Whether The First Hit Leaves Each Creep To The Next One Can Depend On How Hard The Hits Of The Others Happen To Be
    if #missed > 2 then
        error('the hero did not get both creeps of the pairs with the healths ' .. table.concat(missed, ' '))
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Own_Creep_Is_Denied()
    local hero = SendToArena(object)

    -- A Deny Is Worth Nothing Where No Enemy Hero Gets Any Experience
    BringEnemy(arena + east * 900)

    for index = 1, 5 do
        local denies = hero:GetCreepDenies()
        local creep, _, End = StartFight(arena + east * 350, object:GetTeam(), 'Melee', 240 + index * 15, { 'Melee', 'Melee', 'Melee' }, false)

        WaitFor('the death of the creep', 30, function() return IsDead(creep) end)
        coroutine.yield()
        Expect('the denies for creep ' .. index, hero:GetCreepDenies() - denies, 1)
        End()
    end
end

-- Returns What A Creep In The Arena That One Hit Of The Hero Takes Is Worth To The Bot, Which Is Nothing If It Does Not Mean To Take It, Together With What The Definition Says Of Its Gold
local function GetWorthOfCreep(hero, team)
    Replace(object.brain, 'Act', function() end)

    local creeps, creepIDs = SpawnCreeps { { team = team, kind = 'Ranged', position = arena + north * 350 } }

    LowerHealth(creeps[1], creepIDs[1], object.attack.GetDamage(hero, creeps[1]) * 0.7)

    for _ = 1, 40 do
        coroutine.yield()
    end

    local swing, gold = object.farming.GetSwings()[1], object.attack.GetBounty(creeps[1])
    local worth = swing ~= nil and swing.target == creeps[1] and swing.worth or 0

    return worth, gold, creeps[1], function()
        Testing.Delete(creepIDs[1])
        coroutine.yield()
        coroutine.yield()
    end
end

-- Returns How Much Less Experience Some Heroes Near A Creep Get Together If Its Own Team Denies It
local function GetDeniedExperience(creep, heroes)
    local denied = 0

    for _, hero in ipairs(heroes) do
        local experience = creep:GetDeathExperience(hero, #heroes)

        denied = denied + experience.killed - experience.denied
    end

    return denied
end

-- Expects That A Worth Is As High As Reckoned, Without Being Too Strict About Fractions
local function ExpectWorth(name, worth, expected)
    if math.abs(worth - expected) > 0.01 then
        error(name .. ' is worth ' .. worth .. ' instead of ' .. expected)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4
function checks.Deny_Is_Worth_What_It_Keeps_From_The_Enemy()
    local hero = SendToArena(object)
    local worth, gold, creep, Remove = GetWorthOfCreep(hero, object:GetTeam())

    ExpectWorth('a deny without any enemy nearby', worth, 0)
    Remove()

    local first = BringEnemy(arena + east * 700)

    worth, gold, creep, Remove = GetWorthOfCreep(hero, object:GetTeam())
    ExpectWorth('a deny beside an enemy hero', worth, gold + GetDeniedExperience(creep, { first:GetHeroUnit() }))
    Remove()

    local second = BringEnemy(arena + east * 700 + north * 150, 2)

    worth, gold, creep, Remove = GetWorthOfCreep(hero, object:GetTeam())
    ExpectWorth('a deny beside two enemy heroes', worth, gold + GetDeniedExperience(creep, { first:GetHeroUnit(), second:GetHeroUnit() }))
    Remove()

    -- Whoever Could Not Take The Creep Loses Only Experience
    Replace(object.farming.shared, 'FindRivalStep', function() return nil end)
    worth, gold, creep, Remove = GetWorthOfCreep(hero, object:GetTeam())
    ExpectWorth('a deny beside enemy heroes who could not take the creep', worth, GetDeniedExperience(creep, { first:GetHeroUnit(), second:GetHeroUnit() }))
    Remove()
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4
function checks.Deny_Still_Counts_When_The_Enemy_Has_Just_Gone_Out_Of_Sight()
    local hero = SendToArena(object)
    local enemy, enemyID = BringEnemy(arena + east * 700)
    local enemyHero = enemy:GetHeroUnit()
    local _, _, creep, Remove = GetWorthOfCreep(hero, object:GetTeam())
    local denied = GetDeniedExperience(creep, { enemyHero })
    local health = creep:GetHealth()

    -- The Creep Would Recover Until One Hit Does Not Take It Any More
    ControlHealth { [creep] = function() return health end }
    Testing.ApplyState(enemyID, 'State_Pet_Stealth', 60000)
    WaitFor('the enemy hero to go out of sight', 1, function() return enemyHero:GetPosition() == nil end)

    -- Returns What The Deny Is Worth After Some More Steps
    local function GetWorthAfter(steps)
        for _ = 1, steps do
            coroutine.yield()
        end

        local swing = object.farming.GetSwings()[1]

        return swing ~= nil and swing.worth or 0
    end

    -- The Bot Does Not See Any More Whether The Enemy Hero Could Take The Creep, But Knows That It Cannot Be Far
    ExpectWorth('a deny beside an enemy hero who was there a moment ago', GetWorthAfter(10), denied)

    -- The Longer The Enemy Hero Is Gone, The Less Likely It Still Is There
    local first, second = GetWorthAfter(120), GetWorthAfter(120)

    if first <= 0 or first >= denied or second <= 0 or second >= first then
        error('a deny that takes away ' .. denied .. ' is worth ' .. first .. ' after some seconds, and ' .. second .. ' after some more')
    end

    -- Another One Who Is In Sight Does Not Share The Experience With Somebody Who Is Most Likely Gone
    local other = BringEnemy(arena + east * 700 + north * 150, 2)
    local gold = object.attack.GetBounty(creep)

    denied = GetDeniedExperience(creep, { other:GetHeroUnit() })

    local worth = GetWorthAfter(20)

    if worth < gold + denied or worth > gold + denied * 1.5 then
        error('a deny that takes away ' .. denied .. ' from another enemy hero is worth ' .. worth .. ', of which ' .. gold .. ' is gold')
    end

    Testing.Kill(GetHeroID(other))
    Testing.Kill(enemyID)
    WaitFor('the bot to give the deny up, since the enemy hero is dead', 5, function() return object.farming.GetSwings()[1] == nil end)
    Remove()
    ResetHeroes()
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4
function checks.Last_Hit_Is_Worth_Its_Gold_And_What_A_Deny_Would_Take()
    local hero = SendToArena(object)
    local mate = GetBots(object:GetTeam())[2]
    local worth, gold, creep, Remove = GetWorthOfCreep(hero, GetEnemyTeam())

    ExpectWorth('a last hit without any enemy nearby', worth, gold)
    Remove()

    BringEnemy(arena + east * 700)
    worth, gold, creep, Remove = GetWorthOfCreep(hero, GetEnemyTeam())
    ExpectWorth('a last hit beside an enemy hero', worth, gold + GetDeniedExperience(creep, { hero }))
    Remove()

    -- What The Creep Brings To The Whole Team Counts
    Testing.SetPosition(GetHeroID(mate), arena.x - 400, arena.y)
    Testing.OrderHold(GetHeroID(mate))
    worth, gold, creep, Remove = GetWorthOfCreep(hero, GetEnemyTeam())
    ExpectWorth('a last hit beside an ally and an enemy hero', worth, gold + GetDeniedExperience(creep, { hero, mate:GetHeroUnit() }))
    Remove()
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Own_Creep_Is_Not_Attacked_Before_It_Can_Be_Denied()
    local hero = SendToArena(object)
    local denies = hero:GetCreepDenies()
    local plannedCount = 0

    BringEnemy(arena + east * 900)

    -- Both Creeps Lose Health So Fast That The Hero Can Only Take Both If It Hits One In Advance, And The Second One Lives Longer, Which Leaves Time For That Once It Can Be Denied
    local first, _, EndFirst = StartFight(arena + east * 300 + north * 250, object:GetTeam(), 'Melee', 380, { 'Melee', 'Melee', 'Melee' }, true)
    local second, _, EndSecond = StartFight(arena + east * 300 - north * 250, object:GetTeam(), 'Melee', first:GetHealth() + 30, { 'Melee', 'Melee', 'Melee' }, true)

    WaitFor('the death of both creeps', 30, function()
        for _, swing in ipairs(object.farming.GetSwings()) do
            local _, health = object.forecast.GetHealth(swing.target, swing.time)

            if health ~= nil then
                plannedCount = plannedCount + 1

                if health >= swing.target:GetMaxHealth() / 2 then
                    error('a swing is planned at a creep that will have ' .. health .. ' health')
                end
            end
        end

        return IsDead(first) and IsDead(second)
    end)

    coroutine.yield()
    Expect('how many creeps the hero has denied', hero:GetCreepDenies() - denies, 2)
    Expect('whether any swing was planned', plannedCount > 0, true)
    EndFirst()
    EndSecond()
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Swing_Is_Broken_Off_When_The_Creep_Dies_Early()
    local hero = SendToArena(object)
    local creep, creepID, End

    -- Returns Whether One Of The Creeps Strikes Before The Hero's Hit Can Land, And Not Before The Hero Has Had A Frame To Break Off
    local function IsStruckBefore(landingTime)
        for _, attacker in pairs(HoN.GetUnitsInRadius(creep:GetPosition(), 150, units + alive)) do
            local impactTime = attacker:GetAttackTiming().impactTime

            if attacker:GetAttackTarget() == creep and impactTime ~= nil and impactTime < landingTime and impactTime > HoN.GetGameTime() + object.attack.stepLength then
                return true
            end
        end

        return false
    end

    WaitFor('a swing that another creep can beat', 120, function()
        if creep == nil or IsDead(creep) then
            if End ~= nil then
                End()
            end

            creep, creepID, End = StartFight(arena + east * 350, GetEnemyTeam(), 'Melee', 200, { 'Melee', 'Melee', 'Melee' }, false)
        end

        return hero:GetAttackTiming().impactTime ~= nil and hero:GetAttackTarget() == creep and IsStruckBefore(object.attack.GetLandingTime(hero, creep))
    end)

    LowerHealth(creep, creepID, 5)
    coroutine.yield()

    Expect('whether the creep still lives', IsDead(creep), false)
    Expect('when the swing strikes', hero:GetAttackTiming().impactTime, nil)
    Expect('until when the hero cannot swing', hero:GetAttackTiming().readyTime, nil)
    End()
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Hit_That_Wins_Nothing_Is_Not_Made()
    local hero = SendToArena(object)
    local kills = hero:GetCreepKills()

    -- The Hero Could Take The Creep Early With A Few Hits, But It Loses Its Health Slowly And By Itself
    local creep, _, End = StartFight(arena + east * 350, GetEnemyTeam(), 'Melee', 300, { 'Melee' }, false)
    local hitCount, hadStruck = 0, false

    WaitFor('the death of the creep', 40, function()
        local timing = hero:GetAttackTiming()
        local hasStruck = timing.impactTime == nil and timing.readyTime ~= nil

        if hasStruck and not hadStruck then
            hitCount = hitCount + 1
        end

        hadStruck = hasStruck

        return IsDead(creep)
    end)

    coroutine.yield()
    Expect('how many creeps the hero has taken', hero:GetCreepKills() - kills, 1)
    Expect('how many hits the hero needed', hitCount, 1)
    End()
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Begun_Hit_That_Wins_Nothing_Any_More_Is_Broken_Off()
    local hero = SendToArena(object)
    local healths = {}

    ControlHealth(healths)
    Replace(object.farming.shared, 'GetWorth', function(creep) return creep.unit:GetTypeName():find('Ranged') and 85 or 105 end)

    -- The First Case Has Another Creep To Take Instead, And The Second One Has Two Of Them, One After The Other, Which The Hero Can Take With And Without The Hit
    for _, otherCount in ipairs { 1, 2 } do
        local damages = {}

        local descriptions = {
            { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * 300 + north * 250 },
            { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 300 - north * 250 },
            { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 350 }
        }

        descriptions[otherCount + 2] = nil

        local creeps, entityIDs = SpawnCreeps(descriptions)

        -- The Hero Needs Two Hits For The First Creep, Which Nobody Else Attacks
        for index, creep in ipairs(creeps) do
            damages[index] = object.attack.GetDamage(hero, creep)
            healths[creep] = function() return damages[index] * (index == 1 and 1.5 or 10) end
        end

        WaitFor('the swing at the first creep', 5, function() return hero:GetAttackTiming().impactTime ~= nil and hero:GetAttackTarget() == creeps[1] end)

        local cooldown = hero:GetAdjustedAttackCooldown()
        local nextLandingTime = object.attack.GetLandingTime(hero, creeps[1]) + cooldown

        -- Now Others Kill The First Two Creeps At About The Same Time, And The Only Swing That The Hero Has Left Before That Is Worth More At The Second One
        healths[creeps[1]] = function(time) return time < nextLandingTime + 900 and damages[1] * 1.5 or 0 end

        for index = 2, #creeps do
            local weakTime = nextLandingTime + 300 + (index - 2) * (cooldown + 100)

            healths[creeps[index]] = function(time) return damages[index] * (time < weakTime and 10 or time < weakTime + 700 and 0.8 or 0) end
        end

        WaitFor('the end of the swing', 5, function() return hero:GetAttackTiming().impactTime == nil end)
        Expect('until when the hero cannot swing after a swing that wins nothing, with ' .. otherCount .. ' other creeps', hero:GetAttackTiming().readyTime, nil)

        for _, entityID in ipairs(entityIDs) do
            Testing.Delete(entityID)
        end

        coroutine.yield()
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_That_Nobody_Else_Would_Kill_Is_Taken()
    local hero = SendToArena(object)

    -- How Many Hits Of The Hero Each Creep Withstands
    for _, hitCount in ipairs { 1.8, 2.8 } do
        local kills = hero:GetCreepKills()

        local creeps, entityIDs = SpawnCreeps {
            { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 350 }
        }

        LowerHealth(creeps[1], entityIDs[1], object.attack.GetDamage(hero, creeps[1]) * hitCount)
        WaitFor('the death of a creep that withstands ' .. hitCount .. ' hits', 10, function() return IsDead(creeps[1]) end)
        coroutine.yield()
        Expect('how many creeps the hero has taken', hero:GetCreepKills() - kills, 1)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Hit_In_Advance_Is_Found_In_A_Crowd()
    local hero = SendToArena(object)
    local healths, descriptions = {}, {}

    ControlHealth(healths)
    Replace(object.brain, 'Act', function() end)

    for index = 0, 15 do
        table.insert(descriptions, { team = object:GetTeam(), kind = 'Ranged', position = arena + east * (200 + index % 4 * 80) + north * (math.floor(index / 4) * 80 - 240) })
    end

    table.insert(descriptions, { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 300 + north * 200 })

    local creeps, entityIDs = SpawnCreeps(descriptions)
    local preparedCreep = table.remove(creeps)
    local damage = object.attack.GetDamage(hero, preparedCreep)

    Replace(object.farming.shared, 'GetWorth', function(creep) return creep.unit == preparedCreep and 105 or 40 end)

    -- The Hero Has Two Swings Before All Creeps Die: Either For Two Of The Many Own Ones, Or For The Enemy's One, Which Is Worth More Than Both, And Takes Two Hits
    for _, creep in ipairs(creeps) do
        healths[creep] = DieIn(3000, object.attack.GetDamage(hero, creep) * 0.8)
    end

    healths[preparedCreep] = DieIn(3200, damage * 1.5)
    coroutine.yield()

    local swing = object.farming.GetSwings()[1]

    Expect('whether a swing is planned', swing ~= nil, true)
    Expect('whether the hero swings at the creep that is worth the most', swing.target == preparedCreep, true)
    Expect('whether the first hit takes it', swing.takes, false)

    for _, entityID in ipairs(entityIDs) do
        Testing.Delete(entityID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Plan_Goes_On_After_A_Begun_Swing()
    local creeps, entityIDs, healths, damage = BeginSwing { 100, 10 }

    -- What Is Left After The Swing Is Worth Less Than The Margin That Speaks For It
    healths[creeps[1]], healths[creeps[2]] = DieIn(1200, damage), DieIn(5500, damage)
    coroutine.yield()
    Expect('how many swings are planned', #object.farming.GetSwings(), 2)
    Expect('whether the second one is at the other creep', object.farming.GetSwings()[2].target == creeps[2], true)

    for _, entityID in ipairs(entityIDs) do
        Testing.Delete(entityID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Begun_Swing_Goes_On_In_A_Crowd()
    local worths = { 95, 100 }

    for index = 3, 22 do
        worths[index] = 1
    end

    local creeps, entityIDs, healths, damage = BeginSwing(worths)

    -- The Hero Can Take Only One Of The First Two Creeps, And The Many Orders In Which It Can Take The Others After The Second One Use Up The Search
    for index, creep in ipairs(creeps) do
        healths[creep] = DieIn(index == 1 and 1250 or index == 2 and 1200 or 5500, damage)
    end

    coroutine.yield()
    Expect('whether a swing is planned', #object.farming.GetSwings() > 0, true)
    Expect('whether the first one is that which has begun', object.farming.GetSwings()[1].target == creeps[1], true)

    for _, entityID in ipairs(entityIDs) do
        Testing.Delete(entityID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Shot_That_Can_Miss_Is_Worth_Less()
    local hero = SendToArena(object)
    local healths, worths = {}, {}

    ControlHealth(healths)
    Replace(object.brain, 'Act', function() end)
    Replace(object.attack, 'GetBounty', function(creep) return worths[creep], 0 end)
    Testing.SetPosition(GetHeroID(object), riverbed.x, riverbed.y)

    -- From Below, The Bot Sees The Hill Only Through A Courier In The Air
    local courierID = Testing.SpawnUnit('Pet_FlyngCourier', -1, object:GetTeam(), hilltop.x, hilltop.y)

    -- The Hero Can Take Only One Of Two Creeps, And The One Above Needs One Hit In The First Case, And Two In The Second One, Either Of Which Can Miss
    for _, hitCount in ipairs { 1, 2 } do
        local LetPlan = HoldPlan()

        local creeps, entityIDs = SpawnCreeps {
            { team = GetEnemyTeam(), kind = 'Ranged', position = hilltop },
            { team = GetEnemyTeam(), kind = 'Ranged', position = riverbed + east * 350 }
        }

        local creepAbove, creepBeside = unpack(creeps)
        local damage = object.attack.GetDamage(hero, creepAbove)
        local hitShare = 1 - hero:GetMissChance(creepAbove)

        Expect('whether a shot uphill can miss', hitShare < 1, true)

        -- The Creep Beside The Hero Is Worth A Little More Than The Other One Is With The Chance To Miss, And Less Than That Is Without It, Or With It Only For The Last Hit
        worths[creepAbove], worths[creepBeside] = 100, hitCount == 1 and 100 * hitShare + 5 or 50 * (hitShare + hitShare ^ 2) - 10
        healths[creepAbove] = DieIn(hitCount == 1 and 1300 or 3200, damage * (hitCount - 0.2))
        healths[creepBeside] = DieIn(1300, damage * 0.8)
        LetPlan()
        coroutine.yield()
        Expect('whether a swing is planned', #object.farming.GetSwings() > 0, true)
        Expect('whether it is at the creep beside the hero, when the one above needs ' .. hitCount .. ' hits', object.farming.GetSwings()[1].target == creepBeside, true)

        for _, entityID in ipairs(entityIDs) do
            Testing.Delete(entityID)
        end

        coroutine.yield()
    end

    Testing.Delete(courierID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_Is_Not_Prepared_For_An_Enemy_Hero()
    local hero = SendToArena(object)
    local enemy, enemyID = BringEnemy(arena + east * 700)
    local kills = hero:GetCreepKills()

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 350 }
    }

    -- Makes Sure That The Hero Leaves The Creep Alone
    local function ExpectNoHit(what)
        local health = creeps[1]:GetHealth()

        for _ = 1, 60 do
            coroutine.yield()

            -- A Creep Heals On Its Own
            if creeps[1]:GetHealth() < health then
                error('the hero has left the creep to the enemy hero, who does the rest with one hit, ' .. what)
            end
        end
    end

    local lowest, highest = object.attack.GetDamage(hero, creeps[1])
    local _, enemyHighest = object.attack.GetDamage(enemy:GetHeroUnit(), creeps[1])

    -- The Two Heroes Together Can Kill The Creep, But Not Any More Once It Has Healed For Some Seconds
    LowerHealth(creeps[1], entityIDs[1], highest + enemyHighest - 2)
    ExpectNoHit('although it can still heal')
    LowerHealth(creeps[1], entityIDs[1], lowest * 1.8)
    ExpectNoHit('whether or not it heals')

    Testing.Kill(enemyID)
    WaitFor('the death of the creep once the enemy hero is gone', 10, function() return IsDead(creeps[1]) end)
    coroutine.yield()
    Expect('how many creeps the hero has taken', hero:GetCreepKills() - kills, 1)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Hit_Of_An_Enemy_Hero_Is_Misjudged_As_The_Own_One()
    local hero = SendToArena(object)
    local healths = {}

    ControlHealth(healths)
    Replace(object.brain, 'Act', function() end)
    BringEnemy(arena + east * 700)

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 350 }
    }

    local damage = WeakenEnemies(hero, creeps[1])

    -- How Many Hits Of The Hero The Creep Withstands, And Whether The Hero Thinks That It Can Hit The Creep Once Without Leaving It To The Enemy Hero
    for _, case in ipairs {
        { error = 0, hitCount = 1.5, isPrepared = false },
        { error = 0, hitCount = 1.7, isPrepared = true },
        { error = 0.25, hitCount = 1.34, isPrepared = true },
        { error = -0.2, hitCount = 1.92, isPrepared = false }
    } do
        Replace(object.levels, 'GetDamageError', function() return case.error end)
        healths[creeps[1]] = function() return damage * case.hitCount end
        coroutine.yield()
        Expect('whether a creep that withstands ' .. case.hitCount .. ' hits is prepared with an error of ' .. case.error, #object.farming.GetSwings() > 0, case.isPrepared)
    end

    Testing.Delete(entityIDs[1])
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainGlaciusBot@5
function checks.Creep_Is_Not_Prepared_For_Two_Enemy_Heroes_Together()
    local hero = SendToArena(object)
    local healths = {}

    ControlHealth(healths)
    Replace(object.brain, 'Act', function() end)
    BringEnemy(arena + east * 700)

    local _, secondID = BringEnemy(arena + east * 700 + north * 150, 2)

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 350 }
    }

    local damage = WeakenEnemies(hero, creeps[1])

    -- After A Hit Of The Hero, The Creep Withstands Another One Of Either Enemy Hero, But Not One Of Both
    healths[creeps[1]] = function() return damage * 1.7 end
    coroutine.yield()
    Expect('how many swings are planned at a creep that the two enemy heroes would take', #object.farming.GetSwings(), 0)

    Testing.Kill(secondID)
    coroutine.yield()
    coroutine.yield()

    local swing = object.farming.GetSwings()[1]

    Expect('whether a swing is planned once one of them is gone', swing ~= nil, true)
    Expect('whether the hit takes the creep', swing.takes, false)
    Testing.Delete(entityIDs[1])
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainFlintBeastwoodBot@5 bots2:BrainGlaciusBot@5
function checks.Enemy_Hero_In_A_Swing_Counts_As_One_That_Is_Ready()
    local hero = SendToArena(object)
    local enemy, enemyID = BringEnemy(arena + east * 700)

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 350 }
    }

    LowerHealth(creeps[1], entityIDs[1], object.attack.GetDamage(hero, creeps[1]) * 1.8)

    local health, swingCount, wasSwinging = creeps[1]:GetHealth(), 0, false

    -- The Enemy Hero Swings At The Creep Again And Again, And Breaks Off Each Swing Before It Strikes
    for _ = 1, 100 do
        local impactTime = enemy:GetHeroUnit():GetAttackTiming().impactTime

        if impactTime == nil then
            Testing.OrderAttack(enemyID, entityIDs[1])
        elseif impactTime - HoN.GetGameTime() <= 2 * object.attack.stepLength then
            Testing.OrderHold(enemyID)
        end

        if impactTime ~= nil and not wasSwinging then
            swingCount = swingCount + 1
        end

        wasSwinging = impactTime ~= nil
        coroutine.yield()

        if creeps[1]:GetHealth() < health then
            error('the hero has left the creep to the enemy hero during its swing ' .. swingCount)
        end
    end

    if swingCount < 5 then
        error('the enemy hero has only swung ' .. swingCount .. ' times')
    end

    Testing.Delete(entityIDs[1])
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Enemy_Hero_That_Has_Struck_Out_Of_Sight_Is_Not_Ready()
    local hero = SendToArena(object)
    local enemy, enemyID = BringEnemy(arena + east * 900)
    local stepLength = object.attack.stepLength
    local healths = {}

    ControlHealth(healths)
    Replace(object.brain, 'Act', function() end)

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 350 },
        { team = object:GetTeam(), kind = 'Siege', position = arena + east * 900 + north * 300 }
    }

    -- A Single Hit Of The Enemy Hero Would Take The Creep After One Of This Hero
    local damage = WeakenEnemies(hero, creeps[1])

    healths[creeps[1]] = function() return damage * 1.5 end

    -- Turns The Hero To The Creep
    object:OrderEntity(hero, 'Attack', creeps[1])
    WaitFor('the hero to begin a swing', 5, function() return hero:GetAttackTiming().impactTime ~= nil end)
    object:Order(hero, 'Hold')

    local enemyHero = enemy:GetHeroUnit()

    Testing.OrderAttack(enemyID, entityIDs[2])
    WaitFor('the enemy hero to begin a swing', 5, function() return enemyHero:GetAttackTiming().impactTime ~= nil end)

    -- The Enemy Hero Strikes Out Of Sight, And Comes Into Sight Again Right Before This Hero Strikes, Who Is Then Ready Again Before The Next Hit Of The Enemy Hero Can Land
    local strikeTime = enemyHero:GetAttackTiming().impactTime

    Testing.ApplyState(enemyID, 'State_Pet_Stealth', strikeTime - HoN.GetGameTime() + 2 * stepLength)
    WaitFor('the enemy hero to go out of sight', 1, function() return enemyHero:GetPosition() == nil end)
    WaitFor('the time to swing', 1, function() return HoN.GetGameTime() >= strikeTime + 5 * stepLength - hero:GetAdjustedAttackActionTime() end)
    object:OrderEntity(hero, 'Attack', creeps[1])
    WaitFor('the enemy hero to come into sight again', 1, function() return enemyHero:GetPosition() ~= nil end)
    coroutine.yield()
    Expect('whether the hero still swings', hero:GetAttackTiming().impactTime ~= nil, true)
    Expect('whether the game tells that the enemy hero is not ready', enemyHero:GetAttackTiming().readyTime, nil)
    Expect('whether the swing goes on', #object.farming.GetSwings() > 0 and object.farming.GetSwings()[1].target == creeps[1], true)

    for _, entityID in ipairs(entityIDs) do
        Testing.Delete(entityID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Two_Masters_Do_Not_Hold_Each_Other_In_Broken_Swings()
    local enemy = GetBots(GetEnemyTeam())[1]
    local Act = enemy.brain.Act
    local place = arena + east * 700
    local hero = SendToArena(object)

    BringEnemy(place)
    Replace(enemy.map, 'GetCreepMeeting', function() return Vector3.Create(place.x, place.y) end)
    Replace(enemy.brain, 'Act', Act)

    -- Lets The Two Heroes Play Until The Condition Holds, And Returns How Many Swings They Have Broken Off
    local function CountBrokenSwings(seconds, condition)
        local heroes, wereSwinging, count = { hero, enemy:GetHeroUnit() }, {}, 0
        local deadline = HoN.GetGameTime() + seconds * 1000

        while HoN.GetGameTime() < deadline and not condition() do
            for index, unit in ipairs(heroes) do
                -- The Enemy Hero Can Walk Out Of Sight Between Two Waves
                local timing = unit:GetAttackTiming() or {}

                if wereSwinging[index] and timing.impactTime == nil and timing.readyTime == nil then
                    count = count + 1
                end

                wereSwinging[index] = timing.impactTime ~= nil
            end

            coroutine.yield()
        end

        return count
    end

    -- More Than One Hit Of Either Hero Does, And Less Than Two, So Whoever Strikes First Leaves The Creep To The Other
    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 350 }
    }

    local damage = object.attack.GetDamage(hero, creeps[1])

    LowerHealth(creeps[1], entityIDs[1], damage * 1.5)

    local count = CountBrokenSwings(8, function() return IsDead(creeps[1]) end)

    if count > 2 then
        error('the two heroes have broken off ' .. count .. ' swings at one creep')
    end

    -- Whoever Comes First Takes The Creep Once One Hit Is Enough, And Nobody Else Is There To Do It
    if not IsDead(creeps[1]) then
        LowerHealth(creeps[1], entityIDs[1], damage * 0.8)
        WaitFor('the death of the creep', 5, function() return IsDead(creeps[1]) end)
    end

    -- Each Hero Has A Creep To Deny, Whose Death Changes How Long The Other One Lives
    for _, health in ipairs { 200, 250, 270 } do
        local first, _, EndFirst = StartFight(arena + east * 350 + north * 250, GetEnemyTeam(), 'Melee', health, { 'Melee', 'Melee' }, false)
        local second, _, EndSecond = StartFight(arena + east * 350 - north * 250, object:GetTeam(), 'Melee', health, { 'Melee', 'Melee' }, false)

        count = CountBrokenSwings(20, function() return IsDead(first) and IsDead(second) end)
        EndFirst()
        EndSecond()

        if count > 6 then
            error('the two heroes have broken off ' .. count .. ' swings at two creeps with ' .. health .. ' health')
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Swing_Goes_On_While_Another_Creep_Is_Hardly_Better()
    local hero = SendToArena(object)
    local healths = {}

    ControlHealth(healths)

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 300 + north * 250 },
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 300 - north * 250 }
    }

    -- Both Creeps Die Before The Hero Could Swing Twice, And In Turns, One Of Them Has A Little Too Much Health To Be A Sure Last Hit
    for index, creep in ipairs(creeps) do
        local lowest, highest = object.attack.GetDamage(hero, creep)

        healths[creep] = function(time)
            local isSure = math.floor(HoN.GetGameTime() / 200) % 2 == index - 1

            return time < HoN.GetGameTime() + 1500 and (isSure and lowest or lowest + (highest - lowest) * 0.1) or 0
        end
    end

    WaitFor('the first swing', 5, function() return hero:GetAttackTiming().impactTime ~= nil end)
    WaitFor('the end of the first swing', 5, function() return hero:GetAttackTiming().impactTime == nil end)
    Expect('whether the first swing has struck', hero:GetAttackTiming().readyTime ~= nil, true)

    for _, entityID in ipairs(entityIDs) do
        Testing.Delete(entityID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Swing_Of_An_Enemy_Hero_Does_Not_Change_The_Plan()
    local hero = SendToArena(object)
    local healths = {}

    ControlHealth(healths)
    BringEnemy(arena + east * 700)

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 350 }
    }

    local damage = object.attack.GetDamage(hero, creeps[1])
    local hitCount = 1.5

    -- The Lowest Health Counts On A Hit Of The Enemy Hero, Which Begins A Swing And Breaks It Off Again And Again, Unless The Bot Asks What Comes Without The Players
    healths[creeps[1]] = function(_, future)
        local isSwinging = future == nil and math.floor(HoN.GetGameTime() / 200) % 2 == 0

        return damage * (isSwinging and hitCount - 0.9 or hitCount), damage * hitCount
    end

    for _ = 1, 60 do
        coroutine.yield()
        Expect('when a swing strikes at a creep that withstands more than one hit', hero:GetAttackTiming().impactTime, nil)
    end

    hitCount = 0.95
    WaitFor('the swing at a creep that withstands less than one hit', 5, function() return hero:GetAttackTiming().impactTime ~= nil end)
    WaitFor('the end of the swing', 5, function() return hero:GetAttackTiming().impactTime == nil end)
    Expect('whether the swing has struck', hero:GetAttackTiming().readyTime ~= nil, true)

    for _, entityID in ipairs(entityIDs) do
        Testing.Delete(entityID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_That_Can_Die_Early_Comes_First_Beside_An_Enemy_Hero()
    local hero = SendToArena(object)
    local healths, worths = {}, {}
    local GetBounty, GetDamage = object.attack.GetBounty, object.attack.GetDamage

    ControlHealth(healths)
    Replace(object.brain, 'Act', function() end)
    BringEnemy(arena + east * 700)

    Replace(object.attack, 'GetBounty', function(creep)
        if worths[creep] == nil then
            return GetBounty(creep)
        end

        return worths[creep], 0
    end)

    -- The Enemy Hero Is Near Enough, But Too Weak To Take Either Creep
    Replace(object.attack, 'GetDamage', function(attacker, target)
        if attacker ~= hero and attacker:IsHero() then
            return 1, 1
        end

        return GetDamage(attacker, target)
    end)

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * 300 + north * 100 },
        { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * 300 - north * 100 }
    }

    local health = GetDamage(hero, creeps[1]) * 0.8
    local DieEarly, DieLate = DieIn(1500, health), DieIn(3000, health)

    -- There Is Time For Both, But Not If The Hero Begins With The One That Is Worth A Little More
    worths[creeps[1]], worths[creeps[2]] = 110, 100
    healths[creeps[1]] = DieLate
    healths[creeps[2]] = function(time) return DieEarly(time), DieLate(time) end
    coroutine.yield()

    local plan = object.farming.GetSwings()

    Expect('how many swings are planned', #plan, 2)
    Expect('whether the first one is at the creep that can die early', plan[1].target == creeps[2], true)

    for _, entityID in ipairs(entityIDs) do
        Testing.Delete(entityID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_Is_Prepared_Before_Others_Are_Free_To_Kill_It()
    local hero = SendToArena(object)
    local healths = {}

    ControlHealth(healths)
    Replace(object.brain, 'Act', function() end)

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * 300 + north * 100 },
        { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * 300 - north * 100 }
    }

    local damage = object.attack.GetDamage(hero, creeps[1])

    -- One Hit Takes The First Creep, Whose Attackers Then Turn To The Second One, Which Needs Two
    healths[creeps[1]] = DieIn(5000, damage * 0.8)
    healths[creeps[2]] = function(time, future) return DieIn(future ~= nil and future.hits ~= nil and 3000 or 10000, damage * 1.5)(time) end
    coroutine.yield()

    local plan = object.farming.GetSwings()

    Expect('how many swings are planned', #plan, 3)
    Expect('whether the first one is at the creep that others will turn to', plan[1].target == creeps[2], true)
    Expect('whether the last one takes the creep that keeps them busy', plan[3].target == creeps[1] and plan[3].takes, true)

    for _, entityID in ipairs(entityIDs) do
        Testing.Delete(entityID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_That_Only_An_Enemy_Hero_Can_Take_First_Counts_Too()
    local hero = SendToArena(object)
    local GetDamage, GetHitCreep = object.attack.GetDamage, FollowHits()
    local healths = {}

    ControlHealth(healths)
    Replace(object.brain, 'Act', function() end)
    BringEnemy(arena + east * 700)

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * 300 + north * 100 },
        { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * 300 - north * 100 }
    }

    local damage = GetDamage(hero, creeps[1])

    -- The Enemy Hero Can Take The First Creep At Once, Which Withstands Two Hits Of This Hero, But Does Hardly Anything To The Second One
    Replace(object.attack, 'GetDamage', function(attacker, target)
        if attacker ~= hero and attacker:IsHero() then
            local enemyDamage = target == creeps[1] and damage * 3 or 1

            return enemyDamage, enemyDamage
        end

        return GetDamage(attacker, target)
    end)

    -- Others Wear The Second Creep Down So Slowly That It Can Wait, Unless Those Who Attack The First One Turn To It
    healths[creeps[1]] = function() return damage * 2.5 end

    healths[creeps[2]] = function(time, future)
        if GetHitCreep(future) == creeps[1] then
            return DieIn(3000, damage * 1.5)(time)
        end

        return damage * (time < HoN.GetGameTime() + 5500 and 1.5 or 1.4)
    end

    coroutine.yield()

    local plan = object.farming.GetSwings()

    Expect('how many swings are planned', #plan, 2)
    Expect('whether the first one is at the creep that others will turn to', plan[1].target == creeps[2], true)
    Expect('whether the last one takes it', plan[2].target == creeps[2] and plan[2].takes, true)

    for _, entityID in ipairs(entityIDs) do
        Testing.Delete(entityID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_That_Is_Dead_Before_Any_Hit_Is_Not_The_First()
    local hero = SendToArena(object)
    local GetHitCreep = FollowHits()
    local healths = {}

    ControlHealth(healths)
    Replace(object.brain, 'Act', function() end)

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * 300 },
        { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * 300 + north * 100 },
        { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * 300 - north * 100 }
    }

    local damage = object.attack.GetDamage(hero, creeps[1])

    -- Nobody Can Take The First Creep Any More, And Once The Hero Has Taken The Second One, Others Turn To The Third One
    healths[creeps[1]] = DieIn(100, damage * 0.8)
    healths[creeps[2]] = DieIn(5000, damage * 0.8)

    healths[creeps[3]] = function(time, future)
        if GetHitCreep(future) == creeps[2] then
            return DieIn(3000, damage * 1.5)(time)
        end

        return damage * (time < HoN.GetGameTime() + 5500 and 1.5 or 1.4)
    end

    coroutine.yield()

    local plan = object.farming.GetSwings()

    Expect('how many swings are planned', #plan, 3)
    Expect('whether the first one is at the creep that others will turn to', plan[1].target == creeps[3], true)

    for _, entityID in ipairs(entityIDs) do
        Testing.Delete(entityID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Hero_Does_Not_Swing_To_And_Fro_Between_Two_Creeps()
    local hero = SendToArena(object)
    local GetHitCreep = FollowHits()
    local healths = {}

    ControlHealth(healths)

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * 300 + north * 100 },
        { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * 300 - north * 100 }
    }

    local delay = object.attack.GetLandingTime(hero, creeps[1]) - HoN.GetGameTime() + 300

    -- The Hero Can Take Either Creep At Once, After Which The Other One Dies Before The Next Swing
    for _, creep in ipairs(creeps) do
        local health = object.attack.GetDamage(hero, creep) * 0.8

        healths[creep] = function(time, future)
            return DieIn(GetHitCreep(future) ~= nil and delay or 10000, health)(time)
        end
    end

    WaitFor('the first swing', 5, function() return hero:GetAttackTiming().impactTime ~= nil end)

    local target = hero:GetAttackTarget()

    WaitFor('the end of the first swing', 5, function()
        if hero:GetAttackTiming().impactTime == nil then
            return true
        end

        Expect('whether the hero still swings at the same creep', hero:GetAttackTarget() == target, true)

        return false
    end)

    Expect('whether the first swing has struck', hero:GetAttackTiming().readyTime ~= nil, true)

    for _, entityID in ipairs(entityIDs) do
        Testing.Delete(entityID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Swing_Of_An_Enemy_Hero_At_Another_Creep_Does_Not_Change_The_Plan()
    local hero = SendToArena(object)
    local enemy, enemyID = BringEnemy(arena + east * 700)
    local swingCount, wasSwinging, former = 0, false, nil

    Replace(object.brain, 'Act', function() end)

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 350 + north * 100 },
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 350 - north * 100 }
    }

    -- The Hero Can Take The First Creep At Once, And The Second One Only After Another Hit
    for index, hitCount in ipairs { 0.8, 1.6 } do
        LowerHealth(creeps[index], entityIDs[index], object.attack.GetDamage(hero, creeps[index]) * hitCount)
    end

    -- The Enemy Hero Swings At The Second Creep Again And Again, And Breaks Off Each Swing Before It Strikes
    for _ = 1, 100 do
        local impactTime = enemy:GetHeroUnit():GetAttackTiming().impactTime

        if impactTime == nil then
            Testing.OrderAttack(enemyID, entityIDs[2])
        elseif impactTime - HoN.GetGameTime() <= 2 * object.attack.stepLength then
            Testing.OrderHold(enemyID)
        end

        swingCount = swingCount + (impactTime ~= nil and not wasSwinging and 1 or 0)
        wasSwinging = impactTime ~= nil
        coroutine.yield()

        local description = ''

        for _, swing in ipairs(object.farming.GetSwings()) do
            description = description .. (swing.takes and ' takes ' or ' prepares ') .. (swing.target == creeps[1] and 'the first' or 'the second')
        end

        Expect('what the hero plans during swing ' .. swingCount .. ' of the enemy hero', description, former or description)
        former = description
    end

    if swingCount < 5 then
        error('the enemy hero has only swung ' .. swingCount .. ' times')
    end

    Expect('whether the hero plans anything', former ~= '', true)

    for _, entityID in ipairs(entityIDs) do
        Testing.Delete(entityID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Plan_Is_Kept_As_Long_As_Everything_Comes_As_Forecast()
    SendToArena(object)

    local CountPlans = WatchPlans()
    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 350 }
    }

    CountPlans(10)

    local count = CountPlans(40)

    if count < 2 or count > 10 then
        error('the hero plans ' .. count .. ' times in 40 frames in which nothing happens')
    end

    WaitFor('the turn of the hero', 2, object.farming.IsTurn)
    CountPlans(2)
    Expect('how often the hero plans right after its turn', CountPlans(3), 0)
    Testing.DamageEntity(entityIDs[1], creeps[1]:GetHealth() / 4)
    Expect('whether the hero plans anew after a hit that it has not foreseen', CountPlans(2) > 0, true)
    Testing.Delete(entityIDs[1])
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Nobody_Asks_A_Unit_That_Is_Gone()
    local hero = SendToArena(object)
    local enemy = GetBots(GetEnemyTeam())[1]
    local heroName = enemy:GetHeroUnit():GetTypeName()
    local asked = checking.CatchLostQuestions(hero)

    -- The Questions Come Only In Frames In Which The Hero Goes By Its Last Plan, Which Are Not All
    for index = 1, 5 do
        for _, case in ipairs { { name = 'a copy of a hero', typeName = heroName, playerID = enemy:GetPlayerID() }, { name = 'a creep', typeName = 'Creep_HellbourneMelee', playerID = -1 } } do
            local place = arena + east * 350
            local entityID = Testing.SpawnUnit(case.typeName, case.playerID, GetEnemyTeam(), place.x, place.y)

            Testing.OrderHold(entityID)

            local unit = WaitFor(case.name .. ' to come into sight', 5, function()
                for unit, actor in pairs(object.forecast.GetScene().byUnit) do
                    if actor.typeName == case.typeName and unit ~= hero and not actor.isOwn then
                        return unit
                    end
                end
            end)

            -- Until The Hero Has Planned With It, On Its Turn Or Before
            for _ = 1, 10 + index do
                coroutine.yield()
            end

            Testing.Delete(entityID)

            for _ = 1, 10 do
                coroutine.yield()
            end

            Expect('whether ' .. case.name .. ' is gone', unit:IsValid(), false)
        end
    end

    Expect('what is asked of copies of a hero and of creeps that are gone', table.concat(asked, ' '), '')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Hero_Plans_Anew_Once_An_Enemy_Hero_Has_Struck()
    local hero = SendToArena(object)
    local enemy, enemyID = BringEnemy(arena + east * 500)
    local CountPlans = PlanOnlyWithReason()
    local enemyHero = enemy:GetHeroUnit()

    CountPlans(4)
    Expect('how often the hero plans while the enemy hero stands ready', CountPlans(20), 0)

    -- Hits On Its Own Hero Are In No Forecast Of The Bot
    Testing.OrderAttack(enemyID, GetHeroID(object))
    WaitFor('the swing of the enemy hero', 5, function() return enemyHero:GetAttackTiming().impactTime ~= nil end)
    CountPlans(1)
    WaitFor('the strike of the enemy hero', 5, function() return enemyHero:GetAttackTiming().impactTime == nil end)
    Expect('how often the hero plans when the enemy hero has struck, and is not ready any more', CountPlans(3), 1)
    Expect('whether the hero is still alive', hero:IsAlive(), true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Hero_Plans_Anew_In_The_Frame_In_Which_It_Can_Strike_Again()
    local hero, heroID = SendToArena(object), GetHeroID(object)

    -- A Creep Out Of Reach Can Be Struck Unless The Hero Cannot Walk Up To It
    for _, hindrance in ipairs {
        { name = 'a stun', distance = 350, Apply = function() Testing.Stun(heroID, 500) end },
        { name = 'being disarmed', distance = 350, Apply = function() Testing.ApplyState(heroID, 'State_SpikedBola', 500) end },
        { name = 'being held', distance = hero:GetAttackRange() + 300, Apply = function() Testing.ApplyState(heroID, 'State_Moraxus_Ability3_Immobilize', 500) end }
    } do
        local creeps, entityIDs = SpawnCreeps {
            { team = GetEnemyTeam(), kind = 'Ranged', position = hero:GetPosition() + east * hindrance.distance }
        }
        local canStrike, isPlanned = nil, false

        Testing.Stun(entityIDs[1], 60000)
        LowerHealth(creeps[1], entityIDs[1], object.attack.GetDamage(hero, creeps[1]) * 0.7)
        Replace(object.brain, 'Act', function()
            canStrike, isPlanned = object.attack.GetLandingTime(hero, creeps[1]) ~= nil, object.farming.GetSwings()[1] ~= nil
        end)
        Replace(object.farming, 'IsTurn', function() return true end)
        WaitFor('the plan before ' .. hindrance.name, 5, function() return isPlanned end)
        Replace(object.farming, 'IsTurn', function() return false end)
        hindrance.Apply()
        WaitFor('the beginning of ' .. hindrance.name, 5, function() return canStrike == false end)
        Expect('whether the hero plans anything during ' .. hindrance.name, isPlanned, false)
        WaitFor('the end of ' .. hindrance.name, 5, function() return canStrike end)
        Expect('whether the hero has a plan in the first frame after ' .. hindrance.name, isPlanned, true)
        Testing.Delete(entityIDs[1])
        coroutine.yield()
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Hero_Plans_Anew_When_Somebody_Turns_To_Another_Target()
    SendToArena(object)

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 100 },
        { team = object:GetTeam(), kind = 'Siege', position = arena + east * 100 + north * 300 },
        { team = object:GetTeam(), kind = 'Siege', position = arena + east * 100 - north * 300 }
    }

    -- Those Who Are Attacked Do Nothing Themselves
    Testing.Stun(entityIDs[2], 60000)
    Testing.Stun(entityIDs[3], 60000)

    local CountPlans = PlanOnlyWithReason()

    CountPlans(4)
    Expect('how often the hero plans while the creep attacks nobody', CountPlans(20), 0)

    -- The Creep Is Still On Its Way Each Time, So Nobody Has Lost Any Health
    for index = 2, 3 do
        Testing.OrderAttack(entityIDs[1], entityIDs[index])
        WaitFor('the creep to name creep ' .. index, 3, function() return creeps[1]:GetAttackTarget() == creeps[index] end)
        Expect('whether the hero plans anew when the creep attacks creep ' .. index, CountPlans(3) > 0, true)
        Expect('how often the hero plans while the creep goes on with that', CountPlans(3), 0)
    end

    for _, entityID in ipairs(entityIDs) do
        Testing.Delete(entityID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Hero_Plans_Anew_Once_A_Hit_Has_Shown_How_Hard_It_Was()
    local hero = SendToArena(object)
    local kills = hero:GetCreepKills()

    WidenDamage(0.6)

    local creep, _, End = StartFight(arena + east * 300, GetEnemyTeam(), 'Melee', 150, { 'Melee' }, true)
    local CountPlans = PlanOnlyWithReason()

    for index = 1, 2 do
        CountPlans(5)

        local health, swing = creep:GetHealth(), object.farming.GetSwings()[1]

        Expect('whether the hero wants to strike long after hit ' .. index, swing ~= nil and swing.landingTime > HoN.GetGameTime() + 1500, true)
        WaitFor('hit ' .. index, 3, function() return creep:GetHealth() < health end)
        Expect('whether the hero plans anew after hit ' .. index, CountPlans(2) > 0, true)
    end

    Expect('how many creeps the hero has taken', hero:GetCreepKills() - kills, 0)
    End()
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Swing_Is_Broken_Off_Once_A_Hit_Has_Not_Come_That_Was_Open()
    local hero = SendToArena(object)
    local GetHealth = object.forecast.GetHealth
    local healths = {}

    ControlHealth(healths)

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 300 }
    }
    local creep = creeps[1]
    local fullHealth, damage = creep:GetHealth(), object.attack.GetDamage(hero, creep)
    local hitTime = HoN.GetGameTime() + 1500

    -- Until Then, The Bot Takes It For Possible That Somebody Hits The Creep Twice, Which Nobody Does
    healths[creep] = function(time, future)
        -- The Hero Keeps A Plan Only If Its Forecast Knows The Creep, Which It Does Once Somebody Has Asked About It
        GetHealth(creep, time, future)

        local isOpen = (future ~= nil and future.time or HoN.GetGameTime()) < hitTime

        if not isOpen or time < hitTime then
            return fullHealth
        end

        return time < hitTime + 500 and fullHealth - 10 or damage * 0.5, fullHealth
    end

    WaitFor('the swing', 5, function() return hero:GetAttackTiming().impactTime ~= nil end)
    Expect('whether the swing began before the time of the hit', HoN.GetGameTime() < hitTime, true)
    WaitFor('the end of the swing', 5, function() return hero:GetAttackTiming().impactTime == nil end)
    Expect('whether the hero has struck', hero:GetAttackTiming().readyTime ~= nil, false)
    Testing.Delete(entityIDs[1])
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Swing_Never_Begins_From_An_Old_Plan()
    local hero = SendToArena(object)
    local CountPlans = WatchPlans()

    Replace(object.farming, 'IsTurn', function() return false end)

    -- Only One Creep Attacks, So Nothing Unforeseen Happens For Long
    local creep, _, End = StartFight(arena + east * 300, GetEnemyTeam(), 'Melee', 150, { 'Melee' }, true)

    WaitFor('the swing of the hero', 10, function() return hero:GetAttackTiming().impactTime ~= nil end)

    local _, planTime = CountPlans(0)

    Expect('whom the hero swings at', hero:GetAttackTarget(), creep)

    if HoN.GetGameTime() - planTime > 3 * object.attack.stepLength then
        error('the hero begins its swing ' .. HoN.GetGameTime() - planTime .. ' ms after it has thought about it last')
    end

    End()
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Swing_That_Began_As_Planned_Is_Thought_Over_Only_With_News()
    local hero = SendToArena(object)
    local CountPlans = WatchPlans()
    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 300 },
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 300 + north * 200 }
    }
    local damage = object.attack.GetDamage(hero, creeps[1])

    for index = 1, 2 do
        Replace(object.farming, 'IsTurn', function() return true end)
        LowerHealth(creeps[index], entityIDs[index], damage * 0.8)
        WaitFor('swing ' .. index, 5, function() return hero:GetAttackTiming().impactTime ~= nil and hero:GetAttackTarget() == creeps[index] end)

        if index == 1 then
            local swingTime = hero:GetAttackTiming().impactTime - hero:GetAdjustedAttackActionTime()
            local _, planTime = CountPlans(1)

            Replace(object.farming, 'IsTurn', function() return false end)
            Expect('whether the hero plans because its swing has begun', planTime > swingTime, false)
            Expect('how often the hero plans while it swings', CountPlans(4), 0)
            WaitFor('the strike', 5, function() return hero:GetAttackTiming().impactTime == nil end)
            Expect('whether the hero plans after its strike', CountPlans(2) > 0, true)
            WaitFor('the death of the first creep', 5, function() return IsDead(creeps[1]) end)
        else
            CountPlans(1)
            Testing.DamageEntity(entityIDs[2], damage * 0.4)
            Expect('whether the hero plans during a swing after a hit that it has not foreseen', CountPlans(2) > 0, true)
        end
    end

    Testing.Delete(entityIDs[2])
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Swing_Is_Thought_Over_Once_An_Enemy_Hero_Has_Struck()
    local hero = SendToArena(object)
    local enemy, enemyID = BringEnemy(arena + east * 500)
    local enemyHero = enemy:GetHeroUnit()
    local Act, CountPlans = object.brain.Act, WatchPlans()
    local isFree = false

    Replace(object.brain, 'Act', function()
        if isFree then
            Act()
        end
    end)

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 300 }
    }

    LowerHealth(creeps[1], entityIDs[1], object.attack.GetDamage(hero, creeps[1]) * 0.8)

    -- Hits On Its Own Hero Are In No Forecast Of The Bot
    Testing.OrderAttack(enemyID, GetHeroID(object))

    -- The Hero Has To Be In Its Swing When The Enemy Hero Strikes
    WaitFor('the swing of the enemy hero', 5, function()
        local impactTime = enemyHero:GetAttackTiming().impactTime

        return impactTime ~= nil and impactTime - HoN.GetGameTime() <= 6 * object.attack.stepLength
    end)

    isFree = true
    WaitFor('the swing of the hero', 1, function() return hero:GetAttackTiming().impactTime ~= nil end)
    Replace(object.farming, 'IsTurn', function() return false end)
    CountPlans(1)
    Expect('whether the enemy hero is still in its swing', enemyHero:GetAttackTiming().impactTime ~= nil, true)
    WaitFor('the strike of the enemy hero', 1, function() return enemyHero:GetAttackTiming().impactTime == nil end)
    Expect('whether the hero is still in its swing', hero:GetAttackTiming().impactTime ~= nil, true)
    Expect('whether the hero plans during its swing when the enemy hero has struck', CountPlans(1) > 0, true)
    Testing.Delete(entityIDs[1])
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_Of_The_Jungle_That_Attacks_The_Hero_Brings_No_Mistake()
    local hero = SendToArena(object)
    local forecast = object.forecast
    local mistakes = {}
    local neutralID = Testing.SpawnUnit('Neutral_Catman', -1, HoN.GetNeutralTeam(), arena.x + 250, arena.y)
    local neutral = WaitFor('the creep of the jungle to come into sight', 5, function()
        for _, unit in pairs(HoN.GetUnitsInRadius(arena, 500, units + alive)) do
            if unit:GetTeam() == HoN.GetNeutralTeam() then
                return unit
            end
        end
    end)

    -- Nobody Asks This Future Anything Before The Creep Of The Jungle Takes Part
    local future = forecast.LeaveOutPlayers()

    Replace(_G, 'Echo', function(text) table.insert(mistakes, text) end)
    Testing.OrderAttack(neutralID, GetHeroID(object))
    WaitFor('the creep of the jungle to attack the hero', 5, function() return neutral:GetAttackTarget() == hero end)
    coroutine.yield()
    forecast.Look()
    Expect('whether all has come as in the earlier future', forecast.IsFulfilled(future), true)
    Expect('what the earlier future tells about the creep of the jungle', forecast.GetHealth(neutral, HoN.GetGameTime() + 1000, future), nil)
    Expect('whether the last future tells about it', forecast.GetHealth(neutral, HoN.GetGameTime() + 1000, forecast.LeaveOutPlayers(true)) ~= nil, true)

    for _ = 1, 60 do
        coroutine.yield()
    end

    Expect('what was logged', table.concat(mistakes, ' '), '')
    Testing.Delete(neutralID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_Of_The_Jungle_Does_Not_Keep_A_Hero_Away_From_Its_Lane()
    local hero = SendToArena(object)
    local neutralIDs = {}

    -- A Little Farther Away Than They Notice Somebody
    for index = 1, 3 do
        neutralIDs[index] = Testing.SpawnUnit('Neutral_Catman', -1, HoN.GetNeutralTeam(), arena.x + index * 150 - 300, arena.y - 500)
    end

    Expect('the creeps that others have killed', table.concat(MissCreeps(hero, 16), ' '), '')

    for _, neutralID in ipairs(neutralIDs) do
        Testing.Delete(neutralID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Camp_That_Fights_Own_Creeps_Behind_A_Hero_Does_Not_Keep_It_From_The_Others()
    -- A Lane That Leads Through The Arena, With The Own Base In The West
    Replace(object.map, 'GetLaneDistance', function(_, position) return position.x end)
    Replace(object.map, 'GetLanePosition', function(_, distance) return Vector3.Create(distance, arena.y) end)

    local hero = SendToArena(object)
    local descriptions, neutralIDs = {}, {}

    for index = 1, 3 do
        local place = arena + east * -650 + north * (index * 150 - 300)

        neutralIDs[index] = Testing.SpawnUnit('Neutral_Catman', -1, HoN.GetNeutralTeam(), place.x, place.y)
        descriptions[index] = { team = object:GetTeam(), kind = 'Melee', position = place - east * 110 }
    end

    local creeps, creepIDs = SpawnCreeps(descriptions)

    -- The Fight Behind The Hero Lasts As Long As The Check
    local missed = MissCreeps(hero, 6, function()
        for index = 1, 3 do
            Testing.Refresh(neutralIDs[index])
            Testing.Refresh(creepIDs[index])
            Testing.OrderAttack(creepIDs[index], neutralIDs[index])
        end

        WaitFor('the camp to fight', 5, function()
            local count = 0

            for _, actor in ipairs(object.forecast.GetScene().actors) do
                count = count + (actor.team == HoN.GetNeutralTeam() and actor.targetUnit ~= nil and actor.targetUnit ~= hero and 1 or 0)
            end

            return count == #neutralIDs
        end)
    end)

    Expect('the creeps that others have killed', table.concat(missed, ' '), '')

    for index = 1, 3 do
        Expect('whether creep ' .. index .. ' has fought the camp to the end', creeps[index]:IsAlive(), true)
        Testing.Delete(neutralIDs[index])
        Testing.Delete(creepIDs[index])
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@5|BrainGlaciusBot@5|BrainGlaciusBot@5|BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainGlaciusBot@5|BrainGlaciusBot@5|BrainGlaciusBot@5|BrainGlaciusBot@5
function checks.Only_Heroes_Of_A_Team_On_The_Same_Lane_Plan_Together()
    local bots, turnCounts = {}, {}

    for _, team in ipairs { object:GetTeam(), GetEnemyTeam() } do
        for _, bot in ipairs(GetBots(team)) do
            table.insert(bots, bot)
            WaitFor('the lane of a bot', 200, function() return bot.brain.lane ~= nil end)
        end
    end

    for _ = 1, 40 do
        local lanes = {}

        coroutine.yield()

        for index, bot in ipairs(bots) do
            if bot.farming.IsTurn() then
                turnCounts[index] = (turnCounts[index] or 0) + 1
                lanes[bot:GetTeam() .. ' ' .. bot.brain.lane] = true
            end
        end

        local lane = next(lanes)

        Expect('which other heroes plan in the same frame as those of ' .. tostring(lane), next(lanes, lane), nil)
    end

    for index in ipairs(bots) do
        Expect('how often bot ' .. index .. ' has its turn', turnCounts[index], turnCounts[1])
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Swing_Goes_On_While_The_Creep_Comes_Nearer()
    local hero = SendToArena(object)
    local kills = hero:GetCreepKills()
    local creepCount = 4

    for index = 1, creepCount do
        local creeps, entityIDs = SpawnCreeps {
            { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 1100 }
        }

        LowerHealth(creeps[1], entityIDs[1], object.attack.GetDamage(hero, creeps[1]) * 0.8)
        Testing.OrderMove(entityIDs[1], arena.x, arena.y)

        local wasSwinging = false

        WaitFor('the death of creep ' .. index, 10, function()
            local timing = hero:GetAttackTiming()

            if wasSwinging and timing.impactTime == nil and timing.readyTime == nil then
                error('the hero breaks off its swing at creep ' .. index)
            end

            wasSwinging = timing.impactTime ~= nil

            return IsDead(creeps[1])
        end)
    end

    coroutine.yield()
    Expect('how many creeps the hero has taken', hero:GetCreepKills() - kills, creepCount)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_That_Costs_More_Than_It_Brings_Is_Left_Alone()
    local hero = SendToArena(object)
    local kills = hero:GetCreepKills()

    -- A Danger Whose Reach Begins Between The Hero And The Place From Where It Would Strike
    Replace(object.danger, 'GetLoss', function(x) return x > arena.x + 150 and 1000 or 0 end)

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 1000 }
    }

    LowerHealth(creeps[1], entityIDs[1], object.attack.GetDamage(hero, creeps[1]) * 0.8)

    for _ = 1, 60 do
        Expect('how many swings are planned at the creep', #object.farming.GetSwings(), 0)
        coroutine.yield()
    end

    -- The Hero Strikes From Outside Of This Reach At A Creep Within It
    Replace(object.danger, 'GetLoss', function(x) return x > arena.x + 900 and 1000 or 0 end)
    WaitFor('the death of the creep', 10, function() return IsDead(creeps[1]) end)
    coroutine.yield()
    Expect('how many creeps the hero has taken', hero:GetCreepKills() - kills, 1)
end

-- Without A Look At The Dangers, No Place Would Seem To Cost Anything, Not Even One Under A Tower
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.No_Creep_Is_Taken_While_Nobody_Knows_The_Dangers()
    local hero = SendToArena(object)
    local kills, failCount = hero:GetCreepKills(), 0

    CatchErrors()
    Replace(object.danger, 'Update', function()
        failCount = failCount + 1
        error('a mistake in the look at the dangers made for this check')
    end)

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * 350 }
    }

    LowerHealth(creeps[1], entityIDs[1], object.attack.GetDamage(hero, creeps[1]) * 0.8)

    -- The Mistake Lasts Longer Than A Module Rests
    local endTime = HoN.GetGameTime() + 2 * object.brain.restingTime

    WaitFor('the bot to have rested twice', 5, function()
        Expect('how many swings are planned at the creep', #object.farming.GetSwings(), 0)

        return HoN.GetGameTime() >= endTime
    end)

    Expect('whether the look at the dangers has failed more than once', failCount > 1, true)
    Expect('how many creeps the hero has taken', hero:GetCreepKills() - kills, 0)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Only_An_Attack_On_A_Creep_Is_Broken_Off()
    local hero = SendToArena(object)
    local enemy = BringEnemy(arena + east * 400)

    local creeps = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + north * 350 }
    }

    Replace(object.brain, 'Act', function() end)

    -- Returns What The Hero Does After It Has Been Told To Take No Creep, And Whether That Has Kept It Busy
    local function ActWithoutPlan()
        local isBusy = object.farming.Act({})

        coroutine.yield()
        coroutine.yield()

        return hero:GetBehavior():GetType(), isBusy
    end

    object:OrderEntity(hero, 'Attack', enemy:GetHeroUnit())
    WaitFor('the swing at the enemy hero', 5, function() return hero:GetAttackTiming().impactTime ~= nil end)

    local behaviour, isBusy = ActWithoutPlan()

    Expect('what the hero does that attacks a hero', behaviour, 'Attack')
    Expect('whether the creeps have kept it busy', isBusy, false)

    object:OrderEntity(hero, 'Attack', creeps[1])
    WaitFor('the swing at the creep', 5, function() return hero:GetAttackTiming().impactTime ~= nil and hero:GetAttackTarget() == creeps[1] end)
    Expect('what the hero does that attacks a creep', ActWithoutPlan(), 'Hold')

    object:Order(hero, 'Stop')
    WaitFor('the hero to do something by itself', 5, function()
        local behaviour = hero:GetBehavior()

        return behaviour ~= nil and behaviour:GetType() ~= 'Hold' and behaviour:GetType() ~= 'Stop'
    end)
    Expect('what the hero does that has no order', ActWithoutPlan(), 'Hold')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Delay_Goes_On_While_The_Plan_Wavers()
    local hero = SendToArena(object)
    local delay = 400
    local Plan = object.farming.Plan
    local frameCount = 0

    Replace(object.levels, 'GetDelay', function() return delay end)

    -- The Plan Forgets The Creep In Every Fourth Frame
    Replace(object.farming, 'Plan', function()
        local plan = Plan()

        frameCount = frameCount + 1

        return frameCount % 4 == 0 and {} or plan
    end)

    local creeps, entityIDs = SpawnCreeps {
        { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 350 }
    }

    -- The Hero Has To Swing Twice
    LowerHealth(creeps[1], entityIDs[1], object.attack.GetDamage(hero, creeps[1]) * 1.8)

    local startTime = HoN.GetGameTime()

    WaitFor('the attack', 5, function() return hero:GetBehavior():GetType() == 'Attack' end)

    local lateness = HoN.GetGameTime() - startTime

    if lateness > delay + 200 then
        error('the hero attacks after ' .. lateness .. ' milliseconds')
    end

    -- Once The Plan Holds Still, Only The Delay Of The Second Swing Is Left
    Replace(object.farming, 'Plan', Plan)
    WaitFor('the first swing', 5, function() return hero:GetAttackTiming().readyTime ~= nil end)
    WaitFor('the hero to be ready again', 5, function() return hero:GetAttackTiming().readyTime == nil end)

    local readyTime = HoN.GetGameTime()

    WaitFor('the second swing', 5, function() return hero:GetAttackTiming().impactTime ~= nil end)

    lateness = HoN.GetGameTime() - readyTime

    if lateness < delay or lateness > delay + 200 then
        error('the second swing begins after ' .. lateness .. ' milliseconds')
    end

    WaitFor('the death of the creep', 5, function() return IsDead(creeps[1]) end)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_Out_Of_Reach_Is_Walked_To_In_Time()
    local hero = SendToArena(object)
    local kills = hero:GetCreepKills()
    local creep, _, End = StartFight(arena + east * 1000, GetEnemyTeam(), 'Melee', 250, { 'Melee', 'Melee' }, false)
    local swing

    WaitFor('the hero to swing at the creep', 30, function()
        if hero:GetAttackTiming().impactTime == nil or hero:GetAttackTarget() ~= creep then
            swing = object.farming.GetSwings()[1]

            return false
        end

        return true
    end)

    -- The Plan Of The Frame Before Tells When The Swing Begins, When It Strikes, And From How Far Away
    Expect('whom the plan names', swing.target, creep)
    Expect('whether the hit takes the creep', swing.takes, true)
    Expect('when the swing began', swing.time, HoN.GetGameTime() - object.attack.stepLength)

    local distance = Vector3.Distance2D(hero:GetPosition(), creep:GetPosition())

    if distance > swing.reach then
        error('the hero swings from ' .. distance .. ' away, where the plan says ' .. swing.reach)
    end

    WaitFor('the death of the creep', 5, function() return IsDead(creep) end)
    Expect('how long after the planned time the creep died', HoN.GetGameTime() - swing.landingTime, object.attack.stepLength)
    coroutine.yield()
    Expect('how many creeps the hero has taken', hero:GetCreepKills() - kills, 1)
    End()
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Order_Is_Given_Only_When_It_Changes_Something()
    local hero = SendToArena(object)
    local orders = {}

    for _, name in ipairs { 'Order', 'OrderPosition', 'OrderEntity' } do
        local Give = object[name]

        Replace(object, name, function(bot, unit, order, ...)
            table.insert(orders, order)

            return Give(bot, unit, order, ...)
        end)
    end

    local kills = hero:GetCreepKills()
    local creep, _, End = StartFight(arena + east * 350, GetEnemyTeam(), 'Melee', 330, { 'Melee', 'Melee' }, false)

    -- The Hero Stands Within Reach, And One Hit At The Right Time Is Enough
    orders = {}
    WaitFor('the death of the creep', 30, function() return IsDead(creep) end)
    coroutine.yield()

    Expect('how many creeps the hero has taken', hero:GetCreepKills() - kills, 1)
    Expect('the orders for one creep', table.concat(orders, ' '), 'Attack Hold')
    End()
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Easy_Takes_Fewer_Than_Master_And_Not_None()
    local bots = GetBots(object:GetTeam())
    local count = 24
    local taken = {}

    for index, bot in ipairs(bots) do
        taken[index] = count - #MissCreeps(SendToArena(bot), count)
    end

    if taken[2] == 0 or taken[2] >= taken[1] then
        error('of ' .. count .. ' creeps, Master took ' .. taken[1] .. ', and Easy ' .. taken[2])
    end
end

-- A Bot Can Take The Place Of A Player In The Middle Of A Match, And Reading The Scripts Again Leaves It With As Little To Go By
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Bot_That_Takes_Over_In_A_Fight_Plans_At_Once_And_Takes_The_Creep()
    local hero = SendToArena(object)
    local kills = hero:GetCreepKills()

    -- The Creep Is For The Bot That Takes Over
    Replace(object.brain, 'Act', function() end)

    local creep, _, End = StartFight(arena + east * 350, GetEnemyTeam(), 'Melee', 200, { 'Melee', 'Melee' }, false)

    ReloadScripts()

    local farming = GetBots(object:GetTeam())[1].farming

    WaitFor('a plan for the creep', 1, function()
        local swing = farming.GetSwings()[1]

        return swing ~= nil and swing.takes and swing.target == creep
    end)

    WaitFor('the death of the creep', 30, function() return IsDead(creep) end)
    coroutine.yield()
    Expect('how many creeps the hero has taken', hero:GetCreepKills() - kills, 1)
    End()
end

-- Everywhere Else, A Hero Meets Creeps That The Check Has Put There, But This Is A Lane As It Is
-- Match From Its Beginning: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainMagmusBot@5
function checks.Two_Masters_Take_Creeps_On_A_Real_Lane()
    -- The Gold Standard Asks For Far More, But Chance Decides A Lot In So Short A Time, And This Shows Only Whether The Bots Play At All As They Should
    local lowestCount = 7
    local bots = { object, GetBots(GetEnemyTeam())[1] }

    WaitFor('the first minutes of the match', 300, function()
        for _, bot in ipairs(bots) do
            local hero = bot:GetHeroUnit()

            if hero ~= nil and hero:IsAlive() == false then
                error('the hero of ' .. bot:GetName() .. ' has died after ' .. HoN.GetMatchTime() / 1000 .. ' seconds')
            end
        end

        return HoN.GetMatchTime() >= 180000
    end)

    for _, bot in ipairs(bots) do
        -- Only Its Own Team Is Told How Many Creeps A Hero Has Taken
        checking.ThinkAs(bot)

        local hero = bot:GetHeroUnit()
        local count = hero:GetCreepKills() + hero:GetCreepDenies()

        if count < lowestCount then
            error('the hero of ' .. bot:GetName() .. ' has taken only ' .. count .. ' creeps')
        end
    end
end
