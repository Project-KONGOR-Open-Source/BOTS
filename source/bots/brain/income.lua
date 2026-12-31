-- What Every Place Of The Map Is Worth To A Hero: What The Team Knows About The Camps Of The Jungle, What It Costs To Clear One, And What A Hero Earns There Or On A Lane In A Given Time

-- This File Runs In The Team's Brain, So That All Bots Go By The Same, And Nothing In It Weighs Gold Against Experience
-- "GetCamps" Returns The Same List Of Camps Each Time, Which Nobody Else May Change; Each Has These Fields, And Others That Only This File And "income_camps.lua" Use:
--     position, radius, chaseTime, chaseDistance, respawnInterval, maximumStacks, nextSpawnTime
--                     What "HoN.GetNeutralCamps" Tells
--     nearestLane     The Name Of The Lane That Is Nearest To It, And "laneDistance", How Far Away That Is, Or Nothing On A Map Without Lanes
--     creeps          Its Creeps As The Team Has Seen Them Last, Each As "clearing.DescribeCreep" Returns It, With "homeX" And "homeY" Where It Belongs And "seenTime"; Since Then They Have Got Back Health, And Gone Home
--     seenTime        When The Team Has Seen It Last, On The Clock Of The Match Like "nextSpawnTime", Or Nothing If It Never Has
--     isEmpty         TRUE If Nobody Is There As Far As The Team Can Know
--     isGuessed       TRUE If It Has Been Filled And Nobody Has Seen The Whole Group Since, So That It Holds Creeps That Nobody Knows; There Can Be Others In "creeps" As Well
--     stacks          How Many Groups Of Creeps It Holds, Which Is How Many It Takes At Least To Have All Those Creeps
--     groups          The Groups That Can Come Into It, Each As A List Of Kinds, Which Can Be Empty
--     shares          How Likely Each Of Them Is The One That Came Last, In The Same Order, Or Nothing Before The First One

local object = getfenv(0).object

object.income = {}

runfile '/bots/brain/income_camps.lua'

local attack, camps, clearing, income, map = object.attack, object.income.camps, object.clearing, object.income, object.map

local floor, huge, max, min = math.floor, math.huge, math.max, math.min

-- How Often The Team Looks How Strong Its Heroes Are, In Milliseconds
local describingInterval = 1000

-- A Hero Only Clears A Camp That It Would Survive Even If The Creeps Hit This Many Times As Hard As On Average
local safetyFactor = 1.25

-- The Creeps Of A Wave Come Into Sight Within This Share Of The Time From One Wave To The Next
local waveShare = 0.5

-- How Many Of The Last Waves Tell What A Wave Is Worth; There Are Siege Creeps In Only Some Of Them
local rememberedWaves = 8

-- Which Share Of The Creeps On A Lane The Heroes Of A Team Get The Last Hit On, Of Which Two Get No More Than One Alone, And Which Share Of Them Die While A Hero Is Near Enough For Their Experience
local hitShare, nearShare = 0.5, 0.8

-- For How Many Heroes And Places A Frame Looks Whether There Is Something To Do Ahead
local lookingCount = 10

-- What Takes Longer Than All Else That The Team's Brain Does: How Many Fights A Frame Plays Through, And How Many Ways It Measures, Ahead And At Most
local aheadCounts, mostCounts = { fights = 1, ways = 2 }, { fights = 2, ways = 4 }

-- Shares That Were Added Up Differ From One By Less Than This
local shareTolerance = 0.001

-- A Way That Was Measured Is Still Right If The Hero Is No Farther From Where It Was Then, In Game Units
local wayTolerance = 300

-- How Much Longer A Way Is Than The Straight Line, As Long As Nobody Has Measured It
local usualDetour = 1.3

local playingPlace, measuringPlace = 0, 0

-- How Much Of That Work This Frame Has Done Already
local workTime, workCounts = -1, {}

