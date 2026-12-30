-- Checks Of What Health, Mana, Time, And A Life Are Worth

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, ClearMap, ResetHeroes = checking.Expect, checking.WaitFor, checking.ClearMap, checking.ResetHeroes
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
