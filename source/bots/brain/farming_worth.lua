-- What It Is Worth That The Hero Takes A Creep, Which Is What Becomes Of The Creep With Its Hit Less What Becomes Of It Without; What The Enemy Does Not Get Counts Like What The Own Team Gets
-- Whoever Is Near A Creep Gets Its Experience, Whichever Hero Or Creep Kills It, But Less If Its Own Team Denies It, So A Deny Takes That Part Away, And A Last Hit Only Saves It Where Somebody Could Deny The Creep

local object = getfenv(0).object
local shared = object.farming.shared

local attack = object.attack

local experienceRange = HoN.GetExperienceRange()

local abs, floor, max = math.abs, math.floor, math.max

-- Returns Whether A Hero Gets The Experience Of A Unit That Dies Where It Is Now, For Which The Nearest Edge Of The Square Around The Hero Counts
local function IsNear(hero, position)
    local heroPosition, radius = hero:GetPosition(), hero:GetBoundsRadius()

    if heroPosition == nil then
        return false
    end

    local missingX, missingY = max(0, abs(heroPosition.x - position.x) - radius), max(0, abs(heroPosition.y - position.y) - radius)

    return missingX * missingX + missingY * missingY <= experienceRange * experienceRange
end

-- What A Deny Took Away From A Hero When The Bot Could Ask For It Last, By The Names Of Both And By How Many Heroes Shared The Experience, Since The Game Tells Nothing About A Hero Out Of Sight
local formerLosses = {}

local function GetLossName(heroName, unit, count)
    return heroName .. ' ' .. unit:GetTypeName() .. ' ' .. count
end

-- Returns The Enemy Heroes Out Of Sight That Were Near A Place When The Team Last Saw Them, Each With Its Name, And With How Likely It Still Is There, As "likelihood"
-- Most Heroes Leave Along The Lane, So The Likelihood Falls With The Distance That The Hero Can Have Walked, And Not With The Area Around It
local function FindHiddenEnemies(position)
    local teamBrain, now, hidden = HoN.GetTeamBotBrain(), HoN.GetGameTime(), {}

    for heroName, enemy in pairs(teamBrain ~= nil and teamBrain.memory.enemies or {}) do
        if enemy.unit == nil and not enemy.isDead and Vector3.Distance2D(enemy.position, position) <= experienceRange then
            table.insert(hidden, { name = heroName, likelihood = experienceRange / max(experienceRange, enemy.GetReach(now)) })
        end
    end

    return hidden
end

-- Returns How Much Experience Those Of These Heroes That Are Near A Creep Lose Together If Its Own Team Denies It, With Those Out Of Sight That Can Still Be There
local function GetDeniedExperience(unit, heroes, hiddenEnemies)
    local position, near, hiddenCount, denied = unit:GetPosition(), {}, 0, 0

    for _, hero in ipairs(heroes) do
        if IsNear(hero, position) then
            table.insert(near, hero)
        end
    end

    for _, enemy in ipairs(hiddenEnemies) do
        hiddenCount = hiddenCount + enemy.likelihood
    end

    -- Among How Many Heroes The Experience Is Divided, Of Which Those Out Of Sight Count By How Likely They Are There
    local count = max(1, #near + floor(hiddenCount + 0.5))

    for _, hero in ipairs(near) do
        local experience = unit:GetDeathExperience(hero, count)

        if experience ~= nil then
            local loss = experience.killed - experience.denied

            formerLosses[GetLossName(hero:GetTypeName(), unit, count)] = loss
            denied = denied + loss
        end
    end

    for _, enemy in ipairs(hiddenEnemies) do
        denied = denied + (formerLosses[GetLossName(enemy.name, unit, count)] or 0) * enemy.likelihood
    end

    return denied
end

-- Returns What It Is Worth To Take A Creep While The Bot Sees These Heroes Of Both Teams
function shared.GetWorth(creep, ownHeroes, enemies)
    local gold, isContested = attack.GetBounty(creep.unit), shared.FindRivalStep(creep) ~= nil

    if creep.deniableHealth ~= nil then
        return (isContested and gold or 0) + GetDeniedExperience(creep.unit, enemies, FindHiddenEnemies(creep.unit:GetPosition()))
    end

    return gold + (isContested and GetDeniedExperience(creep.unit, ownHeroes, {}) or 0)
end
