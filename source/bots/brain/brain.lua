-- The Brain That All Heroes Share, Which A Hero's Root Script Runs Once It Has Put What Is Particular To The Hero Into "object.hero"

local object = getfenv(0).object

object.hero = object.hero or {}
object.brain = {}

local brain = object.brain

runfile '/bots/brain/levels.lua'
runfile '/bots/brain/map.lua'
runfile '/bots/brain/attack.lua'
runfile '/bots/brain/knowledge.lua'
runfile '/bots/brain/orders.lua'
runfile '/bots/brain/sight.lua'
runfile '/bots/brain/forecast.lua'
runfile '/bots/brain/casting.lua'
runfile '/bots/brain/worth.lua'
runfile '/bots/brain/health.lua'
runfile '/bots/brain/danger.lua'
runfile '/bots/brain/positioning.lua'
runfile '/bots/brain/farming.lua'
runfile '/bots/brain/deciding.lua'
runfile '/bots/brain/journal.lua'

-- The Slots Of The Abilities And The Attribute Bonus, In The Order In Which They Are Learned
local abilitySlots = { 3, 0, 1, 2, 4 }

-- Looking Through What The Hero Carries In Every Frame At Its Base Would Only Take Time
local buyingInterval = 500
local nextBuyingTime = 0

-- A Hero With Less Than This Share Of Its Health Goes Home While Nobody Can Tell Whether That Is Best
local hurtShare = 0.35

-- For How Long A Module That Has Made A Mistake Is Not Believed, In Milliseconds, And Only Asked To Take In What The Bot Sees; This Has To Be Longer Than Any Of Them Waits Until It Decides Anew, Since It Only Fails Then, And Would Tell What It Knew Before The Mistake In Between
brain.restingTime = 1000

-- The Modules That Have Made A Mistake, With Until When They Rest
local failed = {}

-- How Many Different Mistakes Are Logged At Most, Since One That Names A Number Can Be Another One In Every Frame
local errorLimit = 50
local loggedErrors, loggedErrorCount = {}, 0

brain.startingItems = { 'Item_RunesOfTheBlight', 'Item_HealthPotion', 'Item_MinorTotem' }

-- The Combat Events Of This Frame
brain.events = {}

-- What The Hero Does, As "deciding.lua" Describes It, If There Is Anything
brain.plan = nil

-- Logs Each Different Mistake Once, Up To A Limit
local function LogError(message)
    if not loggedErrors[message] and loggedErrorCount < errorLimit then
        loggedErrors[message], loggedErrorCount = true, loggedErrorCount + 1
        Echo('Brain Error: ' .. message .. ' (' .. object:GetName() .. ')')
    end
end

-- Takes In A Mistake That A Module Has Made, Which Is Logged, And Counted By The Journal; A Mistake In Counting It Must Not Stop Those Who Still Work Either
function brain.NoteError(name, message)
    failed[name] = HoN.GetGameTime() + brain.restingTime
    LogError(tostring(message))

    local succeeded, problem = pcall(function()
        object.journal.NoteError(name, tostring(message))
    end)

    if not succeeded then
        LogError(tostring(problem))
    end
end

-- Has A Module Do Something, And Returns What It Answers, Or Nothing If It Makes A Mistake, Which Stops None Of The Other Modules
local function Ask(name, Do, ...)
    local succeeded, answer = pcall(Do, ...)

    if succeeded then
        return answer
    end

    brain.NoteError(name, answer)
end

local function LearnAbility(hero)
    if hero:GetAbilityPointsAvailable() == 0 then
        return
    end

    for _, slot in ipairs(abilitySlots) do
        local ability = hero:GetAbility(slot)

        if ability ~= nil and ability:CanLevelUp() then
            ability:LevelUp()

            return
        end
    end
end

-- Goes By What The Hero Carries, Since A Script That Was Read Again Does Not Know What It Has Bought Before
local function BuyStartingItems(hero)
    if HoN.GetGameTime() < nextBuyingTime then
        return
    end

    nextBuyingTime = HoN.GetGameTime() + buyingInterval

    if not hero:GetStashAccess() then
        return
    end

    for _, itemName in ipairs(brain.startingItems) do
        if hero:FindItemInInventory(itemName)[1] == nil then
            hero:PurchaseRemaining(itemName)
        end
    end
end

-- Has The Hero Walk Home, Which Is Straight To Its Well If "health.lua" Has Failed, And Returns Whether It Has Any
local function GoHome()
    local wayHome = not failed.health and Ask('health', object.health.GetWayHome) or nil
    local well = wayHome == nil and Ask('health', object.health.GetWell) or nil

    if wayHome == nil and not well then
        return false
    end

    object.orders.Walk(brain.heroUnit, wayHome or well.position)

    return true
end

-- What The Hero Does If Those Have Failed Who Could Tell Whether It Is Best, Which Needs No Worth
local simpleHomePlan = { name = 'home', module = 'brain', Act = GoHome }

local function DoNothing()
    return false
end

-- Returns What The Hero Does On Its Lane While Nobody Can Tell How It Takes Creeps, Which Counts For As Much As It Usually Gets There, Or It Would Go Home For A Scratch
local function GetWaitingPlan()
    return {
        name = 'farming',
        module = 'brain',
        worth = object.worth.GetSecondWorth(),
        duration = 1000,
        risk = 0,
        isIdle = true,
        nextTime = math.huge,
        Act = DoNothing,
        IsOver = DoNothing
    }
