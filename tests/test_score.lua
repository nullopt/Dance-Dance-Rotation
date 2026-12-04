---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch
local T = {}

local function new()
    package.loaded["run/score"] = nil
    return require("run/score").new()
end

local DEFAULT_POINTS = { perfect = 300, great = 225, good = 150, early = 50 }
-- points default so old tests keep their meaning: perfect 300 (weight 1), good 150 (weight 0.5).
local function hit(grade, name, points, delay)
    return { type = "hit", grade = grade, action = { name = name or "x" }, points = points or DEFAULT_POINTS[grade],
             delay = delay }
end
local function miss(name, notOnBar) return { type = "miss", action = { name = name or "x" }, notOnBar = notOnBar == true } end

function T.test_points_and_multiplier()
    local s = new()
    for _ = 1, 5 do s:Record(hit("perfect")) end
    assert(s:Multiplier() == 2, "x2 after 5 combo")
    s:Record(hit("perfect"))
    assert(s.points == 2100, "points " .. s.points)
    for _ = 1, 20 do s:Record(hit("good")) end
    assert(s:Multiplier() == 4, "capped at 4")
end

function T.test_miss_resets_combo()
    local s = new()
    for _ = 1, 7 do s:Record(hit("perfect")) end
    s:Record(miss())
    assert(s.combo == 0 and s.bestCombo == 7, "combo reset")
    assert(s:Multiplier() == 1, "multiplier reset")
end

-- Clear rank (DDR, user request 2026-12-04): AAA..D from the exact accuracy (not the rounded %), E when the
-- run was not cleared (ended on misses or stopped).
function T.test_accuracy_and_clear_rank()
    local s = new()
    assert(s:Accuracy() == nil and s:Rank(true) == nil, "nothing judged")
    for _ = 1, 18 do s:Record(hit("perfect")) end
    for _ = 1, 2 do s:Record(hit("good")) end
    assert(s:Accuracy() == 95 and s:Rank(true) == "AA+", "95 AA+: " .. s:Accuracy())
    assert(s:Rank(false) == "E", "not cleared: E")
    local b = new()
    for _ = 1, 8 do b:Record(hit("perfect")) end
    b:Record(hit("good"))
    b:Record(miss())
    assert(b:Accuracy() == 85 and b:Rank(true) == "A+", "85 A+")
    local function at(points)
        local r = new()
        r:Record({ type = "hit", grade = "perfect", points = points, delay = 0, action = { name = "x" } })
        return r:Rank(true)
    end
    assert(at(300) == "AAA" and at(297) == "AAA", "99%+ AAA")
    assert(at(296) == "AA+", "98.7% shows 99% but is AA+: " .. at(296))
    local want = { [270] = "AA", [267] = "AA-", [255] = "A+", [240] = "A", [237] = "A-", [225] = "B+", [210] = "B",
                   [207] = "B-", [195] = "C+", [180] = "C", [177] = "C-", [165] = "D+", [164] = "D", [0] = "D" }
    for points, rank in pairs(want) do assert(at(points) == rank, points .. " -> " .. tostring(at(points))) end
end

function T.test_not_on_bar_counts()
    local s = new()
    s:Record(hit("perfect", "grico"))
    s:Record(miss("galeshot", true))
    assert(s:Accuracy() == 50, "counts in accuracy")
    local row = s:Summary()[2]
    assert(row.name == "galeshot" and row.miss == 1 and row.notOnBar == 1, "summary notOnBar")
end

function T.test_summary_grouping()
    local s = new()
    s:Record(hit("good", "Deadshot"))
    s:Record(hit("perfect", "grico"))
    s:Record(miss("Deadshot"))
    s:Record({ type = "start", tick0 = 1 })
    local rows = s:Summary()
    assert(#rows == 2 and rows[1].name == "Deadshot", "grouped, first-seen order")
    assert(rows[1].perfect == 0 and rows[1].good == 1 and rows[1].miss == 1 and rows[1].notOnBar == 0, "Deadshot row")
end

function T.test_points_from_event()
    local s = new()
    s:Record(hit("great", "x", 238, 0.3))
    assert(s.points == 238 and s.combo == 1, "points " .. s.points)
end

function T.test_accuracy_from_points()
    local s = new()
    s:Record(hit("perfect", "x", 300, 0))
    s:Record(hit("good", "x", 150, 0.9))
    assert(s:Accuracy() == 75, "(1 + 0.5) / 2: " .. s:Accuracy())
    local f = new()
    f:Record(hit("great", "x", 269, 0.15))
    assert(f:Accuracy() == 89.7, "one decimal (269 / 300 = 89.67): " .. f:Accuracy())
    local Score = require("run/score")
    assert(Score.FormatAccuracy(89.7) == "89.7%" and Score.FormatAccuracy(95) == "95.0%" and Score.FormatAccuracy(nil) == "-",
        "shown with one decimal")
end

function T.test_rows_and_avg_ms()
    package.loaded["run/score"] = nil
    local Score = require("run/score")
    local s = Score.new()
    s:Record(hit("perfect", "Snipe", 269, 0.15))
    s:Record(hit("great", "Snipe", 238, 0.45))
    s:Record(hit("early", "Snipe", 50, -0.3))
    s:Record(hit("great", "Snipe", 225, nil))
    local r = s:Summary()[1]
    assert(r.perfect == 1 and r.great == 2 and r.early == 1 and r.good == 0, "label counts")
    assert(Score.AvgMs(r) == 300, "mean of 150 and 450 ms, early and no-press ignored: " .. tostring(Score.AvgMs(r)))
    local m = Score.new()
    m:Record(miss("Snipe"))
    assert(Score.AvgMs(m:Summary()[1]) == nil, "no timed hits")
end

return T
