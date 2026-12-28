-- What The Team Has Seen Of Its Enemies: Where Each Hero Was Last, And How Far It Can Have Come Since

-- "GetEnemy" Returns What The Team Knows Of The Hero With This Name On The Other Team, Or Nothing If There Is None; The Table Stays The Same And Changes In Every Frame, And Nobody Else May Change It:
--     position        Where It Was Last Seen, Or Its Well, Where It Begins And Where It Comes Back To Life
--     time            When That Was, On The Clock Of "HoN.GetGameTime"; For A Dead Hero, When It Will Be Back, Which Is Still To Come
--                     So A Dead Hero Is Already Told To Be At Its Well, And Whoever Asks Where An Enemy Is Has To Ask "isDead" First
--     placeOfDeath    Where It Was Last Before It Died, If Something Can Bring It Back There Instead Of At Its Well, Or Nothing; Is There Until It Is Seen, Or Until The Team Knows Better
--     health, mana    What It Had Then, Or Nothing Before It Was Seen For The First Time; A Dead Hero Comes Back With The Most That It Can Have
--     level           Its Level At The Moment, Which The Scoreboard Shows To Everybody
--     items           The Names Of The Items That It Was Last Seen With, In A New Table Whenever They Are Others
--     isDead          Whether It Is Dead, Which The Scoreboard Shows As Well
--     unit            The Unit That The Team Takes For The Hero, Or Nothing While None Is In Sight
--     guessTime       When The Team Last Had To Guess Which Of Several Units Is The Hero
--     isKnown         Whether "unit" Has Given Itself Away As The Hero, By Something That No Copy Can Do, And The Team Has Not Lost Sight Of It Since; Can Stay FALSE For A Whole Fight
--     GetReach(time)  How Far From "position" It Can Be At That Time, In Game Units, With "placeOfDeath" Within It; "math.huge" On A Map Without Wells, Where Nobody Knows Where A Hero Begins Or Comes Back, Until It Is Seen
--     hiddenTime      When It Was Last Alive And Out Of Sight, Which Is Now As Long As It Is
--     IsReady(typeName)
--                     Whether It Can Use This Ability Or This Item, As "memory_uses.lua" Tells
--
-- "enemies" Holds These Tables By The Names Of The Heroes, And "CanBeImitated" Returns Of One Of Them Whether Another Enemy Can Make A Copy That Looks And Acts Like It
-- "HasOtherCarriers" Returns Whether The Enemies Can Summon Somebody That Uses Items As Well
-- "Update" Looks At Everything Again, And The Team's Brain Calls It In Every Frame
--
-- All Of This Is What The Team Sees, Or What The Scoreboard Shows To Everybody; Nobody May Learn Here What No Player Of The Team Could Know
-- From "knowledge.lua", This File Takes Whom An Ability Or An Item Can Bring Back To Life, How Soon, From Which Level On, And Whose Copies That Can Act It Makes; It Takes Nothing From "memory_uses.lua", Which Is Built On It
--
-- The Reach Counts The Highest Speed That The Hero Had Shortly Before It Went Out Of Sight, And Neither A Blink, Nor A Sprint That It Begins Later, Nor The Way Home With An Item
-- Nobody Can Tell A Hero From Its Copies By Looking, So The Team Takes Any Of Them For The Hero, And Follows It Until Another One Appears Close To It Or Does What No Copy Can
-- A Hero Never Gives Itself Away If Something That Its Team Has Makes Copies That Look And Act Like It, Whether Of The Hero Itself, Of An Ally, Or Of A Hero Of Our Own Team With The Same Name
-- What Has No Cast Time Gives Nobody Away Either, Because No Frame Shows The Hero In The Act, So "isKnown" Stays FALSE For A Whole Fight If A Hero Uses Nothing Else
-- A Hero That Plays Twice On The Same Team Is Remembered Like One
-- An Item That Nobody Saw Can Bring A Hero Back Where It Died, And Then It Is Told To Be At Its Well Until It Is Seen

