---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch, missing-fields
local Mock = require("mock_api")
local T = {}

local function R()
    Mock.install({}, {})
    package.loaded["store/results"], package.loaded["run/score"] = nil, nil
    return require("store/results"), require("run/score")
end

local function scored(Score)
    local sc = Score.new()
    sc:Record({ type = "hit", grade = "perfect", points = 300, delay = 0.1, action = { name = "grico" } })
    sc:Record({ type = "hit", grade = "good", points = 150, delay = 0.9, action = { name = "grico" } })
    sc:Record({ type = "miss", notOnBar = true, action = { name = "ballista" } })
    return sc
end

function T.test_from_score()
    local Results, Score = R()
    local r = Results.FromScore({ id = "v1", title = "Vorkath" }, scored(Score), "complete")
    assert(r.rotationID == "v1" and r.title == "Vorkath", "rotation")
    assert(r.points == 450 and r.accuracy == 50 and r.grade == "D" and r.bestCombo == 2, "numbers")
    assert(Results.FromScore({ id = "v1", title = "V" }, scored(Score), "misses").grade == "E", "failed run: E")
    assert(Results.FromScore({ id = "v1", title = "V" }, scored(Score), "disarmed").grade == "E", "stopped run: E")
    assert(#r.rows == 2 and r.rows[1].name == "grico" and r.rows[1].perfect == 1 and r.rows[1].good == 1, "row 1")
    assert(r.rows[2].miss == 1 and r.rows[2].notOnBar == 1, "row 2")
end

function T.test_no_result_without_judged_steps()
    local Results, Score = R()
    assert(Results.FromScore({ id = "v1", title = "V" }, Score.new()) == nil, "nothing judged")
end

function T.test_unseen_flag()
    local Results, Score = R()
    assert(Results.Last() == nil and Results.TakeUnseen() == false, "empty")
    local r = Results.FromScore({ id = "v1", title = "V" }, scored(Score))
    Results.Save(r)
    assert(Mock.db.last_result.title == "V" and Mock.db.ui_state.unseen == true, "saved")
    assert(Results.Last().points == 450, "last")
    assert(Results.TakeUnseen() == true and Results.TakeUnseen() == false, "taken once")
    assert(Mock.db.ui_state.unseen == false, "cleared in storage")
end

function T.test_saved_flat()
    local Results, Score = R()
    Results.Save(Results.FromScore({ id = "v1", title = "V" }, scored(Score)))
    for k, v in pairs(Mock.db.last_result) do
        assert(type(v) ~= "table", "last_result." .. k .. " is a nested table")
    end
    local back = Results.Last()
    assert(#back.rows == 2 and back.rows[2].name == "ballista" and back.rows[2].notOnBar == 1, "rows round trip")
    assert(back.rows[1].perfect == 1 and back.rows[1].good == 1, "counts")
end

function T.test_rows_round_trip_new_fields()
    local Results, Score = R()
    local sc = Score.new()
    sc:Record({ type = "hit", grade = "great", points = 238, delay = 0.3, action = { name = "Snipe" } })
    sc:Record({ type = "hit", grade = "early", points = 50, delay = -0.2, action = { name = "Snipe" } })
    sc:Record({ type = "hit", grade = "great", points = 225, action = { name = "Galeshot" } })
    Results.Save(Results.FromScore({ id = "v1", title = "V" }, sc))
    local back = Results.Last()
    local s, g = back.rows[1], back.rows[2]
    assert(s.great == 1 and s.early == 1 and s.perfect == 0 and s.avgMs == 300, "Snipe row: " .. tostring(s.avgMs))
    assert(g.great == 1 and g.avgMs == nil, "no timed hits: avgMs nil")
end

function T.test_loads_old_five_field_rows()
    local Results = R()
    Mock.db.last_result = { chartID = "v1", title = "V", points = 300, accuracy = 100, grade = "S", bestCombo = 1,
                            rows = "Snipe	1	0	0	0" }
    local last = Results.Last()
    assert(last.rotationID == "v1", "chartID saved before the rename reads as rotationID")
    local r = last.rows[1]
    assert(r and r.name == "Snipe" and r.perfect == 1 and r.great == 0 and r.early == 0 and r.avgMs == nil,
        "old result still loads")
end

return T
