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

local loggedErrors = {}

brain.startingItems = { 'Item_RunesOfTheBlight', 'Item_HealthPotion', 'Item_MinorTotem' }

-- The Combat Events Of This Frame
brain.events = {}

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
    object.forecast.Update()
    object.knowledge.Update()
    object.health.Update()
    object.danger.Update()
    object.positioning.Update()
    object.journal.Update()
end

-- Decides What The Hero Does Next
function brain.Plan()
    local teamBrain = HoN.GetTeamBotBrain()
    local lanes = teamBrain ~= nil and teamBrain.lanes or {}

    -- There Is No Lane Before The Team Brain Has Thought For The First Time, Nor On A Map Without Lanes; The Hero Then Stays Where It Is
    brain.lane = brain.heroUnit ~= nil and lanes[brain.heroUnit:GetUniqueID()] or nil
    object.journal.Note('lane', brain.lane)
    brain.plan = object.farming.Plan()
    brain.destination = object.positioning.GetPlace()
    object.health.Decide()
end

-- Gives The Orders
function brain.Act()
    local hero = brain.heroUnit

    if hero == nil or not hero:IsAlive() then
        return
    end

    LearnAbility(hero)
    BuyStartingItems(hero)

    local wayHome = object.health.IsGoingHome() and object.health.GetWayHome() or nil

    -- A Hero That Is Chased Must Not Go On In The Old Direction For A While
    if wayHome ~= lastWayHome then
        lastWayHome, nextWalkingTime = wayHome, 0
    end

    if wayHome ~= nil then
        Walk(hero, wayHome)
    elseif not object.farming.Act(brain.plan) and not object.health.UseItem() then
        Walk(hero, brain.destination)
    end
end

-- A Mistake In One Part Stops Neither The Other Parts Nor The Next Frame, And Each Different One Is Logged Once
local function Run(part, ...)
    local succeeded, message = pcall(brain[part], ...)

    if succeeded then
        return
    end

    message = tostring(message)

    if not loggedErrors[message] then
        loggedErrors[message] = true
        Echo('Brain Error: ' .. message .. ' (' .. object:GetName() .. ')')
    end
end

function object:onthink(variables)
    Run('TakeLevel', variables)
    Run('Observe')
    Run('Plan')
    Run('Act')

    if #brain.events > 0 then
        brain.events = {}
    end
end

function object:oncombatevent(event)
    table.insert(brain.events, event)
end
