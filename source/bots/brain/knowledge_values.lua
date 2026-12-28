-- The Values That "knowledge.lua" Works With: A Number For Each Level, And What A Match Adds To It

local object = getfenv(0).object
local shared = object.knowledge.shared

local function MakeSet(text)
    local set = {}

    for word in text:gmatch('%S+') do
        set[word] = true
    end

    return set
end

local function Copy(source, changes)
    local copy = {}

    for name, value in pairs(source) do
        copy[name] = value
    end

    for name, value in pairs(changes) do
        copy[name] = value
    end

    return copy
end

-- A Value Has Its Known Part For Each Level, And For Each Value Of The Match That Counts Too, The Factors For Each Level, Or FALSE If It Counts In Another Way
-- "isPerSecond" Marks A Value Which Counts Again In Each Step By The Length Of The Step, And "assumed" Is What A Condition May Expect Of An Unknown One

local function MakeList(number)
    local list = {}

    for level = 1, shared.walk.levels do
        list[level] = number
    end

    return list
end

local function MakeValue(number)
    return { known = MakeList(number) }
end

local function MakeUnknown(name)
    return { known = MakeList(0), unknown = { [name] = MakeList(1) } }
end

local calculations = {
    add = function(first, second) return first + second end,
    sub = function(first, second) return first - second end,
    mult = function(first, second) return first * second end,
    div = function(first, second) return second ~= 0 and first / second or 0 end,
    min = math.min,
    max = math.max,
    pow = function(first, second) return first ^ second end,
    mod = function(first, second) return second ~= 0 and first % second or 0 end,
    set = function(_, second) return second end,
    sqrt = function(first) return math.sqrt(math.max(first, 0)) end,
    log = function(first) return first > 0 and math.log(first) or 0 end,
    floor = math.floor,
    ceil = math.ceil,
    round = function(first) return math.floor(first + 0.5) end
}

local function CalculateLists(Calculate, first, second)
    local list = {}

    for level = 1, shared.walk.levels do
        list[level] = Calculate(first[level], second[level])
    end

    return list
end

local function Calculate(operation, first, second)
    local operate = calculations[operation]

    if operate == nil then
        return first
    end

    local result = { known = CalculateLists(operate, first.known, second.known), isPerSecond = first.isPerSecond or second.isPerSecond }

    if (first.assumed ~= nil or second.assumed ~= nil) and not first.isAtMost and not second.isAtMost then
        result.assumed = CalculateLists(operate, first.assumed or first.known, second.assumed or second.known)
    end

    if first.unknown == nil and second.unknown == nil then
        return result
    end

    result.unknown = {}

    if operation == 'add' or operation == 'sub' then
        for name, factors in pairs(first.unknown or {}) do
            result.unknown[name] = factors
        end

        for name, factors in pairs(second.unknown or {}) do
            local former = result.unknown[name]

            if former == nil then
                result.unknown[name] = factors and CalculateLists(operate, MakeList(0), factors)
            else
                result.unknown[name] = former and factors and CalculateLists(operate, former, factors)
            end
        end
    elseif second.unknown == nil and (operation == 'mult' or operation == 'div') or first.unknown == nil and operation == 'mult' then
        local scaled, scale = first, second.known

        if first.unknown == nil then
            scaled, scale = second, first.known
        end

        for name, factors in pairs(scaled.unknown) do
            result.unknown[name] = factors and CalculateLists(operate, factors, scale)
        end
    else
        result.known = operation == 'mult' and result.known or MakeList(0)

        for _, value in ipairs({ first, second }) do
            for name in pairs(value.unknown or {}) do
                result.unknown[name] = false
            end
        end
    end

    return result
end

local function IsZero(value)
    if value.unknown ~= nil then
        return false
    end

    for level = 1, shared.walk.levels do
        if value.known[level] ~= 0 then
            return false
        end
    end

    return true
end

-- The Values Of A Match Are Never Below Zero Themselves
local function IsBelowZero(value)
    local lists = { value.known }
    local isBelow = false

    for _, factors in pairs(value.unknown or {}) do
        if not factors then
            return false
        end

        table.insert(lists, factors)
    end

    for _, list in ipairs(lists) do
        for level = 1, shared.walk.levels do
            if list[level] > 0 then
                return false
            end

            isBelow = isBelow or list[level] < 0
        end
    end

    return isBelow
end

local function IsAlike(first, second)
    if type(first) ~= 'table' or type(second) ~= 'table' then
        return first == second
    end

    for name, value in pairs(first) do
        if not IsAlike(value, second[name]) then
            return false
        end
    end

    for name in pairs(second) do
        if first[name] == nil then
            return false
        end
    end

    return true
end

local function IsSame(first, second)
    for level = 1, shared.walk.levels do
        if first.known[level] ~= second.known[level] then
            return false
        end
    end

    return first.unknown == nil and second.unknown == nil and first.isPerSecond == second.isPerSecond
end

-- Splits A Text That Has A Part For Each Level
local function Split(text)
    local parts = {}

    for part in text:gmatch('[^,]+') do
        table.insert(parts, part:match('^%s*(.-)%s*$'))
    end

    return parts
end

-- Returns The Part Of A Text That Counts At Each Level, Where The Last One Is Also That Of All Higher Levels, And There Is None At Level Zero
local function ReadTexts(text, levels)
    local parts = Split(text or '')
    local texts = {}

    for level = 1, shared.walk.levels do
        texts[level] = levels[level] >= 1 and parts[math.min(levels[level], #parts)] or ''
    end

    return texts
end

-- Returns The Value Of An Attribute That Can Only Have Numbers, Or Nothing If It Is Not There
local function ReadNumbers(text, levels)
    if text == nil or text == '' then
        return nil
    end

    local numbers = ReadTexts(text, levels)

    for level = 1, shared.walk.levels do
        numbers[level] = tonumber(numbers[level]) or 0
    end

    return { known = numbers }
end

-- Returns The Same, But Nothing If It Is Zero
local function ReadOrNothing(text, levels)
    local value = ReadNumbers(text, levels)

    return value ~= nil and not IsZero(value) and value or nil
end

shared.Calculate = Calculate
shared.CalculateLists = CalculateLists
shared.Copy = Copy
shared.IsAlike = IsAlike
shared.IsBelowZero = IsBelowZero
shared.IsSame = IsSame
shared.IsZero = IsZero
shared.MakeList = MakeList
shared.MakeSet = MakeSet
shared.MakeUnknown = MakeUnknown
shared.MakeValue = MakeValue
shared.ReadNumbers = ReadNumbers
shared.ReadOrNothing = ReadOrNothing
shared.ReadTexts = ReadTexts
shared.Split = Split
