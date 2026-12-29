-- The Ways To Use Something: Which Units And Places To Try, And What A Use There Looks Like

local object = getfenv(0).object

local attack, shared = object.attack, object.casting.shared
local stepLength, cornerDistance = attack.stepLength, attack.cornerDistance
local Expect, FindMet = shared.Expect, shared.FindMet

local huge, max, min, sqrt = math.huge, math.max, math.min, math.sqrt
local insert = table.insert

-- How Often An Aim Is Worked Out Again, Because What Flies Farther Needs Longer
local aimingRounds = 2

-- Two Places That Are No Farther Apart Than This Are The Same, And So Far Inside Its Bounds A Place Has To Be, In Game Units
local tolerance = 1

-- Two Chances That Differ By No More Than This Are The Same
local equalChance = 0.01

-- How Far Behind The Last Hero A Line Ends, In Game Units
local lineMargin = 100

-- Which Parts Of The Range Are Tried For The Way Home When The Way Counts, Which Is Often Longer Than The Straight Line
local homeParts = { 1, 0.9, 0.8, 0.7, 0.6, 0.5 }

-----------------------------------------------------------------------------
-- Uses Of One Shape
-----------------------------------------------------------------------------

-- Returns The Shape Of A Use That Is Aimed At A Place, Which Says When It Takes Effect, And Where It Goes From There; Without A Place, It Goes Where The Hero Looks
local function MakeShape(context, aimX, aimY)
    local now, turningSteps = HoN.GetGameTime(), 0
    local directionX, directionY, length = 0, 0, 0

    if aimX ~= nil then
        directionX, directionY = aimX - context.x, aimY - context.y
        length = sqrt(directionX * directionX + directionY * directionY)

        if context.turns and length > 0 then
            turningSteps = context.CountTurningSteps(aimX, aimY)
        end
    end

    if length > 0 then
        directionX, directionY = directionX / length, directionY / length
    else
        local heading = context.user:GetHeading()

        directionX, directionY = heading.x, heading.y
    end

    -- Some Things Always Go So Far From The Edge Of The Hero, And Others Work So Far Ahead Of Its Middle
    if context.forcedRange > 0 or aimX == nil then
        length = context.forcedRange > 0 and context.forcedRange + context.userSize * cornerDistance or context.range
        aimX, aimY = context.x + directionX * length, context.y + directionY * length
    end

    local time = now + (turningSteps + context.castSteps) * stepLength

    return {
        context = context,
        x = context.x,
        y = context.y,
        aimX = aimX,
        aimY = aimY,
        directionX = directionX,
        directionY = directionY,
        time = time,
        -- A Hero That Turns Does Not Show Yet What It Is About To Do
        noticedTime = context.isNoticed and now + turningSteps * stepLength or time,
        targetChance = 1
    }
end

-- Adds A Use Of This Shape To Those That Were Found
local function AddUse(context, uses, shape, use)
    use.shape = shape
    use.met, use.count, use.metPeople = FindMet(context, shape)
    insert(uses, use)
end

-- Returns Where A Unit Will Be When Something Gets There That Is Aimed At It; Whoever Has Gone Out Of Sight Is Expected To Have Gone On
local function Lead(context, person)
    local place = context.places[person]

    if place ~= nil then
        return place.x, place.y
    end

    local x, y = context.x, context.y

    if not person.isUser then
        local unit, course = person.unit, person.course

        if unit:IsValid() and unit:GetPosition() ~= nil then
            course = shared.GetCourse(unit)
        end

        x, y = course.x, course.y

        local group = context.mainGroup

        for _ = 1, course.kind == 'walks' and aimingRounds or 0 do
            local flightTime = group.speed ~= nil and sqrt((x - context.x) ^ 2 + (y - context.y) ^ 2) / group.speed * 1000 or 0

            x, y = Expect(course, MakeShape(context, x, y).time + group.delay + flightTime)
        end
    end

    context.places[person] = { x = x, y = y }

    return x, y
end

