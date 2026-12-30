-- Checks Of What A Team Remembers Of Its Enemies: Against Where They Really Are, And Against What Their Own Bots Know Of Their Abilities

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, ClearMap, GetBots, ReloadScripts = checking.Expect, checking.WaitFor, checking.Replace, checking.ClearMap, checking.GetBots, checking.ReloadScripts
local GetEnemyTeam, GetHeroID = checking.GetEnemyTeam, checking.GetHeroID

-- What "HoN.GetUnitsInRadius" Is Asked For
local buildings, heroes, alive = 0x02, 0x04, 0x20

-- The Number By Which "Testing" Knows The First Place Of A Backpack
local firstBackpackPlace = 48

-- The Match Goes On In Steps Of This Length
local stepLength = object.attack.stepLength

-- Even Ground Without Trees, Away From The Lanes And From The Camps Of The Jungle, Where The Bot's Hero Stands, And Two Places In A Row With It
local arena, beside, farther = Vector3.Create(11100, 6200), Vector3.Create(11600, 6200), Vector3.Create(13600, 6200)

-- What A Number Loses On Its Way From The Game To A Script, And What A Hero Heals In A Step
local rounding = 2

-- How Much Earlier Than It Was The Team Can Take A Use For, Because Nobody Can See How Long Something Was On Its Way
local longestDoubt = 1500

-- How Often The Team Looks At The States Of Heroes, In Milliseconds
local lookInterval = 100

local function ExpectWithin(what, actual, lowest, highest)
    if type(actual) ~= 'number' or actual < lowest or actual > highest then
        error(what .. ': expected ' .. lowest .. ' to ' .. highest .. ', got ' .. tostring(actual), 2)
    end
end

local function WaitUntil(time)
    WaitFor('the time to pass', 300, function() return HoN.GetGameTime() >= time end)
end

-- Returns The Bot Of A Team With Its Hero, And The Number By Which "Testing" Knows The Hero
-- "Run" Has The Bot Itself Do Something, And Returns What It Returned; Only The Bot Itself Knows How Long A Cooldown Still Runs, Which "GetRemaining" Says, And What It Can Use Again, Also While The Cooldown Runs, Which "CanUse" Says
local function TakeOver(team, index)
    local bot = GetBots(team)[index or 1]
    local side = { bot = bot, team = team, hero = WaitFor('the hero of ' .. bot:GetName(), 30, function() return bot:GetHeroUnit() end), entityID = GetHeroID(bot) }
    local order, answer
    local remainingTimes, usable = {}, {}

    Replace(bot.brain, 'Act', function()
        remainingTimes, usable = {}, {}

        for slot = 0, 3 do
            local ability = side.hero:GetAbility(slot)

            remainingTimes[ability:GetTypeName()] = ability:GetActualRemainingCooldownTime()
            usable[ability:GetTypeName()] = ability:GetLevel() > 0 and ability:IsReady()
        end

        for _, item in pairs(side.hero:GetInventory()) do
            remainingTimes[item:GetTypeName()] = item:GetRemainingCooldownTime()
        end

        if order ~= nil then
            answer = { order() }
            order = nil
        end
    end)

    function side.GetRemaining(typeName)
        return remainingTimes[typeName] or 0
    end

    function side.CanUse(typeName)
        return side.GetRemaining(typeName) == 0 or usable[typeName] == true
    end

    function side.Run(Do)
        order, answer = Do, nil
        WaitFor(bot:GetName() .. ' to act', 5, function() return answer end)

        return unpack(answer)
    end

    return side
end

local function Put(side, position)
    Testing.SetPosition(side.entityID, position.x, position.y)
    Testing.OrderHold(side.entityID)
end

-- Returns Where A Hero Really Is, Whether Or Not Anybody Sees It
local function FindTruth(side)
    local information = Testing.GetEntityInfo(side.entityID)

    return Vector3.Create(information.position.x, information.position.y), information
end

-- Returns What The Bot's Team Remembers Of A Hero
local function Remember(side)
    return HoN.GetTeamBotBrain().memory.GetEnemy(side.hero:GetTypeName())
end

local function IsInSight(side)
    for _, unit in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, heroes + alive)) do
        if unit == side.hero then
            return true
        end
    end

    return false
end

-- Returns Where The Heroes Of A Team Come Back To Life
local function FindWell(team)
    for _, building in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, buildings + alive)) do
        if building:IsUnitType('Well') and building:GetTeam() == team then
            return building:GetPosition()
        end
    end
end

-- Takes The Bot's Hero Home, So That Nobody Of Its Team Sees What The Enemy Does From Now On
local function LeaveAlone(own, enemy)
    Put(own, FindWell(own.team))
    WaitFor('the enemy to go out of sight', 5, function() return not IsInSight(enemy) end)
    coroutine.yield()
end

local function Revive(side)
    if not side.hero:IsAlive() then
        Testing.RespawnHero(side.entityID)
        coroutine.yield()
    end
end

-- Returns The Numbers By Which "Testing" Knows All Units With This Name, Apart From One Of Them
local function FindUnits(typeName, ignoredID)
    local entityIDs = {}

    for _, entity in pairs(Testing.GetWorldEntityList()) do
        if entity.entityID ~= ignoredID and Testing.GetEntityInfo(entity.entityID).typeName == typeName then
            table.insert(entityIDs, entity.entityID)
        end
    end

    return entityIDs
end

-- Returns The Numbers By Which "Testing" Knows The Copies Of A Hero
local function FindCopies(side)
    return FindUnits(side.hero:GetTypeName(), side.entityID)
end

local function DeleteCopies(side)
    for _, entityID in ipairs(FindCopies(side)) do
        Testing.Delete(entityID)
    end

    coroutine.yield()
end

-- Puts Two Heroes Side By Side, In The Arena Or At Another Place Where They Can See Each Other
local function ComeBack(own, enemy, place)
    place = place or arena

    Revive(own)
    Revive(enemy)
    Put(own, place)
    Put(enemy, place + (beside - arena))
    WaitFor('the enemy to come into sight', 5, function() return IsInSight(enemy) end)
    coroutine.yield()
end

local function RaiseTo(side, level)
    for _ = Testing.GetEntityInfo(side.entityID).level + 1, level do
        Testing.LevelUp(side.entityID)
    end
end

-- Lets A Hero Learn The First Level Of Each Ability That It Can Use, And Returns Their Names By Their Places
local function Learn(side)
    return side.Run(function()
        local names = {}

        for slot = 0, 3 do
            local ability = side.hero:GetAbility(slot)

            if ability:GetLevel() == 0 and ability:CanLevelUp() and side.bot.knowledge.GetUse(ability) ~= 'passive' then
                ability:LevelUp()
            end

            names[slot] = ability:GetLevel() > 0 and ability:GetTypeName() or nil
        end

        return names
    end)
end

-- Takes Away What Earlier Checks Gave To A Hero, Which It Can Only Sell At Its Well
local function EmptyBackpack(side)
    local function IsEmpty()
        return side.Run(function() return next(side.hero:GetInventory()) == nil end)
    end

    if IsEmpty() then
        return
    end

    Put(side, FindWell(side.team))
    side.Run(function()
        for place = 1, 6 do
            if side.hero:GetItem(place) ~= nil then
                side.hero:SellBySlot(place)
            end
        end
    end)
    WaitFor('the backpack to be empty', 5, IsEmpty)
end

-- Waits Until The Team Has Read What An Enemy Can Do And What It Carries, Of Which It Takes In One Thing In Each Frame
local function WaitForReadings(side)
    local names = {}

    for _, name in pairs(side.abilities) do
        names[name] = true
    end

    -- Nobody Reads What Nobody Of The Team Sees
    for _, item in pairs(side.hero:GetInventory() or {}) do
        names[item:GetTypeName()] = true
    end

    for name in pairs(names) do
        WaitFor(name .. ' to be read', 60, function() return HoN.GetTeamBotBrain().knowledge.IsRead(name) end)
    end

    WaitUntil(HoN.GetGameTime() + 2000)
end

-- Returns Whether The Team Would Know A Use From Now On For A New One; Something Can Count As Ready Again, While What Shows Late Could Still Come From Its Last Use
local function IsForgotten(side, typeName)
    local memory = HoN.GetTeamBotBrain().memory
    local lateness = 0

    for _, trace in pairs(memory.GetTraces(object.knowledge.Read(typeName))) do
        lateness = trace.lateness < math.huge and math.max(lateness, trace.lateness) or lateness
    end

    -- The Team Dates Back What It Sees Late, So It Is Asked What It Would Have Said At That Time
    local GetGameTime = HoN.GetGameTime
    local time = GetGameTime() - lateness - lookInterval

    HoN.GetGameTime = function() return time end

    local succeeded, isReady = pcall(Remember(side).IsReady, typeName)

    HoN.GetGameTime = GetGameTime
    assert(succeeded, isReady)

    return isReady and Remember(side).IsReady(typeName)
end

-- Brings Two Heroes Together Where Nobody Disturbs Them, And Waits Until What The Team Saw In Earlier Checks Counts For Nothing Any More
local function BeginDuel(level, place)
    ClearMap()

    local own, enemy = TakeOver(object:GetTeam()), TakeOver(GetEnemyTeam())

    -- Its Death Ends Whatever The Team Still Takes To Be On The Enemy
    Testing.Kill(enemy.entityID)
    coroutine.yield()
    coroutine.yield()

    for _, side in ipairs({ own, enemy }) do
        DeleteCopies(side)
        Revive(side)
        Testing.ResetExperience(side.entityID)
        RaiseTo(side, level or 1)
        side.abilities = Learn(side)
        EmptyBackpack(side)
        Testing.ClearStates(side.entityID)
        Testing.Refresh(side.entityID)
    end

    ComeBack(own, enemy, place)
    WaitForReadings(enemy)

    for _, name in pairs(enemy.abilities) do
        WaitFor(name .. ' to be ready', 200, function() return enemy.GetRemaining(name) == 0 and IsForgotten(enemy, name) end)
    end

    WaitFor('its earlier speed to be forgotten', 15, function()
        local memory = Remember(enemy)

        return memory.GetReach(memory.time + 1000) <= enemy.hero:GetMoveSpeed() + rounding
    end)

    return own, enemy
end

-- Gives A Bot Another Hero In The Place Of The One That It Has
local function ReplaceHero(bot, heroName)
    local playerID = bot:GetPlayerID()
    local formerID, formerName = Testing.GetPlayerHeroIndex(playerID), bot:GetHeroUnit():GetTypeName()

    -- A Hero That Is Gone Without Having Died Would Be Somewhere Out Of Sight For The Team For The Rest Of The Match, And Could Have Done Whatever It Sees Happen
    Testing.Kill(formerID)
    coroutine.yield()
    coroutine.yield()

    -- The Dead Hero Would Still Be One Of Those Who Can Have Used The Items That The Team Has Seen On It
    local former = HoN.GetTeamBotBrain().memory.GetEnemy(formerName)

    former.items, former.allNames = {}, ''

    Testing.SetPlayerHero(playerID, Testing.SpawnUnit(heroName, playerID, bot:GetTeam(), beside.x, beside.y))
    coroutine.yield()
    Testing.Delete(formerID)
end

-- Gives The Enemy's Bot Another Hero First
local function BeginDuelWith(heroName, level)
    ClearMap()
    ReplaceHero(GetBots(GetEnemyTeam())[1], heroName)

    return BeginDuel(level)
end

-- Gives A Hero An Item, And Returns The Number By Which "Testing" Knows Its Place
local function PutIntoBackpack(side, itemName)
    Testing.GiveItem(side.entityID, itemName)

    return WaitFor('the item ' .. itemName, 5, function()
        return side.Run(function()
            for place, item in pairs(side.hero:GetInventory()) do
                if item:GetTypeName() == itemName then
                    return place - 1 + firstBackpackPlace
                end
            end
        end)
    end)
end

-- Does The Same, And Goes On Once The Team Has Had The Time To See The Item, And What It Saw The Hero Do With Such An Item In Earlier Checks Counts For Nothing Any More
local function Give(side, itemName)
    local place = PutIntoBackpack(side, itemName)

    WaitForReadings(side)

    if side.team ~= object:GetTeam() then
        WaitFor(itemName .. ' to be ready', 200, function() return IsForgotten(side, itemName) end)
    end

    return place
end

-- Has A Hero Use An Ability Or An Item On Another One, Or On Itself, And Returns When Its Cooldown Began
local function Use(side, toolIndex, typeName, target)
    local place = FindTruth(target or side)

    Testing.OrderTool(side.entityID, toolIndex, (target or side).entityID, place.x, place.y)
    WaitFor('the use of ' .. typeName, 10, function() return side.GetRemaining(typeName) > 0 end)

    return HoN.GetGameTime()
end

-- Follows What The Team Says Until It Takes The Ability For Ready Again, And Returns When That Is; It Must Never Say Otherwise Of One That Can Be Used
local function WaitUntilReady(side, typeName, seconds)
    return WaitFor(typeName .. ' to be ready', seconds, function()
        local isReady = Remember(side).IsReady(typeName)

        if not isReady and side.CanUse(typeName) then
            error('the team takes ' .. typeName .. ' for used up, although it can be used')
        end

        return isReady and HoN.GetGameTime()
    end)
