-- Puts A Moment Of A Match On The Map Again, As "Explain-Bot-Match.ps1" Writes It With "-Scene", And Looks What The Bot Decides There

local object = getfenv(0).object
local checking = object.checking
local WaitFor, Replace, ClearMap, GetBots, ThinkAs = checking.WaitFor, checking.Replace, checking.ClearMap, checking.GetBots, checking.ThinkAs

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, heroes, buildings, alive = 0x01, 0x04, 0x08, 0x20

-- How Many Waves Are Asked For At Most To Get All The Creeps Of A Scene
local waveLimit = 12

-- For How Many Frames The Bot Goes On After Its First Decision, Since It Does Not Think About Its Health In Every Frame
local decidingFrames = 10

-- How Many Frames The Bot Has At Most Before That To See Everybody, Since Nobody Sees A Unit In The Very Frame In Which It Appears, And For How Many More It Watches What They Do, Since It Goes By Who Is Swinging At Whom
local seeingFrames, watchingFrames = 10, 4

-- How Far A Building Can Be From Where The Scene Has It, And How Far From The Hero The Scene Reaches, In Game Units
local tolerance, sceneRadius = 100, 1500

-- How Far From Its Own End Of A Lane A Team's Units Wait For The Scene To Begin, As A Share Of The Lane
local waitingShare = 0.2

-- By How Much "Testing" Counts The Places Of The Backpack Higher Than An Item Does
local toolOffset = 47

local function DoNothing()
end

local function GetOtherTeam(team)
    return team == HoN.GetLegionTeam() and HoN.GetHellbourneTeam() or HoN.GetLegionTeam()
end

-- Returns Everything On The Map, By The Numbers By Which "Testing" Knows It
local function ListEntities()
    local entities = {}

    for _, entity in pairs(Testing.GetWorldEntityList()) do
        entities[entity.entityID] = Testing.GetEntityInfo(entity.entityID)
    end

    return entities
end

-- Takes Health From Units Until None Has More Than It Has In The Scene; Damage Counts Only At The End Of A Frame
local function LowerHealth(healths)
    WaitFor('the health of the units to fall', 10, function()
        local isDone = true

        for entityID, health in pairs(healths) do
            local excess = Testing.GetEntityInfo(entityID).health.health - math.max(health, 1)

            if excess > 1 then
                isDone = false
                Testing.DamageEntity(entityID, excess)
            end
        end

        return isDone
    end)
end

-- Sends The Bots' Own Heroes Home, Where They Stay
local function SendHome()
    for _, team in ipairs { HoN.GetLegionTeam(), HoN.GetHellbourneTeam() } do
        for _, bot in ipairs(GetBots(team)) do
            local heroID = Testing.GetPlayerHeroIndex(bot:GetPlayerID())

            Replace(bot.brain, 'Act', DoNothing)
            Replace(bot.brain, 'startingItems', {})
            Testing.Kill(heroID)
            coroutine.yield()
            Testing.RespawnHero(heroID)
        end
    end
end

-- Returns Where The Units Of Each Team Wait For The Scene To Begin, Which Is Out Of Each Other's Sight, But Also Out Of The Wells, Which Would Heal Them
local function GetWaitingPlaces(player)
    local lane = player.map.GetLanes()[1]
    local length = player.map.GetLaneDistance(lane, player.map.GetLanePosition(lane, math.huge))

    return {
        [player:GetTeam()] = player.map.GetLanePosition(lane, length * waitingShare),
        [GetOtherTeam(player:GetTeam())] = player.map.GetLanePosition(lane, length * (1 - waitingShare))
    }
end

