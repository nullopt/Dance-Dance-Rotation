---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch
local T = {}

local function Target()
    package.loaded["dev/target"] = nil
    return require("dev/target")
end

local function c(uid, x, y) return { uid = uid, x = x, y = y } end
local PLAYER = { x = 0, y = 0, facing = 90 }

function T.test_no_candidates()
    assert(Target().Pick({}, PLAYER, nil) == nil)
end

function T.test_single()
    assert(Target().Pick({ c(1, 3, 3) }, PLAYER, nil).uid == 1)
end

function T.test_prefers_last_uid()
    local picked = Target().Pick({ c(5, 5, 0), c(7, -5, 0), c(9, 0, 5) }, PLAYER, 7)
    assert(picked.uid == 7, "picked " .. picked.uid)
end

function T.test_last_uid_not_present_falls_back()
    local picked = Target().Pick({ c(5, 5, 0), c(9, 0, 5) }, PLAYER, 42)
    assert(picked.uid == 5, "picked " .. picked.uid)
end

function T.test_facing_picks_dummy_in_front()
    local picked = Target().Pick({ c(1, 0, 5), c(2, 5, 0), c(3, -5, 0) }, PLAYER, nil)
    assert(picked.uid == 2, "picked " .. picked.uid)
end

function T.test_nearest_when_facing_ties()
    -- facing 0 (+y): (3,10) and (-3,10) are equally off-angle; (1,3) is 18 deg off -> within 15? no.
    local picked = Target().Pick({ c(1, 2, 20), c(2, -1, 10) }, { x = 0, y = 0, facing = 0 }, nil)
    assert(picked.uid == 2, "picked " .. picked.uid)
end

function T.test_bearing()
    local B = Target().Bearing
    assert(B(0, 0, 0, 1) == 0, "north " .. B(0, 0, 0, 1))
    assert(B(0, 0, 1, 0) == 90, "east " .. B(0, 0, 1, 0))
    assert(B(0, 0, 0, -1) == 180, "south " .. B(0, 0, 0, -1))
    assert(B(0, 0, -1, 0) == 270, "west " .. B(0, 0, -1, 0))
end

return T
