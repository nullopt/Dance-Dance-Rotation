---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch
local T = {}

local function load()
    package.loaded["run/timing"] = nil
    return require("run/timing")
end

function T.test_curve()
    local Timing = load()
    local p, g = Timing.Rate(0)
    assert(p == 300 and g == "perfect", "full points on green")
    assert(Timing.Rate(0.6) == 175, "halfway: " .. Timing.Rate(0.6))
    assert(Timing.Rate(1.2) == 50 and Timing.Rate(5) == 50, "clamped at 50")
end

function T.test_bands()
    local Timing = load()
    assert(select(2, Timing.Rate(0.29)) == "perfect" and select(2, Timing.Rate(0.3)) == "great", "0.3 edge")
    assert(select(2, Timing.Rate(0.59)) == "great" and select(2, Timing.Rate(0.6)) == "good", "0.6 edge")
end

function T.test_early_is_floor()
    local Timing = load()
    local p, g = Timing.Rate(-0.2)
    assert(p == 50 and g == "early", "early: " .. p .. " " .. g)
end

function T.test_no_press_fallback()
    local Timing = load()
    local p, g = Timing.Rate(nil)
    assert(p == 225 and g == "great", "on-time cast, no press")
    local lp, lg = Timing.Rate(nil, true)
    assert(lp == 100 and lg == "good", "late cast, no press")
end

return T
