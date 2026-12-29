-- What Happens To The Creeps Around The Hero In The Next Seconds If The Hero Does Not Help: What Health Each Of Them Has, And When Others Kill It

local object = getfenv(0).object

object.forecast = {}

local forecast = object.forecast

-- The Match Goes On In Steps, And Everything Here Is Counted In Them, From The Present One, Which Is The Step 0
local stepLength, CountSteps = object.attack.stepLength, object.attack.CountSteps

-- How Far Ahead The Forecast Reaches
local horizon = object.sight.horizon
local stepCount = horizon / stepLength

-- A Unit That Is Not In A Swing Looks Around Again After This Many Steps, And Nobody Sees When It Did So Last
local lookingSteps = CountSteps(HoN.GetTargetSearchInterval())

local ceil, floor, max, min, sqrt = math.ceil, math.floor, math.max, math.min, math.sqrt

local sight = object.sight
local CountFlight, FindAllEnemies, FindFoe, GetHit, GetPlace, GetScene, IsFaithful = sight.CountFlight, sight.FindAllEnemies, sight.FindFoe, sight.GetHit, sight.GetPlace, sight.GetScene, sight.IsFaithful

-- What This Bot Works Out While It Has No Team Brain
local ownForecasts = {}

-- What Can Happen If The Hero Does Not Help, Or Nothing While It Is Dead
local present

-- What Would Come If No Player Struck Again, As It Was Asked For Last
local undisturbed

-- The Actors Of The Course That Is Being Worked Out
local actors

-- Who Does Something In Each Step Of It, And What Lands, With How Many Entries Of Each Belong To This Course, Since New Tables For Every Step Would Take Time
local turns, turnCounts, landings, landingCounts = {}, {}, {}, {}

for step = 0, stepCount - 1 do
    turns[step], landings[step] = {}, {}
end

-- The Course Itself, Whether The Own Side And The Other One Are At Their Strongest In It, Or At Their Weakest, And Whether No Player Strikes Again In It
local playedCourse, isOwnStrongest, isOtherStrongest, arePlayersLeftOut

local function IsStrongest(isOwn)
    if isOwn then
        return isOwnStrongest
    end

    return isOtherStrongest
end

local function Schedule(actor, step)
    actor.turnStep = step

    if step < stepCount then
        local count = turnCounts[step] + 1

        turns[step][count], turnCounts[step] = actor, count
    end
end

local function Land(step, target, damage)
    if step < stepCount then
        local landing, count = landings[step], landingCounts[step] + 2

        landing[count - 1], landing[count], landingCounts[step] = target, damage, count
    end
end

local function Stand(actor, x, y)
    actor.x, actor.y, actor.strideX, actor.strideY, actor.walkStep = x, y, 0, 0, nil
end

local function Walk(actor, x, y, step, directionX, directionY, count)
    actor.x, actor.y, actor.walkStep = x, y, step
    actor.strideX, actor.strideY = directionX * actor.stride, directionY * actor.stride
    Schedule(actor, step + count)
end

local function Swing(actor, step)
    actor.isSwinging = true
    actor.swingStep = step
    Schedule(actor, step + actor.actionSteps)
end

