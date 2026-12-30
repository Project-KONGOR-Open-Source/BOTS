-- Why The Bot Does What It Does, Written Down For Whoever Looks Into The Match Later: Each Decision With Its Reasons, And The Last Seconds Before Something Went Otherwise Than Planned
-- The Readme Lists Everything That Is Written Here, And Says What Has To Be Done For Something New
-- The Brain Only Tells The Journal, And Never Asks It Anything; The Journal Never Asks The Brain For Anything That Changes What The Bot Does Next, Such As A Random Number, And Keeps Its Own Mistakes To Itself

local object = getfenv(0).object

object.journal = {}

local journal = object.journal

-- How Many Changes Of A Decision Are Told At Once, And After How Long One More May Be; The Changes Above That Are Only Counted, Until The Decision Has Stayed The Same Or Has Been Going To And Fro For This Long, In Milliseconds
local changeLimit, changeInterval, settlingTime, countingTime = 3, 2000, 1000, 5000

-- How Many Pictures Of The Last Seconds Are Kept, How Long It Is From One To The Next, In Milliseconds, And How Far From The Hero A Unit Is In Them At Most, In Game Units
local pictureCount, pictureInterval, pictureRadius = 10, 1000, 1500

-- A Longer Text Would Be Cut By The Match Server
local textLimit = 1900

-- How Many Creeps A Decision About Them Names At Most
local creepLimit = 3

-- After How Long Another Lost Creep Is Shown In Pictures, Since A Bot That Loses One After Another Would Otherwise Fill The Log With Them, In Milliseconds
local lossInterval = 30000
local nextLossTime = 0

-- How Long After The Hero Last Planned To Take A Creep It Counts As Lost, And How Long A Shot Is In The Air At Most, In Milliseconds
local wantedTime, flyingTime = 1000, 1500

-- How Soon After A Hit Of The Hero A Creep Has To Be Dead, And Counted For The Hero, To Have Died Of That Hit, In Milliseconds
local resultTime = 250

-- How Much More Another Place Has To Bring Until Danger Is What Keeps The Hero Away From It, In The Worth Of Creeps
local temptingWorth = 10

local floor, huge, min, sqrt = math.floor, math.huge, math.min, math.sqrt
local concat, insert = table.concat, table.insert

-- What Was Decided Last About Each Subject
local decisions = {}

-- The Pictures Of The Last Seconds, Of Which The Oldest Makes Room For The Next One, And Who Has Hurt The Hero How Much Since The Last One
local pictures, lastPicture, nextPictureTime = {}, 0, 0
local wounds = {}

-- The Creeps That The Hero Means To Take, By Their Units, How Many Creeps The Game Has Counted For It, And When That Has Gone Up
local wanted = {}
local formerKills, takenTime

-- What Keeps The Hero From Acting Now, If Anything Does, And Since When
local hindrances, hinderedTime

local wasAlive, hasNamedHeroes = false, false

-- How Often Each Module Has Made A Mistake Since The Journal Has Told It Last, With What Was Wrong, And From When On It May Tell That Again; As Often As This, In Milliseconds, Since Nobody Tells A Bot That The Match Is About To End
local errors = {}
local errorInterval = 60000

-- Whether The Match Server Writes Anything Down, And The Time Of The Look From Which The Journal Has Taken In What The Bot Sees
local isOpen, lookedTime = false, nil

local stepLength = object.attack.stepLength

-----------------------------------------------------------------------------
-- How Everything Is Written
-----------------------------------------------------------------------------

-- Returns A Number Without Its Fraction; What Costs More Than Anything Costs The Hero Its Life
local function Round(number)
    return number == huge and 'death' or number == -huge and '-death' or tostring(floor(number + 0.5))
end

-- Returns The Names Of Those Who Do Damage, Each With How Much, Or Nothing If Nobody Does
local function ListDamage(damages)
    local parts = {}

    for name, damage in pairs(damages) do
        insert(parts, name .. ',' .. Round(damage))
    end

    table.sort(parts)

    return parts[1] ~= nil and concat(parts, ';') or nil
end

-- Returns What The Bot Knows Whatever It Decides: The Health Of The Hero, And Each Hero Of The Enemy That It Sees Or Remembers, With How Far Away That Is, Its Health, And How Many Milliseconds Ago It Was Seen, If It Is Not Now
local function GetKnowledge()
    local hero, scene = object:GetHeroUnit(), object.forecast.GetScene()

    if hero == nil then
        return ''
    end

    local enemies, position = {}, hero:GetPosition()

    for _, actor in ipairs(scene ~= nil and scene.actors or {}) do
        if not actor.isOwn and actor.isPlayers and actor.unit:IsHero() then
            local distance = sqrt((actor.startX - position.x) ^ 2 + (actor.startY - position.y) ^ 2)
            local age = scene.time - actor.time

            insert(enemies, actor.typeName .. ',' .. Round(distance) .. ',' .. Round(actor.health) .. (age > 0 and ',' .. age or ''))
        end
    end

    return ' health:' .. Round(hero:GetHealth()) .. '/' .. Round(hero:GetMaxHealth()) .. (enemies[1] ~= nil and ' enemies:' .. concat(enemies, ';') or '')
