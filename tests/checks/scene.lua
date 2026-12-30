-- Checks That A Moment Of A Match Can Be Put On The Map Again, Where The Bot Decides As It Did Then

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect = checking.Expect

-- How Far The Hero May Want To Stand From Where It Wanted To Stand Then, And How Far From The Creeps It Stands At Most While It Waits For Them, In Game Units
local tolerance, waitingDistance = 100, 1200

-- "Test-Bots.ps1" Has Set The Scene Before This File Runs If It Was Given One With "-ScenePath"
local givenScene = object.scene

-- The Scene Of The Checks, As "Explain-Bot-Match.ps1" Has Written It
runfile '/bots/scenes/lost_creep.lua'

local lostCreep = object.scene

-- Returns How Far It Is From One Place To Another, In Game Units, If The Hero Has Chosen Both
local function GetDistance(first, second)
    return first.x ~= nil and second.x ~= nil and Vector3.Distance2D(Vector3.Create(first.x, first.y), Vector3.Create(second.x, second.y)) or nil
end

-- The Brain May Have Changed On Purpose Since A Scene That "Test-Bots.ps1" Was Given, So Of Such A One This Only Tells What Is Different
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Scene_Is_Decided_As_In_Its_Match()
    local scene = givenScene or lostCreep
    local decided, missing, player = checking.PlayScene(scene)
    local former = scene.decided
    local distance = GetDistance(former, decided)

    if givenScene ~= nil then
        player:LogDecision('scene ends'
            .. ' creep:' .. former.creep .. ',' .. (former.target or '') .. ';' .. decided.creep .. ',' .. (decided.target or '')
            .. (distance ~= nil and ' distance:' .. math.floor(distance + 0.5) or '')
            .. ' health:' .. tostring(former.health) .. ';' .. tostring(decided.health)
            .. (missing[1] ~= nil and ' missing:' .. table.concat(missing, ';') or ''))

        return
    end

    Expect('the units that are missing', table.concat(missing, ', '), '')
    Expect('what the hero does with a creep', decided.creep, former.creep)
    Expect('which creep that is', decided.target, former.target)
    Expect('what the hero does for its health', decided.health, former.health)

    if distance > tolerance then
        error('the hero wants to stand ' .. distance .. ' away from where it wanted to stand then')
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
function checks.Scene_Has_The_Bot_Tell_Again_What_It_Had_Decided_Before()
    -- Neither The Brain Nor The Scene Knows This Subject
    local subject, choice = 'dance', 'rest'

    for _, bot in ipairs(checking.GetBots(lostCreep.team)) do
        local Plan = bot.brain.Plan

        bot.journal.Note(subject, choice)
        checking.Replace(bot.brain, 'Plan', function()
            bot.journal.Note(subject, choice)

            return Plan()
        end)
    end

    local _, _, player = checking.PlayScene(lostCreep)

    Expect('what the bot tells in the scene', checking.GetSceneChoice(player, subject), choice)
end

-- The Team With Two Bots Plays The Scene
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainWitchSlayerBot@5|BrainGlaciusBot@5 bots2:BrainMagmusBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainMagmusBot@5 bots2:BrainWitchSlayerBot@5|BrainGlaciusBot@5
function checks.Scene_Has_The_Creeps_Meet_Where_They_Met_Then()
    local team = #checking.GetBots(HoN.GetLegionTeam()) == 2 and HoN.GetLegionTeam() or HoN.GetHellbourneTeam()
    local map = checking.GetBots(team)[1].map
    local length = map.GetLaneDistance(lostCreep.lane, map.GetLanePosition(lostCreep.lane, math.huge))
    -- The Bot Itself Would Expect The Creeps About In The Middle Of The Lane, Where The Scene Has The Hero
    local meeting = map.GetLanePosition(lostCreep.lane, length * 0.2)
    local scene = {}

    for name, value in pairs(lostCreep) do
        scene[name] = value
    end

    scene.team, scene.units, scene.meeting = team, {}, { x = meeting.x, y = meeting.y }

    local distance = GetDistance(checking.PlayScene(scene), meeting)

    if distance > waitingDistance then
        error('the hero wants to stand ' .. distance .. ' away from where the creeps met')
    end
end
