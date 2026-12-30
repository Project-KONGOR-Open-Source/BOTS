-- Checks Of What The Checks Are Written With

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, ReplaceSetting, ClearMap, ResetHeroes = checking.Expect, checking.ReplaceSetting, checking.ClearMap, checking.ResetHeroes
local GetBots, GetEnemyTeam, GetHeroID, arena = checking.GetBots, checking.GetEnemyTeam, checking.GetHeroID, checking.arena

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.Whatever_Fights_For_A_Hero_Is_Gone_After_A_Reset()
    ClearMap()
    ResetHeroes()

    local summoned = {}
    local creepID = Testing.SpawnUnit('Creep_LegionMelee', -1, HoN.GetLegionTeam(), arena.x, arena.y)

    -- For Each Team A Unit That Follows The Hero, A Ward, And A Copy Of The Hero, None Of Which Goes With The Hero When It Dies; Those Of The Enemies Are Of Other Types, And In Their Base, Where This Bot Does Not See Them
    for team, typeNames in pairs({
        [object:GetTeam()] = { 'Pet_WolfMan_Ability1', 'Gadget_PollywogPriestWard' },
        [GetEnemyTeam()] = { 'Pet_Bephelgor_Ability3', 'Gadget_Voodoo_Ability4' }
    }) do
        for _, bot in ipairs(GetBots(team)) do
            local base = Testing.GetEntityInfo(GetHeroID(bot)).position

            for _, typeName in ipairs({ typeNames[1], typeNames[2], bot:GetHeroUnit():GetTypeName() }) do
                table.insert(summoned, { typeName = typeName, team = team, entityID = Testing.SpawnUnit(typeName, bot:GetPlayerID(), team, base.x, base.y) })
            end
        end
    end

    -- A Hero That Nobody Plays, Of A Type That No Bot Has
    table.insert(summoned, { typeName = 'Hero_Nitro', team = object:GetTeam(), entityID = Testing.SpawnUnit('Hero_Nitro', -1, object:GetTeam(), arena.x, arena.y) })
    coroutine.yield()
    Testing.RespawnHero(summoned[#summoned].entityID)
    coroutine.yield()

    for _, unit in ipairs(summoned) do
        Expect('whether the "' .. unit.typeName .. '" of team ' .. unit.team .. ' is there before', Testing.GameEntityExists(unit.entityID), true)
    end

    ResetHeroes()

    for _, unit in ipairs(summoned) do
        Expect('whether the "' .. unit.typeName .. '" of team ' .. unit.team .. ' is still there', Testing.GameEntityExists(unit.entityID), false)
    end

    -- What Belongs To Nobody Is No Remainder Of A Hero
    Expect('whether the creep is still there', Testing.GameEntityExists(creepID), true)

    for _, bot in pairs(BrainCheck.bots) do
        Expect('whether ' .. bot:GetName() .. ' still has its hero', Testing.GameEntityExists(GetHeroID(bot)) and bot:GetHeroUnit():IsAlive(), true)
    end

    Testing.Delete(creepID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainFlintBeastwoodBot@5|BrainMagmusBot@5|BrainPredatorBot@5|BrainWitchSlayerBot@5
function checks.What_A_Hero_Cannot_Sell_Is_Gone_After_A_Reset()
    ClearMap()

    local hero, heroID = ResetHeroes({ items = {} })

    -- Returns The Slot Of The Item, Or Nothing Once The Hero Does Not Carry It Any More
    local function FindItem()
        for slot, item in pairs(hero:GetInventory()) do
            if item:GetTypeName() == 'Item_FortunasDice' then
                return slot
            end
        end
    end

    -- What Has Just Been Bought Can Be Given Back Even If It Cannot Be Sold
    ReplaceSetting('g_itemSellBackGracePeriod', '0')
    Testing.GiveItem(heroID, 'Item_FortunasDice')
    coroutine.yield()
    hero:SellBySlot(FindItem())
    coroutine.yield()
    Expect('whether the hero carries what it cannot sell', FindItem() ~= nil, true)

    ResetHeroes({ items = {} })
    Expect('whether the hero carries anything', next(hero:GetInventory()) ~= nil, false)

    for _, entity in pairs(Testing.GetWorldEntityList()) do
        Expect('whether an item lies about', Testing.GetEntityInfo(entity.entityID).typeName == 'Entity_Chest', false)
    end
end