end

-----------------------------------------------------------------------------
-- Decisions
-----------------------------------------------------------------------------

-- Returns A Text That Is To Be Written Behind A Choice, Or That The Bot Has Failed To Put It Together
local function Describe(GetText, ...)
    local succeeded, text = pcall(GetText, ...)

    if succeeded then
        return text
    end

    object.brain.NoteError('journal', text)

    return ' reasons:failed'
end

-- Returns The Reasons Of A Choice With What The Bot Knows, Which Belongs To Them, While A Choice Without Any Says Everything By Itself
local function DescribeReasons(GetReasons, ...)
    local reasons = GetReasons(...)

    return reasons ~= '' and ' ' .. reasons .. GetKnowledge() or ''
end

-- Tells What The Bot Has Decided About A Subject, Once For Each Time That The Choice Changes; "GetReasons" Gets The Arguments Behind It, And Is Asked Only Then
-- A Choice That Goes To And Fro All The Time Is Counted Instead Of Told, Since The Reader Needs To Know That It Does, And Not Each Time Anew Why
function journal.Note(subject, choice, GetReasons, ...)
    local decision = decisions[subject]

    -- Most Calls End Here, So This Comes Before The Match Server Is Asked For Anything
    if choice == nil or decision ~= nil and decision.choice == choice or not object:IsDecisionLogOpen() then
        return
    end

    local now = HoN.GetGameTime()

    if decision == nil then
        decision = { allowance = changeLimit, allowanceTime = now, changeCount = 0 }
        decisions[subject] = decision
    end

    decision.choice, decision.reasons = choice, GetReasons ~= nil and Describe(DescribeReasons, GetReasons, ...) or ''

    if decision.changeCount == 0 then
        decision.allowance = min(changeLimit, decision.allowance + (now - decision.allowanceTime) / changeInterval)
        decision.allowanceTime = now

        if decision.allowance >= 1 then
            decision.allowance = decision.allowance - 1
            object:LogDecision(subject .. ' ' .. tostring(choice) .. decision.reasons)

            return
        end

        decision.countingStart = now
    end

    decision.changeCount, decision.changedTime = decision.changeCount + 1, now
end

-- Tells The Last Of The Changes That Were Only Counted, With How Long It Has Held By Now, And How Many Came Before It Within Which Time; Its Reasons Are Those Of The Moment When It Was Made
local function TellCounted(subject, decision, now)
    local held = now - decision.changedTime

    object:LogDecision(subject .. ' ' .. tostring(decision.choice)
        .. (held > 0 and ' held:' .. held or '')
        .. (decision.changeCount > 1 and ' changes:' .. decision.changeCount - 1 .. ' within:' .. decision.changedTime - decision.countingStart or '')
        .. decision.reasons)

    decision.changeCount, decision.allowance, decision.allowanceTime = 0, 0, now
end

-- Tells The Decisions Whose Changes Were Only Counted, Once They Have Settled, Or All Of Them At The End
local function TellSettled(now, isEnd)
    for subject, decision in pairs(decisions) do
        if decision.changeCount > 0 and (isEnd or now - decision.changedTime >= settlingTime or now - decision.countingStart >= countingTime) then
            TellCounted(subject, decision, now)
        end
    end
end

-- Ends What Was Decided About A Subject, After Which The Same Choice Is Told Again
local function EndDecision(subject)
    local decision = decisions[subject]

    if decision ~= nil and decision.choice ~= nil then
        if decision.changeCount > 0 then
            TellCounted(subject, decision, HoN.GetGameTime())
        end

        decision.choice = nil
    end
end

-- Ends Everything That Was Decided, So That The Bot Tells Whatever It Decides From Now On, As A Scene Needs It That Is About To Begin
function journal.EndDecisions()
    TellSettled(HoN.GetGameTime(), true)
    decisions = {}
end

-- Returns Which Errors The Level Of The Bot Makes It Commit At A Creep, If Any: How Many Milliseconds Late Its Swing Begins, By How Many Percent Its Damage Is Higher Than It Takes It To Be, And By How Many Percent It Takes The Worth Of The Creep For Too High
local function DescribeErrors(unit)
    local delay, damageError, judgementError = object.levels.GetErrors('swing', unit)

    if delay == nil or delay == 0 and damageError == 0 and judgementError == 0 then
        return ''
    end

    return ' errors:' .. Round(delay) .. ',' .. Round(damageError * 100) .. ',' .. Round(judgementError * 100)