-- Returns The Nearest Place To This One At Which The Hero Can Use The Ability From Where It Stands
function shared.PullIntoRange(context, x, y)
    local deltaX, deltaY = x - context.x, y - context.y
    local distance = sqrt(deltaX * deltaX + deltaY * deltaY)
    local lowest = context.minimumRange > 0 and context.minimumRange + tolerance or 0
    local wanted = max(lowest, min(context.range, distance))

    if distance == wanted then
        return x, y
    elseif distance < tolerance then
        local heading = context.user:GetHeading()

        return context.x + heading.x * wanted, context.y + heading.y * wanted
    end

    return context.x + deltaX * wanted / distance, context.y + deltaY * wanted / distance
end

-- Returns How Much Too Far Away A Place Or A Unit Of A Size Is For The Hero To Use The Ability From Where It Is Now, Or Below Zero If It Is Not; For Some Abilities, The Way Counts That It Would Have To Walk
function shared.GetWayOutOfRange(context, place, size)
    local position = context.user:GetPosition()
    local distance = Vector3.Distance2D(position, place)

    if context.countsWay then
        distance = HoN.GetPathLength(position, place) or huge
    end

    return distance - context.range - (context.userSize + (size or 0)) * cornerDistance
end

-- Returns Whether The Match Server Takes An Order At A Place In Range
function shared.CanAimAt(context, x, y)
    local position = Vector3.Create(x, y)

    return HoN.GetGroundHeight(position) ~= nil and (not context.needsSight or HoN.CanSeePosition(position)) and (not context.countsWay or shared.GetWayOutOfRange(context, position) <= 0)
end

-----------------------------------------------------------------------------
-- Where To Aim
-----------------------------------------------------------------------------

-- Each Of These Returns A Place For Some Heroes, From Where They Will Be

local function GetPlaceItself(_, place)
    return place.x, place.y
end

local function GetMiddle(_, first, second)
    return (first.x + second.x) / 2, (first.y + second.y) / 2
end

-- Returns The Centre Of The Circle Through Three Places, Or Nothing If The Smallest Circle Around Two Of Them Has The Third In It As Well
local function GetCentre(_, first, second, third)
    local ax, ay, bx, by = second.x - first.x, second.y - first.y, third.x - first.x, third.y - first.y
    local a, b, c = ax * ax + ay * ay, bx * bx + by * by, (bx - ax) ^ 2 + (by - ay) ^ 2
    local cross = 2 * (ax * by - ay * bx)

    if a + b <= c or a + c <= b or b + c <= a or cross == 0 then
        return nil
    end

    return first.x + (by * a - ay * b) / cross, first.y + (ax * b - bx * a) / cross
end

-- Returns A Place Behind Two Others As Seen From The Hero, So That Both Are Equally Far From The Line To It, Or Nothing If They Are Not On The Same Side Of The Hero
local function GetPlaceBehind(context, first, second)
    local firstX, firstY, secondX, secondY = first.x - context.x, first.y - context.y, second.x - context.x, second.y - context.y
    local farthest = sqrt(max(firstX * firstX + firstY * firstY, secondX * secondX + secondY * secondY))
    local directionX, directionY = firstX + secondX, firstY + secondY
    local length = sqrt(directionX * directionX + directionY * directionY)

    if firstX * secondX + firstY * secondY <= 0 or length == 0 then
        return nil
    end

    return context.x + directionX / length * farthest, context.y + directionY / length * farthest
end

-- Returns Whether A Use Meets Nobody But The Hero Itself
function shared.MeetsNobodyElse(use)
    return #use.met == 0 or #use.met == 1 and use.met[1].person.isUser == true
end