end

-- Adds What A Module Would Do With The Hero To These Plans, Unless The Module Rests, And Returns It
local function AddPlan(plans, name, GetPlan, ...)
    local plan = not failed[name] and Ask(name, GetPlan, ...) or nil

    if plan ~= nil then
        plan.module = name
        table.insert(plans, plan)
    end

    return plan
end

-- Returns Which Of These Plans Gets The Hero; If Nobody Can Tell What Is Best, A Hero That Is Hurt Goes Home, And Any Other Takes The First One
local function ChoosePlan(plans)
    local hero = brain.heroUnit
    local plan = not failed.deciding and not failed.health and Ask('deciding', object.deciding.Choose, plans) or nil

    if hero == nil or not failed.deciding and not failed.health then
        return plan
    end

    local isHurt = hero:GetHealth() < hero:GetMaxHealth() * (object.health.IsGoingHome() and object.health.healthyShare or hurtShare)

    return isHurt and simpleHomePlan or plans[1]
end

-----------------------------------------------------------------------------
-- The Parts Of A Frame, In Each Of Which The Modules Have Their Say
-----------------------------------------------------------------------------

-- Hands Over The Level That The Game Has Given The Bot
function brain.TakeLevel(variables)
    object.levels.Set(variables and variables.nDifficulty)
end

-- Takes In What The Bot Can See
function brain.Observe()
    brain.heroUnit = object:GetHeroUnit()
    Ask('forecast', object.forecast.Update)
    Ask('knowledge', object.knowledge.Update)
    Ask('health', object.health.Update)
    Ask('danger', object.danger.Update)
    Ask('positioning', object.positioning.Update)

    -- "positioning.lua" And "farming.lua" Judge Places By The Last Look Of "danger.lua", Which Is An Old One If That Has Failed
    failed.positioning = failed.positioning or failed.danger
    failed.farming = failed.farming or failed.danger

    object.journal.Update()
end

-- Decides What The Hero Does Next
function brain.Plan()
    local teamBrain = HoN.GetTeamBotBrain()
    local lanes = teamBrain ~= nil and teamBrain.lanes or {}

    -- There Is No Lane Before The Team Brain Has Thought For The First Time, Nor On A Map Without Lanes; The Hero Then Stays Where It Is
    brain.lane = brain.heroUnit ~= nil and lanes[brain.heroUnit:GetUniqueID()] or nil
    object.journal.Note('lane', brain.lane)

    local plans = {}

    if AddPlan(plans, 'farming', object.farming.GetPlan) == nil then
        plans[1] = GetWaitingPlan()
        object.farming.Rest()
    end

    -- The Hero Stands Where What It Has Begun Needs It, Or Where It Takes Creeps If That Needs It Nowhere
    local running = not failed.deciding and Ask('deciding', object.deciding.GetRunningPlan, plans) or plans[1]

    brain.destination = not failed.positioning and Ask('positioning', object.positioning.GetPlace, running.targets or plans[1].targets or {}) or nil

    -- Whatever Has Failed, The Hero Still Walks To Its Lane, Unless The Map Has Never Told Where That Is
    if brain.destination == nil and next(failed) ~= nil and brain.lane ~= nil then
        brain.destination = not failed.map and Ask('map', object.map.GetCreepMeeting, brain.lane) or object.map.GetLastCreepMeeting(brain.lane)
    end

    local isDeadly = not failed.positioning and object.positioning.IsDeadly()

    -- Nothing That The Hero Could Do On Its Lane Is Worth Its Life
    if isDeadly then
        plans = {}
    end

    AddPlan(plans, 'health', object.health.GetPlan, isDeadly, running.nextTime or HoN.GetGameTime())
    AddPlan(plans, 'health', object.health.GetBeatenPlan)
    brain.plan = ChoosePlan(plans)

    if not failed.health then
        Ask('health', object.health.TellChoice)
    end
end

-- Gives The Orders
function brain.Act()
    local hero = brain.heroUnit

    if hero == nil or not hero:IsAlive() then
        return
    end

    Ask('brain', LearnAbility, hero)
    Ask('brain', BuyStartingItems, hero)

    local plan = brain.plan
    local isBusy = plan ~= nil and Ask(plan.module, plan.Act)

    -- A Module Can Fail Only On The Way Home, Which Does Not Turn The Hero Around
    if isBusy == nil and object.health.IsGoingHome() then
        isBusy = GoHome()
    end

    if not isBusy then
        object.orders.Walk(hero, brain.destination)
    end
end

-- A Mistake In One Part Stops Neither The Other Parts Nor The Next Frame
function object:onthink(variables)
    for name, endTime in pairs(failed) do
        if HoN.GetGameTime() >= endTime then
            failed[name] = nil
        end
    end

    Ask('brain', brain.TakeLevel, variables)
    Ask('brain', brain.Observe)
    Ask('brain', brain.Plan)
    Ask('brain', brain.Act)

    if #brain.events > 0 then
        brain.events = {}
    end
end

function object:oncombatevent(event)
    table.insert(brain.events, event)
end
