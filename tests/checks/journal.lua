-- Checks Of What A Bot Writes Down About Its Decisions, And That Writing It Down Changes None Of Them

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, ReplaceSetting, ReplaceHealth, ClearMap, ResetHeroes = checking.Expect, checking.WaitFor, checking.Replace, checking.ReplaceSetting, checking.ReplaceHealth, checking.ClearMap, checking.ResetHeroes
local SpawnCreeps, LowerHealth, GetBots, GetEnemyTeam, GetHeroID, ReloadScripts, arena = checking.SpawnCreeps, checking.LowerHealth, checking.GetBots, checking.GetEnemyTeam, checking.GetHeroID, checking.ReloadScripts, checking.arena

local east, north = Vector3.Create(1, 0), Vector3.Create(0, 1)

-- What A Bot Has Decided Often Of Late Is Told Only Once It Has Settled, So It Has To Decide Nothing New For This Long Before A Check Reads What It Tells, In Milliseconds
local settlingTime = 6000

local function DoNothing()
end

-- Returns A Function That Returns What A Bot Has Written About A Subject Since This Call, Without What The Match Server Puts In Front Of It, And When, By The Clock Of The Match
local function FollowLog(bot)
    local beginning = #(Testing.ReadDecisionLog() or {})

    return function(subject)
        local texts, times, lines = {}, {}, Testing.ReadDecisionLog() or {}

        for index = beginning + 1, #lines do
            local kind, time, playerID, text = lines[index]:match('^([%u_]+) time:(%d+) player:(%d+) hero:"[^"]*" ?(.*)$')

            if tonumber(playerID) == bot:GetPlayerID() then
                Expect('the kind of a line', kind, 'DECISION')

                if text:find(subject .. ' ', 1, true) == 1 then
                    table.insert(texts, text)
                    table.insert(times, tonumber(time))
                end
            end
        end

        return texts, times
    end
end

-- Returns The First Line In Which A Bot Means To Take A Creep
local function FindTaking(Read)
    local texts, times = Read('creep')

    for index, text in ipairs(texts) do
        if text:find('^creep take#') then
            return text, times[index]
        end
    end
end

-- Returns The Pictures That A Bot Has Written, One By One, With The Name Of Each Group Of Units Where The Log Has Its Number
local function ReadPictures(Read)
    local pictures = {}

    for _, text in ipairs(Read('pictures')) do
        local names, isFirst = {}, true

        for name in text:match(' names:(%S*)'):gmatch('[^;]+') do
            table.insert(names, name)
        end

        for part in (text .. ' / '):gmatch('(.-) / ') do
            if not isFirst then
                table.insert(pictures, (part:gsub('(%d+)=', function(number) return names[tonumber(number)] .. '=' end)))
            end

            isFirst = false
        end
    end

    return pictures
end

-- Returns What Stands Behind A Name In A Text, Such As "95/550" Behind "health"
local function GetValue(text, name)
    return (' ' .. text):match(' ' .. name .. ':(%S+)')
end

local function GetNumbers(text, name)
    local numbers = {}

    for number in GetValue(text, name):gmatch('[^,/]+') do
        table.insert(numbers, tonumber(number))
    end

    return unpack(numbers)
end

-- Has This Bot Stand In The Arena With Nothing In Its Hands, While All Other Heroes Stay In Their Bases, And Returns Its Hero And The Number By Which "Testing" Knows It
local function SendToArena(player)
    ClearMap()
    Replace(player.map, 'GetCreepMeeting', function() return Vector3.Create(arena.x, arena.y) end)

    -- A Hero That Carries Nothing Heals Only At Home
    local hero, heroID = ResetHeroes { player = player, position = arena, items = {} }
    local deadline = HoN.GetGameTime() + settlingTime

    WaitFor('the bot to tell each change of its decisions at once again', 10, function() return HoN.GetGameTime() >= deadline end)

    return hero, heroID
end

local function IsDead(unit)
    return not unit:IsValid() or unit:IsAlive() == false
end

-- Puts A Creep Of The Enemy Beside The Hero That One Hit Takes, And Returns It Once The Bot Means To Take It, With The Number By Which "Testing" Knows It
local function TemptHero(player, kind)
    local creeps, entityIDs = SpawnCreeps { { team = GetEnemyTeam(), kind = kind or 'Ranged', position = arena + east * 350 } }

    LowerHealth(creeps[1], entityIDs[1], object.attack.GetDamage(player:GetHeroUnit(), creeps[1]) * 0.7)
    WaitFor('the bot to mean to take the creep', 5, function()
        local swing = player.farming.GetSwings()[1]

        return swing ~= nil and swing.takes and swing.target == creeps[1]
    end)

    return creeps[1], entityIDs[1]
end

-- Puts The Hero Of This Bot Where It Is Not Far From Home, And Nobody Heals It
local function PutBeforeHome(heroID)
    local well = object.health.GetWell()

    Testing.SetPosition(heroID, well.position.x + 3000, well.position.y + 1500)
    Testing.ClearStates(heroID)
    coroutine.yield()
end

-- Kills A Creep, And Returns When The Bot Sees That
local function KillCreep(creep, entityID)
    Testing.Kill(entityID)
    WaitFor('the death of the creep', 5, function() return IsDead(creep) end)

    for _ = 1, 2 * object.sight.lookingInterval + 1 do
        coroutine.yield()
    end
end

