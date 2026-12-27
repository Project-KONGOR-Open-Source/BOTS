-- What The Team Has Seen Of Its Enemies: Where Each Hero Was Last, And How Far It Can Have Come Since

-- "GetEnemy" Returns What The Team Knows Of The Hero With This Name On The Other Team, Or Nothing If There Is None; The Table Stays The Same And Changes In Every Frame, And Nobody Else May Change It:
--     position        Where It Was Last Seen, Or Its Well, Where It Begins And Where It Comes Back To Life
--     time            When That Was, On The Clock Of "HoN.GetGameTime"; For A Dead Hero, When It Will Be Back, Which Is Still To Come
--     health, mana    What It Had Then, Or Nothing Before It Was Seen For The First Time; A Dead Hero Comes Back With The Most That It Can Have
--     level           Its Level At The Moment, Which The Scoreboard Shows To Everybody
--     items           The Names Of The Items That It Was Last Seen With, In A New Table Whenever They Are Others
--     isDead          Whether It Is Dead, Which The Scoreboard Shows As Well
--     unit            The Unit That The Team Takes For The Hero, Or Nothing While None Is In Sight
--     GetReach(time)  How Far From "position" It Can Be At That Time, In Game Units; "math.huge" On A Map Without Wells, Where Nobody Knows Where A Hero Begins Or Comes Back, Until It Is Seen
--     IsReady(typeName)
--                     Whether It Can Use This Ability Or This Item, As "memory_uses.lua" Tells
--
-- "enemies" Holds These Tables By The Names Of The Heroes
-- "Update" Looks At Everything Again, And The Team's Brain Calls It In Every Frame
-- "Recognise" Takes A Unit That Did What No Copy Of A Hero Can, And From The Next Frame On, The Team Follows This One
--
-- All Of This Is What The Team Sees, Or What The Scoreboard Shows To Everybody; Nobody May Learn Here What No Player Of The Team Could Know
-- This File Takes Nothing From "memory_uses.lua", Which Is Built On It
--
-- The Reach Counts The Highest Speed That The Hero Had Shortly Before It Went Out Of Sight, And Neither A Blink, Nor A Sprint That It Begins Later, Nor The Way Home With An Item
-- Nobody Can Tell A Hero From Its Copies By Looking, So The Team Follows One Of Them Until Another One Does What No Copy Can
-- A Hero That Plays Twice On The Same Team Is Remembered Like One

local object = getfenv(0).object

object.memory = { enemies = {} }

local memory = object.memory
local enemies = memory.enemies

local huge, max, min = math.huge, math.max, math.min
local Distance2D = Vector3.Distance2D

-- What "HoN.GetUnitsInRadius" Is Asked For
local buildings, heroes, alive = 0x02, 0x04, 0x20

local everywhere = Vector3.Create()
local enemyTeam = object:GetTeam() == HoN.GetLegionTeam() and HoN.GetHellbourneTeam() or HoN.GetLegionTeam()

-- Items Seldom Change
local itemInterval = 500

-- Nearly Every Slow Is Over After This Time
local slowDuration = 5000

local well

local function FindWell()
    for _, building in pairs(HoN.GetUnitsInRadius(everywhere, huge, buildings + alive)) do
        if building:IsUnitType('Well') and building:GetTeam() == enemyTeam then
            return building:GetPosition()
        end
    end
end

local function AddEnemy(typeName, time)
    local usualSpeed = tonumber(HoN.GetDefinition(typeName).attributes.movespeed) or 0

    -- Where A Hero Went Before Anybody Looked Is Unknown, But When The Clock Began It Was At Its Well
    local enemy = { position = well or everywhere, isAnywhere = well == nil, time = HoN.GetMatchTime() > 0 and 0 or time, items = {}, isDead = false }

    -- The Highest Speeds Of The Present And Of The Former Span Of Time
    enemy.speed, enemy.formerSpeed, enemy.nextSpeedTime = usualSpeed, usualSpeed, 0
    enemy.nextItemTime = 0

    -- The Units That Are Known To Be Copies, As Long As They Are In Sight
    enemy.copies = {}

    function enemy.GetReach(reachTime)
        if reachTime <= enemy.time then
            return 0
        end

        return enemy.isAnywhere and huge or (reachTime - enemy.time) / 1000 * max(enemy.formerSpeed, enemy.speed)
    end

    enemies[typeName] = enemy

    return enemy
