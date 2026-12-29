-- The Best Places For Wards On The Map As It Is Now, Worked Out From What Somebody Would See There, And Not From Any List Of Places

-- This File Runs In The Team's Brain, So That All Bots Go By The Same Places
-- "GetSpots" Returns The Best Places For A Ward "sight" Or "revelation", The Best One First, Which Nobody Else May Change; Each Has These Fields:
--     position        Where The Ward Has To Stand; A Hero Can Stand There As Well, And Walk There From Its Base
--     worth           What The Ward Brings There In Gold For As Long As It Stands, Without What It Costs, And Beyond What The Standing Wards And The Places Before It In The List Bring
-- The List Is Empty As Long As Nothing Is Known Yet, On A Map Without Wards Or Without Wells, And Where No Ward Is Worth The Way
-- "GetWard" Returns What The Shops Sell For "sight" Or "revelation", Or Nothing If There Is No Such Ward Or If Nobody Has Read It Yet:
--     itemName, unitName
--                     The Names Of Its Definitions
--     sightRange      How Far It Sees, And "revealRange", How Far It Shows What Is Invisible, Which Is Zero For A Ward That Does Not
--     lifetime        How Long It Stands, In Milliseconds
--     castRange       How Far From The Place A Hero Can Be That Puts It There
--     reach           How Far From Its Middle It Still Keeps A Camp Closed
--     bounty          What Whoever Kills It Gets, In Gold
-- "GetStandingWards" Returns The Wards Of The Team That Stand By Their Unique IDs, Each With Its "ward", Which Is What "GetWard" Returns, Its "position", Its "endTime" On The Clock Of "HoN.GetGameTime", And "isNeeded", Which Is FALSE Once Somebody Has To Set Out With The Next One
-- "Update" Goes On With The Work, And The Team's Brain Calls It In Every Frame
--
-- The Place Of A Ward That Stands Is Worth Nothing, And Gets Its Worth Back As Long Before The End As Somebody Needs To Walk There; When A Ward Appears Or Ends, The Lists Are Right Again After A Few Seconds
-- Felled Trees And Fallen Towers Are In The Lists After A Minute Or Two, And It Takes A Few Minutes Until They Have Forgotten Where The Creeps Met Before, And What The Heroes Saw
-- Neither List Says How Dangerous It Is To Go There, Nor Whether Anybody Has The Time For It
-- "vision_subjects.lua" Has What Is Worth Seeing, With All Weights In One Table, And "vision_wards.lua" Has The Wards

local object = getfenv(0).object

object.vision = {}

runfile '/bots/brain/vision_wards.lua'
runfile '/bots/brain/vision_subjects.lua'

local vision = object.vision
local subjects, wards = vision.subjects, vision.wards

local floor, max, min, sqrt = math.floor, math.max, math.min, math.sqrt
local GetUse = subjects.GetUse

-- How Long The Work Of One Frame May Take, In Microseconds; Each Step Of The Work Says How Long It Takes, As It Was Measured Once, And The Frame Is Over When That Is Used Up; A Step That Takes Longer Is Made Up For In The Next Frames
local frameDuration = 400

-- How Far Apart The Places Are That Are Compared, And How Many Of Them Side By Side Share One Search For What Is Near Them
local spacing, blockSize = 192, 4
local blockLength = spacing * blockSize

-- How Often The Team Looks Which Wards Stand, And How Often It Compares All Places Anew, In Milliseconds
local lookingInterval, surveyingInterval = 1000, 60000

-- How Many Places There Are In A List At Most, And How Many Of The Enemy's Are Looked At
local spotCount, enemySpotCount = 20, 10

-- For Less Gold Than This, Nobody Has To Walk Anywhere
local leastWorth = 10

-- A Ward That Reveals Has To Do So Even If What Is Hidden Stands A Little Farther Than Expected
local revealMargin = spacing

local spots = { sight = {}, revelation = {} }

-- The Points That Are Worth Seeing, As "vision_subjects.lua" Returned Them, And For Each Place Which Of These Points A Ward Would See There
local survey

-- The Coroutines At Work, Which Are "surveying" And "choosing"
local surveying, choosing

