---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch
local T = {}

local function load()
    for _, m in ipairs({ "run/judge", "rotation/normalize" }) do package.loaded[m] = nil end
    return require("run/judge"), require("rotation/normalize")
end

local function A(spriteID, name) return { kind = "ability", spriteID = spriteID, name = name or ("a" .. spriteID) } end
local function slotPlace(bar, slot) return { where = "bar", bar = bar, slot = slot } end
local function S(bar, slot) return { kind = "slot", bar = bar, slot = slot } end
local function I(objID) return { kind = "item", objID = objID, name = "i" .. objID } end

-- steps: raw rotation steps; places: { ["step:action"] = place or {place, place} } (nil = missing)
local function judge(steps, places)
    local Judge, Rotation = load()
    local c = assert(Rotation.Normalize({ id = "t", title = "t", steps = steps }))
    local locations = {}
    for key, p in pairs(places or {}) do
        local alts = p.where and { p } or p
        locations[key] = { primary = alts[1], alts = alts }
    end
    return Judge.new(c, locations)
end

local function types(events)
    local out = {}
    for _, e in ipairs(events) do out[#out + 1] = e.type .. (e.grade and (":" .. e.grade) or "") end
    return table.concat(out, ",")
end

-- Trigger at slot 1:1 (tick 0) then one timed step at tick 3 on slot 1:2.
local function basic()
    local j = judge({ { phase = "trigger", actions = { A(1) } }, { phase = "timed", tick = 3, actions = { A(2) } } },
        { ["1:1"] = slotPlace(1, 1), ["2:1"] = slotPlace(1, 2) })
    return j
end

function T.test_trigger_starts_run()
    local j = basic()
    assert(j.state == "armed", "armed")
    assert(types(j:Press(S(1, 2), 39)) == "", "non-trigger press while armed")
    -- An ability trigger starts on its real cast, not the key press: typing the key in chat presses it
    -- without casting (user report 2026-12-04).
    assert(types(j:Press(S(1, 1), 40)) == "" and j.state == "armed", "trigger key press alone does not start")
    assert(types(j:Cast(99, 41)) == "" and j.state == "armed", "another ability's cast does not start")
    local ev = j:Cast(1, 41)
    assert(types(ev) == "start" and ev[1].tick0 == 40, types(ev))
    assert(j.state == "running", "running")
    assert(j:Ready(j.records[1]) == 44, "timeline from the trigger cast")
end

function T.test_item_trigger_starts_on_press()
    local j = judge({ { phase = "trigger", actions = { I(7) } }, { phase = "timed", tick = 3, actions = { A(2) } } },
        { ["1:1"] = { where = "pack", dyn = 3 }, ["2:1"] = slotPlace(1, 2) })
    local ev = j:Press({ kind = "pack", dyn = 3 }, 40.4)
    assert(types(ev) == "start" and ev[1].tick0 == 40, "items cast no event: the press starts it")
end

-- Ability setup steps tick off on their real cast, like the trigger: typing their key in chat presses it without
-- casting (user request 2026-12-04). Item and target setup steps still count the press (they cast no event).
function T.test_setup_steps_in_order()
    local j = judge({
        { phase = "setup", actions = { A(10) } },
        { phase = "setup", actions = { { kind = "text", name = "Enter portal" } } },
        { phase = "setup", actions = { A(11) } },
        { phase = "setup", actions = { I(5) } },
        { phase = "trigger", actions = { A(1) } } },
        { ["1:1"] = slotPlace(1, 10), ["3:1"] = slotPlace(1, 11), ["4:1"] = { where = "pack", dyn = 4 },
          ["5:1"] = slotPlace(1, 1) })
    assert(types(j:Press(S(1, 10), 1)) == "", "ability setup key press alone does not count")
    assert(types(j:Cast(11, 2)) == "", "out of order setup ignored")
    assert(types(j:Cast(10, 2)) == "setup", "setup 1 on its cast")
    local ev = j:Cast(11, 3)
    assert(types(ev) == "setup,setup" and ev[1].step.index == 2 and ev[2].step.index == 3, "text auto-advances: " .. types(ev))
    assert(types(j:Press({ kind = "pack", dyn = 4 }, 4)) == "setup", "item setup step on its press")
    assert(j.state == "armed", "still armed until trigger")
end

-- Timing: trigger pressed at 40 -> assumed cast 41 (anchor 41, rotation tick 0); step tick 3 -> ready R = 44.
-- Abilities are graded on the real cast tick (VarClient 4098), not on the key press.

-- Plays server ticks 41..47 like the session does: Advance first, then a cast of that tick.
local function play(j, icon, castTick)
    local ev = {}
    for t = 41, 47 do
        for _, e in ipairs(j:Advance(t)) do ev[#ev + 1] = e end
        if t == castTick then for _, e in ipairs(j:Cast(icon, t)) do ev[#ev + 1] = e end end
    end
    return ev
end

function T.test_cast_grades()
    local function run(castTick)
        local j = basic()
        j:Cast(1, 41)
        return play(j, 2, castTick)
    end
    assert(types(run(44)):find("^hit:great"), "cast on ready tick: " .. types(run(44)))
    assert(types(run(45)):find("^hit:good"), "one tick late: " .. types(run(45)))
    assert(types(run(nil)):find("^miss"), "no cast: " .. types(run(nil)))
    assert(types(run(43)):find("^hit:great"), "one tick early, no press seen (GCD free): " .. types(run(43)))
    local early = run(42)
    assert(early[1].type == "miss" and early[1].early == true, "two ticks early: " .. types(early))
    assert(types(run(46)) == "miss,end", "two ticks late is a miss, cast only re-anchors: " .. types(run(46)))
end

function T.test_miss_emitted_at_ready_plus_2()
    local j = basic()
    j:Cast(1, 41)
    assert(types(j:Advance(45)) == "", "not yet")
    assert(types(j:Advance(46)):find("^miss"), "miss at R + 2")
end

function T.test_ready_and_castable()
    local j = basic()
    j:Cast(1, 41)
    assert(j:Ready(j.records[1]) == 44 and j:Castable(j.records[1]) == 43, "R = 44, press window 43")
end

function T.test_cast_goes_to_earliest_pending()
    local j = judge({ { phase = "trigger", actions = { A(1) } },
        { phase = "timed", tick = 3, actions = { A(2) } }, { phase = "timed", tick = 6, actions = { A(2) } } },
        { ["1:1"] = slotPlace(1, 1), ["2:1"] = slotPlace(1, 2), ["3:1"] = slotPlace(1, 2) })
    j:Cast(1, 41)
    local e1 = j:Cast(2, 44)
    assert(e1[1].type == "hit" and e1[1].step.tick == 3 and e1[1].grade == "great", "first cast -> step tick 3")
    local e2 = j:Cast(2, 47)
    assert(e2[1].type == "hit" and e2[1].step.tick == 6 and e2[1].grade == "great", "second -> tick 6")
end

function T.test_stray_press_ignored()
    local j = basic()
    j:Cast(1, 41)
    assert(types(j:Press(S(2, 9), 43.2)) == "", "stray")
    assert(types(j:Press({ kind = "pack", dyn = 3 }, 43.2)) == "", "stray pack")
    assert(types(j:Press(S(1, 2), 43.2)) == "", "on-time ability press waits for the cast")
    assert(j:Cast(2, 44)[1].type == "hit", "the cast scores")
end

function T.test_plus_step_each_action()
    local j = judge({ { phase = "trigger", actions = { A(1) } }, { phase = "timed", tick = 3, actions = { A(2), A(3) } } },
        { ["1:1"] = slotPlace(1, 1), ["2:1"] = slotPlace(1, 2), ["2:2"] = slotPlace(1, 3) })
    j:Cast(1, 41)
    assert(types(j:Cast(2, 44)) == "hit:great", "first action")
    assert(types(j:Cast(3, 45)):find("^hit:good"), "second action judged separately")
end

function T.test_anyof_once()
    local j = judge({ { phase = "trigger", actions = { A(1) } },
        { phase = "timed", tick = 3, anyOf = true, actions = { A(2), A(3) } },
        { phase = "timed", tick = 9, actions = { A(4) } } },
        { ["1:1"] = slotPlace(1, 1), ["2:1"] = slotPlace(1, 2), ["2:2"] = slotPlace(1, 3), ["3:1"] = slotPlace(1, 4) })
    j:Cast(1, 41)
    assert(types(j:Cast(3, 44)) == "hit:great", "either one")
    assert(types(j:Cast(2, 44)) == "", "the other no longer counts")
    local ev = {}
    for t = 45, 48 do for _, e in ipairs(j:Advance(t)) do ev[#ev + 1] = e end end
    assert(types(ev) == "", "other action never misses: " .. types(ev))
end

-- Ledger (judge-on-casts): casting the other option of an either-or step already cast must not move the timeline.
function T.test_anyof_other_option_cast_keeps_timeline()
    local j = judge({ { phase = "trigger", actions = { A(1) } },
        { phase = "timed", tick = 3, anyOf = true, actions = { A(2), A(3) } },
        { phase = "timed", tick = 9, actions = { A(4) } } },
        { ["1:1"] = slotPlace(1, 1), ["2:1"] = slotPlace(1, 2), ["2:2"] = slotPlace(1, 3), ["3:1"] = slotPlace(1, 4) })
    j:Cast(1, 41)
    j:Cast(3, 44)
    assert(j:Ready(j.records[2]) == 50, "next step is due 6 ticks after the cast")
    assert(types(j:Cast(2, 45)) == "", "the other option is not graded")
    assert(j:Ready(j.records[2]) == 50, "the other option moved the timeline to " .. j:Ready(j.records[2]))
end

-- Ledger (P2 M9): a missed either-or step is filed under the option the player has, where its cue was drawn.
function T.test_missed_anyof_filed_under_the_option_on_the_bar()
    local j = judge({ { phase = "trigger", actions = { A(1) } },
        { phase = "timed", tick = 3, anyOf = true, actions = { A(2), A(3) } } },
        { ["1:1"] = slotPlace(1, 1), ["2:2"] = slotPlace(1, 3) })
    j:Cast(1, 41)
    local ev = j:Advance(46)
    assert(ev[1].type == "miss" and ev[1].action.name == "a3", "filed under " .. tostring(ev[1].action.name))
    assert(ev[1].notOnBar == false, "one option is on the bar")
end

function T.test_either_location_counts()
    local j = judge({ { phase = "trigger", actions = { A(1) } },
        { phase = "timed", tick = 3, actions = { { kind = "item", objID = 49079, name = "adren" } } } },
        { ["1:1"] = slotPlace(1, 1), ["2:1"] = { slotPlace(4, 2), { where = "pack", dyn = 5 } } })
    j:Cast(1, 41)
    assert(types(j:Press({ kind = "pack", dyn = 5 }, 43.2)):find("^hit:perfect"), "pack press counts")
end

function T.test_missing_action_auto_miss()
    local j = judge({ { phase = "trigger", actions = { A(1) } }, { phase = "timed", tick = 3, actions = { A(2) } } },
        { ["1:1"] = slotPlace(1, 1) })
    j:Cast(1, 41)
    local ev = j:Advance(46)
    assert(ev[1].type == "miss" and ev[1].notOnBar == true, "notOnBar miss")
end

function T.test_equip_never_scored()
    local j = judge({ { phase = "trigger", actions = { A(1) } },
        { phase = "timed", tick = 3, mod = "equip", anyOf = true, actions = { { kind = "item", objID = 7, name = "wen" } } },
        { phase = "timed", tick = 9, actions = { A(2) } } },
        { ["1:1"] = slotPlace(1, 1), ["2:1"] = slotPlace(1, 7), ["3:1"] = slotPlace(1, 2) })
    j:Cast(1, 41)
    assert(types(j:Press(S(1, 7), 43.2)) == "", "equip press not scored")
    local ev = {}
    for t = 44, 46 do for _, e in ipairs(j:Advance(t)) do ev[#ev + 1] = e end end
    assert(types(ev) == "equip", "equip event only: " .. types(ev))
end

function T.test_target_action()
    local steps = { { phase = "trigger", actions = { A(1) } },
        { phase = "timed", tick = 3, actions = { { kind = "target", name = "tc" } } } }
    local places = { ["1:1"] = slotPlace(1, 1), ["2:1"] = { where = "target" } }
    local j = judge(steps, places)
    j:Cast(1, 41)
    assert(types(j:Press({ kind = "target", uid = 90664 }, 43.2)):find("^hit:perfect"), "attack click")
    local j2 = judge(steps, places)
    j2:Cast(1, 41)
    assert(types(j2:Press({ kind = "target", tabbed = true }, 44.2)):find("^hit:good"), "tab")
end

local function manySteps(n, missingFrom)
    local steps, places = { { phase = "trigger", actions = { A(1) } } }, { ["1:1"] = slotPlace(1, 1) }
    for i = 1, n do
        steps[#steps + 1] = { phase = "timed", tick = i * 3, actions = { A(100 + i) } }
        if not (missingFrom and missingFrom[i]) then places[(i + 1) .. ":1"] = slotPlace(2, i) end
    end
    return judge(steps, places)
end

function T.test_auto_end_five_misses()
    local j = manySteps(8)
    j:Cast(1, 1)
    local ev = {}
    for t = 1, 30 do for _, e in ipairs(j:Advance(t)) do ev[#ev + 1] = e end end
    assert(ev[#ev].type == "end" and ev[#ev].reason == "misses", "ends on 5 misses: " .. types(ev))
    assert(j.state == "done", "done")

    local j2 = manySteps(5, { [2] = true, [4] = true })
    j2:Cast(1, 1)
    local ev2 = {}
    for t = 1, 16 do for _, e in ipairs(j2:Advance(t)) do ev2[#ev2 + 1] = e end end
    for _, e in ipairs(ev2) do assert(not (e.type == "end" and e.reason == "misses"), "notOnBar counted toward auto-end") end
end

function T.test_complete_and_abort()
    local j = basic()
    j:Cast(1, 41)
    local ev = j:Cast(2, 44)
    assert(types(ev) == "hit:great,end" and ev[2].reason == "complete", types(ev))
    assert(j.state == "done", "done")
    local j2 = basic()
    j2:Cast(1, 41)
    local ab = j2:Abort("left")
    assert(ab[1].type == "end" and ab[1].reason == "left" and j2.state == "done", "abort")
end

-- Final-review fixes --------------------------------------------------------------


function T.test_mash_same_slot_scores_once_per_tick()
    local j = judge({ { phase = "trigger", actions = { A(1) } },
        { phase = "timed", tick = 3, actions = { I(2) } }, { phase = "timed", tick = 4, actions = { I(2) } } },
        { ["1:1"] = slotPlace(1, 1), ["2:1"] = slotPlace(1, 2), ["3:1"] = slotPlace(1, 2) })
    j:Cast(1, 41)
    assert(types(j:Press(S(1, 2), 44.0)) == "hit:good", "first press (step tick 3, late)")
    assert(types(j:Press(S(1, 2), 44.1)) == "", "second press same slot same tick must not score step tick 4")
end

function T.test_one_keystroke_scores_once()
    local j = judge({ { phase = "trigger", actions = { A(1) } },
        { phase = "timed", tick = 3, actions = { I(2) } }, { phase = "timed", tick = 4, actions = { I(2) } } },
        { ["1:1"] = slotPlace(1, 1), ["2:1"] = { slotPlace(1, 2), slotPlace(2, 5) }, ["3:1"] = { slotPlace(1, 2), slotPlace(2, 5) } })
    j:Cast(1, 41)
    local ev = j:Press({ S(1, 2), S(2, 5) }, 44.0) -- one key bound on two bars
    assert(types(ev) == "hit:good", "one keystroke, one hit: " .. types(ev))
end

function T.test_target_in_trigger_does_not_start()
    local j = judge({ { phase = "trigger", actions = { { kind = "target", name = "tc" }, A(1) } },
        { phase = "timed", tick = 3, actions = { A(2) } } },
        { ["1:2"] = slotPlace(1, 1), ["2:1"] = slotPlace(1, 2), ["1:1"] = { where = "target" } })
    assert(types(j:Press({ kind = "target", uid = 5 }, 10)) == "", "attack click must not start the clock")
    assert(types(j:Cast(1, 13)) == "start", "the ability starts it")
end

function T.test_can_start()
    local ok = basic()
    assert(ok:CanStart() == true, "trigger located")
    local missing = judge({ { phase = "trigger", actions = { A(1) } }, { phase = "timed", tick = 3, actions = { A(2) } } },
        { ["2:1"] = slotPlace(1, 2) })
    assert(missing:CanStart() == false, "trigger not on bars")
    local targetOnly = judge({ { phase = "trigger", actions = { { kind = "target", name = "tc" } } },
        { phase = "timed", tick = 3, actions = { A(2) } } }, { ["1:1"] = { where = "target" }, ["2:1"] = slotPlace(1, 2) })
    assert(targetOnly:CanStart() == true, "target-only trigger can start")
end

function T.test_abort_while_armed_ends()
    local j = basic()
    local ev = j:Abort("left")
    assert(types(ev) == "end" and ev[1].reason == "left" and j.state == "done", "armed abort ends: " .. types(ev))
    assert(types(j:Abort("left")) == "", "second abort is silent")
end

-- Self-aligning on real casts ------------------------------------------------------

local function threeSteps(icon3)
    return judge({ { phase = "trigger", actions = { A(1) } },
        { phase = "timed", tick = 3, actions = { A(2) } }, { phase = "timed", tick = 6, actions = { A(icon3 or 3) } } },
        { ["1:1"] = slotPlace(1, 1), ["2:1"] = slotPlace(1, 2), ["3:1"] = slotPlace(1, 3) })
end

function T.test_early_ability_press()
    local j = threeSteps()
    j:Cast(1, 41)
    local ev = j:Press(S(1, 2), 41.9) -- more than one tick before the press window (43)
    assert(ev[1].type == "miss" and ev[1].early == true and ev[1].step.tick == 3, "early miss: " .. types(ev))
    assert(types(j:Advance(46)) == "", "step already resolved")
    assert(types(j:Cast(3, 47)) == "hit:great,end", "next step on its normal time")

    local q = threeSteps()
    q:Cast(1, 41)
    assert(types(q:Press(S(1, 2), 42.5)) == "", "one tick before the window: the game queues it")
    assert(types(q:Cast(2, 44)) == "hit:early", "and casts it on the ready tick")
end

function T.test_trigger_recast_ignored()
    local j = basic()
    j:Cast(1, 41)
    assert(types(j:Cast(1, 42)) == "", "trigger cast again is not scored")
    assert(j:Ready(j.records[1]) == 44, "timeline stays on the starting cast")
    assert(types(j:Cast(2, 44)):find("^hit:"), "on time relative to the starting cast")
end

function T.test_cast_realigns_next()
    local j = threeSteps()
    j:Cast(1, 41)
    assert(types(j:Cast(2, 45)) == "hit:good", "late cast")
    assert(j:Ready(j.records[2]) == 48, "next step counted from the real cast")
    assert(types(j:Cast(3, 48)):find("^hit:great"), "perfect after realign")
end

function T.test_cast_after_deadline_reanchors_only()
    local j = judge({ { phase = "trigger", actions = { A(1) } },
        { phase = "timed", tick = 3, actions = { A(2) } }, { phase = "timed", tick = 6, actions = { A(2) } } },
        { ["1:1"] = slotPlace(1, 1), ["2:1"] = slotPlace(1, 2), ["3:1"] = slotPlace(1, 2) })
    j:Cast(1, 41)
    assert(types(j:Advance(46)) == "miss", "step tick 3 missed")
    assert(types(j:Cast(2, 46)) == "", "its late cast must not early-miss step tick 6")
    assert(j:Ready(j.records[2]) == 49, "but it moves the timeline")
    assert(types(j:Cast(2, 49)) == "hit:great,end", "step tick 6 on time")
end

function T.test_off_rotation_cast_ignored()
    local j = threeSteps()
    j:Cast(1, 41)
    assert(types(j:Cast(99, 44)) == "", "off-rotation cast")
    assert(types(j:Advance(46)) == "miss", "step still misses")
    assert(j:Ready(j.records[2]) == 47, "timeline unchanged")
end

function T.test_off_rotation_cast_while_armed_ignored()
    local j = basic()
    assert(types(j:Cast(2, 30)) == "" and j.state == "armed", "a timed step's ability does not start the run")
end

function T.test_early_press_that_casts_reanchors()
    local j = threeSteps()
    j:Cast(1, 41)
    j:Press(S(1, 2), 41.5) -- early miss, but the game was free and cast it
    assert(types(j:Cast(2, 42)) == "", "no second event for that step")
    assert(j:Ready(j.records[2]) == 45, "timeline follows the real cast")
end

-- Final-review fixes (judge on casts) ----------------------------------------------

function T.test_far_future_cast_ignored()
    local j = manySteps(8)
    j:Cast(1, 41)
    assert(types(j:Cast(108, 44)) == "", "step 8's ability cast while step 1 is due")
    assert(j:Ready(j.records[1]) == 44, "timeline unchanged")
    assert(types(j:Advance(45)) == "", "no cascade of misses")
end

function T.test_far_future_press_ignored()
    local j = manySteps(8)
    j:Cast(1, 41)
    assert(types(j:Press(S(2, 8), 41.9)) == "", "step 8's key pressed while step 1 is due")
    assert(not j.records[8].stepDone, "step 8 still open")
end

function T.test_late_trigger_cast_is_not_the_trigger()
    local j = judge({ { phase = "trigger", actions = { A(1) } },
        { phase = "timed", tick = 3, actions = { { kind = "item", objID = 5, name = "i5" } } },
        { phase = "timed", tick = 6, actions = { A(1) } } },
        { ["1:1"] = slotPlace(1, 1), ["2:1"] = slotPlace(1, 5), ["3:1"] = slotPlace(1, 1) })
    j:Cast(1, 41)
    j:Press(S(1, 5), 43.2)
    assert(types(j:Cast(1, 47)) == "hit:great,end", "step tick 6, not a late trigger re-anchor")
end

-- Sliding-scale scoring ------------------------------------------------------------
-- C = 43 (green), R = 44. Delay = (first press - C) * 0.6 s.

function T.test_cast_scored_from_press_delay()
    local j = basic(); j:Cast(1, 41)
    j:Press(S(1, 2), 43.25)
    local ev = j:Cast(2, 44)
    assert(ev[1].grade == "perfect" and ev[1].points == 269 and math.abs(ev[1].delay - 0.15) < 1e-9,
        "0.15 s after green: " .. tostring(ev[1].grade) .. " " .. tostring(ev[1].points))
end

function T.test_press_before_green_scores_early()
    local j = basic(); j:Cast(1, 41)
    j:Press(S(1, 2), 42.5)
    j:Press(S(1, 2), 43.1)
    local ev = j:Cast(2, 44)
    assert(ev[1].type == "hit" and ev[1].grade == "early" and ev[1].points == 50,
        "first press counts: " .. tostring(ev[1].grade) .. " " .. tostring(ev[1].points))
end

function T.test_cast_without_press_fallback()
    local j = basic(); j:Cast(1, 41)
    assert(j:Cast(2, 44)[1].points == 225, "on time, no press")
    local k = basic(); k:Cast(1, 41)
    assert(k:Cast(2, 45)[1].points == 100, "one tick late, no press")
end

function T.test_press_does_not_leak_to_next_step()
    local j = threeSteps(2); j:Cast(1, 41)
    j:Press(S(1, 2), 43.2)
    j:Advance(46)
    local ev = j:Cast(2, 47)
    assert(ev[1].type == "hit" and ev[1].points == 225, "fallback, not step 1's press: " .. tostring(ev[1].points))
end

function T.test_item_scored_on_press_delay()
    local j = judge({ { phase = "trigger", actions = { A(1) } }, { phase = "timed", tick = 3, actions = { I(2) } } },
        { ["1:1"] = slotPlace(1, 1), ["2:1"] = slotPlace(1, 2) })
    j:Cast(1, 41)
    local ev = j:Press(S(1, 2), 43.5)
    assert(ev[1].grade == "great" and ev[1].points == 238 and math.abs(ev[1].delay - 0.3) < 1e-9,
        "d = 0.3 s: " .. tostring(ev[1].grade) .. " " .. tostring(ev[1].points))
end

-- Final review: the delay is measured from the green the player saw, even when the cast lands a tick off R.
function T.test_delay_from_green_when_cast_is_late()
    local j = basic(); j:Cast(1, 41)
    j:Press(S(1, 2), 44.2)                        -- 0.72 s after green (C = 43)
    local ev = j:Cast(2, 45)
    assert(ev[1].grade == "good" and ev[1].points == 150, tostring(ev[1].grade) .. " " .. tostring(ev[1].points))
end

function T.test_queued_press_cast_early_scores_early()
    local j = basic(); j:Cast(1, 41)
    j:Press(S(1, 2), 42.5)                        -- before green, the game casts it a tick early
    local ev = j:Cast(2, 43)
    assert(ev[1].grade == "early" and ev[1].points == 50, tostring(ev[1].grade) .. " " .. tostring(ev[1].points))
end

return T
