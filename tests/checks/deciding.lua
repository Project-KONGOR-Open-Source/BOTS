-- Checks Of Which Of Several Plans Gets The Hero

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, ReplaceHealth, ClearMap, ResetHeroes = checking.Expect, checking.WaitFor, checking.Replace, checking.ReplaceHealth, checking.ClearMap, checking.ResetHeroes
local SpawnCreeps, LowerHealth, GetEnemyTeam, arena = checking.SpawnCreeps, checking.LowerHealth, checking.GetEnemyTeam, checking.arena

-- Has The Bot Forget What It Has Decided Before The Check, And Decide Nothing By Itself Any More, With The Errors Of A Level
local function TakeOver(level)
    ClearMap()
    ResetHeroes { player = object, position = arena }
    Replace(object.brain, 'Plan', function() end)
    Replace(object.brain, 'Act', function() end)
    Replace(object.brain, 'TakeLevel', function() object.levels.Set(level) end)
    coroutine.yield()
    object.deciding.Choose({})
end

-- Returns A Plan That Brings This Much In A Second, With The Other Fields That The Check Gives
local function MakePlan(name, worth, fields)
    local plan = { name = name, worth = worth, duration = 1000, risk = 0, Act = function() return true end, IsOver = function() return false end }

    for field, value in pairs(fields or {}) do
        plan[field] = value
    end

    return plan
end

