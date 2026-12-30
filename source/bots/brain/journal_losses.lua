-- The Creeps That The Hero Means To Take, And What Became Of Them, Since The Journal Tells About Each One That Somebody Else Has Taken

local object = getfenv(0).object
local shared = object.journal.shared

local Round, DescribeErrors = shared.Round, shared.DescribeErrors

-- After How Long Another Lost Creep Is Shown In Pictures, Since A Bot That Loses One After Another Would Otherwise Fill The Log With Them, In Milliseconds
local lossInterval = 30000
local nextLossTime = 0

-- How Long After The Hero Last Planned To Take A Creep It Counts As Lost, And How Long A Shot Is In The Air At Most, In Milliseconds
local wantedTime, flyingTime = 1000, 1500

-- How Soon After A Hit Of The Hero A Creep Has To Be Dead, And Counted For The Hero, To Have Died Of That Hit, In Milliseconds
local resultTime = 250

local stepLength = object.attack.stepLength

-- The Creeps That The Hero Means To Take, By Their Units, How Many Creeps The Game Has Counted For It, And When That Has Gone Up
local wanted = {}
local formerKills, takenTime

-- Returns Whether A Shot Of The Hero That Is To Take A Creep Is On Its Way; Once It Is, The Bot Plans For The Next Creep
function shared.HasShotAt(unit, now)
    local want, timing = wanted[unit], object:GetHeroUnit():GetAttackTiming()

    return want ~= nil and (want.launchedTime ~= nil and now - want.launchedTime <= flyingTime or want.isSwungAt == true and timing.impactTime == nil and timing.readyTime ~= nil)
end

-- Returns What The Hero Means To Do With A Creep Now: To Go Home Instead ("home"), To Take It Or To Prepare It With Its Next Swing ("take" Or "prepare"), To Do So After Other Creeps ("later"), To Hit Only Others ("other"), Or To Hit None ("none")
local function GetIntention(unit)
    local plan = object.farming.GetSwings()

    if object.health.IsGoingHome() then
        return 'home'
    end

    for index, swing in ipairs(plan) do
        if swing.target == unit then
            return index > 1 and 'later' or swing.takes and 'take' or 'prepare'
        end
    end

    return plan[1] ~= nil and 'other' or 'none'
end

-- Remembers Of Each Creep That The Hero Meant To Take What Has Become Of That: What It Meant To Do When The Creep Died, Or Why It Has Given The Creep Up, As Long As It Does Not Want It Again
function shared.FollowPlan(plan)
    if next(wanted) == nil then
        return
    end

    local isPlanned = {}

    for _, swing in ipairs(plan) do
        isPlanned[swing.target] = true
    end

    for unit, want in pairs(wanted) do
        if want.intention == nil then
            if unit:IsValid() and unit:IsAlive() == false then
                -- The Bot Can Make A New Plan Before It Looks At Who Has Died, And Then The Old One Is Lost
                want.intention = GetIntention(unit)
            elseif isPlanned[unit] then
                want.obstacle = nil
            elseif want.obstacle == nil then
                want.obstacle = object.health.IsGoingHome() and 'home' or object.farming.GetObstacle(unit) or 'other'
            end
        end
    end
end

-- Remembers Which Creeps The Hero Means To Take, And How
function shared.RememberCreeps(plan)
    local now = HoN.GetGameTime()

    for _, swing in ipairs(plan) do
        if swing.takes then
            local want = wanted[swing.target]

            if want == nil then
                want = { number = swing.target:GetUniqueID(), typeName = swing.target:GetTypeName(), errors = DescribeErrors(swing.target), hitCount = 0 }
                wanted[swing.target] = want
            end

            local position = swing.target:GetPosition()

            want.plannedTime, want.landingTime, want.worth, want.reach = now, swing.landingTime, swing.worth, swing.reach
            want.x, want.y = position.x, position.y
        end
    end
end

-- Takes In That The Hero Has Hit Somebody
function shared.NoteHit(unit, now)
    local want = wanted[unit]

    if want ~= nil then
        want.hitCount, want.hitTime, want.launchedTime = want.hitCount + 1, now, nil
    end
end

-- Forgets All Of The Creeps, Since A Dead Hero Takes None
function shared.ForgetCreeps()
    wanted, formerKills = {}, nil
end

