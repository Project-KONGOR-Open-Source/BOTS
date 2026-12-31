-- Checks Of What A Hero Does For Its Health

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, ClearMap, ResetHeroes = checking.Expect, checking.WaitFor, checking.Replace, checking.ClearMap, checking.ResetHeroes
local WaitForLook, LowerHealth, GetBots, GetEnemyTeam, GetHeroID, arena = checking.WaitForLook, checking.LowerHealth, checking.GetBots, checking.GetEnemyTeam, checking.GetHeroID, checking.arena
local ReloadScripts = checking.ReloadScripts

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, buildings, alive = 0x01, 0x02, 0x20

-- Open Ground With Room On Both Sides Of The Way Home
local clearing = Vector3.Create(7600, 4500)

-- Clears The Map For This Bot, Whose Hero Begins Somewhere With These Items And No Others, And Has All Other Heroes Stay In Their Bases; Returns The Hero And The Number By Which "Testing" Knows It
local function PutHero(position, itemNames)
    ClearMap()
    Replace(object.map, 'GetCreepMeeting', function() return Vector3.Create(position.x, position.y) end)

    return ResetHeroes { player = object, position = position, items = itemNames }
end

local function GetWell()
    for _, building in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, buildings + alive)) do
        if building:GetTeam() == object:GetTeam() and building:IsUnitType('Well') then
            return building
        end
    end
end

-- Has The Hero Go Home With Little Health, And Fails If Anybody Hits It On Its Way
local function WalkHome(hero, heroID)
    local well = GetWell():GetPosition()

    LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.15)

    local health = hero:GetHealth()

    WaitFor('the hero to come home', 60, function()
        if hero:GetHealth() < health - 1 then
            error('the hero is hit on its way home')
        end

        health = hero:GetHealth()

        return Vector3.Distance2D(hero:GetPosition(), well) < 600
    end)
end

-- Puts Creeps Of The Enemy Across The Way From The Clearing To The Own Home, Which Go For Whoever Comes Near Enough, Since Every Walk Leads Around Those That Only Stand There Anyway; Returns The Numbers By Which "Testing" Knows Them
local function BarTheWay()
    local barrier = Vector3.Create(6750, 4300)
    local enemy = GetBots(GetEnemyTeam())[1]
    local typeName = GetEnemyTeam() == HoN.GetLegionTeam() and 'Creep_LegionMelee' or 'Creep_HellbourneMelee'
    local creeps, creepIDs = {}, {}

    -- A Hero With Little Health Gets Around No Wider Row Unhurt
    for index = 1, 3 do
        creepIDs[index] = Testing.SpawnUnit(typeName, -1, GetEnemyTeam(), barrier.x, barrier.y + index * 130 - 260)
        Testing.SetEntityOwner(creepIDs[index], enemy:GetPlayerID())
    end

    -- Trees Can Hide Some Of Them
    WaitFor('the creeps to come into sight', 5, function()
        creeps = HoN.GetUnitsInRadius(barrier, 500, units + alive)

        local count = 0

        for _ in pairs(creeps) do
            count = count + 1
        end

        return count > #creepIDs / 2
    end)

    -- Creeps Attack Whoever Comes Near By Themselves Only When They Attack Their Way To A Place, As Those Of A Lane Do
    for _, creep in pairs(creeps) do
        enemy:OrderPosition(creep, 'Attack', creep:GetPosition())
    end

    coroutine.yield()

    for _, creepID in ipairs(creepIDs) do
        Testing.SetEntityOwner(creepID, -1)
    end

    return creepIDs
end

-- Has The Team See A Unit At A Place For Hardly Longer Than One Look, Or Than Until It Aims At A Victim If It Has One, Which Ends Before Any Bot Weighs Its Dangers, And Returns What The Bot Remembers Of It
local function ShowForAMoment(unitID, place, victimID)
    local bots, updates = GetBots(object:GetTeam()), {}
    local hidden = arena + Vector3.Create(0, 300)

    local function FindActor()
        for _, actor in ipairs(object.forecast.GetScene()[victimID == nil and 'bystanders' or 'actors']) do
            if not actor.isPlayers and (victimID == nil or actor.targetUnit ~= nil) and Vector3.Distance2D(Vector3.Create(actor.startX, actor.startY), place) < 50 then
                return actor
            end
        end
    end

    for _, bot in ipairs(bots) do
        updates[bot] = bot.danger.Update
        Replace(bot.danger, 'Update', function() end)
    end

    coroutine.yield()
    Testing.SetPosition(unitID, place.x, place.y)

    local actor = WaitFor('the team to see the unit', 2, function()
        -- A Unit Forgets An Order To Attack Somebody Whom It Does Not See Yet
        if victimID ~= nil then
            Testing.OrderAttack(unitID, victimID)
        end

        return FindActor()
    end)

    Testing.SetPosition(unitID, hidden.x, hidden.y)
    WaitFor('the unit to go out of sight', 1, function() return actor.unit:GetHealth() == nil end)
    coroutine.yield()

    for _, bot in ipairs(bots) do
        bot.danger.Update = updates[bot]
    end

    WaitForLook(object)
    Expect('whether the team still knows of the unit', FindActor(), actor)

    return actor
end

-- Has The Hero Never Go Home, As On A Map Where Nothing Heals It
local function KeepOnLane()
    Replace(object.health, 'GetWell', function() return false end)
end

-- Returns Where The Tower Of The Enemy On The Middle Lane Stands That Is The Nearest To A Place
local function FindTower(place)
    local nearest

    for _, building in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, buildings + alive)) do
        local position = building:GetPosition()

        if building:IsTower() and building:GetTeam() == GetEnemyTeam() and Vector3.Distance2D(object.map.GetLanePosition('middle', object.map.GetLaneDistance('middle', position)), position) < 700 and (nearest == nil or Vector3.Distance2D(position, place) < Vector3.Distance2D(nearest, place)) then
            nearest = position
        end
    end

    return nearest
end

