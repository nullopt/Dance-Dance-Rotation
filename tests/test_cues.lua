---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch, missing-fields
local T = {}

local function load()
    for _, m in ipairs({ "view/cues", "run/judge", "rotation/normalize" }) do package.loaded[m] = nil end
    return require("view/cues"), require("run/judge"), require("rotation/normalize")
end

local SLOT = { where = "bar", bar = 1, slot = 2, x = 600, y = 980, w = 30, h = 30 }

-- A running view: trigger at tick 0, one timed step at tick 13 -> castable at 13 (lands and turns
-- green at 13, green until 14).
local function view(stepExtra)
    local Cues, Judge, Rotation = load()
    local timed = { phase = "timed", tick = 13, actions = { { kind = "ability", spriteID = 2, name = "S" } } }
    for k, v in pairs(stepExtra or {}) do timed[k] = v end
    local c = assert(Rotation.Normalize({ id = "t", title = "t", steps = {
        { phase = "trigger", actions = { { kind = "ability", spriteID = 1, name = "A" } } }, timed } }))
    local locations = { ["1:1"] = { primary = { where = "bar", bar = 1, slot = 1, x = 564, y = 980, w = 30, h = 30 } },
                        ["2:1"] = { primary = SLOT, alts = { SLOT } } }
    locations["1:1"].alts = { locations["1:1"].primary }
    local j = Judge.new(c, locations)
    j:Cast(1, 1) -- trigger cast: rotation tick 0 on tick 1
    return Cues, { rotation = c, judge = j, locations = locations, bars = {} }
end

local function one(Cues, v, now, opts)
    local o = { style = "shrink", lookAhead = 3, palette = "default" }
    for k, x in pairs(opts or {}) do o[k] = x end
    local list = Cues.Compute(v, now, o)
    return list[1], #list
end

local function near(a, b) return math.abs(a - b) <= 1 end
local function sameColour(c, rgba) return near(c[1] * 100, rgba[1] * 100) and near(c[2] * 100, rgba[2] * 100) and near(c[3] * 100, rgba[3] * 100) end

function T.test_shrink_size_over_time()
    local Cues, v = view()
    local c = one(Cues, v, 10)
    assert(c.w == 105 and c.h == 105, "start 3.5x: " .. c.w)
    assert(near(c.x + c.w / 2, 615) and near(c.y + c.h / 2, 995), "centred")
    c = one(Cues, v, 11.5)
    assert(c.w == 68, "halfway: " .. c.w)
    c = one(Cues, v, 12.9)
    assert(c.w > 30 and not sameColour(c.rgba, { 0.22, 1, 0.53 }), "still moving: not green yet")
    c = one(Cues, v, 13)
    assert(c.w == 30 and c.x == 600 and c.y == 980, "lands exactly when Perfect opens")
    assert(sameColour(c.rgba, { 0.22, 1, 0.53 }), "green on contact")
    c = one(Cues, v, 14)
    assert(c.w == 30, "stays slot-sized when late")
end

function T.test_drop_position_over_time()
    local Cues, v = view()
    -- Constant fall speed: 60 px per tick, so the height is 60 x look-ahead (3 ticks here -> 180 px).
    local c = one(Cues, v, 10, { style = "drop" })
    assert(c.y == 800 and c.x == 600 and c.w == 30, "starts 180 px above the slot: " .. c.y)
    assert(c.rgba[4] == 0, "invisible at start")
    c = one(Cues, v, 10.6, { style = "drop" })
    assert(near(c.rgba[4] * 100, 50), "fading in: " .. c.rgba[4])
    c = one(Cues, v, 11.5, { style = "drop" })
    assert(c.y == 890 and c.rgba[4] == 1, "halfway, fully visible: " .. c.y)
    c = one(Cues, v, 13, { style = "drop" })
    assert(c.y == 980 and c.rgba[4] == 1, "on slot when Perfect opens")
    c = one(Cues, v, 7, { style = "drop", lookAhead = 6 })
    assert(c and c.y == 620, "look-ahead 6: appears 6 ticks early, 360 px up")
    c = one(Cues, v, 12, { style = "drop", lookAhead = 6 })
    assert(c.y == 920, "same speed: 1 tick before landing is 60 px up: " .. c.y)