end

-- Returns The First State That Something Brings, And How Long It Lasts
local function FindState(reading)
    for _, effect in ipairs(reading.effects) do
        if effect.kind == 'state' and effect.state ~= nil then
            return effect.state, effect.duration[1]
        end
    end
end

-- Watches Until This Time That The Team Never Takes An Ability For Used Up That Can Be Used
local function ExpectNoFalseAlarm(side, typeName, start, time)
    while HoN.GetGameTime() < time do
        coroutine.yield()
        Expect('whether ' .. typeName .. ' counts as used up ' .. HoN.GetGameTime() - start .. ' ms after its use, although it can be used', side.CanUse(typeName) and not Remember(side).IsReady(typeName), false)
    end
end

-- Has A Hero Near The Arena Use The Item In This Place, And Returns The Two Copies That It Makes Of The Hero
local function MakeCopies(side, place)
    Use(side, place, 'Item_ManaBurn2')

    return WaitFor('the copies', 5, function()
        local copies = {}

        for _, unit in pairs(HoN.GetUnitsInRadius(beside, 1000, heroes + alive)) do
            if unit:GetTeam() == side.team and unit:GetTypeName() == side.hero:GetTypeName() and unit ~= side.hero then
                table.insert(copies, unit)
            end
        end

        return #copies == 2 and IsInSight(side) and copies
    end)
end