-- Gives The Hero The Level And The Items Of The Scene
local function EquipHero(scene, hero, heroID)
    WaitFor('the shop', 10, function() return hero:GetStashAccess() end)

    for slot in pairs(hero:GetInventory()) do
        hero:SellBySlot(slot)
    end

    coroutine.yield()

    for _, item in ipairs(scene.items) do
        Testing.GiveItem(heroID, item.name)
    end

    coroutine.yield()

    for _, carried in pairs(hero:GetInventory()) do
        for _, item in ipairs(scene.items) do
            if item.name == carried:GetTypeName() and item.charges ~= nil then
                Testing.SetToolCharges(heroID, item.charges, carried:GetSlot() + toolOffset)
            end
        end
    end

    while hero:GetLevel() < scene.hero.level do
        Testing.LevelUp(heroID)
        coroutine.yield()
    end
end

-- Returns For Each Creep Of A Lane In The Scene One From A Real Wave, Since Only Those Have The Strength That Creeps Have At That Time Of The Match And Walk Along Their Lane, And Takes The Others Away
local function SpawnLaneCreeps(scene)
    local wanted, found, wantedCount = {}, {}, 0

    for number, unit in ipairs(scene.units) do
        if unit.name:find('^Creep_') then
            wanted[unit.name] = wanted[unit.name] or {}
            table.insert(wanted[unit.name], number)
            wantedCount = wantedCount + 1
        end
    end

    for _ = 1, waveLimit do
        if wantedCount == 0 then
            break
        end

        local formerEntities = ListEntities()

        Testing.SpawnCreeps()
        coroutine.yield()

        for entityID, entity in pairs(ListEntities()) do
            if formerEntities[entityID] == nil and entity.typeName:find('^Creep_') then
                local number = wanted[entity.typeName] ~= nil and table.remove(wanted[entity.typeName], 1) or nil

                if number ~= nil then
                    found[number], wantedCount = entityID, wantedCount - 1
                else
                    Testing.Delete(entityID)
                end
            end
        end
    end

    return found
end

-- Returns The Numbers By Which "Testing" Knows The Units Of The Scene, And Those Units That Could Not Be Made
local function SpawnUnits(scene, owners, waitingPlaces)
    local entityIDs, missing = SpawnLaneCreeps(scene), {}
    local entities = ListEntities()
    local otherTeam = GetOtherTeam(scene.team)

    for number, unit in ipairs(scene.units) do
        local team = unit.side == 'own' and scene.team or unit.side == 'enemy' and otherTeam or HoN.GetNeutralTeam()

        if unit.name:find('^Building_') then
            for entityID, entity in pairs(entities) do
                if entity.typeName == unit.name and Vector3.Distance2D(Vector3.Create(entity.position.x, entity.position.y), Vector3.Create(unit.x, unit.y)) <= tolerance then
                    entityIDs[number] = entityID
                end
            end
        elseif entityIDs[number] == nil then
            -- A Hero Belongs To A Player, As Whose Hero The Bot Then Takes It
            local place = waitingPlaces[team] or scene.hero
            local isMade, entityID = pcall(Testing.SpawnUnit, unit.name, unit.name:find('^Creep_') and -1 or owners[team] or -1, team, place.x, place.y)

            entityIDs[number] = isMade and entityID or nil

            for _ = 2, isMade and unit.name:find('^Hero_') and unit.level or 1 do
                Testing.LevelUp(entityID)
            end
        end

        if entityIDs[number] == nil then
            table.insert(missing, unit.name)
        end
    end

    return entityIDs, missing
end

-- Takes Away The Towers Around The Hero That The Scene Does Not Have Any More
local function RemoveFallenTowers(scene, entityIDs)
    local isStanding = {}

    for number in ipairs(scene.units) do
        if entityIDs[number] ~= nil then
            isStanding[entityIDs[number]] = true
        end
    end

    for entityID, entity in pairs(ListEntities()) do
        if entity.typeName:find('^Building_%a+Tower') and not isStanding[entityID] and Vector3.Distance2D(Vector3.Create(entity.position.x, entity.position.y), Vector3.Create(scene.hero.x, scene.hero.y)) < sceneRadius - tolerance then
            Testing.Delete(entityID)
        end
    end
