---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch
local T = {}

local function new()
    package.loaded["run/framestats"] = nil
    return require("run/framestats").new()
end

function T.test_summary_per_phase()
    local f = new()
    f:Add("armed", 0.016, 0, 0)
    f:Add("armed", 0.018, 0, 0)
    f:Add("running", 0.020, 4, 10)
    f:Add("running", 0.040, 6, 30)
    assert(f:Summary() == "frames armed n=2 avg=17.0ms (59fps) worst=18.0ms slow=0"
        .. " | running n=2 avg=30.0ms (33fps) worst=40.0ms slow=1 cues=5.0 fx=20.0", f:Summary())
end

function T.test_empty_and_bad_deltas()
    local f = new()
    assert(f:Summary() == "frames none", f:Summary())
    f:Add("running", nil, 1, 1)
    f:Add("running", -1, 1, 1)
    assert(f:Summary() == "frames none", "ignored")
end

return T