-- Has The True One Come First Whenever The Game Is Asked For All Heroes
local function PutHeroFirst(side)
    local GetUnitsInRadius = HoN.GetUnitsInRadius

    Replace(HoN, 'GetUnitsInRadius', function(position, radius, mask)
        local units = GetUnitsInRadius(position, radius, mask)

        if mask ~= heroes + alive then
            return units
        end

        local list = {}

        for _, unit in pairs(units) do
            table.insert(list, unit == side.hero and 1 or #list + 1, unit)
        end

        return list
    end)
end

-- Puts Some Copies Of A Hero Where Nobody Sees Them, Or At A Place Where The Own Hero Does, And Waits Until As Many That Look Like The Hero Are In Sight
local function PutCopies(side, entityIDs, position, count)
    for _, entityID in ipairs(entityIDs) do
        Testing.SetPosition(entityID, position.x, position.y)
        Testing.OrderHold(entityID)
    end

    WaitFor('the copies to be there', 5, function()
        local seenCount = 0

        for _, unit in pairs(HoN.GetUnitsInRadius(Vector3.Create(), math.huge, heroes + alive)) do
            seenCount = seenCount + (unit:GetTypeName() == side.hero:GetTypeName() and unit:GetTeam() == side.team and 1 or 0)
        end

        return seenCount == count
    end)
    coroutine.yield()
end

function checks.Enemy_Is_Remembered_Where_It_Was_Seen()
    local own, enemy = BeginDuel(3)

    Give(enemy, 'Item_PostHaste')
    Testing.DamageEntity(enemy.entityID, 100)
    coroutine.yield()

    local place, information = FindTruth(enemy)
    local memory = Remember(enemy)
    local time = HoN.GetGameTime()

    ExpectWithin('how far from its place the enemy is remembered', Vector3.Distance2D(memory.position, place), 0, rounding)
    Expect('when it was seen', memory.time, time)
    ExpectWithin('its health', memory.health, information.health.health - rounding, information.health.health + rounding)
    ExpectWithin('its mana', memory.mana, information.mana.mana - rounding, information.mana.mana + rounding)
    Expect('whether it was hurt', memory.health < information.health.maxHealth, true)
    Expect('its level', memory.level, 3)
    Expect('whether its new item is remembered', (' ' .. table.concat(memory.items, ' ') .. ' '):find(' Item_PostHaste ', 1, true) ~= nil, true)
    Expect('how far it can have come', memory.GetReach(time), 0)

    LeaveAlone(own, enemy)
    WaitUntil(HoN.GetGameTime() + 2000)
    memory = Remember(enemy)

    ExpectWithin('how far from where it was seen it is remembered later', Vector3.Distance2D(memory.position, place), 0, rounding)
    ExpectWithin('when it was seen last', memory.time, time, HoN.GetGameTime() - 2000)
    Expect('whether anybody remembers a hero that does not play', HoN.GetTeamBotBrain().memory.GetEnemy('Hero_Nobody'), nil)
end

function checks.Reach_Grows_Until_The_Enemy_Is_Seen_Again()
    local own, enemy = BeginDuel()
    local speed = enemy.hero:GetMoveSpeed()

    LeaveAlone(own, enemy)

    local memory = Remember(enemy)
    local start = memory.time

    Testing.OrderMove(enemy.entityID, farther.x, farther.y, true)

    while HoN.GetGameTime() < start + 5000 do
        coroutine.yield()
        ExpectWithin('how far the enemy has come', Vector3.Distance2D(FindTruth(enemy), beside), 0, Remember(enemy).GetReach(HoN.GetGameTime()) + rounding)
    end

    Expect('whether the enemy is in sight', IsInSight(enemy), false)
    ExpectWithin('how far it really came', Vector3.Distance2D(FindTruth(enemy), beside), speed * 4, speed * 5)
    ExpectWithin('how far it can have come in five seconds', memory.GetReach(start + 5000), speed * 5 - rounding, speed * 5 + rounding)
    Expect('how far it can have come before it was seen', memory.GetReach(start - 1000), 0)

    ComeBack(own, enemy)
    Expect('how far it can have come once it is seen again', Remember(enemy).GetReach(HoN.GetGameTime()), 0)
    ExpectWithin('how far from its place it is remembered', Vector3.Distance2D(Remember(enemy).position, FindTruth(enemy)), 0, rounding)
end

function checks.Slowed_Enemy_Is_Soon_As_Fast_As_Before()
    local own, enemy = BeginDuel(1)
    local speed = enemy.hero:GetMoveSpeed()

    Use(own, 0, own.abilities[0], enemy)
    WaitFor('the slow', 5, function() return enemy.hero:GetMoveSpeed() < speed * 0.8 end)
    coroutine.yield()
    LeaveAlone(own, enemy)

    local memory = Remember(enemy)

    ExpectWithin('how far it can have come in ten seconds', memory.GetReach(memory.time + 10000), speed * 10 - rounding, speed * 10 + rounding)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainMagmusBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainWitchSlayerBot@5
function checks.Used_Ability_Is_Not_Ready()
    local own, enemy = BeginDuel(7)

    -- The First Hides Its Hero At Once, The Second Is Switched On And Off, And What The Third Does To Its Hero And To Its Target Has The Same Name
    local unnoticed = { Ability_Magmar2 = true, Ability_Magmar3 = true, Ability_WitchSlayer3 = true }

    for slot, name in pairs(enemy.abilities) do
        ComeBack(own, enemy)
        Testing.Refresh(own.entityID)
        Testing.Refresh(enemy.entityID)
        Expect('whether ' .. name .. ' is ready before it was used', Remember(enemy).IsReady(name), true)

        -- At The Seventh Level Of The Hero, Its Usual Abilities Can Have Their Fourth Level, And The Last One Its First
        local start = Use(enemy, slot, name, own)
        local reading = object.knowledge.Read(name)
        local cooldown = unnoticed[name] and 0 or reading.cooldown[slot == 3 and 1 or 4]

        if unnoticed[name] then
            WaitUntil(start + 1000)
        end

        local usedUp = WaitFor(name .. ' to be used up', 5, function() return Remember(enemy).IsReady(name) == (unnoticed[name] or false) and HoN.GetGameTime() end)
        local ready = unnoticed[name] and start or WaitUntilReady(enemy, name, 200)

        for otherSlot, otherName in pairs(enemy.abilities) do
            Expect('whether ' .. otherName .. ' is ready after ' .. name, otherSlot == slot or Remember(enemy).IsReady(otherName), true)
        end

        Echo(('Memory: %s was taken for used up after %d ms, and for %d of %d ms, while its cooldown was %d ms'):format(name, usedUp - start, ready - start, cooldown, enemy.GetRemaining(name) + ready - start))
        ExpectWithin('how long ' .. name .. ' was used up', ready - start, cooldown - (reading.channelTime and reading.channelTime[1] or 0) - longestDoubt, cooldown + 2 * stepLength)
        WaitFor(name .. ' to be over', 200, function() return enemy.GetRemaining(name) == 0 end)
    end

    Expect('whether an ability is ready of which nobody knows', Remember(enemy).IsReady('Ability_Nobody'), true)
end

function checks.Channelled_Ability_That_Is_Seen_Late_Is_Dated_Back()
    local own, enemy = BeginDuel(6)
    local name = enemy.abilities[3]
    local reading = object.knowledge.Read(name)

    LeaveAlone(own, enemy)

    local start = Use(enemy, 3, name)

    -- New Areas Go On Coming As Long As The Hero Channels
    WaitUntil(start + reading.channelTime[1] / 2)
    Put(own, arena)
    WaitFor(name .. ' to be used up', 2, function() return not Remember(enemy).IsReady(name) end)
    ExpectNoFalseAlarm(enemy, name, start, start + reading.cooldown[1] + 2000)

    -- The Hero's Own State, And How Long Its Areas Go On Hurting, Can Tell The Time As Well, So This Is An Ability Of Which Only The Channelling Does
    reading = object.knowledge.Read('Ability_Tempest4')

    for _, areaName in ipairs(reading.areas) do
        Expect('whether ' .. areaName .. ' can be that late', HoN.GetTeamBotBrain().memory.GetTraces(reading)[areaName].lateness >= reading.channelTime[1], true)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5
function checks.Projectile_That_Is_Seen_Late_Is_Dated_Back()
    local _, enemy = BeginDuel(7)
    local name = enemy.abilities[3]
    local reading = object.knowledge.Read(name)
    local creepID = Testing.SpawnUnit('Neutral_AntloreKing', -1, HoN.GetNeutralTeam(), beside.x + 1600, beside.y)

    Testing.Stun(creepID, 60000)

    -- Whoever Arrives Sees Something At Another Moment Each Time, So The Projectile Is Kept From The Team Instead
    local GetProjectiles = HoN.GetProjectiles
    local isInSight = false

    Replace(HoN, 'GetProjectiles', function(...) return isInSight and GetProjectiles(...) or {} end)

    local start = Use(enemy, 3, name, { entityID = creepID })

    -- The Cooldown Begins When It Leaves The Hero, And It Is On Its Way For More Than Half A Second
    WaitUntil(start + 300)
    isInSight = true
    WaitFor(name .. ' to be used up', 1, function() return not Remember(enemy).IsReady(name) end)
    ExpectNoFalseAlarm(enemy, name, start, start + reading.cooldown[1] + 2000)
    Testing.KillNeutrals()
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainMagmusBot@5
function checks.Items_Count_As_Well()
    local _, enemy = BeginDuel(7)
    local itemName, abilityName = 'Item_Immunity', enemy.abilities[3]
    local place = Give(enemy, itemName)
    local cooldown = object.knowledge.Read(itemName).cooldown[1]

    -- Only A State Gives Its Use Away
    local start = Use(enemy, place, itemName)

    WaitFor(itemName .. ' to be used up', 5, function() return not Remember(enemy).IsReady(itemName) end)
    ExpectWithin('how long ' .. itemName .. ' was used up', WaitUntilReady(enemy, itemName, 200) - start, cooldown - longestDoubt, cooldown + 2 * stepLength)

    -- One That Shortens The Cooldown Of Another One
    Give(enemy, 'Item_Intelligence7')
    Testing.Refresh(enemy.entityID)
    start = Use(enemy, 3, abilityName)

    -- What The Team Sees First Can Be The Last Of Its Waves, And Nobody Sees How Many There Are At The Level That The Hero Has
    local reading = object.knowledge.Read(abilityName, { ult_boost = true })
    local lastWave = reading.channelTime[1] + math.max(unpack(reading.effects[1].duration))

    cooldown = reading.cooldown[1]

    Expect('whether the item shortens the cooldown', cooldown < object.knowledge.Read(abilityName).cooldown[1], true)
    WaitFor(abilityName .. ' to be used up', 10, function() return not Remember(enemy).IsReady(abilityName) end)
    ExpectWithin('how long ' .. abilityName .. ' was used up', WaitUntilReady(enemy, abilityName, 200) - start, cooldown - lastWave - longestDoubt, cooldown + 2 * stepLength)
end

function checks.Cooldowns_Are_Shortened_And_Set_Back()
    local own, enemy = BeginDuel(1)
    local name = enemy.abilities[0]
    local cooldown = object.knowledge.Read(name).cooldown[1] * 0.8

    Give(enemy, 'Item_GrimoireOfPower')

    local start = Use(enemy, 0, name, own)

    WaitFor(name .. ' to be used up', 5, function() return not Remember(enemy).IsReady(name) end)
    ExpectWithin('how long it was used up with an item that shortens all cooldowns', WaitUntilReady(enemy, name, 60) - start, cooldown - longestDoubt, cooldown + 2 * stepLength)

    WaitFor(name .. ' to be over', 60, function() return enemy.GetRemaining(name) == 0 end)
    ComeBack(own, enemy)
    Testing.Refresh(own.entityID)
    Testing.Refresh(enemy.entityID)
    Use(enemy, 0, name, own)
    WaitFor(name .. ' to be used up again', 5, function() return not Remember(enemy).IsReady(name) end)

    -- Whoever Carries It Can Use Everything Again At Any Moment
    Give(enemy, 'Item_RestorationStone')
    Expect('whether the cooldown still runs', enemy.GetRemaining(name) > 0, true)
    Expect('whether it can be ready', Remember(enemy).IsReady(name), true)

    -- It Can Have Used The Item Before It Sold It
    EmptyBackpack(enemy)
    Testing.SetPosition(enemy.entityID, beside.x, beside.y)
    WaitFor('the enemy to be seen without the item', 5, function() return #Remember(enemy).items == 0 end)
    WaitForReadings(enemy)
    Expect('whether the cooldown still runs without the item', enemy.GetRemaining(name) > 0, true)
    Expect('whether it can be ready without the item', Remember(enemy).IsReady(name), true)
end

function checks.Ability_Counts_As_Ready_Until_What_Changes_It_Was_Read()
    local _, enemy = BeginDuel(7)
    local name, itemName = enemy.abilities[3], 'Item_Intelligence7'
    local knowledge = HoN.GetTeamBotBrain().knowledge
    local IsRead, Read, ReadAhead = knowledge.IsRead, knowledge.Read, knowledge.ReadAhead
    local isKnown, wanted = false, false

    Use(enemy, 3, name)
    WaitFor(name .. ' to be used up', 10, function() return not Remember(enemy).IsReady(name) end)

    -- Nobody Has Read Yet What The Item Changes, And It Takes Until Then
    Replace(knowledge, 'IsRead', function(typeName, modifiers)
        return (isKnown or modifiers == nil or not modifiers.ult_boost) and IsRead(typeName, modifiers)
    end)
    Replace(knowledge, 'ReadAhead', function(typeName, modifiers)
        wanted = wanted or typeName == name and modifiers.ult_boost
        ReadAhead(typeName, modifiers)
    end)
    Replace(knowledge, 'Read', function(typeName, modifiers)
        Expect('whether ' .. typeName .. ' is read while the team waits for it', knowledge.IsRead(typeName, modifiers), true)

        return Read(typeName, modifiers)
    end)

    Testing.GiveItem(enemy.entityID, itemName)
    WaitFor('the item to be seen', 5, function()
        for _, seenName in ipairs(Remember(enemy).items) do
            if seenName == itemName then
                return true
            end
        end
    end)
    coroutine.yield()

    Expect('whether the cooldown still runs', enemy.GetRemaining(name) > 0, true)
    Expect('whether it counts as ready for now', Remember(enemy).IsReady(name), true)
    Expect('whether somebody was asked to read it', wanted, true)
    Expect('whether another ability is ready', Remember(enemy).IsReady(enemy.abilities[0]), true)

    -- The Use Is Not Forgotten Meanwhile; A State That The Hero Had Earlier Can Ask For One More Reading Now
    isKnown = true
    WaitFor(name .. ' to count as used up again', 10, function() return not Remember(enemy).IsReady(name) end)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainPredatorBot@5
function checks.Own_Abilities_Shorten_Each_Other()
    -- The Last Ability Of This Hero Shortens The Cooldowns Of Its Others, And Nobody Sees How Far It Has Learned It
    local function Measure(level)
        local _, enemy = BeginDuelWith('Hero_DwarfMagi', level)
        local name = enemy.abilities[2]

        -- The Last One Is Passive, And The Third Is One That The Hero Can Use On Itself
        enemy.Run(function() enemy.hero:GetAbility(3):LevelUp() end)
        WaitUntil(HoN.GetGameTime() + 500)

        local start = Use(enemy, 2, name)
        local realCooldown = enemy.GetRemaining(name)

        WaitFor(name .. ' to be used up', 5, function() return not Remember(enemy).IsReady(name) end)

        local cooldown = WaitUntilReady(enemy, name, 60) - start

        Echo(('Memory: at level %d, %s was taken for used up for %d ms, while its cooldown was %d ms'):format(level, name, cooldown, realCooldown))

        return cooldown, realCooldown
    end

    local cooldown, realCooldown = Measure(5)

    ExpectWithin('how long it was used up before the hero could learn the last one', cooldown, realCooldown - longestDoubt, realCooldown + 2 * stepLength)

    local laterCooldown, laterRealCooldown = Measure(6)

    Expect('whether the last one shortens it', laterRealCooldown < realCooldown, true)
    Expect('whether the team counts with that', laterCooldown < realCooldown - longestDoubt, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainPredatorBot@5
function checks.Ready_Ability_Never_Counts_As_Used_Up()
    -- The Area Of The First Comes When Its Pet Has Arrived, The Second Is Ready Earlier Once It Was Caught, And The Third Brings A New Area Again And Again
    for heroName, slot in pairs({ Hero_Hellbringer = 2, Hero_Skrap = 1, Hero_Xalynx = 3 }) do
        local own, enemy = BeginDuelWith(heroName, 7)
        local name = enemy.abilities[slot]
        local start = Use(enemy, slot, name, own)

        ExpectNoFalseAlarm(enemy, name, start, start + 20000)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainPredatorBot@5
function checks.Ability_That_Comes_Again_And_Again_Is_Dated_Back()
    -- It Sends Out A New Area In Every Second, And Each Of Them Looks Like The First One
    local own, enemy = BeginDuelWith('Hero_Cthulhuphant', 7)
    local name = enemy.abilities[1]
    local cooldown = object.knowledge.Read(name).cooldown[1]
    local creepID = Testing.SpawnUnit('Neutral_AntloreKing', -1, HoN.GetNeutralTeam(), beside.x + 500, beside.y)

    Testing.Stun(creepID, 60000)
    LeaveAlone(own, enemy)

    local start = Use(enemy, 1, name, { entityID = creepID })

    WaitUntil(start + 2500)
    Put(own, arena)
    WaitFor(name .. ' to be used up', 3, function() return not Remember(enemy).IsReady(name) end)
    ExpectNoFalseAlarm(enemy, name, start, start + cooldown + 5000)
    Testing.KillNeutrals()

    -- This One Brings Its State Again And Again, The Last Time After More Than Two Seconds
    local lateness = HoN.GetTeamBotBrain().memory.GetTraces(object.knowledge.Read('Ability_Chi4'))['State_Chi_Ability4'].lateness

    Expect('whether a state can be ' .. lateness .. ' ms late', lateness >= 2000, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainPredatorBot@5
function checks.State_That_A_Copy_Lacks_Can_Be_Old_On_The_Hero()
    local own, enemy = BeginDuelWith('Hero_Klanx', 7)
    local name = enemy.abilities[1]
    local cooldown = object.knowledge.Read(name).cooldown[4]
    local place = Give(enemy, 'Item_PushStaff')

    MakeCopies(enemy, Give(enemy, 'Item_ManaBurn2'))

    -- The Team Follows A Copy, While The Hero Uses What Nobody Can Tell The Age Of
    Testing.SetPosition(enemy.entityID, farther.x + 2000, farther.y)
    WaitFor('the hero to go out of sight', 5, function() return not IsInSight(enemy) end)

    local start = Use(enemy, 1, name)

    WaitUntil(start + 5000)

    -- The Team Has To Guess Each Time That The Hero Comes Back
    WaitFor('the team to take a copy for the hero', 10, function()
        Testing.SetPosition(enemy.entityID, farther.x + 2000, farther.y)
        WaitFor('the hero to go out of sight again', 5, function() return not IsInSight(enemy) end)
        Put(enemy, Vector3.Create(beside.x, beside.y + 300))
        WaitFor('the hero to come back into sight', 5, function() return IsInSight(enemy) end)
        coroutine.yield()

        return Remember(enemy).unit ~= nil and Remember(enemy).unit ~= enemy.hero
    end)

    -- No Copy Can Use An Item, Not Even One That Takes No Time
    Use(enemy, place, 'Item_PushStaff', own)
    WaitFor('the team to know the hero', 5, function() return Remember(enemy).unit == enemy.hero end)
    ExpectNoFalseAlarm(enemy, name, start, start + cooldown + 5000)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainPredatorBot@5
function checks.Trace_Of_Several_Uses_Proves_None()
    -- Each Ability Of The First Can Bring This State To Its Target, And The Second Gets Its Own Whenever Somebody Hits It
    for heroName, stateName in pairs({ Hero_Ellonia = 'State_Ellonia_Ability3', Hero_Moraxus = 'State_Moraxus_Ability2_Buff' }) do
        local own, enemy = BeginDuelWith(heroName, 7)

        Testing.ApplyState(own.entityID, stateName, 1000)
        Testing.ApplyState(enemy.entityID, stateName, 1000)

        for _ = 1, 10 do
            coroutine.yield()

            for _, name in pairs(enemy.abilities) do
                Expect('whether ' .. name .. ' is ready after ' .. stateName, Remember(enemy).IsReady(name), true)
            end
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainPredatorBot@5
function checks.Second_Use_Is_Possible_And_Begins_No_New_Cooldown()
    -- At The First Level Of The Hero, The Team Knows The Level Of The Ability, And So Its Whole Cooldown
    local own, enemy = BeginDuelWith('Hero_Lodestone', 1)
    local name = enemy.abilities[0]
    local cooldown = object.knowledge.Read(name).cooldown[1]
    local start = Use(enemy, 0, name, own)
    local place = FindTruth(enemy)

    WaitUntil(start + 2000)
    Expect('whether the first cooldown still runs', enemy.GetRemaining(name) > 0, true)
    Expect('whether it can be used a second time', Remember(enemy).IsReady(name), true)

    Testing.OrderTool(enemy.entityID, 0, enemy.entityID, place.x, place.y)
    WaitFor(name .. ' to be used up', 5, function() return not Remember(enemy).IsReady(name) end)
    ExpectWithin('how long it was used up', WaitUntilReady(enemy, name, 60) - start, cooldown - longestDoubt, cooldown + 2 * stepLength)
    WaitFor(name .. ' to be over', 60, function() return enemy.GetRemaining(name) == 0 end)

    -- Whoever Only Sees The Second Use Cannot Know When The First One Was
    Testing.Refresh(enemy.entityID)
    LeaveAlone(own, enemy)
    start = Use(enemy, 0, name)
    WaitUntil(start + 1000)
    ComeBack(own, enemy)
    WaitUntil(start + 4000)
    Testing.OrderTool(enemy.entityID, 0, enemy.entityID, place.x, place.y)
    ExpectNoFalseAlarm(enemy, name, start, start + cooldown + 5000)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:midwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Map_Can_Change_The_Cooldowns_Of_Everybody()
    local _, enemy = BeginDuel(6, (FindWell(GetEnemyTeam()) + FindWell(object:GetTeam())) * 0.5)
    local name = 'Item_HealthPotion'

    Testing.GiveItem(enemy.entityID, name)

    local toolIndex = Give(enemy, name)
    local place = FindTruth(enemy)

    Testing.DamageEntity(enemy.entityID, 300)
    Testing.OrderTool(enemy.entityID, toolIndex, enemy.entityID, place.x, place.y)
    WaitUntil(HoN.GetGameTime() + 1000)

    local isOver = enemy.GetRemaining(name) == 0

    Echo(('Memory: a potion has %d ms of its cooldown left on this map'):format(enemy.GetRemaining(name)))
    Expect('whether it is ready as far as the team knows', Remember(enemy).IsReady(name), isOver)

    -- Only Its Own Heroes Can Tell A Team What Holds For Everybody, So It Has To Wait Until It Has Any
    local GetHeroes = HoN.GetHeroes

    Replace(HoN, 'GetHeroes', function(team) return team == GetEnemyTeam() and GetHeroes(team) or {} end)
    RaiseTo(enemy, 7)
    WaitUntil(HoN.GetGameTime() + 2000)
    Expect('whether it is ready as far as the team knows while it has no heroes', Remember(enemy).IsReady(name), isOver)
end

function checks.Ability_That_The_Hero_Is_Too_Low_For_Is_Not_Ready()
    -- Only While The Hero Is High Enough For All Its Abilities Can The Team Say Whether It Has Forgotten What Earlier Checks Did With Them
    BeginDuel(6)

    local _, enemy = BeginDuel(5)

    Expect('whether the last ability is ready at the fifth level', Remember(enemy).IsReady('Ability_Frosty4'), false)
    Expect('whether the first one is', Remember(enemy).IsReady('Ability_Frosty1'), true)
    RaiseTo(enemy, 6)
    coroutine.yield()
    Expect('whether the last ability is ready at the sixth level', Remember(enemy).IsReady('Ability_Frosty4'), true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainFlintBeastwoodBot@5 bots2:BrainFlintBeastwoodBot@5
function checks.Nobody_Is_Blamed_For_What_Somebody_Else_Did()
    local own, enemy = BeginDuel(7)

    -- Both Teams Have The Same Hero Here
    for slot, name in pairs(own.abilities) do
        Testing.Refresh(own.entityID)
        Testing.Refresh(enemy.entityID)
        Use(own, slot, name, enemy)

        for _ = 1, 40 do
            coroutine.yield()
            Expect('whether ' .. name .. ' of the enemy is ready', Remember(enemy).IsReady(name), true)
        end
    end

    -- Many Abilities Of Many Heroes Stun In The Same Way
    Testing.ApplyState(own.entityID, 'State_Stunned', 1000)
    Testing.ApplyState(own.entityID, 'State_Stunned_Static', 1000)

    for _ = 1, 10 do
        coroutine.yield()

        for _, name in pairs(enemy.abilities) do
            Expect('whether ' .. name .. ' is ready after a stun', Remember(enemy).IsReady(name), true)
        end
    end
end

-- Lets The Memory Ask The Heroes That "HoN.GetHeroes" Returns Only For What The Scoreboard Shows, Since Any Other Answer Would Tell The True One From Its Copies, And Notes Whatever Else It Asks For
local function WatchQuestions(questions)
    local memory = HoN.GetTeamBotBrain().memory
    local GetHeroes = HoN.GetHeroes
    local isPublic = { GetTypeName = true, GetLevel = true, IsAlive = true, GetRemainingRespawnTime = true }

    local function Disguise(hero)
        return setmetatable({}, {
            __index = function(_, name)
                if not isPublic[name] then
                    questions[name] = true
                end

                return function(_, ...) return hero[name](hero, ...) end
            end
        })
    end

    for _, name in ipairs({ 'Update', 'UpdateUses' }) do
        local Look = memory[name]

        Replace(memory, name, function()
            HoN.GetHeroes = function(team)
                local disguised = {}

                for uniqueID, hero in pairs(GetHeroes(team)) do
                    disguised[uniqueID] = team == GetEnemyTeam() and Disguise(hero) or hero
                end

                return disguised
            end

            local succeeded, message = pcall(Look)

            HoN.GetHeroes = GetHeroes

            if not succeeded then
                questions[message] = true
            end
        end)
    end
end

function checks.Memory_Learns_Nothing_From_The_Fog()
    local own, enemy = BeginDuel(6)
    local seen, questions = {}, {}

    Testing.DamageEntity(enemy.entityID, 50)
    WaitUntil(HoN.GetGameTime() + 1000)
    WatchQuestions(questions)
    LeaveAlone(own, enemy)

    for _, field in ipairs({ 'time', 'health', 'mana' }) do
        seen[field] = Remember(enemy)[field]
    end

    seen.items = table.concat(Remember(enemy).items, ' ')

    local function ExpectNothingNew(what)
        coroutine.yield()

        local memory = Remember(enemy)

        Expect('whether the enemy is in sight after ' .. what, IsInSight(enemy), false)
        ExpectWithin('how far from where it was seen it is remembered after ' .. what, Vector3.Distance2D(memory.position, beside), 0, rounding)

        for _, field in ipairs({ 'time', 'health', 'mana' }) do
            Expect('its ' .. field .. ' after ' .. what, memory[field], seen[field])
        end

        Expect('its items after ' .. what, table.concat(memory.items, ' '), seen.items)

        for _, name in pairs(enemy.abilities) do
            Expect('whether ' .. name .. ' is ready after ' .. what, memory.IsReady(name), true)
        end

        Expect('whether it can have come somewhere after ' .. what, memory.GetReach(HoN.GetGameTime()) > 0, true)
        Expect('what the memory asked for beyond the scoreboard after ' .. what, next(questions), nil)
    end

    for slot, name in pairs(enemy.abilities) do
        -- Something On Which It Can Use What Needs A Target, And Which Shows Nobody What It Sees
        local creepID = Testing.SpawnUnit('Neutral_AntloreKing', -1, HoN.GetNeutralTeam(), beside.x + 200, beside.y)

        Testing.Stun(creepID, 60000)
        Testing.Refresh(enemy.entityID)
        Use(enemy, slot, name, { entityID = creepID })

        for _ = 1, 20 do
            ExpectNothingNew('the use of ' .. name)
        end

        Testing.KillNeutrals()
    end

    local place = Give(enemy, 'Item_Immunity')

    ExpectNothingNew('it bought something')
    Use(enemy, place, 'Item_Immunity')
    ExpectNothingNew('it used an item')
    Expect('whether the item is ready that nobody has seen', Remember(enemy).IsReady('Item_Immunity'), true)

    Testing.DamageEntity(enemy.entityID, 50)
    ExpectNothingNew('it was hurt')

    Testing.OrderMove(enemy.entityID, farther.x, farther.y, true)
    WaitFor('the enemy to walk away', 20, function() return Vector3.Distance2D(FindTruth(enemy), beside) > 500 end)
    ExpectNothingNew('it walked')

    -- The Scoreboard Shows Everybody The Levels And The Deaths Of All Heroes
    RaiseTo(enemy, 9)
    ExpectNothingNew('it rose')
    Expect('its level', Remember(enemy).level, 9)

    Testing.Kill(enemy.entityID)
    coroutine.yield()
    coroutine.yield()
    ExpectWithin('how far from its well it is remembered after its death', Vector3.Distance2D(Remember(enemy).position, FindWell(enemy.team)), 0, rounding)
    Expect('what the memory asked for beyond the scoreboard', next(questions), nil)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:midwars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Dead_Enemy_Comes_Back_At_Its_Well()
    local well = FindWell(GetEnemyTeam())

    -- Between The Wells, The Ground Is Open On Every Map
    local own, enemy = BeginDuel(6, (well + FindWell(object:GetTeam())) * 0.5)
    local _, information = FindTruth(enemy)
    local maxHealth = information.health.maxHealth

    Testing.DamageEntity(enemy.entityID, 100)
    coroutine.yield()
    Testing.Kill(enemy.entityID)
    LeaveAlone(own, enemy)
    WaitUntil(HoN.GetGameTime() + 5000)

    local forecastTime = Remember(enemy).time

    Expect('whether the enemy is alive', enemy.hero:IsAlive(), false)
    ExpectWithin('how far from its well it is remembered', Vector3.Distance2D(Remember(enemy).position, well), 0, rounding)
    Expect('how far it can have come while it is dead', Remember(enemy).GetReach(HoN.GetGameTime()), 0)

    -- The Game Shows A Hero To Everybody In The Moment Of Its Return, But What It Bought Meanwhile Is Nothing That A Player Could Know
    local items = table.concat(Remember(enemy).items, ' ')

    Testing.GiveItem(enemy.entityID, 'Item_PostHaste')
    Expect('whether it can have come somewhere after its return', Remember(enemy).GetReach(forecastTime + 1000) > 0, true)
    WaitFor('the enemy to be back', 200, function() return enemy.hero:IsAlive() end)

    Echo(('Memory: the enemy was back %d ms after the team had expected it'):format(HoN.GetGameTime() - forecastTime))
    ExpectWithin('when it is back', HoN.GetGameTime(), forecastTime, forecastTime + 2 * stepLength)
    coroutine.yield()
    Expect('the items with which it is back', table.concat(Remember(enemy).items, ' '), items)

    -- On Some Maps, It Can Have Risen In The Meantime
    ExpectWithin('the health with which it is back', Remember(enemy).health, maxHealth - rounding, maxHealth + rounding)
    WaitUntil(forecastTime + 3000)
    ExpectWithin('how far it can have come in three seconds', Remember(enemy).GetReach(HoN.GetGameTime()), Vector3.Distance2D(FindTruth(enemy), well), 1500)

    -- Somebody Who Is Bought Back Returns Earlier Than Anybody Could Know
    Testing.Kill(enemy.entityID)
    WaitUntil(HoN.GetGameTime() + 5000)
    Expect('whether it is expected later', Remember(enemy).time > HoN.GetGameTime(), true)
    Testing.RespawnHero(enemy.entityID)

    local time = HoN.GetGameTime()

    WaitUntil(time + 1000)
    ExpectWithin('since when it can have come somewhere after it was bought back', Remember(enemy).time, time, time + 2 * stepLength)
end

function checks.Enemy_Begins_At_Its_Well()
    local own, enemy = BeginDuel()

    LeaveAlone(own, enemy)
    ReloadScripts()

    local memory = WaitFor('the new brain to remember the enemy', 30, function() return Remember(enemy) end)
    local well = FindWell(enemy.team)

    ExpectWithin('how far from its well it is remembered', Vector3.Distance2D(memory.position, well), 0, rounding)
    ExpectWithin('how far it really is from there', Vector3.Distance2D(FindTruth(enemy), well), rounding, memory.GetReach(HoN.GetGameTime()))
end

-- Match: map:devowars mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Enemy_Can_Come_Back_Anywhere_On_A_Map_Without_Wells()
    ClearMap()

    local enemy = TakeOver(GetEnemyTeam())

    Expect('whether there is a well', FindWell(enemy.team), nil)
    Testing.Kill(enemy.entityID)
    coroutine.yield()
    coroutine.yield()

    local memory = Remember(enemy)

    Expect('how far it can have come while it is dead', memory.GetReach(memory.time), 0)
    Expect('how far it can have come after its return', memory.GetReach(memory.time + 1), math.huge)
end

function checks.Copy_Of_A_Hero_Does_Not_Pull_The_Memory_Away()
    local own, enemy = BeginDuel(6)
    local place = Give(enemy, 'Item_ManaBurn2')
    local copies = MakeCopies(enemy, place)

    local function GetDistanceFromCopies()
        local position = Remember(enemy).position

        return math.min(Vector3.Distance2D(position, copies[1]:GetPosition()), Vector3.Distance2D(position, copies[2]:GetPosition()))
    end

    -- Nobody Sees The Hero For A While, So That The Team Can Only Take One Of The Copies For It
    Testing.SetPosition(enemy.entityID, farther.x + 2000, farther.y)
    WaitFor('the hero to go out of sight', 5, function() return not IsInSight(enemy) end)
    coroutine.yield()
    ExpectWithin('how far from the copies the hero is remembered', GetDistanceFromCopies(), 0, rounding)

    -- It Comes Back Beside Them, And All Of Them Walk In Different Directions
    Put(enemy, Vector3.Create(beside.x, beside.y + 300))
    WaitFor('the hero to come back into sight', 5, function() return IsInSight(enemy) end)
    enemy.Run(function()
        enemy.bot:OrderPosition(enemy.hero, 'Move', Vector3.Create(beside.x, beside.y + 700))
        enemy.bot:OrderPosition(copies[1], 'Move', Vector3.Create(beside.x + 400, beside.y - 200))
        enemy.bot:OrderPosition(copies[2], 'Move', Vector3.Create(beside.x - 100, beside.y - 600))
    end)

    -- Any Of The Three Can Be The Hero Now, But The Team Stays With The One That It Takes For It
    local former = Remember(enemy).position

    for _ = 1, 40 do
        coroutine.yield()

        local position = Remember(enemy).position

        ExpectWithin('how far the memory jumps between two frames', Vector3.Distance2D(position, former), 0, 60)
        former = position
    end

    ExpectWithin('how far from the nearest of the three the hero is remembered', math.min(GetDistanceFromCopies(), Vector3.Distance2D(Remember(enemy).position, FindTruth(enemy))), 0, rounding)

    -- No Copy Can Use An Ability, So That Everybody Knows The Hero From Now On
    Testing.Refresh(enemy.entityID)
    Use(enemy, 0, enemy.abilities[0], own)
    coroutine.yield()
    ExpectWithin('how far from the hero it is remembered once it has used an ability', Vector3.Distance2D(Remember(enemy).position, FindTruth(enemy)), 0, rounding)

    local last

    Testing.SetPosition(enemy.entityID, farther.x + 2000, farther.y)
    WaitFor('the hero to go out of sight again', 5, function()
        last = IsInSight(enemy) and FindTruth(enemy) or last

        return not IsInSight(enemy)
    end)
    coroutine.yield()
    Expect('whether a copy is still in sight', (copies[1]:GetPosition() or copies[2]:GetPosition()) ~= nil, true)
    ExpectWithin('how far from where it was seen the hero is remembered', Vector3.Distance2D(Remember(enemy).position, last), 0, rounding)

    -- The Scoreboard Tells That The Hero Died, Although Somebody Is Still There Whom Nobody Knows For A Copy
    WaitFor('the copies to be over', 60, function() return copies[1]:GetPosition() == nil and copies[2]:GetPosition() == nil end)
    ComeBack(own, enemy)
    Testing.Refresh(enemy.entityID)
    copies = MakeCopies(enemy, place)
    coroutine.yield()
    Testing.Kill(enemy.entityID)
    coroutine.yield()
    coroutine.yield()
    ExpectWithin('how far from its well it is remembered after its death', Vector3.Distance2D(Remember(enemy).position, FindWell(enemy.team)), 0, rounding)
end

function checks.Shuffle_In_Sight_Leaves_The_Team_Guessing()
    local own, enemy = BeginDuel(6)
    local place = Give(enemy, 'Item_ManaBurn2')
    local rounds, rightCount = 20, 0

    -- Whoever Goes By The Order Of The Units Is Right Each Time
    PutHeroFirst(enemy)

    for round = 1, rounds do
        Testing.Refresh(enemy.entityID)
        ComeBack(own, enemy)
        Expect('whether the team follows the hero before round ' .. round, Remember(enemy).unit == enemy.hero, true)

        -- The Item Puts The Hero And Its Copies In Random Places, Where They Look Alike
        MakeCopies(enemy, place)
        coroutine.yield()
        rightCount = rightCount + (Remember(enemy).unit == enemy.hero and 1 or 0)
        DeleteCopies(enemy)
    end

    ExpectWithin('how often the team took the right one of three for the hero', rightCount, 1, rounds - 1)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5
function checks.Known_Copy_That_Comes_Back_Is_Not_Taken_For_The_Hero()
    local own, enemy = BeginDuel(6)

    MakeCopies(enemy, Give(enemy, 'Item_ManaBurn2'))

    local copyID = FindCopies(enemy)[1]

    -- No Copy Can Use An Ability, So That Everybody Knows The Hero From Now On, And Nobody Loses Sight Of It
    Testing.Refresh(enemy.entityID)
    Use(enemy, 0, enemy.abilities[0], own)
    coroutine.yield()

    for round = 1, 10 do
        PutCopies(enemy, { copyID }, Vector3.Create(farther.x + 2000, farther.y), 2)
        PutCopies(enemy, { copyID }, Vector3.Create(beside.x + 700, beside.y), 3)
        Expect('whether the hero is in sight in round ' .. round, IsInSight(enemy), true)
        Expect('whether the team still follows it in round ' .. round, Remember(enemy).unit == enemy.hero, true)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5
function checks.Known_Hero_That_Hides_Leaves_Nobody_Else_To_Follow()
    local own, enemy = BeginDuel(6)
    local place = Give(enemy, 'Item_ManaBurn2')
    local outOfSight = Vector3.Create(farther.x + 2000, farther.y)

    for round = 1, 6 do
        Testing.Refresh(own.entityID)
        Testing.Refresh(enemy.entityID)
        ComeBack(own, enemy)
        MakeCopies(enemy, place)

        local copyIDs = FindCopies(enemy)

        -- It Gives Itself Away Beside Its Copies, Or Alone Before They Come Into Sight
        PutCopies(enemy, copyIDs, round % 2 == 0 and Vector3.Create(beside.x + 700, beside.y) or outOfSight, round % 2 == 0 and 3 or 1)
        Use(enemy, 0, enemy.abilities[0], own)
        coroutine.yield()
        PutCopies(enemy, copyIDs, outOfSight, 1)
        WaitFor('the use to be over', 5, function() return enemy.hero:GetActionState() ~= 'Casting' end)
        coroutine.yield()
        PutCopies(enemy, copyIDs, Vector3.Create(beside.x + 700, beside.y), 3)
        Expect('whether the team follows the hero in round ' .. round, Remember(enemy).unit == enemy.hero, true)

        local last = FindTruth(enemy)

        Testing.ApplyState(enemy.entityID, 'State_Pet_Stealth', 60000)
        WaitFor('the hero to hide', 5, function() return not IsInSight(enemy) end)
        coroutine.yield()
        Expect('whether the team takes a copy for the hero in round ' .. round, Remember(enemy).unit ~= nil, false)
        ExpectWithin('how far from where it hid the hero is remembered in round ' .. round, Vector3.Distance2D(Remember(enemy).position, last), 0, rounding)

        -- Whoever Comes Into Sight Later Can Be The Hero Again, Because Nobody Has Watched It
        PutCopies(enemy, copyIDs, outOfSight, 0)
        PutCopies(enemy, copyIDs, Vector3.Create(beside.x + 700, beside.y), 2)
        Expect('whether the team takes one of them for the hero in round ' .. round, Remember(enemy).unit ~= nil, true)
        DeleteCopies(enemy)
        Testing.ClearStates(enemy.entityID)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainPredatorBot@5
function checks.Copy_That_Can_Act_Does_Not_Pass_For_The_Hero()
    local own, enemy = BeginDuelWith('Hero_Circe', 6)

    for round = 1, 3 do
        Testing.Refresh(own.entityID)
        Testing.Refresh(enemy.entityID)
        ComeBack(own, enemy)

        -- The Hero Hides, And Its Copy Goes On With What It Was About To Do
        local place = FindTruth(own)

        Testing.OrderTool(enemy.entityID, 2, enemy.entityID, beside.x, beside.y)
        Testing.OrderTool(enemy.entityID, 0, own.entityID, place.x, place.y)

        local copy = WaitFor('a copy that acts', 5, function()
            local unit = Remember(enemy).unit

            return unit ~= nil and unit ~= enemy.hero and unit:GetActionState() == 'Casting' and unit
        end)

        Testing.ApplyState(enemy.entityID, 'State_Pet_Stealth', 60000)
        coroutine.yield()
        Testing.SetPosition(enemy.entityID, beside.x + 700, beside.y)
        WaitUntil(HoN.GetGameTime() + 1500)
        Expect('whether the copy is still in sight in round ' .. round, copy:GetPosition() ~= nil, true)
        Testing.ClearStates(enemy.entityID)
        WaitFor('the hero to come into sight', 5, function() return IsInSight(enemy) end)
        WaitUntil(HoN.GetGameTime() + 200)
        DeleteCopies(enemy)
        coroutine.yield()
        Expect('whether the team follows the hero once the copy is gone in round ' .. round, Remember(enemy).unit == enemy.hero, true)
    end
end

-- Gives The Second Bot Of The Enemy Another Hero That Knows One Of Its Abilities, And Waits Until The Team Has Read What It Can Do
local function BringAnother(enemy, heroName, slot)
    ReplaceHero(GetBots(enemy.team)[2], heroName)

    local other = TakeOver(enemy.team, 2)

    RaiseTo(other, 6)
    other.Run(function() other.hero:GetAbility(slot):LevelUp() end)
    WaitFor('the team to know of ' .. heroName, 5, function() return Remember(other) end)

    for _, name in ipairs(Remember(other).abilities) do
        WaitFor(name .. ' to be read', 60, function() return HoN.GetTeamBotBrain().knowledge.IsRead(name) end)
    end

    return other
end

-- Gives The Second Bot Of The Enemy A Hero That Can Turn Into One Of The Own Team
local function AddImitator(enemy)
    return BringAnother(enemy, 'Hero_Circe', 3)
end

-- Has It Turn Into The Own Hero In The Arena, And Returns The Number By Which "Testing" Knows The Copy
local function Imitate(imitator, own)
    local isFormer = {}

    for _, entityID in ipairs(FindCopies(own)) do
        isFormer[entityID] = true
    end

    Testing.Refresh(own.entityID)
    Testing.Refresh(imitator.entityID)
    Put(imitator, beside)
    Put(own, arena)
    Use(imitator, 3, 'Ability_Circe4', own)

    local copyID = WaitFor('the copy', 5, function()
        for _, entityID in ipairs(FindCopies(own)) do
            if not isFormer[entityID] then
                return entityID
            end
        end
    end)

    Testing.ClearStates(own.entityID)

    return copyID
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainPredatorBot@5
function checks.Copy_Of_An_Own_Hero_Does_Not_Pass_For_The_Same_Hero_Of_The_Enemy()
    local own, enemy = BeginDuel(6)
    local imitator = AddImitator(enemy)

    for round = 1, 3 do
        -- The Enemy's Hero Of The Same Name Is Nowhere In Sight
        Put(enemy, FindWell(enemy.team))
        LeaveAlone(own, enemy)

        local copyID = Imitate(imitator, own)
        local copy = WaitFor('the team to follow the copy', 5, function() return Remember(enemy).unit end)
        local place = FindTruth(own)

        Testing.OrderTool(copyID, 0, own.entityID, place.x, place.y)
        WaitFor('the copy to act', 5, function() return copy:GetActionState() == 'Casting' end)
        coroutine.yield()
        Expect('whether the copy passes for the hero in round ' .. round, Remember(enemy).isKnown, false)

        PutCopies(enemy, {}, beside, 1)
        Put(enemy, Vector3.Create(arena.x - 700, arena.y))
        PutCopies(enemy, {}, beside, 2)
        Testing.Delete(copyID)
        coroutine.yield()
        coroutine.yield()
        Expect('whether the hero is in sight in round ' .. round, IsInSight(enemy), true)
        Expect('whether the team follows the hero once the copy is gone in round ' .. round, Remember(enemy).unit == enemy.hero, true)
    end
end

-- Watches For Some Seconds That Something Of An Enemy Stays Ready, And That What Somebody Else Has Used Reaches Its Target In This Time
local function ExpectNoCharge(what, enemy, typeName, target, stateName)
    local isHit = false

    stateName = stateName or FindState(object.knowledge.Read(typeName))

    for _ = 1, 4000 / stepLength do
        coroutine.yield()
        isHit = isHit or target.hero:HasState(stateName)
        Expect('whether ' .. typeName .. ' of the enemy that did not use it is ready ' .. what, Remember(enemy).IsReady(typeName), true)
    end

    Expect('whether ' .. typeName .. ' was used ' .. what, isHit, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5|BrainMagmusBot@5
function checks.What_A_Copy_Of_An_Own_Hero_Uses_Is_Not_Charged_To_The_Same_Hero_Of_The_Enemy()
    local own, enemy = BeginDuel(6)
    local itemName = 'Item_Silence'

    Give(enemy, itemName)

    -- It Counts As Long As Nobody Is There Who Can Make A Copy
    Use(enemy, 0, enemy.abilities[0], own)
    WaitFor('the ability to be used up', 2, function() return not Remember(enemy).IsReady(enemy.abilities[0]) end)

    -- The Copy Carries What The Own Hero Does, And The Item Has No Cast Time
    local tools = { { place = PutIntoBackpack(own, itemName), name = itemName }, { place = 0, name = enemy.abilities[0] } }
    local imitator = AddImitator(enemy)

    for round = 1, 2 do
        for _, tool in ipairs(tools) do
            Put(enemy, Vector3.Create(arena.x - 700, arena.y))

            local copyID = Imitate(imitator, own)
            local place = FindTruth(own)

            Expect('whether the team follows the hero in round ' .. round, Remember(enemy).unit == enemy.hero, true)
            Testing.OrderTool(copyID, tool.place, own.entityID, place.x, place.y)
            ExpectNoCharge('in round ' .. round, enemy, tool.name, own)
            Testing.Delete(copyID)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5|BrainMagmusBot@5
function checks.Item_That_A_Copy_Of_An_Own_Hero_Can_Have_Used_Is_Charged_To_Nobody()
    local own, enemy = BeginDuel(6)
    local itemName = 'Item_Silence'

    Give(enemy, itemName)

    -- The Copy Has What Our Own Hero Carries, And No Enemy Shows That
    local place = PutIntoBackpack(own, itemName)
    local imitator = AddImitator(enemy)

    for round = 1, 2 do
        Put(enemy, Vector3.Create(arena.x - 700, arena.y))

        local copyID = Imitate(imitator, own)
        local truth = FindTruth(own)

        Testing.OrderTool(copyID, place, own.entityID, truth.x, truth.y)
        ExpectNoCharge('in round ' .. round, enemy, itemName, own)
        Testing.Delete(copyID)
    end
end

-- Brings The Second Enemy Beside The First One With Nothing In Its Backpack
local function JoinDuel(enemy)
    local other = TakeOver(enemy.team, 2)

    Revive(other)
    EmptyBackpack(other)
    Testing.ClearStates(other.entityID)
    Testing.Refresh(other.entityID)
    Put(other, Vector3.Create(beside.x, beside.y + 250))
    WaitFor('the other enemy to come into sight', 5, function() return IsInSight(other) end)
    WaitUntil(HoN.GetGameTime() + 2000)

    return other
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5|BrainMagmusBot@5
function checks.Item_That_A_Summoned_Unit_Can_Have_Used_Is_Charged_To_Nobody()
    local own, enemy = BeginDuel(6)
    local memory, knowledge = HoN.GetTeamBotBrain().memory, HoN.GetTeamBotBrain().knowledge
    local itemName, Read = 'Item_DustOfRevelation', knowledge.Read

    JoinDuel(enemy)

    -- It Counts As Long As Nobody Has Such A Unit
    Use(enemy, Give(enemy, itemName), itemName)
    WaitFor('the item to be used up', 2, function() return not Remember(enemy).IsReady(itemName) end)
    LeaveAlone(own, enemy)
    WaitUntilReady(enemy, itemName, 60)
    ComeBack(own, enemy)

    for unitName, isCarrier in pairs({ Pet_NecroMelee = false, Pet_Yogi_Ability1 = true }) do
        Replace(knowledge, 'Read', function(typeName, keys)
            return typeName == enemy.abilities[0] and { effects = { { kind = 'summon', unit = unitName } } } or Read(typeName, keys)
        end)
        Expect('whether ' .. unitName .. ' can use items', memory.HasOtherCarriers(), isCarrier)
    end

    Replace(knowledge, 'Read', Read)

    local keeper = BringAnother(enemy, 'Hero_Yogi', 0)
    local truth = FindTruth(own)

    Put(keeper, Vector3.Create(beside.x, beside.y + 250))
    WaitFor('the other enemy to come into sight', 5, function() return IsInSight(keeper) end)
    Testing.OrderTool(keeper.entityID, 0, keeper.entityID, beside.x, beside.y)

    local entityID = WaitFor('the summoned unit', 10, function() return FindUnits('Pet_Yogi_Ability1')[1] end)

    Testing.SetPosition(entityID, beside.x, beside.y)
    Testing.GiveItem(entityID, itemName)
    WaitUntil(HoN.GetGameTime() + 2000)
    Expect('whether every hero is in sight', IsInSight(enemy) and IsInSight(keeper), true)
    Testing.OrderTool(entityID, firstBackpackPlace, own.entityID, truth.x, truth.y)
    ExpectNoCharge('by the summoned unit', enemy, itemName, own)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5|BrainPredatorBot@5
function checks.Item_That_Is_Gone_With_Its_Use_Is_Not_Charged_To_Another_Enemy()
    local own, enemy = BeginDuel(6)
    local other = JoinDuel(enemy)
    local itemName = 'Item_HealthPotion'

    Give(enemy, itemName)

    local place = PutIntoBackpack(other, itemName)
    local truth = FindTruth(other)

    WaitUntil(HoN.GetGameTime() + 2000)
    Testing.DamageEntity(other.entityID, 100)
    Testing.OrderTool(other.entityID, place, other.entityID, truth.x, truth.y)
    ExpectNoCharge('by the other one', enemy, itemName, other, 'State_HealthPotion')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5|BrainPredatorBot@5
function checks.Item_That_An_Enemy_In_Sight_Has_Just_Got_Is_Charged_To_Nobody()
    local own, enemy = BeginDuel(6)
    local other = JoinDuel(enemy)
    local itemName = 'Item_Silence'

    Give(enemy, itemName)

    -- The Team Sees What The Other One Has, But Has Not Read Yet What It Becomes In Its Hands
    local knowledge = HoN.GetTeamBotBrain().knowledge
    local IsRead = knowledge.IsRead

    Replace(knowledge, 'IsRead', function(typeName, modifiers)
        return (typeName ~= itemName or modifiers == nil) and IsRead(typeName, modifiers)
    end)

    local place = PutIntoBackpack(other, itemName)
    local truth = FindTruth(own)

    WaitUntil(HoN.GetGameTime() + 2000)
    Testing.OrderTool(other.entityID, place, own.entityID, truth.x, truth.y)
    ExpectNoCharge('before it was read', enemy, itemName, own)
    Replace(knowledge, 'IsRead', IsRead)

    -- It Uses The Item In The Frame After It Has Got It
    other = JoinDuel(enemy)
    Testing.ClearStates(own.entityID)
    Testing.Refresh(own.entityID)
    place = PutIntoBackpack(other, itemName)
    Testing.OrderTool(other.entityID, place, own.entityID, truth.x, truth.y)
    ExpectNoCharge('after the other one has got it', enemy, itemName, own)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5|BrainPredatorBot@5
function checks.Item_That_Somebody_Out_Of_Sight_Can_Have_Is_Charged_To_Nobody()
    local own, enemy = BeginDuel(6)
    local other = JoinDuel(enemy)
    local itemName, shotName, selfName = 'Item_Silence', 'Item_SandScepter', 'Item_Immunity'
    local place, shotPlace, selfPlace = Give(enemy, itemName), Give(enemy, shotName), Give(enemy, selfName)

    local function ExpectCharge(what, toolPlace, typeName, target)
        Testing.Refresh(own.entityID)
        Testing.Refresh(enemy.entityID)

        -- As Long As The State Of An Earlier Use Is There, Nobody Notices Another One
        Testing.ClearStates(own.entityID)
        WaitUntil(HoN.GetGameTime() + 2 * lookInterval)
        Use(enemy, toolPlace, typeName, target)
        WaitFor(typeName .. ' to be used up ' .. what, 2, function() return not Remember(enemy).IsReady(typeName) end)
    end

    ExpectCharge('while everybody is in sight', place, itemName, own)

    -- The Own Hero Would Not Outlive The Attacks Of Both
    LeaveAlone(own, enemy)
    WaitUntilReady(enemy, itemName, 200)
    ComeBack(own, enemy)

    -- The Other One Hides, And Nobody Has Seen The Item On It
    Testing.ApplyState(other.entityID, 'State_Pet_Stealth', 600000)
    WaitFor('the other enemy to hide', 5, function() return not IsInSight(other) end)

    local otherPlace = PutIntoBackpack(other, itemName)

    Testing.ClearStates(own.entityID)
    Testing.Refresh(own.entityID)
    Use(other, otherPlace, itemName, own)
    ExpectNoCharge('while the other one is out of sight', enemy, itemName, own)

    -- What Names Its User Is Charged To It All The Same
    ExpectCharge('by its projectile', shotPlace, shotName, own)
    ExpectCharge('by its state on the hero itself', selfPlace, selfName)

    -- So Is An Ability, Which Nobody Else Can Have, Even If Nobody Is In Sight
    Testing.ApplyState(enemy.entityID, 'State_Pet_Stealth', 600000)
    WaitFor('the enemy to hide', 5, function() return not IsInSight(enemy) end)
    ExpectCharge('as an ability', 0, enemy.abilities[0], own)
    Testing.ClearStates(enemy.entityID)

    -- It Dies Right After The Use, While Its State Still Lasts
    Testing.ClearStates(own.entityID)
    Testing.Refresh(own.entityID)
    Testing.Refresh(other.entityID)
    Use(other, otherPlace, itemName, own)
    Testing.Kill(other.entityID)
    ExpectNoCharge('although the other one is dead by then', enemy, itemName, own)

    -- Whoever Was Dead All The Time Has Used Nothing
    ExpectCharge('while the other one is dead', place, itemName, own)

    -- Then Nobody Else Is Left, Even If Nobody Sees It Using The Item
    LeaveAlone(own, enemy)
    WaitUntilReady(enemy, itemName, 200)
    ComeBack(own, enemy)
    Revive(other)
    Testing.Kill(other.entityID)
    Testing.ApplyState(enemy.entityID, 'State_Pet_Stealth', 600000)
    WaitFor('the enemy to hide', 5, function() return not IsInSight(enemy) end)
    ExpectCharge('out of sight', place, itemName, own)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5|BrainPredatorBot@5
function checks.State_On_All_Own_Heroes_Is_Not_Taken_For_A_Rule_Of_The_Match()
    local own, enemy = BeginDuel(7)
    local other = JoinDuel(enemy)
    local itemName, state = 'Item_UltorsHeavyPlate', 'State_UltorsHeavyPlate'

    Give(enemy, itemName)

    -- For A While, This Item Does Nothing For A Hero That It Has Helped Before
    Use(own, Give(own, itemName), itemName)
    WaitUntil(HoN.GetGameTime() + 2 * stepLength)
    Expect('whether the only own hero has the modifier', own.hero:GetAbility(0):HasModifierKey('item_ultors_Cooldown'), true)

    local place = PutIntoBackpack(other, itemName)
    local truth = FindTruth(other)

    WaitUntil(HoN.GetGameTime() + 2000)
    Testing.OrderTool(other.entityID, place, other.entityID, truth.x, truth.y)
    ExpectNoCharge('by the other one', enemy, itemName, other, state)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainPredatorBot@5
function checks.Item_Of_All_Own_Heroes_Is_Not_Taken_For_A_Rule_Of_The_Match()
    local own, enemy = BeginDuelWith('Hero_Tundra', 1)
    local name = enemy.abilities[0]

    -- With This Item, The Cooldown Of The Enemy Would Be Much Shorter, And The Team Works That Out Again At Another Level
    PutIntoBackpack(own, 'Item_Intelligence7')
    Expect('whether the only own hero has the modifier', own.hero:GetAbility(0):HasModifierKey('ult_boost'), true)
    RaiseTo(enemy, 2)
    WaitUntil(HoN.GetGameTime() + 3000)

    local start = Use(enemy, 0, name, own)
    local cooldown = enemy.GetRemaining(name)

    WaitFor(name .. ' to be used up', 5, function() return not Remember(enemy).IsReady(name) end)
    ExpectWithin('how long it was used up', WaitUntilReady(enemy, name, 60) - start, cooldown - longestDoubt, cooldown + 2 * stepLength)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainPredatorBot@5
function checks.Hero_That_Copies_Only_Others_Gives_Itself_Away()
    local own, enemy = BeginDuelWith('Hero_Deadlift', 6)

    Use(enemy, 0, enemy.abilities[0], own)
    coroutine.yield()
    Expect('whether the hero gives itself away', Remember(enemy).isKnown, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5|BrainPredatorBot@5
function checks.Hero_Gives_Itself_Away_Only_If_No_Copy_Can_Act()
    local own, enemy = BeginDuel(6)
    local knowledge = HoN.GetTeamBotBrain().knowledge
    local IsRead, Read = knowledge.IsRead, knowledge.Read
    local allyAbility = HoN.GetTeamBotBrain().memory.GetEnemy('Hero_Predator').abilities[1]

    Give(enemy, 'Item_ManaBurn2')

    local function IsKnownAfterUse()
        LeaveAlone(own, enemy)
        ComeBack(own, enemy)
        Testing.Refresh(own.entityID)
        Testing.Refresh(enemy.entityID)
        Expect('whether the hero is known before it uses anything', Remember(enemy).isKnown, false)
        Use(enemy, 0, enemy.abilities[0], own)
        coroutine.yield()

        return Remember(enemy).isKnown
    end

    Expect('whether a hero without such copies gives itself away', IsKnownAfterUse(), true)

    Testing.Kill(enemy.entityID)
    coroutine.yield()
    coroutine.yield()
    Expect('whether it is known when it is dead', Remember(enemy).isKnown, false)

    for _, name in ipairs({ enemy.abilities[0], allyAbility }) do
        Replace(knowledge, 'IsRead', function(typeName, keys)
            return typeName ~= name and IsRead(typeName, keys)
        end)
        Expect('whether it gives itself away as long as ' .. name .. ' was not read', IsKnownAfterUse(), false)
    end

    Replace(knowledge, 'IsRead', IsRead)

    for _, case in ipairs({
        { name = 'Item_ManaBurn2', copyOf = 'self', isKnown = false },
        { name = 'Item_ManaBurn2', copyOf = nil, isKnown = false },
        { name = 'Item_ManaBurn2', copyOf = 'any', isKnown = false },
        { name = 'Item_ManaBurn2', copyOf = 'unit', isKnown = true },
        -- The Own Team Has No Such Hero
        { name = 'Item_ManaBurn2', copyOf = 'enemy', isKnown = true },
        { name = allyAbility, copyOf = 'enemy', isKnown = true },
        { name = allyAbility, copyOf = 'self', isKnown = true },
        { name = allyAbility, copyOf = 'ally', isKnown = false },
        -- Whoever Looks Like A Dead Hero Is Known To Be A Copy
        { name = allyAbility, copyOf = 'ally', trigger = 'death', isKnown = true }
    }) do
        Replace(knowledge, 'Read', function(typeName, keys)
            return typeName == case.name and { effects = { { isIllusion = true, canAct = true, copyOf = case.copyOf, trigger = case.trigger } }, shortens = {}, modifiers = {}, projectiles = {}, areas = {}, unread = {}, levels = 1 } or Read(typeName, keys)
        end)
        Expect('whether it gives itself away if ' .. case.name .. ' makes copies of "' .. tostring(case.copyOf) .. '" that can act' .. (case.trigger and ' at a death' or ''), IsKnownAfterUse(), case.isKnown)
        Expect('whether another enemy can imitate it then', HoN.GetTeamBotBrain().memory.CanBeImitated(Remember(enemy)), not case.isKnown and case.copyOf ~= 'self')
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5
function checks.Copy_Of_A_Dead_Hero_Is_Not_Taken_For_It_Later()
    local own, enemy = BeginDuel(6)
    local place = Give(enemy, 'Item_ManaBurn2')

    for round = 1, 5 do
        Give(enemy, 'Item_Revive')
        Testing.Refresh(own.entityID)
        Testing.Refresh(enemy.entityID)
        ComeBack(own, enemy)
        MakeCopies(enemy, place)

        -- The Item Brings It Back Among Its Copies, Which The Team Saw While The Hero Was Dead
        Testing.Kill(enemy.entityID)
        coroutine.yield()
        WaitFor('its return', 10, function() return enemy.hero:IsAlive() end)
        PutCopies(enemy, {}, beside, 3)
        coroutine.yield()
        Expect('whether the team takes the right one for the hero in round ' .. round, Remember(enemy).unit == enemy.hero, true)
        DeleteCopies(enemy)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5|BrainPredatorBot@5
function checks.Ally_Can_Shorten_The_Cooldowns_Of_An_Enemy()
    local own, enemy = BeginDuel(1)
    local name = enemy.abilities[0]

    ReplaceHero(GetBots(enemy.team)[2], 'Hero_Warchief')

    local ally = TakeOver(enemy.team, 2)

    RaiseTo(ally, 6)
    ally.Run(function() ally.hero:GetAbility(3):LevelUp() end)
    Put(ally, Vector3.Create(beside.x, beside.y + 250))
    WaitUntil(HoN.GetGameTime() + 5000)
    Testing.Refresh(ally.entityID)

    -- Its Cooldown Runs Down Faster As Long As The Ally Helps
    local start = Use(enemy, 0, name, own)
    local cooldown = enemy.GetRemaining(name)

    WaitFor(name .. ' to be used up', 5, function() return not Remember(enemy).IsReady(name) end)
    Use(ally, 3, 'Ability_Warchief4')
    ExpectNoFalseAlarm(enemy, name, start, start + cooldown + 1000)

    -- It Runs As Usual Again Once That Is Over
    WaitUntil(HoN.GetGameTime() + 15000)
    ComeBack(own, enemy)
    Testing.Refresh(own.entityID)
    Testing.Refresh(enemy.entityID)
    Use(enemy, 0, name, own)
    WaitFor(name .. ' to be used up again', 5, function() return not Remember(enemy).IsReady(name) end)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5|BrainPredatorBot@5
function checks.State_That_A_Copy_Lacks_Still_Counts_For_The_Hero()
    local own, enemy = BeginDuel(1)
    local name = enemy.abilities[0]
    local place = Give(enemy, 'Item_ManaBurn2')
    local outOfSight = Vector3.Create(farther.x + 2000, farther.y)

    ReplaceHero(GetBots(enemy.team)[2], 'Hero_Warchief')

    local ally = TakeOver(enemy.team, 2)

    RaiseTo(ally, 6)
    ally.Run(function() ally.hero:GetAbility(3):LevelUp() end)
    Put(ally, outOfSight)
    Testing.Refresh(ally.entityID)

    -- Makes Copies And Puts Them Where The Ally Does Not Reach Them, While The Team Follows The Hero
    local function LeaveCopiesBehind()
        ComeBack(own, enemy)
        Testing.Refresh(own.entityID)
        Testing.Refresh(enemy.entityID)
        MakeCopies(enemy, place)

        local copyIDs = FindCopies(enemy)

        WaitFor('the team to follow the hero', 10, function()
            PutCopies(enemy, copyIDs, outOfSight, 1)
            PutCopies(enemy, copyIDs, Vector3.Create(arena.x - 900, arena.y), 3)

            return Remember(enemy).unit == enemy.hero
        end)
    end

    -- The Hero Is Hidden, But Not What It Throws, While The Team Takes A Copy For It That Has Nothing From The Ally
    local function Hide()
        WaitUntil(HoN.GetGameTime() + 300)
        Testing.ApplyState(enemy.entityID, 'State_Pet_Stealth', 60000)
        WaitFor('the team to follow a copy', 5, function() return Remember(enemy).unit ~= nil and Remember(enemy).unit ~= enemy.hero end)
        WaitUntil(HoN.GetGameTime() + 300)
    end

    LeaveCopiesBehind()
    Put(ally, Vector3.Create(beside.x + 200, beside.y + 250))
    Use(ally, 3, 'Ability_Warchief4')
    Hide()

    -- What The Copy Gets And Loses Tells Nothing Of The Hero
    for _, entityID in ipairs(FindCopies(enemy)) do
        Testing.ApplyState(entityID, 'State_Warchief_Ability4_Aura', 500)
    end

    WaitUntil(HoN.GetGameTime() + 1000)

    local start = Use(enemy, 0, name, own)
    local cooldown = enemy.GetRemaining(name)

    ExpectNoFalseAlarm(enemy, name, start, start + cooldown + 1000)
    Expect('whether the ally has shortened the cooldown', enemy.GetRemaining(name), 0)

    -- Nobody Has Seen The End Of It, So It Counts When The Hero Is There Again, Until That Gives Itself Away Without It
    Put(ally, outOfSight)
    WaitUntil(start + 15000)
    DeleteCopies(enemy)
    Testing.ClearStates(enemy.entityID)
    ComeBack(own, enemy)
    WaitUntil(HoN.GetGameTime() + 300)
    Expect('whether anybody knows that this is the hero', Remember(enemy).isKnown, false)
    start = Use(enemy, 0, name, own)
    cooldown = enemy.GetRemaining(name)
    WaitFor(name .. ' to be used up without the ally', 2, function() return not Remember(enemy).IsReady(name) end)
    ExpectNoFalseAlarm(enemy, name, start, start + cooldown + 1000)

    -- It Is Over As Well When Its Own Time Is, Although The Team Follows A Copy
    LeaveCopiesBehind()
    Testing.ApplyState(enemy.entityID, 'State_Warchief_Ability4_Aura', 2000)
    Hide()
    WaitUntil(HoN.GetGameTime() + 3000)
    Testing.Refresh(enemy.entityID)
    Use(enemy, 0, name, own)
    WaitFor(name .. ' to be used up after the time of the state', 5, function() return not Remember(enemy).IsReady(name) end)
    DeleteCopies(enemy)
    Testing.ClearStates(enemy.entityID)

    -- It Is Over As Well When The Hero Has Died
    LeaveCopiesBehind()
    Testing.ApplyState(enemy.entityID, 'State_Warchief_Ability4_Aura', 600000)
    Hide()
    Testing.Kill(enemy.entityID)
    coroutine.yield()
    coroutine.yield()
    DeleteCopies(enemy)
    ComeBack(own, enemy)
    Expect('whether the hero has given itself away since its death', Remember(enemy).isKnown, false)
    Testing.ApplyState(enemy.entityID, 'State_Pet_Stealth', 60000)
    WaitFor('the hero to hide', 5, function() return not IsInSight(enemy) end)
    Testing.Refresh(enemy.entityID)
    Use(enemy, 0, name, own)
    WaitFor(name .. ' to be used up after the death', 5, function() return not Remember(enemy).IsReady(name) end)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5
function checks.State_Began_After_The_Last_Look_Only_For_Whoever_Followed_The_Hero()
    local own, enemy = BeginDuel(6)
    local name = 'Item_Immunity'

    Give(enemy, name)

    local place = Give(enemy, 'Item_ManaBurn2')
    local reading = object.knowledge.Read(name)
    local cooldown, state, duration = reading.cooldown[1], FindState(reading)
    local missing = 2000

    -- It Is Shorter Than It Should Be, So Its End Alone Tells A Wrong Beginning
    local function Begin()
        Testing.ApplyState(enemy.entityID, state, duration - missing)

        return HoN.GetGameTime()
    end

    -- The Hero Has Not Really Used It, So Only The Team Can Be Asked
    local function WaitForTeam()
        return WaitFor(name .. ' to be ready', 200, function() return Remember(enemy).IsReady(name) and HoN.GetGameTime() end)
    end

    local start = Begin()

    WaitFor(name .. ' to be used up', 1, function() return not Remember(enemy).IsReady(name) end)
    ExpectWithin('how long it was used up for whoever saw the state begin', WaitForTeam() - start, cooldown - 2 * lookInterval, cooldown + 2 * stepLength)

    -- The Team Guesses Right, But Cannot Know That, And So Not Either Whether The State Was There Before
    local random = math.random
    local guessTime

    WaitUntil(HoN.GetGameTime() + 2 * missing)
    Testing.Refresh(own.entityID)
    Testing.Refresh(enemy.entityID)
    ComeBack(own, enemy)
    PutHeroFirst(enemy)
    Replace(math, 'random', function(...)
        if select('#', ...) ~= 1 or (...) ~= 3 or guessTime ~= nil then
            return random(...)
        end

        guessTime = Begin()

        return 1
    end)
    MakeCopies(enemy, place)
    WaitFor(name .. ' to be used up among the copies', 1, function() return not Remember(enemy).IsReady(name) end)
    Expect('whether the team follows the hero', Remember(enemy).unit == enemy.hero, true)
    ExpectWithin('how long it was used up for whoever had to guess', WaitForTeam() - guessTime, cooldown - missing - 2 * lookInterval, cooldown - missing + 2 * stepLength)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5
function checks.State_That_An_Own_Hero_Has_Lost_Can_Come_Again()
    local own, enemy = BeginDuel(6)
    local name = 'Item_Silence'

    Give(enemy, name)

    local state, duration = FindState(object.knowledge.Read(name))

    -- It Goes Away Long Before Its Time, As When Somebody Dispels It
    Testing.ApplyState(own.entityID, state, 200000)
    WaitFor(name .. ' to be used up', 1, function() return not Remember(enemy).IsReady(name) end)
    Testing.ClearStates(own.entityID)
    WaitFor(name .. ' to be ready', 60, function() return Remember(enemy).IsReady(name) end)
    Testing.ApplyState(own.entityID, state, duration)
    WaitFor(name .. ' to be used up again', 1, function() return not Remember(enemy).IsReady(name) end)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainPredatorBot@5
function checks.State_That_Is_Still_There_Is_No_New_Use()
    local own, enemy = BeginDuelWith('Hero_Deadlift', 1)
    local name, state = enemy.abilities[0], 'State_Deadlift_Ability1_Enemy'
    local start = Use(enemy, 0, name, own)
    local cooldown = enemy.GetRemaining(name)

    -- The State Lasts Longer Than The Cooldown, And Stands Still As Long As Something Else Holds The Hero That Has It
    local function Hold(ending)
        Expect('whether the state is there', own.hero:HasState(state), true)
        Testing.ApplyState(own.entityID, 'State_Moira_Ability4', 4000)
        ExpectNoFalseAlarm(enemy, name, start, ending)
    end

    WaitFor(name .. ' to be used up', 5, function() return not Remember(enemy).IsReady(name) end)
    WaitUntil(start + 2000)
    Hold(start + cooldown + 2000)
    Expect('whether ' .. name .. ' is ready after its cooldown', Remember(enemy).IsReady(name), true)
    Hold(start + cooldown + 8000)

    -- Nobody Can Tell A State That Something Prolongs From One That Comes Again
    Expect('whether the state is there until something prolongs it', own.hero:HasState(state), true)
    Testing.ApplyState(own.entityID, state, 60000)
    ExpectNoFalseAlarm(enemy, name, start, start + cooldown + 11000)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainPredatorBot@5
function checks.State_Of_An_Enemy_Counts_Until_Its_Real_End()
    -- As Long As It Has This State, It Can Use The Ability A Second Time
    local own, enemy = BeginDuelWith('Hero_Lodestone', 1)
    local name, state = enemy.abilities[0], 'State_Teleport_Lodestone_Ability1'
    local start = Use(enemy, 0, name, own)

    WaitUntil(start + 2000)
    Testing.ApplyState(enemy.entityID, 'State_Moira_Ability4', 4000)

    while enemy.hero:HasState(state) do
        Expect('whether it can be used a second time ' .. HoN.GetGameTime() - start .. ' ms after the first', Remember(enemy).IsReady(name), true)
        coroutine.yield()
    end

    ExpectWithin('how long the state was there', HoN.GetGameTime() - start, 9000, 12000)

    -- This State Lasts Longer Than The Cooldown, And Nobody Sees That Something Prolongs It
    own, enemy = BeginDuelWith('Hero_ShadowBlade', 7)
    name, state = enemy.abilities[2], 'State_ShadowBlade_Ability3_Morph'
    start = Use(enemy, 2, name)
    WaitFor(name .. ' to be used up', 2, function() return not Remember(enemy).IsReady(name) end)
    LeaveAlone(own, enemy)
    Testing.ApplyState(enemy.entityID, state, 30000)
    WaitFor(name .. ' to be over', 60, function() return enemy.GetRemaining(name) == 0 end)
    ComeBack(own, enemy)
    Expect('whether the state is still there', enemy.hero:HasState(state), true)
    ExpectNoFalseAlarm(enemy, name, start, HoN.GetGameTime() + 5000)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5
function checks.State_That_Has_Come_Again_Out_Of_Sight_Is_A_New_Use()
    local own, enemy = BeginDuel(6)
    local name = 'Item_Immunity'
    local place = Give(enemy, name)
    local state = FindState(object.knowledge.Read(name))

    Use(enemy, place, name)
    WaitFor(name .. ' to be used up', 1, function() return not Remember(enemy).IsReady(name) end)
    LeaveAlone(own, enemy)
    WaitUntilReady(enemy, name, 200)
    Expect('whether the state of the first use is over', enemy.Run(function() return enemy.hero:HasState(state) end), false)

    -- The Team Last Saw The Hero With The Same State
    local start = Use(enemy, place, name)
    local cooldown = enemy.GetRemaining(name)

    WaitUntil(start + 500)
    Expect('whether it counts as ready before anybody sees the hero', Remember(enemy).IsReady(name), true)
    ComeBack(own, enemy)
    WaitFor(name .. ' to be used up again', 1, function() return not Remember(enemy).IsReady(name) end)
    ExpectWithin('how long it was used up', WaitUntilReady(enemy, name, 200) - start, cooldown - 2 * lookInterval, cooldown + 2 * stepLength)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainPredatorBot@5
function checks.Second_Use_Stays_Possible_When_A_Copy_Is_Taken_For_The_Hero()
    local own, enemy = BeginDuelWith('Hero_Lodestone', 1)
    local name = enemy.abilities[0]
    local cooldown = object.knowledge.Read(name).cooldown[1]
    local place = Give(enemy, 'Item_ManaBurn2')
    local start = Use(enemy, 0, name, own)

    WaitUntil(start + 1000)
    Expect('whether it can be used a second time', Remember(enemy).IsReady(name), true)

    -- The Team Can Only Take One Of The Copies For The Hero, And They Lack The State That Allows The Second Use
    MakeCopies(enemy, place)
    Testing.ApplyState(enemy.entityID, 'State_Pet_Stealth', 60000)
    ExpectNoFalseAlarm(enemy, name, start, start + 3000)
    Expect('whether the team follows a copy', Remember(enemy).unit ~= nil and Remember(enemy).unit ~= enemy.hero, true)
    Expect('whether the hero can still use it a second time', enemy.GetRemaining(name) > 0 and enemy.CanUse(name), true)
    ExpectNoFalseAlarm(enemy, name, start, start + 6000)

    -- The State Ends By Itself, And The First Cooldown Still Runs
    WaitUntil(start + 8000)
    Expect('whether it is used up when the state must be over', Remember(enemy).IsReady(name), false)
    ExpectWithin('how long it was used up', WaitUntilReady(enemy, name, 60) - start, cooldown - longestDoubt, cooldown + 2 * stepLength)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainPredatorBot@5
function checks.State_That_Outlives_Its_Hero_Still_Counts()
    local own, enemy = BeginDuelWith('Hero_Tundra', 1)
    local name = enemy.abilities[0]
    local cooldown = object.knowledge.Read(name).cooldown[1]

    -- What This State Shortens Stays Shorter After A Death, And Nobody Of The Team Sees The Hero After Its Return, But Only What It Throws
    Testing.ApplyState(enemy.entityID, 'State_MastersLegacy', 600000)
    WaitUntil(HoN.GetGameTime() + 3000)
    Testing.Kill(enemy.entityID)
    LeaveAlone(own, enemy)
    Testing.RespawnHero(enemy.entityID)
    coroutine.yield()
    Testing.ApplyState(enemy.entityID, 'State_Pet_Stealth', 60000)
    Testing.Refresh(enemy.entityID)
    Put(enemy, beside)
    Put(own, arena)
    WaitUntil(HoN.GetGameTime() + 500)
    Expect('whether anybody of the team has seen it', IsInSight(enemy), false)

    local start = Use(enemy, 0, name, own)

    Expect('whether its cooldown is shorter than usual', enemy.GetRemaining(name) < cooldown - 1000, true)
    WaitFor(name .. ' to be used up', 5, function() return not Remember(enemy).IsReady(name) end)
    ExpectNoFalseAlarm(enemy, name, start, start + cooldown)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainPredatorBot@5
function checks.What_Is_Ready_Does_Not_Tell_A_Hero_From_Its_Copies()
    local own, enemy = BeginDuelWith('Hero_Lodestone', 1)
    local name = enemy.abilities[0]
    local place = Give(enemy, 'Item_ManaBurn2')
    local random = math.random
    local isRight

    PutHeroFirst(enemy)

    -- The Team Guesses Right, And Then Wrong
    Replace(math, 'random', function(...)
        return select('#', ...) == 1 and (...) == 3 and (isRight and 1 or 3) or random(...)
    end)

    local start = Use(enemy, 0, name, own)

    for _, isLucky in ipairs({ true, false }) do
        isRight = isLucky
        Testing.Refresh(enemy.entityID)
        Testing.ApplyState(enemy.entityID, 'State_Teleport_Lodestone_Ability1', 60000)
        WaitUntil(HoN.GetGameTime() + 300)
        Expect('whether the team follows the hero before it hides', Remember(enemy).unit == enemy.hero, true)

        -- Nobody Sees How It Makes Its Copies, And That The State Ends Which Allows A Second Use
        LeaveAlone(own, enemy)
        Use(enemy, place, 'Item_ManaBurn2')
        WaitFor('the copies', 5, function() return #FindCopies(enemy) == 2 end)
        Testing.ClearStates(enemy.entityID)
        ComeBack(own, enemy)
        WaitUntil(HoN.GetGameTime() + 300)
        Expect('whether the team follows the hero among its copies', Remember(enemy).unit == enemy.hero, isLucky)
        Expect('whether it can be used a second time, for all that the team knows', Remember(enemy).IsReady(name), true)
        DeleteCopies(enemy)
    end

    ExpectWithin('how long all of this took', HoN.GetGameTime() - start, 0, object.knowledge.Read(name).cooldown[4])
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainPredatorBot@5
function checks.Use_That_Can_Be_Set_Back_Counts_For_Nothing()
    -- Andromeda Carries What Sets It Back, Ichor Sets It Back By Itself, And Another Ability Of Bephelgor Shortens It Under A Condition That Nobody Can See
    for heroName, slot in pairs({ Hero_Andromeda = 1, Hero_Ichor = 1, Hero_Bephelgor = 3 }) do
        local own, enemy = BeginDuelWith(heroName, 7)
        local name = enemy.abilities[slot]

        if heroName == 'Hero_Andromeda' then
            Give(enemy, 'Item_RestorationStone')
        end

        local start = Use(enemy, slot, name, own)

        while HoN.GetGameTime() < start + 10000 do
            coroutine.yield()
            Expect('whether ' .. name .. ' can be ready again ' .. HoN.GetGameTime() - start .. ' ms after its use', Remember(enemy).IsReady(name), true)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainPredatorBot@5
function checks.Trap_Does_Not_Tell_When_It_Was_Laid()
    local own, enemy = BeginDuelWith('Hero_EmeraldWarden', 7)
    local name = enemy.abilities[2]

    LeaveAlone(own, enemy)

    local start = Use(enemy, 2, name)

    -- Somebody Steps On It When The Hero Can Lay Another One Already
    WaitUntil(start + 2000)
    Put(enemy, Vector3.Create(beside.x + 700, beside.y))
    WaitFor(name .. ' to be over', 60, function() return enemy.GetRemaining(name) == 0 end)
    Put(own, beside)

    local wasCaught = false
    local ending = HoN.GetGameTime() + 5000

    while HoN.GetGameTime() < ending do
        coroutine.yield()

        for _, state in ipairs(own.hero:GetStates()) do
            wasCaught = wasCaught or state.name == 'State_EmeraldWarden_Ability3_Immobilized'
        end

        Expect('whether ' .. name .. ' counts as used up, although it is ready', Remember(enemy).IsReady(name), true)
    end

    Expect('whether the trap has caught somebody', wasCaught, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainPredatorBot@5
function checks.Second_Use_That_Nobody_Can_See_Is_Possible()
    -- Bombardier And Sapphire Get It From A State That Is Hidden, And Aluna From A Script Of Its Own
    for heroName, slot in pairs({ Hero_Bombardier = 0, Hero_Sapphire = 3, Hero_Aluna = 2 }) do
        local own, enemy = BeginDuelWith(heroName, 7)
        local name = enemy.abilities[slot]
        local start = Use(enemy, slot, name, own)

        ExpectNoFalseAlarm(enemy, name, start, start + 12000)

        -- The Hidden State Of This One Is Over By Now, And Its Cooldown Is Long
        if heroName == 'Hero_Sapphire' then
            Expect('whether ' .. name .. ' counts as used up after that', Remember(enemy).IsReady(name), false)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainPredatorBot@5
function checks.Projectile_That_Carries_Its_Hero_Is_Dated_Back()
    local own, enemy = BeginDuelWith('Hero_Riptide', 2)
    local name = enemy.abilities[1]
    local creepID = Testing.SpawnUnit('Neutral_AntloreKing', -1, HoN.GetNeutralTeam(), beside.x + 1100, beside.y)

    Testing.Stun(creepID, 60000)
    LeaveAlone(own, enemy)

    local start = Use(enemy, 1, name, { entityID = creepID })
    local cooldown = enemy.GetRemaining(name)

    WaitUntil(start + 500)
    Put(own, Vector3.Create(beside.x + 500, beside.y + 300))
    WaitFor(name .. ' to be used up', 1, function() return not Remember(enemy).IsReady(name) end)
    ExpectNoFalseAlarm(enemy, name, start, start + cooldown + 2000)
    Testing.KillNeutrals()
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Enemy_Can_Come_Back_Where_It_Died()
    local own, enemy = BeginDuel(6)

    -- Nothing That It Has Brings It Back On The Spot
    Testing.Kill(enemy.entityID)
    LeaveAlone(own, enemy)
    ExpectWithin('how far from its well it can be when it comes back', Remember(enemy).GetReach(Remember(enemy).time), 0, rounding)
    ComeBack(own, enemy)

    Give(enemy, 'Item_Revive')

    local place = FindTruth(enemy)

    Testing.Kill(enemy.entityID)
    LeaveAlone(own, enemy)
    WaitFor('its return', 10, function() return enemy.hero:IsAlive() end)

    for _ = 1, 40 do
        coroutine.yield()

        local memory, truth = Remember(enemy), FindTruth(enemy)

        ExpectWithin('how far from the place of its death it is', Vector3.Distance2D(truth, place), 0, 100)
        ExpectWithin('how far from its remembered place it is', Vector3.Distance2D(truth, memory.position), 0, memory.GetReach(HoN.GetGameTime()) + rounding)
    end

    -- Whoever Sees It Knows Where It Is
    ComeBack(own, enemy, Vector3.Create(place.x, place.y))
    ExpectWithin('how far it can be from where it is seen', Remember(enemy).GetReach(HoN.GetGameTime()), 0, rounding)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainFlintBeastwoodBot@5|BrainPredatorBot@5
function checks.Ordinary_Death_Rules_Out_That_A_Hero_Brings_Itself_Back()
    local own, enemy = BeginDuelWith('Hero_Ra', 6)

    -- What Could Bring It Back Is Not Learned, And The Scoreboard Shows A Longer Time Than That Would Take
    Testing.Kill(enemy.entityID)
    LeaveAlone(own, enemy)
    Expect('whether it can come back where it died, for all that the team knows at first', Remember(enemy).placeOfDeath ~= nil, true)
    WaitUntil(HoN.GetGameTime() + 5000)
    Expect('whether it can come back where it died', Remember(enemy).placeOfDeath, nil)
    WaitFor('its return', 200, function() return enemy.hero:IsAlive() end)
    coroutine.yield()
    ExpectWithin('how far from its well it can be when it comes back', Remember(enemy).GetReach(Remember(enemy).time), 0, rounding)
    ExpectWithin('how far from its well it is', Vector3.Distance2D(FindTruth(enemy), FindWell(enemy.team)), 0, 1500)

    -- An Ally Can Bring It Back At Any Time
    ReplaceHero(GetBots(enemy.team)[2], 'Hero_Deadlift')

    local ally = TakeOver(enemy.team, 2)

    RaiseTo(ally, 6)
    WaitFor('what the ally can do to be read', 60, function() return HoN.GetTeamBotBrain().knowledge.IsRead('Ability_Deadlift4') end)
    ComeBack(own, enemy)
    Testing.Kill(enemy.entityID)
    LeaveAlone(own, enemy)
    WaitUntil(HoN.GetGameTime() + 5000)
    Expect('whether an ally can bring it back where it died', Remember(enemy).placeOfDeath ~= nil, true)
end

function checks.Place_Of_A_Death_Counts_Until_It_Was_Read_That_Nothing_Brings_The_Hero_Back()
    local own, enemy = BeginDuel(6)
    local name = enemy.abilities[0]
    local knowledge = HoN.GetTeamBotBrain().knowledge
    local IsRead = knowledge.IsRead
    local isKnown

    Replace(knowledge, 'IsRead', function(typeName, modifiers)
        return (isKnown or typeName ~= name) and IsRead(typeName, modifiers)
    end)

    -- It Is Read While The Hero Is Dead, Or Only After Its Return
    for _, isLate in ipairs({ false, true }) do
        isKnown = false
        ComeBack(own, enemy)
        Testing.Kill(enemy.entityID)
        LeaveAlone(own, enemy)
        WaitUntil(HoN.GetGameTime() + 1000)

        if isLate then
            WaitFor('its return', 200, function() return enemy.hero:IsAlive() end)
            coroutine.yield()
        end

        Expect('whether it can come back where it died, as long as nobody has read ' .. name, Remember(enemy).placeOfDeath ~= nil, true)
        isKnown = true
        coroutine.yield()
        coroutine.yield()
        Expect('whether it can come back where it died, once somebody has read ' .. name, Remember(enemy).placeOfDeath, nil)
    end
end
