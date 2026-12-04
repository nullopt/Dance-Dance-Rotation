---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch, missing-fields
local Mock = require("mock_api")
local T = {}

local handlers
local function eventType(name)
    return {
        Subscribe = function(ref, fn) handlers[name] = handlers[name] or {}; handlers[name][ref] = fn end,
        Unsubscribe = function(ref) if handlers[name] then handlers[name][ref] = nil end end,
    }
end
local function fire(name, payload) for _, fn in pairs(handlers[name] or {}) do fn(payload) end end
local function count(name)
    local n = 0
    for _ in pairs(handlers[name] or {}) do n = n + 1 end
    return n
end

local KEYS = { A = 48, S = 49, R = 35, E = 34, F = 51, G = 52, D = 50, TAB = 80 }
local LABELS = { "A", "S", "R", "E", "F", "G", "D" }
local SPRITES = { 501, 502, 503, 504, 505, 506, 507 }

local function myBar(override)
    local slots = {}
    for n = 1, 14 do slots[n] = Mock.slot("", -1, 575 + 36 * n, 988) end
    for i, label in ipairs(LABELS) do slots[i] = Mock.slot(label, SPRITES[i], 575 + 36 * i, 988) end
    for n, s in pairs(override or {}) do slots[n] = s end
    return slots
end

local player
local function setup(bars, square)
    player = { position = { x = 0, y = 0, z = 0 }, facing = 0,
               coordGrid = { x = 3305, z = 10142, level = 0, mapSquareX = 51, mapSquareZ = square or 158 } }
    Mock.install(bars or { myBar() }, { world = { region = false }, target = { player = player } })
    handlers = {}
    Event = {}
    for _, n in ipairs({ "Logic", "ServerLogic", "KeyDown", "MiniMenuEntrySelected", "Draw", "VarTransmit", "GameStateChanged" }) do
        Event[n] = eventType(n)
    end
    GameKey = KEYS
    GameState = { LOGINSCREEN = 10, LOBBY = 20, GAME = 30 }
    -- Ability structs: ID 1000 + sprite, icon = sprite, name = keybind label (unknown IDs -> nil struct).
    local NAME, ICON = { id = 2794 }, { id = 2802 }
    config.Param = { COMBATV2_ABILITY_NAME = NAME, COMBATV2_ABILITY_ICON = ICON }
    config.Struct = { FromID = function(sid)
        for i, sprite in ipairs(SPRITES) do
            if sid == 1000 + sprite then
                return { GetParamValue = function(_, p) return p == ICON and sprite or LABELS[i] end }
            end
        end
        return nil
    end }
    for _, m in ipairs({ "run/session", "view/cues", "view/overlay", "rotation/normalize", "game/gate", "run/locator", "run/input", "run/judge", "run/score", "game/keylabel", "game/actionbar", "game/backpack" }) do
        package.loaded[m] = nil
    end
    return require("run/session")
end

