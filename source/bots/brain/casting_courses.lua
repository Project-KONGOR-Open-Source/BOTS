-- Where The Units Of A Fight Will Be, And How Likely Something Still Meets Them There

local object = getfenv(0).object
local shared = object.casting.shared

local stepLength = object.attack.stepLength

local abs, acos, asin, exp, huge, max, min, pi, sqrt = math.abs, math.acos, math.asin, math.exp, math.huge, math.max, math.min, math.pi, math.sqrt

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, heroes, alive = 0x01, 0x04, 0x20

local everywhere = Vector3.Create()

-- After These Times, In Milliseconds, About A Third Of Those Who Walk Have Not Turned Yet, And Of Those Who Stand Have Not Left
local walkingTime, standingTime = 450, 9000

-- Where Whoever Has Done Something Else Can Be: In A Circle Of This Size Around A Place This Far On Its Way, Both As Parts Of What It Could Have Walked
local strayingSize, strayingShift = 0.9, 0.3

-- How Long It Takes Somebody To Do Something About What It Sees, In Milliseconds
local reactionTime = 300

-- Whoever Moves Faster Than It Can Walk Is Pushed Or Jumps, Which Says Nothing About Where It Goes Next; The Little More Is For Rounding
local walkingTolerance = 1.1

-- How Long The Copy Of A Hero Lasts At Most, In Milliseconds; Whoever Is Left Of Several After That Is The Hero
local longestCopy = 75000

-- What Was Worked Out In This Step
local present = {}

-- Returns What Was Worked Out In This Step, Which Is Empty At Its Beginning
local function GetPresent()
    local time = HoN.GetGameTime()

    if present.time ~= time then
        present = { time = time, courses = {} }
    end

    return present
end

shared.GetPresent = GetPresent

-- Returns For How Long A Unit Can Still Not Walk, In Milliseconds, Of Which The States That The Game Shows Tell The End
local function GetRemainingHold(unit)
    local longest = 0

    for _, state in ipairs(unit:GetStates()) do
        local definition = shared.GetDefinition(state.name)
        local attributes = definition and definition.attributes or {}

        if ((attributes.stunned or '') .. (attributes.immobilized or '')):find('true') then
            longest = max(longest, state.remainingTime or 0)
        end
    end

    return longest
end

-- Returns How A Unit Is Expected To Go On: Where It Is, How Far It Walks In A Step, How Far It Could Walk In One, And From When On, As It Was Seen At "time"; "kind" Says What Tells So, And "isCreep" That It Is No Hero
function shared.GetCourse(unit)
    local courses, time = GetPresent().courses, present.time
    local course = courses[unit]

    if course ~= nil then
        return course
    end

    local position, stride, state = unit:GetPosition(), unit:GetMoveSpeed() * stepLength / 1000, unit:GetActionState()

    course = { x = position.x, y = position.y, stepX = 0, stepY = 0, stride = stride, time = time, freeTime = time, size = unit:GetBoundsRadius(), kind = 'stands', isCreep = not unit:IsHero(), prospects = {} }
    courses[unit] = course

    if unit:IsStunned() or unit:IsImmobilized() then
        course.kind, course.freeTime = 'held', time + GetRemainingHold(unit)
    elseif state == 'Attacking' then
        course.kind = 'swings'
    elseif state == 'Casting' or unit:IsChanneling() then
        course.kind = 'casts'
    elseif state == 'Moving' then
        local scene = object.forecast.GetScene()
        local actor = scene ~= nil and scene.byUnit[unit] or nil
        local walked = actor ~= nil and sqrt(actor.movementX * actor.movementX + actor.movementY * actor.movementY) or 0

        course.kind = 'walks'

        -- What It Has Walked Says More Than Where It Looks, Since A Unit Still Turns While It Is On Its Way
        if walked > 0 and walked <= stride * walkingTolerance then
            course.stepX, course.stepY = actor.movementX, actor.movementY
        else
            local heading = unit:GetHeading()

            course.stepX, course.stepY = heading.x * stride, heading.y * stride
        end
    end

    return course
end

-- Returns What Is Expected Of A Unit At A Time: Where It Is If It Goes On As It Does, How Likely It Does, And In Which Circle It Is Otherwise; Many Uses Of A Step Ask For The Same Times
local function Foresee(course, time)
    local prospects = course.prospects
    local prospect = prospects[time]

    if prospect ~= nil then
        return prospect
    end

    local steps, since = (time - course.time) / stepLength, time - max(course.time, course.freeTime)

    prospect = { x = course.x + course.stepX * steps, y = course.y + course.stepY * steps, straight = 1 }
    prospects[time] = prospect

    -- Creeps Go On As They Do
    if since > 0 and course.stride > 0 and not course.isCreep then
        prospect.straight = exp(-since / (course.kind == 'walks' and walkingTime or standingTime))
        prospect.strayX = course.x + (prospect.x - course.x) * strayingShift
        prospect.strayY = course.y + (prospect.y - course.y) * strayingShift
        prospect.straySize = course.stride * since / stepLength * strayingSize
    end

    return prospect