-- Lets A Unit Decide What It Does: It Goes On With Its Target, And Turns To The One That It Ranks Highest Whenever It Looks Around
local function Decide(actor, step)
    local x, y = GetPlace(actor, step)
    local foe, distance = actor.foe, nil
    local reach = actor.reach
    local isResting = actor.isResting

    -- Whoever Walks Already Has Taken The Stride Of This Step
    local nextStep = actor.walkStep ~= nil and step + 1 or step

    actor.isResting = false

    if foe ~= nil and foe.deathStep == nil then
        local foeX, foeY = GetPlace(foe, step)

        distance = sqrt((foeX - x) * (foeX - x) + (foeY - y) * (foeY - y)) - foe.corner
    end

    local isInReach = distance ~= nil and distance <= reach
    local isGone = distance == nil or actor.isBuilding and not isInReach

    if actor.isPlayers then
        -- Nobody Knows Whom A Player Attacks Next
        if not isInReach or foe.isBuilding then
            actor.foe = nil

            return
        end
    elseif isGone and foe ~= nil and not actor.isOfLane and step < actor.lookStep then
        -- Only A Creep Of A Lane Looks Around At Once When Its Target Is Gone
        actor.foe = nil
        Schedule(actor, actor.lookStep)

        return
    elseif isGone or step >= actor.lookStep then
        actor.lookStep = step + lookingSteps

        if not isInReach or not IsFaithful(actor, foe) then
            local former, isOpen, quietSteps = foe, nil, nil

            foe, distance, isOpen, quietSteps = FindFoe(actor, not isGone and former or nil, x, y, step)

            -- Whoever Attacks A Hero Is On The Other Side Than Whom It Draws
            if isOpen and not arePlayersLeftOut then
                playedCourse.isCertain = false
            end

            if foe == nil then
                -- Whoever Is Out Of Sight Goes On As It Did
                if actor.isInSight and actor.headingTime ~= actor.time then
                    local heading = actor.unit:GetHeading()

                    if heading ~= nil then
                        actor.headingX, actor.headingY, actor.headingTime = heading.x, heading.y, actor.time
                    end
                end

                -- Looking Around As Long As Nobody Can Be Near Enough Would Only Take Time
                local count = quietSteps >= 2 * lookingSteps and floor(quietSteps / lookingSteps) * lookingSteps or max(1, min(lookingSteps, distance))

                actor.foe = nil
                Walk(actor, x, y, nextStep, actor.headingX or 0, actor.headingY or 0, count - 1)

                return
            end

            -- A Tower That Had Nothing To Do May Notice A Creep Only When It Looks Around The Next Time
            if actor.isIdle then
                actor.isIdle, playedCourse.isCertain = false, false

                if not actor.isStrongest then
                    Schedule(actor, step + lookingSteps)

                    return
                end
            end

            actor.foe = foe

            -- A Creep That Has Finished A Swing Begins With Another Target One Step Later
            if isResting and foe ~= former and not actor.isBuilding then
                Stand(actor, x, y)
                Schedule(actor, step + 1)

                return
            end
        end
    end

    if distance > reach then
        if actor.stride == 0 then
            Schedule(actor, max(step + 1, actor.lookStep))

            return
        end

        local foeX, foeY = GetPlace(foe, step)
        local width = sqrt((foeX - x) * (foeX - x) + (foeY - y) * (foeY - y))
        local directionX, directionY = (foeX - x) / width, (foeY - y) / width
        local closing = max(1, actor.stride - directionX * foe.strideX - directionY * foe.strideY)
        local count = ceil((distance - reach) / closing)

        Walk(actor, x, y, nextStep, directionX, directionY, min(lookingSteps, count) - 1)

        return
    end

    -- Whoever Has To Walk Can Be Held Up By Others Who Stand In The Way
    local canBeLate = actor.walkStep ~= nil and actor.stride > 0

    Stand(actor, x, y)
    playedCourse.isCertain = playedCourse.isCertain and not canBeLate

    if canBeLate and not actor.isStrongest then
        Schedule(actor, step + lookingSteps)
    elseif actor.readyStep > step then
        Schedule(actor, actor.readyStep)
    else
        Swing(actor, step)
    end
end

-- Returns The Damage Of A Hit In This Course, And Notes If It Is Another One In Other Courses
local function ChooseDamage(isOwn, lowest, highest)
    if lowest ~= highest then
        playedCourse.isCertain = false
    end

    return IsStrongest(isOwn) and highest or lowest
end