-- The Heroes Of The Team As They Are Now, By Their Unique IDs, Each With Its "description"
local fighters = {}

-- The Last Waves Of The Enemy On Each Lane, And The Next One That Its Spawner Told Of
local waves, toldWaves = {}, {}
local countedTime = -1

local ways = {}

function income.GetCamps()
    return camps.GetList()
end

-- Returns Whether This Frame Can Still Do Some Work That It Does No More Often Than These Tell, And Counts It Then
local function Spend(work, counts)
    local time = HoN.GetGameTime()

    if time ~= workTime then
        workTime, workCounts = time, { fights = 0, ways = 0 }
    end

    if workCounts[work] >= counts[work] then
        return false
    end

    workCounts[work] = workCounts[work] + 1

    return true
end

-----------------------------------------------------------------------------
-- What It Costs To Clear Them
-----------------------------------------------------------------------------

local function GetHeight(x, y)
    return HoN.GetGroundHeight(Vector3.Create(x, y)) or 0
end

-- Returns The Hero As It Was Described Last, With All Its Health, Since What It Has Now Counts Only When Somebody Asks
local function GetFighter(hero)
    local uniqueID, time = hero:GetUniqueID(), HoN.GetGameTime()
    local fighter = fighters[uniqueID]

    if fighter ~= nil and time < fighter.time + describingInterval then
        return fighter
    end

    local description = clearing.DescribeHero(hero, fighter ~= nil and fighter.description or nil)

    description.health = description.maximumHealth

    -- Another Hero Makes All Fights Of The Former One Worthless, But Where It Is Hardly Counts
    if fighter == nil or clearing.Compare(description, fighter.description) then
        fighter = { description = description }
        fighters[uniqueID] = fighter
    end

    fighter.time = time

    return fighter
end

-- Returns How The Fight Of A Hero With Some Creeps Of A Camp Ends, And What It Brings, Or Nothing If The Hero Cannot Win It
local function PlayContent(fighter, creeps, isNight)
    local description = fighter.description
    local Height = not creeps.isAnywhere and GetHeight or nil
    local ending = clearing.Play(description, creeps, { chaseTime = creeps.chaseTime, chaseDistance = creeps.chaseDistance, isNight = isNight, GetHeight = Height })

    if ending == nil then
        return nil
    end

    -- The Damage Of Each Hit Is A Matter Of Luck, And Nobody Can Tell Exactly When A Creep Turns Back, So The Hero Has To Win Even If The Creeps Hit Harder And None Of Them Turns Back
    local worstEnding = clearing.Play(description, creeps, { order = ending.order, isNight = isNight, harm = safetyFactor, GetHeight = Height })

    if worstEnding == nil then
        return nil
    end

    ending.gold, ending.experience, ending.creeps = 0, 0, creeps
    ending.neededHealth = description.health - worstEnding.lowestHealth

    for _, creep in ipairs(creeps) do
        ending.gold = ending.gold + creep.gold
        ending.experience = ending.experience + creep.experience[1]
    end

    return ending
end