local function GrowTreesAndFindNearest(position, exceptedTree)
    local nearest, nearestDistance = nil, math.huge

    -- An Earlier Check Can Have Used Up The Trees Nearby
    Testing.SpawnTrees()

    for _, tree in pairs(HoN.GetTreesInRadius(position, 3000)) do
        local distance = Vector3.Distance2D(tree:GetPosition(), position)

        if distance < nearestDistance and tree ~= exceptedTree then
            nearest, nearestDistance = tree, distance
        end
    end

    return nearest
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Drinks_A_Potion_When_It_Is_Worth_It()
    local hero, heroID = PutHero(arena, { 'Item_HealthPotion' })
    local quietTime = 0

    Replace(object.danger, 'GetQuietTime', function(duration) return math.min(duration, quietTime) end)
    KeepOnLane()

    -- The Damage In This Check Comes From Nobody, Which The Bot Remembers For A While As A Hit That Can Come Again, So Everything Here Takes Longer Than That
    local function ExpectNoPotion(reason)
        for _ = 1, 140 do
            coroutine.yield()
            Expect('whether the hero drinks although ' .. reason, hero:HasState('State_HealthPotion'), false)
        end
    end

    LowerHealth(hero, heroID, hero:GetMaxHealth() / 2)
    ExpectNoPotion('a hit would end it at once')

    quietTime = math.huge
    Testing.Refresh(heroID)
    coroutine.yield()
    LowerHealth(hero, heroID, hero:GetMaxHealth() - 50)
    ExpectNoPotion('most of it would be wasted')

    -- Some Of It Is Wasted, But The Hero Needs The Rest
    LowerHealth(hero, heroID, hero:GetMaxHealth() - 250)
    WaitFor('the potion', 7, function() return hero:HasState('State_HealthPotion') end)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Weak_Hero_Drinks_Or_Goes_Home()
    local well = GetWell():GetPosition()
    local place = object.map.GetLanePosition('middle', object.map.GetLaneDistance('middle', well) + 7000)

    -- Nobody Hits The Hero In The First Case, And Somebody Does So Every Few Seconds In The Second One, Which Would End The Potion Every Time
    for _, case in ipairs { { share = 0.27 }, { share = 0.08, hitInterval = 80 } } do
        local hero, heroID = PutHero(place, { 'Item_HealthPotion' })
        local frames = 0

        LowerHealth(hero, heroID, hero:GetMaxHealth() * case.share)

        WaitFor('the hero to drink or to go home with a share of its health of ' .. case.share, 10, function()
            frames = frames + 1

            if case.hitInterval ~= nil and frames % case.hitInterval == 0 then
                Testing.DamageEntity(heroID, 2)
            end

            return hero:HasState('State_HealthPotion') or object.health.IsGoingHome()
        end)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Item_That_The_Hero_Cannot_Use_Now_Does_Not_Keep_It_On_The_Lane()
    local well = GetWell():GetPosition()
    local place = object.map.GetLanePosition('middle', object.map.GetLaneDistance('middle', well) + 5000)
    local hero, heroID = PutHero(place, { 'Item_RunesOfTheBlight' })

    -- There Is Never Time To Walk To A Tree
    Replace(object.farming, 'Plan', function()
        local time = HoN.GetGameTime() + 100

        return { { target = hero, time = time, landingTime = time, takes = true, reach = 500, worth = 100 } }
    end)

    Replace(object.farming, 'Act', function() return false end)
    LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.1)
    WaitFor('the hero to go home', 10, function() return object.health.IsGoingHome() end)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Uses_An_Item_At_A_Tree_In_Time()
    local hero, heroID
    local tree = GrowTreesAndFindNearest(arena)
    local place = tree:GetPosition() + Vector3.Normalize(arena - tree:GetPosition()) * 400

    hero, heroID = PutHero(place, { 'Item_RunesOfTheBlight' })

    local swingDelay = 2000

    -- The Hero Always Has A Swing To Make Before It Could Be Back
    Replace(object.farming, 'Plan', function()
        local time = HoN.GetGameTime() + swingDelay

        return { { target = hero, time = time, landingTime = time, takes = true, reach = 500, worth = 100 } }
    end)

    Replace(object.farming, 'Act', function() return false end)
    KeepOnLane()

    LowerHealth(hero, heroID, hero:GetMaxHealth() / 2)

    for _ = 1, 100 do
        coroutine.yield()
        Expect('whether the hero uses the item although it has to swing soon', hero:HasState('State_RunesOfTheBlight'), false)
    end

    swingDelay = 20000
    WaitFor('the item', 5, function() return hero:HasState('State_RunesOfTheBlight') end)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Hits_That_Land_Together_Count_As_One()
    local hero, heroID = PutHero(arena, { 'Item_HealthPotion' })
    local quietTime = 0

    Replace(object.brain, 'Act', object.health.UseItem)
    Replace(object.danger, 'GetQuietTime', function(duration) return math.min(duration, quietTime) end)
    KeepOnLane()
    object:Order(hero, 'Hold')
    LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.3)

    -- Nobody Knows Of The Hits Before Any More
    for _ = 1, 120 do
        coroutine.yield()
    end

    for _ = 1, 2 do
        Testing.DamageEntity(heroID, 10)
        coroutine.yield()
    end

    quietTime = math.huge
    WaitFor('the hero to drink', 0.6, function() return hero:HasState('State_HealthPotion') end)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Does_Not_Use_An_Item_Again_While_It_Works()
    local UseItem = object.health.UseItem
    local tree = GrowTreesAndFindNearest(arena)
    local place = tree:GetPosition() + Vector3.Normalize(arena - tree:GetPosition()) * 300

    for _, case in ipairs { { itemName = 'Item_RunesOfTheBlight', stateName = 'State_RunesOfTheBlight' }, { itemName = 'Item_HealthPotion', stateName = 'State_HealthPotion' } } do
        local hero, heroID = PutHero(place, { case.itemName })
        local charges, isWorking = 0, false

        -- The Hero Stays Beside The Tree
        Replace(object.positioning, 'GetPlace', function() return place end)
        Replace(object.farming, 'Plan', function() return {} end)
        Replace(object.farming, 'Act', function() return false end)
        KeepOnLane()
        Replace(object.danger, 'GetQuietTime', function(duration) return duration end)
        Replace(object.health, 'UseItem', function() return false end)
        LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.3)

        -- Most Of The Health Is Still Missing Once This Has Worked
        Testing.ApplyState(heroID, case.stateName, 4000)
        Testing.SetToolCharges(heroID, 2)
        coroutine.yield()
        object.health.UseItem = UseItem

        WaitFor('the hero to use ' .. case.itemName, 30, function()
            local item = hero:FindItemInInventory(case.itemName)[1]
            local left = item ~= nil and item:GetCharges() or 0
            local isUsed = left < charges

            if isUsed and isWorking then
                error('the hero uses ' .. case.itemName .. ' while an earlier one still works')
            end

            charges, isWorking = left, hero:HasState(case.stateName)

            return isUsed
        end)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Leaves_A_Tree_Alone_Where_It_Would_Die()
    local tree, place
    local usedTree, nearestDistance = GrowTreesAndFindNearest(arena), math.huge

    -- The Nearest Place From Where The Hero Finds One Tree And No Other, Which Is Not The Tree That Another Check Uses Up
    for _, eachTree in pairs(HoN.GetTreesInRadius(arena, 5000)) do
        for angle = 0, 315, 45 do
            local position = eachTree:GetPosition() + Vector3.Create(math.cos(math.rad(angle)), math.sin(math.rad(angle))) * 450
            local count = 0

            for _ in pairs(HoN.GetTreesInRadius(position, 650)) do
                count = count + 1
            end

            if eachTree ~= usedTree and HoN.IsWalkable(position) and count == 1 and Vector3.Distance2D(position, arena) < nearestDistance then
                tree, place, nearestDistance = eachTree:GetPosition(), position, Vector3.Distance2D(position, arena)
            end
        end
    end

    local typeName = GetEnemyTeam() == HoN.GetLegionTeam() and 'Creep_LegionMelee' or 'Creep_HellbourneMelee'

    -- The Creeps Of The Enemy Stand At The Tree From The Beginning, Or Come Only When The Hero Is On Its Way
    for _, case in ipairs { { name = 'walks to creeps' }, { name = 'walks on to creeps', isSurprise = true } } do
        local hero, heroID = PutHero(place, { 'Item_RunesOfTheBlight' })
        local creepIDs = {}

        local function SpawnCreeps()
            for index = 1, 5 do
                creepIDs[index] = Testing.SpawnUnit(typeName, -1, GetEnemyTeam(), tree.x + (place.x - tree.x) * 0.4, tree.y + (place.y - tree.y) * 0.4 + index * 60 - 180)
                Testing.OrderHold(creepIDs[index])
            end

            -- Trees Can Hide Some Of Them
            WaitFor('the creeps to come into sight', 2, function()
                local count = 0

                for _ in pairs(HoN.GetUnitsInRadius(tree, 500, units + alive)) do
                    count = count + 1
                end

                return count > #creepIDs / 2
            end)
        end

        -- The Hero Stays Weak, However Much It Heals
        local function KeepWeak()
            if hero:GetHealth() > 61 then
                Testing.DamageEntity(heroID, hero:GetHealth() - 60)
            end
        end

        Replace(object.farming, 'Plan', function() return {} end)
        Replace(object.farming, 'Act', function() return false end)
        KeepOnLane()

        -- Only The Item Moves The Hero
        Replace(object.positioning, 'GetPlace', function() return place end)
        Replace(object.positioning, 'IsDeadly', function() return false end)

        if not case.isSurprise then
            SpawnCreeps()
        end

        if case.isSurprise then
            WaitFor('the hero to walk to the tree', 5, function()
                KeepWeak()

                return Vector3.Distance2D(hero:GetPosition(), tree) < 420
            end)

            SpawnCreeps()
        end

        for _ = 1, 60 do
            KeepWeak()
            coroutine.yield()

            if Vector3.Distance2D(hero:GetPosition(), tree) < 300 then
                error('the hero ' .. case.name .. ' at the tree')
            end
        end

        for _, creepID in ipairs(creepIDs) do
            Testing.Delete(creepID)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Tree_Can_Disappear_On_The_Way()
    local OrderItemEntity = object.OrderItemEntity
    local tree = GrowTreesAndFindNearest(arena)
    local isGone = false

    -- A Tree That Somebody Fells Has No Position Any More
    local fellableTree = { GetPosition = function() return not isGone and tree:GetPosition() or nil end, IsValid = function() return true end }

    local hero, heroID = PutHero(tree:GetPosition() + Vector3.Normalize(arena - tree:GetPosition()) * 550, { 'Item_RunesOfTheBlight' })
    local mistakes = {}

    Replace(HoN, 'GetTreesInRadius', function() return isGone and {} or { fellableTree } end)
    Replace(object, 'OrderItemEntity', function(bot, item, target) return OrderItemEntity(bot, item, target == fellableTree and tree or target) end)
    Replace(object.farming, 'Plan', function() return {} end)
    Replace(object.farming, 'Act', function() return false end)
    KeepOnLane()
    Replace(_G, 'Echo', function(text) table.insert(mistakes, text) end)
    LowerHealth(hero, heroID, 60)
    WaitFor('the hero to walk to the tree', 5, function() return hero:GetBehavior() ~= nil and hero:GetBehavior():GetType() == 'Ability' end)
    isGone = true

    for _ = 1, 15 do
        coroutine.yield()
    end

    Expect('what was logged', table.concat(mistakes, ' '), '')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Choice_Of_An_Item_Can_Come_To_Nothing()
    local OrderItemEntity, Choose = object.OrderItemEntity, object.deciding.Choose
    local tree = GrowTreesAndFindNearest(arena)
    local isGone, isChosen, isBusy = false, false, true
    local fellableTree = { GetPosition = function() return not isGone and tree:GetPosition() or nil end, IsValid = function() return true end }
    local place = tree:GetPosition() + Vector3.Normalize(arena - tree:GetPosition()) * 450

    -- Whatever Happens Between The Choice And The Order, While The Hero Is Busy With A Swing
    for _, case in ipairs {
        { name = 'nothing happens', Happen = function() end, orderCount = 1 },
        { name = 'its tree is gone', Happen = function() isGone = true end },
        { name = 'it is used up', Happen = function(heroID) Testing.ClearToolCharges(heroID) end },
        { name = 'it works already', Happen = function(heroID) Testing.ApplyState(heroID, 'State_RunesOfTheBlight', 5000) end }
    } do
        local hero, heroID = PutHero(place, { 'Item_RunesOfTheBlight' })
        local orderCount, mistakes = 0, {}

        isGone, isBusy = false, true

        Replace(HoN, 'GetTreesInRadius', function()
            isChosen = true

            return isGone and {} or { fellableTree }
        end)

        Replace(object, 'OrderItemEntity', function(bot, item, target)
            orderCount = orderCount + 1

            return OrderItemEntity(bot, item, target == fellableTree and tree or target)
        end)

        Replace(object.farming, 'Plan', function() return {} end)
        Replace(object.farming, 'Act', function() return isBusy end)
        Replace(object.deciding, 'Choose', function(plans) return isBusy and plans[1] or Choose(plans) end)
        KeepOnLane()
        LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.3)
        isChosen = false
        WaitFor('the choice', 5, function() return isChosen end)
        Replace(_G, 'Echo', function(text) table.insert(mistakes, text) end)
        case.Happen(heroID)
        isBusy = false

        for _ = 1, 10 do
            coroutine.yield()
        end

        Expect('what was logged when ' .. case.name, table.concat(mistakes, ' '), '')
        Expect('how often the hero uses the item when ' .. case.name, orderCount, case.orderCount or 0)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Tree_Out_Of_Reach_Is_Given_Up()
    -- The Bot Never Tries This Tree Again, And Other Checks Need The Nearest One
    local tree = GrowTreesAndFindNearest(arena, GrowTreesAndFindNearest(arena))
    local hero, heroID = PutHero(tree:GetPosition() + Vector3.Normalize(arena - tree:GetPosition()) * 450, { 'Item_RunesOfTheBlight' })

    local function IsUsingItem()
        return hero:GetBehavior() ~= nil and hero:GetBehavior():GetType() == 'Ability'
    end

    -- The Hero Cannot Walk, As If Something Stood In Its Way To The Only Tree
    Replace(HoN, 'GetTreesInRadius', function() return { tree } end)
    Replace(object.farming, 'Plan', function() return {} end)
    Replace(object.farming, 'Act', function() return false end)
    KeepOnLane()
    Testing.ApplyState(heroID, 'State_SkeletonBoss_Ability1', 20000)
    LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.3)
    WaitFor('the hero to walk to the tree', 5, IsUsingItem)
    WaitFor('the hero to give up', 6, function() return not IsUsingItem() end)

    for _ = 1, 40 do
        coroutine.yield()
        Expect('whether the hero tries it again', IsUsingItem(), false)
    end

    -- As If All Trees Had Grown Again Meanwhile
    Replace(object.health, 'growingTime', 1000)
    WaitFor('the hero to try it again once the trees have grown again', 5, IsUsingItem)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Hero_Walks_On_When_The_Use_Of_An_Item_Fails()
    local hero, heroID = PutHero(arena, { 'Item_HealthPotion' })
    local goal = arena + Vector3.Create(600, 0)
    local failCount = 0

    checking.CatchErrors()
    KeepOnLane()
    Replace(object.positioning, 'GetPlace', function() return goal end)
    Replace(object.danger, 'GetQuietTime', function(duration) return duration end)

    Replace(object.health, 'UseItem', function()
        failCount = failCount + 1
        error('a mistake in the use of an item made for this check')
    end)

    LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.4)
    WaitFor('the hero to come to its place', 10, function() return failCount > 0 and Vector3.Distance2D(hero:GetPosition(), goal) < 100 end)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Hit_Can_Come_From_Somebody_Who_Is_Gone()
    local hero = PutHero(arena, {})
    local creeps, creepIDs = checking.SpawnCreeps { { team = GetEnemyTeam(), kind = 'Melee', position = Vector3.Create(arena.x + 300, arena.y) } }
    local asked = checking.CatchLostQuestions(hero)

    Testing.Delete(creepIDs[1])
    coroutine.yield()
    Expect('whether whoever has hit the hero is gone', creeps[1]:IsValid(), false)

    -- As If Its Shot Had Landed Only Now
    Replace(object.brain, 'events', { { Type = 'Damage', SourceUnit = creeps[1] } })
    object.health.Update()
    Expect('what is asked of it', table.concat(asked, ' '), '')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Goes_On_Once_Its_Place_Is_Not_Deadly_Any_More()
    -- Only The Second Hero Has So Little Health That It Goes Home In Any Case, And Only The Third One Is So Near To Its Home That It Goes On With Half Of Its Health
    for _, case in ipairs { { share = 0.8, isGoingHome = false, isGoingOn = false }, { share = 0.1, isGoingHome = true, isGoingOn = false }, { share = 0.1, isGoingHome = true, isGoingOn = true, isNear = true } } do
        local hero, heroID = PutHero(arena, {})
        local isDeadly = false

        Replace(object.brain, 'Act', function() end)
        Replace(object.positioning, 'IsDeadly', function() return isDeadly end)
        object:Order(hero, 'Hold')
        LowerHealth(hero, heroID, hero:GetMaxHealth() * case.share)
        isDeadly = true
        WaitFor('the hero to go home', 2, function() return object.health.IsGoingHome() end)
        isDeadly = false

        for _ = 1, 10 do
            coroutine.yield()
        end

        Expect('whether a hero with a share of its health of ' .. case.share .. ' still goes home', object.health.IsGoingHome(), case.isGoingHome)

        if case.isNear then
            local place = GetWell():GetPosition() + Vector3.Normalize(arena - GetWell():GetPosition()) * 1500

            Testing.SetPosition(heroID, place.x, place.y)
        end

        Testing.Refresh(heroID)
        Testing.DamageEntity(heroID, hero:GetMaxHealth() * 0.5)

        for _ = 1, 10 do
            coroutine.yield()
        end

        Expect('whether it does so with ' .. hero:GetHealth() .. ' health' .. (case.isNear and ' near its home' or ''), object.health.IsGoingHome(), case.isGoingOn)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Goes_Home_And_Comes_Back()
    local well = GetWell():GetPosition()
    local place = object.map.GetLanePosition('middle', object.map.GetLaneDistance('middle', well) + 5000)
    local hero, heroID = PutHero(place, {})

    -- Half Of The Health Is Enough To Go On
    LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.6)

    for _ = 1, 60 do
        coroutine.yield()
    end

    if Vector3.Distance2D(hero:GetPosition(), place) > 1500 then
        error('the hero has left the lane with ' .. hero:GetHealth() .. ' health')
    end

    LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.15)
    WaitFor('the hero to come home', 60, function() return Vector3.Distance2D(hero:GetPosition(), well) < 600 end)

    WaitFor('the hero to leave again', 60, function() return Vector3.Distance2D(hero:GetPosition(), well) > 700 end)

    if hero:GetHealth() < hero:GetMaxHealth() * 0.9 then
        error('the hero leaves with ' .. hero:GetHealth() .. ' health')
    end

    WaitFor('the hero to come back to the lane', 60, function() return Vector3.Distance2D(hero:GetPosition(), place) < 1500 end)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Way_Home_Counts_As_Long_As_The_Hero_Really_Walks()
    local well = GetWell():GetPosition()

    -- By A Straight Line, The Hero Would Go Home From Both Places
    for _, case in ipairs { { distance = 5000, isBending = true }, { distance = 6500, isBending = false } } do
        local place = object.map.GetLanePosition('middle', object.map.GetLaneDistance('middle', well) + case.distance)
        local hero, heroID = PutHero(place, {})

        Replace(object.brain, 'Act', function() end)
        Replace(HoN, 'GetPath', function(from, to) return case.isBending and { from, from + Vector3.Create(0, 12000), to } or { from, to } end)
        object:Order(hero, 'Hold')
        LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.15)

        for _ = 1, 20 do
            coroutine.yield()
        end

        Expect('whether the hero goes home by a way that ' .. (case.isBending and 'leads around much' or 'is straight'), object.health.IsGoingHome(), not case.isBending)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Slowed_Hero_Goes_On_Home()
    local well = GetWell():GetPosition()
    local place = object.map.GetLanePosition('middle', object.map.GetLaneDistance('middle', well) + 6000)
    local hero, heroID = PutHero(place, {})
    local speed = hero:GetMoveSpeed()

    LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.2)
    WaitFor('the hero to go home', 5, function() return object.health.IsGoingHome() end)

    -- The Hero Has To Be On Its Way For A While, As One That Is Chased Is
    for _ = 1, 20 do
        coroutine.yield()
    end

    Testing.ApplyState(heroID, 'State_Riptide_Ability1_Slow', 2000)
    WaitFor('the hero to be slowed', 1, function() return hero:GetMoveSpeed() < speed * 0.6 end)

    if Vector3.Distance2D(hero:GetPosition(), well) < 5000 then
        error('the hero is nearly at home already')
    end

    for frame = 1, 60 do
        Expect('whether the hero still goes home ' .. frame .. ' frames after it was slowed', object.health.IsGoingHome(), true)
        coroutine.yield()
    end

    Expect('whether the slow is over', hero:GetMoveSpeed() > speed * 0.9, true)
