-- What Is Worth Seeing For A Team, Where That Is On The Map, And How Much Of It Is Seen Without Any Ward

-- This File Belongs To "vision.lua", Whose Head Tells What The Rest Of The Brain May Ask
-- "Collect" Returns A Survey: The Points Of The Map That Somebody Could Want To See, And The Subjects That They Belong To
-- "Weigh" Returns What The Subjects Of A Survey Are Worth To A Team At The Moment, And "WeighHidden" Does The Same For What A Ward Of Revelation Could Show; Both Return A Table With These Lists:
--     subjectOf       For Each Point The Number Of Its Subject; The Points Of A Subject Follow Each Other
--     needs           For Each Point Which Share Of Its Subject Somebody Sees Who Sees This Point, Less What Is Seen Already
--     worths          For Each Subject What It Is Worth To See All Of It, In Gold
--     filled          For Each Subject Which Share Of It Is Seen Already
-- "GetUse" Returns Which Share Of Its Worth A Subject Brings When So Much Of It Is Seen; It Never Rises Faster For More Than For Less, So That No Ward Makes Another One Better
--
-- Each Is Asked For A Side, Which Is "own" For The Bot's Team And "enemy" For What The Other Team Would Think, As Far As The Bot's Team Can Know That

local object = getfenv(0).object
local enemyTeam = object:GetTeam() == HoN.GetLegionTeam() and HoN.GetHellbourneTeam() or HoN.GetLegionTeam()
local knowledge, map, memory = object.knowledge, object.map, object.memory
local wards = object.vision.wards

local subjects = {}

object.vision.subjects = subjects

local sides = { [object:GetTeam()] = 'own', [enemyTeam] = 'enemy' }

local floor, huge, max, min = math.floor, math.huge, math.max, math.min
local Distance2D = Vector3.Distance2D

-- What "HoN.GetUnitsInRadius" Is Asked For
local buildings, alive = 0x02, 0x20

-- What It Is Worth In Gold To See Something For As Long As A Ward Of Sight Stands; These Are Estimates, Which Whole Matches Have To Correct
subjects.weights = {
    -- For Less Than This, Nobody Has To Walk Anywhere: A Ward Costs Gold As Well, And Whoever Brings It Earns Nothing On The Way
    least = 10,

    -- All The Ways To One Lane: A Hero Who Sees An Enemy Come In Time Does Not Die, And A Death Costs The Gold Of The Kill, The Hero's Own Gold, And Its Time; One Ward In A Few Saves A Hero
    way = 150,

    -- All The Places Of Runes Together, When The Next Runes Are Just About To Appear: The Team Knows Which Rune Is Where, And Who Comes For It
    -- The Longer They Still Take, The Less Of Them The Ward Shows, Down To Nothing When They Come After Its End, Or Never
    rune = 150,

    -- One Boss, Once The Heroes Are Strong Enough For It: It Is Worth More Than Anything Else On The Map, But Hardly Anybody Goes There In The Time Of One Ward
    boss = 150,

    -- One Camp Of The Enemy, For A Team That Is Far Ahead: It Can Kill Whoever Clears The Camp; A Team That Is Far Behind Dares Not Go There
    enemyCamp = 40,

    -- One Camp Of The Own Side, For A Team That Is Far Behind: Its Heroes Have Only Their Jungle Left, And The Enemy Comes To Kill Them There; A Team That Is Far Ahead Has Nothing To Fear
    ownCamp = 40,

    -- A Camp Of The Enemy That Stays Empty Because The Ward Stands In It: The Enemy Loses What It Holds, But Soon Knows Where The Ward Is
    closedCamp = 30,

    -- A Lane On Which An Enemy Is Who Can Turn Invisible: It Comes Unseen, And Gets Away From Fights That It Has Lost
    hidden = 150
}

local weights = subjects.weights

-- How Many Levels A Team Has To Be Ahead On Average To Count As Far Ahead: With So Many, Each Of Its Heroes Has One More Level Of All Its Basic Abilities, And Wins Nearly Every Fight
local farAhead = 3