-- Lets A Swing Do Its Damage, Or Launch Its Projectile
local function Hit(actor, step)
    local foe = actor.foe

    if foe.isCreep then
        local damage, flight = ChooseDamage(actor.isOwn, GetHit(actor, foe)), 0

        if actor.projectileDistance ~= nil then
            local x, y = GetPlace(actor, step)
            local foeX, foeY = GetPlace(foe, step)

            flight = CountFlight(x, y, foeX, foeY, foe.strideX, foe.strideY, actor.forwardOffset, actor.projectileDistance)
        end

        Land(step + flight, foe, damage)
    end

    actor.isSwinging, actor.isResting = false, true
    actor.readyStep = actor.swingStep + actor.cooldownSteps
    Schedule(actor, max(step + 1, actor.swingStep + actor.durationSteps))
end

-- Lets A Creep Die, And Has Everybody Who Attacked It Look For Another Target
local function Die(creep, step)
    creep.deathStep, creep.record.deathStep = step, step

    for index = 1, #actors do
        local actor = actors[index]

        if actor.foe == creep and actor.deathStep == nil and actor.canStrike then
            if actor.isSwinging then
                -- A Swing That Is Broken Off Costs Nothing, But It Takes A Step To Notice
                actor.isSwinging, actor.readyStep = false, step
                Schedule(actor, step + (actor.isBuilding and 1 or 2))
            elseif not actor.isResting then
                Schedule(actor, step + 1)
            end
        end
    end
end

-- Returns Whether A Unit Attacks A Creep Whose Health Is Forecast, Since What Heroes Do To Each Other Changes None
local function IsAttackingCreep(actor, scene)
    local target = scene.byUnit[actor.targetUnit]

    return target ~= nil and target.isCreep
end

-- Has A Unit Go On With What It Is Doing At Present
local function Begin(actor, scene)
    local targetUnit = actor.targetUnit
    local foe = scene.byUnit[targetUnit] or scene.byUnit[actor.nextUnit]

    actor.x, actor.y, actor.strideX, actor.strideY, actor.walkStep = actor.startX, actor.startY, 0, 0, nil
    actor.foe, actor.turnStep, actor.deathStep = foe, nil, nil
    actor.isStrongest, actor.enemies = IsStrongest(actor.isOwn), scene.enemies[actor]
    actor.heroAttackStep = actor.isAttackingHero and actor.isStrongest and not arePlayersLeftOut and stepCount or actor.lastHeroAttackStep
    actor.isSwinging, actor.isResting, actor.isIdle = false, false, actor.isBuilding and targetUnit == nil
    actor.readyStep = actor.firstReadyStep

    -- A Unit Does Not Look Around During A Swing, And Has Done So Right Before It
    actor.lookStep = actor.hitStep ~= nil and actor.firstSwingStep + lookingSteps or 0

    if targetUnit == nil and (actor.movementX ~= 0 or actor.movementY ~= 0) then
        actor.strideX, actor.strideY, actor.walkStep = actor.movementX, actor.movementY, 0
    end

    if actor.isCreep then
        actor.currentHealth, actor.healthStep = actor.health, 0

        -- The Steps From Which On A Health Counts, Each Followed By The Health
        actor.record = { 0, actor.health, healing = actor.healing, maxHealth = actor.maxHealth }
    end

    if not actor.canStrike then
        return
    end

    if foe ~= nil and actor.hitStep ~= nil then
        actor.isSwinging, actor.swingStep = true, actor.firstSwingStep
        Schedule(actor, actor.hitStep)
    elseif targetUnit ~= nil and foe == nil and actor.hitStep ~= nil then
        -- The Target Has Just Died, Which Breaks Off The Swing
        actor.readyStep = 0
        Schedule(actor, actor.isOfLane and 1 or max(1, actor.lookStep))
    else
        actor.isResting = targetUnit ~= nil
        Schedule(actor, actor.freeStep)
    end
end