end

function T.test_colour_phases()
    local Cues, v = view()
    local start = one(Cues, v, 10)
    assert(sameColour(start.rgba, { 1, 0.29, 0.29 }) and start.thickness == 3, "red at start")
    local mid = one(Cues, v, 11.5)
    assert(near(mid.rgba[2] * 100, 0.29 * 100 + (0.62 - 0.29) * 100 * 0.5), "red->orange mix (halfway)")
    for _, now in ipairs({ 13, 13.4, 13.8 }) do
        local g = one(Cues, v, now)
        assert(sameColour(g.rgba, { 0.22, 1, 0.53 }) and g.thickness == 3, "green in perfect window, same thickness at " .. now)
    end
    local edge = one(Cues, v, 14.1)
    assert(not sameColour(edge.rgba, { 0.22, 1, 0.53 }) and edge.thickness == 3, "second tick is not green")
    local late = one(Cues, v, 14.5)
    local k = 0.5
    assert(near(late.rgba[2] * 100, (0.62 + (0.29 - 0.62) * k) * 100) and late.thickness == 3, "orange->red mix")
    local _, n = one(Cues, v, 15)
    assert(n == 0, "gone at T+1")
end

function T.test_colourblind_palette()
    local Cues, v = view()
    assert(sameColour(one(Cues, v, 10, { palette = "colourblind" }).rgba, { 0.25, 0.45, 1 }), "blue at start")
    assert(sameColour(one(Cues, v, 13, { palette = "colourblind" }).rgba, { 1, 1, 1 }), "white when perfect")
    assert(sameColour(one(Cues, v, 12.99, { palette = "colourblind" }).rgba, { 1, 0.85, 0.2 }), "yellow just before perfect")
end

function T.test_not_shown_before_lookahead()
    local Cues, v = view()
    local _, n = one(Cues, v, 9.9)
    assert(n == 0, "not before t - lookAhead")
end

function T.test_badges_and_notes()
    local Cues, v = view({ mod = "stall", note = "at 2+ stacks" })
    local c = one(Cues, v, 12)
    assert(c.badge == "S" and c.note == "at 2+ stacks", "badge/note")
end

function T.test_hit_action_disappears()
    local Cues, v = view()
    v.judge:Cast(2, 14)
    local _, n = one(Cues, v, 14.1)
    assert(n == 0, "judged action no longer cued")
end

function T.test_target_uses_target_place()
    local Cues, Judge, Rotation = load()
    local c = assert(Rotation.Normalize({ id = "t", title = "t", steps = {
        { phase = "trigger", actions = { { kind = "ability", spriteID = 1, name = "A" } } },
        { phase = "timed", tick = 3, actions = { { kind = "target", name = "tc" } } } } }))
    local trig = { where = "bar", bar = 1, slot = 1, x = 564, y = 980, w = 30, h = 30 }
    local locations = { ["1:1"] = { primary = trig, alts = { trig } }, ["2:1"] = { primary = { where = "target" }, alts = { { where = "target" } } } }
    local j = Judge.new(c, locations)
    j:Cast(1, 1) -- trigger cast: rotation tick 0 on tick 1
    local list = Cues.Compute({ rotation = c, judge = j, locations = locations }, 3.2,
        { style = "shrink", lookAhead = 3, palette = "default",
          targetPlace = function() return { where = "tc", x = 564, y = 932, w = 30, h = 30 } end })
    assert(list[1] and list[1].x == 564 and list[1].y == 932, "cue at TC spot")
end

-- Visibility: trail + glow (user request 2026-12-04) -------------------------------