local object = getfenv(0).object
local knowledge = object.knowledge

object.memory = { enemies = {} }

local memory = object.memory
local enemies = memory.enemies

local huge, max, min = math.huge, math.max, math.min
local Distance2D = Vector3.Distance2D

-- What "HoN.GetUnitsInRadius" Is Asked For
local buildings, heroes, alive = 0x02, 0x04, 0x20

local everywhere = Vector3.Create()
local enemyTeam = object:GetTeam() == HoN.GetLegionTeam() and HoN.GetHellbourneTeam() or HoN.GetLegionTeam()

-- The Places Of A Hero's Abilities In Its Definition
local lastAbilitySlot = 8

-- Nearly Every Slow Is Over After This Time
local slowDuration = 5000

-- Whatever Shuffles A Hero And Its Copies Puts Them On A Circle Around Its Place, And This Is Clearly More Than The Widest Circle Is Across, Because Blocked Ground Can Push Them Further Apart
local shuffleDistance = 500

local well

local function FindWell()
    for _, building in pairs(HoN.GetUnitsInRadius(everywhere, huge, buildings + alive)) do
        if building:IsUnitType('Well') and building:GetTeam() == enemyTeam then
            return building:GetPosition()
        end
    end
end

local function AddEnemy(typeName, time)
    local attributes = HoN.GetDefinition(typeName).attributes
    local usualSpeed = tonumber(attributes.movespeed) or 0

    -- Where A Hero Went Before Anybody Looked Is Unknown, But When The Clock Began It Was At Its Well
    local enemy = { typeName = typeName, position = well or everywhere, isAnywhere = well == nil, time = HoN.GetMatchTime() > 0 and 0 or time, items = {}, allNames = '', isDead = false }

    -- The Highest Speeds Of The Present And Of The Former Span Of Time
    enemy.speed, enemy.formerSpeed, enemy.nextSpeedTime = usualSpeed, usualSpeed, 0
    enemy.hiddenTime = time

    -- The Units That Look Like The Hero And Were In Sight In The Last Frame, Each With Whether It Has Turned Out To Be A Copy
    enemy.isCopy = {}
    enemy.guessTime = 0
    enemy.isKnown = false

    -- What It Can Do, Which Everybody Can Look Up
    enemy.abilities = {}

    for slot = 0, lastAbilitySlot do
        if (attributes['inventory' .. slot] or '') ~= '' then
            table.insert(enemy.abilities, attributes['inventory' .. slot])
        end
    end

    function enemy.GetReach(reachTime)
        local way = max(0, reachTime - enemy.time) / 1000 * max(enemy.formerSpeed, enemy.speed)

        if enemy.isAnywhere and reachTime > enemy.time then
            return huge
        elseif enemy.placeOfDeath ~= nil then
            return Distance2D(enemy.position, enemy.placeOfDeath) + enemy.reachAtDeath + way
        end

        return way
    end

    enemies[typeName] = enemy

    return enemy
end

-- Returns Whether An Ability Or An Item Of A Hero Can Bring Another One, Or The Hero Itself, Back To Life Where It Died
-- What A Hero Has For Itself Sets A Time Of Its Own, So A Longer One On The Scoreboard Rules It Out, But An Ally Can Still Come
local function CanBringBack(reading, owner, enemy)
    if not reading or reading.requiredLevel ~= nil and owner.level < reading.requiredLevel[1] then
        return false
    end

    return reading.bringsBack == 'allies' or reading.bringsBack == 'self' and owner == enemy and enemy.longestAbsence <= reading.returnDelay
end

-- Returns Whether A Hero Can Come Back Where It Died, By Something That It Has Or That An Ally Of It Has, As Far As The Team Knows, Or Nothing As Long As Something Was Not Read That Could Do So
local function CanReturnOnTheSpot(enemy)
    local canReturn = false

    for _, other in pairs(enemies) do
        for _, names in ipairs({ other.abilities, other.items }) do
            for _, name in ipairs(names) do
                if not knowledge.IsRead(name) then
                    canReturn = nil
                elseif CanBringBack(knowledge.Read(name), other, enemy) then
                    return true
                end
            end
        end
    end

    return canReturn