-- Returns The Name Of The Plan That Gets The Hero, Or "none"
local function Choose(...)
    local plan = object.deciding.Choose({ ... })

    return plan ~= nil and plan.name or 'none'
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Best_Plan_Wins()
    TakeOver(5)

    local deathCost = object.worth.GetDeathCost()

    Expect('the plan of two that take as long', Choose(MakePlan('small', 100), MakePlan('great', 200)), 'great')
    Choose()
    Expect('the plan of two when the one that brings more takes three times as long', Choose(MakePlan('short', 100), MakePlan('long', 200, { duration = 3000 })), 'short')
    Choose()
    Expect('the plan of two when the hero could die of the one that brings more', Choose(MakePlan('safe', 100), MakePlan('risky', 200, { risk = 101 / deathCost })), 'safe')
    Choose()
    Expect('the plan of two when it could hardly', Choose(MakePlan('safe', 100), MakePlan('risky', 200, { risk = 99 / deathCost })), 'risky')
    Choose()
    Expect('the plan when none brings anything', Choose(MakePlan('nothing', 0), MakePlan('loss', -10)), 'none')
    Expect('the plan when there is none', Choose(), 'none')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Running_Plan_Is_Not_Dropped_For_A_Trifle()
    TakeOver(5)

    local isOver = false
    local running, first, second = MakePlan('running', 100, { IsOver = function() return isOver end }), MakePlan('first', 110), MakePlan('second', 130)

    Expect('the plan without another one', Choose(running), 'running')
    Expect('the plan when another one is a little better', Choose(first, running), 'running')
    Expect('the plan when another one is clearly better', Choose(second, running), 'second')
    Expect('the plan when the former one is a little better than before', Choose(second, MakePlan('running', 140)), 'second')

    -- The Hero Has No Reason To Stay With What Has Come To Its End, Or With What Is Not Offered Any More
    Choose()
    Choose(running)
    isOver = true
    Expect('the plan when the former one is over', Choose(running, first), 'first')
    Choose()
    isOver = false
    Choose(running)
    Expect('the plan while the former one is not offered', Choose(first), 'first')
    Expect('the plan once the former one is offered again', Choose(first, running), 'first')

    -- A Hero That Would Lose Nothing By Leaving Its Plan Takes A Better One At Once
    Choose()
    running.isIdle = true
    Expect('the plan without another one that is any better', Choose(running, MakePlan('last', 90)), 'running')
    Expect('the plan when another one is a little better, and the hero is idle', Choose(first, running), 'first')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Plan_That_Can_Wait_Only_Fills_The_Time_Until_The_Next_Step()
    TakeOver(5)

    local now = HoN.GetGameTime()
    local filler = MakePlan('filler', 1, { canWait = true })

    Expect('the plan while the best one needs the hero all the time', Choose(MakePlan('busy', 100), filler), 'busy')
    Expect('the plan when the best one needs the hero too soon', Choose(MakePlan('busy', 100, { nextTime = now + 900 }), filler), 'busy')
    Expect('the plan when there is time enough', Choose(MakePlan('busy', 100, { nextTime = now + 1100 }), filler), 'filler')

    -- The Hero Goes On With The Best Plan Afterwards, As If It Had Never Left It
    Expect('the plan after that, when another one is a little better', Choose(MakePlan('other', 110), MakePlan('busy', 100)), 'busy')
    Expect('the plan without any that cannot wait', Choose(filler), 'filler')
    Expect('the plan when even that brings nothing', Choose(MakePlan('filler', 0, { canWait = true })), 'none')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Easy_Takes_The_Second_Best_Sometimes_And_The_Worst_Never()
    -- Returns How Often Each Of Three Plans Is Chosen By A Bot Of This Level, Which Judges Them Anew Each Time
    local function CountChoices(level)
        local counts = { best = 0, second = 0, worst = 0 }

        TakeOver(level)

        for _ = 1, 200 do
            local name = Choose(MakePlan('best', 100), MakePlan('second', 80), MakePlan('worst', -1))

            counts[name] = counts[name] + 1

            -- One Error Holds As Long As The Plans Do
            Expect('the plan in the next frame', Choose(MakePlan('best', 100), MakePlan('second', 80), MakePlan('worst', -1)), name)
            Choose()
        end

        return counts
    end

    local easy, master = CountChoices(1), CountChoices(5)

    if easy.second < 20 or easy.second > 120 or easy.worst > 0 then
        error('Easy takes the best plan ' .. easy.best .. ' times, the second one ' .. easy.second .. ' times, and the worst one ' .. easy.worst .. ' times')
    end

    Expect('how often Master takes the best plan', master.best, 200)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.What_A_Plan_Surely_Costs_Is_Not_Misjudged()
    TakeOver(5)
    Expect('the plan of two when the one that brings more costs too much', Choose(MakePlan('cheap', 100), MakePlan('dear', 200, { cost = 101 })), 'cheap')
    Choose()
    Expect('the plan of two when it costs less', Choose(MakePlan('cheap', 100), MakePlan('dear', 200, { cost = 99 })), 'dear')

    -- Easy Takes What A Plan Brings For Too High Or Too Low, And Sees What It Costs
    local count = 0

    TakeOver(1)

    for _ = 1, 200 do
        Choose()
        count = count + (Choose(MakePlan('even', 100, { cost = 100 })) == 'even' and 1 or 0)
    end

    if count < 60 or count > 140 then
        error('of 200 times, Easy takes a plan that costs as much as it brings ' .. count .. ' times')
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Beaten_Plan_Is_Not_Chosen_And_Keeps_Its_Error()
    local function GetError(name)
        local _, _, judgementError = object.levels.GetErrors('plan', name or 'beaten')

        return judgementError
    end

    TakeOver(1)
    object.levels.GetJudgement('plan', 'beaten')

    local first = GetError()

    for frame = 1, 5 do
        Expect('the plan in frame ' .. frame, Choose(MakePlan('best', 100), MakePlan('beaten', 1000, { isBeaten = true })), 'best')
        Expect('the error of the beaten one in frame ' .. frame, GetError(), first)
    end

    Expect('the plan without the beaten one', Choose(MakePlan('best', 100)), 'best')
    Expect('the error of the beaten one once it is not offered any more', GetError(), nil)
    Expect('the plan when there is only a beaten one', Choose(MakePlan('beaten', 1000, { isBeaten = true })), 'none')
    Choose(MakePlan('beaten', 1000))
    Expect('the plan when the running one is beaten', Choose(MakePlan('best', 100), MakePlan('beaten', 1000, { isBeaten = true })), 'best')

    -- What The Module Has Weighed It Against Takes Its Place, With The Errors By Which The Module Has Just Decided
    Choose()
    Expect('the running plan', Choose(MakePlan('beaten', 1000), MakePlan('best', 100, { isBeaten = true })), 'beaten')
    object.levels.GetJudgement('plan', 'best')

    local errors = { best = GetError('best'), beaten = GetError('beaten') }

    Expect('the plan once the running one is beaten', Choose(MakePlan('best', 100), MakePlan('beaten', 1000, { isBeaten = true })), 'best')

    for name, former in pairs(errors) do
        Expect('the error of the plan "' .. name .. '" once the running one is beaten', GetError(name), former)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Two_Plans_With_One_Name_Are_A_Mistake()
    TakeOver(5)
    Expect('the plan before the mistake', Choose(MakePlan('running', 100)), 'running')

    local succeeded, problem = pcall(Choose, MakePlan('running', 100), MakePlan('other', 110), MakePlan('running', 10, { isBeaten = true }))

    Expect('whether two plans with one name are taken', succeeded, false)
    Expect('whether the error names the plan', string.find(problem, '"running"', 1, true) ~= nil, true)
    Expect('the plan after the mistake', Choose(MakePlan('other', 110), MakePlan('running', 100)), 'running')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Dead_Hero_Decides_Nothing()
    TakeOver(5)

    local hero = object.brain.heroUnit

    Expect('the plan of a living hero', Choose(MakePlan('running', 100)), 'running')
    Testing.Kill(checking.GetHeroID(object))
    WaitFor('the death of the hero', 5, function() return not hero:IsAlive() end)
    Expect('the plan of a dead hero', Choose(MakePlan('running', 100)), 'none')
    ResetHeroes { player = object, position = arena }
    coroutine.yield()
    Expect('the plan of a hero that is back', Choose(MakePlan('other', 110), MakePlan('running', 100)), 'other')
    Choose()
    Replace(object.brain, 'heroUnit', nil)
    Expect('the plan without a hero', Choose(MakePlan('running', 100)), 'none')