-- Adds Up What Strikes A Creep In A Step, As The Game Does Before It Lets Anybody Die
local function TakeHits(step)
    local landing, count = landings[step], landingCounts[step]

    for index = 1, count, 2 do
        local creep = landing[index]

        if creep.deathStep == nil then
            local record = creep.record
            local health = creep.currentHealth

            if creep.healthStep <= step then
                health = min(creep.maxHealth, health + creep.healing * (step + 1 - creep.healthStep))
            end

            health = health - landing[index + 1]
            creep.currentHealth, creep.healthStep = health, step + 1
            record[#record + 1] = step + 1
            record[#record + 1] = health
        end
    end

    for index = 1, count, 2 do
        local creep = landing[index]

        if creep.deathStep == nil and creep.currentHealth <= 0 then
            Die(creep, step)
        end
    end
end

-- Works Out What Happens If Each Side Is At Its Strongest, Where Its Players Attack On And All Its Hits Are The Hardest, Or At Its Weakest, Where They Do Not Swing Again And All Its Hits Are The Weakest
-- Leaves Out The Further Swings Of The Players Whom The Future Leaves Out, And Adds The Hits In It That The Bot Thinks Of
local function PlayOut(future, isOwnSideStrongest, isOtherSideStrongest)
    local scene = future.scene

    FindAllEnemies(scene)
    actors = scene.actors
    isOwnStrongest, isOtherStrongest, arePlayersLeftOut = isOwnSideStrongest, isOtherSideStrongest, future.arePlayersLeftOut

    -- Whether All Other Courses Would Be The Same
    playedCourse = { records = {}, isCertain = true }

    for step = 0, stepCount - 1 do
        turnCounts[step], landingCounts[step] = 0, 0
    end

    for _, actor in ipairs(actors) do
        Begin(actor, scene)

        -- Nobody Knows How Long A Player Goes On Attacking
        if actor.isPlayers and actor.turnStep ~= nil then
            local isAttacking = IsAttackingCreep(actor, scene)

            playedCourse.isCertain = playedCourse.isCertain and (arePlayersLeftOut or not isAttacking)

            if not isAttacking or not actor.isStrongest or actor.unit == future.attackingHero or arePlayersLeftOut then
                actor.turnStep = nil
            end
        end

        if actor.isCreep and actor.time == scene.time then
            playedCourse.records[actor.unit] = actor.record
        end
    end

    for _, actor in ipairs(actors) do
        if actor.isCreep then
            for _, flight in ipairs(actor.flights) do
                -- A Player May Have Stopped Before A Launch That Nobody Saw
                local lowest = (flight.isSeen or not flight.source.isPlayers) and flight.lowest or 0

                Land(flight.step, actor, ChooseDamage(flight.isOwn, lowest, flight.highest))
            end
        end
    end

    for _, hit in ipairs(future.hits or {}) do
        Land(hit.step, hit.target, ChooseDamage(true, hit.lowest, hit.highest))
    end

    for step = 0, stepCount - 1 do
        local turn, index = turns[step], 1

        -- Whoever Arrives In This Step Has Another Turn In It
        while index <= turnCounts[step] do
            local actor = turn[index]

            if actor.turnStep == step and actor.deathStep == nil then
                if actor.isSwinging then
                    Hit(actor, step)
                else
                    Decide(actor, step)
                end
            end

            index = index + 1
        end

        if landingCounts[step] > 0 then
            TakeHits(step)
        end
    end

    return playedCourse
end

-- Returns A Name For The Hits That A Bot Tries, Which Is The Same For The Same Hits
local function NameHits(hits)
    local name = ''

    for _, hit in ipairs(hits or {}) do
        name = name .. ' ' .. hit.target.unit:GetUniqueID() .. ' ' .. hit.step .. ' ' .. hit.lowest .. ' ' .. hit.highest
    end

    return name
end

-- Returns A Course In Which Each Side Is At Its Strongest Or At Its Weakest, Which All Bots Of The Team Share Unless It Depends On Their Own Hero
local function GetCourse(future, isOwnSideStrongest, isOtherSideStrongest)
    local scene = future.scene

    -- The Bot's Own Hero Is Always On The Own Side
    local key = future.arePlayersLeftOut and 'withoutPlayers' or isOwnSideStrongest and future.attackingHero or scene
    local name = tostring(isOwnSideStrongest) .. ' ' .. tostring(isOtherSideStrongest) .. NameHits(future.hits)
    local courses = scene.courses[key] or {}

    scene.courses[key] = courses
    courses[name] = courses[name] or PlayOut(future, isOwnSideStrongest, isOtherSideStrongest)

    return courses[name]
end

-- Returns The Courses That Are Played, Which Are Worked Out At The First Question About Them
local function GetCourses(future)
    if future.courses == nil then
        -- A Creep Tends To Live Longest If Its Own Side Is At Its Strongest And The Other One At Its Weakest, And To Die First If It Is The Other Way Round
        future.courses = { GetCourse(future, true, false) }

        if not future.courses[1].isCertain then
            table.insert(future.courses, GetCourse(future, false, true))
        end
    end

    return future.courses
end

local function GetRecordedHealth(record, step)
    local index = #record - 1

    while record[index] > step do
        index = index - 2
    end

    local health = record[index + 1]

    if health <= 0 then
        return 0
    end

    return min(record.maxHealth, health + record.healing * (step - record[index]))
end

local function GetHealthInCourses(courses, creep, step)
    local lowest, highest = math.huge, 0

    for _, course in ipairs(courses) do
        local health = GetRecordedHealth(course.records[creep], step)

        lowest, highest = min(lowest, health), max(highest, health)
    end

    return lowest, highest
end

-- Returns What Is Known About A Creep Whose Health Can Be Told
local function GetCreep(scene, unit)
    local actor = scene.byUnit[unit]

    return actor ~= nil and actor.isCreep and actor.time == scene.time and actor or nil
end

-- Returns Whether What The Bot Has Seen In Its Last Look Still Holds, Which It Does For One More Step At Most, And Not Once Another Bot Has Looked At The Same Units Since
local function IsPresentKnown()
    if present == nil or HoN.GetGameTime() - present.time > stepLength then
        return false
    elseif present.shared.time ~= present.sharedTime then
        present.sharedTime, present.isOutdated = present.shared.time, present.isOutdated or sight.IsOutdated(present.scene)
    end

    return not present.isOutdated
end

-- Returns Whether A Future Is One Of The Last Look, Or An Earlier One As Which Everything Has Come Until Then, And Tells About A Creep
local function CanTell(future, creep)
    if not IsPresentKnown() or future == nil or future.scene ~= present.scene and future.fulfilledScene ~= present.scene then
        return false
    end

    if GetCreep(present.scene, creep) == nil then
        return false
    end

    -- An Earlier Future Can Only Tell What Was Worked Out Then, Since Everybody Has Moved On
    if future.courses == nil then
        return future.scene == present.scene
    end

    return future.courses[1].records[creep] ~= nil
end

-- Returns Whether Anybody Attacks A Hero, Or Anything Flies At It
local function IsAttacked(scene, hero)
    for _, actor in ipairs(scene.actors) do
        if actor.targetUnit == hero and not actor.isOwn then
            return true
        end
    end

    return scene.projectiles[hero] ~= nil
end

-- Looks Again, Unless The Bot Has Done So In This Step
function forecast.Look()
    local hero = object:GetHeroUnit()

    if present ~= nil and present.time == HoN.GetGameTime() then
        return
    end

    present = nil

    if hero ~= nil and hero:IsAlive() then
        local teamBrain = HoN.GetTeamBotBrain()

        -- What The Hero Can Reach Within The Forecast
        local radius = hero:GetMoveSpeed() * horizon / 1000 + hero:GetAttackRange()
        local shared = teamBrain ~= nil and teamBrain.forecasts or ownForecasts
        local scene = GetScene(shared, hero:GetPosition(), radius)
        local actor = scene.byUnit[hero]

        present = { time = scene.time, shared = shared, sharedTime = scene.time, scene = scene, attackingHero = actor ~= nil and IsAttackingCreep(actor, scene) and hero or nil }
    end
end

-- Has The Bot Look Again If It Is Time For That, Which Is To Be Called Once In A Step, Before The Questions Below
-- Little Happens In A Single Step, So The Bots Of A Team Look Together Now And Then, And In Between Only If Their Own Hero Is Under Attack
function forecast.Update()
    local hero, time = object:GetHeroUnit(), HoN.GetGameTime()
    local isTimeToLook = (floor(time / stepLength + 0.5) + object:GetTeam()) % sight.lookingInterval == 0

    if isTimeToLook or hero == nil or not hero:IsAlive() or not IsPresentKnown() or IsAttacked(present.scene, hero) then
        forecast.Look()
    end
end

-- Returns What The Bot Has Seen Of The Fights Around Its Hero In Its Last Look, As "sight.lua" Puts It Together, Or Nothing While Its Hero Is Dead
-- It Holds Only While The Bot Is Thinking In This Frame, Since The Next Look Of Any Bot Of The Team Can Change What It Tells About The Units, So Whoever Needs Something Of It In A Later Frame Has To Copy That
function forecast.GetScene()
    return IsPresentKnown() and present.scene or nil
end

-- Returns Whom Everybody Attacks Whom No Player Controls, Or FALSE For Those Who Attack Nobody
local function GetTargets(scene)
    if scene.targets == nil then
        scene.targets = {}

        for _, actor in ipairs(scene.actors) do
            if not actor.isPlayers then
                scene.targets[actor] = actor.targetUnit or false
            end
        end
    end

    return scene.targets
end

-- Returns What Would Come Of Hits, Each With "target", "time", "lowest", And "highest", To Be Handed To The Questions Below Before The Next Look, On Top Of What Comes In Another Future If One Is Given
-- If It Cannot Tell About One Of The Targets, The Questions Answer Nothing For What This Returns, Which Is Never Nothing Itself, Since They Take That For No Hits At All
-- A Swing Of The Bot's Own That Is In Progress Is In No Forecast, So It Has To Be One Of The Hits To Count
function forecast.TryHits(hits, future)
    if not IsPresentKnown() then
        return {}
    end

    local tried = {}

    for _, hit in ipairs(hits) do
        if not CanTell(present, hit.target) then
            return {}
        end

        table.insert(tried, { target = GetCreep(present.scene, hit.target), step = CountSteps(hit.time - present.time), lowest = hit.lowest, highest = hit.highest })
    end

    future = future or present

    return { time = present.time, scene = present.scene, attackingHero = future.attackingHero, arePlayersLeftOut = future.arePlayersLeftOut, hits = tried }
end

-- Returns The Lowest And The Highest Health That The Bot Would See A Creep Have At A Time In The Courses That Are Played, Before Whatever Lands At That Very Time, Or Nothing If It Cannot Tell, As With A Future Of An Earlier Look
-- What Happens Can Lie Outside Of Them, If A Unit Turns To A Creep That It Did Not Attack, Or If Units Arrive Late
function forecast.GetHealth(creep, time, future)
    future = future or present

    if not CanTell(future, creep) or time > future.time + horizon then
        return nil
    end

    return GetHealthInCourses(GetCourses(future), creep, max(0, (time - future.time) / stepLength))
end

-- Returns When The Lowest Health That "forecast.GetHealth" Tells About A Creep Is No More Than This For The First Time, Or The Highest, Or Nothing If It Is Higher At The End Of The Forecast, Or If The Bot Cannot Tell
-- Each Course Counts With Its First Hit That Leaves So Little, So If The Creep Heals Above That Again Before The Next One, The Answer Can Be A Little Too Early Or Too Late
function forecast.GetFallTime(creep, health, isHighest, future)
    future = future or present

    if not CanTell(future, creep) then
        return nil
    end

    local fallStep = isHighest and 0 or math.huge

    for _, course in ipairs(GetCourses(future)) do
        local record = course.records[creep]
        local step = math.huge

        -- A Creep That Nobody Attacks Can Have Healed Above This By The End
        if record[2] <= health or GetRecordedHealth(record, stepCount) <= health then
            local index = 1

            while index < #record and record[index + 1] > health do
                index = index + 2
            end

            -- What Falls Without A Hit Has Fallen By The End
            step = record[index] or stepCount
        end

        fallStep = isHighest and max(fallStep, step) or min(fallStep, step)
    end

    return fallStep <= stepCount and future.time + fallStep * stepLength or nil
end

-- Returns When Others Kill A Creep At The Earliest And At The Latest In The Courses That Are Played, Without The Latter If They May Not Do So Within The Forecast, Nothing If They Do Not At All, Or FALSE If The Bot Cannot Tell, As With A Future Of An Earlier Look
-- What Happens Can Lie Outside Of Them, As With The Health
function forecast.GetDeathTime(creep, future)
    future = future or present

    if not CanTell(future, creep) then
        return false
    end

    local earliest, latest = stepCount, 0

    for _, course in ipairs(GetCourses(future)) do
        local step = course.records[creep].deathStep or stepCount

        earliest, latest = min(earliest, step), max(latest, step)
    end

    if earliest == stepCount then
        return nil
    end

    return future.time + earliest * stepLength, latest < stepCount and future.time + latest * stepLength or nil
end

-- Returns Whether A Creep Has The Health That It Has In A Future Of An Earlier Look, Or Is Dead As There
function forecast.IsForeseen(future, creep)
    -- The Creep Has Come Only Since Then, Or Nobody Has Asked About Any
    if future.courses == nil or future.courses[1].records[creep] == nil then
        return false
    end

    -- One That Has Died Is Gone After A While
    local health = creep:IsValid() and creep:GetHealth() or nil
    local lowest, highest = GetHealthInCourses(future.courses, creep, (HoN.GetGameTime() - future.time) / stepLength)

    -- A Creep Is Shown With Whole Points Of Health
    return health == nil and lowest <= 0 or health ~= nil and health >= lowest - 1 and health <= highest + 1
end

-- Returns Whether Everything Has Come As In A Future Of An Earlier Look So Far, As Far As The Bot Has Seen It In Its Last One
function forecast.IsFulfilled(future)
    local scene = forecast.GetScene()

    if future == nil or future.scene == nil or scene == nil then
        return false
    elseif scene == future.scene then
        return true
    end

    -- Whoever Has Turned To Another Target Changes What Comes Long Before The Health Of A Creep Shows It
    for actor, targetUnit in pairs(future.targets) do
        if actor.time == scene.time and (actor.targetUnit or false) ~= targetUnit then
            return false
        end
    end

    for _, creep in ipairs(scene.actors) do
        if creep.isOfLane and creep.time == scene.time and not forecast.IsForeseen(future, creep.unit) then
            return false
        end
    end

    for unit in pairs(future.courses ~= nil and future.courses[1].records or {}) do
        if GetCreep(scene, unit) == nil and not forecast.IsForeseen(future, unit) then
            return false
        end
    end

    future.fulfilledScene = scene

    return true
end

-- Returns What Would Come If No Player Struck Again, To Be Handed To The Questions Above Before The Next Look
-- If An Earlier Answer Is Enough, The Last One Is Returned As Long As Everything Comes As In It, Which Saves Playing It Again
function forecast.LeaveOutPlayers(isEarlierEnough)
    local scene = forecast.GetScene()

    if scene == nil then
        return {}
    elseif not isEarlierEnough or undisturbed == nil or undisturbed.courses == nil or not forecast.IsFulfilled(undisturbed) then
        undisturbed = { time = scene.time, scene = scene, targets = GetTargets(scene), arePlayersLeftOut = true }
    end

    return undisturbed
end