end

-- Returns A Creep As A Decision Names It: The Type, The Health, What It Is Worth, And What The Hero Loses For It At Most
local function DescribeCreep(creep)
    local unit = creep.unit

    -- The Bot Does Not Ask What A Creep Costs That Brings Nothing
    return unit:GetTypeName() .. ',' .. Round(unit:GetHealth()) .. ',' .. Round(unit:GetMaxHealth()) .. ',' .. Round(creep.judgedWorth) .. ',' .. Round(creep.judgedWorth > 0 and creep.loss or 0)
end

-- Returns Whether A Shot Of The Hero That Is To Take A Creep Is On Its Way; Once It Is, The Bot Plans For The Next Creep
local function HasShotAt(unit, now)
    local want, timing = wanted[unit], object:GetHeroUnit():GetAttackTiming()

    return want ~= nil and (want.launchedTime ~= nil and now - want.launchedTime <= flyingTime or want.isSwungAt == true and timing.impactTime == nil and timing.readyTime ~= nil)
end

local function IsBetterCreep(first, second)
    return first.judgedWorth - first.loss > second.judgedWorth - second.loss
end

-- Returns The Creeps That The Hero Thinks Of: Those Of Its Plan In Their Order, Each With In How Many Milliseconds The First Hit Lands, Or The One That Takes It If It Comes Later, And Then The Most Valuable Ones That The Plan Leaves Out, With "flying" Behind Those That A Shot Is On Its Way To, And When An Enemy Hero Could Take The First Of Them
local function DescribeCreeps(plan, creeps)
    local now = HoN.GetGameTime()
    local planned, others, landingTimes, byUnit, parts = {}, {}, {}, {}, {}

    for _, creep in ipairs(creeps) do
        byUnit[creep.unit] = creep
    end

    for _, swing in ipairs(plan) do
        if landingTimes[swing.target] == nil then
            insert(planned, byUnit[swing.target])
            landingTimes[swing.target] = swing.landingTime
        elseif swing.takes and swing.target ~= plan[1].target then
            landingTimes[swing.target] = swing.landingTime
        end
    end

    for _, creep in ipairs(creeps) do
        if landingTimes[creep.unit] == nil then
            insert(others, creep)
        end
    end

    table.sort(others, IsBetterCreep)

    for index = 1, min(creepLimit, #creeps) do
        local creep = planned[index] or others[index - #planned]
        local landingTime = landingTimes[creep.unit]

        insert(parts, DescribeCreep(creep) .. (landingTime ~= nil and ',' .. landingTime - now or HasShotAt(creep.unit, now) and ',flying' or ''))
    end

    local rivalTime = object.farming.GetRivalTime(planned[1])

    return 'creeps:' .. concat(parts, ';') .. (rivalTime ~= nil and ' rival:' .. rivalTime or '') .. DescribeErrors(planned[1].unit)
end

-- Returns The Best Creep That Costs More Than It Brings, One That Brings Nothing, One That A Shot Of The Hero Is On Its Way To, And The Best One That No Hit Of The Hero Takes, Each With What Speaks Against Another Hit, Or "none" If No Creep Gets Weak Enough
local function DescribeRefused(creeps, refused)
    local now, dangerous, worthless, others, parts = HoN.GetGameTime(), {}, nil, {}, {}

    for _, creep in ipairs(refused) do
        if creep.judgedWorth > 0 then
            insert(dangerous, creep)
        else
            worthless = worthless or creep
        end
    end

    for _, creep in ipairs(creeps) do
        if HasShotAt(creep.unit, now) then
            insert(parts, DescribeCreep(creep) .. ',flying')
        else
            insert(others, creep)
        end
    end

    table.sort(dangerous, IsBetterCreep)
    table.sort(others, IsBetterCreep)

    if dangerous[1] ~= nil then
        insert(parts, DescribeCreep(dangerous[1]) .. ',danger')
    end

    if worthless ~= nil then
        insert(parts, DescribeCreep(worthless) .. ',worthless')
    end

    if others[1] ~= nil then
        -- The Hero Would Have Taken A Creep That Nothing Speaks Against
        insert(parts, DescribeCreep(others[1]) .. ',' .. (object.farming.GetObstacle(others[1].unit) or 'unsure'))
    end

    return parts[1] ~= nil and 'refused:' .. concat(parts, ';') or 'refused:none'
end

local function DescribeHindrance(hindrance)
    return 'by:' .. hindrance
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
local function FollowPlan(plan)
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

-- Takes In What The Hero Means To Do With The Creeps, Of Which "creeps" Has All That Are Worth What They Cost, And "refused" The Others, And Remembers Which Of Them It Means To Take
function journal.NotePlan(plan, creeps, refused)
    if not isOpen then
        return
    end

    local now, first = HoN.GetGameTime(), plan[1]

    FollowPlan(plan)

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

    if object.health.IsGoingHome() then
        -- The Hero Goes On Planning, But Does Not Go By It
        journal.Note('creep', 'home')
    elseif first == nil then
        local hindrance = object.farming.GetHindrance()

        if hindrance ~= nil then
            journal.Note('creep', 'unable', DescribeHindrance, hindrance)
        else
            journal.Note('creep', 'none', DescribeRefused, creeps, refused)
        end
    else
        journal.Note('creep', (first.takes and 'take#' or 'prepare#') .. first.target:GetUniqueID(), DescribeCreeps, plan, creeps)
    end
end

-- Returns What The Hero Gets At A Place And What It Can Lose There, In The Worth Of Creeps, Whether It Is There Already Or On Its Way There, What It Costs To Stand In The Way Of The Own Creeps, And Who Would Hurt It There How Much
-- The Bot Counts The Place That The Hero Has Already A Little Higher Than Others, Which Is Left Out Here, Since It Brings Nothing
local function DescribePlace(name, place, dangers, GetDamageOf, tolerance)
    local gain = place.gain - (place.isKept and object.positioning.movingWorth or 0) + place.blockingCost
    local damages, sum = {}, 0

    for _, danger in ipairs(dangers) do
        local damage = GetDamageOf(danger, place.x, place.y, place.arrivalTime, place.leavingTime, tolerance)

        if damage > 0 then
            damages[danger.actor.typeName] = (damages[danger.actor.typeName] or 0) + damage
            sum = sum + damage
        end
    end

    -- The Bot Stops Counting Once A Place Is Worse Than Another One, So Its Own Figure Can Be Too Small
    -- Nobody Knows What A Tower Does That The Team Does Not See, So The Bot Takes It For Deadly
    local loss, damage = sum > 0 and object.health.GetCost(sum) or 0, ListDamage(damages)
    local isAtUnseenTower = loss < huge and place.worth == -huge

    return name .. ':' .. Round(gain) .. ',' .. (isAtUnseenTower and 'tower' or Round(loss))
        .. ((place.isKept or place.blockingCost > 0) and ',' .. (place.isKept and 'kept' or '') .. (place.blockingCost > 0 and ',' .. Round(place.blockingCost) or '') or '')
        .. (damage ~= nil and ' ' .. name .. '-damage:' .. damage or '')
end

-- Returns Why The Hero Stands Where It Does: What The Place Brings And Costs, And The Same For The One From Which Danger Keeps The Hero Away
local function DescribePlaces(best, tempting, ...)
    local parts = {}

    if best ~= nil then
        insert(parts, DescribePlace('here', best, ...))
    end

    if tempting ~= nil then
        insert(parts, DescribePlace('there', tempting, ...))
    end

    return concat(parts, ' ')
end

-- Returns Whether Nobody Can Walk To A Place, Which The Bot Asks Itself Only For One That Is Better Than Those Before It
local function IsBlocked(place)
    return place.isBlocked or place.isBlocked == nil and not HoN.IsWalkable(Vector3.Create(place.x, place.y))
end

-- Takes In Which Of The Places The Hero Has Chosen, If It Survives At Any, And Finds Out Whether It Would Stand Somewhere Else If Nobody Could Hurt It There
function journal.NotePlace(best, places, ...)
    if not isOpen then
        return
    end

    local tempting

    for _, place in ipairs(places) do
        if place.worth < place.gain and (best == nil or place.gain >= best.gain + temptingWorth) and (tempting == nil or place.gain > tempting.gain) and not IsBlocked(place) then
            tempting = place
        end
    end

    journal.Note('place', best == nil and 'nowhere' or tempting ~= nil and 'back' or 'best', DescribePlaces, best, tempting, ...)
end

-- Returns The Plans Between Which The Bot Has Chosen, The Chosen One First, Each With What It Brings, How Long It Takes, How Likely The Hero Is To Die Of It In Percent, By How Many Percent The Bot Takes Its Worth For Too High, And Whether The Hero Had Begun It; And What The Death Of The Hero Would Cost, If It Could Die
local function DescribeChoice(chosen, plans, kept)
    local parts, isDangerous = {}, false

    for _, plan in ipairs(plans) do
        local _, _, judgementError = object.levels.GetErrors('plan', plan.name)

        isDangerous = isDangerous or plan.risk > 0
        insert(parts, plan == chosen and 1 or #parts + 1, concat({ plan.name, Round(plan.worth), Round(plan.duration), Round(plan.risk * 100), Round((judgementError or 0) * 100), plan == kept and 'kept' or nil }, ','))
    end

    return parts[1] == nil and '' or 'plans:' .. concat(parts, ';') .. (isDangerous and ' death:' .. Round(object.worth.GetDeathCost()) or '')
end

-- Takes In Which Plan Gets The Hero, If Any Does, Between Which It Was Chosen, And Which Of Them The Hero Had Begun, If It Had
function journal.NoteChoice(chosen, plans, kept)
    if isOpen then
        journal.Note('plan', chosen ~= nil and chosen.name or 'none', DescribeChoice, chosen, plans, kept)
    end
end

-- Returns How Much Health The Hero Expects To Have, How Much Of That Its Items Still Give It, And What It Is Worth To Use Another One, With How Much Health That Gives Back
local function DescribeHealth(item, expected, pending)
    return 'expected:' .. Round(expected)
        .. (pending > 0 and ' pending:' .. Round(pending) or '')
        .. (item ~= nil and ' item:' .. Round(item.worth) .. ',' .. Round(item.healed) or '')
end

local function DescribeUnweighed()
    return 'weighed:no'
end

-- Takes In What The Hero Does For Its Health, By The Plan That It Has Chosen, Where "expected" Is How Much Health Is Left Once Everything Has Landed That Is In The Air, And Once Its Items Have Worked, Of Which "pending" Is What They Still Give
-- A Hero That Is Healthy Enough, Or That Dies Wherever It Stands, Has Not Weighed Anything, So It Has Neither Of Them
function journal.NoteHealth(plan, item, expected, pending)
    if not isOpen then
        return
    end

    local isGoingHome, isFleeing = object.health.IsGoingHome(), plan ~= nil and plan.name == 'flee'

    if not isGoingHome then
        EndDecision('way')
    end

    local choice = isFleeing and 'flee' or isGoingHome and 'home' or item ~= nil and 'use#' .. item.item:GetTypeName() or expected == nil and 'healthy' or 'stay'

    if expected == nil then
        journal.Note('health', choice, DescribeUnweighed)
    else
        journal.Note('health', choice, DescribeHealth, item, expected, pending)
    end
end

local function DescribeWay(cost, damage)
    -- A Hero That Is Chased Does Not Weigh The Ways That Lead Back, And Goes Straight Home If All Of Them Do
    return 'cost:' .. (damage == huge and 'unknown' or Round(cost))
end

-- Takes In Which Way Home The Hero Has Chosen, And What It Can Cost Until The Hero Is Some Way Nearer To Its Home, With How Much Damage It Takes On Average Until Then, Which Is Endless If Nobody Has Weighed That
function journal.NoteWay(isStraight, cost, damage)
    if isOpen then
        journal.Note('way', isStraight and 'straight' or 'around', DescribeWay, cost, damage)
    end
end

-----------------------------------------------------------------------------
-- Pictures Of The Last Seconds
-----------------------------------------------------------------------------

-- Puts A Unit Into A Picture
local function AddUnit(picture, unit, name, level, x, y, health, targetUnit, age)
    local count = picture.count + 1
    local entry = picture.units[count] or {}

    picture.count, picture.units[count] = count, entry
    entry.unit, entry.name, entry.level, entry.x, entry.y, entry.health, entry.targetUnit, entry.age = unit, name, level, x, y, health, targetUnit, age
end

-- Keeps How Everything Around The Hero Is Now, In The Tables Of The Oldest Picture; The Name Of A Unit Begins With A Sign For Its Side, And That Of A Neutral One With None
local function TakePicture(hero, scene, heroActor)
    local heroX, heroY, neutralTeam = heroActor.startX, heroActor.startY, HoN.GetNeutralTeam()

    lastPicture = lastPicture % pictureCount + 1

    local picture = pictures[lastPicture] or { units = {} }

    pictures[lastPicture] = picture
    picture.time, picture.matchTime, picture.count, picture.isShown = HoN.GetGameTime(), HoN.GetMatchTime(), 0, false
    picture.hero, picture.x, picture.y, picture.health, picture.maximum, picture.level = hero, heroX, heroY, hero:GetHealth(), hero:GetMaxHealth(), hero:GetLevel()
    picture.wounds, wounds = wounds, {}

    -- The Plan And The Place Are Those Of The Last Frame, Which The Hero Still Follows
    picture.swing, picture.place = object.farming.GetSwings()[1], object.brain.destination
    picture.states = hero:GetStates()

    -- A Hero That Has No Creep To Hit Goes To Where The Creeps Of Its Lane Meet, Which The Team Can Remember From Long Ago
    picture.meeting = object.brain.lane ~= nil and object.map.GetCreepMeeting(object.brain.lane) or nil

    -- The Hero Can Go Around A Creep Of The Jungle That Takes No Part In Any Fight
    for _, actors in ipairs { scene.actors, scene.bystanders } do
        for _, actor in ipairs(actors) do
            local x, y = actor.startX - heroX, actor.startY - heroY

            if actor ~= heroActor and x * x + y * y <= pictureRadius * pictureRadius then
                -- Creeps Have No Levels
                AddUnit(picture, actor.unit, (actor.isOwn and '+' or actor.team ~= neutralTeam and '-' or '') .. actor.typeName, not actor.isCreep and actor.unit:GetLevel() or 1, x, y, actor.health, actor.targetUnit, scene.time - actor.time)
            end
        end
    end

    -- A Tower That Nobody Sees Stands On The Map All The Same
    for _, tower in ipairs(object.map.GetEnemyTowers()) do
        local x, y = tower.position.x - heroX, tower.position.y - heroY

        if scene.byUnit[tower.unit] == nil and x * x + y * y <= pictureRadius * pictureRadius then
            AddUnit(picture, tower.unit, '-' .. tower.unit:GetTypeName(), tower.unit:GetLevel() or 1, x, y)
        end
    end
end

-- Returns The Units Of A Picture In Groups Of The Same Name And Level, And The Number Of Each, By Which Another Unit Names It As Its Target; The Hero Itself Has The Number 0
local function GroupUnits(picture)
    local groups, byName, numbers = {}, {}, { [picture.hero] = 0 }
    local number = 0

    for index = 1, picture.count do
        local entry = picture.units[index]
        local name = entry.level > 1 and entry.name .. '/' .. entry.level or entry.name

        if byName[name] == nil then
            byName[name] = { name = name }
            insert(groups, byName[name])
        end

        insert(byName[name], entry)
    end

    for _, group in ipairs(groups) do
        for _, entry in ipairs(group) do
            number = number + 1
            numbers[entry.unit] = number
        end
    end

    return groups, numbers
end

-- Returns A Picture In Pieces: What It Begins With, Such As How The Hero Is And What It Is About To Do, And Each Unit With The Name Of Its Group, Where It Is From The Hero, Its Health, The Number Of Its Target, And How Many Milliseconds Ago It Was Seen, As Far As There Is Anything To Tell
local function DescribePicture(picture)
    local groups, numbers = GroupUnits(picture)
    local hurt, target, place, meeting = ListDamage(picture.wounds), picture.swing ~= nil and numbers[picture.swing.target] or nil, picture.place, picture.meeting
    local beginning = ' me:' .. concat({ Round(picture.x), Round(picture.y), Round(picture.health), Round(picture.maximum), picture.level }, ',')
        .. (hurt ~= nil and ' hurt:' .. hurt or '')
        .. (target ~= nil and ' plan:' .. (picture.swing.takes and 'take,' or 'prepare,') .. target or '')
        .. (place ~= nil and ' to:' .. Round(place.x - picture.x) .. ',' .. Round(place.y - picture.y) or '')
        .. (meeting ~= nil and ' meeting:' .. Round(meeting.x - picture.x) .. ',' .. Round(meeting.y - picture.y) or '')
    local pieces, states = {}, {}

    -- What Works On The Hero For A While, Such As A Potion, Is Part Of What It Goes By
    for _, state in ipairs(picture.states) do
        if state.remainingTime ~= nil then
            insert(states, state.name .. ',' .. Round(state.remainingTime))
        end
    end

    if states[1] ~= nil then
        beginning = beginning .. ' states:' .. concat(states, ';')
    end

    for _, group in ipairs(groups) do
        for _, entry in ipairs(group) do
            local target, age = numbers[entry.targetUnit], entry.age or 0

            insert(pieces, {
                name = group.name,
                text = Round(entry.x) .. ',' .. Round(entry.y) .. ',' .. (entry.health ~= nil and Round(entry.health) or '') .. ((target ~= nil or age > 0) and ',' .. (target or '') or '') .. (age > 0 and ',' .. age or '')
            })
        end
    end

    return beginning, pieces
end

-- Writes Pictures In As Few Lines As They Need; Each Line Begins With The Names That Occur In It, Which Its Pictures Call By Their Numbers, And A Picture That Goes On In Another Line Says There With Which Unit
local function WritePictures(shown)
    local names, numbers, parts, length = {}, {}, {}, 0

    local function EndLine()
        if parts[1] ~= nil then
            object:LogDecision('pictures names:' .. concat(names, ';') .. concat(parts))
            names, numbers, parts, length = {}, {}, {}, 0
        end
    end

    local function Add(text)
        insert(parts, text)
        length = length + #text
    end

    for _, picture in ipairs(shown) do
        local beginning, pieces = DescribePicture(picture)
        local size, formerName = #beginning, nil

        for _, piece in ipairs(pieces) do
            size = size + #piece.text + 1 + (numbers[piece.name] == nil and #piece.name + 4 or 3)
        end

        -- A Picture That Fits Into A Line Of Its Own Is Not Divided
        if length + size > textLimit then
            EndLine()
        end

        Add(' / at:' .. picture.matchTime .. beginning)

        for index, piece in ipairs(pieces) do
            if length + #piece.text + #piece.name + 10 > textLimit then
                EndLine()
                Add(' / at:' .. picture.matchTime .. ' first:' .. index)
                formerName = nil
            end

            if numbers[piece.name] == nil then
                insert(names, piece.name)
                numbers[piece.name], length = #names, length + #piece.name + 1
            end

            Add((piece.name == formerName and '|' or (formerName == nil and ' units:' or ';') .. numbers[piece.name] .. '=') .. piece.text)
            formerName = piece.name
        end
    end

    EndLine()
end

-- Shows The Last Seconds As The Bot Saw Them, From The Newest Picture To The Oldest, Without Those That It Has Shown For An Earlier Mistake
local function ShowLastSeconds()
    local shown = {}

    for age = 0, pictureCount - 1 do
        local picture = pictures[(lastPicture - age - 1) % pictureCount + 1]

        if picture ~= nil and not picture.isShown and HoN.GetGameTime() - picture.time <= pictureCount * pictureInterval then
            picture.isShown = true
            insert(shown, picture)
        end
    end

    WritePictures(shown)
end

-- Returns What Went Otherwise Than Planned, With What The Bot Knows
local function DescribeMistake(GetDetails, ...)
    local details = GetDetails ~= nil and GetDetails(...) or ''

    return (details ~= '' and ' ' .. details or '') .. GetKnowledge()
end

-- Tells That Something Went Otherwise Than Planned, With What "GetDetails" Returns, And Shows The Last Seconds Before It
function journal.Tell(what, GetDetails, ...)
    if object:IsDecisionLogOpen() then
        object:LogDecision('mistake ' .. what .. Describe(DescribeMistake, GetDetails, ...))
        ShowLastSeconds()
    end
end

-- Returns What Was Wrong As A Single Word, Without Where The File Is, Since A Field Ends With A Space
local function DescribeProblem(message)
    return (message:gsub('^.*/', ''):gsub('[^%w%.]+', '_'):gsub('_$', ''))
end

-- Tells How Often Each Module Has Made A Mistake Since The Last Time, Or At The End Whether Or Not It Is Time For That Again
local function TellErrors(now, isEnd)
    for name, noted in pairs(errors) do
        if noted.count > 0 and (isEnd or now >= noted.nextTime) and object:IsDecisionLogOpen() then
            object:LogDecision('mistake error#' .. name .. ' count:' .. noted.count .. ' problem:' .. noted.problem)
            noted.count, noted.nextTime = 0, now + errorInterval
        end
    end
end

-- Takes In A Mistake That A Module Has Made, Of Which The First One Is Told At Once, So That The Reader Knows From When On The Bot Did Not Play As It Should
function journal.NoteError(name, message)
    local noted, now = errors[name], HoN.GetGameTime()

    if noted == nil then
        noted = { count = 0, nextTime = now }
        errors[name] = noted
    end

    if noted.count == 0 then
        noted.problem = DescribeProblem(message)
    end

    noted.count = noted.count + 1
    TellErrors(now, false)
end

-----------------------------------------------------------------------------
-- What Went Otherwise Than Planned
-----------------------------------------------------------------------------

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
        journal.Tell(what, DescribeLoss, want)
    end
end

-- Looks Which Of The Creeps That The Hero Means To Take Have Died, And Tells About Those That Somebody Else Has Taken
local function FollowCreeps(hero, heroActor, now)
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

-- Returns What Keeps The Hero From Acting Now, Or Nothing If Nothing Does
local function ListHindrances(hero)
    local parts = {}

    if hero:IsStunned() then
        insert(parts, 'stunned')
    end

    if hero:IsSilenced() then
        insert(parts, 'silenced')
    end

    if hero:IsDisarmed() then
        insert(parts, 'disarmed')
    end

    if hero:IsImmobilized() then
        insert(parts, 'immobilised')
    end

    return parts[1] ~= nil and concat(parts, ',') or nil
end

-- Tells What Has Kept The Hero From Acting, Once That Is Over Or Has Changed, And For How Long It Has
-- None Of It Is Only Counted, However Fast It Comes And Goes, Since The Lines Are Short, And Each Can Be The Reason For What Goes Wrong Next
local function FollowHindrances(current, now)
    if current == hindrances then
        return
    end

    if hindrances ~= nil then
        object:LogDecision('hindered ' .. hindrances .. ' held:' .. now - hinderedTime)
    end

    hindrances, hinderedTime = current, now
end

-- Returns The Name Of Each Hero Of The Match As Players Know It, Behind Its Name In The Game's Files
local function NameHeroes()
    local parts, isNamed = {}, {}

    for _, team in ipairs { HoN.GetLegionTeam(), HoN.GetHellbourneTeam() } do
        for _, hero in pairs(HoN.GetHeroes(team)) do
            local typeName = hero:GetTypeName()

            if not isNamed[typeName] then
                isNamed[typeName] = true
                insert(parts, typeName .. ':"' .. GetHeroDisplayNameFromDB(typeName) .. '"')
            end
        end
    end

    table.sort(parts)

    return concat(parts, ' ')
end

-- Returns What The Hero Carries, Each Item With Its Charges If It Has Any
local function ListItems(hero)
    local parts = {}

    for _, item in pairs(hero:GetInventory()) do
        local charges = item:GetCharges()

        insert(parts, item:GetTypeName() .. (charges > 0 and ',' .. charges or ''))
    end

    table.sort(parts)

    return parts[1] ~= nil and concat(parts, ';') or 'nothing'
end

-- Takes In Who Has Hurt The Hero, And Which Creeps It Has Hit
local function TakeInEvents(events, now)
    for _, event in ipairs(events) do
        local want = event.Type == 'Attack' and event.TargetUnit ~= nil and wanted[event.TargetUnit] or nil

        if want ~= nil then
            want.hitCount, want.hitTime, want.launchedTime = want.hitCount + 1, now, nil
        elseif event.Type == 'Damage' then
            local name = event.SourceName or 'unseen'

            wounds[name] = (wounds[name] or 0) + event.DamageApplied
        end
    end
end

-- Tells That The Hero Has Died, After Which It Has Nothing Left To Follow
local function TellDeath(now)
    local hurt = ListDamage(wounds)

    -- What Led To The Death Comes Before It
    TellSettled(now, true)
    TellErrors(now, true)
    EndDecision('way')
    FollowHindrances(nil, now)
    wanted, wounds, formerKills = {}, {}, nil
    journal.Tell('death', function() return hurt ~= nil and 'hurt:' .. hurt or '' end)
end

-- Keeps The Last Seconds In Mind, And Looks Whether Something Has Gone Otherwise Than Planned, Which Is To Be Called Once In A Frame After The Bot Has Looked Around
function journal.Update()
    local hero, scene, now = object.brain.heroUnit, object.forecast.GetScene(), HoN.GetGameTime()

    if isOpen then
        TakeInEvents(object.brain.events, now)
    end

    -- Until The Bot Looks Around Again, There Is Nothing New To Take In
    if scene ~= nil and scene.time == lookedTime then
        return
    end

    isOpen, lookedTime = object:IsDecisionLogOpen(), scene ~= nil and scene.time or nil

    -- What Changes While Nobody Reads Is Not Noted
    if not isOpen and next(decisions) ~= nil then
        decisions = {}
    end

    if hero == nil or not isOpen then
        wasAlive, hindrances = false, nil

        return
    end

    TellSettled(now, false)
    TellErrors(now, false)

    -- A Dead Hero Sees Nothing
    if scene == nil then
        if wasAlive and not hero:IsAlive() then
            wasAlive = false
            TellDeath(now)
        end

        return
    end

    local heroActor = scene.byUnit[hero]

    wasAlive = true
    FollowHindrances(ListHindrances(hero), now)
    FollowCreeps(hero, heroActor, now)

    if now < nextPictureTime then
        return
    end

    -- A Replay Shows Whole Seconds, So The Pictures Are Taken At Those
    nextPictureTime = now + pictureInterval - HoN.GetMatchTime() % pictureInterval

    if not hasNamedHeroes then
        hasNamedHeroes = true
        journal.Note('heroes', 'named', NameHeroes)
    end

    journal.Note('items', ListItems(hero))

    -- All Of The Time Before The Match Begins Has The Same Number
    if HoN.GetMatchTime() > 0 and heroActor ~= nil then
        TakePicture(hero, scene, heroActor)
    end
end

-- Whatever Fails In The Journal, The Bot Decides What It Would Have Decided Without It
for _, name in ipairs { 'Note', 'EndDecisions', 'NotePlan', 'NotePlace', 'NoteChoice', 'NoteHealth', 'NoteWay', 'Tell', 'Update' } do
    local Do = journal[name]

    journal[name] = function(...)
        local succeeded, message = pcall(Do, ...)

        if not succeeded then
            object.brain.NoteError('journal', message)
        end
    end
end
