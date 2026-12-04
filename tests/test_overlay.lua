---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch
local Mock = require("mock_api")
local T = {}

local function load()
    Mock.install({})
    package.loaded["view/overlay"] = nil
    return require("view/overlay")
end

local function cue(x) return { x = x, y = 980, w = 30, h = 30, rgba = { 1, 0, 0, 1 }, thickness = 2 } end

local function canvasOf() return Mock.childrenOfType(Mock.top:GetChild(0, 4010), "CANVAS")[1] end
local function opsOf(kind)
    local out = {}
    for _, o in ipairs(canvasOf().ops) do if o.kind == kind then out[#out + 1] = o end end
    return out
end

function T.test_render_survives_layer_loss()
    local O = load()
    O.DrawCues({ cue(1), cue(2) })
    Mock.top:DeleteAll() -- interface reload killed the layer
    O.DrawCues({ cue(5) })
    assert(Mock.top:GetChild(0, 4010) and canvasOf(), "layer and canvas rebuilt")
    assert(#opsOf("rect") == 4, "one square drawn on the new canvas")
end

-- A square is a rounded ring drawn OUTSIDE the box: four edge bars + triangle fans in the corners.
function T.test_square_is_rounded_outside_stroke()
    local O = load()
    local c = cue(100)
    c.y, c.thickness, c.radius = 200, 3, 2
    O.DrawCues({ c })
    local rects = opsOf("rect")
    assert(#rects == 4, "four edge bars: " .. #rects)
    local top = rects[1]
    assert(top.x == 102 and top.y == 197 and top.w == 26 and top.h == 3, "top bar above the box, between corners")
    local left = rects[3]
    assert(left.x == 97 and left.y == 202 and left.w == 3 and left.h == 26, "left bar outside the box")
    local tris = opsOf("tri")
    assert(#tris >= 16, "corner fans: " .. #tris)
    for _, t in ipairs(tris) do
        for i = 1, 6, 2 do
            local x, y = t.pts[i], t.pts[i + 1]
            assert(x >= 95 and x <= 135 and y >= 195 and y <= 235, "corner points within radius 5 of the box")
        end
    end
    assert(#Mock.childrenOfType(Mock.top:GetChild(0, 4010), "RECTANGLE") == 0, "no rectangle components")
end

function T.test_clear_removes_layer()
    local O = load()
    O.DrawCues({ cue(1) })
    O.Clear()
    assert(Mock.top:GetChild(0, 4010) == nil, "layer removed")
end

function T.test_badge_text()
    local O = load()
    local c = cue(10)
    c.badge = "S"
    O.DrawCues({ c })
    local labels = Mock.childrenOfType(Mock.top:GetChild(0, 4010), "LABEL")
    assert(#labels == 1 and labels[1].content == "S", "badge label")
end

function T.test_ghosts_drawn_behind_cue()
    local O = load()
    local c = cue(10)
    c.ghosts = { { x = 7, y = 977, w = 36, h = 36, rgba = { 1, 0, 0, 0.3 }, thickness = 2, radius = 5, fx = "glow" },
                 { x = 13, y = 942, w = 24, h = 36, fx = "trail", gradient = { top = { 1, 0, 0, 0 }, bottom = { 1, 0, 0, 0.35 } } } }
    O.DrawCues({ c })
    local ops = canvasOf().ops
    assert(ops[1].kind == "rect" and ops[1].x == 12 and ops[1].y == 975 and ops[1].col.w == 0.3, "glow ring first")
    local grad
    for i, o in ipairs(ops) do if o.kind == "gradientV" then grad = i end end
    assert(grad and ops[grad].x == 13 and ops[grad].top.w == 0 and ops[grad].bottom.w == 0.35, "trail gradient")
    assert(ops[#ops].col.w == 1, "the square is drawn last (on top)")
    O.DrawCues({ cue(10) })
    assert(canvasOf().clears >= 1 and #opsOf("gradientV") == 0, "cleared every frame")
    assert(canvasOf().clickthrough == true and canvasOf().enabled == false, "inert canvas")
end

-- Effects + HUD (P3 Task 3) -------------------------------------------------------

local function labels()
    local out = {}
    for _, l in ipairs(Mock.childrenOfType(Mock.top:GetChild(0, 4010), "LABEL")) do
        if not l.hidden then out[l.content] = l end
    end
    return out
end

function T.test_effects_drawn_on_top_and_shake_moves_cues()
    local O = load()
    local fx = {
        { kind = "ring", x = 590, y = 970, w = 50, h = 50, rgba = { 0.2, 1, 0.5, 0.5 }, thickness = 3, radius = 2 },
        { kind = "spark", x = 640, y = 990, w = 4, h = 4, rgba = { 0.2, 1, 0.5, 0.8 } },
        { kind = "word", cx = 615, y = 948, text = "PERFECT", rgba = { 0.2, 1, 0.5, 1 } },
    }
    O.DrawCues({ cue(10) }, { effects = fx, shake = 2 })
    local ops = canvasOf().ops
    assert(ops[1].kind == "rect" and ops[1].x == 10 + 2, "cue shifted by the shake: " .. ops[1].x)
    local spark
    for _, o in ipairs(ops) do if o.kind == "rect" and o.x == 640 and o.w == 4 then spark = o end end
    assert(spark and spark.col.w == 0.8, "spark drawn")
    local word = labels()["PERFECT"]
    assert(word and word.colour.w == 1, "word label")
    O.DrawCues({ cue(10) }, { effects = { fx[3] } })
    O.DrawCues({}, { effects = { fx[3] } })
    assert(#Mock.childrenOfType(Mock.top:GetChild(0, 4010), "LABEL") == 1, "word label reused")
    O.DrawCues({}, {})
    assert(labels()["PERFECT"] == nil, "hidden when the effect ends")
end

function T.test_hud_text()
    local O = load()
    O.DrawCues({}, { hud = { points = 12300, combo = 7, multiplier = 2, accuracy = 93, x = 700, y = 950 } })
    local l = labels()
    assert(l["x7"] and l["COMBO"] and l["12,300  93.0%  x2"], "combo, label, score line")
    O.DrawCues({}, { hud = { points = 0, combo = 0, multiplier = 1, accuracy = nil, x = 700, y = 950 } })
    l = labels()
    assert(l["x7"] == nil and l["x0"] == nil and l["0  -  x1"], "no combo number at 0; accuracy dash")
    -- Combo breaker: drawn even at combo 0, bottom-aligned where the combo number sits.
    O.DrawCues({}, { hud = { points = 0, combo = 0, multiplier = 1, x = 700, y = 950,
                             breaker = { text = "COMBO BREAKER", rgba = { 1, 0.3, 0.3, 1 }, pop = true, dx = 2 } } })
    local b = labels()["COMBO BREAKER"]
    assert(b and b.colour.x == 1 and b.pos.y + b.sizeArgs[2] == 950 - 6 and b.pos.x == 702, "breaker word at the combo spot")
end

-- P3 Task 4: target box / TC spot, armed card, trigger pulse ------------------------

local BAR1 = { index = 1, slots = { { index = 1, x = 400, y = 1000, w = 30, h = 30, key = "A" } } }
local function dummies()
    return { Mock.npc(1, "Training dummy", 5, 0),
             Mock.npc(2, "Training dummy", 0, 5, { minimum = { x = 1, y = 0, z = 2 }, maximum = { x = 3, y = 5, z = 4 } }) }
end
local function loadTarget(panelName)
    Mock.install({}, { target = { panelName = panelName, npcs = dummies() } })
    package.loaded["view/overlay"] = nil
    return require("view/overlay")
end

function T.test_tc_spot_when_no_target()
    local O = loadTarget(nil)
    local p = O.TargetPlace({ bars = { BAR1 }, lastTargetUid = 2 })
    assert(p.where == "tc" and p.x == 400 and p.y == 952 and p.w == 30 and p.tag == "TC", "TC spot above slot 1")
    local none = O.TargetPlace({ bars = {} })
    assert(none == nil, "no bar, no place")
end

function T.test_box_on_attacked_target()
    local O = loadTarget("Training dummy")
    local p = O.TargetPlace({ bars = { BAR1 }, lastTargetUid = 2, tabbedSinceAttack = false })
    assert(p.where == "target" and p.x == 10 and p.y == 20 and p.w == 20 and p.h == 20, "box around NPC 2's bounds")
    local gone = O.TargetPlace({ bars = { BAR1 }, lastTargetUid = 77 })
    assert(gone.where == "tc", "attacked NPC not found -> TC spot")
end

function T.test_tab_hides_box()
    local O = loadTarget("Training dummy")
    local p = O.TargetPlace({ bars = { BAR1 }, lastTargetUid = 2, tabbedSinceAttack = true })
    assert(p.where == "tc", "after Tab the box can't follow the target")
end

function T.test_placeholder_name_means_no_target()
    local O = loadTarget("Tap to find target")
    local p = O.TargetPlace({ bars = { BAR1 }, lastTargetUid = 2 })
    assert(p.where == "tc", "placeholder name = no target")
end

local function armedView(setupIndex)
    local function A(name, sprite) return { kind = "ability", name = name, spriteID = sprite, key = name } end
    return {
        bars = { BAR1 },
        rotation = { title = "Necro opener", steps = {
            { index = 1, phase = "setup", actions = { A("Conjure army", 1) } },
            { index = 2, phase = "setup", actions = { { kind = "text", name = "Enter portal" } } },
            { index = 3, phase = "setup", actions = { A("Life transfer", 2) } },
            { index = 4, phase = "trigger", actions = { { kind = "ability", name = "Touch of Death", key = "4:1" } } } } },
        judge = { setupIndex = setupIndex },
        locations = { ["4:1"] = { primary = { where = "bar", x = 400, y = 1000, w = 30, h = 30, label = "A" } } },
    }
end

function T.test_armed_card_lines()
    local O = load()
    local card = O.ArmedCard(armedView(2), 0)
    assert(card.lines[1] == "Necro opener", "title: " .. card.lines[1])
    assert(card.lines[2] == "[x] Conjure army", "done: " .. card.lines[2])
    assert(card.lines[3] == "> Enter portal", "current (text reminder): " .. card.lines[3])
    assert(card.lines[4] == "[ ] Life transfer", "later: " .. card.lines[4])
    assert(card.lines[5] == "Starts when you press Touch of Death (A)", "trigger line: " .. card.lines[5])
    local first = O.ArmedCard(armedView(1), 0)
    assert(first.lines[2] == "> Conjure army", "nothing done yet")
end

function T.test_trigger_pulse_thickness()
    local O = load()
    local c0 = O.ArmedCard(armedView(1), 0)
    local c1 = O.ArmedCard(armedView(1), 0.5)
    assert(c0.pulse.x == 400 and c0.pulse.thickness == 2, "t=0 -> 2")
    assert(c1.pulse.thickness == 4, "t=0.5 -> 4")
    assert(O.ArmedCard(armedView(1), 1).pulse.thickness == 2, "1 Hz")
end

function T.test_armed_card_drawn()
    local O = load()
    O.DrawCues({}, { card = O.ArmedCard(armedView(2), 0) })
    local l = labels()
    assert(l["Necro opener"] and l["Starts when you press Touch of Death (A)"], "card lines drawn")
    assert(l["Necro opener"].pos.y < l["Starts when you press Touch of Death (A)"].pos.y, "title on top")
    assert(l["Starts when you press Touch of Death (A)"].pos.y < 1000, "above the bar")
    local bars = 0
    for _, o in ipairs(canvasOf().ops) do if o.kind == "rect" and o.h == 2 then bars = bars + 1 end end
    assert(bars == 2, "pulse ring drawn (2 px at t=0)")
end

function T.test_tc_tag_drawn_in_cue()
    local O = load()
    local c = cue(400)
    c.tag = "TC"
    O.DrawCues({ c })
    assert(labels()["TC"], "TC label on the spot")
end

-- Final-review fixes (P3) ---------------------------------------------------------

function T.test_pooled_labels_reset_alignment_and_shadow()
    local O = load()
    local word = { kind = "word", cx = 615, y = 948, text = "PERFECT", rgba = { 0.2, 1, 0.5, 1 } }
    local hud = { points = 300, combo = 1, multiplier = 1, accuracy = 100, x = 700, y = 950 }
    O.DrawCues({}, { effects = { word }, hud = hud })
    O.DrawCues({}, { hud = hud }) -- the word expired: the HUD labels move into its pool slots
    local l = labels()
    assert(l["x1"].alignHorizontal == "TOPLEFT" and l["x1"].isShadowed == true, "combo: left-aligned, shadowed")
    assert(l["COMBO"].alignHorizontal == "TOPLEFT" and l["COMBO"].isShadowed == false, "COMBO: no stale shadow")
end

function T.test_note_drawn_beside_cue()
    local O = load()
    local c = cue(400)
    c.note = "skip if already equipped"
    O.DrawCues({ c })
    local n = labels()["skip if already equipped"]
    assert(n and n.pos.x > 400 + 30, "note to the right of the square")
end

-- More juice -----------------------------------------------------------------------

function T.test_beam_and_word_pop_shake()
    local O = load()
    O.DrawCues({}, { effects = {
        { kind = "beam", x = 603, y = 908, w = 24, h = 70, gradient = { top = { 0.2, 1, 0.5, 0 }, bottom = { 0.2, 1, 0.5, 0.7 } } },
        { kind = "word", cx = 615, y = 948, text = "PERFECT", rgba = { 0.2, 1, 0.5, 1 }, pop = true, dx = 3 } } })
    local grads = {}
    for _, o in ipairs(canvasOf().ops) do if o.kind == "gradientV" then grads[#grads + 1] = o end end
    assert(#grads == 1 and grads[1].x == 603 and grads[1].bottom.w == 0.7, "beam drawn")
    local w = labels()["PERFECT"]
    assert(w.font == 24, "popped word uses the big font")
    local shakenX = w.pos.x
    O.DrawCues({}, { effects = { { kind = "word", cx = 615, y = 948, text = "PERFECT", rgba = { 0.2, 1, 0.5, 1 }, pop = false, dx = 0 } } })
    local settled = labels()["PERFECT"]
    assert(settled.font == 19 and shakenX == settled.pos.x + 3, "settled font; shake moved it 3 px")
end

function T.test_combo_number_big_pop_shake_flash()
    local O = load()
    local function hud(fx) local h = { points = 1500, combo = 5, multiplier = 2, accuracy = 100, x = 700, y = 950 }
        for k, v in pairs(fx or {}) do h[k] = v end
        return h
    end
    O.DrawCues({}, { hud = hud() })
    local n = labels()["x5"]
    assert(n.font == 48 and n.alignVertical == "BOTTOMRIGHT", "big combo number, grows upwards from a baseline")
    local x0 = n.pos.x
    O.DrawCues({}, { hud = hud({ pop = 1, dx = -2 }) })
    n = labels()["x5"]
    assert(n.font == 72 and n.pos.x == x0 - 2, "pop + shake")
    O.DrawCues({}, { hud = hud({ pop = 2, flash = { 1, 0.29, 0.29, 1 } }) })
    n = labels()["x5"]
    assert(n.font == 90 and n.colour.y == 0.29, "milestone pop; combo-break flash colour")
end

-- HUD next to the player model ------------------------------------------------------

local function loadPlayer(player)
    Mock.install({}, { target = { player = player } })
    package.loaded["view/overlay"] = nil
    return require("view/overlay")
end

function T.test_player_spot_right_of_model()
    local O = loadPlayer({ position = { x = 5, y = 0, z = 5 },
                           aabb = { minimum = { x = 4, y = 0, z = 4 }, maximum = { x = 6, y = 2, z = 6 } } })
    local x, y = O.PlayerSpot()
    assert(x == 60 + 24 and y == 50, "right edge + 24 px, model's vertical middle: " .. tostring(x) .. "," .. tostring(y))
end

function T.test_player_spot_without_bounds_or_offscreen()
    local O = loadPlayer({ position = { x = 5, y = 0, z = 5 } })
    local x, y = O.PlayerSpot()
    assert(x == 50 + 40 and y == 50 - 60, "from the feet position: " .. tostring(x) .. "," .. tostring(y))
    ScreenConvert.Vector3ToScreen = function() return nil end
    assert(O.PlayerSpot() == nil, "off-screen -> nil")
    local none = loadPlayer(nil)
    Player.GetEntity = function() return nil end
    assert(none.PlayerSpot() == nil, "no player -> nil")
end

-- Next-ability marker: a faint white dashed border just outside the slot (not the moving square), static under shake.
function T.test_next_slot_dashed_border()
    local O = load()
    local c = cue(100)
    c.y = 500 -- square still falling
    c.next, c.slot = true, { x = 600, y = 980, w = 30, h = 30 }
    O.DrawCues({ c }, { shake = 3 })
    local rects = opsOf("rect")
    local dashes = {}
    for _, r in ipairs(rects) do
        if r.col.x == 1 and r.col.y == 1 and r.col.z == 1 then dashes[#dashes + 1] = r end
    end
    assert(#dashes >= 8, "several dashes: " .. #dashes)
    for _, d in ipairs(dashes) do
        assert(d.col.w > 0 and d.col.w < 1, "lower opacity")
        assert(d.x >= 594 and d.x + d.w <= 636 and d.y >= 974 and d.y + d.h <= 1016, "around the slot, unshaken")
        assert(not (d.x >= 600 and d.x + d.w <= 630 and d.y >= 980 and d.y + d.h <= 1010), "outside the icon")
    end
    O.DrawCues({ cue(100) })
    for _, r in ipairs(opsOf("rect")) do assert(not (r.col.x == 1 and r.col.y == 1 and r.col.z == 1), "no border without next") end
end

return T