end

-- Returns Where A Unit Is Expected To Be At A Time
function shared.Expect(course, time)
    local prospect = Foresee(course, time)

    return prospect.x, prospect.y
end

-- Returns The Part Of A Circle That Lies In Another One, Whose Middle Is So Far Away; A Circle Without A Size Is A Place, Which Lies In It Or Not
function shared.GetShareInCircle(size, distance, reach)
    if distance >= reach + size then
        return 0
    elseif distance <= abs(reach - size) then
        return reach >= size and 1 or reach * reach / (size * size)
    end

    -- The Line Through Both Places Where The Circles Cross Parts What They Share Into A Piece Of Each
    local near = (distance * distance + size * size - reach * reach) / (2 * distance)
    local far, half = distance - near, sqrt(max(0, size * size - near * near))

    return (size * size * acos(max(-1, min(1, near / size))) + reach * reach * acos(max(-1, min(1, far / reach))) - distance * half) / (pi * size * size)
end

-- Returns The Part Of A Circle That Lies Between Two Edges, Of Which Each Is So Far From Its Middle, Or Below Zero If The Middle Is Beyond It
function shared.GetShareBetween(size, first, second)
    if first >= size and second >= size then
        return 1
    elseif first <= -size or second <= -size or size <= 0 then
        return 0
    end

    first, second = first >= size and 1 or first / size, second >= size and 1 or second / size

    return (asin(first) + first * sqrt(1 - first * first) + asin(second) + second * sqrt(1 - second * second)) / pi
end

local GetShareInCircle, GetShareBetween = shared.GetShareInCircle, shared.GetShareBetween

-- Returns The Part Of A Circle Around A Place That Is Met, By Another Circle Or, With A Direction, By A Line That Begins There
local function GetShare(placeX, placeY, size, x, y, reach, directionX, directionY, length)
    local deltaX, deltaY = placeX - x, placeY - y

    if directionX == nil then
        return GetShareInCircle(size, sqrt(deltaX * deltaX + deltaY * deltaY), reach)
    end

    local along, aside = deltaX * directionX + deltaY * directionY, abs(deltaX * directionY - deltaY * directionX)

    -- Most Are Far Away, Or Far From The Ends
    if aside >= reach + size then
        return 0
    elseif along >= size and length - along >= size then
        return GetShareBetween(size, reach - aside, reach + aside)
    end

    return GetShareBetween(size, reach - aside, reach + aside) * GetShareBetween(size, along, length - along)
end

-- Returns How Likely A Unit Is Met At A Time By What Reaches So Far From A Place, Or, With A Direction, From A Line That Begins There
-- Somebody Who Walks Turns Now And Then For Reasons Of Its Own, And After That, It Rather Comes Back Than Goes On; How Often It Is Met Then Was Measured On Bots On Their Lanes
-- Somebody Who Has Noticed What Comes Goes On For A Moment, And Can Be Anywhere That It Can Reach From There, So The Chance Is The Share Of That Which Is Covered; Nobody Turns Away From What It Has Not Noticed
function shared.GetChance(course, time, noticedTime, x, y, reach, directionX, directionY, length)
    local prospect = Foresee(course, time)
    local straight, chance = prospect.straight, GetShare(prospect.x, prospect.y, 0, x, y, reach, directionX, directionY, length)

    if straight < 1 then
        chance = straight * chance + (1 - straight) * GetShare(prospect.strayX, prospect.strayY, prospect.straySize, x, y, reach, directionX, directionY, length)
    end

    local leavingTime = noticedTime ~= nil and max(noticedTime + reactionTime, course.freeTime) or time

    if leavingTime < time and chance > 0 then
        local former = Foresee(course, leavingTime)

        chance = min(chance, GetShare(former.x, former.y, course.stride * (time - leavingTime) / stepLength, x, y, reach, directionX, directionY, length))
    end

    return chance
end

-- Returns How Far Heroes Of A Type See By Day Or At Night, Or 0 If Their Definition Does Not Say It
local function GetSightRange(typeName, isNight)
    local definition = shared.GetDefinition(typeName)
    local attributes = definition and definition.attributes or {}
    local text = isNight and attributes.sightrangenight or attributes.sightrangeday or ''

    return tonumber((text:match('^[^,]+'))) or 0
