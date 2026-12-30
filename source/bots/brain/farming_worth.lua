-- What It Is Worth That The Hero Takes A Creep, Which Is What Becomes Of The Creep With Its Hit Less What Becomes Of It Without; What The Enemy Does Not Get Counts Like What The Own Team Gets
-- Whoever Is Near A Creep Gets Its Experience, Whichever Hero Or Creep Kills It, But Less If Its Own Team Denies It, So A Deny Takes That Part Away, And A Last Hit Only Saves It Where Somebody Could Deny The Creep

local object = getfenv(0).object
local shared = object.farming.shared

local attack = object.attack

local experienceRange = HoN.GetExperienceRange()

local abs, max = math.abs, math.max

-- Returns Whether A Hero Gets The Experience Of A Unit That Dies Where It Is Now, For Which The Nearest Edge Of The Square Around The Hero Counts
local function IsNear(hero, position)
    local heroPosition, radius = hero:GetPosition(), hero:GetBoundsRadius()

    if heroPosition == nil then
        return false
    end

    local missingX, missingY = max(0, abs(heroPosition.x - position.x) - radius), max(0, abs(heroPosition.y - position.y) - radius)

    return missingX * missingX + missingY * missingY <= experienceRange * experienceRange
end

-- Returns How Much Experience Those Of These Heroes That Are Near A Creep Lose Together If Its Own Team Denies It
local function GetDeniedExperience(unit, heroes)
    local position, near, denied = unit:GetPosition(), {}, 0

    for _, hero in ipairs(heroes) do
        if IsNear(hero, position) then
            table.insert(near, hero)
        end
    end

    for _, hero in ipairs(near) do
        local experience = unit:GetDeathExperience(hero, #near)

        denied = denied + (experience ~= nil and experience.killed - experience.denied or 0)
    end

    return denied
end

-- Returns What It Is Worth To Take A Creep While The Bot Knows Of These Heroes Of Both Teams
function shared.GetWorth(creep, ownHeroes, enemies)
    local gold, isContested = attack.GetBounty(creep.unit), shared.FindRivalStep(creep) ~= nil

    if creep.deniableHealth ~= nil then
        return (isContested and gold or 0) + GetDeniedExperience(creep.unit, enemies)
    end

    return gold + (isContested and GetDeniedExperience(creep.unit, ownHeroes) or 0)
end