end

-- Returns A Place On The Middle Lane This Far From Where It Begins
local function GetPlaceOnLane(distance)
    return object.map.GetLanePosition('middle', object.map.GetLaneDistance('middle', object.health.GetWell().position) + distance)
end

-- Has A Hero With These Items Do Nothing But Decide At A Place On The Middle Lane; Returns The Hero, The Number By Which "Testing" Knows It, And A Function That Sets The Level Of Its Bot
local function PutDecidingHero(distance, items)
    ClearMap()

    local place = GetPlaceOnLane(distance)
    local hero, heroID = ResetHeroes { player = object, position = place, items = items }
    local Update, level = object.health.Update, 5

    -- The Bot Would Expect That Whoever Takes Its Health Away In The Check Goes On With That
    Replace(object.health, 'Update', function()
        object.brain.events = {}
        Update()
    end)

    Replace(object.brain, 'Act', function() end)
    Replace(object.brain, 'TakeLevel', function() object.levels.Set(level) end)
    Replace(object.farming, 'Plan', function() return {} end)
    object:Order(hero, 'Hold')

    return hero, heroID, function(newLevel) level = newLevel end
end

-- Heals The Hero, And Waits Until The Bot Has Seen That, Without Which It Would Go On With The Errors That It Had
local function Recover(heroID)
    Testing.Refresh(heroID)

    for _ = 1, 2 do
        coroutine.yield()
    end

    WaitFor('the end of the plan', 5, function() return object.brain.plan == nil or object.brain.plan.name == 'farming' end)
end