end

-- A Hero That Knows The Real Way Has A Good Reason To Stay, However Much Its Level Errs
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Easy_Knows_The_Real_Way_Home_Before_It_Goes()
    local well = GetWell():GetPosition()
    local place = object.map.GetLanePosition('middle', object.map.GetLaneDistance('middle', well) + 5000)
    local hero, heroID = PutHero(place, {})

    Replace(object.brain, 'Act', function() end)
    Replace(object.brain, 'TakeLevel', function() object.levels.Set(1) end)
    Replace(object.health.shared, 'GetWalkingDistance', function() return object.health.shared.GetStraightDistance() + 20000 end)
    object:Order(hero, 'Hold')

    -- With This Share Of Its Health, A Straight Way Would Bring Nearly As Much As The Hero Gets On Its Lane Meanwhile
    local share = 1

    repeat
        share = share - 0.01

        local seconds = 2 * object.health.shared.GetStraightDistance() / hero:GetMoveSpeed() + (1 - share) / object.health.GetWell().rate
    until object.worth.GetHealthWorth(1, share) > 0.9 * object.worth.GetSecondWorth() * seconds

    for _ = 1, 40 do
        Testing.Refresh(heroID)

        -- The Bot Has To See That The Hero Is Healthy, Or It Goes By What It Has Weighed Before
        for _ = 1, 2 do
            coroutine.yield()
        end

        object.levels.Forget('plan', 'farming')
        LowerHealth(hero, heroID, hero:GetMaxHealth() * share)

        for _ = 1, 8 do
            coroutine.yield()
            Expect('whether the hero goes home by a way that leads around much', object.health.IsGoingHome(), false)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Walk_To_A_Tree_Costs_Only_Time()
    local tree = GrowTreesAndFindNearest(arena)
    local plans = {}

    for index, distance in ipairs { 200, 500 } do
        local hero, heroID = PutHero(tree:GetPosition() + Vector3.Normalize(arena - tree:GetPosition()) * distance, { 'Item_RunesOfTheBlight' })

        Replace(HoN, 'GetTreesInRadius', function() return { tree } end)
        Replace(object.farming, 'Plan', function() return {} end)
        Replace(object.brain, 'Act', function() end)
        KeepOnLane()
        object:Order(hero, 'Hold')
        LowerHealth(hero, heroID, 100)

        plans[index] = WaitFor('the plan to use the item', 5, function()
            local plan = object.brain.plan

            return plan ~= nil and plan.name == 'item' and plan
        end)
    end

    if plans[2].duration < plans[1].duration + 1000 then
        error('the walk to the tree takes ' .. plans[2].duration .. ' milliseconds instead of ' .. plans[1].duration)
    end

    -- The Hero Heals A Little On Its Own Meanwhile
    if math.abs(plans[2].worth - plans[1].worth) > plans[1].worth * 0.02 then
        error('the item is worth ' .. plans[2].worth .. ' at the farther tree, and ' .. plans[1].worth .. ' at the nearer one')
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Way_Home_Is_Beaten_Only_As_Long_As_The_Item_Is_There()
    local hero, heroID = PutHero(arena, { 'Item_HealthPotion' })
    local Choose = object.deciding.Choose
    local beatenCount, aloneCount = 0, 0

    Replace(object.deciding, 'Choose', function(plans)
        local isBeaten, isBetterThere = false, false

        for _, plan in ipairs(plans) do
            isBeaten = isBeaten or plan.isBeaten == true
            isBetterThere = isBetterThere or plan.module == 'health' and not plan.isBeaten
        end

        beatenCount, aloneCount = beatenCount + (isBeaten and 1 or 0), aloneCount + (isBeaten and not isBetterThere and 1 or 0)

        return Choose(plans)
    end)

    LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.1)
    WaitFor('the hero to drink', 5, function() return hero:HasState('State_HealthPotion') end)

    for _ = 1, 10 do
        coroutine.yield()
    end

    Expect('whether the way home was beaten at all', beatenCount > 0, true)
    Expect('in how many frames it was beaten by nothing', aloneCount, 0)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Way_Home_Ends_With_The_Trip()
    local well = GetWell():GetPosition()

    for _, case in ipairs { { name = 'the hero is healthy again', isDying = false }, { name = 'the hero has died', isDying = true } } do
        local hero, heroID = PutHero(arena, {})
        local homeward = Vector3.Normalize(well - arena)
        local isDeadly, isBlocked = true, true

        -- The Hero Has To Go Around Something On Its First Trip, And Not On Its Second One
        Replace(object.brain, 'Act', function() end)
        Replace(object.positioning, 'IsDeadly', function() return isDeadly end)
        Replace(HoN, 'GetPath', function(from, to) return { from, to } end)

        Replace(object.danger, 'GetDamageOnWay', function(way)
            local isDangerous = isBlocked and Vector3.Dot(Vector3.Normalize(way[2] - way[1]), homeward) > 0.9

            return isDangerous and math.huge or 0, isDangerous and 100 or 0
        end)

        local function GoHome()
            object:Order(hero, 'Hold')
            LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.3)
            WaitFor('the hero to go home', 5, function() return object.health.IsGoingHome() end)

            return Vector3.Distance2D(object.health.GetWayHome(), well)
        end

        Expect('whether the first way leads around something', GoHome() > 1, true)
        isDeadly, isBlocked = false, false

        if case.isDying then
            Testing.Kill(heroID)
            WaitFor('the hero to die', 2, function() return not hero:IsAlive() end)
            coroutine.yield()
            Testing.RespawnHero(heroID)
            Testing.SetPosition(heroID, arena.x, arena.y)
        else
            Testing.Refresh(heroID)
        end

        WaitFor('the end of the trip', 5, function() return hero:IsAlive() and not object.health.IsGoingHome() end)
        isDeadly = true
        Expect('how far from its home the next way leads once ' .. case.name, GoHome(), 0)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Does_Not_Run_Away_From_Its_Home()
    local well = GetWell():GetPosition()

    -- While Somebody Chases The Hero, It Would Die On Every Way
    for _, case in ipairs { { isChased = false, hitShare = 0.2 }, { isChased = true, hitShare = 0.5 } } do
        local hero, heroID = PutHero(arena, {})
        local health = hero:GetMaxHealth() * 0.3
        local homeward = Vector3.Normalize(well - arena)

        -- The Longer The Way, The More The Hero Is Hit, And Once More Unless It Goes Back
        Replace(object.brain, 'Act', function() end)
        Replace(object.positioning, 'IsDeadly', function() return true end)
        Replace(object.danger, 'IsChased', function() return case.isChased end)
        Replace(HoN, 'GetPath', function(from, to) return { from, to } end)

        Replace(object.danger, 'GetDamageOnWay', function(way)
            local damage = Vector3.Dot(Vector3.Normalize(way[2] - way[1]), homeward) > -0.1 and health * case.hitShare or 0

            for index = 2, #way do
                damage = damage + health * Vector3.Distance2D(way[index - 1], way[index]) / 3600
            end

            return case.isChased and math.huge or damage, damage
        end)

        object:Order(hero, 'Hold')
        LowerHealth(hero, heroID, health)
        WaitFor('the hero to go home', 5, function() return object.health.IsGoingHome() end)

        local added = Vector3.Distance2D(object.health.GetWayHome(), well) - Vector3.Distance2D(hero:GetPosition(), well)

        if added > 0 then
            error('the hero runs to a place that is ' .. added .. ' farther away from its home' .. (case.isChased and ' while somebody chases it' or ''))
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Chased_Hero_Does_Not_Turn_Back()
    local well = GetWell():GetPosition()

    -- Somebody Begins To Chase The Hero In The Middle Of A Detour, Or At The End Of One
    for _, share in ipairs { 0.5, 1 } do
        local hero, heroID = PutHero(arena, {})
        local isChased = false

        Replace(object.brain, 'Act', function() end)
        Replace(object.positioning, 'IsDeadly', function() return true end)
        Replace(object.danger, 'IsChased', function() return isChased end)
        Replace(HoN, 'GetPath', function(from, to) return { from, to } end)
        object:Order(hero, 'Hold')
        LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.3)

        local start = hero:GetPosition()
        local homeward = Vector3.Normalize(well - start)

        -- At First, The Hero Can Only Get Away If It Goes Back, And Then It Would Die On Every Way
        Replace(object.danger, 'GetDamageOnWay', function(way)
            local isBlocked = Vector3.Distance2D(way[1], start) < 1 and Vector3.Dot(Vector3.Normalize(way[2] - way[1]), homeward) > -0.5

            return (isChased or isBlocked) and math.huge or 0, (isChased or isBlocked) and 100 or 0
        end)

        WaitFor('the hero to go home', 5, function() return object.health.IsGoingHome() end)

        local detour = object.health.GetWayHome() - start

        Expect('whether the hero goes back at first', detour.x * homeward.x + detour.y * homeward.y < 0, true)
        Testing.SetPosition(heroID, start.x + detour.x * share, start.y + detour.y * share)
        isChased = true

        for _ = 1, 15 do
            coroutine.yield()
            object.health.GetWayHome()
        end

        local position = hero:GetPosition()
        local wayPoint = object.health.GetWayHome()
        local came, way = Vector3.Normalize(detour), Vector3.Normalize(wayPoint - position)

        if Vector3.Distance2D(wayPoint, well) > Vector3.Distance2D(position, well) then
            error('the hero goes on to a place that is farther away from its home after a share of its detour of ' .. share)
        elseif came.x * way.x + came.y * way.y < -0.5 then
            error('the hero turns back by ' .. math.deg(math.acos(came.x * way.x + came.y * way.y)) .. ' degrees after a share of its detour of ' .. share)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Chased_Hero_Can_Go_Aside()
    local well = GetWell():GetPosition()
    local away = Vector3.Normalize(arena - well)

    -- A Step To The Side Leads Farther Away From Its Home, The Nearer The Hero Is To That
    for _, distance in ipairs { Vector3.Distance2D(arena, well), 4000, 2000 } do
        local place = well + away * distance
        local hero, heroID = PutHero(place, {})

        Replace(object.brain, 'Act', function() end)
        Replace(object.positioning, 'IsDeadly', function() return true end)
        Replace(object.danger, 'IsChased', function() return true end)
        Replace(HoN, 'GetPath', function(from, to) return { from, to } end)

        -- The Hero Would Die On Every Way That Leads Nearer To Its Home
        Replace(object.danger, 'GetDamageOnWay', function(way)
            local isBlocked = Vector3.Dot(Vector3.Normalize(way[2] - way[1]), away) < -0.5

            return isBlocked and math.huge or 0, isBlocked and 100 or 0
        end)

        object:Order(hero, 'Hold')
        LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.3)
        WaitFor('the hero to go home', 5, function() return object.health.IsGoingHome() end)

        local start = hero:GetPosition()
        local wayPoint = object.health.GetWayHome()

        Expect('whether the hero goes aside instead of dying ' .. distance .. ' away from its home', Vector3.Dot(Vector3.Normalize(wayPoint - start), away) > -0.1, true)

        -- The Hero Still Does So On Its Way There
        Testing.SetPosition(heroID, start.x + (wayPoint.x - start.x) * 0.5, start.y + (wayPoint.y - start.y) * 0.5)

        for _ = 1, 15 do
            coroutine.yield()
            object.health.GetWayHome()
        end

        Expect('how far from the end of its detour the hero turns, ' .. distance .. ' away from its home', Vector3.Distance2D(object.health.GetWayHome(), wayPoint), 0)
    end