function checks.Decision_Is_Noted_Once_Until_It_Changes()
    local Read, hero, reasonCount = FollowLog(object), object:GetHeroUnit(), 0
    local firstHealth, firstMaximum = hero:GetHealth(), hero:GetMaxHealth()

    local function GetReasons(worth)
        reasonCount = reasonCount + 1

        return 'worth:' .. worth
    end

    for index, choice in ipairs { 'stay', 'go', 'stay' } do
        for frame = 1, 10 do
            object.journal.Note('check', choice, GetReasons, 10 * index + frame)
            coroutine.yield()
        end
    end

    local texts = Read('check')

    Expect('the count of the lines', #texts, 3)
    Expect('how often the reasons were asked for', reasonCount, 3)

    for index, choice in ipairs { 'stay', 'go', 'stay' } do
        Expect('the choice in line ' .. index, texts[index]:match('^check (%S+)'), choice)
        Expect('the worth in line ' .. index, GetValue(texts[index], 'worth'), tostring(10 * index + 1))
    end

    local health, maximum = GetNumbers(texts[1], 'health')

    Expect('the health in a line', health, math.floor(firstHealth + 0.5))
    Expect('the highest health in a line', maximum, math.floor(firstMaximum + 0.5))
end

function checks.Choice_That_Goes_To_And_Fro_Is_Counted()
    local Read, frameCount = FollowLog(object), 401

    -- The First Choice Is A Change Too
    for frame = 1, frameCount do
        object.journal.Note('swaying', frame % 2 == 1 and 'stay' or 'go', function() return '' end)
        coroutine.yield()
    end

    for _ = 1, 60 do
        object.journal.Note('swaying', 'stay', function() return '' end)
        coroutine.yield()
    end

    local texts, changeCount = Read('swaying'), 0

    -- What A Line Counts Has Come Before The Change That It Tells About
    for _, text in ipairs(texts) do
        changeCount = changeCount + (GetValue(text, 'changes') or 0) + 1
    end

    Expect('the changes that the lines tell about', changeCount, frameCount)
    Expect('the choice in the last line', texts[#texts]:match('^swaying (%S+)'), 'stay')

    if #texts > 10 then
        error('the choice filled ' .. #texts .. ' lines')
    end
end

function checks.Decision_Is_Told_As_It_Was_When_It_Was_Made()
    local Read, changeTime = FollowLog(object), nil

    -- All Of The Time Before The Match Begins Has The Same Number
    WaitFor('the match to begin', 180, function() return HoN.GetMatchTime() > 0 end)

    -- The First Changes Are Told At Once, And The Others Only Once The Last Of Them Has Held For A While
    for index = 1, 12 do
        changeTime = HoN.GetMatchTime()
        object.journal.Note('changing', index, function() return 'made:' .. HoN.GetMatchTime() end)
        coroutine.yield()
        coroutine.yield()
    end

    -- Nobody Asks The Journal Again
    for _ = 1, 40 do
        coroutine.yield()
    end

    local texts, times = Read('changing')
    local text, time = texts[#texts], times[#times]

    Expect('the choice in the last line', text:match('^changing (%S+)'), '12')
    Expect('the changes before that', tonumber(GetValue(text, 'changes')), 12 - #texts)
    Expect('when the reasons were asked for', tonumber(GetValue(text, 'made')), changeTime)
    Expect('since when the choice has held', time - GetValue(text, 'held'), changeTime)
    Expect('whether a line that is told at once has held for a while', GetValue(texts[1], 'held'), nil)
end

function checks.Reasons_Are_Not_Worked_Out_Without_A_Log()
    local Read = FollowLog(object)

    ReplaceSetting('sv_botDecisionLog', 'false')
    Replace(object, 'LogDecision', function() error('the bot writes into a log that is closed') end)

    -- No Other Check Has This Subject, Since The Changes Of A Decision That Has Changed A Lot Are Only Counted For A While
    for index = 1, 10 do
        object.journal.Note('closed', index, function() error('the bot works out reasons for a log that is closed') end)
        object.journal.Tell('closed', function() error('the bot works out what went wrong for a log that is closed') end)
        coroutine.yield()
    end

    Expect('the lines', #Read('closed') + #Read('mistake'), 0)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Decisions_Tell_What_The_Bot_Went_By()
    local hero, heroID = SendToArena(object)
    local Read = FollowLog(object)

    Replace(object.brain, 'Act', DoNothing)

    local creep, creepID = TemptHero(object)
    local texts = Read('creep')
    local text = texts[#texts]
    local typeName, health, maximum, worth, loss, landing = GetValue(text, 'creeps'):match('^([%w_]+),(%d+),(%d+),(%d+),(%w+),(%d+)')

    Expect('the choice', text:match('^creep (%a+)'), 'take')
    Expect('the type of the creep', typeName, creep:GetTypeName())
    Expect('the health of the creep', tonumber(health), math.floor(creep:GetHealth() + 0.5))
    Expect('the highest health of the creep', tonumber(maximum), creep:GetMaxHealth())
    Expect('what the creep is worth', tonumber(worth), math.floor(object.farming.GetSwings()[1].worth + 0.5))
    Expect('what the hero loses for the creep', loss, '0')

    if tonumber(landing) <= 0 or tonumber(landing) > 2000 then
        error('the hit lands after ' .. landing .. ' milliseconds')
    end

    KillCreep(creep, creepID)
    Expect('whether the bot tells that no creep is left', Read('creep')[#Read('creep')]:match('^creep (%a+)'), 'none')

    -- Between Many Creeps Of The Enemy, The Hero Would Rather Not Stand Where It Is
    local descriptions = {}

    for index = -4, 4 do
        table.insert(descriptions, { team = GetEnemyTeam(), kind = 'Ranged', position = hero:GetPosition() + east * 300 + north * (index * 60) })
    end

    local _, creepIDs = SpawnCreeps(descriptions)

    WaitFor('the hero to keep away from the creeps', 5, function() return #Read('place') > 0 and Read('place')[#Read('place')]:find('^place back') ~= nil end)

    text = Read('place')[#Read('place')]

    local gain, loss = GetNumbers(text, 'here')
    local temptingGain, temptingLoss = GetNumbers(text, 'there')

    if temptingGain <= gain or temptingGain - temptingLoss >= gain - loss then
        error('the hero keeps away for no reason: ' .. text)
    end

    Expect('who would hurt the hero', GetValue(text, 'there%-damage'):match('^([%w_]+),%d+$'), GetEnemyTeam() == HoN.GetLegionTeam() and 'Creep_LegionRanged' or 'Creep_HellbourneRanged')

    for _, entityID in ipairs(creepIDs) do
        Testing.Delete(entityID)
    end

    -- With Little Health And Nothing To Drink, The Hero Goes Home If That Is Not Far
    PutBeforeHome(heroID)
    LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.3)
    WaitFor('the hero to go home', 5, object.health.IsGoingHome)

    texts = Read('health')
    text = texts[#texts]
    health = GetNumbers(text, 'health')

    Expect('the choice', text:match('^health (%a+)'), 'home')

    if math.abs(health - hero:GetHealth()) > 3 then
        error('the bot tells about ' .. health .. ' health, but has ' .. hero:GetHealth())
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Choice_Between_Plans_Is_Told_With_All_Of_Them()
    SendToArena(object)
    Replace(object.brain, 'Plan', DoNothing)
    Replace(object.brain, 'Act', DoNothing)
    Replace(object.brain, 'TakeLevel', DoNothing)
    coroutine.yield()

    local function MakePlan(name, worth, duration, risk)
        return { name = name, worth = worth, duration = duration, risk = risk, Act = DoNothing, IsOver = DoNothing }
    end

    local farming, raid = MakePlan('farming', 40, 5000, 0), MakePlan('raid', 900, 10000, 0.1)
    local Read = FollowLog(object)

    object.deciding.Choose({})
    object.levels.Set(1)
    object.journal.EndDecisions()

    -- Only A Change Is Told
    object.deciding.Choose({ farming })
    object.deciding.Choose({ farming })

    local _, _, mistake = object.levels.GetErrors('plan', 'farming')
    local percentage = math.floor(mistake * 100 + 0.5)

    object.deciding.Choose({ farming, raid })
    _, _, mistake = object.levels.GetErrors('plan', 'raid')
    object.deciding.Choose({})

    local texts = Read('plan')
    local count = #texts

    Expect('the choice when there is no plan', texts[count], 'plan none')
    Expect('the choice when there is a better one', texts[count - 1]:match('^plan (%a+)'), 'raid')
    Expect('what is told of both, the chosen one first', GetValue(texts[count - 1], 'plans'), 'raid,900,10000,10,' .. math.floor(mistake * 100 + 0.5) .. ';farming,40,5000,0,' .. percentage .. ',kept')
    Expect('what is told of the death of the hero', GetValue(texts[count - 1], 'death'), tostring(math.floor(object.worth.GetDeathCost() + 0.5)))
    Expect('the choice of the only one', texts[count - 2]:match('^plan (%a+)'), 'farming')
    Expect('what is told of it', GetValue(texts[count - 2], 'plans'), 'farming,40,5000,0,' .. percentage)

    -- The Error Of Level Five Is Always The Same
    local home, item = MakePlan('home', 250, 90000, 0), MakePlan('item', 60, 0, 0)

    home.isBeaten, item.cost = true, 12
    object.levels.Set(5)
    object.journal.EndDecisions()
    object.deciding.Choose({ home, item })
    texts = Read('plan')
    Expect('what is told of a plan with a cost, and of one that it has beaten', GetValue(texts[#texts], 'plans'), 'item,60,0,0,0,,12;home,250,90000,0,0,beaten')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainGlaciusBot@5
function checks.Way_Home_Is_Told_When_The_Hero_Uses_An_Item_Instead()
    local hero, heroID = SendToArena(object)

    -- Whoever Has Little Health Has A Good Reason To Go Home, And A Better One To Drink First
    Replace(object.brain, 'Act', DoNothing)
    ResetHeroes { player = object, position = hero:GetPosition(), items = { 'Item_HealthPotion' } }

    local Read = FollowLog(object)

    LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.1)

    local text = WaitFor('the choice to use the item', 5, function()
        local texts = Read('plan')

        return texts[#texts] ~= nil and texts[#texts]:match('^plan item') and texts[#texts]
    end)

    Expect('whether the way home is told with what it is worth', GetValue(text, 'plans'):match('home,(%d+),%d+,0,0,beaten') ~= nil, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Creeps_That_Come_Later_Are_Told_Apart_From_Those_Left_Out()
    local hero = SendToArena(object)
    local Read, NotePlan = FollowLog(object), object.journal.NotePlan
    local creeps, creepIDs
    local plans = {}

    Replace(object.brain, 'Act', DoNothing)
    Replace(object.journal, 'NotePlan', function(plan, ...)
        NotePlan(plan, ...)

        if creeps ~= nil and plan[1] ~= nil then
            local landings = {}

            for index, swing in ipairs(plan) do
                landings[index] = swing.landingTime - HoN.GetGameTime()
            end

            plans[HoN.GetMatchTime()] = { landings = landings, health = math.floor(creeps[3]:GetHealth() + 0.5) }
        end
    end)

    local places = { east * 350, east * 350 + north * 100, east * 350 - north * 100 }
    local descriptions = {}

    for _, place in ipairs(places) do
        table.insert(descriptions, { team = GetEnemyTeam(), kind = 'Ranged', position = arena + place })
    end

    -- The Hero Has No More Swings Within Its Forecast Than To Take Two Of Them
    local LookAround = object.farming.Plan

    Replace(object.farming, 'Plan', function() return {} end)

    creeps, creepIDs = SpawnCreeps(descriptions)

    for index, share in ipairs { 0.7, 0.7, 3.5 } do
        LowerHealth(creeps[index], creepIDs[index], object.attack.GetDamage(hero, creeps[index]) * share)
    end

    object.farming.Plan = LookAround
    WaitFor('the line about the plan', 5, function() return FindTaking(Read) end)

    -- After Many Changes, The Journal Holds A Line Back, Which Then Still Tells What The Bot Went By When It Made The Plan
    local text, time = FindTaking(Read)
    local plan = plans[time - (GetValue(text, 'held') or 0)]
    local rows = {}

    for typeName, health, landing in GetValue(text, 'creeps'):gmatch('([%w_]+),(%d+),%d+,%d+,%d+,?(%d*)') do
        table.insert(rows, { typeName = typeName, health = tonumber(health), landing = tonumber(landing) })
    end

    Expect('the creeps in the line', #rows, 3)
    Expect('the swings of the plan', #plan.landings, 2)

    for index = 1, 2 do
        Expect('when hit ' .. index .. ' lands', rows[index].landing, plan.landings[index])
    end

    Expect('when the creep is hit that is left out', rows[3].landing, nil)
    Expect('the health of the creep that is left out', rows[3].health, plan.health)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Creep_With_A_Shot_On_Its_Way_Is_Not_Told_As_Left_Out()
    local hero = SendToArena(object)

    -- Returns What The Bot Writes About The Creeps Once It Has Shot At The First One That It Meant To Take
    local function Shoot(descriptions, shares)
        local LookAround = object.farming.Plan

        object.farming.Plan = function() return {} end

        local creeps, creepIDs = SpawnCreeps(descriptions)

        for index, creep in ipairs(creeps) do
            LowerHealth(creep, creepIDs[index], object.attack.GetDamage(hero, creep) * shares[index])
        end

        object.farming.Plan = LookAround
        WaitFor('the swing', 5, function() return hero:GetAttackTiming().impactTime ~= nil end)

        local target, Read = hero:GetAttackTarget(), FollowLog(object)

        WaitFor('the shot', 5, function() return hero:GetAttackTiming().impactTime == nil and hero:GetAttackTiming().readyTime ~= nil end)

        local text = WaitFor('the next line about the creeps', 5, function() return Read('creep')[1] end)

        for _, creepID in ipairs(creepIDs) do
            Testing.Delete(creepID)
        end

        WaitFor('the hero to be ready', 5, function() return hero:IsAttackReady() end)

        return text, target:GetTypeName()
    end

    local far = { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * 550 }
    local text = Shoot({ far }, { 0.7 })

    Expect('why the hero takes no creep', text:match('^creep none.* refused:[%w_]+,%d+,%d+,%d+,%d+,(%a+) '), 'flying')

    text = Shoot({ far, { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 550 + north * 100 } }, { 0.7, 0.8 })

    local first, second = GetValue(text, 'creeps'):match('^([^;]+);([^;]+)$')

    Expect('the creep that comes next', first:match(',%d+,%d+,%d+,%d+,(%w+)$') ~= 'flying', true)
    Expect('the creep that the shot is for', second:match(',%d+,%d+,%d+,%d+,(%w+)$'), 'flying')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Enemy_Hero_That_Could_Take_The_Creep_Is_Told_With_When()
    local rival = GetBots(GetEnemyTeam())[1]
    local rivalID = GetHeroID(rival)

    -- Has An Enemy Hero Stand This Far From A Creep That Both Can Take, And Returns When The Bot Says That It Could Do So, And When The Own Hit Lands
    local function TemptBoth(distance)
        SendToArena(object)
        Replace(object.brain, 'Act', DoNothing)

        local place = arena + east * (350 + distance)

        Testing.SetPosition(rivalID, place.x, place.y)
        Testing.OrderHold(rivalID)

        for _ = 1, 10 do
            coroutine.yield()
        end

        local Read = FollowLog(object)
        local _, creepID = TemptHero(object)
        -- A Choice That Has Changed A Lot Before Is Told Only Once It Has Settled
        local text = WaitFor('the line about the creep', 5, function() return FindTaking(Read) end)

        Testing.Delete(creepID)

        return tonumber(GetValue(text, 'rival')), tonumber(GetValue(text, 'creeps'):match('^[%w_]+,%d+,%d+,%d+,%d+,(%d+)'))
    end

    local rivalTime, ownTime = TemptBoth(100)

    -- Nobody Knows Whether A Hero That Stands Ready Has Begun Its Swing Already
    Expect('when a hero beside the creep could take it', rivalTime, 0)

    rivalTime, ownTime = TemptBoth(900)

    if rivalTime == nil or rivalTime <= ownTime then
        error('a hero that has to walk could take the creep after ' .. tostring(rivalTime) .. ' milliseconds, and the own hit lands after ' .. ownTime)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Creep_That_Is_Not_Taken_Is_Told_With_The_Reason()
    local hero = SendToArena(object)

    Replace(object.brain, 'Act', DoNothing)
    Replace(object.health, 'GetPlan', DoNothing)

    -- Puts A Creep Beside The Hero That Has This Share Of The Damage Of A Hit As Its Health, And Returns The Last Line About Creeps
    local function LookAtCreep(share)
        local Read, Plan = FollowLog(object), object.farming.Plan

        Replace(object.farming, 'Plan', function() return {} end)

        local creeps, creepIDs = SpawnCreeps { { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * 350 } }

        LowerHealth(creeps[1], creepIDs[1], object.attack.GetDamage(hero, creeps[1]) * share)
        Replace(object.farming, 'Plan', Plan)
        -- What The Bot Has Decided Before Must Not Be The Same
        object.journal.Note('creep', 'before')

        for _ = 1, 40 do
            coroutine.yield()
        end

        local texts, kind = Read('creep'), creeps[1]:GetTypeName()

        Testing.Delete(creepIDs[1])

        return texts[#texts], kind
    end

    local text, kind = LookAtCreep(6)

    Expect('what the bot does with a creep that is far too strong', text:match('^creep (%S+)'), 'none')
    Expect('the creep that is refused', GetValue(text, 'refused'), 'none')

    -- Its Place Costs More Than The Creep Brings
    Replace(object.danger, 'GetLoss', function() return 5000 end)

    text, kind = LookAtCreep(0.7)

    local typeName, worth, loss, reason = text:match('^creep none.* refused:([%w_]+),%d+,%d+,(%d+),(%d+),(%a+)')

    Expect('the creep that is too dangerous', typeName, kind)
    Expect('what it would cost', loss, '5000')
    Expect('why it is not taken', reason, 'danger')

    if tonumber(worth) <= 0 then
        error('the creep that is refused is worth ' .. worth)
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Item_That_Is_Used_Up_Is_No_Choice_Any_More()
    local hero, heroID = SendToArena(object)
    local Read, NoteHealth = FollowLog(object), object.journal.NoteHealth
    local mistake, potion

    local function GetChoice()
        local texts = Read('health')

        return texts[1] ~= nil and texts[#texts]:match('^health (%S+)') or nil
    end

    Replace(object.brain, 'Act', DoNothing)
    Replace(object.journal, 'NoteHealth', function(...)
        local isWritten, message = pcall(NoteHealth, ...)

        mistake = mistake or not isWritten and message or nil
    end)

    Testing.GiveItem(heroID, 'Item_HealthPotion')
    LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.4)
    WaitFor('the hero to choose its potion', 5, function() return GetChoice() == 'use#Item_HealthPotion' end)

    for _, item in pairs(hero:GetInventory()) do
        potion = item
    end

    object:OrderItemEntity(potion, hero)
    WaitFor('the hero to use up its potion', 5, function() return not potion:IsValid() end)
    WaitFor('the hero to choose something else', 5, function() return GetChoice() ~= 'use#Item_HealthPotion' end)
    Expect('the mistake of the journal', mistake, nil)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Place_Is_Told_With_All_That_It_Costs()
    local hero = SendToArena(object)
    local position, NotePlace = hero:GetPosition(), object.journal.NotePlace
    local damage = hero:GetMaxHealth() * 0.6

    Replace(object.brain, 'Act', DoNothing)
    Replace(object.journal, 'NotePlace', DoNothing)

    -- Two Enemies That Do The Same Damage At Every Place But The Own One, Which Kill The Hero Together
    local dangers = { { actor = { typeName = 'First' } }, { actor = { typeName = 'Second' } } }

    local function GetDamageOf(_, x)
        return x ~= position.x and damage or 0
    end

    local here = { x = position.x, y = position.y, gain = 4 + 30 - 8, worth = 4 + 30 - 8, blockingCost = 8, isKept = true }
    -- The Weighing Has Stopped After The First Of The Two, Since The Place Was Worse Than The Other In Any Case
    local there = { x = position.x + 100, y = position.y, gain = 90, worth = 90 - object.health.GetCost(damage), blockingCost = 0 }
    local tower = { x = position.x, y = position.y, gain = 95, worth = -math.huge, blockingCost = 0 }
    local wall = { x = position.x + 100, y = position.y, gain = 99, worth = 98, blockingCost = 0, isBlocked = true }
    -- The Bot Has Not Asked Whether It Can Walk To A Place That Was Worse Than Another One In Any Case
    local farWall = { x = position.x + 200, y = position.y, gain = 99, worth = 5, blockingCost = 0 }
    local IsWalkable = HoN.IsWalkable

    Replace(HoN, 'IsWalkable', function(place) return place.x < farWall.x and IsWalkable(place) end)

    -- Returns What The Journal Writes About These Places
    local function Tell(best, ...)
        local Read = FollowLog(object)

        object.journal.Note('place', 'before')
        NotePlace(best, { ... }, dangers, GetDamageOf, 0)

        return WaitFor('the line about the place', 5, function()
            local texts = Read('place')

            return texts[#texts] ~= 'place before' and texts[#texts]
        end)
    end

    local text = Tell(here, here, there, wall, farWall)

    Expect('what the hero does', text:match('^place (%S+)'), 'back')
    Expect('what its own place brings and costs', GetValue(text, 'here'), '30,0,kept,8')
    Expect('what the refused place brings and costs', GetValue(text, 'there'), '90,death')
    Expect('the damage there', GetValue(text, 'there%-damage'), string.format('First,%d;Second,%d', math.floor(damage + 0.5), math.floor(damage + 0.5)))
    Expect('what a place at an unseen tower costs', GetValue(Tell(here, here, tower), 'there'), '95,tower')
    Expect('whether a place that nobody can walk to is told', GetValue(Tell(here, here, wall), 'there'), nil)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Place_That_Nobody_Can_Walk_To_Is_Not_Told_As_Dangerous()
    local hero = SendToArena(object)
    local rival = GetBots(GetEnemyTeam())[1]
    local rivalID = GetHeroID(rival)
    local place = arena + east * 500

    Replace(object.brain, 'Act', DoNothing)
    Testing.SetPosition(rivalID, place.x, place.y)
    Testing.OrderHold(rivalID)
    TemptHero(object)

    local isDangerous = false

    -- The Places That The Bot Weighs, With What It Would Lose There
    local NotePlace = object.journal.NotePlace

    Replace(object.journal, 'NotePlace', function(best, places, ...)
        for _, candidate in ipairs(places) do
            isDangerous = isDangerous or candidate.worth < candidate.gain and candidate.worth > -math.huge
        end

        NotePlace(best, places, ...)
    end)

    Replace(HoN, 'IsWalkable', function() return false end)

    local Read = FollowLog(object)

    object.journal.Note('place', 'before')

    -- What The Bot Has Decided Often Of Late Is Told Only Once It Has Settled
    local text = WaitFor('the line about the place', 5, function()
        local texts = Read('place')
        local text = texts[#texts]

        return isDangerous and text ~= nil and text ~= 'place before' and text
    end)

    Expect('what the hero finds', text:match('^place (%S+)'), 'nowhere')
    Expect('the place that is told as dangerous', GetValue(text, 'there'), nil)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Health_Is_Told_As_The_Bot_Weighs_It()
    local hero, heroID = SendToArena(object)
    local Read = FollowLog(object)

    -- Returns The Last Line About The Health Of The Hero, Once The Bot Has Settled On This Choice
    local function WaitForChoice(choice)
        return WaitFor('the choice "' .. choice .. '"', 5, function()
            local texts = Read('health')
            local text = texts[#texts]

            return text ~= nil and text:match('^health (%S+)') == choice and text
        end)
    end

    Replace(object.brain, 'Act', DoNothing)
    -- What The Bot Has Decided Before Must Not Be The Same
    object.journal.Note('health', 'before')

    -- A Hero With All Of Its Health Has Nothing To Weigh
    Expect('what it has weighed', GetValue(WaitForChoice('healthy'), 'weighed'), 'no')

    Testing.GiveItem(heroID, 'Item_HealthPotion')
    -- Another Check Can Have Used A Potion Shortly Before, And The Next One Has To Wait As Long As If It Were The Same
    Testing.Refresh(heroID)
    LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.4)
    WaitForChoice('use#Item_HealthPotion')

    for _, item in pairs(hero:GetInventory()) do
        object:OrderItemEntity(item, hero)
    end

    WaitFor('the potion to work', 5, function() return hero:HasState('State_HealthPotion') end)

    -- The Potion Is What Keeps The Hero From Going Home
    local text = WaitForChoice('stay')
    local health, expected, pending = GetNumbers(text, 'health'), GetNumbers(text, 'expected'), GetNumbers(text, 'pending')

    if pending < 50 or math.abs(expected - health - pending) > 1 then
        error('of ' .. expected .. ' health, the bot has ' .. health .. ', and expects ' .. pending .. ' from its potion')
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Death_Is_Told_With_The_Last_Ten_Seconds()
    local hero, heroID = SendToArena(object)
    local Read, record = FollowLog(object), {}

    Replace(object.brain, 'Act', DoNothing)
    -- The Hero Would Still Walk To Where It Wanted To Stand, And The Creep Would Have To Follow It
    Testing.OrderHold(heroID)
    Testing.SetPosition(heroID, arena.x, arena.y)

    local creeps, creepIDs = SpawnCreeps { { team = GetEnemyTeam(), kind = 'Melee', position = arena + east * 90 }, { team = object:GetTeam(), kind = 'Ranged', position = arena + north * 300 } }

    -- The Hero Moves Now And Then, So That Every Picture Is Another One
    for frame = 1, 260 do
        if frame % 30 == 1 then
            Testing.SetPosition(creepIDs[2], arena.x + frame, arena.y + 300)
            Testing.OrderAttack(creepIDs[1], heroID)
        end

        record[HoN.GetMatchTime()] = { health = hero:GetHealth(), creepHealth = creeps[2]:GetHealth(), place = creeps[2]:GetPosition() }
        coroutine.yield()
    end

    local deathTime = HoN.GetMatchTime()

    -- A Hero That Changes Its Mind All The Time Just Before It Dies
    for index = 1, 6 do
        object.journal.Note('dying', index)
    end

    Testing.Kill(heroID)
    WaitFor('the death of the hero', 5, function() return IsDead(hero) end)
    coroutine.yield()
    coroutine.yield()

    local dyingTexts = Read('dying')

    Expect('the last decision before the death', dyingTexts[#dyingTexts]:match('^dying (%S+)'), '6')

    local mistakes, pictures = Read('mistake'), ReadPictures(Read)
    local hasBeenHurt, formerSecond = false, nil

    Expect('the count of the mistakes', #mistakes, 1)
    Expect('what went wrong', mistakes[1]:match('^mistake (%a+)'), 'death')
    Expect('the count of the pictures', #pictures, 10)

    for index, picture in ipairs(pictures) do
        local time = tonumber(GetValue(picture, 'at'))
        local x, y, health, maximum, level = GetNumbers(picture, 'me')
        local moment = record[time]

        if moment == nil then
            error('the bot has no picture of the time ' .. time)
        end

        -- The Bot Does Not Look Around In Each Frame, So Its First Look In A Second Can Come A Little Later
        local second = math.floor(time / 1000)

        if time - second * 1000 > 100 or index == 1 and deathTime - time > 1100 or index > 1 and formerSecond - second ~= 1 then
            error('picture ' .. index .. ' is from ' .. deathTime - time .. ' milliseconds before the death')
        end

        formerSecond = second

        Expect('the health in picture ' .. index, health, math.floor(moment.health + 0.5))
        Expect('the highest health in picture ' .. index, maximum, math.floor(hero:GetMaxHealth() + 0.5))
        Expect('the level in picture ' .. index, level, hero:GetLevel())

        local offsetX, offsetY, creepHealth = picture:match('+Creep_LegionRanged=(-?%d+),(-?%d+),(%d+)')
        local distance = Vector3.Distance2D(moment.place, Vector3.Create(x + offsetX, y + offsetY))

        if distance > 2 then
            error('a creep in picture ' .. index .. ' is ' .. distance .. ' away from where it was')
        end

        Expect('the health of a creep in picture ' .. index, tonumber(creepHealth), math.floor(moment.creepHealth + 0.5))

        -- The Hero Itself Has The Number 0 Among The Targets
        Expect('whom the attacker attacks in picture ' .. index, picture:match('%-Creep_HellbourneMelee=%-?%d+,%-?%d+,%d+,(%d+)'), '0')
        hasBeenHurt = hasBeenHurt or GetValue(picture, 'hurt') ~= nil and GetValue(picture, 'hurt'):find('^Creep_HellbourneMelee,%d+') ~= nil
    end

    Expect('whether the pictures tell who has hurt the hero', hasBeenHurt, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Lost_Creep_Is_Told_With_Its_Reason()
    local hero = SendToArena(object)
    local Act, NotePlan = object.brain.Act, object.journal.NotePlan
    local landingTimes = {}

    -- When The Bot Has Expected The Hit That Takes A Creep To Land, As Of Its Last Plan With It
    Replace(object.journal, 'NotePlan', function(plan, ...)
        for _, swing in ipairs(plan) do
            landingTimes[swing.target] = swing.takes and swing.landingTime or landingTimes[swing.target]
        end

        NotePlan(plan, ...)
    end)

    -- Loses A Creep At A Moment, And Returns What The Bot Writes About It
    local function LoseCreep(HasCome, plan)
        local Read = FollowLog(object)
        local creep, creepID = TemptHero(object)

        WaitFor('the moment', 5, function() return HasCome(creep) end)

        -- The Bot Looks Around Only So Often, So It Has To Have Seen The Moment
        for _ = 1, object.sight.lookingInterval do
            coroutine.yield()
        end

        KillCreep(creep, creepID)

        local mistakes, times = Read('mistake')

        Expect('the count of the mistakes', #mistakes, 1)
        Expect('what went wrong', mistakes[1]:match('^mistake (%a+)'), 'creep')
        Expect('which creep was lost', GetValue(mistakes[1], 'of'), creep:GetTypeName())
        Expect('when the own hit would have landed', times[1] + GetValue(mistakes[1], 'late'), landingTimes[creep] - HoN.GetGameTime() + HoN.GetMatchTime())
        Expect('what the hero meant to do', GetValue(mistakes[1], 'plan'), plan)

        -- The Next Creep Finds The Hero Ready
        WaitFor('the hero to be ready', 5, function() return hero:IsAttackReady() end)

        return mistakes[1]
    end

    Replace(object.brain, 'Act', DoNothing)

    -- The Bot Makes A New Plan As Soon As A Creep Is Dead, Which Can Be Before The Journal Sees It
    for frameCount = 1, 2 * object.sight.lookingInterval do
        for _ = 1, frameCount % object.sight.lookingInterval do
            coroutine.yield()
        end

        Expect('what the hero was doing before its swing', GetValue(LoseCreep(function() return true end, 'take'), 'hit'), 'none')
    end

    local IsGoingHome = object.health.IsGoingHome

    Expect('what a hero on its way home was doing', GetValue(LoseCreep(function()
        Replace(object.health, 'IsGoingHome', function() return true end)

        return true
    end, 'home'), 'hit'), 'none')

    object.health.IsGoingHome = IsGoingHome

    object.brain.Act = Act
    Expect('what the hero was doing in its swing', GetValue(LoseCreep(function(creep) return hero:GetAttackTiming().impactTime ~= nil and hero:GetAttackTarget() == creep end, 'take'), 'hit'), 'begun')
    Expect('what the hero was doing after its shot', GetValue(LoseCreep(function() return hero:GetAttackTiming().impactTime == nil and hero:GetAttackTiming().readyTime ~= nil end, 'none'), 'hit'), 'flying')

    -- A Creep That The Hero Takes Is No Mistake, And Neither Is One That It Has Given Up Long Ago
    local Read = FollowLog(object)
    local kills = hero:GetCreepKills()
    local creep = TemptHero(object)

    WaitFor('the hero to take the creep', 5, function() return IsDead(creep) end)

    for _ = 1, 5 do
        coroutine.yield()
    end

    Expect('whether the hero has taken the creep', hero:GetCreepKills(), kills + 1)
    Expect('the mistakes after a creep was taken', #Read('mistake'), 0)

    object.brain.Act = DoNothing

    local otherCreep, otherID = TemptHero(object)

    Replace(object.farming, 'Plan', function() return {} end)

    for _ = 1, 100 do
        coroutine.yield()
    end

    KillCreep(otherCreep, otherID)
    Expect('the mistakes after a creep was given up', #Read('mistake'), 0)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Lost_Creep_Is_Told_With_The_Plan_For_Others()
    local hero = SendToArena(object)
    local Plan = object.farming.Plan

    Replace(object.brain, 'Act', DoNothing)
    Replace(object.farming, 'Plan', Plan)

    -- Loses One Of Two Creeps That The Hero Means To Take, And Returns What It Had Meant To Do Then
    local function LoseOneOfTwo(ChooseCreep)
        local descriptions = {}

        for _, place in ipairs { east * 350, east * 350 + north * 150 } do
            table.insert(descriptions, { team = GetEnemyTeam(), kind = 'Ranged', position = arena + place })
        end

        object.farming.Plan = function() return {} end

        local creeps, creepIDs = SpawnCreeps(descriptions)

        for index, creep in ipairs(creeps) do
            LowerHealth(creep, creepIDs[index], object.attack.GetDamage(hero, creep) * 0.7)
        end

        object.farming.Plan = Plan
        WaitFor('the plan for both', 5, function() return #object.farming.GetSwings() == 2 end)

        for _ = 1, 2 * object.sight.lookingInterval do
            coroutine.yield()
        end

        local lost = ChooseCreep()
        local Read = FollowLog(object)

        for index, creep in ipairs(creeps) do
            if creep == lost then
                KillCreep(creep, creepIDs[index])
            end
        end

        local text = Read('mistake')[1]

        -- Nobody May Aim At The Other Creep Any More When It Is Gone
        object.farming.Plan = function() return {} end
        coroutine.yield()

        for index, creep in ipairs(creeps) do
            if creep ~= lost then
                Testing.Delete(creepIDs[index])
            end
        end

        for _ = 1, 10 do
            coroutine.yield()
        end

        return GetValue(text, 'plan')
    end

    Expect('the plan when the second creep was lost', LoseOneOfTwo(function() return object.farming.GetSwings()[2].target end), 'later')

    Expect('the plan when a creep was lost that was given up', LoseOneOfTwo(function()
        local first, second = object.farming.GetSwings()[1], object.farming.GetSwings()[2]

        object.farming.Plan = function() return { first } end
        coroutine.yield()

        return second.target
    end), 'other')

    Expect('the plan when no creep was to be taken any more', LoseOneOfTwo(function()
        local first = object.farming.GetSwings()[1]

        object.farming.Plan = function() return {} end
        coroutine.yield()

        return first.target
    end), 'none')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Creep_That_Was_Given_Up_Is_Told_With_The_Reason()
    local hero, heroID = SendToArena(object)
    local attack, danger, farming, forecast, journal = object.attack, object.danger, object.farming, object.forecast, object.journal

    local GetHealth, healths = forecast.GetHealth, {}

    Replace(object.brain, 'Act', DoNothing)
    Replace(object.health, 'GetPlan', DoNothing)
    ReplaceHealth(healths)
    -- The Last Order Of The Hero Could Lead It Away
    Testing.OrderHold(heroID)

    -- Has The Hero Give Up A Creep That It Means To Take By Changing What It Goes By, Kills The Creep, And Returns The Reason That The Bot Writes
    local function GiveUp(Change)
        local creep, creepID = TemptHero(object)
        local Read, Restore = FollowLog(object), Change(creep)

        WaitFor('the hero to give the creep up', 5, function()
            for _, swing in ipairs(object.farming.GetSwings()) do
                if swing.target == creep then
                    return false
                end
            end

            return true
        end)

        KillCreep(creep, creepID)
        Restore()

        local texts = Read('mistake')

        Expect('the count of the mistakes', #texts, 1)
        WaitFor('the hero to be ready', 5, function() return hero:IsAttackReady() and not hero:IsStunned() and not hero:IsDisarmed() end)

        return GetValue(texts[1], 'dropped')
    end

    -- Has Another Function Stand In For One That The Hero Goes By, And Returns What Puts The Old One Back
    local function StandIn(owner, name, GetReplacement)
        local former = owner[name]

        owner[name] = GetReplacement(former)

        return function() owner[name] = former end
    end

    Expect('the reason for a creep that dies before a hit can land', GiveUp(function(creep)
        local deathTime = HoN.GetGameTime() + 1000
        local RestoreLanding = StandIn(attack, 'GetLandingTime', function() return function() return HoN.GetGameTime() + 2000 end end)

        healths[creep] = function(time, future)
            if time >= deathTime then
                return 0
            end

            return GetHealth(creep, time, future)
        end

        return function()
            healths[creep] = nil
            RestoreLanding()
        end
    end), 'late')

    Expect('the reason for a creep that no hit takes any more', GiveUp(function()
        return StandIn(attack, 'GetDamage', function() return function() return 1, 1 end end)
    end), 'strong')

    Expect('the reason for a creep at a place that is too dangerous', GiveUp(function()
        return StandIn(danger, 'GetLoss', function() return function() return 5000 end end)
    end), 'danger')

    Expect('the reason for a creep that a hit takes too seldom', GiveUp(function(creep)
        local worth, damage = object.farming.GetSwings()[1].worth, attack.GetDamage(hero, creep)
        -- Every Second Hit Takes The Creep, And Costs More Than Half Of What It Brings
        local RestoreLoss = StandIn(danger, 'GetLoss', function() return function() return worth * 0.7 end end)

        healths[creep] = function() return damage * 0.5, damage * 20 end

        return function()
            healths[creep] = nil
            RestoreLoss()
        end
    end), 'unsure')

    Expect('the reason for a creep that is out of reach', GiveUp(function()
        local friend = GetBots(object:GetTeam())[2]
        local home = friend:GetHeroUnit():GetPosition()

        Testing.SetPosition(heroID, arena.x - 6000, arena.y)
        -- Only What The Team Sees Can Be Seen To Die
        Testing.SetPosition(GetHeroID(friend), arena.x - 500, arena.y)

        return function()
            Testing.SetPosition(heroID, arena.x, arena.y)
            Testing.SetPosition(GetHeroID(friend), home.x, home.y)
        end
    end), 'away')

    Expect('the reason of a hero that is stunned', GiveUp(function()
        Testing.Stun(heroID, 1500)

        return DoNothing
    end), 'stunned')

    Expect('the reason of a hero that is disarmed', GiveUp(function()
        Testing.ApplyState(heroID, 'State_SpikedBola', 1500)

        return DoNothing
    end), 'disarmed')

    Expect('the reason of a hero that goes home', GiveUp(function(creep)
        local RestoreHome = StandIn(object.health, 'IsGoingHome', function() return function() return true end end)
        local RestorePlan = StandIn(farming, 'Plan', function()
            return function()
                journal.NotePlan({}, {}, {})

                return {}
            end
        end)

        return function()
            RestoreHome()
            RestorePlan()
        end
    end), 'home')

    -- Nothing Speaks Against The Creep, But The Hero Has Another One In Mind
    Expect('the reason for a creep that is given up for another one', GiveUp(function(creep)
        local Plan, NotePlan = farming.Plan, journal.NotePlan
        local others, otherIDs = SpawnCreeps { { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * 350 + north * 150 } }
        local other = { target = others[1], time = HoN.GetGameTime() + 5000, landingTime = HoN.GetGameTime() + 5500, takes = true, reach = 600, worth = 50 }
        local RestoreNote = StandIn(journal, 'NotePlan', function()
            return function(plan, creeps, ...) NotePlan({ other }, creeps, ...) end
        end)

        -- The Creep In The Plan Is None That The Brain Would Take, So The Decision About It Is Not Told
        local RestoreTelling = StandIn(journal, 'Note', function() return DoNothing end)
        local RestorePlan = StandIn(farming, 'Plan', function()
            return function()
                Plan()

                return { other }
            end
        end)

        return function()
            Testing.Delete(otherIDs[1])
            RestoreNote()
            RestoreTelling()
            RestorePlan()
        end
    end), 'other')

    -- The Swing That Has Begun Would Land Before The Creep Is Weak Enough, And Another One After Its Death
    local swungAt, swungAtID = TemptHero(object)

    Testing.OrderAttack(heroID, swungAtID)
    WaitFor('the end of the swing', 5, function()
        local impactTime = hero:GetAttackTiming().impactTime

        return impactTime ~= nil and impactTime - HoN.GetGameTime() <= 100
    end)

    local earlyTime, damage = attack.GetLandingTime(hero, swungAt), attack.GetDamage(hero, swungAt)

    healths[swungAt] = function(time) return time <= earlyTime and damage * 10 or time <= earlyTime + 100 and damage * 0.5 or 0 end

    local RestoreKeeping = StandIn(forecast, 'IsFulfilled', function() return function() return false end end)

    WaitFor('the hero to give the creep up', 5, function() return object.farming.GetSwings()[1] == nil end)

    local obstacle, isSwinging = farming.GetObstacle(swungAt), hero:GetAttackTiming().impactTime ~= nil

    healths[swungAt] = nil
    RestoreKeeping()
    Expect('whether the hero is still swinging', isSwinging, true)
    Expect('the reason for a creep that the swing takes neither now nor later', obstacle, 'late')
    WaitFor('the death of the creep', 5, function() return IsDead(swungAt) end)
    Testing.OrderHold(heroID)
    WaitFor('the hero to be ready', 5, function() return hero:IsAttackReady() end)

    -- A Creep That Comes Back Into The Plan Has Not Been Given Up
    local creep, creepID = TemptHero(object)
    local Read = FollowLog(object)
    local Restore = StandIn(danger, 'GetLoss', function() return function() return 5000 end end)

    WaitFor('the hero to give the creep up', 5, function() return object.farming.GetSwings()[1] == nil end)
    Restore()
    WaitFor('the hero to want the creep again', 5, function() return object.farming.GetSwings()[1] ~= nil and object.farming.GetSwings()[1].target == creep end)

    -- The Journal Takes In The Plan When The Bot Looks Around
    for _ = 1, 2 * object.sight.lookingInterval do
        coroutine.yield()
    end

    KillCreep(creep, creepID)
    Expect('the reason for a creep that the hero still wants', GetValue(Read('mistake')[1], 'dropped'), nil)
    Expect('what the hero means to do with it', GetValue(Read('mistake')[1], 'plan'), 'take')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Hero_That_Cannot_Strike_Is_Told_As_Such()
    local hero, heroID = SendToArena(object)

    Replace(object.brain, 'Act', DoNothing)
    Replace(object.health, 'GetPlan', DoNothing)
    -- The Last Order Of The Hero Could Lead It Away
    Testing.OrderHold(heroID)

    -- Returns What The Bot Writes About The Creeps, From The Moment At Which Something Keeps The Hero From Striking At One That It Means To Take, Until Some Time After That Is Over
    local function Hinder(Begin, distance)
        local creeps, creepIDs = SpawnCreeps { { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * distance } }

        -- The Creep Heals In The Meantime, But Not So Much That One Hit Does Not Take It
        LowerHealth(creeps[1], creepIDs[1], object.attack.GetDamage(hero, creeps[1]) * 0.3)
        WaitFor('the bot to mean to take the creep', 5, function() return object.farming.GetSwings()[1] ~= nil and object.farming.GetSwings()[1].target == creeps[1] end)

        -- What Has Changed A Lot Before Is Told Only Once It Has Settled
        for _ = 1, 160 do
            coroutine.yield()
        end

        local Read = FollowLog(object)

        Begin()

        for _ = 1, 60 do
            coroutine.yield()
        end

        local texts = Read('creep')

        Testing.Delete(creepIDs[1])

        for _ = 1, 10 do
            coroutine.yield()
        end

        return texts
    end

    for _, case in ipairs {
        { name = 'stunned', distance = 350, Begin = function() Testing.Stun(heroID, 1000) end },
        { name = 'disarmed', distance = 350, Begin = function() Testing.ApplyState(heroID, 'State_SpikedBola', 1000) end },
        { name = 'immobilised', distance = 1200, Begin = function() Testing.ApplyState(heroID, 'State_Moraxus_Ability3_Immobilize', 1000) end }
    } do
        local texts = Hinder(case.Begin, case.distance)

        Expect('what the hero does that is ' .. case.name, texts[1]:match('^creep (%S+)'), 'unable')
        Expect('what keeps it from striking', GetValue(texts[1], 'by'), case.name)
        Expect('what it does after that', texts[2]:match('^creep (%a+)'), 'take')
    end

    -- A Creep That Can Be Struck From Where The Hero Stands Is Taken All The Same
    Expect('what a hero does that only cannot walk', #Hinder(function() Testing.ApplyState(heroID, 'State_Moraxus_Ability3_Immobilize', 1000) end, 350), 0)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.What_Hinders_The_Hero_Is_Told_With_How_Long_It_Lasts()
    local hero, heroID = SendToArena(object)
    local Read = FollowLog(object)

    Replace(object.brain, 'Act', DoNothing)

    -- Lets This Many Milliseconds Go By
    local function Wait(duration)
        local endTime = HoN.GetGameTime() + duration

        WaitFor('the time', 10, function() return HoN.GetGameTime() >= endTime end)
    end

    -- Compares A Line With What Has Worked On The Hero, Which The Bot Sees Only When It Looks Around
    local function ExpectLine(index, name, startTime, duration)
        local texts, times = Read('hindered')
        local held = GetNumbers(texts[index], 'held')

        Expect('what hinders the hero in line ' .. index, texts[index]:match('^hindered (%S+)'), name)

        if math.abs(held - duration) > 100 or times[index] - held < startTime or times[index] - held > startTime + 150 then
            error('line ' .. index .. ' tells of ' .. held .. ' milliseconds from ' .. times[index] - held .. ' on, instead of ' .. duration .. ' from ' .. startTime .. ' on')
        end
    end

    local startTime = HoN.GetMatchTime()

    Testing.Stun(heroID, 2000)
    Wait(1000)
    Expect('the lines while the hero is still stunned', #Read('hindered'), 0)
    Wait(1500)
    Expect('the lines about one stun', #Read('hindered'), 1)
    ExpectLine(1, 'stunned', startTime, 2000)

    -- Two At Once, Of Which One Lasts Longer
    startTime = HoN.GetMatchTime()
    Testing.ApplyState(heroID, 'State_Moraxus_Ability3_Immobilize', 2000)
    Testing.ApplyState(heroID, 'State_SpikedBola', 1000)
    Wait(3500)
    ExpectLine(2, 'disarmed,immobilised', startTime, 1000)
    ExpectLine(3, 'immobilised', startTime + 1000, 1000)

    startTime = HoN.GetMatchTime()
    Testing.ApplyState(heroID, 'State_Defiler_Ability2', 500)
    Wait(6000)
    ExpectLine(4, 'silenced', startTime, 500)

    -- None Of What Comes And Goes All The Time Is Left Out, Up To The Death Of The Hero, Which Dies Before The Last Stun Is Over
    local stunCount = 40

    for _ = 1, stunCount do
        Testing.Stun(heroID, 150)
        Wait(400)
    end

    startTime = HoN.GetMatchTime()
    Testing.Stun(heroID, 10000)
    Wait(1000)
    Testing.Kill(heroID)
    WaitFor('the death of the hero', 5, function() return IsDead(hero) end)
    Wait(200)
    Expect('the death', #Read('mistake'), 1)

    Expect('the lines after many short stuns', #Read('hindered'), 4 + stunCount + 1)
    ExpectLine(4 + stunCount + 1, 'stunned', startTime, 1050)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Lost_Creep_Is_Not_Told_With_A_Hit_That_Only_Wounds_It()
    local hero = SendToArena(object)
    local Plan = object.farming.Plan

    -- Loses A Creep That The Hero Has To Hit Twice At A Moment Of Its First Swing, And Returns What The Bot Writes About It
    local function LoseCreep(HasCome)
        Replace(object.farming, 'Plan', function() return {} end)

        local creeps, creepIDs = SpawnCreeps { { team = GetEnemyTeam(), kind = 'Ranged', position = arena + east * 350 } }

        LowerHealth(creeps[1], creepIDs[1], object.attack.GetDamage(hero, creeps[1]) * 1.6)
        object.farming.Plan = Plan
        WaitFor('the plan to wound the creep', 5, function() return object.farming.GetSwings()[1] ~= nil and not object.farming.GetSwings()[1].takes end)
        WaitFor('the moment', 5, function() return HasCome(creeps[1]) end)

        for _ = 1, object.sight.lookingInterval do
            coroutine.yield()
        end

        local Read = FollowLog(object)

        KillCreep(creeps[1], creepIDs[1])
        WaitFor('the hero to be ready', 5, function() return hero:IsAttackReady() end)

        return Read('mistake')[1]
    end

    local text = LoseCreep(function(creep) return hero:GetAttackTiming().impactTime ~= nil and hero:GetAttackTarget() == creep end)

    Expect('how far the hit was that was to take the creep, in the swing of the one before', GetValue(text, 'hit'), 'none')
    Expect('what the hero meant to do in its first swing', GetValue(text, 'plan'), 'prepare')

    text = LoseCreep(function() return hero:GetAttackTiming().impactTime == nil and hero:GetAttackTiming().readyTime ~= nil end)
    Expect('how far the hit was that was to take the creep, after the shot of the one before', GetValue(text, 'hit'), 'none')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Every_Way_Home_Is_Told_With_What_It_Can_Cost()
    local hero, heroID = SendToArena(object)

    -- Has The Hero Set Out For Its Home, And Returns What The Bot Writes About The Way
    local function SetOut()
        local Read = FollowLog(object)

        PutBeforeHome(heroID)
        LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.3)

        local text = WaitFor('the line about the way home', 5, function() return Read('way')[1] end)

        Testing.Refresh(heroID)
        WaitFor('the end of the way home', 5, function() return not object.health.IsGoingHome() end)

        return text
    end

    local text = SetOut()

    Expect('the way home', text:match('^way (%S+)'), 'straight')
    Expect('what a quiet way home costs', GetValue(text, 'cost'), '0')
    Expect('the same way home on the next journey', SetOut():match('^way (%S+)'), 'straight')

    -- The Hero Dies On Every Way
    Replace(object.danger, 'GetDamageOnWay', function() return hero:GetMaxHealth() * 2, 10 end)
    Expect('what a deadly way home costs', GetValue(SetOut(), 'cost'), 'death')

    -- Whoever Is Chased Takes No Way That Leads Back, And Weighs None If All Of Them Do
    Replace(object.health, 'GetWayHome', function()
        object.journal.NoteWay(true, math.huge, math.huge)

        return hero:GetPosition()
    end)
    Expect('what a way home costs that was not weighed', GetValue(SetOut(), 'cost'), 'unknown')
end

-- Sends A Bot To The Arena That Has Told Of No Mistake Yet, And Returns It With Its Hero And The Number By Which "Testing" Knows That, And The List Of The Mistakes That The Check Makes
local function BeginWithoutMistakes()
    ReloadScripts()

    local player = GetBots(object:GetTeam())[1]
    local hero, heroID = SendToArena(player)

    return player, hero, heroID, checking.CatchErrors()
end

function checks.Reasons_That_Cannot_Be_Told_Fail_Once()
    local player, hero, heroID, logged = BeginWithoutMistakes()
    local Note, failCount = player.journal.Note, 0

    Replace(player.journal, 'Note', function(subject, choice, GetReasons, ...)
        return Note(subject, choice, subject == 'health' and function()
            failCount = failCount + 1
            error('a mistake in the reasons made for this check')
        end or GetReasons, ...)
    end)

    local Read = FollowLog(player)

    PutBeforeHome(heroID)
    LowerHealth(hero, heroID, hero:GetMaxHealth() * 0.3)
    WaitFor('the hero to go home', 5, function() return player.health.IsGoingHome() end)

    for _ = 1, 20 do
        coroutine.yield()
    end

    Expect('what is told about the health of the hero', table.concat(Read('health'), ' and '), 'health home reasons:failed')
    Expect('how often the reasons were asked for', failCount, 1)
    Expect('how often the mistake was logged', #logged, 1)

    local mistakes = Read('mistake')

    Expect('how many mistakes are told', #mistakes, 1)
    Expect('which one', mistakes[1]:match('^mistake (%S+ count:%d+) problem:%S*a_mistake_in_the_reasons_made_for_this_check$'), 'error#journal count:1')
end

function checks.Mistakes_Of_A_Module_Are_Counted()
    local player, _, heroID, logged = BeginWithoutMistakes()
    local Plan, isFailing, failCount = player.farming.Plan, true, 0

    local Read = FollowLog(player)

    Replace(player.farming, 'Plan', function()
        if isFailing then
            failCount = failCount + 1
            error('a mistake made for this check')
        end

        return Plan()
    end)

    for _ = 1, 30 do
        coroutine.yield()
    end

    Expect('how often the mistake was logged', #logged, 1)
    Expect('what is told while it goes on', #Read('mistake'), 1)
    Expect('how it begins', Read('mistake')[1]:match('^mistake (%S+ count:%d+)'), 'error#farming count:1')

    isFailing = false
    Testing.Kill(heroID)
    WaitFor('the bot to tell of the death', 5, function() return #Read('mistake death') == 1 end)

    local mistakes = Read('mistake')

    Expect('how many mistakes are told by then', #mistakes, 3)
    Expect('how many more there were', mistakes[2]:match('^mistake (%S+ count:%d+)'), 'error#farming count:' .. failCount - 1)
end

function checks.Mistake_In_The_Count_Of_Mistakes_Stops_No_Other_Part()
    local player, _, _, logged = BeginWithoutMistakes()
    local GetPlace, Observe = player.positioning.GetPlace, player.brain.Observe
    local frameCount, placeCount = 0, 0

    Replace(player.brain, 'Observe', function()
        frameCount = frameCount + 1
        Observe()
    end)
    Replace(player.positioning, 'GetPlace', function(targets)
        placeCount = placeCount + 1

        return GetPlace(targets)
    end)
    Replace(player.journal, 'NoteError', function() error('a mistake in the count made for this check') end)
    Replace(player.farming, 'Plan', function() error('a mistake in the plan made for this check') end)
    WaitFor('some frames after the mistake', 5, function() return frameCount >= 10 end)

    Expect('in how many frames the bot has still looked for a place', placeCount, frameCount)
    Expect('how many different mistakes were logged', #logged, 2)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Two_Mistakes_Close_Together_Share_Their_Pictures()
    SendToArena(object)
    Replace(object.brain, 'Act', DoNothing)

    local descriptions = {}

    for index = 0, 29 do
        table.insert(descriptions, { team = object:GetTeam(), kind = 'Melee', position = arena + east * (200 + index % 6 * 80) + north * (math.floor(index / 6) * 80 - 160) })
    end

    SpawnCreeps(descriptions)

    for _ = 1, 220 do
        coroutine.yield()
    end

    local Read, times = FollowLog(object), {}

    object.journal.Tell('check')

    for _ = 1, 60 do
        coroutine.yield()
    end

    object.journal.Tell('check')
    coroutine.yield()

    local pictures = ReadPictures(Read)

    Expect('the count of the mistakes', #Read('mistake'), 2)
    Expect('the count of the pictures', #pictures, 13)

    for _, picture in ipairs(pictures) do
        local time, _, count = GetValue(picture, 'at'), picture:gsub('|', '')

        Expect('whether a picture is written twice', times[time], nil)
        Expect('the creeps in a picture', count, 29)
        times[time] = true
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Picture_Of_Many_Units_Is_Told_In_Parts()
    local descriptions, seen = {}, {}

    SendToArena(object)
    Replace(object.brain, 'Act', DoNothing)

    for index = 0, 159 do
        table.insert(descriptions, { team = object:GetTeam(), kind = 'Ranged', position = arena + east * (index % 16 * 60 - 450) + north * (math.floor(index / 16) * 60 + 100) })
    end

    SpawnCreeps(descriptions)

    for _ = 1, 30 do
        coroutine.yield()
    end

    local Read = FollowLog(object)

    object.journal.Tell('check')
    coroutine.yield()

    -- The Reader Of The Log Has Refused A Line That Was Cut
    for _, picture in ipairs(ReadPictures(Read)) do
        local time, first = GetValue(picture, 'at'), tonumber(GetValue(picture, 'first') or 1)
        local _, count = (GetValue(picture, 'units') or ''):gsub('[=|]', '')

        Expect('the number of the first unit in a part', first, (seen[time] or 0) + 1)
        seen[time] = (seen[time] or 0) + count
    end

    for time, count in pairs(seen) do
        -- The Oldest Pictures Can Be From Before The Creeps
        if tonumber(time) > HoN.GetMatchTime() - 1100 then
            Expect('the units in the parts of a picture', count, 160)
        end
    end
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Picture_Tells_What_The_Hero_Is_About_To_Do()
    local _, heroID = SendToArena(object)

    Replace(object.brain, 'Act', DoNothing)
    -- What A Potion Will Still Give Back Is Part Of What The Hero Goes By
    Testing.ApplyState(heroID, 'State_HealthPotion', 8000)
    SpawnCreeps { { team = object:GetTeam(), kind = 'Melee', position = arena - east * 300 } }

    local creep = TemptHero(object)
    local Read, record = FollowLog(object), {}

    for _ = 1, 40 do
        coroutine.yield()
        record[HoN.GetMatchTime()] = { target = object.farming.GetSwings()[1].target, place = object.brain.destination }
    end

    object.journal.Tell('check')
    coroutine.yield()

    local picture = ReadPictures(Read)[1]
    local moment = record[tonumber(GetValue(picture, 'at'))]
    local kind, number = picture:match(' plan:(%a+),(%d+)')
    local typeNames = {}

    for name, group in picture:match(' units:(%S+)'):gmatch('([^;=]+)=([^;]+)') do
        for _ in group:gmatch('[^|]+') do
            table.insert(typeNames, name)
        end
    end

    Expect('the creep that the hero meant to take', moment.target, creep)
    Expect('what the hero was about to do', kind, 'take')
    Expect('the unit that it was about to do that to', typeNames[tonumber(number)], '-' .. creep:GetTypeName())

    local x, y = GetNumbers(picture, 'me')

    for name, place in pairs { to = moment.place, meeting = object.map.GetCreepMeeting(object.brain.lane) } do
        local offsetX, offsetY = GetNumbers(picture, name)
        local distance = Vector3.Distance2D(place, Vector3.Create(x + offsetX, y + offsetY))

        if distance > 2 then
            error('the place behind "' .. name .. '" is ' .. distance .. ' away from where it was')
        end
    end

    local state, remainingTime = GetValue(picture, 'states'):match('^([%w_]+),(%d+)$')

    Expect('what works on the hero', state, 'State_HealthPotion')
    Expect('whether that is still to go on for a while', tonumber(remainingTime) > 3000 and tonumber(remainingTime) < 8000, true)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Creep_Of_The_Jungle_That_Aims_At_Nobody_Is_In_The_Pictures()
    local hero = SendToArena(object)

    Replace(object.brain, 'Act', DoNothing)
    object:Order(hero, 'Hold')

    local position = hero:GetPosition()
    local creepID = Testing.SpawnUnit('Neutral_Catman', -1, HoN.GetNeutralTeam(), position.x + 800, position.y)

    WaitFor('the bot to see the creep', 5, function() return #object.forecast.GetScene().bystanders == 1 end)

    -- Until The Next Picture
    for _ = 1, 30 do
        coroutine.yield()
    end

    local Read = FollowLog(object)

    object.journal.Tell('check')
    coroutine.yield()

    local x, y, health = ReadPictures(Read)[1]:match(' units:Neutral_Catman=(%-?%d+),(%-?%d+),(%d+)')

    Expect('whether the creep is in the newest picture', x ~= nil, true)
    Expect('whether it is where it stands', math.abs(x - 800) < 60 and math.abs(y) < 60, true)
    Expect('whether its health is told', tonumber(health) > 0, true)
    Testing.Delete(creepID)
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5|BrainGlaciusBot@1 bots2:BrainMagmusBot@5
function checks.Journal_Changes_No_Decision()
    -- The Bot With The Most Errors Draws Random Numbers For Everything That It Does
    local player = GetBots(object:GetTeam())[2]
    local orders, start, drawCount, obstacleCount = {}, 0, 0, 0

    checking.ThinkAs(player)

    -- Which Creep Gets Which Number Is Luck, So All Of Them Get The Same
    Replace(math, 'random', function()
        drawCount = drawCount + 1

        return 0.8
    end)

    for _, name in ipairs { 'Order', 'OrderEntity', 'OrderPosition', 'OrderItemEntity' } do
        Replace(player, name, function(_, unit, orderType, target)
            local place = orderType == 'Move' and math.floor(target.x) .. ',' .. math.floor(target.y) or ''

            table.insert(orders, HoN.GetGameTime() - start .. ' ' .. name .. ' ' .. tostring(orderType) .. ' ' .. place)
        end)
    end

    -- What The Bot Remembers Changes With These, So The Journal Must Not Ask Them Either
    for _, owned in ipairs { { player.health, 'GetWayHome' }, { player.health, 'UseItem' }, { player.farming, 'Plan' }, { player.positioning, 'GetPlace' } } do
        local owner, name = unpack(owned)
        local Ask = owner[name]

        Replace(owner, name, function(...)
            local answer = Ask(...)

            table.insert(orders, HoN.GetGameTime() - start .. ' ' .. name .. (name == 'GetWayHome' and ' ' .. math.floor(answer.x) .. ',' .. math.floor(answer.y) or ''))

            return answer
        end)
    end

    local GetObstacle = player.farming.GetObstacle

    -- The Journal Has The Brain Plan For A Creep Again To Tell Why The Hero Has Given It Up, Which Must Not Change What The Bot Remembers About The Creep As Long As That Lives
    Replace(player.farming, 'GetObstacle', function(unit)
        obstacleCount = obstacleCount + (unit:IsAlive() and 1 or 0)

        return GetObstacle(unit)
    end)

    local GetHealth, GetFallTime, IsFulfilled = player.forecast.GetHealth, player.forecast.GetFallTime, player.forecast.IsFulfilled
    local isDoomed, hasAsked = false, false

    -- Lets The Bot Expect The Death Of Every Creep Before It Could Hit One, And Plan Anew At Once
    Replace(player.forecast, 'GetHealth', function(unit, time, ...)
        if isDoomed and time > HoN.GetGameTime() then
            return 0, 0
        end

        return GetHealth(unit, time, ...)
    end)

    Replace(player.forecast, 'GetFallTime', function(unit, health, isHighest, future)
        if not isDoomed then
            return GetFallTime(unit, health, isHighest, future)
        end

        local now = HoN.GetGameTime()
        local lowest, highest = GetHealth(unit, now, future)

        return (isHighest and highest or lowest) <= health and now or now + object.attack.stepLength
    end)

    Replace(player.forecast, 'IsFulfilled', function(...)
        return not isDoomed and IsFulfilled(...)
    end)

    -- The Bots Look Around And Plan In Turns, Which Come At The Same Times After Such A Moment
    local function WaitForSameMoment()
        WaitFor('the same moment', 15, function() return HoN.GetGameTime() % 10000 == 0 end)
    end

    -- Has The Bot Meet The Same Creeps In The Same Way, With Its Orders Only Written Down, So That Nothing Else In The Match Depends On Luck, Then Give Up A Creep For A Moment That It Is About To Hit, And Then Look For Its Way Home Past Others
    local function Play()
        local hero, heroID = SendToArena(player)

        for _, bot in ipairs(GetBots(object:GetTeam())) do
            if bot ~= player then
                Replace(bot.brain, 'Plan', DoNothing)
            end
        end

        for _, bot in ipairs(GetBots(GetEnemyTeam())) do
            Replace(bot.brain, 'Plan', DoNothing)
        end

        -- The Bot Has To Be Used To The Place, And To Have Made No Error Yet
        for _ = 1, 100 do
            coroutine.yield()
        end

        WaitForSameMoment()
        player.levels.Forget('place', player.positioning)

        local places = { east * 350, east * 350 + north * 100, east * 260 + north * 40, east * 440, east * 350 - north * 90 }
        local descriptions = {}

        for index, place in ipairs(places) do
            table.insert(descriptions, { team = index == 1 and GetEnemyTeam() or object:GetTeam(), kind = 'Melee', position = arena + place })
        end

        orders, start, drawCount = {}, HoN.GetGameTime(), 0

        local creeps, creepIDs = SpawnCreeps(descriptions)

        Testing.DamageEntity(creepIDs[1], creeps[1]:GetHealth() / 2)
        coroutine.yield()

        for index = 2, #creepIDs do
            Testing.OrderAttack(creepIDs[index], creepIDs[1])
        end

        Testing.OrderAttack(creepIDs[1], creepIDs[2])

        for _ = 1, 20 do
            coroutine.yield()
        end

        Testing.Stun(heroID, 500)
        WaitFor('the death of the creep', 30, function() return IsDead(creeps[1]) end)

        for _ = 1, 40 do
            coroutine.yield()
        end

        local fight = drawCount .. ' random numbers; ' .. table.concat(orders, '; ')

        Testing.KillCreeps()
        WaitForSameMoment()
        orders, start, drawCount = {}, HoN.GetGameTime(), 0
        TemptHero(player)

        local formerCount = obstacleCount

        for frame = 1, 40 do
            -- By Now, The Bot Has Noticed The Creep, But It Is Slow To Begin Its Swing
            isDoomed = frame > 4 and frame <= 8
            coroutine.yield()
        end

        local doubt = drawCount .. ' random numbers; ' .. table.concat(orders, '; ')

        hasAsked = obstacleCount > formerCount

        Testing.KillCreeps()
        PutBeforeHome(heroID)

        local place, home = hero:GetPosition(), player.health.GetWell().position

        WaitForSameMoment()
        orders, start, drawCount = {}, HoN.GetGameTime(), 0
        SpawnCreeps { { team = GetEnemyTeam(), kind = 'Ranged', position = place + (home - place) * 0.2 } }
        Testing.DamageEntity(heroID, hero:GetMaxHealth() * 0.7)

        for _ = 1, 40 do
            coroutine.yield()
        end

        return fight, doubt, drawCount .. ' random numbers; ' .. table.concat(orders, '; ')
    end

    -- What The Bot Remembers From The First Time Can Change What It Does The Second Time, But Not Any More After That
    Play()

    local Read = FollowLog(player)
    local writtenFight, writtenDoubt, writtenWay = Play()

    for _, subject in ipairs { 'creep', 'hindered', 'mistake', 'pictures', 'way' } do
        Expect('whether the bot has written about "' .. subject .. '"', #Read(subject) > 0, true)
    end

    Expect('whether the journal has asked why the creep was given up', hasAsked, true)

    Expect('whether the bot has given orders', writtenFight:find('Order') ~= nil and writtenDoubt:find('OrderEntity') ~= nil and writtenWay:find('Order') ~= nil, true)

    ReplaceSetting('sv_botDecisionLog', 'false')
    obstacleCount = 0

    local fight, doubt, way = Play()

    Expect('how often the journal asks that without a log', obstacleCount, 0)

    Expect('what the bot did in the fight without a log', fight, writtenFight)
    Expect('what the bot did about the creep that it gave up for a moment without a log', doubt, writtenDoubt)
    Expect('what the bot did on its way home without a log', way, writtenWay)
end