-- From Which Level On Heroes Think Of A Boss, And From Which On They Can Surely Kill It: They Learn Their Strongest Ability At The First, And Have All Of It At The Second
local earliestBossLevel, surestBossLevel = 6, 16

-- How Many Of Its Best Places The Enemy Is Taken To Have Warded, Spread Over The Places By What They Are Worth To It
local expectedWards = 2

-- How Far Before The End Of A Way An Enemy Has To Be Seen: Nearer Than The First, It Is Too Late To Get Away, And Farther Than The Last, It Can Still Go Anywhere; Between The Two In The Middle, It Is Best
local nearestWarning, nearestGoodWarning, farthestGoodWarning, farthestWarning = 700, 1500, 3000, 5000

-- How Far Apart The Points On A Way Are, And How Much Of It Somebody Has To See To Notice Whoever Walks There
local pointInterval, neededStretch = 300, 1000

-- Seeing More Of A Way Than That Still Tells Whether The Enemy Goes On Or Turns Off, Which Is Worth This Part As Much, Up To This Many Times The Needed Stretch More
local extraUse, extraStretches = 0.2, 2

-- An Enemy Comes More Likely From A Near Place Than From A Far One, But From All That Are Nearer Than This Equally Likely
local nearOrigin = 2000

-- Whether A Point Is Seen Is Remembered For Squares Of This Size, As A Mean Of About The Last Looks, So What Was Seen Once Fades Within A Few Minutes
local cellSize, rememberedLooks = 128, 90

-- How Far From The Place Where The Creeps Meet The Heroes Of A Lane Stand
local laneReach = 400

-- How Far Around A Place Without Walkable Ground Such Ground Is Looked For, And In Which Steps
local groundReach, groundStep = 1500, 100

-- How Far Along Its Lane The Creeps Have Met On Average Of Late, By The Names Of The Lanes
local meetings = {}

-- How Much Longer The Way To A Camp Has To Be For One Team Than For The Other Before The Camp Belongs To The Other
local clearlyFarther = 1.2

-- The Squares Of The Newest Survey, Each With How Often The Team Sees It Without A Ward Or A Building
local cells = {}

-- The Lane On Which The Team Has Last Seen Each Enemy, By The Name Of The Hero
local enemyLanes = {}

-- Which Side A Camp Belongs To, By Its Place
local campSides = {}

-- How Far The Buildings See, By The Names Of Their Definitions
local sightRanges = {}

-- Where The Heroes Of Each Side Come From
local homes = {}

-- Returns The Nearest Place Where A Hero Can Stand, Or Nothing; With "goal", It Is One From Which It Can Walk There, Since There Are Gaps Between Buildings That Nobody Can Leave
local function FindGround(position, goal, Work)
    local function IsGround(place)
        local isGround = HoN.IsWalkable(place)

        if isGround and goal ~= nil then
            isGround = HoN.GetPathLength(place, goal) ~= nil
            Work(400)
        end

        return isGround
    end

    if IsGround(position) then
        return position
    end

    for distance = groundStep, groundReach, groundStep do
        for angle = 0, 330, 30 do
            local place = position + Vector3.Create(math.cos(math.rad(angle)), math.sin(math.rad(angle))) * distance

            if IsGround(place) then
                return place
            end
        end
    end
end

-- Finds Out Where The Heroes Of Both Sides Come From
function subjects.FindHomes(Work)
    local laneName = map.GetLanes()[1]
    local goal = laneName ~= nil and FindGround(map.GetLanePosition(laneName, meetings[laneName])) or nil

    for _, building in pairs(HoN.GetUnitsInRadius(Vector3.Create(), huge, buildings + alive)) do
        local side = building:IsUnitType('Well') and sides[building:GetTeam()] or nil

        if side ~= nil then
            homes[side] = FindGround(building:GetPosition(), goal, Work)
        end
    end
