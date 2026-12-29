-- The Kinds Of Wards That The Shops Sell, Found By What They Do, And Those Of The Team That Stand At The Moment

-- This File Belongs To "vision.lua", Whose Head Tells What The Rest Of The Brain May Ask
-- "ReadKinds" Reads The Kinds, "GetKind" Returns One Of Them, "Update" Looks Which Wards Stand, And "GetStanding" Returns Them

local object = getfenv(0).object

local wards = {}

object.vision.wards = wards

local huge, min = math.huge, math.min

-- What "HoN.GetUnitsInRadius" Is Asked For
local gadgets, alive = 0x10, 0x20

local everywhere = Vector3.Create()

-- What Somebody Does Before The Walk To The Place Of A Ward, Such As Getting The Next One, In Milliseconds
local preparingDuration = 10000

-- The Wards By What They Are For, And Again By The Names Of Their Units
local kinds, kindsByUnit = {}, {}

-- The Wards Of The Team That Stand, By Their Unique IDs
local standing = {}

-- Returns The First Number In An Attribute, Which Can Have One For Each Level
local function GetNumber(attributes, name)
    return tonumber((attributes[name] or ''):match('^%s*(-?[%d.]+)')) or 0
end

-- Returns The Name Of The Unit That Something In A Definition Puts On The Map, Or Nothing If It Puts None There
local function FindSummoned(node)
    if node.name:lower() == 'spawnunit' then
        return node.attributes.name
    end

    for _, child in ipairs(node.children) do
        local unitName = FindSummoned(child)

        if unitName ~= nil then
            return unitName
        end
    end
end

-- Returns What An Item Is As A Ward, Or Nothing If It Is None: A Ward Is Put At A Position, Stays There For Some Time, And Sees
local function ReadWard(itemName)
    local item = HoN.GetDefinition(itemName)

    if item == nil or not (item.attributes.actiontype or ''):find('target_position', 1, true) then
        return nil
    end

    local unitName = FindSummoned(item)
    local unit = unitName ~= nil and HoN.GetDefinition(unitName) or nil

    if unit == nil or unit.attributes.ismobile ~= 'false' then
        return nil
    end

    local attributes = unit.attributes

    local ward = {
        itemName = itemName,
        unitName = unitName,
        -- A Ward Stands By Day And By Night
        sightRange = min(GetNumber(attributes, 'sightrangeday'), GetNumber(attributes, 'sightrangenight')),
        -- What Exactly It Reveals, Only The Game Knows By The Name Of The "revealtype"
        revealRange = (attributes.revealtype or '') ~= '' and GetNumber(attributes, 'revealrange') or 0,
        lifetime = GetNumber(attributes, 'lifetime'),
        castRange = GetNumber(item.attributes, 'range'),
        -- What Somebody Gets Who Kills It
        bounty = (GetNumber(attributes, 'goldbountymin') + GetNumber(attributes, 'goldbountymax')) / 2,
        -- The Game Looks Whether The Square Around A Unit Reaches Into A Camp, And Not The Circle
        reach = GetNumber(attributes, 'boundsradius') * math.sqrt(2)
    }

    return ward.lifetime > 0 and ward.sightRange > 0 and ward or nil
end

-- Reads What The Shops Sell, One Item After Another; "Work" Is Told How Many Microseconds Each Step Takes, And Lets The Match Go On In Between
function wards.ReadKinds(Work)
    local itemNames, isKnown, found = {}, {}, {}

    for _, shop in ipairs(HoN.GetShops()) do
        for itemName in pairs(shop.items) do
            if not isKnown[itemName] then
                isKnown[itemName] = true
                table.insert(itemNames, itemName)
            end
        end
    end

    -- Of Two That Are As Good, All Bots Take The Same
    table.sort(itemNames)

    for _, itemName in ipairs(itemNames) do
        local ward = ReadWard(itemName)

        if ward ~= nil then
            local kind = ward.revealRange > 0 and 'revelation' or 'sight'
            local range = kind == 'sight' and 'sightRange' or 'revealRange'

            kindsByUnit[ward.unitName] = ward

            if found[kind] == nil or ward[range] > found[kind][range] then
                found[kind] = ward
            end
        end

        Work(400)
    end

    -- Nobody Shall Take One For The Best As Long As A Better One Could Follow
    kinds = found
end

-- Returns The Best Ward For "sight" Or For "revelation" That The Shops Sell, Or Nothing If There Is None, Or If Nobody Has Read Them Yet
function wards.GetKind(kind)
    return kinds[kind]
end

-- Returns How Long The Slowest Hero That Can Walk At The Moment Needs For A Way, With What There Is To Do Before
local function GetWalkingTime(length)
    local slowest = huge

    for _, hero in pairs(HoN.GetHeroes(object:GetTeam())) do
        local speed = hero:GetMoveSpeed() or 0

        slowest = speed > 0 and min(slowest, speed) or slowest
    end

    return preparingDuration + length / slowest * 1000
end

-- Looks Which Wards Of The Team Stand, And Returns TRUE If Others Are Needed Than Before; "home" Is Where Somebody Would Set Out With The Next One
-- The Game Tells Nobody How Long A Ward Has Still To Stand, So One That Was There Before The Script Was Read Counts As New
function wards.Update(home)
    local time = HoN.GetGameTime()
    local present = HoN.GetUnitsInRadius(everywhere, huge, gadgets + alive)
    local hasChanged = false

    for uniqueID, unit in pairs(present) do
        local ward = kindsByUnit[unit:GetTypeName()]

        if ward ~= nil and standing[uniqueID] == nil and unit:GetTeam() == object:GetTeam() then
            local position = unit:GetPosition()

            standing[uniqueID] = {
                ward = ward,
                position = position,
                endTime = time + ward.lifetime,
                distance = HoN.GetPathLength(home, position) or Vector3.Distance2D(home, position),
                isNeeded = true
            }

            hasChanged = true
        end
    end

    for uniqueID, placed in pairs(standing) do
        if present[uniqueID] == nil then
            hasChanged = hasChanged or placed.isNeeded
            standing[uniqueID] = nil
        elseif placed.isNeeded and time >= placed.endTime - min(placed.ward.lifetime, GetWalkingTime(placed.distance)) then
            placed.isNeeded = false
            hasChanged = true
        end
    end

    return hasChanged
end

-- Returns The Wards Of The Team That Stand By Their Unique IDs, Each With Its "ward", Its "position", Its "endTime", And "isNeeded", Which Is FALSE Once Somebody Has To Set Out With The Next One
function wards.GetStanding()
    return standing
end
