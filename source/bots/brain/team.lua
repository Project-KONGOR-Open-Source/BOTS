-- The Brain Of A Team, Which Thinks Before The Team's Bots, And Which They Reach Through "HoN.GetTeamBotBrain"

local object = getfenv(0).object

runfile '/bots/brain/errors.lua'
runfile '/bots/brain/map.lua'
runfile '/bots/brain/attack.lua'
runfile '/bots/brain/knowledge.lua'
runfile '/bots/brain/memory.lua'
runfile '/bots/brain/memory_traces.lua'
runfile '/bots/brain/memory_cooldowns.lua'
runfile '/bots/brain/memory_uses.lua'
runfile '/bots/brain/vision.lua'
runfile '/bots/brain/clearing.lua'
runfile '/bots/brain/income.lua'

-- The Bots Ask Their Team Brain, Which Has Nobody Else To Ask
object.map.GetCreepMeeting = object.map.FindCreepMeeting

-- What The Team's Bots Have Read From The Definitions Of Units And Projectiles, Which They Keep For Each Other
object.readings = {}

-- What The Team's Bots Have Seen And Forecast, Which Is The Same For All Of Them Who Are Near Each Other
object.forecasts = {}

-- The Bots Of A Team Seldom Change
local assigningInterval = 1000
local nextAssigningTime = 0

-- The Lane Of Each Of The Team's Bots, By The Unique ID Of Its Hero, Or Nothing For A Bot On A Map Without Lanes
object.lanes = {}

-- Goes By Nothing But The Lanes And The Bots There Are, So That A Script That Was Read Again Gives Out The Same Lanes As Before
local function AssignLanes()
    if HoN.GetGameTime() < nextAssigningTime then
        return
    end

    local uniqueIDs, order = {}, {}
    local hasMiddle = false

    for uniqueID, hero in pairs(HoN.GetHeroes(object:GetTeam())) do
        if hero:IsBotControlled() then
            table.insert(uniqueIDs, uniqueID)
        end
    end

    table.sort(uniqueIDs)

    for _, lane in ipairs(object.map.GetLanes()) do
        if lane == 'middle' then
            hasMiddle = true
        else
            table.insert(order, lane)
        end
    end

    object.lanes = {}

    -- One Bot Goes To The Middle, And The Others Take The Side Lanes In Turn, So That Five Play 2-1-2
    for index, uniqueID in ipairs(uniqueIDs) do
        if hasMiddle and (index == 1 or #order == 0) then
            object.lanes[uniqueID] = 'middle'
        elseif #order > 0 then
            object.lanes[uniqueID] = order[index % #order + 1]
        end
    end

    nextAssigningTime = HoN.GetGameTime() + assigningInterval
end

-- Has A Part Of A Frame Run; A Mistake In It Stops Neither The Other Parts Nor The Next Frame, In Which It Is Tried Again
local function Try(Do)
    local succeeded, message = pcall(Do)

    if not succeeded then
        object.errors.Log(message)
    end
end

function object:onthink()
    Try(AssignLanes)
    Try(object.memory.Update)
    Try(object.memory.UpdateUses)
    Try(object.vision.Update)
    Try(object.income.Update)
end