-- Returns What The Hero Was Doing When It Lost A Creep: What It Meant To Do, How Far The Hit Had Come That Was To Take It, Why It Had Given The Creep Up Before That Hit, If It Had, In How Many Milliseconds From Now That Would Have Landed, How Far The Hero Still Had To Walk, And How Often It Had Hit The Creep Before
local function DescribeLoss(want)
    local hero = object:GetHeroUnit()
    local missing = Vector3.Distance2D(hero:GetPosition(), Vector3.Create(want.x, want.y)) - want.reach
    local isFlying = want.launchedTime ~= nil and want.deathTime - want.launchedTime <= flyingTime
    local hit = isFlying and 'flying' or want.isSwungAt and 'begun' or 'none'

    return 'of:' .. want.typeName .. ' at:' .. Round(want.x) .. ',' .. Round(want.y) .. ' worth:' .. Round(want.worth) .. ' plan:' .. want.intention .. ' hit:' .. hit
        .. (hit == 'none' and want.obstacle ~= nil and ' dropped:' .. want.obstacle or '')
        .. ' late:' .. want.landingTime - HoN.GetGameTime() .. (missing > 0 and ' missing:' .. Round(missing) or '') .. (want.hitCount > 0 and ' hits:' .. want.hitCount or '') .. want.errors
end

-- Notes When The Hero Has Launched A Shot At A Creep At Which It Was Swinging When The Bot Looked Around The Last Time
local function FollowShot(want, heroActor)
    if not want.isSwungAt or heroActor == nil or heroActor.hitStep ~= nil then
        return
    end

    local launchedTime = heroActor.swingTime + heroActor.actionTime

    -- A Swing That Was Broken Off Has Launched Nothing Just Now, And The Hit Of A Hero Without A Shot Lands At Once
    if heroActor.time - launchedTime <= 2 * object.sight.lookingInterval * stepLength and (want.hitTime == nil or want.hitTime < launchedTime - stepLength) then
        want.launchedTime = launchedTime
    end
end

-- Returns Whether The Hero Swings At A Creep Now To Take It, And Not Only To Wound It
local function IsTaking(unit, heroActor)
    local swing = object.farming.GetSwings()[1]

    return heroActor ~= nil and heroActor.hitStep ~= nil and heroActor.targetUnit == unit and (swing == nil or swing.target ~= unit or swing.takes)
end

-- Returns Whether The Hero Has Taken A Creep That Has Died, Which It Has If The Game Counts Another Creep For It Just After Its Hit
local function HasTaken(want, now)
    return want.hitTime ~= nil and takenTime ~= nil and now - want.hitTime <= resultTime and now - takenTime <= resultTime
end

-- Returns Whether Another Hero Of The Own Team Went For A Creep, And No Hero Of The Enemy, So That The Team Has Hardly Lost Anything
local function IsLeftToTeam(hero, unit)
    local scene, isWantedByTeam = object.forecast.GetScene(), false

    for _, actor in ipairs(scene ~= nil and scene.actors or {}) do
        if actor.isPlayers and actor.unit ~= hero and actor.targetUnit == unit then
            if not actor.isOwn then
                return false
            end

            isWantedByTeam = true
        end
    end

    return isWantedByTeam
end

-- Tells About A Creep That Somebody Else Has Taken, And Shows It In Pictures Now And Then
local function TellLoss(want, now)
    local what = 'creep#' .. want.number

    if now < nextLossTime or want.isLeftToTeam then
        object:LogDecision('mistake ' .. what .. ' ' .. DescribeLoss(want))
    else
        nextLossTime = now + lossInterval
        object.journal.Tell(what, DescribeLoss, want)
    end
end

-- Looks Which Of The Creeps That The Hero Means To Take Have Died, And Tells About Those That Somebody Else Has Taken
function shared.FollowCreeps(hero, heroActor, now)
    if next(wanted) == nil then
        formerKills = nil

        return
    end

    local kills = hero:GetCreepKills() + hero:GetCreepDenies()

    takenTime = kills > (formerKills or kills) and now or takenTime
    formerKills = kills

    for _, swing in ipairs(object.farming.GetSwings()) do
        if swing.takes and wanted[swing.target] ~= nil then
            wanted[swing.target].plannedTime = now
        end
    end

    for unit, want in pairs(wanted) do
        if want.deathTime ~= nil then
            wanted[unit] = nil

            -- The Game Counts The Creep For The Hero No Later Than In The Frame After The One In Which It Is Dead
            if not HasTaken(want, now) then
                TellLoss(want, now)
            end
        elseif not unit:IsValid() or now - want.plannedTime > wantedTime and not want.isSwungAt and want.launchedTime == nil then
            -- A Creep That Is Gone Without Having Been Seen Dead Died Where Nobody Of The Team Could See It, Which The Bot Does Not Know
            wanted[unit] = nil
        elseif unit:IsAlive() == false then
            local position = unit:GetPosition()

            FollowShot(want, heroActor)
            want.deathTime, want.isLeftToTeam, want.intention = now, IsLeftToTeam(hero, unit), want.intention or GetIntention(unit)
            want.x, want.y = position ~= nil and position.x or want.x, position ~= nil and position.y or want.y
            wanted[unit] = not HasTaken(want, now) and want or nil
        else
            FollowShot(want, heroActor)
            want.isSwungAt = IsTaking(unit, heroActor)
        end
    end
end
