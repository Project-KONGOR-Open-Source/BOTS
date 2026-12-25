-- The Brain That All Heroes Share, Which A Hero's Root Script Runs Once It Has Put What Is Particular To The Hero Into "object.hero"

local object = getfenv(0).object

object.hero = object.hero or {}
object.brain = {}

local brain = object.brain

runfile '/bots/brain/levels.lua'
runfile '/bots/brain/map.lua'
runfile '/bots/brain/attack.lua'
runfile '/bots/brain/knowledge.lua'
runfile '/bots/brain/sight.lua'
runfile '/bots/brain/forecast.lua'
runfile '/bots/brain/farming.lua'

-- The Slots Of The Abilities And The Attribute Bonus, In The Order In Which They Are Learned
local abilitySlots = { 3, 0, 1, 2, 4 }

-- Each Order Interrupts The One Before It, So A New One In Every Frame Would Hold The Hero Up
local walkingInterval = 500
local nextWalkingTime = 0

-- A Hero That Is No Farther From Where It Should Be Than This Stays Where It Is, In Game Units
local walkingTolerance = 100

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

local function WalkToLane(hero)
    if brain.destination == nil or HoN.GetGameTime() < nextWalkingTime or Vector3.Distance2D(hero:GetPosition(), brain.destination) <= walkingTolerance then
        return
    end

    nextWalkingTime = HoN.GetGameTime() + walkingInterval

    local behaviour = hero:GetBehavior()
    local goal = behaviour ~= nil and behaviour:GetType() == 'Move' and behaviour:GetGoalPosition() or nil

    if goal == nil or Vector3.Distance2D(goal, brain.destination) > walkingTolerance then
        object:OrderPosition(hero, 'Move', brain.destination)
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
end

-- Decides What The Hero Does Next
function brain.Plan()
    local teamBrain = HoN.GetTeamBotBrain()
    local lanes = teamBrain ~= nil and teamBrain.lanes or {}

    -- There Is No Lane Before The Team Brain Has Thought For The First Time, Nor On A Map Without Lanes; The Hero Then Stays Where It Is
    brain.lane = brain.heroUnit ~= nil and lanes[brain.heroUnit:GetUniqueID()] or nil
    brain.destination = object.map.GetCreepMeeting(brain.lane)
    brain.plan = object.farming.Plan()
end

-- Gives The Orders
function brain.Act()
    local hero = brain.heroUnit

    if hero == nil or not hero:IsAlive() then
        return
    end

    LearnAbility(hero)
    BuyStartingItems(hero)

    if not object.farming.Act(brain.plan) then
        WalkToLane(hero)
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
