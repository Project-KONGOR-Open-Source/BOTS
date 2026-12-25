-- Checks Of What A Hero Does For Its Health

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, ClearMap, GetBots = checking.Expect, checking.WaitFor, checking.Replace, checking.ClearMap, checking.GetBots

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, buildings, alive = 0x01, 0x02, 0x20

-- Even Ground Away From The Lanes, Where Nobody Disturbs A Hero
local arena = Vector3.Create(11700, 6300)

local function GetEnemyTeam()
    return object:GetTeam() == HoN.GetLegionTeam() and HoN.GetHellbourneTeam() or HoN.GetLegionTeam()
end

-- Clears The Map For This Bot, Whose Hero Begins Somewhere With These Items And No Others, And Has All Other Heroes Stay In Their Bases; Returns The Hero And The Number By Which "Testing" Knows It
local function PutHero(position, itemNames)
    local heroID

    ClearMap()

    for _, team in ipairs { object:GetTeam(), GetEnemyTeam() } do
        for _, bot in ipairs(GetBots(team)) do
            local id = Testing.GetPlayerHeroIndex(bot:GetPlayerID())

            if bot == object then
                heroID = id
            else
                Replace(bot.brain, 'Act', function() end)
            end

            Testing.Kill(id)
            coroutine.yield()
            Testing.RespawnHero(id)
        end
    end

    local hero = object:GetHeroUnit()

    WaitFor('the shop', 10, function() return hero:GetStashAccess() end)

    Replace(object.brain, 'startingItems', {})

    for slot in pairs(hero:GetInventory()) do
        hero:SellBySlot(slot)
    end

    WaitFor('the sale', 5, function() return next(hero:GetInventory()) == nil end)
    object.brain.startingItems = itemNames

    for _, itemName in ipairs(itemNames) do
        WaitFor(itemName, 5, function() return hero:FindItemInInventory(itemName)[1] ~= nil end)
    end

    Testing.SetPosition(heroID, position.x, position.y)
    Replace(object.map, 'GetCreepMeeting', function() return Vector3.Create(position.x, position.y) end)
    coroutine.yield()
    coroutine.yield()

    return hero, heroID
end

-- Takes Health From A Hero Until It Has Hardly More Than This; Damage Counts Only At The End Of A Frame
local function LowerHealth(hero, heroID, health)
    while hero:GetHealth() > health + 1 do
        Testing.DamageEntity(heroID, hero:GetHealth() - health)
        coroutine.yield()
    end
end

local function GetWell()
    for _, building in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, buildings + alive)) do
        if building:GetTeam() == object:GetTeam() and building:IsUnitType('Well') then
            return building
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Drinks_A_Potion_When_It_Is_Worth_It()
    local hero, heroID = PutHero(arena, { 'Item_HealthPotion' })
    local isHit = false

    Replace(object.positioning, 'IsHitByOthers', function() return isHit end)
    Replace(object.health, 'IsGoingHome', function() return false end)

    -- The Damage In This Check Comes From Nobody, Which The Bot Remembers For A While As A Hit That Can Come Again, So Everything Here Takes Longer Than That
    local function ExpectNoPotion(reason)
        for _ = 1, 140 do
            coroutine.yield()
            Expect('whether the hero drinks although ' .. reason, hero:HasState('State_HealthPotion'), false)
        end
    end

    LowerHealth(hero, heroID, hero:GetMaxHealth() - 380)
    ExpectNoPotion('some of it would be wasted')

    isHit = true
    LowerHealth(hero, heroID, hero:GetMaxHealth() - 480)
    ExpectNoPotion('a hit would end it')

    isHit = false
    WaitFor('the potion', 2, function() return hero:HasState('State_HealthPotion') end)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Uses_An_Item_At_A_Tree_In_Time()
    local hero, heroID
    local tree, nearest = nil, math.huge

    for _, eachTree in pairs(HoN.GetTreesInRadius(arena, 3000)) do
        local distance = Vector3.Distance2D(eachTree:GetPosition(), arena)

        if distance < nearest then
            tree, nearest = eachTree, distance
        end
    end

    local place = tree:GetPosition() + Vector3.Normalize(arena - tree:GetPosition()) * 400

    hero, heroID = PutHero(place, { 'Item_RunesOfTheBlight' })

    local swingDelay = 2000

    -- The Hero Always Has A Swing To Make Before It Could Be Back
    Replace(object.farming, 'Plan', function()
        local time = HoN.GetGameTime() + swingDelay

        return { { target = hero, time = time, landingTime = time, takes = true, reach = 500, worth = 100 } }
    end)

    Replace(object.farming, 'Act', function() return false end)
    Replace(object.health, 'IsGoingHome', function() return false end)

    -- The Well Still Heals The Hero For A Moment, And More At A Higher Level
    LowerHealth(hero, heroID, hero:GetMaxHealth() / 2)

    for _ = 1, 100 do
        coroutine.yield()
        Expect('whether the hero uses the item although it has to swing soon', hero:HasState('State_RunesOfTheBlight'), false)
    end

    swingDelay = 20000
    WaitFor('the item', 5, function() return hero:HasState('State_RunesOfTheBlight') end)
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
function checks.Goes_Home_Around_The_Creeps_Of_The_Enemy()
    local well = GetWell():GetPosition()

    -- Open Ground With Room On Both Sides Of The Way Home
    local place = Vector3.Create(7600, 4500)
    local barrier = Vector3.Create(6750, 4300)
    local hero, heroID = PutHero(place, {})
    local typeName = GetEnemyTeam() == HoN.GetLegionTeam() and 'Creep_LegionMelee' or 'Creep_HellbourneMelee'
    local creepIDs = {}
    local Act = object.brain.Act

    -- The Hero Stays Where It Is Until Everybody Is In Place
    Replace(object.brain, 'Act', function() end)
    object:Order(hero, 'Hold')
    Testing.SetPosition(heroID, place.x, place.y)

    -- They Stand Right Across The Way And Cannot Walk, But Strike The Hero As Soon As It Is Near Enough
    for index = 1, 5 do
        creepIDs[index] = Testing.SpawnUnit(typeName, -1, GetEnemyTeam(), barrier.x, barrier.y + index * 130 - 390)
        Testing.ApplyState(creepIDs[index], 'State_SkeletonBoss_Ability1', 60000)
        Testing.OrderAttack(creepIDs[index], heroID)
    end

    -- Trees Can Hide Some Of Them
    WaitFor('the creeps to come into sight', 5, function()
        local count = 0

        for _ in pairs(HoN.GetUnitsInRadius(barrier, 500, units + alive)) do
            count = count + 1
        end

        return count > #creepIDs / 2
    end)

    object.brain.Act = Act
    LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.15)

    local health = hero:GetHealth()

    WaitFor('the hero to come home', 60, function()
        if hero:GetHealth() < health - 1 then
            error('the hero is hit on its way home')
        end

        health = hero:GetHealth()

        return Vector3.Distance2D(hero:GetPosition(), well) < 600
    end)

    for _, creepID in ipairs(creepIDs) do
        Testing.Delete(creepID)
    end
end