end

-- Returns Whether Our Own Team Has A Hero With This Name, Whose Copies An Enemy Can Make
local function IsOnOwnTeam(typeName)
    for _, hero in pairs(HoN.GetHeroes(object:GetTeam())) do
        if hero:GetTypeName() == typeName then
            return true
        end
    end

    return false
end

-- Returns Whether An Effect Of Something That The Owner Has Makes A Copy That Looks And Acts Like Another Hero Of Its Team, Or Like The Owner Itself
local function CanPassFor(effect, owner, enemy)
    if not effect.canAct or effect.copyOf == 'unit' or effect.copyOf == 'self' and owner ~= enemy then
        return false
    elseif effect.copyOf == 'enemy' then
        return IsOnOwnTeam(enemy.typeName)
    end

    -- Whoever Looks Like A Dead Hero Is Known To Be A Copy
    return effect.copyOf ~= 'ally' or effect.trigger ~= 'death'
end

-- Returns Whether Something Of The Enemies Can Have An Effect For Which "IsMeant" Returns TRUE, As Far As The Team Knows, Which Is Possible As Long As Something Was Not Read
local function CanHaveEffect(IsMeant)
    for _, owner in pairs(enemies) do
        for _, names in ipairs({ owner.abilities, owner.items }) do
            for _, name in ipairs(names) do
                if not knowledge.IsRead(name) then
                    return true
                end

                local reading = knowledge.Read(name)

                for _, effect in ipairs(reading and reading.effects or {}) do
                    if IsMeant(effect, owner) then
                        return true
                    end
                end
            end
        end
    end

    return false
end

-- Returns Whether A Copy That Looks Like A Hero Can Act Like It
local function CanCopyAct(enemy)
    return CanHaveEffect(function(effect, owner) return CanPassFor(effect, owner, enemy) end)
end

-- Returns Whether Somebody Else Than The Hero Can Bring Such A Copy, Whose Cooldowns Are Not Those Of The Hero
function memory.CanBeImitated(enemy)
    return CanHaveEffect(function(effect, owner) return effect.copyOf ~= 'self' and CanPassFor(effect, owner, enemy) end)
end

-- Returns Whether The Enemies Can Summon A Unit That Carries Items, Which Can Use Them As Well
function memory.HasOtherCarriers()
    return CanHaveEffect(function(effect)
        local definition = effect.unit ~= nil and HoN.GetDefinition(effect.unit)

        return definition and definition.attributes.cancarryitems == 'true'
    end)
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
        local wasDead = enemy.isDead

        enemy.level = hero:GetLevel()
        enemy.isDead = not hero:IsAlive()

        if enemy.isDead then
            if not wasDead then
                enemy.lastPosition, enemy.reachAtDeath, enemy.longestAbsence = enemy.position, enemy.GetReach(time), 0
            end

            enemy.longestAbsence = max(enemy.longestAbsence, hero:GetRemainingRespawnTime())
            enemy.position, enemy.isAnywhere, enemy.time = well or enemy.position, well == nil, time + hero:GetRemainingRespawnTime()
            enemy.health, enemy.mana = enemy.maxHealth, enemy.maxMana
        elseif wasDead then
            -- It Can Have Been Bought Back
            enemy.time = min(enemy.time, time)
            enemy.returnTime = time
        end

        -- An Ally Can Have Learned Something By The Time Of The Return
        -- What Seemed Possible Can Be Ruled Out Later, By The Scoreboard As Long As The Hero Is Dead, And At Any Time By A Reading That Was Missing
        if enemy.isDead ~= wasDead or enemy.placeOfDeath ~= nil and (enemy.isDead or enemy.canReturn == nil) then
            enemy.canReturn = CanReturnOnTheSpot(enemy)
            enemy.placeOfDeath = enemy.canReturn ~= false and enemy.lastPosition or nil
        end
    end