-- Compares At Which Of Some Steps A Bot Chooses Otherwise, As "FindStep" Returns It: Master Always Does So At The Same One, And Easy Sometimes Earlier And Sometimes Later, Which Is Tried Until It Has Done Both
local function ExpectErrorsOfEasy(what, FindStep, SetLevel)
    local usual, earlier, later = FindStep(), 0, 0
    local mostTries = 40

    Expect('at which step Master ' .. what .. ' the second time', FindStep(), usual)
    SetLevel(1)

    for _ = 1, mostTries do
        local step = FindStep()

        earlier, later = earlier + (step < usual and 1 or 0), later + (step > usual and 1 or 0)

        if earlier > 0 and later > 0 then
            return
        end
    end

    error('of ' .. mostTries .. ' times, Easy ' .. what .. ' ' .. earlier .. ' times earlier and ' .. later .. ' times later than Master, which does so at step ' .. usual)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Easy_Goes_Home_At_Another_Health_Than_Master()
    local hero, heroID, SetLevel = PutDecidingHero(3000, {})

    ExpectErrorsOfEasy('goes home', function()
        Testing.Refresh(heroID)
        WaitFor('the end of the trip', 5, function() return not object.health.IsGoingHome() end)

        for step = 1, 18 do
            LowerHealth(hero, heroID, hero:GetMaxHealth() * (0.95 - step * 0.05))

            for _ = 1, 8 do
                coroutine.yield()
            end

            if object.health.IsGoingHome() then
                return step
            end
        end

        error('the hero does not go home at all')
    end, SetLevel)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Easy_Uses_An_Item_At_Another_Health_Than_Master()
    local hero, heroID, SetLevel = PutDecidingHero(6000, { 'Item_HealthPotion' })

    ExpectErrorsOfEasy('uses an item', function()
        Recover(heroID)

        for step = 1, 40 do
            LowerHealth(hero, heroID, hero:GetMaxHealth() * (1 - step * 0.02))

            for _ = 1, 8 do
                coroutine.yield()
            end

            if object.brain.plan ~= nil and object.brain.plan.name == 'item' then
                return step
            end
        end

        error('the hero does not use its item at all')
    end, SetLevel)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Easy_Prefers_An_Item_To_The_Way_Home_Otherwise_Than_Master()
    local hero, heroID, SetLevel = PutDecidingHero(3000, { 'Item_HealthPotion' })
    local quietTime = 0

    -- The Shorter The Item Works Until Somebody Hits The Hero, The Less It Brings
    Replace(object.danger, 'GetQuietTime', function(duration) return math.min(duration, quietTime) end)

    ExpectErrorsOfEasy('goes home instead of using an item', function()
        Recover(heroID)

        local lastStep = 40

        for step = 1, lastStep do
            quietTime = 10000 - step * 250
            LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.15)

            for _ = 1, 8 do
                coroutine.yield()
            end

            if object.health.IsGoingHome() then
                return step
            end
        end

        -- Easy Can Think So Little Of The Way Home That It Goes On Without Either
        return lastStep + 1
    end, SetLevel)
end

-- What A Creep Brings Must Not Speak For Staying As Long As Nobody Can Tell How Likely The Hero Is To Die Meanwhile
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Hurt_Hero_Goes_Home_Instead_Of_Waiting_For_A_Creep()
    ClearMap()

    local place = GetPlaceOnLane(6000)

    Replace(object.map, 'GetCreepMeeting', function() return Vector3.Create(place.x, place.y) end)
    Replace(object.farming.shared, 'GetWorth', function() return 105 end)

    local hero, heroID = ResetHeroes { player = object, position = place, items = {} }
    local kills = hero:GetCreepKills()
    local creeps, creepIDs = SpawnCreeps { { team = GetEnemyTeam(), kind = 'Ranged', position = place + Vector3.Create(350, 0) } }
    local weakTime = HoN.GetGameTime() + 4000

    -- The Creep Cannot Hurt The Hero, And Seems To Be Weak Enough Only Later
    Testing.Stun(creepIDs[1], 60000)
    ReplaceHealth { [creeps[1]] = function(time) return time < weakTime and 200 or 20 end }
    WaitFor('the hero to plan for the creep', 5, function() return object.farming.GetSwings()[1] ~= nil end)
    Expect('whether a healthy hero goes home', object.health.IsGoingHome(), false)

    LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.15)
    WaitFor('the hero to go home', 1, function() return object.health.IsGoingHome() end)
    Expect('how many creeps the hero has taken', hero:GetCreepKills() - kills, 0)
end
