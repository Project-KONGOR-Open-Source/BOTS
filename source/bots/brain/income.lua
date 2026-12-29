-- What Every Place Of The Map Is Worth To A Hero: What The Team Knows About The Camps Of The Jungle, What It Costs To Clear One, And What A Hero Earns There Or On A Lane In A Given Time

-- This File Runs In The Team's Brain, So That All Bots Go By The Same, And Nothing In It Weighs Gold Against Experience
-- "GetCamps" Returns The Same List Of Camps Each Time, Which Nobody Else May Change; Each Has These Fields, And Others That Only This File And "income_camps.lua" Use:
--     position, radius, chaseTime, chaseDistance, respawnInterval, maximumStacks, nextSpawnTime
--                     What "HoN.GetNeutralCamps" Tells
--     nearestLane     The Name Of The Lane That Is Nearest To It, And "laneDistance", How Far Away That Is, Or Nothing On A Map Without Lanes
--     creeps          Its Creeps As The Team Has Seen Them Last, Each As "clearing.DescribeCreep" Returns It, With "homeX" And "homeY" Where It Belongs And "seenTime"; Since Then They Have Got Back Health, And Gone Home
--     seenTime        When The Team Has Seen It Last, On The Clock Of The Match Like "nextSpawnTime", Or Nothing If It Never Has
--     isEmpty         TRUE If Nobody Is There As Far As The Team Can Know
--     isGuessed       TRUE If It Has Been Filled And Nobody Has Seen All Of It Since, So That It Holds Creeps That Nobody Knows; There Can Be Others In "creeps" As Well
--     stacks          How Many Groups Of Creeps It Holds; Groups That Were There Together When The Team Saw Them First Count As One
--     groups          The Different Groups That The Team Has Seen In It In This Match, From Which It Guesses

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

-- For How Many Heroes And Camps A Frame Looks Whether There Is A Fight To Play Through
local lookingCount = 10

-- A Way That Was Measured Is Still Right If The Hero Is No Farther From Where It Was Then, In Game Units
local wayTolerance = 300

local playingPlace = 0

-- The Heroes Of The Team As They Are Now, By Their Unique IDs, Each With Its "description"
local fighters = {}

-- The Last Waves Of Each Lane, For Both Teams
local waves = {}
local countedTime = -1

local ways = {}

function income.GetCamps()
    return camps.GetList()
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
local function PlayGroup(fighter, creeps, camp)
    local description, isNight = fighter.description, HoN.IsNight()
    local ending = clearing.Play(description, creeps, { chaseTime = camp.chaseTime, chaseDistance = camp.chaseDistance, isNight = isNight, GetHeight = GetHeight })

    if ending == nil then
        return nil
    end

    -- The Damage Of Each Hit Is A Matter Of Luck, And Nobody Can Tell Exactly When A Creep Turns Back, So The Hero Has To Win Even If The Creeps Hit Harder And None Of Them Turns Back
    local worstEnding = clearing.Play(description, creeps, { order = ending.order, isNight = isNight, harm = safetyFactor, GetHeight = GetHeight })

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

-- Returns The Fights Of A Hero With All That A Camp Can Hold, Of Which Some Can Still Have To Be Played Through
local function GetFights(hero, camp)
    local uniqueID, fighter, isNight = hero:GetUniqueID(), GetFighter(hero), HoN.IsNight()

    camp.clearings = camp.clearings or {}

    local fights = camp.clearings[uniqueID]

    if fights == nil or fights.fighter ~= fighter or fights.campVersion ~= camp.version or fights.isNight ~= isNight then
        local position, former = hero:GetPosition(), nil

        -- Playing Through All Of Them Takes Time, So Those Of The Hero As It Was Before Are The Answer Until Then, Unless There Are Other Creeps Now
        if fights ~= nil and fights.campVersion == camp.version then
            former = fights.playedCount == #fights.contents and fights or fights.former
        end

        -- A Fight That The Hero Won When It Was Stronger, Or While The Creeps Slept, Can Kill It Now
        if former ~= nil then
            local _, isWeaker = clearing.Compare(fighter.description, former.fighter.description)

            former = not isWeaker and (isNight or not former.isNight) and former or nil
        end

        fighter.description.x, fighter.description.y = position.x, position.y
        fights = { fighter = fighter, campVersion = camp.version, isNight = isNight, contents = camps.GetContents(camp), endings = {}, playedCount = 0 }
        fights.former = #fights.contents > 0 and former or nil
        camp.clearings[uniqueID] = fights
    end

    return fights
end

-- Plays Through The Next Of These Fights, And Returns Whether There Was One Left
local function PlayNext(fights, camp)
    if fights.playedCount == #fights.contents then
        return false
    end

    fights.playedCount = fights.playedCount + 1
    table.insert(fights.endings, PlayGroup(fights.fighter, fights.contents[fights.playedCount], camp))

    if fights.playedCount == #fights.contents then
        fights.former = nil
    end

    return true
end