local function ghostsOf(c, fx)
    local out = {}
    for _, g in ipairs(c.ghosts or {}) do if g.fx == fx then out[#out + 1] = g end end
    return out
end

function T.test_trail_while_moving()
    local Cues, v = view()
    -- Drop: one gradient bar above the square, like listing/logo.html (.drop::before), scaled to a 30 px slot.
    local c = one(Cues, v, 11.5, { style = "drop" })
    local trail = ghostsOf(c, "trail")
    assert(#trail == 1 and trail[1].gradient, "one gradient trail: " .. #trail)
    local t = trail[1]
    assert(t.x == c.x + 3 and t.w == c.w - 6, "inset 3 px each side")
    assert(t.y + t.h == c.y - 2 and t.h == 36, "36 px tall, 2 px above the square: " .. t.y .. "+" .. t.h)
    assert(t.gradient.top[4] == 0 and near(t.gradient.bottom[4] * 100, 35), "transparent -> 35% colour")
    assert(sameColour(t.gradient.bottom, c.rgba), "square's colour")
    -- Shrink: outline ghosts outside the square.
    local shrink = ghostsOf(one(Cues, v, 11.5), "trail")
    assert(#shrink == 4 and shrink[1].w > one(Cues, v, 11.5).w and not shrink[1].gradient, "shrink trail: larger ghosts")
    assert(#ghostsOf(one(Cues, v, 13.2, { style = "drop" }), "trail") == 0, "no trail once landed")
end

function T.test_glow_rings()
    local Cues, v = view()
    local c = one(Cues, v, 13)
    assert(c.radius == 2, "rounded corners (inner radius 2)")
    local glow = ghostsOf(c, "glow")
    assert(#glow == 5, "four outer rings + one inner: " .. #glow)
    -- Strokes are drawn outside each box: the main 3 px stroke covers 0..3 px out, rings follow from 3 px.
    for i, d in ipairs({ 3, 5, 7, 9 }) do
        assert(glow[i].x == c.x - d and glow[i].w == c.w + 2 * d and glow[i].radius == 2 + d, "outer ring " .. i)
        if i > 1 then assert(glow[i].rgba[4] < glow[i - 1].rgba[4], "fainter outwards") end
    end
    assert(glow[5].x == c.x + 4 and glow[5].w == c.w - 8 and glow[5].radius == 0 and glow[5].rgba[4] < 1, "inner ring")
    local approaching = ghostsOf(one(Cues, v, 12), "glow")
    assert(approaching[1].rgba[4] < glow[1].rgba[4], "glow stronger when green")
end

-- Next-ability marker (user request 2026-12-04): the earliest pending step's cues carry `next` and the slot box,
-- so the overlay can outline the slot being dropped onto when bars are stacked.
function T.test_next_step_marked_with_slot()
    local Cues, Judge, Rotation = load()
    local c = assert(Rotation.Normalize({ id = "t", title = "t", steps = {
        { phase = "trigger", actions = { { kind = "ability", spriteID = 1, name = "A" } } },
        { phase = "timed", tick = 3, actions = { { kind = "ability", spriteID = 2, name = "S" } } },
        { phase = "timed", tick = 6, actions = { { kind = "ability", spriteID = 3, name = "D" } } } } }))
    local function slot(n) local p = { where = "bar", bar = 1, slot = n, x = 528 + 36 * n, y = 980, w = 30, h = 30 }; return { primary = p, alts = { p } } end
    local locations = { ["1:1"] = slot(1), ["2:1"] = slot(2), ["3:1"] = slot(3) }
    local j = Judge.new(c, locations)
    j:Cast(1, 1) -- trigger cast: rotation tick 0 on tick 1
    local v = { rotation = c, judge = j, locations = locations }
    local opts = { style = "drop", lookAhead = 8, palette = "default" }
    local list = Cues.Compute(v, 1, opts)
    assert(#list == 2, "both steps visible: " .. #list)
    assert(list[1].next == true and list[1].slot.x == 600 and list[1].slot.w == 30, "first step marked, slot box")
    assert(not list[2].next, "later step not marked")
    j:Cast(2, j:Ready(j.records[1]))
    list = Cues.Compute(v, 4, opts)
    assert(#list == 1 and list[1].next == true and list[1].slot.x == 636, "marker moves to the next step")
end

return T