-- Stands For All Tables That Stay Empty
local nothing = {}

local isChoosingDue = false
local nextSurveyingTime, nextLookingTime = 0, 0
local hasReadKinds = false
local workDone = 0

-- Is Told How Many Microseconds A Step Has Taken, And Lets The Match Go On When There Were Enough In This Frame
local function Work(duration)
    workDone = workDone + duration

    if workDone >= frameDuration then
        coroutine.yield()
    end
end

-- Returns The Points And The Camps That Matter Within A Block, Which Are Those That A Ward Somewhere In It Could Reach
local function FindNear(survey, centreX, centreY, sightRange)
    local near = { indexes = {}, positions = {}, camps = {} }
    local reach = sightRange + blockLength / sqrt(2)

    for index, point in ipairs(survey.points) do
        local offsetX, offsetY = point.x - centreX, point.y - centreY

        if point.camp == nil and offsetX * offsetX + offsetY * offsetY < reach * reach then
            table.insert(near.indexes, index)
            table.insert(near.positions, point.position)
        elseif point.camp ~= nil and offsetX * offsetX + offsetY * offsetY < (point.camp.radius + blockLength) ^ 2 then
            table.insert(near.camps, index)
        end
    end

    return near
end

-- Returns A Place With What A Ward Would See There, By The Numbers Of The Points, And With "isForbidden" For The Side That Would Close A Camp Of Its Own With It
local function MakePlace(survey, position, near, ward)
    local place = { position = position, seen = {}, isForbidden = #near.camps > 0 and {} or nothing }
    local isSeen = #near.positions > 0 and HoN.WouldSee(position, ward.sightRange, near.positions) or {}

    for nearIndex, index in ipairs(near.indexes) do
        if isSeen[nearIndex] then
            table.insert(place.seen, index)
        end
    end

    for _, index in ipairs(near.camps) do
        local camp = survey.points[index].camp
        local distance = Vector3.Distance2D(position, camp.position)

        if distance <= camp.radius + ward.reach then
            place.isForbidden.own = place.isForbidden.own or camp.side ~= 'enemy'
            place.isForbidden.enemy = place.isForbidden.enemy or camp.side ~= 'own'
        end

        if distance <= camp.radius then
            table.insert(place.seen, index)
        end
    end

    -- "GetGain" Goes Through The Subjects One After Another
    if #near.camps > 0 then
        table.sort(place.seen)
    end

    return place
end

-- Finds Out What Is Worth Seeing, And What Of It A Ward Would See From Each Place Where A Hero Can Stand
local function Survey()
    if not hasReadKinds then
        wards.ReadKinds(Work)
        hasReadKinds = true
    end

    local ward = wards.GetKind('sight') or wards.GetKind('revelation')

    if ward == nil then
        return
    end

    if subjects.GetHome('own') == nil or subjects.GetHome('enemy') == nil then
        subjects.FindHomes(Work)
    end

    if subjects.GetHome('own') == nil or subjects.GetHome('enemy') == nil then
        return
    end

    local newSurvey = subjects.Collect(Work)
    local lowestX, lowestY, highestX, highestY = math.huge, math.huge, -math.huge, -math.huge

    newSurvey.places, newSurvey.rows = {}, {}

    -- On A Map Without Lanes, Runes, Bosses, And Camps, There Is Nothing To See
    if #newSurvey.points == 0 then
        survey, isChoosingDue = newSurvey, true

        return
    end

    for _, point in ipairs(newSurvey.points) do
        lowestX, highestX = min(lowestX, point.x), max(highestX, point.x)
        lowestY, highestY = min(lowestY, point.y), max(highestY, point.y)
    end

    for blockRow = floor((lowestY - ward.sightRange) / blockLength), floor((highestY + ward.sightRange) / blockLength) do
        for blockColumn = floor((lowestX - ward.sightRange) / blockLength), floor((highestX + ward.sightRange) / blockLength) do
            local near = FindNear(newSurvey, (blockColumn + 0.5) * blockLength, (blockRow + 0.5) * blockLength, ward.sightRange)

            Work(60)

            for index = 0, #near.positions > 0 and blockSize * blockSize - 1 or -1 do
                local row, column = blockRow * blockSize + floor(index / blockSize), blockColumn * blockSize + index % blockSize
                local position = Vector3.Create((column + 0.5) * spacing, (row + 0.5) * spacing)

                if HoN.IsWalkable(position) then
                    local place = MakePlace(newSurvey, position, near, ward)

                    newSurvey.rows[row] = newSurvey.rows[row] or {}
                    newSurvey.rows[row][column] = place
                    table.insert(newSurvey.places, place)
                    Work(20 + #near.positions / 4)
                end
            end
        end
    end

    -- On A Small Map, Nobody Has Looked Yet Whether The Team Sees What Is Worth Seeing
    survey, isChoosingDue, nextLookingTime = newSurvey, true, 0
end

-- Returns What A Ward Would Bring That Sees These Points, Beyond What Is Seen Already
local function GetGain(weighed, seen)
    local subjectOf, needs, worths, filled = weighed.subjectOf, weighed.needs, weighed.worths, weighed.filled
    local gain, share, subject = 0, 0, nil

    for _, index in ipairs(seen) do
        if subjectOf[index] ~= subject then
            if share > 0 then
                gain = gain + worths[subject] * (GetUse(filled[subject] + share) - GetUse(filled[subject]))
            end

            subject, share = subjectOf[index], 0
        end

        share = share + needs[index]
    end

    return share > 0 and gain + worths[subject] * (GetUse(filled[subject] + share) - GetUse(filled[subject])) or gain
end

-- Counts These Points As Seen From Now On
local function MarkSeen(weighed, seen)
    for _, index in ipairs(seen) do
        local subject = weighed.subjectOf[index]

        weighed.filled[subject] = weighed.filled[subject] + weighed.needs[index]
        weighed.needs[index] = 0
    end
end

-- Returns The Best Places For One Ward After Another, Each As If Those Before It Stood Already; "side" Is Whose Wards They Would Be
local function Choose(weighed, places, side, count)
    local home = subjects.GetHome(side)
    local gains, chosen = {}, {}

    for index, place in ipairs(places) do
        gains[index] = place.isForbidden[side] and 0 or GetGain(weighed, place.seen)
        Work(1 + #place.seen / 8)
    end

    while #chosen < count do
        local bestIndex, bestGain = nil, leastWorth

        -- A Ward More Never Makes A Place Better, So Nobody Has To Look Again At A Place That Was Not Good Enough Before
        for index, place in ipairs(places) do
            if gains[index] > bestGain then
                gains[index] = GetGain(weighed, place.seen)
                Work(1 + #place.seen / 8)

                if gains[index] > bestGain then
                    bestIndex, bestGain = index, gains[index]
                end
            end
        end

        Work(#places / 20)

        if bestIndex == nil then
            break
        end

        local place = places[bestIndex]

        -- Whoever Can Walk There From One Base Can Do So From The Other, So It Is Asked Only Once For Both Sides
        if place.isReachable == nil then
            place.isReachable = HoN.GetPathLength(home, place.position) ~= nil
            Work(300)
        end

        if place.isReachable then
            table.insert(chosen, { position = place.position, worth = bestGain })
            MarkSeen(weighed, place.seen)
        end

        gains[bestIndex] = 0
    end

    return chosen
end

-- Returns The Numbers Of The Points That Lie Within A Distance
local function FindWithin(positions, position, distance)
    local found = {}

    for index, other in ipairs(positions) do
        if Vector3.Distance2D(other, position) <= distance then
            table.insert(found, index)
        end
    end

    return found
end

-- Returns The Places From Which A Ward Would Reveal Any Of These Positions, Each With The Numbers Of Those That It Would
local function FindRevealing(positions, distance)
    local places, found = {}, {}

    for index, position in ipairs(positions) do
        for row = floor((position.y - distance) / spacing), floor((position.y + distance) / spacing) do
            for column = floor((position.x - distance) / spacing), floor((position.x + distance) / spacing) do
                local place = survey.rows[row] ~= nil and survey.rows[row][column] or nil

                if place ~= nil and Vector3.Distance2D(place.position, position) <= distance then
                    if found[place] == nil then
                        found[place] = { position = place.position, seen = {}, isForbidden = place.isForbidden }
                        table.insert(places, found[place])
                    end

                    table.insert(found[place].seen, index)
                end
            end
        end

        Work(60)
    end

    return places
end

-- Chooses The Places For The Wards Of Sight
local function ChooseSight(ward)
    local weighed, positions, count = subjects.Weigh(survey, 'own'), {}, 0

    for index, point in ipairs(survey.points) do
        positions[index] = point.position
    end

    -- The Match Must Not Go On In Between, Since Another Ward Could Appear
    for _, placed in pairs(wards.GetStanding()) do
        if placed.isNeeded then
            local isSeen, seen = HoN.WouldSee(placed.position, placed.ward.sightRange, positions), {}

            for index, point in ipairs(survey.points) do
                local isClosed = point.camp ~= nil and Vector3.Distance2D(placed.position, point.position) <= point.camp.radius

                if point.camp == nil and isSeen[index] or isClosed then
                    table.insert(seen, index)
                end
            end

            MarkSeen(weighed, seen)
            count = count + 1
        end
    end

    Work(80 * count)

    return ward ~= nil and Choose(weighed, survey.places, 'own', spotCount) or {}
end

-- Chooses The Places For The Wards Of Revelation, Which Have To Find Those Of The Enemy, As The Enemy Would Choose Them
local function ChooseRevelation(ward, enemyWard)
    local enemySpots = enemyWard ~= nil and Choose(subjects.Weigh(survey, 'enemy'), survey.places, 'enemy', enemySpotCount) or {}
    local weighed, positions = subjects.WeighHidden(enemySpots, enemyWard ~= nil and enemyWard.bounty or 0)

    for _, placed in pairs(wards.GetStanding()) do
        if placed.isNeeded and placed.ward.revealRange > 0 then
            MarkSeen(weighed, FindWithin(positions, placed.position, placed.ward.revealRange))
        end
    end

    return Choose(weighed, FindRevealing(positions, ward.revealRange - revealMargin), 'own', spotCount)
end

local function ChooseSpots()
    local sight, revelation = wards.GetKind('sight'), wards.GetKind('revelation')

    spots.sight = ChooseSight(sight)
    spots.revelation = revelation ~= nil and ChooseRevelation(revelation, sight) or {}
end

-- Goes On With A Coroutine, And Returns It Unless It Is Over
local function GoOn(thread)
    workDone = max(0, workDone - frameDuration)

    if workDone >= frameDuration then
        return thread
    end

    local succeeded, message = coroutine.resume(thread)

    return coroutine.status(thread) ~= 'dead' and thread or nil, not succeeded and message or nil
end

function vision.Update()
    local time = HoN.GetGameTime()
    local message

    -- Looking Around Is The Work Of A Frame Of Its Own
    if time >= nextLookingTime then
        nextLookingTime = time + lookingInterval

        if hasReadKinds and subjects.GetHome('own') ~= nil then
            isChoosingDue = wards.Update(subjects.GetHome('own')) or isChoosingDue
        end

        -- What The Team Sees Is Only Noted Once It Knows Its Wards
        subjects.Update()

        return
    end

    -- The Map Takes Items Out Of The Shops When The Heroes Appear
    if surveying == nil and time >= nextSurveyingTime and next(HoN.GetHeroes(object:GetTeam())) ~= nil then
        nextSurveyingTime = time + surveyingInterval

        surveying = coroutine.create(Survey)
    end

    if choosing == nil and isChoosingDue and survey ~= nil then
        isChoosingDue = false
        choosing = coroutine.create(ChooseSpots)
    end

    if choosing ~= nil then
        choosing, message = GoOn(choosing)
    elseif surveying ~= nil then
        surveying, message = GoOn(surveying)
    end

    if message ~= nil then
        error(message, 0)
    end
end

function vision.GetSpots(kind)
    return spots[kind] or {}
end

vision.GetWard = wards.GetKind
vision.GetStandingWards = wards.GetStanding