-- Returns A Camp As It Is Once It Has Been Filled Again, When It Can Hold Any Of Its Groups
local function GetRefilled(camp)
    local refilled = camp.refilled

    if refilled == nil or refilled.groups ~= camp.groups then
        refilled = { isGuessed = true, creeps = {}, groups = camp.groups, chaseTime = camp.chaseTime, chaseDistance = camp.chaseDistance }
        camp.refilled = refilled
    end

    return refilled
end

-- Returns What The Team Knows Of The Creeps In A Camp Now, Which Is No More Than What It Knows Of Those That Come Next If It Has Seen None Of Them
local function GetPresent(camp)
    return camp.isGuessed and #camp.creeps == 0 and GetRefilled(camp) or camp
end

local function CanGetExperience(hero)
    local level = hero:GetLevel()

    return HoN.GetExperienceForLevel(level + 1) > HoN.GetExperienceForLevel(level)
end

-- Returns The Average Over All That A Camp Can Hold Of What A Hero With So Much Health Pays And Gets, Or Nothing If It Can Win None Of The Fights
local function Average(hero, camp, health)
    local fights = GetFights(hero, camp)

    if fights.former ~= nil then
        fights = fights.former
    else
        while PlayNext(fights, camp) do end
    end

    -- The Bots Cannot Use Abilities Yet, So Nothing Costs Mana
    local share = 1 / #fights.contents
    local average = { duration = 0, healthCost = 0, manaCost = 0, gold = 0, experience = 0, isGuessed = camp.isGuessed, endings = {}, share = share }

    for _, ending in ipairs(fights.endings) do
        if ending.neededHealth < health then
            average.duration = average.duration + ending.duration * share
            average.healthCost = average.healthCost + ending.healthCost * share
            average.gold = average.gold + ending.gold * share
            average.experience = average.experience + (CanGetExperience(hero) and ending.experience * share or 0)
            table.insert(average.endings, ending)
        end
    end

    return #average.endings > 0 and average or nil
end

-- Returns What It Costs A Hero To Clear A Camp By Itself, And What It Gets For It, Or Nothing If The Hero Cannot Do That And Live, If The Camp Is Empty, Or If The Team Has Never Seen What It Can Hold
-- The Answer Has The "duration" In Milliseconds, From Where The Fight Begins; The "healthCost", Which Is How Much Less Health The Hero Has Afterwards; The "manaCost"; The "gold"; And The "experience"
-- Further "endings", A List Of The Fights Behind These Numbers, Each As "clearing.Play" Returns It, With Its "creeps", And More Than One Only For A Camp That Is Guessed; And "share", How Likely Each Of Them Is
-- "duration" And "healthCost" Are Those Of The Hero With All Its Health, While Whoever Has Lost Some Gets More Of It Back On The Way; Whether It Lives Is Told For The Health That It Has Now
-- What The Hero Has Only Lent, From A Well, A Rune, A Potion, Or A Friend, Does Not Count, And Neither Does Anybody Else Who Hits The Creeps
-- After A Hero Has Got Stronger, It Takes A Few Seconds Until The Answer Goes By That; Once It Is Weaker, The Answer Does So Within A Second
-- Where Two Camps Are Near Each Other, The Creeps Of The One Can Join The Fight Of A Hero Who Stands Between Them, Which The Answer Does Not Reckon With
-- If The Camp "isGuessed", So Is The Answer: Each Number Is The Average Over All That The Camp Can Hold, Where A Group That Is Too Strong Costs And Brings Nothing, Since The Hero Leaves It Alone
function income.GetClearing(hero, camp)
    return hero:IsAlive() and Average(hero, GetPresent(camp), hero:GetHealth()) or nil
end

-----------------------------------------------------------------------------
-- What A Hero Earns
-----------------------------------------------------------------------------

-- Returns How Long A Hero Walks To A Position, In Milliseconds
local function GetWayDuration(hero, name, position)
    local uniqueID, heroPosition = hero:GetUniqueID(), hero:GetPosition()

    ways[uniqueID] = ways[uniqueID] or {}

    local way = ways[uniqueID][name]

    -- Looking For A Long Way Takes Time
    if way == nil or Vector3.Distance2D(way.from, heroPosition) > wayTolerance or Vector3.Distance2D(way.to, position) > wayTolerance then
        way = { from = heroPosition, to = position, length = HoN.GetPathLength(heroPosition, position) or Vector3.Distance2D(heroPosition, position) }
        ways[uniqueID][name] = way
    end

    return way.length / GetFighter(hero).description.speed * 1000
end

-- Notes The Creeps Of The Lanes That The Team Has Seen For The First Time Since The Last Look
local function CountWaves()
    local hero, heroCount
    local newestTime = countedTime

    for _, creep in pairs(map.GetCreeps()) do
        if creep.firstTime > countedTime then
            if hero == nil then
                hero, heroCount = camps.FindHero()
            end

            local side = creep.isOwn and 'own' or 'enemy'
            local lane = creep.lane.name
            local gold, experience = attack.GetBounty(creep.unit)

            waves[lane] = waves[lane] or { own = {}, enemy = {} }

            local list = waves[lane][side]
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
                -- The Game Tells What A Death Brings Only For An Enemy In Sight
                local shared = not creep.isOwn and creep.unit:GetHealth() ~= nil and creep.unit:GetDeathExperience(hero, count) or nil

                wave.experience[count] = (wave.experience[count] or 0) + (shared ~= nil and shared.killed or experience / count)
            end

            newestTime = max(newestTime, creep.firstTime)
        end
    end

    countedTime = newestTime