end

-- Puts Everything Where The Scene Has It At Once
local function PlaceUnits(scene, heroID, entityIDs)
    Testing.SetPosition(heroID, scene.hero.x, scene.hero.y)
    Testing.ClearStates(heroID)

    for _, state in ipairs(scene.states) do
        Testing.ApplyState(heroID, state.name, state.remainingTime)
    end

    for number, unit in ipairs(scene.units) do
        if entityIDs[number] ~= nil and not unit.name:find('^Building_') then
            Testing.SetPosition(entityIDs[number], unit.x, unit.y)
        end
    end
end

-- Has Everybody Attack Whom They Attacked Then, Which They Do Only If They See It
local function GiveOrders(scene, heroID, entityIDs)
    for number, unit in ipairs(scene.units) do
        local targetID = unit.target == 0 and heroID or entityIDs[unit.target]

        if entityIDs[number] ~= nil and targetID ~= nil then
            Testing.OrderAttack(entityIDs[number], targetID)
        elseif entityIDs[number] ~= nil and unit.name:find('^Hero_') then
            Testing.OrderHold(entityIDs[number])
        end
    end
end

-- Returns Whether The Bot Sees As Many Units Of Each Kind As It Saw Then
local function SeesEverybody(scene, player, entityIDs)
    local seen, missingCounts = player.forecast.GetScene(), {}

    for number, unit in ipairs(scene.units) do
        if entityIDs[number] ~= nil and unit.age == nil and unit.health ~= nil then
            missingCounts[unit.name] = (missingCounts[unit.name] or 0) + 1
        end
    end

    for _, actor in ipairs(seen ~= nil and seen.actors or {}) do
        if actor.isInSight and actor.unit ~= player:GetHeroUnit() and missingCounts[actor.typeName] ~= nil then
            missingCounts[actor.typeName] = missingCounts[actor.typeName] - 1
        end
    end

    for _, count in pairs(missingCounts) do
        if count > 0 then
            return false
        end
    end

    return true
end

-- Lets The Match Go On Until The Bot Sees All The Units That It Saw Then
local function WaitForSight(...)
    for _ = 1, seeingFrames do
        coroutine.yield()

        if SeesEverybody(...) then
            return
        end
    end
end

-- Returns The Number That A Unit Has In The Scene, By Its Name And By Where The Scene Has It
local function FindNumber(scene, entityIDs, target)
    local position, best, bestDistance = target:GetPosition(), nil, math.huge

    for number, unit in ipairs(scene.units) do
        local entity = entityIDs[number] ~= nil and Testing.GetEntityInfo(entityIDs[number]) or nil

        if entity ~= nil and unit.name == target:GetTypeName() then
            local distance = Vector3.Distance2D(position, Vector3.Create(entity.position.x, entity.position.y))

            if distance < bestDistance then
                best, bestDistance = number, distance
            end
        end
    end

    return best
end

-- Returns What The Bot Has Written About A Subject Since The Scene Began, Without Its Reasons, Such As "home" About "health"
local function GetChoice(player, subject)
    local choice

    for _, line in ipairs(Testing.ReadDecisionLog() or {}) do
        local playerID, text = line:match('^DECISION time:%d+ player:(%d+) hero:"[^"]*" (.*)$')

        if tonumber(playerID) == player:GetPlayerID() then
            if text == 'scene begins' then
                choice = nil
            else
                choice = text:match('^' .. subject .. ' (%S+)') or choice
            end
        end
    end

    return choice
end

