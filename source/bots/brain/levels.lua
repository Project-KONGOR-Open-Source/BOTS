-- What A Level Means, Which Is The Only Thing That Tells A Bot Of One Level From A Bot Of Another; The Rest Of The Brain Plays As Well As It Can, And These Errors Blur That

local object = getfenv(0).object

local levels = {}

object.levels = levels

-- One Row For Each Level, From The Weakest To The Best, Which Makes No Errors
-- Timing: How Late An Act May Start, In Milliseconds, Evenly Spread From 0 To This
-- Damage: How Far Off An Estimate Of Damage Or Remaining Health May Be, As A Share Of It, Evenly Spread Between Minus This And This
-- Distance: How Far Off An Aim Point Or A Range May Be, In Game Units, Evenly Spread Over A Circle Of This Radius
-- Judgement: How Far Off The Worth Of A Plan May Be, As A Share Of It, Evenly Spread Between Minus This And This
-- The Longest Timing Comes From The Owner, And The Rest From Measured Duels, In Which The Share Of The Creeps That A Bot Takes Goes Up With Every Level
-- The Timings Shrink Much Faster Than The Other Errors, Since Being A Little Late Loses A Creep To A Better Player Almost As Surely As Being Very Late
levels.spreads = {
    { timing = 750, damage = 0.40, distance = 160, judgement = 0.40 },
    { timing = 200, damage = 0.25, distance = 110, judgement = 0.25 },
    { timing = 100, damage = 0.15, distance = 70, judgement = 0.15 },
    { timing = 50, damage = 0.07, distance = 35, judgement = 0.07 },
    { timing = 0, damage = 0, distance = 0, judgement = 0 }
}

-- An Act That Nobody Has Asked About For This Long Is Forgotten, Which Is Looked For Now And Then Instead Of In Every Frame
local forgetAfter = 30000
local sweepInterval = 5000

-- The Level Of The Bot, And What It Means, Which Nobody Knows Before The Game Has Told It
local currentLevel, spread

-- What Was Drawn For Each Act That Is Going On, By The Word For What The Bot Does, Such As "swing", And Then By Whom Or What It Does That To, So That Two Things That It Does To The Same Unit Have Errors Of Their Own
local acts = {}
local actCount = 0
local nextSweepTime = 0

-- What Was Drawn For An Act Is Kept As Shares Of The Spread, So That The Act Keeps Its Error If The Level Changes
local function GetAct(word, subject)
    local ofWord = acts[word]

    if ofWord == nil then
        ofWord = {}
        acts[word] = ofWord
    end

    local drawn = ofWord[subject]

    if drawn == nil then
        local direction = math.random() * 2 * math.pi

        -- The Square Root Spreads The Points Over The Area Of The Circle, Where The Radius Itself Would Crowd Them Into The Middle
        local distance = math.sqrt(math.random())

        drawn = {
            delay = math.random(),
            damage = math.random() * 2 - 1,
            distanceX = distance * math.cos(direction),
            distanceY = distance * math.sin(direction),
            judgement = math.random() * 2 - 1
        }

        ofWord[subject] = drawn
        actCount = actCount + 1
    end

    drawn.askedTime = HoN.GetGameTime()

    return drawn
end

-- Returns What The Level Means, For The Journal
local function DescribeSpread()
    return 'late:' .. spread.timing .. ' damage:' .. spread.damage * 100 .. ' distance:' .. spread.distance .. ' judgement:' .. spread.judgement * 100
end

-- Called In Every Frame With The Level The Game Gives; Anything That Is Not A Level Is An Error
function levels.Set(level)
    if levels.spreads[level] == nil then
        error('A Bot Needs A Level From 1 To ' .. #levels.spreads .. ', And Got "' .. tostring(level) .. '"')
    end

    currentLevel, spread = level, levels.spreads[level]
end

-- Called In Every Frame; Writes The Level Down, And Now And Then Forgets What Nobody Has Asked About For Long
function levels.Update()
    object.journal.Note('level', currentLevel, DescribeSpread)

    local time = HoN.GetGameTime()

    if time < nextSweepTime then
        return
    end

    nextSweepTime = time + sweepInterval

    for _, ofWord in pairs(acts) do
        for subject, drawn in pairs(ofWord) do
            if time - drawn.askedTime > forgetAfter then
                ofWord[subject] = nil
                actCount = actCount - 1
            end
        end
    end
end

-- Returns How Many Acts Are Kept
function levels.GetActCount()
    return actCount
end

-- Returns How Late An Act Starts For Which This Was Drawn, In Milliseconds
local function GetDrawnDelay(drawn)
    local stepLength = object.attack.stepLength

    -- The Match Only Goes On In Whole Steps, So Whatever Is Not Rounded To The Nearest One Lasts Until The Next, Which Is Later Than The Level Asks For
    return math.floor(drawn.delay * spread.timing / stepLength + 0.5) * stepLength
end

-- Returns How Late The Act Starts, In Milliseconds
function levels.GetDelay(word, subject)
    return GetDrawnDelay(GetAct(word, subject))
end

-- Returns How Far Off The Estimate Of Damage Is, As A Share Of The Damage Of The Act
function levels.GetDamageError(word, subject)
    return GetAct(word, subject).damage * spread.damage
end

-- Returns How Far Off The Aim Point Is, As A Vector On The Ground
function levels.GetDistanceError(word, subject)
    local drawn = GetAct(word, subject)

    return Vector3.Create(drawn.distanceX * spread.distance, drawn.distanceY * spread.distance)
end

-- Returns The Factor For The Worth Of A Plan
function levels.GetJudgement(word, subject)
    return 1 + GetAct(word, subject).judgement * spread.judgement
end

-- Returns The Errors That The Bot Commits At An Act Which It Has Asked About Before: The Delay, How Far Off The Damage Is, And How Far Off The Worth Is; Changes Nothing About The Act, So That The Journal Can Ask
function levels.GetErrors(word, subject)
    local drawn = acts[word] ~= nil and acts[word][subject] or nil

    if drawn ~= nil then
        return GetDrawnDelay(drawn), drawn.damage * spread.damage, drawn.judgement * spread.judgement
    end
end

-- Is Called When The Act Is Over
function levels.Forget(word, subject)
    if acts[word] ~= nil and acts[word][subject] ~= nil then
        acts[word][subject] = nil
        actCount = actCount - 1
    end
end