-- Returns The Fight Of A Hero With Some Creeps That Can Be In A Camp, Which Can Still Have To Be Played Through
local function GetFight(hero, creeps)
    local uniqueID, fighter, isNight = hero:GetUniqueID(), GetFighter(hero), HoN.IsNight()
    local fight = creeps.fights[uniqueID]

    if fight == nil or fight.fighter ~= fighter or fight.isNight ~= isNight then
        local position = hero:GetPosition()
        -- Playing Through All Of Them Takes Time, So That Of The Hero As It Was Before Is The Answer Until Then
        local former = fight ~= nil and (fight.isPlayed and fight or fight.former) or nil

        -- A Fight That The Hero Won When It Was Stronger, Or While The Creeps Slept, Can Kill It Now, And One That It Lost When It Was Weaker Says Nothing
        if former ~= nil then
            local _, isWeaker = clearing.Compare(fighter.description, former.fighter.description)

            former = former.ending ~= nil and not isWeaker and (isNight or not former.isNight) and former or nil
        end

        fighter.description.x, fighter.description.y = position.x, position.y
        fight = { fighter = fighter, isNight = isNight, isPlayed = #creeps == 0, former = former }
        creeps.fights[uniqueID] = fight
    end

    return fight
end

local function PlayThrough(fight, creeps)
    fight.ending, fight.isPlayed, fight.former = PlayContent(fight.fighter, creeps, fight.isNight), true, nil
end

local function CanGetExperience(hero)
    local level = hero:GetLevel()

    return HoN.GetExperienceForLevel(level + 1) > HoN.GetExperienceForLevel(level)
end

-- Returns The Average Over All That A Camp Can Hold Of What A Hero With So Much Health Pays And Gets, Without "endings" If It Can Win None Of The Fights, And Whether That Is Only Because They Have Not Been Played Through Yet
-- The Sum Of The Shares Is How Likely Any Of The Contents Is There; "goneShares" Has How Likely Each Of Them Is There And Keeps Nobody Else From Coming Afterwards, And "goneShare" The Sum Of These
local function Average(hero, contents, contentShares, health)
    -- The Bots Cannot Use Abilities Yet, So Nothing Costs Mana
    local average = { duration = 0, healthCost = 0, manaCost = 0, gold = 0, experience = 0, endings = {}, shares = {}, goneShares = {}, goneShare = 0 }
    local totalShare, knownShare = 0, 0

    for index, creeps in ipairs(contents) do
        average.goneShares[index], totalShare = 0, totalShare + contentShares[index]

        -- A Group That Cannot Be There, Such As The One That Came Last, Is No Fight That The Hero Can Win
        if contentShares[index] > 0 then
            local fight = GetFight(hero, creeps)

            if fight.former ~= nil then
                fight = fight.former
            elseif not fight.isPlayed and Spend('fights', mostCounts) then
                PlayThrough(fight, creeps)
            end

            knownShare = knownShare + (fight.isPlayed and contentShares[index] or 0)

            if fight.ending ~= nil and fight.ending.neededHealth < health then
                table.insert(average.endings, fight.ending)
                table.insert(average.shares, contentShares[index])
                average.goneShares[index] = contentShares[index]
            elseif #creeps == 0 then
                average.goneShares[index] = contentShares[index]
            end
        end
    end

    for index, share in ipairs(average.goneShares) do
        average.goneShares[index] = share > 0 and share * totalShare / knownShare or 0
        average.goneShare = average.goneShare + average.goneShares[index]
    end

    for index, ending in ipairs(average.endings) do
        local share = average.shares[index] * totalShare / knownShare

        average.shares[index] = share
        average.duration = average.duration + ending.duration * share
        average.healthCost = average.healthCost + ending.healthCost * share
        average.gold = average.gold + ending.gold * share
        average.experience = average.experience + (CanGetExperience(hero) and ending.experience * share or 0)
    end

    return average, #average.endings == 0 and knownShare < totalShare - shareTolerance
end

-- Returns What It Costs A Hero To Clear A Camp By Itself, And What It Gets For It, Or Nothing If The Hero Cannot Do That And Live, Or If The Camp Is Empty
-- The Answer Has The "duration" In Milliseconds, From Where The Fight Begins; The "healthCost", Which Is How Much Less Health The Hero Has Afterwards; The "manaCost"; The "gold"; And The "experience"
-- Further "endings", A List Of The Fights Behind These Numbers, Each As "clearing.Play" Returns It, With Its "creeps", And More Than One Only For A Camp That Is Guessed; And "shares", How Likely Each Of Them Is
-- "duration" And "healthCost" Are Those Of The Hero With All Its Health, While Whoever Has Lost Some Gets More Of It Back On The Way; Whether It Lives Is Told For The Health That It Has Now
-- What The Hero Has Only Lent, From A Well, A Rune, A Potion, Or A Friend, Does Not Count, And Neither Does Anybody Else Who Hits The Creeps Or The Hero, Such As A Hero Of The Enemy
-- After A Hero Has Got Stronger, It Takes A Few Seconds Until The Answer Goes By That; Once It Is Weaker, The Answer Does So Within A Second
-- No Frame Plays Through More Than A Few Fights, So Whoever Asks For Many At Once After A Hero Has Got Weaker Can Get Nothing, And TRUE As A Second Answer: Then Nobody Knows Yet Whether The Hero Can Do It; Of A Camp That Is Guessed, The Answer Can Leave Out Some Of The Groups Until Then
-- The Answer Knows Only This Camp: Where Another One Is Near, Its Creeps Can Join The Fight And Kill A Hero That Is Told To Live, So Whoever Asks Has To Keep The Hero Out Of Their Reach, Or Must Not Go By The Answer
-- If The Camp "isGuessed", So Is The Answer: Each Number Is The Average Over All That The Camp Can Hold, Where A Group That Is Too Strong Costs And Brings Nothing, Since The Hero Leaves It Alone
function income.GetClearing(hero, camp)
    if not hero:IsAlive() then
        return nil
    end

    local contents, shares = camps.GetContents(camp)
    local average, isUnknown = Average(hero, contents, shares, hero:GetHealth())

    if #average.endings == 0 then
        return nil, isUnknown
    end

    average.isGuessed = camp.isGuessed

    return average, false
end

-----------------------------------------------------------------------------
-- What A Hero Earns
-----------------------------------------------------------------------------

-- Returns How Far A Hero Has To Walk To A Position, Whose Name Tells It Apart From Others; If This Frame Has Measured Enough Ways Already, That Is No More Than An Estimate
local function GetWayLength(hero, name, position, counts)
    local uniqueID, heroPosition = hero:GetUniqueID(), hero:GetPosition()

    ways[uniqueID] = ways[uniqueID] or {}

    local way = ways[uniqueID][name]
    local movedDistance = way ~= nil and Vector3.Distance2D(way.from, heroPosition) + Vector3.Distance2D(way.to, position) or huge

    if movedDistance > wayTolerance and Spend('ways', counts) then
        way, movedDistance = { from = heroPosition, to = position, length = HoN.GetPathLength(heroPosition, position) or Vector3.Distance2D(heroPosition, position) }, 0
        ways[uniqueID][name] = way
    end

    if way == nil then
        return usualDetour * Vector3.Distance2D(heroPosition, position)
    end

    -- The Hero Could Walk Back To Where It Was
    return way.length + (movedDistance > wayTolerance and movedDistance or 0)
end

-- Returns How Long A Hero Walks To A Position, In Milliseconds
local function GetWayDuration(hero, name, position)
    return GetWayLength(hero, name, position, mostCounts) / GetFighter(hero).description.speed * 1000
end

-- Notes The Creeps Of The Enemy On The Lanes That The Team Has Seen For The First Time Since The Last Look
local function CountWaves()
    local hero, heroCount
    local newestTime = countedTime

    for _, creep in pairs(map.GetCreeps()) do
        if not creep.isOwn and creep.firstTime > countedTime then
            if hero == nil then
                hero, heroCount = camps.FindHero()
            end

            local lane = creep.lane.name
            local gold, experience = attack.GetBounty(creep.unit)

            waves[lane] = waves[lane] or {}

            local list = waves[lane]
            local wave = list[#list]

            if wave == nil or creep.firstTime - wave.time > waveShare * HoN.GetCreepWaveSpawnInterval() then
                wave = { time = creep.firstTime, gold = 0, experience = {} }
                table.insert(list, wave)

                if #list > rememberedWaves then
                    table.remove(list, 1)
                end
            end

            wave.gold = wave.gold + gold

            for count = 1, heroCount or 0 do
                -- The Game Tells What A Death Brings Only For A Creep In Sight
                local shared = creep.unit:GetHealth() ~= nil and creep.unit:GetDeathExperience(hero, count) or nil

                wave.experience[count] = (wave.experience[count] or 0) + (shared ~= nil and shared.killed or experience / count)
            end

            newestTime = max(newestTime, creep.firstTime)
        end
    end

    countedTime = newestTime
end

-- Returns What The Definitions Tell Of The Next Wave Of The Enemy On A Lane, As A List Of Waves, Which Is Empty If None Will Come
local function GetToldWaves(lane)
    local time, told = HoN.GetMatchTime(), toldWaves[lane]

    -- Before The Heroes Stand On The Map, Nobody Tells What Will Come
    if told ~= nil and #told > 0 and time < told.time + HoN.GetCreepWaveSpawnInterval() then
        return told
    end

    local _, heroCount = camps.FindHero()

    told = { time = time }
    toldWaves[lane] = told

    for _, spawner in ipairs(HoN.GetCreepSpawners()) do
        if spawner.lane == lane and spawner.team ~= object:GetTeam() and spawner.creeps ~= nil then
            local wave = { gold = 0, experience = {} }

            for _, creeps in ipairs(spawner.creeps) do
                local gold, experience = attack.GetKindBounty(creeps.name, creeps.level)

                wave.gold = wave.gold + creeps.count * gold

                for count = 1, heroCount do
                    wave.experience[count] = (wave.experience[count] or 0) + creeps.count * experience / count
                end
            end

            table.insert(told, wave)
        end
    end

    return told
end

-- Returns What A Wave Of The Enemy On A Lane Is Worth On Average, And The Experience Of It For Each Of So Many Heroes; Until The Team Has Seen One, The Next One Counts
local function GetWaveWorth(lane, count)
    local list = waves[lane] or GetToldWaves(lane)
    local gold, experience = 0, 0

    for _, wave in ipairs(list) do
        gold = gold + wave.gold / #list
        experience = experience + (wave.experience[count] or 0) / #list
    end

    return gold, experience
end

-- Returns How Long It Takes Until The First Creeps Of The Match Fight On A Lane, In Milliseconds
local function GetTimeUntilFight(hero, lane, meeting)
    if waves[lane] ~= nil then
        return 0
    end

    -- A Creep Walks About As Fast As A Hero
    local walkingTime = map.GetLaneDistance(lane, meeting) / hero:GetMoveSpeed() * 1000
    local matchTime = HoN.GetMatchTime()

    return max(0, matchTime > 0 and walkingTime - matchTime or walkingTime + (HoN.GetTimeUntilCreepWaveSpawn() or huge) * 1000)
end

local function GetLaneEarnings(hero, lane, duration, count)
    local meeting = map.GetCreepMeeting(lane)

    if meeting == nil then
        return nil
    end

    local present = max(0, duration - max(GetWayDuration(hero, lane, meeting), GetTimeUntilFight(hero, lane, meeting)))
    local waveCount = present / HoN.GetCreepWaveSpawnInterval()
    local gold, experience = GetWaveWorth(lane, count)

    return {
        gold = waveCount * gold * hitShare / count,
        experience = CanGetExperience(hero) and waveCount * experience * nearShare or 0,
        isGuessed = false
    }
end

-- Adds What A Hero Gets In A Camp From A Time On Until Another
local function AddFights(earnings, hero, average, startTime, endTime, count)
    for place, ending in ipairs(average.endings) do
        for index, creep in ipairs(ending.creeps) do
            if startTime + ending.deathTimes[index] <= endTime then
                earnings.gold = earnings.gold + creep.gold * average.shares[place] / count
                earnings.experience = earnings.experience + (CanGetExperience(hero) and creep.experience[count] * average.shares[place] or 0)
            end
        end
    end
end

-- Returns How Likely Each Group Of A Camp Has Come Last And Is Gone After Some Fights, Since One That Is Too Strong For The Hero Stays
local function GetGoneShares(camp, contents, average)
    -- The Team Knew Who Was There
    if contents.places == nil then
        return camp.shares
    end

    local shares = {}

    for place = 1, #camp.groups do
        shares[place] = 0
    end

    for index, place in ipairs(contents.places) do
        shares[place] = average.goneShares[index]
    end

    return shares
end

local function GetCampEarnings(hero, camp, duration, count)
    local earnings = { gold = 0, experience = 0, isGuessed = camp.isGuessed }
    local time, health = GetWayDuration(hero, camp, camp.position), hero:GetHealth()
    local contents, shares = camps.GetContents(camp)
    local average, isUnknown = Average(hero, contents, shares, health)
    local description = GetFighter(hero).description

    -- Whatever Is Still There When The Minute Is Full Keeps The Camp From Being Filled, And So Does The Hero Itself, Which Waits Outside And Then Walks In
    local walkingTime = camp.radius / description.speed * 1000
    local clearedTime = -huge

    -- Adds The Fights That The Hero Can Win Next, After Which It Goes On Only Where Nobody Is Left
    local function Fight(startTime)
        AddFights(earnings, hero, average, startTime, duration, count)
        time, health = startTime + average.duration / average.goneShare, health - average.healthCost / average.goneShare
        clearedTime = time + walkingTime
    end

    if #average.endings > 0 then
        Fight(time)
    elseif average.goneShare == 0 or isUnknown then
        -- The Creeps Stay There, And Keep Others From Coming
        return earnings, isUnknown
    end

    if camp.nextSpawnTime == nil or camp.respawnInterval == nil then
        return earnings, false
    end

    local fillTime, formerTime = camp.nextSpawnTime - HoN.GetMatchTime(), time

    while fillTime < duration do
        if fillTime >= clearedTime then
            -- A Hero That Is Still On Its Way Then Finds The Camp Full
            local startTime = max(fillTime + walkingTime, time)

            health = min(description.maximumHealth, health + (startTime - formerTime) / 1000 * description.healthRegen)
            shares = camps.GetNextShares(camp, GetGoneShares(camp, contents, average))
            contents = camps.GetFillings(camp)
            average, isUnknown = Average(hero, contents, shares, health)

            if average.goneShare == 0 or isUnknown then
                return earnings, isUnknown
            end

            Fight(startTime)
            earnings.isGuessed, formerTime = true, time
        end

        fillTime = fillTime + camp.respawnInterval
    end

    return earnings, false
end

-- Returns How Many Other Heroes Of The Team Are Where They Would Share What A Hero Gets At A Place
local function CountAllies(hero, place)
    local position = type(place) == 'string' and map.GetCreepMeeting(place) or place.position
    local count = 0

    for uniqueID, ally in pairs(HoN.GetHeroes(object:GetTeam())) do
        local allyPosition = ally:IsAlive() and ally:GetPosition() or nil
        local isThere = position ~= nil and allyPosition ~= nil and Vector3.Distance2D(position, allyPosition) <= HoN.GetExperienceRange()

        if ally ~= hero and (object.lanes[uniqueID] == place or object.lanes[uniqueID] == nil and isThere or type(place) == 'table' and isThere) then
            count = count + 1
        end
    end

    return count
end

-- Returns The "gold" And The "experience" That A Hero Gets In The Next So Many Seconds If It Goes Now To A Place, Which Is The Name Of A Lane Or One Of The Camps, Or Nothing For A Dead Hero And For A Lane That There Is Not
-- "isGuessed" Is TRUE If The Hero Would Fight Creeps That Nobody Has Seen Yet; Where Nobody Has Measured The Way Yet, An Estimate Of It Counts
-- The Second Answer Is TRUE If Nobody Knows Yet Whether The Hero Can Win The Next Fight In The Camp, As That Of "GetClearing" Is; That Fight And Those After It Bring Nothing Until Then
-- A Group That Is Too Strong For The Hero Stays And Keeps All Others From Coming, So The Later Fights In A Camp Count Only As Far As The Hero Has Won Those Before
-- In A Camp, It Goes By The Same Fights As "GetClearing", So What That Does Not Reckon With, Such As The Creeps Of A Near Camp, Can Kill The Hero Here As Well
-- Without "allyCount", All Heroes Share Who Are There Now, Or Whose Lane It Is; In A Camp, The Hero Still Has To Win The Fight By Itself
function income.GetEarnings(hero, place, seconds, allyCount)
    local count = 1 + (allyCount or CountAllies(hero, place))

    if not hero:IsAlive() then
        return nil
    elseif type(place) == 'string' then
        return GetLaneEarnings(hero, place, seconds * 1000, count)
    end

    return GetCampEarnings(hero, place, seconds * 1000, count)
end

-----------------------------------------------------------------------------
-- The Work Of A Frame
-----------------------------------------------------------------------------

-- Returns The Heroes Of The Bots That Are Alive, In The Same Order Each Time
local function FindHeroes()
    local heroes = {}

    for _, hero in pairs(HoN.GetHeroes(object:GetTeam())) do
        if hero:IsBotControlled() and hero:IsAlive() then
            table.insert(heroes, hero)
        end
    end

    table.sort(heroes, function(first, second) return first:GetUniqueID() < second:GetUniqueID() end)

    return heroes
end

-- Measures The Ways Of The Bots Again That Somebody Has Asked For, As Far As The Heroes Have Moved Since
local function MeasureAhead(heroes)
    local list, lanes = camps.GetList(), map.GetLanes()
    local count = #list + #lanes

    for _ = 1, count > 0 and #heroes > 0 and lookingCount or 0 do
        measuringPlace = measuringPlace % (#heroes * count) + 1

        local hero, index = heroes[floor((measuringPlace - 1) / count) + 1], (measuringPlace - 1) % count + 1
        local name = list[index] or lanes[index - #list]
        local position = list[index] ~= nil and name.position or map.GetCreepMeeting(name)

        if position ~= nil and ways[hero:GetUniqueID()] ~= nil and ways[hero:GetUniqueID()][name] ~= nil then
            GetWayLength(hero, name, position, aheadCounts)
        end
    end
end

-- Plays Through A Fight For One Of The Bots, If Something Has Changed Since The Last One, So That Hardly Anybody Who Asks Has To Wait For It
local function PlayAhead(heroes)
    local list = camps.GetList()

    for _ = 1, #heroes > 0 and #list > 0 and lookingCount or 0 do
        playingPlace = playingPlace % (#heroes * #list) + 1

        local hero = heroes[floor((playingPlace - 1) / #list) + 1]
        local camp = list[(playingPlace - 1) % #list + 1]

        -- Whoever Is There Now Comes First
        for _, contents in ipairs { (camps.GetContents(camp)), camps.GetFillings(camp) } do
            for _, creeps in ipairs(contents) do
                local fight = GetFight(hero, creeps)

                if not fight.isPlayed then
                    if not Spend('fights', aheadCounts) then
                        -- The Next Frame Goes On With This Camp
                        playingPlace = playingPlace - 1

                        return
                    end

                    PlayThrough(fight, creeps)
                end
            end
        end
    end
end

-- Looks At What Has Changed, And Works Ahead
function income.Update()
    -- Before That, No Hero Stands On The Map
    if camps.FindHero() ~= nil then
        CountWaves()
        camps.Update()

        -- Reading A Definition Takes About As Long As A Fight
        if not camps.ReadNext() then
            local heroes = FindHeroes()

            MeasureAhead(heroes)
            PlayAhead(heroes)
        end
    end
end
