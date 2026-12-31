-- Which Of All Plans Gets The Hero: Each Module Offers What It Would Do With It, And The Plan That Brings The Most In Its Time Wins, In The One Currency Of "worth.lua"
-- A Plan Is A Table That Its Module Offers Anew In Every Frame As Long As It Makes Any Sense, With These Fields:
--   "name": Which Plan It Is, As A Single Word, By Which The Bot Knows It Again In The Next Frame, So That No Two Plans Of A Frame Can Have The Same
--   "worth": What It Brings, Which A Level Can Misjudge, Less All That It Costs Except For The Time, The Risk, And The "cost"
--   "cost": What It Surely Costs Beside That If Its Module Knows This Exactly, As The Price Of An Item, Which No Level Misjudges
--   "duration": How Long It Keeps The Hero From Everything Else, With The Way There And Back, In Milliseconds
--   "risk": How Likely The Hero Is To Die Of It, From 0 To 1; What The Hero Surely Loses Belongs Into The Worth Or The "cost"
--   "Act": Gives The Orders, And Returns Whether The Hero Is Busy With Them, Without Which It Walks To Its Place
--   "IsOver": Returns Whether The Plan Has Reached Its End, After Which It Does Not Count For More Any Longer Because The Hero Has Begun With It
--   "isIdle": Whether The Hero Would Lose Nothing By Leaving It At This Moment, As Between Two Swings, So That The Plan Counts For No More Than Others Although The Hero Has Begun With It
--   "targets": Where The Hero Has To Be For It And When, As "positioning.lua" Takes It, If That Matters
--   "nextTime": Until When The Hero Is Free For Something Short, If It Is
--   "isBeaten": Whether Its Module Has Something Better To Offer, With Which This One Cannot Be Compared By Its Time Alone, So That It Is Not Chosen, But Keeps Its Error, And The Journal Tells It
--   "canWait": Whether Nothing Is Lost If The Plan Comes Later, As With A Potion, So That It Only Fills The Time Until The "nextTime" Of The Best Plan, And Never Takes The Place Of That

local object = getfenv(0).object

object.deciding = {}

local deciding = object.deciding
local levels = object.levels

local max = math.max

-- By Which Share Another Plan Has To Be Better Than The One That The Hero Has Begun, Or It Would Waver Between Two That Bring Nearly The Same
local stayingShare = 0.2

-- No Plan Takes Less Time Than This, In Milliseconds
local shortestDuration = object.attack.stepLength

-- The Name Of The Plan That Has The Hero, And The Plans Of The Last Frame By Their Names
local running
local offered = {}

-- Returns What A Plan Brings In A Second As The Bot Judges It, Which Is Nothing If Its Risk Outweighs Its Worth, Since No Error Speaks For Such A Plan, Or If Its "cost" Is More Than What The Bot Takes The Rest For
local function GetRate(plan)
    local worth = plan.worth - (plan.risk > 0 and plan.risk * object.worth.GetDeathCost() or 0)

    if worth <= 0 or plan.isBeaten then
        return 0
    end

    return max(0, worth * levels.GetJudgement('plan', plan.name) - (plan.cost or 0)) * 1000 / max(shortestDuration, plan.duration)
end

-- Returns The Plan That The Hero Has Begun As Its Module Offers It Now, Or The First One If It Has Begun None Of These
function deciding.GetRunningPlan(plans)
    for _, plan in ipairs(plans) do
        if plan.name == running then
            return plan
        end
    end

    return plans[1]
end

-- Returns The Plans By Their Names
local function GetByName(plans)
    local named = {}

    for _, plan in ipairs(plans) do
        if named[plan.name] ~= nil then
            error('No Two Plans Of A Frame Can Have The Same Name, And Two Have "' .. plan.name .. '"')
        end

        named[plan.name] = plan
    end

    return named
end

-- Takes In Which Plans There Are, And Returns The One That The Hero Has Begun, If That Still Goes On; With The End Of One, The Bot Judges All Of Them Anew, And A Weaker One Does Not Err In The Same Way For A Whole Match
-- One That Is Beaten Now Has Not Ended, Since Its Module Has Just Decided By These Errors, But It Counts For No More Than The Others Any Longer
local function TakeIn(plans)
    local former = offered

    offered = GetByName(plans)

    local kept = running ~= nil and offered[running] or nil

    if kept ~= nil and kept.IsOver() then
        kept = nil
    end

    for name in pairs(former) do
        if kept == nil or offered[name] == nil then
            levels.Forget('plan', name)
        end
    end

    return kept ~= nil and not kept.isBeaten and kept or nil
end

-- Returns The Plan That Gets The Hero Now, Or Nothing If None Of Them Is Worth Anything Or If There Is No Hero To Get, Which Is To Be Called Once In A Frame
function deciding.Choose(plans)
    local hero = object.brain.heroUnit

    if hero == nil or not hero:IsAlive() then
        TakeIn({})
        running = nil

        return nil
    end

    local kept = TakeIn(plans)
    local best, bestRate, filler, fillerRate = nil, 0, nil, 0

    for _, plan in ipairs(plans) do
        local rate = not plan.canWait and GetRate(plan) * (plan == kept and not plan.isIdle and 1 + stayingShare or 1) or 0

        if rate > bestRate then
            best, bestRate = plan, rate
        end
    end

    running = best ~= nil and best.name or nil

    local now = HoN.GetGameTime()
    local freeTime = best == nil and math.huge or best.nextTime or now

    for _, plan in ipairs(plans) do
        local rate = plan.canWait and now + plan.duration <= freeTime and GetRate(plan) or 0

        if rate > fillerRate then
            filler, fillerRate = plan, rate
        end
    end

    local chosen = filler or best

    object.journal.NoteChoice(chosen, plans, kept)

    return chosen
end