end

-- Returns Whether It Is Night, Which The Bot Tells By How Far Its Own Hero Sees
local function IsNight(user)
    local typeName, range = user:GetTypeName(), user:GetSightRange()

    return abs(range - GetSightRange(typeName, true)) < abs(range - GetSightRange(typeName, false))
end

-- Returns Whether The Enemies Whom The Bot Sees Would See The Hero At Its Place, And So What It Does There; The Scene Can Be A Step Old, So Some Of Them Can Have Gone Out Of Sight Since
function shared.IsWatched(user)
    local current = GetPresent()

    if current.isWatched ~= nil then
        return current.isWatched
    end

    local position, scene, isNight = user:GetPosition(), object.forecast.GetScene(), IsNight(user)

    current.isWatched = false

    for _, actor in ipairs(not user:IsStealth() and scene ~= nil and scene.actors or {}) do
        if actor.isInSight and not actor.isOwn then
            local range = GetSightRange(actor.typeName, isNight)
            local isNear = (actor.startX - position.x) ^ 2 + (actor.startY - position.y) ^ 2 <= range * range

            if isNear and HoN.WouldSee(Vector3.Create(actor.startX, actor.startY), range, { position })[1] then
                current.isWatched = true

                break
            end
        end
    end

    return current.isWatched
end

-- Returns What The Team Knows Of The Enemy That A Unit Looks Like
local function GetMemory(unit)
    local teamBrain = HoN.GetTeamBotBrain()

    return teamBrain ~= nil and unit:GetTeam() ~= object:GetTeam() and teamBrain.memory.GetEnemy(unit:GetTypeName()) or nil
end

function shared.IsKnownCopy(unit)
    local memory = GetMemory(unit)

    return memory ~= nil and memory.isCopy[unit] == true
end

-- Returns Whether A Unit That Is No Known Copy Can Still Be One, Because The Team Has Had To Guess, Or Sees Somebody Else Who Looks The Same
local function IsGuess(unit)
    local memory = GetMemory(unit)

    if memory == nil or memory.isKnown and memory.unit == unit then
        return memory == nil
    end

    for other, isCopy in pairs(memory.isCopy) do
        if other ~= unit and not isCopy then
            return true
        end
    end

    return memory.guessTime > 0 and HoN.GetGameTime() - memory.guessTime <= longestCopy
end

-- Returns The Heroes In Sight, Each With Its Side, Its Course, What It Is Protected From, Whether It Would Turn Away, And Whether The Team Only Guesses That It Is The Hero; Those That Are Known To Be Copies Come In A Second List
function shared.GetHeroes()
    local current = GetPresent()

    if current.heroes ~= nil then
        return current.heroes, current.copies
    end

    current.heroes, current.copies = {}, {}

    local ownHeroes = HoN.GetHeroes(object:GetTeam())

    for _, unit in pairs(HoN.GetUnitsInRadius(everywhere, huge, heroes + alive)) do
        local isOwn = unit:GetTeam() == object:GetTeam()
        local isCopy = isOwn and ownHeroes[unit:GetUniqueID()] == nil or shared.IsKnownCopy(unit)

        if unit:GetPosition() ~= nil then
            table.insert(isCopy and current.copies or current.heroes, {
                unit = unit,
                typeName = unit:GetTypeName(),
                isOwn = isOwn,
                course = shared.GetCourse(unit),
                canTurnAway = not isOwn,
                isInvulnerable = unit:IsInvulnerable(),
                isMagicImmune = unit:IsMagicImmune(),
                isPhysicalImmune = unit:IsPhysicalImmune(),
                isGuess = not isOwn and not isCopy and IsGuess(unit)
            })
        end
    end

    return current.heroes, current.copies
end

-- Returns Who Else In Sight Can Stand In The Way Of A Shot: The Copies Of Heroes, And, Unless It Is For Heroes Alone, Creeps And Other Units
function shared.GetOthers(position, radius, isForHeroesOnly)
    local _, copies = shared.GetHeroes()
    local others = { unpack(copies) }

    for _, unit in pairs(isForHeroesOnly and {} or HoN.GetUnitsInRadius(position, radius, units + alive)) do
        if not unit:IsHero() and unit:GetPosition() ~= nil then
            table.insert(others, { unit = unit, isOwn = unit:GetTeam() == object:GetTeam(), course = shared.GetCourse(unit) })
        end
    end

    return others
end