end

-- Returns Where The Heroes Of A Side Come From, Or Nothing On A Map Without Wells
function subjects.GetHome(side)
    return homes[side]
end

-- Returns Whose Side Of The Map A Camp Is On, Which Is The Side Whose Heroes Are There Sooner, Or "both" If That Makes No Clear Difference
local function GetCampSide(camp, Work)
    local place = floor(camp.position.x) .. ' ' .. floor(camp.position.y)

    if campSides[place] == nil then
        local ground = FindGround(camp.position) or camp.position
        local ownLength = HoN.GetPathLength(subjects.GetHome('own'), ground) or huge

        Work(400)

        local enemyLength = HoN.GetPathLength(subjects.GetHome('enemy'), ground) or huge

        Work(400)
        campSides[place] = ownLength * clearlyFarther < enemyLength and 'own' or enemyLength * clearlyFarther < ownLength and 'enemy' or 'both'
    end

    return campSides[place]
end

-- Begins A New Subject; "sides" Says For Whom It Is One, And How Much Of The Weight Of Its Kind It Has For Them
local function AddSubject(survey, kind, sides)
    table.insert(survey.subjects, { kind = kind, sides = sides })
end

-- Adds A Point To The Newest Subject
local function AddPoint(survey, position, share)
    local key = floor(position.x / cellSize) .. ' ' .. floor(position.y / cellSize)

    survey.cells[key] = survey.cells[key] or cells[key] or { position = position, share = 0, count = 0 }
    table.insert(survey.points, { position = position, x = position.x, y = position.y, subject = #survey.subjects, share = share, cell = survey.cells[key] })
end

-- Returns How Much It Helps To See Somebody Who Has Still So Far To Walk
local function GetWarning(distance)
    if distance < nearestGoodWarning then
        return max(0, (distance - nearestWarning) / (nearestGoodWarning - nearestWarning))
    end

    return min(1, max(0, (farthestWarning - distance) / (farthestWarning - farthestGoodWarning)))
end

-- Adds The Points Of A Way To The Newest Subject, From Its End Back To Where It Does Not Matter Any More
local function AddWay(survey, path)
    local walked, distance = 0, nearestWarning

    for index = #path, 2, -1 do
        local length = Distance2D(path[index], path[index - 1])

        while length > 0 and distance <= walked + length do
            if distance >= farthestWarning then
                return
            end

            local warning = GetWarning(distance)

            if warning > 0 then
                AddPoint(survey, path[index] + (path[index - 1] - path[index]) * ((distance - walked) / length), warning * pointInterval / neededStretch)
            end

            distance = distance + pointInterval
        end

        walked = walked + length
    end
end

-- Adds The Ways On Which Enemies Of Either Side Come To A Lane: From Their Base, From The Other Lanes, From The Runes, And From The Nearest Camp On Their Side
local function AddWays(survey, laneName, Work)
    local meeting = FindGround(map.GetLanePosition(laneName, meetings[laneName]))
    local origins, sums, nearestCamps = {}, { own = 0, enemy = 0 }, {}

    if meeting == nil then
        return
    end

    local function AddOrigin(position, isForOwn, isForEnemy)
        local ground = position ~= nil and FindGround(position) or nil

        if ground == nil then
            return
        end

        local likelihood = 1 / max(nearOrigin, Distance2D(ground, meeting))
        local sides = { own = isForOwn and likelihood or 0, enemy = isForEnemy and likelihood or 0 }

        sums.own, sums.enemy = sums.own + sides.own, sums.enemy + sides.enemy
        table.insert(origins, { position = ground, sides = sides })
    end

    AddOrigin(subjects.GetHome('enemy'), true, false)
    AddOrigin(subjects.GetHome('own'), false, true)

    for _, otherName in ipairs(map.GetLanes()) do
        if otherName ~= laneName then
            AddOrigin(map.GetLanePosition(otherName, meetings[otherName]), true, true)
        end
    end

    for _, spot in ipairs(HoN.GetRuneSpots()) do
        AddOrigin(spot.position, true, true)
    end

    for _, camp in ipairs(survey.camps) do
        local distance = Distance2D(camp.position, meeting)

        -- Whoever Is In A Camp Beside The Lane Is There Already
        for _, side in ipairs(distance > nearestGoodWarning and { 'own', 'enemy' } or {}) do
            if (camp.side == side or camp.side == 'both') and (nearestCamps[side] == nil or distance < Distance2D(nearestCamps[side], meeting)) then
                nearestCamps[side] = camp.position
            end
        end
    end

    AddOrigin(nearestCamps.enemy, true, false)
    AddOrigin(nearestCamps.own, false, true)

    for _, origin in ipairs(origins) do
        local path = HoN.GetPath(origin.position, meeting)

        if path ~= nil then
            AddSubject(survey, 'way', { own = origin.sides.own / sums.own, enemy = origin.sides.enemy / sums.enemy })
            AddWay(survey, path)
        end

        Work(450)
    end
end

-- Returns How Far A Building Sees At This Time Of The Day, Which The Game Tells Only About Units Of The Own Team
local function GetSightRange(typeName, Work)
    if sightRanges[typeName] == nil then
        local attributes = HoN.GetDefinition(typeName).attributes

        sightRanges[typeName] = { day = tonumber(attributes.sightrangeday) or 0, night = tonumber(attributes.sightrangenight) or 0 }
        Work(800)
    end

    return sightRanges[typeName][HoN.IsNight() and 'night' or 'day']
end

-- Notes Which Squares The Buildings Of Each Side See, Since It Needs No Ward There
local function LookFromBuildings(survey, Work)
    local squares, positions, watching, isSeenBy = {}, {}, {}, { own = {}, enemy = {} }

    for _, cell in pairs(survey.cells) do
        table.insert(squares, cell)
        table.insert(positions, cell.position)
    end

    for _, building in pairs(HoN.GetUnitsInRadius(Vector3.Create(), huge, buildings + alive)) do
        if sides[building:GetTeam()] ~= nil then
            table.insert(watching, { isSeen = isSeenBy[sides[building:GetTeam()]], typeName = building:GetTypeName(), position = building:GetPosition() })
        end
    end

    for _, building in ipairs(watching) do
        local sightRange = GetSightRange(building.typeName, Work)

        for index, isSeen in ipairs(sightRange > 0 and HoN.WouldSee(building.position, sightRange, positions) or {}) do
            building.isSeen[index] = building.isSeen[index] or isSeen
        end

        Work(100)
    end

    for index, cell in ipairs(squares) do
        cell.isSeenByOwn, cell.isSeenByEnemy = isSeenBy.own[index], isSeenBy.enemy[index]
    end
end

-- Returns The Points That Somebody Could Want To See, As "points", Each With Its "position", Its "subject", And Its "share" Of It, And The Camps, As "camps", Each With Its "side", Its "position", And Its "radius"
-- The Points With "camp" Are Not Seen But Closed, By A Ward That Stands In The Camp
function subjects.Collect(Work)
    local survey = { points = {}, subjects = {}, camps = {}, cells = {} }

    for _, camp in ipairs(HoN.GetNeutralCamps()) do
        table.insert(survey.camps, { position = camp.position, radius = camp.radius, side = GetCampSide(camp, Work) })
    end

    for _, laneName in ipairs(map.GetLanes()) do
        AddWays(survey, laneName, Work)
    end

    local runeSpots = HoN.GetRuneSpots()

    for _, spot in ipairs(runeSpots) do
        AddSubject(survey, 'rune', { own = 1 / #runeSpots, enemy = 1 / #runeSpots })
        AddPoint(survey, spot.position, 1)
    end

    for _, spot in ipairs(HoN.GetBossSpots()) do
        AddSubject(survey, 'boss', { own = 1, enemy = 1 })
        AddPoint(survey, spot.position, 1)
    end

    for _, camp in ipairs(survey.camps) do
        AddSubject(survey, camp.side .. 'SideCamp', { own = 1, enemy = 1 })
        AddPoint(survey, camp.position, 1)

        AddSubject(survey, 'closedCamp', { own = camp.side == 'enemy' and 1 or 0, enemy = camp.side == 'own' and 1 or 0 })
        AddPoint(survey, camp.position, 1)
        survey.points[#survey.points].camp = camp
    end

    LookFromBuildings(survey, Work)

    -- From Now On The Team Looks At These Squares, While The Places Are Still Being Compared
    cells = survey.cells

    return survey
end

function subjects.GetUse(share)
    return share <= 1 and share or 1 + extraUse * min(share - 1, extraStretches)
end

-- Returns The Average Levels Of The Heroes Of Both Teams, Which The Scoreboard Shows
local function GetLevels()
    local ownSum, ownCount, enemySum, enemyCount = 0, 0, 0, 0

    for _, hero in pairs(HoN.GetHeroes(object:GetTeam())) do
        ownSum, ownCount = ownSum + (hero:GetLevel() or 1), ownCount + 1
    end

    for _, enemy in pairs(memory.enemies) do
        enemySum, enemyCount = enemySum + (enemy.level or 1), enemyCount + 1
    end

    return ownCount > 0 and ownSum / ownCount or 1, enemyCount > 0 and enemySum / enemyCount or 1
end

-- Returns What Each Kind Of Subject Is Worth To A Side At The Moment
local function GetKindWorths(side)
    local ownLevel, enemyLevel = GetLevels()
    local ward, nextRuneTime = wards.GetKind('sight') or wards.GetKind('revelation'), HoN.GetNextRuneTime()
    local runeShare = nextRuneTime ~= nil and max(0, min(1, 1 - (nextRuneTime - HoN.GetMatchTime()) / ward.lifetime)) or 0

    if side == 'enemy' then
        ownLevel, enemyLevel = enemyLevel, ownLevel
    end

    -- From Nothing For A Team That Is Far Behind To One For A Team That Is Far Ahead
    local confidence = (1 + max(-1, min(1, (ownLevel - enemyLevel) / farAhead))) / 2
    local bossStrength = max(0, min(1, (enemyLevel - earliestBossLevel) / (surestBossLevel - earliestBossLevel)))
    local ownCamp, enemyCamp = weights.ownCamp * (1 - confidence), weights.enemyCamp * confidence

    return {
        way = weights.way,
        rune = weights.rune * runeShare,
        boss = weights.boss * bossStrength,
        ownSideCamp = side == 'own' and ownCamp or enemyCamp,
        enemySideCamp = side == 'own' and enemyCamp or ownCamp,
        bothSideCamp = (ownCamp + enemyCamp) / 2,
        closedCamp = weights.closedCamp
    }
end

function subjects.Weigh(survey, side)
    local weighed = { subjectOf = {}, needs = {}, worths = {}, filled = {} }
    local kindWorths = GetKindWorths(side)

    for index, subject in ipairs(survey.subjects) do
        weighed.worths[index] = kindWorths[subject.kind] * subject.sides[side]
        weighed.filled[index] = 0
    end

    for index, point in ipairs(survey.points) do
        local cell, seenShare = point.cell, 0

        -- Nobody Closes A Camp By Looking At It
        if point.camp == nil then
            seenShare = side == 'own' and (cell.isSeenByOwn and 1 or cell.share) or cell.isSeenByEnemy and 1 or 0
        end

        weighed.subjectOf[index] = point.subject
        weighed.needs[index] = point.share * (1 - seenShare)
        weighed.filled[point.subject] = weighed.filled[point.subject] + point.share * seenShare
    end

    return weighed
end

-- Returns Whether One Of These Abilities Or Items Can Make Whoever Has It Invisible, Or An Ally
local function CanHide(names)
    for _, name in ipairs(names) do
        if not knowledge.IsRead(name) then
            knowledge.ReadAhead(name)
        else
            local reading = knowledge.Read(name)

            for _, effect in ipairs(reading and reading.effects or {}) do
                if effect.strengthens ~= nil and effect.strengthens.stealthtype ~= nil and (effect.on == 'self' or effect.on == 'allies' or effect.on == 'target') then
                    return true
                end
            end
        end
    end

    return false
end

-- Returns What A Ward Of Revelation Could Show: Wards At The Places That Are Best For The Enemy, As "enemySpots" Has Them, And Enemies On The Lanes Who Can Turn Invisible; The Positions Of The Points Come Second
function subjects.WeighHidden(enemySpots, bounty)
    local weighed, positions = { subjectOf = {}, needs = {}, worths = {}, filled = {} }, {}
    local laneNames, sum = map.GetLanes(), 0

    local function AddHiddenSubject(worth, places)
        table.insert(weighed.worths, worth)
        table.insert(weighed.filled, 0)

        for _, position in ipairs(places) do
            table.insert(positions, position)
            table.insert(weighed.subjectOf, #weighed.worths)
            table.insert(weighed.needs, 1 / #places)
        end
    end

    for _, spot in ipairs(enemySpots) do
        sum = sum + spot.worth
    end

    for _, spot in ipairs(enemySpots) do
        AddHiddenSubject(min(1, expectedWards * spot.worth / sum) * (spot.worth + bounty), { spot.position })
    end

    for index, laneName in ipairs(laneNames) do
        local count = 0

        for typeName, enemy in pairs(memory.enemies) do
            if CanHide(enemy.abilities) or CanHide(enemy.items) then
                -- Nobody Knows The Lane Of An Enemy Whom Nobody Has Seen Yet
                count = count + (enemyLanes[typeName] == nil and 1 / #laneNames or enemyLanes[typeName] == laneName and 1 or 0)
            end
        end

        if count > 0 then
            local distance, places = meetings[laneName], {}

            for offset = -laneReach, laneReach, laneReach do
                table.insert(places, map.GetLanePosition(laneName, distance + offset))
            end

            AddHiddenSubject(weights.hidden * min(1, count), places)
        end
    end

    return weighed, positions
end

-- Returns Whether A Ward Of The Team Stands So Near That It Could Be What Sees A Place
local function IsNearWard(position)
    for _, placed in pairs(wards.GetStanding()) do
        if Distance2D(placed.position, position) <= placed.ward.sightRange then
            return true
        end
    end

    return false
end

-- Notes What The Team Sees At The Moment Of What Is Worth Seeing, Where The Creeps Meet, And On Which Lanes The Enemies Are
function subjects.Update()
    for _, laneName in ipairs(map.GetLanes()) do
        local distance = map.GetLaneDistance(laneName, map.GetCreepMeeting(laneName))

        meetings[laneName] = (meetings[laneName] or distance) + (distance - (meetings[laneName] or distance)) / rememberedLooks
    end

    for typeName, enemy in pairs(memory.enemies) do
        local nearestDistance = farthestGoodWarning

        for _, laneName in ipairs(enemy.unit ~= nil and map.GetLanes() or {}) do
            local distance = Distance2D(enemy.position, map.GetLanePosition(laneName, map.GetLaneDistance(laneName, enemy.position)))

            if distance < nearestDistance then
                enemyLanes[typeName], nearestDistance = laneName, distance
            end
        end
    end

    -- Where A Ward Or A Building Sees Something, Nobody Can Tell Whether Anybody Else Does Too, So It Counts As Dark, And What Was Seen There Before Fades
    for _, cell in pairs(cells) do
        local isSeen = HoN.CanSeePosition(cell.position) and not cell.isSeenByOwn and not IsNearWard(cell.position)

        cell.count = min(cell.count + 1, rememberedLooks)
        cell.share = cell.share + ((isSeen and 1 or 0) - cell.share) / cell.count
    end
end