end

-- Takes From The Heroes Themselves Only What The Scoreboard Shows, Because Their Other Answers Would Tell Them From Their Copies
local function ReadScoreboard(time)
    local shown = {}

    for _, hero in pairs(HoN.GetHeroes(enemyTeam)) do
        local typeName = hero:GetTypeName()

        if shown[typeName] == nil or hero:IsAlive() then
            shown[typeName] = hero
        end
    end

    for typeName, hero in pairs(shown) do
        local enemy = enemies[typeName] or AddEnemy(typeName, time)

        enemy.level = hero:GetLevel()

        if not hero:IsAlive() then
            enemy.isDead = true
            enemy.position, enemy.isAnywhere, enemy.time = well or enemy.position, well == nil, time + hero:GetRemainingRespawnTime()
            enemy.health, enemy.mana = enemy.maxHealth, enemy.maxMana
        elseif enemy.isDead then
            -- It Can Have Been Bought Back
            enemy.isDead = false
            enemy.time = min(enemy.time, time)
            enemy.returnTime = time
        end
    end
end

-- Returns The Unit That The Team Takes For The Hero: The One That It Followed Until Now, Or Else The One Nearest To Where The Hero Was Last, Unless Another One Has Given Itself Away
local function ChooseUnit(enemy, units)
    local copies = {}

    for _, unit in ipairs(units) do
        copies[unit] = enemy.copies[unit]
    end

    for _, unit in ipairs(#units > 1 and units or {}) do
        if unit == enemy.recognised or unit:GetActionState() == 'Casting' or unit:IsChanneling() then
            for _, other in ipairs(units) do
                copies[other] = other ~= unit or nil
            end
        end
    end

    enemy.copies = copies

    local chosen, shortestDistance = nil, huge

    for _, unit in ipairs(units) do
        local distance = unit == enemy.unit and -1 or Distance2D(unit:GetPosition(), enemy.position)

        if not copies[unit] and distance < shortestDistance then
            chosen, shortestDistance = unit, distance
        end
    end

    return chosen
end

local function LookAtEnemy(enemy, time)
    local unit = enemy.unit

    enemy.position, enemy.isAnywhere, enemy.time = unit:GetPosition(), false, time
    enemy.health, enemy.mana = unit:GetHealth(), unit:GetMana()

    if time >= enemy.nextSpeedTime then
        enemy.formerSpeed, enemy.speed, enemy.nextSpeedTime = enemy.speed, 0, time + slowDuration
    end

    enemy.speed = max(enemy.speed, unit:GetMoveSpeed())

    if time >= enemy.nextItemTime then
        local names = {}

        for _, item in pairs(unit:GetInventory()) do
            table.insert(names, item:GetTypeName())
        end

        table.sort(names)

        if table.concat(names, ' ') ~= table.concat(enemy.items, ' ') then
            enemy.items = names
        end

        enemy.maxHealth, enemy.maxMana = unit:GetMaxHealth(), unit:GetMaxMana()
        enemy.nextItemTime = time + itemInterval
    end
end

function memory.Update()
    local time = HoN.GetGameTime()
    local inSight = {}

    well = well or FindWell()
    ReadScoreboard(time)

    for _, unit in pairs(HoN.GetUnitsInRadius(everywhere, huge, heroes + alive)) do
        if unit:GetTeam() == enemyTeam then
            local typeName = unit:GetTypeName()

            inSight[typeName] = inSight[typeName] or {}
            table.insert(inSight[typeName], unit)
        end
    end

    for typeName, enemy in pairs(enemies) do
        -- Whoever Looks Like A Dead Hero Is A Copy, And In The Moment Of Its Return The Game Shows A Hero To Everybody, Although No Player Could Look
        local canBeSeen = not enemy.isDead and enemy.returnTime ~= time

        enemy.unit = canBeSeen and inSight[typeName] ~= nil and ChooseUnit(enemy, inSight[typeName]) or nil
        enemy.recognised = nil

        if enemy.unit ~= nil then
            LookAtEnemy(enemy, time)
        end
    end
end

function memory.GetEnemy(heroName)
    return enemies[heroName]
end

function memory.Recognise(enemy, unit)
    enemy.recognised = unit
end