end

-- Has A Creep Chase A Hero That Goes Home With This Much Health From A Place Behind A Tower, And Fails If The Hero Dies Or Goes Under The Tower Meanwhile
local function ChaseHero(place, tower, health)
    local typeName = GetEnemyTeam() == HoN.GetLegionTeam() and 'Creep_LegionMelee' or 'Creep_HellbourneMelee'
    local away = Vector3.Normalize(tower - GetWell():GetPosition())
    local what = string.format('the hero with %d health that begins at %d, %d', health, place.x, place.y)
    local hero, heroID = PutHero(place, {})
    local Act = object.brain.Act

    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')

    local creepID = Testing.SpawnUnit(typeName, -1, GetEnemyTeam(), place.x + away.x * 150, place.y + away.y * 150)

    WaitFor('the creep to chase the hero', 8, function()
        Testing.OrderAttack(creepID, heroID)

        return object.danger.IsChased()
    end)

    LowerHealth(hero, heroID, health)
    object.brain.Act = Act
    WaitFor('the hero to go home', 2, function() return object.health.IsGoingHome() end)

    local wayPoint, frameCount = object.health.GetWayHome(), 0

    -- What The Hero Does Once Nobody Chases It Any More, Or After Its First Way, Is Not Judged Here
    WaitFor('the end of the chase or of the first way', 10, function()
        if frameCount % 10 == 0 then
            Testing.OrderAttack(creepID, heroID)
        end

        frameCount = frameCount + 1

        local distance = Vector3.Distance2D(hero:GetPosition(), tower)

        if not hero:IsAlive() then
            error(what .. ' has died ' .. distance .. ' away from the tower')
        elseif distance < 700 then
            error(what .. ' has gone under the tower')
        end

        return not object.danger.IsChased() or Vector3.Distance2D(hero:GetPosition(), wayPoint) < 100
    end)

    Testing.Delete(creepID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Chased_Hero_Walks_Around_A_Tower()
    local well = GetWell():GetPosition()
    local tower = FindTower(well)

    -- The Tower Stands Between The Hero And Its Home, And A Creep Attacks The Hero From Behind
    for _, health in ipairs { 120, 240 } do
        ChaseHero(tower + Vector3.Normalize(tower - well) * 900, tower, health)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Chased_Hero_Leaves_An_Unseen_Tower_Aside()
    local well = GetWell():GetPosition()
    local tower = FindTower(well)
    local away = Vector3.Normalize(tower - well)

    -- From These Places, Nobody Sees The Tower At First
    for _, start in ipairs { { behind = 900, beside = 75 }, { behind = 925, beside = 75 }, { behind = 950, beside = 0 } } do
        ChaseHero(tower + away * start.behind + Vector3.Create(-away.y, away.x) * start.beside, tower, 120)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Hero_Does_Not_Take_A_Way_That_Bends_Under_A_Tower()
    local well = GetWell():GetPosition()
    local tower = FindTower(well)

    -- From Here, The Straight Way Home Leads Past The Tower Out Of Its Reach, But The Walk Leads Under It
    local place = tower + Vector3.Create(866, -500)

    for _, health in ipairs { 180, 120 } do
        local hero, heroID = PutHero(place, {})
        local Act = object.brain.Act

        Replace(object.brain, 'Act', function() end)
        Replace(object.positioning, 'IsDeadly', function() return true end)
        object:Order(hero, 'Hold')
        LowerHealth(hero, heroID, health)
        object.brain.Act = Act

        WaitFor('the hero to come home', 90, function()
            local distance = Vector3.Distance2D(hero:GetPosition(), tower)

            if not hero:IsAlive() or distance < 700 then
                error('the hero with ' .. health .. ' health has died or gone under the tower, ' .. distance .. ' away from it')
            end

            return Vector3.Distance2D(hero:GetPosition(), well) < Vector3.Distance2D(tower, well) - 1000
        end)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Goes_Straight_Home_When_Every_Way_Is_As_Dangerous()
    local well = GetWell():GetPosition()

    -- From Here, The Walk Home Is Several Hundred Units Longer Than A Straight Line
    for _, place in ipairs { Vector3.Create(3581, 14032), Vector3.Create(14340, 5007) } do
        local hero = PutHero(place, {})

        Replace(object.brain, 'Act', function() end)
        object:Order(hero, 'Hold')
        Replace(object.positioning, 'IsDeadly', function() return true end)
        Replace(object.danger, 'GetDamageOnWay', function() return 1, 1 end)
        WaitFor('the hero to go home', 5, function() return object.health.IsGoingHome() end)
        Expect('how far from its home the way leads from ' .. place.x .. ', ' .. place.y, Vector3.Distance2D(object.health.GetWayHome(), well), 0)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Chased_Hero_Goes_Straight_Home_Where_The_Walk_Bends()
    local well = GetWell():GetPosition()
    local place = Vector3.Create(12000, 8000)
    local hero, heroID = PutHero(place, {})
    local chaserID = GetHeroID(GetBots(GetEnemyTeam())[1])
    local Act, frameCount = object.brain.Act, 0

    -- Puts The Enemy Hero Behind The Hero Again, So That It Keeps Up With It, While Neither Of Them Dies
    local function KeepUp()
        local position = hero:GetPosition()
        local behind = position + Vector3.Normalize(position - well) * 300

        Testing.Refresh(heroID)
        Testing.Refresh(chaserID)

        if HoN.IsWalkable(behind) then
            Testing.SetPosition(chaserID, behind.x, behind.y)
        end

        Testing.OrderAttack(chaserID, heroID)
    end

    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')
    KeepUp()
    WaitFor('the enemy hero to chase the hero', 8, function() return object.danger.IsChased() end)
    Replace(object.positioning, 'IsDeadly', function() return true end)
    object.brain.Act = Act
    WaitFor('the hero to go home', 2, function() return object.health.IsGoingHome() end)

    -- The Enemy Hero Goes Along On Every Way, And Nobody Else Is Near Any Of Them
    WaitFor('the hero to come nearer to its home', 30, function()
        local position = hero:GetPosition()

        frameCount = frameCount + 1
        Expect('how far from its home the way leads from ' .. position.x .. ', ' .. position.y, Vector3.Distance2D(object.health.GetWayHome(), well), 0)

        if frameCount % 20 == 0 then
            KeepUp()
        end

        return Vector3.Distance2D(position, well) < Vector3.Distance2D(place, well) - 2000
    end)

    Expect('whether the enemy hero still chases the hero', object.danger.IsChased(), true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Well_Is_Found_Even_After_A_Mistake()
    local GetDefinition, isFailing = HoN.GetDefinition, true

    -- A Healthy Hero Whose Bot Has Just Read Its Scripts Has Not Looked For Its Well Yet
    ResetHeroes()
    ReloadScripts()

    local health = GetBots(object:GetTeam())[1].health

    Replace(HoN, 'GetDefinition', function(...)
        if isFailing then
            error('a mistake while the bot looks for its well made for this check')
        end

        return GetDefinition(...)
    end)

    Expect('whether the bot finds its well while a mistake keeps it from that', (pcall(health.GetWell)), false)
    isFailing = false
    Expect('whether the bot finds its well after the mistake', health.GetWell() ~= false, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Looks_For_Its_Goal_Until_It_Finds_One()
    local GetPath, GetPathLength = HoN.GetPath, HoN.GetPathLength
    local hero, heroID = PutHero(arena, {})
    local isDeadly, goal, tried, count, repeated = false, nil, {}, 0, 0

    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')
    Replace(object.positioning, 'IsDeadly', function() return isDeadly end)

    Replace(HoN, 'GetPath', function(from, to)
        goal = to

        return GetPath(from, to)
    end)

    Replace(HoN, 'GetPathLength', function(from)
        local place = from.x .. ', ' .. from.y

        count, repeated = count + 1, repeated + (tried[place] and 1 or 0)
        tried[place] = true
    end)

    -- Begins A Trip Home From A Place
    local function GoHome(place)
        isDeadly = false
        Testing.Refresh(heroID)
        WaitFor('the end of the trip', 5, function() return not object.health.IsGoingHome() end)
        Testing.SetPosition(heroID, place.x, place.y)
        isDeadly = true
        coroutine.yield()
        WaitFor('the hero to go home', 5, function() return object.health.IsGoingHome() end)
        object.health.GetWayHome()
    end

    -- Earlier Checks Have Found The Goal Already
    object.health.GetWell().goal = nil

    GoHome(Vector3.Create(11394, 6043))
    Expect('whether the hero stands where it can walk', HoN.IsWalkable(hero:GetPosition()), false)
    Expect('how many places it tries from there', count, 0)

    local IsWalkable = HoN.IsWalkable

    Replace(HoN, 'IsWalkable', function() return true end)
    GoHome(arena)
    Expect('whether it tries places when it can walk', count > 1, true)
    Expect('how many of them it tries again', repeated, 0)

    -- Ways That Do Not Exist Are The Dearest To Look For
    count = 0
    GoHome(arena)
    Expect('how many places it tries on the next trip, soon after it has found none', count, 0)

    local nextTime = HoN.GetGameTime() + 15000

    WaitFor('the time after which it looks for one again', 20, function() return HoN.GetGameTime() >= nextTime end)

    HoN.IsWalkable, HoN.GetPathLength = IsWalkable, GetPathLength
    GoHome(arena)
    Expect('whether the hero can walk to its goal in the end', HoN.IsWalkable(goal) and GetPathLength(arena, goal) ~= nil, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Detour_Ends_Where_The_Hero_Can_Walk()
    local homeward = Vector3.Normalize(GetWell():GetPosition() - arena)
    local hero, heroID, isEnding, longSide

    -- Returns On Which Side Of The Way Home Something Is, As A Positive Or A Negative Number
    local function GetSide(from, to)
        local direction = Vector3.Normalize(to - from)

        return direction.x * homeward.y - direction.y * homeward.x
    end

    -- Returns Where The Hero Goes When The Straight Way Home Is Deadly, And One Side Is A Little Better Than The Other
    local function GoHome()
        hero, heroID = PutHero(arena, {})
        Replace(object.brain, 'Act', function() end)
        Replace(object.positioning, 'IsDeadly', function() return true end)

        Replace(object.danger, 'GetDamageOnWay', function(way)
            local isBlocked = Vector3.Dot(Vector3.Normalize(way[2] - way[1]), homeward) > 0.9
            local damage = GetSide(way[1], way[2]) > 0.1 and 0 or 1

            return isBlocked and math.huge or damage, isBlocked and 100 or damage
        end)

        Replace(HoN, 'IsWalkable', function(place) return not isEnding or Vector3.Distance2D(place, arena) < 500 end)

        Replace(HoN, 'GetPath', function(from, to)
            return longSide ~= nil and GetSide(from, to) * longSide > 0.1 and { from, from - homeward * 1500, to } or { from, to }
        end)

        object:Order(hero, 'Hold')
        LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.3)
        WaitFor('the hero to go home', 5, function() return object.health.IsGoingHome() end)

        return object.health.GetWayHome()
    end

    Expect('whether the hero goes to the better side', GetSide(arena, GoHome()) > 0.1, true)
    longSide = 1
    Expect('whether it goes to the other side when the walk to this one leads around much', GetSide(arena, GoHome()) < -0.1, true)
    isEnding, longSide = true, nil

    local distance = Vector3.Distance2D(GoHome(), hero:GetPosition())

    Expect('whether it goes ' .. distance .. ' aside where the ground ends 500 away', distance > 300 and distance < 600, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Asks_For_One_Walk_In_Each_Direction()
    local homeward = Vector3.Normalize(GetWell():GetPosition() - arena)
    local hero = PutHero(arena, {})
    local count = 0

    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')
    Replace(object.positioning, 'IsDeadly', function() return true end)
    Replace(HoN, 'IsWalkable', function() return true end)

    -- Every Way Aside Looks Better Than The Straight One, But No Walk Leads There
    Replace(object.danger, 'GetDamageOnWay', function(way)
        return Vector3.Dot(Vector3.Normalize(way[2] - way[1]), homeward) > 0.9 and math.huge or 0, 100
    end)

    Replace(HoN, 'GetPath', function(from, to)
        if Vector3.Distance2D(from, to) > 2000 then
            return { from, to }
        end

        count = count + 1
    end)

    WaitFor('the hero to go home', 5, function() return object.health.IsGoingHome() end)
    object.health.GetWayHome()
    Expect('how many walks aside are asked for in one look', count, 6)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Only_The_Next_Part_Of_The_Way_Home_Is_Judged()
    local well = GetWell():GetPosition()
    local hero = PutHero(arena, {})
    local GetDamageOnWay = object.danger.GetDamageOnWay
    local judged

    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')
    Replace(object.positioning, 'IsDeadly', function() return true end)

    Replace(object.danger, 'GetDamageOnWay', function(way, startTime)
        judged = way

        return GetDamageOnWay(way, startTime)
    end)

    WaitFor('the hero to go home', 5, function() return object.health.IsGoingHome() end)
    object.health.GetWayHome()

    -- What Stands Far Away Now Can Be Somewhere Else Once The Hero Gets There
    local nearer = Vector3.Distance2D(hero:GetPosition(), well) - Vector3.Distance2D(judged[#judged], well)

    Expect('whether the part of the way that is judged leads some way home, but not all the way, with ' .. nearer, nearer > 1000 and nearer < 3000, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.New_Detour_Is_Judged_By_Its_Own_Walk()
    local homeward = Vector3.Normalize(GetWell():GetPosition() - arena)
    local hero = PutHero(arena, {})
    local side, judged = 1, nil

    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')
    Replace(object.positioning, 'IsDeadly', function() return true end)
    Replace(HoN, 'IsWalkable', function() return true end)
    Replace(HoN, 'GetPath', function(from, to) return { from, to } end)

    -- The Hero Can Only Go To One Side
    Replace(object.danger, 'GetDamageOnWay', function(way)
        local direction = Vector3.Normalize(way[2] - way[1])
        local isBlocked = side * (direction.x * homeward.y - direction.y * homeward.x) < 0.9

        judged = way

        return isBlocked and math.huge or 0, isBlocked and 100 or 0
    end)

    WaitFor('the hero to go home', 5, function() return object.health.IsGoingHome() end)

    local first = object.health.GetWayHome()

    side = -1
    WaitFor('the hero to turn to the other side', 2, function() return Vector3.Distance2D(object.health.GetWayHome(), first) > 1 end)
    judged = nil

    local second = WaitFor('the next look', 2, function()
        local wayPoint = object.health.GetWayHome()

        return judged ~= nil and wayPoint
    end)

    Expect('how far from the new detour the way leads that is judged', Vector3.Distance2D(judged[2], second), 0)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Walk_Home_Is_Asked_For_Once()
    local hero, heroID = PutHero(arena, {})
    local GetPath, count = HoN.GetPath, 0

    Replace(object.positioning, 'IsDeadly', function() return true end)

    -- The Team Brain Looks For Ways As Well Now And Then, But Not From Where The Hero Is
    Replace(HoN, 'GetPath', function(from, to)
        local position = hero:GetPosition()

        count = count + (position ~= nil and Vector3.Distance2D(from, position) < 1 and 1 or 0)

        return GetPath(from, to)
    end)

    WaitFor('the hero to go home', 5, function() return Vector3.Distance2D(hero:GetPosition(), arena) > 1000 end)
    Expect('how many walks are asked for while the hero is on its way', count, 1)

    -- Something Can Take The Hero Off Its Way
    Testing.SetPosition(heroID, arena.x, arena.y + 1000)
    WaitFor('another walk to be asked for', 2, function() return count > 1 end)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Turns_At_Once_When_The_Way_Home_Changes()
    local hero = PutHero(arena, {})
    local goal = arena

    Replace(object.positioning, 'IsDeadly', function() return true end)
    Replace(object.health, 'GetWayHome', function() return goal end)

    -- The Way Can Change At Any Time After The Last Order
    for frameCount = 1, 12 do
        goal = arena + Vector3.Create(0, frameCount % 2 == 0 and 800 or -800)

        for _ = 1, 3 do
            coroutine.yield()
        end

        local behaviour = hero:GetBehavior()

        Expect('whether the hero goes to its new goal, ' .. frameCount .. ' frames after the last one', behaviour ~= nil and behaviour:GetType() == 'Move' and Vector3.Distance2D(behaviour:GetGoalPosition(), goal) < 100, true)

        for _ = 1, frameCount do
            coroutine.yield()
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Does_Not_Turn_Around_Between_Deadly_Ways()
    local hero, heroID = PutHero(arena, {})
    local best, share = Vector3.Create(1, 0), 0.9

    -- The Hero Would Die On Every Way, And A Little Later On The One That Leads In The Best Direction
    Replace(object.brain, 'Act', function() end)
    Replace(object.positioning, 'IsDeadly', function() return true end)
    Replace(HoN, 'GetPath', function(from, to) return { from, to } end)

    Replace(object.danger, 'GetDamageOnWay', function(way)
        return math.huge, Vector3.Dot(Vector3.Normalize(way[2] - way[1]), best) > 0.7 and 100 * share or 100
    end)

    object:Order(hero, 'Hold')
    LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.1)
    WaitFor('the hero to go home', 5, function() return object.health.IsGoingHome() end)

    local wayPoint = object.health.GetWayHome()
    local direction = Vector3.Normalize(wayPoint - hero:GetPosition())

    for _, case in ipairs { { share = 0.9, isTurning = false }, { share = 0.1, isTurning = true } } do
        best, share = Vector3.Create(-direction.y, direction.x), case.share

        for _ = 1, 25 do
            coroutine.yield()
            object.health.GetWayHome()
        end

        Expect('whether the hero turns around when it takes a share of ' .. case.share .. ' of the damage on another way', Vector3.Distance2D(object.health.GetWayHome(), wayPoint) > 1, case.isTurning)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Goes_Home_Around_The_Creeps_Of_The_Enemy()
    local hero, heroID = PutHero(clearing, {})
    local Act = object.brain.Act

    -- The Hero Stays Where It Is Until Everybody Is In Place
    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')

    local creepIDs = BarTheWay()

    object.brain.Act = Act
    WalkHome(hero, heroID)

    for _, creepID in ipairs(creepIDs) do
        Testing.Delete(creepID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_Of_The_Jungle_Is_A_Danger_To_Who_Comes_Near()
    local hero, heroID = PutHero(clearing, {})

    -- So Near To The Shortest Way That The Creeps Notice Whoever Takes It
    local camp = Vector3.Create(6750, 4350)
    local creepIDs = {}
    local Act = object.brain.Act

    -- The Hero Stays Where It Is Until Everybody Is In Place
    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')

    for index = 1, 3 do
        creepIDs[index] = Testing.SpawnUnit('Neutral_Catman', -1, HoN.GetNeutralTeam(), camp.x + index * 150 - 300, camp.y)
    end

    WaitFor('the creeps to come into sight', 5, function()
        local count = 0

        for _, unit in pairs(HoN.GetUnitsInRadius(camp, 300, units + alive)) do
            count = count + (unit:GetTeam() == HoN.GetNeutralTeam() and 1 or 0)
        end

        return count == #creepIDs
    end)

    object.brain.Act = Act
    WalkHome(hero, heroID)

    for _, creepID in ipairs(creepIDs) do
        Testing.Delete(creepID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Creep_Of_The_Jungle_That_Follows_The_Hero_Brings_No_Detour()
    local detours, onlookers = {}, {}

    -- One That Shoots At The Hero, And One That Runs After It, From All Sides
    for _, typeName in ipairs { 'Neutral_Dragon', 'Neutral_Catman' } do
        for angle = 0, 315, 45 do
            local hero, heroID = PutHero(clearing, {})
            local Act = object.brain.Act

            Replace(object.brain, 'Act', function() end)
            object:Order(hero, 'Hold')
            LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.3)

            local creepID = Testing.SpawnUnit(typeName, -1, HoN.GetNeutralTeam(), clearing.x + math.cos(math.rad(angle)) * 250, clearing.y + math.sin(math.rad(angle)) * 250)

            object.brain.Act = Act
            WaitFor('the hero to go home', 3, function() return object.health.IsGoingHome() end)

            local goal = object.health.GetWayHome()
            local start = HoN.GetGameTime()
            local name = typeName .. ' at ' .. angle .. ' degrees'
            local isChased = false

            while HoN.GetGameTime() < start + 8000 do
                isChased = isChased or object.danger.IsChased()

                if Vector3.Distance2D(object.health.GetWayHome(), goal) > 0 then
                    table.insert(detours, name)

                    break
                end

                coroutine.yield()
            end

            if not isChased then
                table.insert(onlookers, name)
            end

            Testing.Delete(creepID)
            WaitFor('nobody to chase the hero any more', 3, function() return not object.danger.IsChased() end)
        end
    end

    Expect('the creeps for which the hero left its way', table.concat(detours, ', '), '')
    Expect('the creeps that did not chase the hero at all', table.concat(onlookers, ', '), '')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Unit_That_Was_Seen_For_A_Moment_Hides_No_Other_Danger()
    local Act = object.brain.Act

    -- The Bot Knows How Hard The Creeps Across The Way Hit, And With Them Every Other One Of Their Kind
    local laneCreepName = GetEnemyTeam() == HoN.GetLegionTeam() and 'Creep_LegionRanged' or 'Creep_HellbourneRanged'

    -- A Camp Far From The Way Home, And A Creep That Comes Out Of The Trees And Attacks The Hero At Once
    for _, case in ipairs { { typeName = 'Neutral_Catman', team = HoN.GetNeutralTeam(), place = Vector3.Create(6400, 5700) }, { typeName = laneCreepName, team = GetEnemyTeam(), place = clearing + Vector3.Create(-120, 0), isAttacking = true } } do
        local hero, heroID = PutHero(clearing, {})

        -- The Hero Stays Where It Is Until Everybody Is In Place
        Replace(object.brain, 'Act', function() end)
        object:Order(hero, 'Hold')

        local unitIDs = BarTheWay()

        table.insert(unitIDs, Testing.SpawnUnit(case.typeName, -1, case.team, arena.x, arena.y))
        ShowForAMoment(unitIDs[#unitIDs], case.place, case.isAttacking and heroID or nil)

        local through, past = Vector3.Create(-1200, -300), Vector3.Create(1200, 300)
        local now = HoN.GetGameTime()
        local _, worse = object.danger.GetDamageOnWay({ clearing, clearing + through }, now)
        local _, better = object.danger.GetDamageOnWay({ clearing, clearing + past }, now)

        Expect('whether the way through the creeps is worse than one away from them after ' .. case.typeName .. ' was seen', worse > better, true)
        object.brain.Act = Act
        WalkHome(hero, heroID)

        for _, unitID in ipairs(unitIDs) do
            Testing.Delete(unitID)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Unit_That_Was_Seen_For_A_Moment_Is_As_Strong_As_It_Was_Seen()
    local hero, heroID = PutHero(clearing, {})
    local camp = Vector3.Create(6400, 5700)
    local laneCreepName = GetEnemyTeam() == HoN.GetLegionTeam() and 'Creep_LegionMelee' or 'Creep_HellbourneMelee'

    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')

    -- One That Aims At Nobody, And One That Attacks The Hero
    for _, case in ipairs { { typeName = 'Neutral_Catman', team = HoN.GetNeutralTeam(), place = camp }, { typeName = laneCreepName, team = GetEnemyTeam(), place = clearing + Vector3.Create(-120, 0), victimID = heroID } } do
        local unitID = Testing.SpawnUnit(case.typeName, -1, case.team, arena.x, arena.y)
        local actor = ShowForAMoment(unitID, case.place, case.victimID)
        local damage = object.danger.GetDamageOnWay({ clearing, case.place }, HoN.GetGameTime())

        Expect('whether ' .. case.typeName .. ' is dangerous, but not deadly', damage > 0 and damage < hero:GetMaxHealth(), true)
        Testing.Delete(unitID)
        WaitFor('the team to forget the unit', 10, function() return not actor.unit:IsValid() end)
    end
end
