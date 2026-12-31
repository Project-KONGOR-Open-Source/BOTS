-- Checks Of What Health, Mana, Time, And A Life Are Worth

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, ClearMap, ResetHeroes = checking.Expect, checking.WaitFor, checking.Replace, checking.ClearMap, checking.ResetHeroes
local LowerHealth, arena = checking.LowerHealth, checking.arena

local function ExpectNearly(name, value, expected)
    if math.abs(value - expected) > 0.01 * math.max(1, math.abs(expected)) then
        error(name .. ' is ' .. value .. ' instead of ' .. expected)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Health_Is_Worth_More_The_Less_Of_It_Is_Left()
    local worth = object.worth

    ClearMap()

    local hero, heroID = ResetHeroes { player = object, position = arena, items = {} }

    if not (worth.GetHealthWorth(0.2, 0.1) > worth.GetHealthWorth(0.6, 0.5) and worth.GetHealthWorth(0.6, 0.5) > worth.GetHealthWorth(1, 0.9) and worth.GetHealthWorth(1, 0.9) > 0) then
        error('a tenth of the health is worth ' .. worth.GetHealthWorth(0.2, 0.1) .. ', ' .. worth.GetHealthWorth(0.6, 0.5) .. ', and ' .. worth.GetHealthWorth(1, 0.9))
    end

    ExpectNearly('what a share costs that is lost', worth.GetHealthWorth(0.3, 0.6), -worth.GetHealthWorth(0.6, 0.3))
    Expect('what the last point is worth', worth.GetHealthWorth(0, 0.5), -math.huge)

    LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.4)
    WaitFor('the bot to know how the hero is', 5, function() return math.abs(object.health.GetShare() - hero:GetHealth() / hero:GetMaxHealth()) < 0.001 end)
    ExpectNearly('what it is worth to be healthy again', worth.GetHealthWorth(1), worth.GetHealthWorth(1, hero:GetHealth() / hero:GetMaxHealth()))
    ExpectNearly('what a hit costs', object.health.GetCost(100), -worth.GetHealthWorth((hero:GetHealth() - 100) / hero:GetMaxHealth()))
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Mana_Is_Worth_More_The_Less_Of_It_Is_Left_And_Never_More_Than_Health()
    local worth = object.worth

    if not (worth.GetManaWorth(0.2, 0.1) > worth.GetManaWorth(0.6, 0.5) and worth.GetManaWorth(0.6, 0.5) > worth.GetManaWorth(1, 0.9) and worth.GetManaWorth(1, 0.9) > 0) then
        error('a tenth of the mana is worth ' .. worth.GetManaWorth(0.2, 0.1) .. ', ' .. worth.GetManaWorth(0.6, 0.5) .. ', and ' .. worth.GetManaWorth(1, 0.9))
    end

    Expect('whether mana is worth less than health', worth.GetManaWorth(1, 0.5) < worth.GetHealthWorth(1, 0.5), true)

    -- A Hero Without Any Mana Lives On
    Expect('whether the last mana can be spent', worth.GetManaWorth(0, 0.5) > -math.huge and worth.GetManaWorth(0, 0.5) < worth.GetManaWorth(0.1, 0.5), true)

    -- Nothing But An Ability Takes Mana From A Hero, So Another One Stands In For It
    Replace(object.brain, 'heroUnit', { GetMana = function() return 100 end, GetMaxMana = function() return 250 end })
    ExpectNearly('what it is worth to have all mana again', worth.GetManaWorth(1), worth.GetManaWorth(1, 0.4))
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Life_Costs_Gold_And_The_Time_Until_The_Hero_Is_Back()
    local worth = object.worth

    ClearMap()

    local hero, heroID = ResetHeroes { player = object, position = arena }
    local cost, lowCost = hero:GetDeathCost(), worth.GetDeathCost()

    ExpectNearly('what the life of the hero is worth', lowCost, cost.gold + cost.respawnTime / 1000 * worth.GetSecondWorth())

    for _ = 1, 5 do
        Testing.LevelUp(heroID)
    end

    coroutine.yield()

    if worth.GetDeathCost() <= lowCost or lowCost <= 0 then
        error('the life of a hero is worth ' .. lowCost .. ', and later ' .. worth.GetDeathCost())
    end
end
