-- Where The Units Of A Fight Will Be, And How Likely Something Still Meets Them There

local object = getfenv(0).object
local shared = object.casting.shared

local stepLength = object.attack.stepLength

local abs, asin, exp, huge, max, min, pi, sqrt = math.abs, math.asin, math.exp, math.huge, math.max, math.min, math.pi, math.sqrt

-- What "HoN.GetUnitsInRadius" Is Asked For
local units, heroes, alive = 0x01, 0x04, 0x20

local everywhere = Vector3.Create()

-- After This Time, In Milliseconds, About A Third Of Those Who Walk Have Not Turned Yet
local straightTime = 500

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

-- Returns How A Unit Is Expected To Go On: Where It Is, How Far It Walks In A Step, How Far It Could Walk In One, And From When On, As It Was Seen At "time"; "kind" Says What Tells So
function shared.GetCourse(unit)
    local courses, time = GetPresent().courses, present.time
    local course = courses[unit]

    if course ~= nil then
        return course
    end

    local position, stride, state = unit:GetPosition(), unit:GetMoveSpeed() * stepLength / 1000, unit:GetActionState()

    course = { x = position.x, y = position.y, stepX = 0, stepY = 0, stride = stride, time = time, freeTime = time, size = unit:GetBoundsRadius(), kind = 'stands' }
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

-- Returns Where A Unit Is Expected To Be At A Time
function shared.Expect(course, time)
    local steps = (time - course.time) / stepLength

    return course.x + course.stepX * steps, course.y + course.stepY * steps
end

-- Returns How Likely A Unit Is Still No Farther Than "margin" From Where It Is Expected At This Time, Or From A Line Through That Place
-- Somebody Who Walks Turns Now And Then For Reasons Of Its Own, And After That, It Rather Comes Back Than Goes On; How Often It Is Met Then Was Measured On Bots On Their Lanes; Who Stands Hardly Ever Leaves
-- Somebody Who Has Noticed What Comes Can Be Anywhere That It Can Reach Until Then, So The Chance Is The Share Of That Which Is Covered, By A Strip Across It Or By A Circle; Nobody Turns Away From What It Has Not Noticed
function shared.GetChance(course, margin, time, noticedTime, isStrip)
    if margin <= 0 then
        return 0
    end

    local chance = 1

    if course.kind == 'walks' and time > course.time then
        local straight = exp((course.time - time) / straightTime)
        local share = min(1, margin / max(1, course.stride * (time - course.time) / stepLength))

        chance = straight + (1 - straight) * (isStrip and share or share ^ 3)
    end

    if noticedTime ~= nil then
        local way = course.stride * (time - max(noticedTime + reactionTime, course.freeTime)) / stepLength

        if way > margin then
            local share = margin / way

            chance = min(chance, isStrip and 2 / pi * (asin(share) + share * sqrt(1 - share * share)) or share * share)
        end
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

-- Returns Whether The Enemies Whom The Bot Sees Would See The Hero At Its Place, And So What It Does There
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

            if isNear and HoN.WouldSee(actor.unit:GetPosition(), range, { position })[1] then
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

-- Returns The Heroes In Sight, Each With Its Side, Its Course, What It Is Protected From, And Whether The Team Only Guesses That It Is The Hero, Without Those That Are Known To Be Copies
function shared.GetHeroes()
    local current = GetPresent()

    if current.heroes ~= nil then
        return current.heroes
    end

    current.heroes = {}

    local ownHeroes = HoN.GetHeroes(object:GetTeam())

    for _, unit in pairs(HoN.GetUnitsInRadius(everywhere, huge, heroes + alive)) do
        local isOwn = unit:GetTeam() == object:GetTeam()
        local isCopy = isOwn and ownHeroes[unit:GetUniqueID()] == nil or shared.IsKnownCopy(unit)

        if not isCopy and unit:GetPosition() ~= nil then
            table.insert(current.heroes, {
                unit = unit,
                isOwn = isOwn,
                course = shared.GetCourse(unit),
                isInvulnerable = unit:IsInvulnerable(),
                isMagicImmune = unit:IsMagicImmune(),
                isPhysicalImmune = unit:IsPhysicalImmune(),
                isGuess = not isOwn and IsGuess(unit)
            })
        end
    end

    return current.heroes
end

-- Returns The Creeps And Other Units In Sight That Are No Heroes, Who Can Stand In The Way Of A Shot
function shared.GetOthers(position, radius)
    local others = {}

    for _, unit in pairs(HoN.GetUnitsInRadius(position, radius, units + alive)) do
        if not unit:IsHero() and unit:GetPosition() ~= nil then
            table.insert(others, { unit = unit, isOwn = unit:GetTeam() == object:GetTeam(), course = shared.GetCourse(unit) })
        end
    end

    return others
end
