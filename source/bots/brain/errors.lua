-- How The Brain Of A Bot, And That Of A Team, Tell The Log Of The Match Server About Their Own Mistakes

local object = getfenv(0).object

object.errors = {}

-- How Many Different Mistakes Are Logged At Most, Since One That Names A Number Can Be Another One In Every Frame
local limit = 50
local logged, loggedCount = {}, 0

-- Logs Each Different Mistake Once, Up To The Limit, With Whose It Is; The Brain Of A Team Has No Name
function object.errors.Log(message)
    message = tostring(message)

    if not logged[message] and loggedCount < limit then
        logged[message], loggedCount = true, loggedCount + 1
        Echo('Brain Error: ' .. message .. ' (' .. (object.GetName ~= nil and object:GetName() or 'Team ' .. object:GetTeam()) .. ')')
    end
end
