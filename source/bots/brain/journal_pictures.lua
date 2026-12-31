-- The Last Seconds Before Something Went Otherwise Than Planned, As Pictures Of Everything Around The Hero, Which The Journal Writes Down

local object = getfenv(0).object
local shared = object.journal.shared

local Round, ListDamage = shared.Round, shared.ListDamage

-- How Many Pictures Of The Last Seconds Are Kept, How Long It Is From One To The Next, In Milliseconds, And How Far From The Hero A Unit Is In Them At Most, In Game Units
local pictureCount, pictureInterval, pictureRadius = 10, 1000, 1500

-- A Longer Text Would Be Cut By The Match Server
local textLimit = 1900

local concat, insert = table.concat, table.insert

-- The Pictures Of The Last Seconds, Of Which The Oldest Makes Room For The Next One, And Who Has Hurt The Hero How Much Since The Last One
local pictures, lastPicture, nextPictureTime = {}, 0, 0
local wounds = {}

-- Takes In That Somebody Has Hurt The Hero
function shared.AddWound(name, damage)
    wounds[name] = (wounds[name] or 0) + damage
end

-- Returns Who Has Hurt The Hero How Much Since The Last Call
function shared.TakeWounds()
    local taken = wounds

    wounds = {}

    return taken
end

-- Returns Whether It Is Time For The Next Picture, If The Last One Was Taken When This Was Asked; A Replay Shows Whole Seconds, So The Pictures Are Taken At Those
function shared.IsPictureDue(now)
    if now < nextPictureTime then
        return false
    end

    nextPictureTime = now + pictureInterval - HoN.GetMatchTime() % pictureInterval

    return true
end

-- Puts A Unit Into A Picture
local function AddUnit(picture, unit, name, level, x, y, health, targetUnit, age)
    local count = picture.count + 1
    local entry = picture.units[count] or {}

    picture.count, picture.units[count] = count, entry
    entry.unit, entry.name, entry.level, entry.x, entry.y, entry.health, entry.targetUnit, entry.age = unit, name, level, x, y, health, targetUnit, age
end

-- Keeps How Everything Around The Hero Is Now, In The Tables Of The Oldest Picture; The Name Of A Unit Begins With A Sign For Its Side, And That Of A Neutral One With None
function shared.TakePicture(hero, scene, heroActor)
    local heroX, heroY, neutralTeam = heroActor.startX, heroActor.startY, HoN.GetNeutralTeam()

    lastPicture = lastPicture % pictureCount + 1

    local picture = pictures[lastPicture] or { units = {} }

    pictures[lastPicture] = picture
    picture.time, picture.matchTime, picture.count, picture.isShown = HoN.GetGameTime(), HoN.GetMatchTime(), 0, false
    picture.hero, picture.x, picture.y, picture.health, picture.maximum, picture.level = hero, heroX, heroY, hero:GetHealth(), hero:GetMaxHealth(), hero:GetLevel()
    picture.wounds = shared.TakeWounds()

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
function shared.ShowLastSeconds()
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