end

-- Returns The Unit That The Team Takes For The Hero: The One That It Followed Until Now, Or Else Any That Has Not Turned Out To Be A Copy
-- When Another One Appears Close To It, Nobody Can Tell Any More Which Of Them Was Followed, Because Whatever Makes Copies Can Put Them And The Hero In Random Places
-- One That Comes Into Sight Elsewhere Changes Nothing, Because Nobody Loses Sight Of The One That Was Followed
local function ChooseUnit(enemy, units, time)
    local isCopy, possible = {}, {}

    for _, unit in ipairs(units) do
        isCopy[unit] = enemy.isCopy[unit] or false
    end

    local former = isCopy[enemy.unit] ~= nil and enemy.unit or nil
    local chosen = former

    for _, unit in ipairs(former ~= nil and units or {}) do
        if enemy.isCopy[unit] == nil and Distance2D(unit:GetPosition(), former:GetPosition()) < shuffleDistance then
            chosen = nil
        end
    end

    enemy.isKnown = enemy.isKnown and chosen ~= nil

    for _, unit in ipairs(units) do
        if (unit:GetActionState() == 'Casting' or unit:IsChanneling()) and not (enemy.isKnown and unit == chosen) and not CanCopyAct(enemy) then
            chosen, enemy.isKnown = unit, true
        end
    end

    -- As Long As The Team Sees The Hero, Whatever Else Looks Like It Is A Copy
    for _, unit in ipairs(enemy.isKnown and units or {}) do
        isCopy[unit] = unit ~= chosen
    end

    for _, unit in ipairs(units) do
        if not isCopy[unit] then
            table.insert(possible, unit)
        end
    end

    enemy.isCopy = isCopy

    if chosen ~= nil and isCopy[chosen] == false then
        return chosen
    elseif #possible > 1 then
        enemy.guessTime = time

        return possible[math.random(#possible)]
    end

    return possible[1]
end

local function LookAtEnemy(enemy, time)
    local unit = enemy.unit

    enemy.position, enemy.isAnywhere, enemy.time, enemy.placeOfDeath = unit:GetPosition(), false, time, nil
    enemy.health, enemy.mana = unit:GetHealth(), unit:GetMana()

    if time >= enemy.nextSpeedTime then
        enemy.formerSpeed, enemy.speed, enemy.nextSpeedTime = enemy.speed, 0, time + slowDuration
    end

    enemy.speed = max(enemy.speed, unit:GetMoveSpeed())

    enemy.maxHealth, enemy.maxMana = unit:GetMaxHealth(), unit:GetMaxMana()

    -- Whoever Has Just Got An Item Can Use It In The Next Frame
    local names = {}

    for _, item in pairs(unit:GetInventory()) do
        table.insert(names, item:GetTypeName())
    end

    table.sort(names)

    local allNames = table.concat(names, ' ')

    if allNames ~= enemy.allNames then
        enemy.items, enemy.allNames = names, allNames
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
        local units = inSight[typeName] or {}

        if enemy.isDead then
            enemy.unit, enemy.isCopy, enemy.isKnown = nil, {}, false

            -- Whoever Looks Like A Dead Hero Is A Copy, And Still Is One When The Hero Is Back
            for _, unit in ipairs(units) do
                enemy.isCopy[unit] = true
            end
        elseif enemy.returnTime ~= time then
            -- In The Moment Of Its Return, The Game Shows A Hero To Everybody, Although No Player Could Look
            enemy.unit = ChooseUnit(enemy, units, time)
        end

        if enemy.unit ~= nil then
            LookAtEnemy(enemy, time)
        elseif not enemy.isDead then
            enemy.hiddenTime = time
        end
    end
end

function memory.GetEnemy(heroName)
    return enemies[heroName]
end
