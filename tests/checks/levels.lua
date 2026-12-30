-- Checks Of The Five Levels, Which Differ Only In How Exact The Bot Is

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, Replace, GetBots, GetEnemyTeam = checking.Expect, checking.Replace, checking.GetBots, checking.GetEnemyTeam

local lowestLevel, highestLevel = 1, 5
local drawCount = 10000

local actNumber = 0

-- Returns The Name Of An Act That No Check Has Used Before
local function MakeAct()
    actNumber = actNumber + 1

    return 'Made For The Checks ' .. actNumber
end

-- Fails The Check Unless The Value Is Within The Tolerance Of What An Even Spread Gives
local function ExpectNear(what, actual, expected, tolerance)
    if math.abs(actual - expected) > tolerance then
        error(what .. ': expected ' .. expected .. ' within ' .. tolerance .. ', got ' .. actual, 2)
    end
end

-- Holds The Time Of The Match Still Until The Check Is Over, And Moves It On When The Check Says So
local function ControlTime(start)
    local time = start

    Replace(HoN, 'GetGameTime', function() return time end)

    return function(seconds)
        time = time + seconds * 1000
    end
end

-- The Draws Are Made For A Whole Number Of Acts At Once, Without Waiting For A Frame, So That The Brain Cannot Set Another Level In Between
function checks.Master_Makes_No_Errors()
    local levels = object.levels

    levels.Set(highestLevel)

    for _ = 1, 100 do
        local act = MakeAct()
        local distance = levels.GetDistanceError('check', act)

        Expect('the delay', levels.GetDelay('check', act), 0)
        Expect('the error of the damage', levels.GetDamageError('check', act), 0)
        Expect('the error of the judgement', levels.GetJudgement('check', act), 1)
        Expect('the sideways error of the distance', distance.x, 0)
        Expect('the forward error of the distance', distance.y, 0)
    end
end

function checks.Same_Act_Keeps_Its_Error()
    local levels = object.levels

    for level = lowestLevel, highestLevel - 1 do
        levels.Set(level)

        local differences = 0
        local previousDamage

        for _ = 1, 100 do
            local act = MakeAct()
            local delay, damage, judgement, distance = levels.GetDelay('check', act), levels.GetDamageError('check', act), levels.GetJudgement('check', act), levels.GetDistanceError('check', act)

            for _ = 1, 3 do
                Expect('the delay of an act that was asked about again', levels.GetDelay('check', act), delay)
                Expect('the error of the damage of an act that was asked about again', levels.GetDamageError('check', act), damage)
                Expect('the judgement of an act that was asked about again', levels.GetJudgement('check', act), judgement)
                Expect('the sideways error of the distance of an act that was asked about again', levels.GetDistanceError('check', act).x, distance.x)
                Expect('the forward error of the distance of an act that was asked about again', levels.GetDistanceError('check', act).y, distance.y)
            end

            -- Two Acts In A Row Can Have The Same Delay, Since It Is A Whole Number Of Steps
            if previousDamage ~= nil and damage ~= previousDamage then
                differences = differences + 1
            end

            previousDamage = damage
        end

        -- Keeping An Error Must Not Mean That Every Act Gets The Same One
        Expect('how many acts got another error of the damage than the one before at level ' .. level, differences > 90, true)
    end
end

function checks.Two_Things_Done_To_The_Same_Unit_Have_Errors_Of_Their_Own()
    local levels = object.levels

    levels.Set(lowestLevel)

    local count, differences = levels.GetActCount(), 0

    for _ = 1, 100 do
        local subject = MakeAct()
        local first, second = levels.GetDamageError('first', subject), levels.GetDamageError('second', subject)

        if first ~= second then
            differences = differences + 1
        end

        levels.Forget('first', subject)
        Expect('the error of one thing after the other is over', levels.GetDamageError('second', subject), second)
        Expect('what is told about the one that is over', levels.GetErrors('first', subject), nil)
    end

    Expect('how often the two errors were different', differences > 90, true)
    Expect('how many acts are left', levels.GetActCount(), count + 100)
end

-- The Journal Asks For All Errors At Once, And Has To Tell What The Bot Really Does
function checks.Errors_Are_Told_As_The_Bot_Commits_Them()
    local levels = object.levels

    for level = lowestLevel, highestLevel do
        levels.Set(level)

        local actCount = levels.GetActCount()

        Expect('what is told about an act that the bot has not asked about', levels.GetErrors('check', MakeAct()), nil)
        Expect('how many acts are kept after that', levels.GetActCount(), actCount)

        for _ = 1, 100 do
            local act = MakeAct()
            local delay = levels.GetDelay('check', act)
            local toldDelay, damageError, judgementError = levels.GetErrors('check', act)

            Expect('the delay that is told at level ' .. level, toldDelay, delay)
            Expect('the error of the damage that is told at level ' .. level, damageError, levels.GetDamageError('check', act))
            Expect('the error of the judgement that is told at level ' .. level, 1 + judgementError, levels.GetJudgement('check', act))
        end
    end