-- Adds A Use At A Place That Is Worked Out From Where Some Heroes Will Be, In The Same Way Again When The Order Is Given
local function AddAim(context, uses, people, FindPlace)
    local function Aim(present)
        local places = {}

        for index, person in ipairs(people) do
            local x, y = Lead(present, person)

            places[index] = { x = x, y = y }
        end

        local x, y = FindPlace(present, unpack(places))

        if x == nil then
            return nil
        end

        x, y = shared.PullIntoRange(present, x, y)

        if shared.CanAimAt(present, x, y) then
            return x, y
        end

        -- Where Nobody Sees Yet, The Place At Which Somebody Was Seen Has To Do
        x, y = shared.PullIntoRange(present, people[1].course.x, people[1].course.y)

        if shared.CanAimAt(present, x, y) then
            return x, y
        end
    end

    local x, y = Aim(context)

    if x == nil then
        return
    end

    AddUse(context, uses, MakeShape(context, x, y), { way = 'position', position = Vector3.Create(x, y), people = people, Aim = Aim })

    -- Out Of Reach, Only A Hero That Moves Itself Gets Anything Out Of It
    if not context.plan.moves and shared.MeetsNobodyElse(uses[#uses]) then
        local wantedX, wantedY = Lead(context, people[1])

        if (wantedX - x) ^ 2 + (wantedY - y) ^ 2 > tolerance then
            uses[#uses] = nil
        end
    end
end

-- Returns Whether One Of The Uses Meets All Of Some Heroes As Likely As The Use That Is Aimed At Each Of Them Alone, So That There Is No Better Place For Them
local function AreMetTogether(uses, alone, ...)
    for _, use in ipairs(uses) do
        local areMet = true

        for index = 1, select('#', ...) do
            local person = select(index, ...)
            local one = use.metPeople[person]

            areMet = areMet and one ~= nil and one.balance + equalChance >= (alone[person] or 0)
        end

        if areMet then
            return true
        end
    end

    return false
end

-- Tries All Places That Can Be The Best, Which For A Circle Are Those In The Middle Of One, Two, Or Three Heroes, And For A Line Those Behind One Or Two
local function FindAims(context, uses)
    local people, isLine = context.wanted, context.mainGroup.on == 'line'
    local radius = context.mainGroup.radius or 0
    local count = radius > 0 and #people or 0

    local function CanBeMetTogether(first, second)
        return isLine or (first.course.x - second.course.x) ^ 2 + (first.course.y - second.course.y) ^ 2 <= (2 * radius + first.course.size + second.course.size) ^ 2
    end

    -- How Likely Each Is Met By What Is Aimed At It Alone
    local alone = {}

    for _, person in ipairs(people) do
        local number = #uses

        AddAim(context, uses, { person }, GetPlaceItself)

        local one = #uses > number and uses[#uses].metPeople[person] or nil

        alone[person] = one ~= nil and one.balance or 0
    end

    for first = 1, count do
        for second = first + 1, count do
            if CanBeMetTogether(people[first], people[second]) then
                -- A Line Through Two Often Meets A Third
                if isLine or not AreMetTogether(uses, alone, people[first], people[second]) then
                    AddAim(context, uses, { people[first], people[second] }, isLine and GetPlaceBehind or GetMiddle)
                end

                for third = second + 1, isLine and 0 or count do
                    if CanBeMetTogether(people[first], people[third]) and CanBeMetTogether(people[second], people[third]) and not AreMetTogether(uses, alone, people[first], people[second], people[third]) then
                        AddAim(context, uses, { people[first], people[second], people[third] }, GetCentre)
                    end
                end
            end
        end
    end
end

-----------------------------------------------------------------------------
-- The Ways To Use Something
-----------------------------------------------------------------------------

-- Returns Whether The Ability Can Be Used On A Hero From Where The User Stands
local function CanTarget(context, person)
    local scheme, course = context.scheme, person.course

    if person.isUser then
        return scheme == nil or scheme.self
    elseif scheme ~= nil and not (person.isOwn and scheme.ally or not person.isOwn and scheme.enemy) or shared.IsProtected(context, person.isInvulnerable, person.isMagicImmune, person.isPhysicalImmune) then
        return false
    end

    return sqrt((course.x - context.x) ^ 2 + (course.y - context.y) ^ 2) <= context.range + (context.userSize + course.size) * cornerDistance
end

-- Returns The Shape Of A Use On A Hero, Which Can Walk Out Of Range Until The Use Takes Effect
local function MakeShapeOnUnit(context, person)
    local course = person.course
    local shape = MakeShape(context, course.x, course.y)
    local x, y = Expect(course, shape.time)

    if not person.isUser then
        shape.targetChance = shared.GetChance(course, shape.time, nil, context.x, context.y, context.range + context.rangeBuffer + (context.userSize + course.size) * cornerDistance)
    end

    if context.forcedRange <= 0 then
        shape.aimX, shape.aimY = x, y
    end

    shape.target = person

    return shape
end

shared.finders = {}

local finders = shared.finders

function finders.self(context, uses)
    AddUse(context, uses, MakeShape(context), { way = 'self' })
end

function finders.toggle(context, uses)
    if context.ability:IsAutoCasting() then
        insert(uses, { way = 'toggle', isOff = true, shape = MakeShape(context), met = {}, count = 0 })
    else
        AddUse(context, uses, MakeShape(context), { way = 'toggle' })
    end
end

function finders.unit(context, uses)
    for _, person in ipairs(context.people) do
        if CanTarget(context, person) then
            AddUse(context, uses, MakeShapeOnUnit(context, person), { way = 'unit', target = person.unit, people = { person } })
        end
    end
end

-- Sends The Target Towards Each Of The Others, Or Straight Away
function finders.unitAndLine(context, uses)
    for _, person in ipairs(context.people) do
        for _, other in ipairs(CanTarget(context, person) and context.people or {}) do
            -- Returns The Direction, And How Far The Other One Is
            local function Aim(present)
                local course = shared.GetCourse(person.unit)
                local deltaX, deltaY = course.x - present.x, course.y - present.y

                if other ~= person then
                    local isInSight = other.unit:IsValid() and other.unit:GetPosition() ~= nil
                    local place = isInSight and shared.GetCourse(other.unit) or other.course

                    deltaX, deltaY = place.x - course.x, place.y - course.y
                end

                local length = sqrt(deltaX * deltaX + deltaY * deltaY)

                if length > 0 then
                    return deltaX / length, deltaY / length, length
                end
            end

            local directionX, directionY, length = Aim(context)

            if directionX ~= nil then
                local shape = MakeShapeOnUnit(context, person)

                shape.x, shape.y = shape.aimX, shape.aimY
                shape.directionX, shape.directionY = directionX, directionY
                shape.endX, shape.endY = shape.aimX + directionX * length, shape.aimY + directionY * length
                AddUse(context, uses, shape, { way = 'unitAndLine', target = person.unit, people = { person }, direction = Vector3.Create(directionX, directionY), Aim = Aim })
            end
        end
    end
end

function finders.position(context, uses)
    -- What Only Goes To Buildings Has Nothing To Do With Where The Heroes Are
    local isForBuildings = context.plan.moves and context.isForNoHero

    if not isForBuildings then
        FindAims(context, uses)
    end

    -- Whatever Moves The Hero Can Also Bring It Away
    local well = context.plan.moves and object.health.GetWell()

    if well then
        local function Aim(present)
            local farthestX, farthestY = shared.PullIntoRange(present, well.position.x, well.position.y)

            for _, part in ipairs(present.countsWay and homeParts or { 1 }) do
                local x, y = present.x + (farthestX - present.x) * part, present.y + (farthestY - present.y) * part

                if shared.CanAimAt(present, x, y) then
                    return x, y
                end
            end
        end

        local x, y = Aim(context)

        if x ~= nil and (isForBuildings or HoN.IsWalkable(Vector3.Create(x, y))) then
            AddUse(context, uses, MakeShape(context, x, y), { way = 'position', position = Vector3.Create(x, y), people = {}, Aim = Aim, isWayHome = true })
        end
    end
end

-- Lays A Line That Begins At One Hero Through Another, Or Straight Away From The User If There Is Only One
function finders.line(context, uses)
    for _, first in ipairs(context.wanted) do
        for _, second in ipairs(context.wanted) do
            local function Aim(present)
                local x, y = Lead(present, first)
                local endX, endY = 2 * x - present.x, 2 * y - present.y

                x, y = shared.PullIntoRange(present, x, y)

                if second ~= first then
                    endX, endY = Lead(present, second)
                end

                local deltaX, deltaY = endX - x, endY - y
                local length = max(tolerance, sqrt(deltaX * deltaX + deltaY * deltaY))

                if shared.CanAimAt(present, x, y) then
                    return x, y, deltaX / length, deltaY / length, length + lineMargin
                end
            end

            local x, y, directionX, directionY, length = Aim(context)

            if x ~= nil then
                local shape = MakeShape(context, x, y)

                shape.directionX, shape.directionY = directionX, directionY
                shape.endX, shape.endY = x + directionX * length, y + directionY * length
                AddUse(context, uses, shape, { way = 'line', position = Vector3.Create(x, y), direction = Vector3.Create(directionX, directionY), people = { first, second }, Aim = Aim })
            end
        end
    end
end