-- Puts A Scene On The Map, Lets Its Bot Look At It, And Returns What The Bot Decides, In The Same Form In Which The Scene Has What It Decided Then, And The Names Of The Units That Could Not Be Put There
-- The First Bot Of The Scene's Team That Has The Scene's Hero Plays It; Another One Of Its Team And One Of The Enemy's Own The Other Heroes
function checking.PlayScene(scene)
    local otherTeam = GetOtherTeam(scene.team)
    local player, mate = nil, nil

    ClearMap()

    for _, bot in ipairs(GetBots(scene.team)) do
        if player == nil and bot:GetHeroUnit():GetTypeName() == scene.hero.name then
            player = bot
        else
            mate = bot
        end
    end

    ThinkAs(player)

    local hero, heroID = player:GetHeroUnit(), Testing.GetPlayerHeroIndex(player:GetPlayerID())
    local owners = { [scene.team] = mate:GetPlayerID(), [otherTeam] = GetBots(otherTeam)[1]:GetPlayerID() }

    SendHome()

    -- The Creeps Are As Strong, And The Night Is As Near, As They Were Then
    if scene.time > HoN.GetMatchTime() then
        Testing.AdjustServerTime(scene.time - HoN.GetMatchTime())
    end

    Testing.SetTimeOfDawn(0)
    coroutine.yield()
    EquipHero(scene, hero, heroID)

    local waitingPlaces = GetWaitingPlaces(player)
    local entityIDs, missing = SpawnUnits(scene, owners, waitingPlaces)
    local healths = { [heroID] = scene.hero.health }

    RemoveFallenTowers(scene, entityIDs)

    for number, unit in ipairs(scene.units) do
        if entityIDs[number] ~= nil and unit.health ~= nil then
            healths[entityIDs[number]] = unit.health
        end
    end

    -- The Bot Goes To The Lane Of Then, Whatever Its Team Has Agreed On Now, But It Decides Nothing Before It Has Seen Everybody, Since It Holds On To What It Has Decided
    local Plan, isDeciding, decided = player.brain.Plan, false, nil
    local PlanSwings = player.farming.Plan

    Replace(player.farming, 'Plan', function()
        player.brain.lane = scene.lane

        return PlanSwings()
    end)

    -- Where The Creeps Of The Lane Meet Can Be Far Out Of Sight, And Then Nobody Else Tells The Bot
    if scene.meeting ~= nil then
        Replace(player.map, 'GetCreepMeeting', function(lane)
            return lane == scene.lane and Vector3.Create(scene.meeting.x, scene.meeting.y) or nil
        end)
    end

    Replace(player.brain, 'Plan', function()
        if not isDeciding then
            return
        end

        Plan()

        local swing, place = player.brain.plan[1], player.brain.destination

        -- The Fight Goes On, So Only The First Decision Is One About The Moment Of The Scene
        decided = decided or {
            creep = swing == nil and 'none' or swing.takes and 'take' or 'prepare',
            target = swing ~= nil and FindNumber(scene, entityIDs, swing.target) or nil
        }

        -- The Bot Does Not Choose A Place In A Frame In Which It Has Looked Around
        if decided.x == nil and place ~= nil then
            decided.x, decided.y = place.x, place.y
        end
    end)

    Testing.SetPosition(heroID, waitingPlaces[scene.team].x, waitingPlaces[scene.team].y)
    Testing.ClearStates(heroID)
    LowerHealth(healths)
    PlaceUnits(scene, heroID, entityIDs)
    WaitForSight(scene, player, entityIDs)
    GiveOrders(scene, heroID, entityIDs)

    for _ = 1, watchingFrames do
        coroutine.yield()
    end

    -- Whatever The Bot Decides From Here On Is Another Choice Than This One, So That It Tells Its Reasons
    for _, subject in ipairs { 'creep', 'place', 'health', 'way' } do
        player.journal.Note(subject, 'before')
    end

    -- A Bot Without A Lane Forgets Where It Has Stood On The Former One, Which Can Be The Lane Of The Scene
    player.brain.lane, player.brain.plan = 'none', {}
    player.positioning.GetPlace()

    player:LogDecision('scene begins')
    isDeciding = true

    for _ = 1, decidingFrames do
        coroutine.yield()
    end

    decided.health = GetChoice(player, 'health')

    return decided, missing, player
end
