-- The Definitions Of The Game As "knowledge.lua" Needs Them, Which The Bots Of A Team Read Only Once, And What Modifiers Make Of Them

local object = getfenv(0).object
local shared = object.knowledge.shared

local MakeSet = shared.MakeSet

-- What A Bot Has Read While It Had No Team Brain
local ownReadings = {}

-- Reading A Definition Takes As Long As Many Actions Of A Script, And In One Frame There Is Time For One Of Them
local stepsPerFrame = 30
local stepsPerDefinition = 30

-- The Events Of An Ability Or An Item That Come From Its Use Are Read One By One, And Those Which Nobody Has To Know Are Left Out Here
local ignoredEvents = MakeSet([[
    activatecost checkcost checktriggeredcost ondoubleactivate onabilityfinish onassist oncancel onchannelbreak ondisjointed ondropped onimpactinvalid onmapexit onorderdisjointed
    onownerrespawn onpickup onprecost onpremove onready onrelease onrespawn onsold ontoggleoff onupgrade
]])

-- Counts The Work That Is Done, And Goes On In The Next Frame If That Was Enough For This One And The Reading Is One That Nobody Waits For
local function Work(steps)
    shared.workDone = shared.workDone + steps

    if shared.workDone >= stepsPerFrame and shared.readingAhead ~= nil and coroutine.running() == shared.readingAhead then
        local current = shared.walk

        coroutine.yield()
        -- Something Else Can Have Been Read In The Meantime
        shared.walk = current
    end
end

local function GetReadings()
    -- Only The Team's Brain Has Readings Itself, Which Are Those Of Its Bots, And It Must Not Ask For Itself
    local readings = object.readings or (HoN.GetTeamBotBrain() or {}).readings or ownReadings

    -- No Definition Has This Name, So It Is Never Taken For A Unit's
    readings.knowledge = readings.knowledge or { definitions = {}, abilities = {}, wanted = {}, readingTime = 0 }

    return readings.knowledge
end

-- Returns A Definition Without Its Looks, With Its Events, Auras, And Modifiers Apart, Or FALSE
local function GetDefinition(typeName)
    local definitions = GetReadings().definitions
    local definition = definitions[typeName]

    if definition == nil then
        Work(stepsPerDefinition)

        local source = HoN.GetDefinition(typeName)

        definition = source ~= nil and { name = typeName, tag = source.name:lower(), attributes = source.attributes, events = {}, auras = {}, modifiers = {}, order = {} }
        definitions[typeName] = definition

        for _, child in ipairs(definition and source.children or {}) do
            local name = child.name:lower()

            if name == 'modifier' then
                table.insert(definition.modifiers, child)
            elseif name == 'aura' then
                table.insert(definition.auras, child)
            elseif name:sub(1, 2) == 'on' and not ignoredEvents[name] then
                if definition.events[name] == nil then
                    table.insert(definition.order, name)
                end

                definition.events[name] = child
            end
        end
    end

    return definition
end

-- Returns The Definition As It Is With The Modifiers That Hold, In The Order Of Their Priorities
-- An Attribute Is Only Replaced By One With A Higher Priority, And So Is An Aura By One Of The Same Name, While Of Two Scripts For The Same Event The Later One Counts
local function ApplyModifiers(definition, Holds)
    local holding = {}

    for index, modifier in ipairs(definition.modifiers) do
        if Holds(modifier) then
            table.insert(holding, { modifier = modifier, index = index, priority = math.floor(tonumber(modifier.attributes.modpriority) or 1) })
        end
    end

    if #holding == 0 then
        return definition
    end

    table.sort(holding, function(first, second)
        if first.priority ~= second.priority then
            return first.priority < second.priority
        end

        return first.index < second.index
    end)

    local changed = { name = definition.name, tag = definition.tag, attributes = {}, events = {}, auras = {}, order = {} }
    local priorities, auraPriorities = {}, {}

    for name, value in pairs(definition.attributes) do
        changed.attributes[name] = value
    end

    for _, name in ipairs(definition.order) do
        changed.events[name] = definition.events[name]
        table.insert(changed.order, name)
    end

    for _, aura in ipairs(definition.auras) do
        table.insert(changed.auras, aura)
    end

    for _, held in ipairs(holding) do
        for name, value in pairs(held.modifier.attributes) do
            if held.priority > (priorities[name] or definition.attributes[name] ~= nil and 0 or -1) then
                changed.attributes[name] = value
                priorities[name] = held.priority
            end
        end

        for _, child in ipairs(held.modifier.children) do
            local name = child.name:lower()

            if name == 'aura' then
                local auraName = child.attributes.name or ''
                local former = nil

                -- One Without A Name Never Takes The Place Of Another
                for index, aura in ipairs(auraName ~= '' and changed.auras or {}) do
                    former = aura.attributes.name == auraName and index or former
                end

                if former == nil or held.priority > (auraPriorities[auraName] or 0) then
                    table.remove(changed.auras, former or #changed.auras + 1)
                    table.insert(changed.auras, child)
                    auraPriorities[auraName] = held.priority
                end
            elseif name:sub(1, 2) == 'on' and not ignoredEvents[name] then
                if changed.events[name] == nil then
                    table.insert(changed.order, name)
                end

                changed.events[name] = child
            end
        end
    end

    return changed
end

shared.ApplyModifiers = ApplyModifiers
shared.GetDefinition = GetDefinition
shared.GetReadings = GetReadings
shared.Work = Work