end

function checks.Errors_Fill_Their_Spread()
    local levels = object.levels

    -- With 10,000 Draws, The Mean Of An Even Spread Is About 7 Times Its Standard Deviation Away From A Limit Of 2% Of The Width, So A Check Fails By Chance About Once In 100 Billion Times
    for level = lowestLevel, highestLevel - 1 do
        levels.Set(level)

        local damages, judgements = {}, {}
        local sumX, sumY, sumSquaredRadii, farthest = 0, 0, 0, 0

        for draw = 1, drawCount do
            local act = MakeAct()
            local distance = levels.GetDistanceError('check', act)

            damages[draw], judgements[draw] = levels.GetDamageError('check', act), levels.GetJudgement('check', act)
            sumX = sumX + distance.x
            sumY = sumY + distance.y
            sumSquaredRadii = sumSquaredRadii + distance.x * distance.x + distance.y * distance.y
            farthest = math.max(farthest, math.sqrt(distance.x * distance.x + distance.y * distance.y))
        end

        -- Where The Spread Ends Is Found From The Draws That Lie Farthest Out, So That The Check Does Not Repeat The Values Of The Levels
        local function Measure(what, draws, lowest, highest, mean)
            local low, high, sum = math.huge, -math.huge, 0

            for _, draw in ipairs(draws) do
                low, high, sum = math.min(low, draw), math.max(high, draw), sum + draw
            end

            local width = highest - lowest
            local name = what .. ' at level ' .. level

            ExpectNear('the lowest ' .. name, low, lowest, width * 0.02)
            ExpectNear('the highest ' .. name, high, highest, width * 0.02)
            ExpectNear('the mean ' .. name, sum / #draws, mean, width * 0.02)
        end

        local maximumDamage = levels.spreads[level].damage
        local maximumJudgement = levels.spreads[level].judgement
        local radius = levels.spreads[level].distance

        Measure('error of the damage', damages, -maximumDamage, maximumDamage, 0)
        Measure('judgement', judgements, 1 - maximumJudgement, 1 + maximumJudgement, 1)

        local name = ' of the error of the distance at level ' .. level

        -- Even Over The Area Of A Circle Means That The Mean Of The Squared Distances From The Middle Is Half The Squared Radius; Even Over The Radius Would Give A Third
        ExpectNear('the farthest point' .. name, farthest, radius, radius * 0.02)
        ExpectNear('the mean sideways point' .. name, sumX / drawCount, 0, radius * 0.04)
        ExpectNear('the mean forward point' .. name, sumY / drawCount, 0, radius * 0.04)
        ExpectNear('the mean squared distance' .. name, sumSquaredRadii / drawCount, radius * radius / 2, radius * radius * 0.02)
    end
end

function checks.Delay_Is_As_Long_On_Average_As_The_Level_Asks_For()
    local levels, stepLength = object.levels, object.attack.stepLength

    for level = lowestLevel, highestLevel - 1 do
        levels.Set(level)

        local timing = levels.spreads[level].timing
        local lowest, highest, sum = math.huge, 0, 0

        for _ = 1, drawCount do
            local delay = levels.GetDelay('check', MakeAct())

            Expect('how far a delay at level ' .. level .. ' is from a whole step', delay % stepLength, 0)

            lowest, highest, sum = math.min(lowest, delay), math.max(highest, delay), sum + delay
        end

        Expect('the shortest delay at level ' .. level, lowest, 0)

        if math.abs(highest - timing) > stepLength / 2 then
            error('the longest delay at level ' .. level .. ': expected ' .. timing .. ' within half a step, got ' .. highest)
        end

        -- With 10,000 Draws, The Mean Is At Least 6 Times Its Standard Deviation Away From This Limit
        ExpectNear('the mean delay at level ' .. level, sum / drawCount, timing / 2, timing * 0.03)
    end
end

function checks.Every_Level_Is_More_Exact_Than_The_One_Below()
    local levels = object.levels
    local acts = {}

    for index = 1, 1000 do
        acts[index] = MakeAct()
    end

    local previous

    for level = lowestLevel, highestLevel do
        levels.Set(level)

        local worst = { delay = 0, damage = 0, distance = 0, judgement = 0 }

        for _, act in ipairs(acts) do
            local distance = levels.GetDistanceError('check', act)

            worst.delay = math.max(worst.delay, levels.GetDelay('check', act))
            worst.damage = math.max(worst.damage, math.abs(levels.GetDamageError('check', act)))
            worst.distance = math.max(worst.distance, math.sqrt(distance.x * distance.x + distance.y * distance.y))
            worst.judgement = math.max(worst.judgement, math.abs(levels.GetJudgement('check', act) - 1))
        end

        if previous ~= nil then
            for kind, size in pairs(worst) do
                Expect('whether the worst ' .. kind .. ' error at level ' .. level .. ' is smaller than at the level below', size < previous[kind], true)
            end
        end

        previous = worst
    end
end

function checks.Forgotten_Acts_Take_No_Memory()
    local levels = object.levels
    local Advance = ControlTime(HoN.GetGameTime())

    levels.Set(lowestLevel)

    local count = levels.GetActCount()

    for _ = 1, 100 do
        levels.GetDelay('check', MakeAct())
    end

    Expect('the acts after 100 new ones', levels.GetActCount(), count + 100)

    local forgotten = MakeAct()

    levels.GetDelay('check', forgotten)
    levels.Forget('check', forgotten)
    Expect('the acts after one was forgotten', levels.GetActCount(), count + 100)

    -- Asking About A Forgotten Act Starts It Again
    levels.GetDamageError('check', forgotten)
    Expect('the acts after the forgotten one was asked about', levels.GetActCount(), count + 101)
    levels.Forget('check', forgotten)

    -- One That Is Asked About Now And Then Is Kept, And The Others Are Gone Half A Minute After The Last Time Anybody Asked
    local kept = MakeAct()
    local keptDamage = levels.GetDamageError('check', kept)

    for _ = 1, 4 do
        Advance(20)
        levels.Update()
        Expect('the error of the damage of an act that is asked about every 20 seconds', levels.GetDamageError('check', kept), keptDamage)
    end

    Expect('the acts that are asked about every 20 seconds', levels.GetActCount(), 1)

    Advance(40)
    levels.Update()
    Expect('the acts that nobody has asked about for 40 seconds', levels.GetActCount(), 0)

    levels.Forget('check', 'Nobody Has Asked About This')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainFlintBeastwoodBot@4|BrainPredatorBot@3|BrainMagmusBot@2|BrainWitchSlayerBot@1 bots2:BrainGlaciusBot@5
function checks.Each_Bot_Gets_The_Level_Of_Its_Line_Up()
    local lineUp = { 5, 4, 3, 2, 1 }

    -- By The Next Frame, Every Bot Has Thought At Least Once
    coroutine.yield()

    for index, bot in ipairs(GetBots(object:GetTeam())) do
        local levels = bot.levels
        local act = MakeAct()
        local damage = levels.GetDamageError('check', act)

        -- An Act Keeps Its Share Of The Spread When The Level Changes, So Only The Level That The Bot Really Has Gives The Same Error Again
        for level = lowestLevel, highestLevel do
            levels.Set(level)
            Expect('whether ' .. bot:GetName() .. ' plays at level ' .. level, levels.GetDamageError('check', act) == damage, level == lineUp[index])
        end
    end
end

function checks.A_Level_That_Does_Not_Exist_Is_An_Error()
    local levels = object.levels

    local function ExpectAnError(level)
        local succeeded, problem = pcall(levels.Set, level)

        Expect('whether a level of ' .. tostring(level) .. ' is taken', succeeded, false)
        Expect('whether the error names the level of ' .. tostring(level), string.find(problem, tostring(level), 1, true) ~= nil, true)
    end

    for _, unusable in ipairs { 0, 6, -1, 2.5, 'Easy', 0 / 0, math.huge, {}, true } do
        ExpectAnError(unusable)
    end

    ExpectAnError(nil)
end

-- A Mistake In Any Other Part Of The Brain Is Logged While The Rest Goes On, But A Bot Without A Level Must Not Play At One That Nobody Has Chosen
function checks.Bot_Without_A_Level_Does_Not_Play()
    -- The Bot That Runs The Checks Cannot Think In The Middle Of One
    local bot = GetBots(GetEnemyTeam())[1]
    local hasGoneOn = false

    Replace(bot.brain, 'Observe', function() hasGoneOn = true end)
    Expect('whether the bot thinks without a level', pcall(bot.onthink, bot, { nDifficulty = 0 }), false)
    Expect('whether it goes on after the error', hasGoneOn, false)
end