-- Trigger A, then S R E at ticks 3, 6, 9.
local function rotation()
    local steps = { { phase = "trigger", actions = { { kind = "ability", spriteID = 501, name = "A" } } } }
    for i = 2, 4 do
        steps[#steps + 1] = { phase = "timed", tick = (i - 1) * 3, actions = { { kind = "ability", spriteID = SPRITES[i], name = LABELS[i] } } }
    end
    return { id = "t", title = "Test rotation", steps = steps }
end

local function key(name) fire("KeyDown", { gameKey = KEYS[name], modifiers = 0, isRepeat = false }) end
-- The game reports a real cast (VarClient 4098) of the ability with this sprite.
local function cast(sprite) fire("VarTransmit", { var = { id = 4098 }, oldValue = -1, newValue = 1000 + sprite }) end
local function ticks(n) for _ = 1, n do fire("ServerLogic", {}) end end
local function report() return Mock.db["run_report"] or "" end
local function has(needle) return report():find(needle, 1, true) ~= nil end

function T.test_arm_outside_wars_fails()
    local Run = setup(nil, 159)
    local ok, msg = Run.Arm(rotation(), {})
    assert(ok == false and msg == "not at War's Retreat", tostring(msg))
    assert(Run.State() == "idle", "stays idle")
    key("A")
    assert(not has("press"), "idle handlers ignore input")
end

function T.test_arm_reports_missing_trigger()
    local Run = setup({ myBar({ [1] = Mock.slot("A", 999, 611, 988) }) })
    local ok, msg = Run.Arm(rotation(), {})
    assert(ok == false and msg:find("is not on your bars", 1, true), tostring(msg))
end

function T.test_full_run_logs_and_rearms()
    local Run = setup()
    assert(Run.Arm(rotation(), {}))
    assert(Run.State() == "armed" and has("[run] armed Test rotation"), report())
    key("A")
    assert(Run.State() == "armed", "the key press alone does not start (could be typing in chat)")
    ticks(1); cast(501)            -- trigger cast on tick 1 starts the run
    assert(Run.State() == "running", "running after the trigger cast")
    ticks(2); key("S")
    ticks(1); cast(502)            -- S ready on tick 4
    ticks(2); key("R")
    ticks(1); cast(503)
    ticks(5)
    Run.Save()
    assert(has("start tick0=0") and has("cast S icon=502 tick=4"), report())
    assert(has("hit S perfect 300pts 0ms tick=4") and has("hit R perfect 300pts 0ms tick=7") and has("  S: perfect 1, great 0, good 0, early 0, miss 0, avg 0ms"), "REPORT:\n" .. report())
    assert(has("miss E tick=12"), report())
    assert(has("end complete score="), report())
    local _, rearms = report():gsub("%[run%] armed Test rotation", "")
    assert(rearms == 2 and Run.State() == "armed", "re-armed after end")
end

-- Typing in a chat box sends the trigger's key without casting it (user report 2026-12-04): the run starts on
-- the trigger ability's cast only.
function T.test_typing_trigger_key_does_not_start()
    local Run = setup()
    assert(Run.Arm(rotation(), {}))
    for _ = 1, 3 do key("A"); key("S"); ticks(1) end
    assert(Run.State() == "armed", "key presses without a cast: still armed")
    cast(501)
    Run.Save()
    assert(Run.State() == "running" and has("start tick0=2"), report())
end

function T.test_leaving_aborts()
    local Run = setup()
    assert(Run.Arm(rotation(), {}))
    key("A")
    player.coordGrid = { x = 1, z = 1, level = 0, mapSquareX = 40, mapSquareZ = 40 }
    ticks(1)
    assert(has("end left"), report())
    assert(Run.State() == "idle", "stopped")
    local before = report()
    key("S"); ticks(3); Run.Save()
    assert(not report():find("press S", #before - 20, true), "idle after leaving: input ignored")
    local _, rearms = report():gsub("%[run%] armed", "")
    assert(rearms == 1, "no re-arm after leaving")
end

function T.test_relocate_on_trigger()
    local bar1 = myBar()
    local Run = setup({ bar1 })
    assert(Run.Arm(rotation(), {}))
    -- Player moves S (sprite 502) from slot 2 (key S) to slot 9 bound to F.
    bar1[2] = Mock.slot("S", -1, 647, 988)
    bar1[9] = Mock.slot("F", 502, 899, 988)
    bar1[5] = Mock.slot("", 505, 755, 988)
    local struct, param = config.Struct, config.Param -- Mock.install resets config: keep the fake ability lookup
    Mock.install({ bar1 }, { world = { region = false }, target = { player = player } })
    config.Struct, config.Param = struct, param
    key("A")
    ticks(1); cast(501); key("F")              -- far too early for S: only seen if F is relocated to S
    Run.Save()
    assert(has("miss S tick=1"), report())
end

function T.test_report_capped()
    local Run = setup()
    assert(Run.Arm(rotation(), {}))
    for _ = 1, 400 do Run.Log("filler") end
    Run.Save()
    local _, n = report():gsub("\n", "")
    assert(n + 1 == 300, "lines " .. (n + 1))
end

function T.test_test_rotation_built_from_bar()
    package.loaded["rotation/builtin"] = nil
    package.loaded["rotation/normalize"] = nil
    local slots = {}
    for n = 1, 14 do slots[n] = { index = n, key = "K" .. n, spriteID = 23725 + n } end
    slots[3].spriteID = -1 -- empty slot is skipped
    local raw = require("rotation/builtin").FromBar({ index = 1, slots = slots })
    local c, err = require("rotation/normalize").Normalize(raw)
    assert(c, err)
    assert(c.steps[1].phase == "trigger" and c.steps[1].actions[1].spriteID == 23726, "trigger = slot 1")
    assert(c.steps[1].actions[1].name == "K1", "named by keybind")
    assert(#c.steps == 7 and c.steps[2].actions[1].spriteID == 23727 and c.steps[3].actions[1].spriteID == 23729,
        "skips empty slot 3")
    assert(c.steps[7].tick == 18, "3 ticks apart")
    assert(require("rotation/builtin").FromBar(nil) == nil, "no bar -> nil")
end

function T.test_logs_every_press_with_clock()
    local Run = setup()
    assert(Run.Arm(rotation(), {}))
    key("A")
    fire("Logic", { logicTick = 100 })
    ticks(2)
    fire("Logic", { logicTick = 130 })
    key("S")
    Run.Save()
    assert(has("press S tick=2 logic=130"), report())
end

function T.test_logs_serverlogic_rate()
    local Run = setup()
    assert(Run.Arm(rotation(), {}))
    fire("Logic", { logicTick = 0 })
    ticks(3) -- three packets within the same 600 ms
    fire("Logic", { logicTick = 31 })
    ticks(1)
    Run.Save()
    assert(has("serverlogic burst=3"), report())
end

-- Squares drawn on the overlay canvas this frame (even while still fading in), counted by their top edge
-- bar: horizontal bars 3 px tall belong to a square's stroke (glow rings are 2 px); each square has two.
local function cueRects()
    local layer = Mock.top:GetChild(0, 4010)
    local cv = layer and Mock.childrenOfType(layer, "CANVAS")[1]
    if cv == nil then return {} end
    local out, bars = {}, {}
    for _, o in ipairs(cv.ops) do if o.kind == "rect" and o.h == 3 and o.w > 3 then bars[#bars + 1] = o end end
    for i = 1, #bars, 2 do out[#out + 1] = bars[i] end
    return out
end

function T.test_draws_cues_while_running_and_clears_on_leave()
    local Run = setup()
    assert(Run.Arm(rotation(), {}))
    fire("Draw", { timeDeltaSecs = 0.016 })
    assert(#cueRects() == 0, "no cues while armed")
    key("A"); ticks(1); cast(501)
    fire("Draw", { timeDeltaSecs = 0.016 })
    assert(#cueRects() == 2, "S (tick 3) and R (tick 6) both within the 6-tick look-ahead: " .. #cueRects())
    player.coordGrid = { x = 1, z = 1, level = 0, mapSquareX = 40, mapSquareZ = 40 }
    ticks(1)
    assert(Mock.top:GetChild(0, 4010) == nil, "overlay cleared after leaving")
    fire("Draw", { timeDeltaSecs = 0.016 })
    assert(Mock.top:GetChild(0, 4010) == nil, "idle: draw does nothing")
end

function T.test_draw_errors_are_logged_once()
    local Run = setup()
    assert(Run.Arm(rotation(), {}))
    key("A")
    local realNew = ui.Canvas.new
    ui.Canvas.new = function() error("boom in canvas") end
    fire("Draw", { timeDeltaSecs = 0.016 })
    fire("Draw", { timeDeltaSecs = 0.016 })
    ui.Canvas.new = realNew
    Run.Save()
    local _, n = report():gsub("draw error", "")
    assert(n == 1 and has("boom in canvas"), report())
    assert(has("draw frames arriving"), "first-frame line missing")
end

function T.test_session_cast_grades_step()
    local Run = setup()
    assert(Run.Arm(rotation(), {}))
    key("A")
    ticks(2); cast(501)  -- the trigger really cast on tick 2 (one tick later than assumed)
    ticks(2); key("S")
    ticks(1); cast(502)  -- tick 5: on time for the real trigger cast
    Run.Save()
    assert(has("hit S perfect 300pts 0ms tick=5"), report())
end

function T.test_session_cast_unknown_struct()
    local Run = setup()
    assert(Run.Arm(rotation(), {}))
    key("A")
    ticks(4)
    fire("VarTransmit", { var = { id = 4098 }, oldValue = -1, newValue = 42 })
    fire("VarTransmit", { var = { id = 7 }, oldValue = 1, newValue = 2 })
    Run.Save()
    assert(has("cast - icon=- tick=4") and not has("hit"), report())
    local _, n = report():gsub("%[run%] cast", "")
    assert(n == 1, "other vars are not logged")
end

-- In game a cast event can arrive just BEFORE the ServerLogic of its tick (seen 2026-12-04: R pressed
-- on tick 9 was logged as cast on tick 9). The cast tick comes from the clock, rounded.
function T.test_cast_before_its_serverlogic_counts_for_that_tick()
    local Run = setup()
    assert(Run.Arm(rotation(), {}))
    fire("Logic", { logicTick = 0 }); key("A")
    fire("Logic", { logicTick = 30 }); ticks(1); cast(501)
    fire("Logic", { logicTick = 60 }); ticks(1)
    fire("Logic", { logicTick = 90 }); ticks(1)
    fire("Logic", { logicTick = 100 }); key("S")
    fire("Logic", { logicTick = 119 }); cast(502) -- arrives before tick 4's ServerLogic
    fire("Logic", { logicTick = 120 }); ticks(1)
    Run.Save()
    assert(has("cast S icon=502 tick=4") and has("hit S perfect 258pts 200ms"), report())
end

-- P3 Task 3: effects + HUD in the run ----------------------------------------------

local function shownLabels()
    local layer = Mock.top:GetChild(0, 4010)
    local out = {}
    for _, l in ipairs(layer and Mock.childrenOfType(layer, "LABEL") or {}) do
        if not l.hidden then out[l.content] = l end
    end
    return out
end

function T.test_hit_shows_word_and_hud()
    local Run = setup()
    assert(Run.Arm(rotation(), {}))
    fire("Logic", { logicTick = 0 }); key("A")
    fire("Logic", { logicTick = 30 }); ticks(1); cast(501)
    fire("Logic", { logicTick = 90 }); ticks(2); key("S")
    fire("Logic", { logicTick = 120 }); ticks(1); cast(502)
    fire("Draw", { timeDeltaSecs = 0.016 })
    local l = shownLabels()
    assert(l["PERFECT"], "PERFECT word over S")
    assert(l["x1"] and l["COMBO"], "HUD combo")
    assert(l["300  100.0%  x1"], "HUD score line")
    local slotS = Run.View().locations["2:1"].primary
    assert(l["PERFECT"].pos.x == math.floor(slotS.x + slotS.w / 2 + 0.5) - 70, "word centred on slot S: " .. l["PERFECT"].pos.x)
    fire("Logic", { logicTick = 160 }) -- 0.8 s later: the word is gone, the HUD stays
    fire("Draw", { timeDeltaSecs = 0.016 })
    l = shownLabels()
    assert(l["PERFECT"] == nil and l["x1"], "word expired, HUD stays")
    assert(slotS ~= nil)
end

function T.test_armed_card_until_trigger()
    local Run = setup()
    assert(Run.Arm(rotation(), {}))
    fire("Draw", { timeDeltaSecs = 0.016 })
    local l = shownLabels()
    assert(l["Test rotation"] and l["Starts when you press A (A)"], "armed card shown")
    key("A"); ticks(1); cast(501)
    fire("Draw", { timeDeltaSecs = 0.016 })
    l = shownLabels()
    assert(l["Test rotation"] == nil and l["Starts when you press A (A)"] == nil, "card gone once running")
end

-- Final-review fixes (P3) ---------------------------------------------------------

function T.test_subscribed_once_at_load_never_changed()
    local Run = setup()
    local n = count("KeyDown") + count("ServerLogic") + count("Draw") + count("VarTransmit") + count("GameStateChanged")
    assert(n == 5, "subscribed at load: " .. n)
    assert(Run.Arm(rotation(), {}))
    key("A")
    player.coordGrid = { x = 1, z = 1, level = 0, mapSquareX = 40, mapSquareZ = 40 }
    ticks(1)
    Run.Disarm()
    local m = count("KeyDown") + count("ServerLogic") + count("Draw") + count("VarTransmit") + count("GameStateChanged")
    assert(m == 5 and Run.State() == "idle", "arm/leave/disarm never (un)subscribe: " .. m)
end

function T.test_logout_ends_run()
    local Run = setup()
    assert(Run.Arm(rotation(), {}))
    key("A")
    fire("Draw", { timeDeltaSecs = 0.016 })
    fire("GameStateChanged", { oldState = GameState.GAME, newState = GameState.LOGINSCREEN })
    Run.Save()
    assert(has("end left") and Run.State() == "idle", report())
    assert(Mock.top:GetChild(0, 4010) == nil, "overlay cleared")
    local _, rearms = report():gsub("%[run%] armed", "")
    assert(rearms == 1, "no re-arm after logout")
end

function T.test_combo_juice_and_milestone()
    local Run = setup()
    local steps = { { phase = "trigger", actions = { { kind = "ability", spriteID = 501, name = "A" } } } }
    for i = 2, 6 do
        steps[#steps + 1] = { phase = "timed", tick = (i - 1) * 3, actions = { { kind = "ability", spriteID = SPRITES[i], name = LABELS[i] } } }
    end
    assert(Run.Arm({ id = "t5", title = "Five", steps = steps }, {}))
    local logic = 0
    local function at(n) logic = logic + n; fire("Logic", { logicTick = logic }) end
    key("A"); at(30); ticks(1); cast(501)
    for i = 2, 6 do
        at(60); ticks(2); key(LABELS[i]); at(30); ticks(1); cast(SPRITES[i])
        if i == 2 then
            fire("Draw", { timeDeltaSecs = 0.016 })
            assert(shownLabels()["x1"].font == 72, "combo number pops on the first hit")
        end
    end
    fire("Draw", { timeDeltaSecs = 0.016 })
    local l = shownLabels()
    assert(l["5 COMBO!"], "milestone word at the 5th combo")
end

-- Sounds (user requests 2026-12-04): resources/perfect.ogg on every Perfect hit, resources/combo_breaker.ogg once
-- when a 5+ combo breaks; both loaded when armed. A missing resource is logged once per run.
function T.test_sounds()
    local Run = setup()
    local played, loads = {}, 0
    audio = { Play = function(res) played[#played + 1] = res.name; return {} end }
    local function res(name) return { name = name, Load = function() loads = loads + 1; return "success" end } end
    Plugin = { resources = { combo_breaker = res("combo_breaker"), perfect = res("perfect"), assist_tick = res("assist_tick") } }
    local steps = { { phase = "trigger", actions = { { kind = "ability", spriteID = 501, name = "A" } } } }
    for i = 2, 7 do
        steps[#steps + 1] = { phase = "timed", tick = (i - 1) * 3, actions = { { kind = "ability", spriteID = SPRITES[i], name = LABELS[i] } } }
    end
    steps[#steps + 1] = { phase = "timed", tick = 60, actions = { { kind = "ability", spriteID = 502, name = "S" } } } -- run goes on
    assert(Run.Arm({ id = "t6", title = "Six", steps = steps }, { assistTick = "off" }))
    assert(loads == 3, "all sounds loaded when armed: " .. loads)
    local logic = 0
    local function at(n) logic = logic + n; fire("Logic", { logicTick = logic }) end
    key("A"); at(30); ticks(1); cast(501)
    for i = 2, 6 do at(60); ticks(2); key(LABELS[i]); at(30); ticks(1); cast(SPRITES[i]) end
    assert(#played == 5 and played[1] == "perfect" and played[5] == "perfect", "perfect on each Perfect hit: " .. #played)
    for _ = 1, 10 do -- step 7 never pressed: missed (the report reaches the DB on Save)
        Run.Save()
        if has("miss D") then break end
        at(30); ticks(1)
    end
    assert(has("miss D") and Run.State() == "running", report())
    assert(#played == 6 and played[6] == "combo_breaker", "combo breaker once on the break: " .. #played)
    fire("Draw", { timeDeltaSecs = 0.016 })
    assert(shownLabels()["COMBO BREAKER"], "word shown")
    Run.Save()
    assert(not has("sound "), "nothing logged when sounds play")
    audio, Plugin = nil, nil
end

-- Assist tick (DDR option, user request 2026-12-04): a short tick the moment each step's square lands (its press
-- window opens, Castable), once per step; from resources/assist_tick.ogg, or a built-in click until the client
-- has seen that file. Off in settings: silent.
local function tickRun(opts, resources)
    local Run = setup()
    local played = {}
    audio = { Play = function(res) played[#played + 1] = { res = res, at = Run.Now() }; return {} end }
    Plugin = { resources = resources }
    id.Sound = { ACS_INTERFACE_CLICK = 4057 }
    assert(Run.Arm(rotation(), opts))
    local logic = 0
    key("A"); logic = 30; fire("Logic", { logicTick = logic }); ticks(1); cast(501)
    for _ = 1, 15 * 30 do -- 15 ticks of logic frames, no presses
        logic = logic + 1
        fire("Logic", { logicTick = logic })
        if logic % 30 == 0 then ticks(1) end
    end
    audio, Plugin = nil, nil
    return played, Run
end

function T.test_assist_tick()
    local tick = { name = "assist_tick" }
    local played = tickRun({}, { assist_tick = tick })
    local ticksAt = {}
    for _, p in ipairs(played) do if p.res == tick then ticksAt[#ticksAt + 1] = p.at end end
    assert(#ticksAt == 3, "one tick per step: " .. #ticksAt)
    for i, at in ipairs(ticksAt) do
        local want = i * 3 -- steps at ticks 3, 6, 9 after the trigger cast at tick 1: press windows 3, 6, 9
        assert(at >= want and at < want + 0.05, "tick " .. i .. " on time: " .. at)
    end
    local fallback = tickRun({}, {})
    assert(#fallback == 3 and fallback[1].res == 4057, "built-in click when the file isn't loaded")
    assert(#tickRun({ assistTick = "off" }, { assist_tick = tick }) == 0, "off: no ticks")
end

function T.test_missing_sound_logged_once()
    local Run = setup()
    audio = { Play = function() return {} end }
    Plugin = { resources = { ribbon = {} } }
    assert(Run.Arm(rotation(), {}))
    local logic = 0
    local function at(n) logic = logic + n; fire("Logic", { logicTick = logic }) end
    key("A"); at(30); ticks(1); cast(501)
    for i = 2, 3 do at(60); ticks(2); key(LABELS[i]); at(30); ticks(1); cast(SPRITES[i]) end
    Run.Save()
    local _, n = report():gsub("sound perfect no resource; resources: ribbon", "")
    assert(n == 1, "logged once: " .. n)
    audio, Plugin = nil, nil
end

function T.test_combo_test_rotation_from_bar()
    package.loaded["rotation/builtin"] = nil
    package.loaded["rotation/normalize"] = nil
    local keys = { "A", "S", "R", "E", "F", "G", "D", "T", "Q", "W", "2" }
    local slots = {}
    for n = 1, 14 do slots[n] = { index = n, key = keys[n] or "", spriteID = keys[n] and (23725 + n) or -1, objID = -1 } end
    slots[11].spriteID, slots[11].objID = -1, 48951 -- vuln bomb on key 2: seen in game with icon -1 + item ID
    slots[10].objID = 52581 -- ammo swap on W is an item too (icon 20914 + item ID)
    local TestRotation = require("rotation/builtin")
    local raw = TestRotation.Combo({ index = 1, slots = slots })
    local c, err = require("rotation/normalize").Normalize(raw)
    assert(c, err)
    assert(c.id == "test-combo" and c.steps[1].phase == "trigger" and c.steps[1].actions[1].name == "A", "trigger A")
    local function names(step) local out = {}
        for _, a in ipairs(step.actions) do out[#out + 1] = a.name end
        return table.concat(out, "+")
    end
    local want = { { 3, "S" }, { 6, "W+R" }, { 9, "E" }, { 12, "2+F" }, { 15, "G" }, { 18, "D" } }
    for i, w in ipairs(want) do
        local step = c.steps[i + 1]
        assert(step.tick == w[1] and names(step) == w[2], "step " .. i .. ": " .. tostring(step.tick) .. " " .. names(step))
    end
    local bomb = c.steps[5].actions[1]
    assert(bomb.kind == "item" and bomb.objID == 48951, "vuln bomb is an item")
    assert(c.steps[3].actions[1].kind == "item" and c.steps[3].actions[1].objID == 52581, "ammo swap is an item")
    slots[10].key = "X"
    local none, missing = TestRotation.Combo({ index = 1, slots = slots })
    assert(none == nil and missing == "W", "missing keys reported: " .. tostring(missing))
    -- Keys on other bars count too (the vuln bomb may live on bar 4).
    slots[10].key = "W"
    slots[11].key = ""
    local bar4 = { index = 4, slots = { { index = 3, key = "2", spriteID = 14520, objID = 48951 } } }
    local multi = TestRotation.Combo({ { index = 1, slots = slots }, bar4 })
    assert(multi and multi.steps[5].actions[1].objID == 48951, "key 2 found on bar 4")
end

function T.test_arm_accepts_parsed_target_key()
    local Run = setup()
    local raw = rotation()
    raw.steps[2].actions = { { kind = "target", name = "tc" } }
    assert(Run.Arm(raw, { targetKey = { key = "G", shift = false, ctrl = false, alt = false } }))
    key("A"); cast(501); ticks(1)
    key("G"); Run.Save()
    assert(has("press G+target"), "G counts as the target key: " .. report())
end

function T.test_result_callback_on_end()
    local Run = setup()
    local got = {}
    Run.OnResult(function(r) got[#got + 1] = r end)
    assert(Run.Arm(rotation(), {}))
    key("A"); ticks(1); cast(501)
    ticks(2); key("S"); ticks(1); cast(502)
    ticks(12)
    assert(#got == 1, "one result: " .. #got)
    assert(got[1].title == "Test rotation" and got[1].rows[1].name == "S" and got[1].rows[1].perfect == 1, "summary")
    Run.Disarm() -- armed again, nothing judged since: no second result
    assert(#got == 1, "no result for an unjudged re-arm")
    Run.OnResult(nil)
end

function T.test_hud_bar_option()
    local function hudX(hud)
        local Run = setup()
        require("view/overlay").PlayerSpot = function() return 100, 200 end
        assert(Run.Arm(rotation(), { hud = hud }))
        fire("Logic", { logicTick = 0 }); key("A")
        fire("Logic", { logicTick = 30 }); ticks(1); cast(501)
        fire("Logic", { logicTick = 90 }); ticks(2); key("S")
        fire("Logic", { logicTick = 120 }); ticks(1); cast(502)
        fire("Draw", { timeDeltaSecs = 0.016 })
        local l = shownLabels()["x1"]
        assert(l, "HUD shown (" .. hud .. ")")
        return l.pos.x
    end
    assert(hudX("player") ~= hudX("bar"), "bar option ignores the player spot")
end

-- Clicks are logged like key presses (a Rapid Fire run clicked by mouse, 2026-12-04, left no trace of them).
function T.test_clicks_logged()
    local Run = setup()
    assert(Run.Arm(rotation(), {}))
    local static = id.Component.TOPLEVEL_V2_COMBAT_BAR__GRAPHIC_2 % 65536
    local function native(fields) local u = newproxy(true); getmetatable(u).__index = fields; return u end
    fire("MiniMenuEntrySelected", { entry = native({ verbText = "Activate", componentData = native({
        component = native({ interfaceID = 1430, staticID = static, categoryID = -1, dynamicID = -1 }) }) }) })
    Run.Save()
    assert(has("click S verb=Activate comp=1430:" .. static .. ":-1:-1 tick="), report())
    fire("MiniMenuEntrySelected", { entry = { verbText = "Walk here" } })
    Run.Save()
    assert(has("click - verb=Walk here comp=- tick="), report())
end

-- Frame cost: every run's end logs frame-time stats from Draw's timeDeltaSecs, split armed / running.
function T.test_frame_stats_logged_at_end()
    local Run = setup()
    assert(Run.Arm(rotation(), {}))
    fire("Draw", { timeDeltaSecs = 0.016 })
    key("A"); ticks(1); cast(501)
    fire("Draw", { timeDeltaSecs = 0.020 })
    fire("Draw", { timeDeltaSecs = 0.040 })
    ticks(14)
    Run.Save()
    assert(has("end ") and has("frames armed n=1 avg=16.0ms (63fps) worst=16.0ms slow=0 | running n=2 avg=30.0ms"),
        report())
end

return T