end

-- Returns What A Wave Of The Enemy On A Lane Is Worth On Average, And The Experience Of It For Each Of So Many Heroes; Until One Has Been Seen, It Is As Good As One Of The Team's Own
local function GetWaveWorth(lane, count)
    local sides = waves[lane]
    local list = sides ~= nil and (#sides.enemy > 0 and sides.enemy or sides.own) or {}
    local gold, experience = 0, 0

    for _, wave in ipairs(list) do
        gold = gold + wave.gold / #list
        experience = experience + (wave.experience[count] or 0) / #list
    end

    return gold, experience
end

-- Returns How Long It Takes Until The First Creeps Of The Match Fight On A Lane, In Milliseconds
local function GetTimeUntilFight(hero, lane, meeting)
    if waves[lane] ~= nil and #waves[lane].enemy > 0 then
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
    for _, ending in ipairs(average.endings) do
        for index, creep in ipairs(ending.creeps) do
            if startTime + ending.deathTimes[index] <= endTime then
                earnings.gold = earnings.gold + creep.gold * average.share / count
                earnings.experience = earnings.experience + (CanGetExperience(hero) and creep.experience[count] * average.share or 0)
            end
        end
    end
end

local function GetCampEarnings(hero, camp, duration, count)
    local earnings = { gold = 0, experience = 0, isGuessed = camp.isGuessed }
    local time, health = GetWayDuration(hero, camp, camp.position), hero:GetHealth()
    local average, description = Average(hero, GetPresent(camp), health), GetFighter(hero).description

    -- Whatever Is Still There When The Minute Is Full Keeps The Camp From Being Filled, And So Does The Hero Itself, Which Waits Outside And Then Walks In
    local walkingTime = camp.radius / description.speed * 1000
    local clearedTime = -huge

    if average ~= nil then
        AddFights(earnings, hero, average, time, duration, count)
        time, health = time + average.duration, health - average.healthCost
        clearedTime = time + walkingTime
    elseif not camp.isEmpty then
        -- The Creeps Stay There, And Keep Others From Coming
        return earnings
    end

    if camp.nextSpawnTime == nil or camp.respawnInterval == nil then
        return earnings
    end

    local refilled = GetRefilled(camp)
    local fillTime, formerTime = camp.nextSpawnTime - HoN.GetMatchTime(), time

    while fillTime < duration do
        if fillTime >= clearedTime then
            -- A Hero That Is Still On Its Way Then Finds The Camp Full
            local startTime = max(fillTime + walkingTime, time)

            health = min(description.maximumHealth, health + (startTime - formerTime) / 1000 * description.healthRegen)
            average = Average(hero, refilled, health)

            if average == nil then
                break
            end

            AddFights(earnings, hero, average, startTime, duration, count)
            time, health = startTime + average.duration, health - average.healthCost
            clearedTime = time + walkingTime
            earnings.isGuessed, formerTime = true, time
        end

        fillTime = fillTime + camp.respawnInterval
    end

    return earnings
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
-- "isGuessed" Is TRUE If The Hero Would Fight Creeps That Nobody Has Seen Yet; What Nobody In The Team Has Ever Seen Counts Nothing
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

-- Plays Through One Fight For One Of The Bots, If Something Has Changed Since The Last One, So That Hardly Anybody Who Asks Has To Wait For It
local function PlayAhead()
    local uniqueIDs, heroes = {}, {}

    for uniqueID, hero in pairs(HoN.GetHeroes(object:GetTeam())) do
        if hero:IsBotControlled() and hero:IsAlive() then
            table.insert(uniqueIDs, uniqueID)
            heroes[uniqueID] = hero
        end
    end

    table.sort(uniqueIDs)

    local list = camps.GetList()

    for _ = 1, #uniqueIDs > 0 and #list > 0 and lookingCount or 0 do
        playingPlace = playingPlace % (#uniqueIDs * #list) + 1

        local hero = heroes[uniqueIDs[floor((playingPlace - 1) / #list) + 1]]
        local camp = list[(playingPlace - 1) % #list + 1]
        local present, refilled = GetPresent(camp), GetRefilled(camp)

        if PlayNext(GetFights(hero, present), present) or PlayNext(GetFights(hero, refilled), refilled) then
            -- There Can Be More To Play Through For This Camp
            playingPlace = playingPlace - 1

            return
        end
    end
end

-- Looks At What Has Changed, And Works Ahead
function income.Update()
    -- Before That, No Hero Stands On The Map
    if camps.FindHero() ~= nil then
        CountWaves()
        camps.Update()
        PlayAhead()
    end
end
