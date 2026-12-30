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
runfile '/bots/brain/health.lua'
runfile '/bots/brain/danger.lua'
runfile '/bots/brain/positioning.lua'
runfile '/bots/brain/farming.lua'
runfile '/bots/brain/journal.lua'

-- The Slots Of The Abilities And The Attribute Bonus, In The Order In Which They Are Learned
local abilitySlots = { 3, 0, 1, 2, 4 }

-- Each Order Interrupts The One Before It, So A New One In Every Frame Would Hold The Hero Up
local walkingInterval = 500
local nextWalkingTime = 0

-- Where The Hero Went To Get Home In The Last Frame
local lastWayHome

-- Looking Through What The Hero Carries In Every Frame At Its Base Would Only Take Time
local buyingInterval = 500
local nextBuyingTime = 0

-- A Hero With Less Than This Share Of Its Health Goes Home While Nobody Can Tell Whether That Is Best
local hurtShare = 0.35

-- Whether The Hero Went Home In The Last Frame
local isGoingHome = false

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

-- The Next Swings Of The Hero, Of Which There Is None As Long As Nobody Has Planned Any
brain.plan = {}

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

local function Walk(hero, destination)
    if destination == nil or HoN.GetGameTime() < nextWalkingTime or Vector3.Distance2D(hero:GetPosition(), destination) <= object.positioning.tolerance then
        return
    end

    nextWalkingTime = HoN.GetGameTime() + walkingInterval

    local behaviour = hero:GetBehavior()
    local goal = behaviour ~= nil and behaviour:GetType() == 'Move' and behaviour:GetGoalPosition() or nil

    if goal == nil or Vector3.Distance2D(goal, destination) > object.positioning.tolerance then
        object.orders.Give('OrderPosition', hero, 'Move', destination)
    end
end

-- Returns Where The Hero Goes On Its Way Home, Or Nothing If It Does Not Go Home; If "health.lua" Has Failed, A Hero That Is Hurt Goes Straight To Its Well
local function FindWayHome(hero)
    if not failed.health then
        isGoingHome = object.health.IsGoingHome()
    else
        isGoingHome = hero:GetHealth() < hero:GetMaxHealth() * (isGoingHome and object.health.healthyShare or hurtShare)
    end

    if not isGoingHome then
        return nil
    end

    local wayHome = not failed.health and Ask('health', object.health.GetWayHome) or nil

    if wayHome ~= nil then
        return wayHome
    end

    local well = Ask('health', object.health.GetWell)

    return well and well.position or nil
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
    brain.plan = not failed.farming and Ask('farming', object.farming.Plan) or {}
    brain.destination = not failed.positioning and Ask('positioning', object.positioning.GetPlace) or nil

    -- Whatever Has Failed, The Hero Still Walks To Its Lane, Unless The Map Has Never Told Where That Is
    if brain.destination == nil and next(failed) ~= nil and brain.lane ~= nil then
        brain.destination = not failed.map and Ask('map', object.map.GetCreepMeeting, brain.lane) or object.map.GetLastCreepMeeting(brain.lane)
    end

    if not failed.health then
        Ask('health', object.health.Decide, not failed.positioning and object.positioning.IsDeadly())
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

    local wayHome = FindWayHome(hero)

    -- A Hero That Is Chased Must Not Go On In The Old Direction For A While
    if wayHome ~= lastWayHome then
        lastWayHome, nextWalkingTime = wayHome, 0
    end

    local isBusy = wayHome == nil and not failed.farming and Ask('farming', object.farming.Act, brain.plan)

    if wayHome == nil and not isBusy and not failed.health then
        isBusy = Ask('health', object.health.UseItem)
    end

    if not isBusy then
        Walk(hero, wayHome or brain.destination)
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
