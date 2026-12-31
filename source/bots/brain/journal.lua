-- Why The Bot Does What It Does, Written Down For Whoever Looks Into The Match Later: Each Decision With Its Reasons, And The Last Seconds Before Something Went Otherwise Than Planned
-- The Readme Lists Everything That Is Written Here, And Says What Has To Be Done For Something New
-- The Brain Only Tells The Journal, And Never Asks It Anything; The Journal Never Asks The Brain For Anything That Changes What The Bot Does Next, Such As A Random Number, And Keeps Its Own Mistakes To Itself

local object = getfenv(0).object

object.journal = { shared = {} }

local journal = object.journal
local shared = journal.shared

-- How Many Changes Of A Decision Are Told At Once, And After How Long One More May Be; The Changes Above That Are Only Counted, Until The Decision Has Stayed The Same Or Has Been Going To And Fro For This Long, In Milliseconds
local changeLimit, changeInterval, settlingTime, countingTime = 3, 2000, 1000, 5000

-- How Many Creeps A Decision About Them Names At Most
local creepLimit = 3

-- How Much More Another Place Has To Bring Until Danger Is What Keeps The Hero Away From It, In The Worth Of Creeps
local temptingWorth = 10

local floor, huge, min, sqrt = math.floor, math.huge, math.min, math.sqrt
local concat, insert = table.concat, table.insert

-- What Was Decided Last About Each Subject
local decisions = {}

-- What Keeps The Hero From Acting Now, If Anything Does, And Since When
local hindrances, hinderedTime

local wasAlive, hasNamedHeroes = false, false

-- How Often Each Module Has Made A Mistake Since The Journal Has Told It Last, With What Was Wrong, And From When On It May Tell That Again; As Often As This, In Milliseconds, Since Nobody Tells A Bot That The Match Is About To End
local errors = {}
local errorInterval = 60000

-- Whether The Match Server Writes Anything Down, And The Time Of The Look From Which The Journal Has Taken In What The Bot Sees
local isOpen, lookedTime = false, nil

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

-- Returns Which Errors The Level Of The Bot Makes It Commit At A Creep, If Any: How Many Milliseconds Late Its Swing Begins, By How Many Percent Its Damage Is Higher Than It Takes It To Be, And By How Many Percent It Takes The Worth Of The Creep For Too High
local function DescribeErrors(unit)
    local delay, damageError, judgementError = object.levels.GetErrors('swing', unit)

    if delay == nil or delay == 0 and damageError == 0 and judgementError == 0 then
        return ''
    end

    return ' errors:' .. Round(delay) .. ',' .. Round(damageError * 100) .. ',' .. Round(judgementError * 100)
end

shared.Round, shared.ListDamage, shared.DescribeErrors = Round, ListDamage, DescribeErrors

runfile '/bots/brain/journal_pictures.lua'
runfile '/bots/brain/journal_losses.lua'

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

-- Returns A Creep As A Decision Names It: The Type, The Health, What It Is Worth, And What The Hero Loses For It At Most
local function DescribeCreep(creep)
    local unit = creep.unit

    -- The Bot Does Not Ask What A Creep Costs That Brings Nothing
    return unit:GetTypeName() .. ',' .. Round(unit:GetHealth()) .. ',' .. Round(unit:GetMaxHealth()) .. ',' .. Round(creep.judgedWorth) .. ',' .. Round(creep.judgedWorth > 0 and creep.loss or 0)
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

        insert(parts, DescribeCreep(creep) .. (landingTime ~= nil and ',' .. landingTime - now or shared.HasShotAt(creep.unit, now) and ',flying' or ''))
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
        if shared.HasShotAt(creep.unit, now) then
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

-- Takes In What The Hero Means To Do With The Creeps, Of Which "creeps" Has All That Are Worth What They Cost, And "refused" The Others, And Remembers Which Of Them It Means To Take
function journal.NotePlan(plan, creeps, refused)
    if not isOpen then
        return
    end

    local first = plan[1]

    shared.FollowPlan(plan)
    shared.RememberCreeps(plan)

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

-- Returns The Plans Between Which The Bot Has Chosen, The Chosen One First, Each With What It Brings, How Long It Takes, How Likely The Hero Is To Die Of It In Percent, By How Many Percent The Bot Takes Its Worth For Too High, Whether The Hero Had Begun It Or Its Module Had Something Better, And What It Costs Beside Its Worth, If That Is Anything; And What The Death Of The Hero Would Cost, If It Could Die
local function DescribeChoice(chosen, plans, kept)
    local parts, isDangerous = {}, false

    for _, plan in ipairs(plans) do
        local _, _, judgementError = object.levels.GetErrors('plan', plan.name)

        local values = { plan.name, Round(plan.worth), Round(plan.duration), Round(plan.risk * 100), Round((judgementError or 0) * 100) }
        local state, cost = plan == kept and 'kept' or plan.isBeaten and 'beaten' or nil, Round(plan.cost or 0)

        if cost ~= '0' then
            insert(values, state or '')
            insert(values, cost)
        elseif state ~= nil then
            insert(values, state)
        end

        isDangerous = isDangerous or plan.risk > 0
        insert(parts, plan == chosen and 1 or #parts + 1, concat(values, ','))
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
        .. (item ~= nil and ' item:' .. Round(item.worth - item.cost) .. ',' .. Round(item.healed) or '')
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

-- Returns What Went Otherwise Than Planned, With What The Bot Knows
local function DescribeMistake(GetDetails, ...)
    local details = GetDetails ~= nil and GetDetails(...) or ''

    return (details ~= '' and ' ' .. details or '') .. GetKnowledge()
end

-- Tells That Something Went Otherwise Than Planned, With What "GetDetails" Returns, And Shows The Last Seconds Before It
function journal.Tell(what, GetDetails, ...)
    if object:IsDecisionLogOpen() then
        object:LogDecision('mistake ' .. what .. Describe(DescribeMistake, GetDetails, ...))
        shared.ShowLastSeconds()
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
        if event.Type == 'Attack' and event.TargetUnit ~= nil then
            shared.NoteHit(event.TargetUnit, now)
        elseif event.Type == 'Damage' then
            shared.AddWound(event.SourceName or 'unseen', event.DamageApplied)
        end
    end
end

-- Tells That The Hero Has Died, After Which It Has Nothing Left To Follow
local function TellDeath(now)
    local hurt = ListDamage(shared.TakeWounds())

    -- What Led To The Death Comes Before It
    TellSettled(now, true)
    TellErrors(now, true)
    EndDecision('way')
    FollowHindrances(nil, now)
    shared.ForgetCreeps()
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
    shared.FollowCreeps(hero, heroActor, now)

    if not shared.IsPictureDue(now) then
        return
    end

    if not hasNamedHeroes then
        hasNamedHeroes = true
        journal.Note('heroes', 'named', NameHeroes)
    end

    journal.Note('items', ListItems(hero))

    -- All Of The Time Before The Match Begins Has The Same Number
    if HoN.GetMatchTime() > 0 and heroActor ~= nil then
        shared.TakePicture(hero, scene, heroActor)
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
