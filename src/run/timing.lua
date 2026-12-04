-- Sliding-scale points for a hit: how soon after the cue turned green (the judge's press window C) the player
-- pressed. 300 on green, linear down to 50 at the end of the window (1.2 s = 2 ticks). A press before green
-- (queued by the game, still cast) scores the floor: jumping ahead is not rewarded (user, 2026-12-04).
local Timing = {}

Timing.TICK = 0.6 -- seconds per server tick

local MAX, MIN, WINDOW = 300, 50, 1.2
local NO_PRESS, NO_PRESS_LATE = 225, 100 -- a cast arrived but no press was seen (keybind on an unread bar)

---@param delay number|nil seconds from green to the press; nil when no press was seen
---@param castLate boolean|nil (delay nil only) the cast landed one tick late
---@return integer points
---@return string grade "early" | "perfect" | "great" | "good"
function Timing.Rate(delay, castLate)
    if delay == nil then
        if castLate then return NO_PRESS_LATE, "good" end
        return NO_PRESS, "great"
    end
    if delay < 0 then return MIN, "early" end
    local points = math.floor(MAX - (MAX - MIN) * math.min(delay, WINDOW) / WINDOW + 0.5)
    if delay < 0.3 then return points, "perfect" end
    if delay < 0.6 then return points, "great" end
    return points, "good"
end

return Timing
