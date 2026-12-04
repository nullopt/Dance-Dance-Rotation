-- Picks which same-named NPC is the player's target. Pure: callers pass plain positions.
-- Order: the NPC from the player's last "Attack"-type menu selection, else the one the player faces,
-- else the nearest. Facing convention (0 = +y, clockwise) is an assumption the probe verifies.
local Target = {}

local TIE_DEGREES = 15

---@diagnostic disable-next-line: deprecated
local atan2 = math.atan2 or math.atan -- 5.1 has atan2; 5.4's atan takes (y, x)

---@return integer degrees 0..359
function Target.Bearing(fromX, fromY, toX, toY)
    local deg = math.deg(atan2(toX - fromX, toY - fromY))
    return math.floor(deg + 0.5) % 360
end

local function angleDiff(a, b)
    local d = math.abs(a - b) % 360
    if d > 180 then d = 360 - d end
    return d
end

local function dist2(p, c) return (c.x - p.x) ^ 2 + (c.y - p.y) ^ 2 end

---@param candidates {uid: integer, x: number, y: number}[]
---@param player {x: number, y: number, facing: number}
---@param lastUid integer|nil
function Target.Pick(candidates, player, lastUid)
    if #candidates == 0 then return nil end
    if lastUid ~= nil then
        for _, c in ipairs(candidates) do if c.uid == lastUid then return c end end
    end
    local best, bestDiff
    for _, c in ipairs(candidates) do
        local diff = angleDiff(player.facing, Target.Bearing(player.x, player.y, c.x, c.y))
        if best == nil or diff < bestDiff - TIE_DEGREES
            or (math.abs(diff - bestDiff) <= TIE_DEGREES and dist2(player, c) < dist2(player, best)) then
            best, bestDiff = c, diff
        end
    end
    return best
end

return Target
