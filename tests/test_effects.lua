---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch, missing-fields
local T = {}

local PLACE = { x = 600, y = 980, w = 30, h = 30 }

local function load(opts)
    package.loaded["view/effects"] = nil
    return require("view/effects").new(opts or {})
end

local function hit(grade) return { type = "hit", grade = grade, action = { name = "S" } } end
local MISS = { type = "miss", action = { name = "S" } }

local function only(list, kind)
    local out = {}
    for _, s in ipairs(list) do if s.kind == kind then out[#out + 1] = s end end
    return out
end

local function near(a, b, eps) return math.abs(a - b) <= (eps or 0.01) end

function T.test_ring_grows_and_fades()
    local fx = load()
    fx:Push(hit("perfect"), PLACE, 10)
    local r0 = only(fx:Compute(10), "ring")[1]
    assert(r0 and r0.w == 30 and r0.x == 600 and near(r0.rgba[4], 1), "starts slot-sized, opaque")
    local r1 = only(fx:Compute(10.175), "ring")[1]
    assert(r1.w == 47 and near(r1.x + r1.w / 2, 615, 1) and near(r1.rgba[4], 0.5), "half-way: 1.55x, half alpha: " .. r1.w)
    assert(#only(fx:Compute(10.351), "ring") == 1 and #only(fx:Compute(10.44), "ring") == 0, "first ring gone after 0.35 s, the delayed second soon after")
end

function T.test_spark_counts()
    local fx = load()
    fx:Push(hit("perfect"), PLACE, 0)
    local sparks = only(fx:Compute(0.1), "spark")
    assert(#sparks == 18, "18 sparks for perfect: " .. #sparks)
    local sizes = {}
    for _, sp in ipairs(sparks) do sizes[sp.w] = true end
    assert(sizes[3] and sizes[5], "mixed spark sizes")
    local g = load()
    g:Push(hit("good"), PLACE, 0)
    assert(#only(g:Compute(0.1), "spark") == 8, "8 sparks for good")
    for _, sp in ipairs(only(g:Compute(0.1), "spark")) do
        local d = math.sqrt((sp.x + sp.w / 2 - 615) ^ 2 + (sp.y + sp.h / 2 - 995) ^ 2)
        assert(d >= 20 and d <= 70, "sparks around the slot: " .. d)
    end
    assert(#only(g:Compute(0.5), "spark") == 0, "gone after their life")
end

function T.test_sparks_fall()
    local fx = load()
    fx:Push(hit("perfect"), PLACE, 0)
    -- The spark pointing right (angle 0) has no vertical speed of its own: any drop is gravity.
    local function rightmost(list)
        local best
        for _, sp in ipairs(only(list, "spark")) do if best == nil or sp.x > best.x then best = sp end end
        return best
    end
    local early, late = rightmost(fx:Compute(0.05)), rightmost(fx:Compute(0.4))
    assert(late.y > early.y, "gravity pulls sparks down: " .. early.y .. " -> " .. late.y)
end

function T.test_perfect_beam_and_second_ring()
    local fx = load()
    fx:Push(hit("perfect"), PLACE, 0)
    local beam = only(fx:Compute(0.05), "beam")[1]
    assert(beam and beam.gradient and beam.y + beam.h <= PLACE.y and beam.gradient.top[4] == 0, "beam rises above the slot")
    assert(#only(fx:Compute(0.31), "beam") == 0, "beam gone after 0.3 s")
    assert(#only(fx:Compute(0.05), "ring") == 1 and #only(fx:Compute(0.15), "ring") == 2, "second ring after 0.08 s")
    local g = load(); g:Push(hit("good"), PLACE, 0)
    assert(#only(g:Compute(0.05), "beam") == 0 and #only(g:Compute(0.15), "ring") == 1, "good: no beam, one ring")
end

function T.test_word_pops_and_shakes()
    local fx = load()
    fx:Push(hit("perfect"), PLACE, 0)
    assert(only(fx:Compute(0.05), "word")[1].pop == true, "pops large at first")
    assert(only(fx:Compute(0.2), "word")[1].pop == false, "settles")
    local moved = false
    for i = 0, 24 do
        local dx = only(fx:Compute(i / 100), "word")[1].dx
        assert(dx >= -4 and dx <= 4, "word shake within 4 px")
        if dx ~= 0 then moved = true end
    end
    assert(moved and only(fx:Compute(0.3), "word")[1].dx == 0, "shakes, then still")
end

function T.test_hud_juice()
    local fx = load()
    fx:Push(hit("perfect"), PLACE, 0, 3)
    local h = fx:HudFx(0.05)
    assert(h.pop == 1, "combo pop on increase")
    assert(fx:HudFx(0.2).pop == 0 and fx:HudFx(0.35).dx == 0, "settles")
    fx:Push(hit("perfect"), PLACE, 1, 5)
    assert(fx:HudFx(1.05).pop == 2, "big pop on every 5th combo")
    local maxDx = 0
    for i = 0, 29 do maxDx = math.max(maxDx, math.abs(fx:HudFx(1 + i / 100).dx)) end
    assert(maxDx > 3 and maxDx <= 6, "milestone shakes harder: " .. maxDx)
    fx:Push(MISS, PLACE, 2, 0)
    assert(fx:HudFx(2.1).flash ~= nil and fx:HudFx(2.5).flash == nil, "combo break flashes for 0.4 s")
    local m = load()
    m:Push(hit("perfect"), PLACE, 0, 2)
    m:Push(MISS, PLACE, 1, 0)
    assert(m:HudFx(1.1).flash == nil, "no break flash under combo 5")
end

function T.test_milestone_burst()
    local fx = load()
    fx:Milestone({ x = 900, y = 980, w = 120, h = 40 }, 0, 10)
    local list = fx:Compute(0.1)
    assert(#only(list, "spark") == 24, "24-particle burst: " .. #only(list, "spark"))
    local w = only(list, "word")[1]
    assert(w and w.text == "10 COMBO!" and w.pop == true, "milestone word")
    local min = load({ effects = "minimal" })
    min:Milestone({ x = 900, y = 980, w = 120, h = 40 }, 0, 10)
    assert(#only(min:Compute(0.1), "spark") == 0, "minimal: no burst")
end

function T.test_word_rises_fades_and_colours()
    local fx = load()
    fx:Push(hit("perfect"), PLACE, 0)
    local w0 = only(fx:Compute(0), "word")[1]
    local w1 = only(fx:Compute(0.3), "word")[1]
    assert(w0.text == "PERFECT" and w1.y == w0.y - 11 and near(w1.rgba[4], 0.5), "rises 22 px over 0.6 s, fades")
    assert(w0.cx == 615 and w0.y < PLACE.y, "centred above the slot")
    assert(near(w0.rgba[2], 1) and near(w0.rgba[1], 0.22), "PERFECT green")
    local g = load(); g:Push(hit("good"), PLACE, 0)
    local wg = only(g:Compute(0), "word")[1]
    assert(wg.text == "GOOD" and near(wg.rgba[2], 0.62), "GOOD orange")
    local m = load(); m:Push(MISS, PLACE, 0)
    local wm = only(m:Compute(0), "word")[1]
    assert(wm.text == "MISS" and near(wm.rgba[2], 0.29), "MISS red")
    assert(#only(fx:Compute(0.6), "word") == 0, "gone after 0.6 s")
end

function T.test_minimal_words_only()
    local fx = load({ effects = "minimal" })
    fx:Push(hit("perfect"), PLACE, 0)
    fx:Push(MISS, PLACE, 0)
    local list = fx:Compute(0.1)
    assert(#list == 2 and #only(list, "word") == 2, "only words: " .. #list)
    assert(fx:ShakeOffset(0.05) == 0, "no shake in minimal")
end

function T.test_miss_shake()
    local fx = load()
    fx:Push(MISS, PLACE, 0)
    local moved = false
    for i = 0, 24 do
        local dx = fx:ShakeOffset(i / 100)
        assert(dx >= -3 and dx <= 3, "within 3 px: " .. dx)
        if dx ~= 0 then moved = true end
    end
    assert(moved, "shakes")
    assert(fx:ShakeOffset(0.25) == 0 and fx:ShakeOffset(1) == 0, "still after 0.25 s")
    assert(#only(fx:Compute(0.1), "ring") == 0, "a miss has no ring")
end

function T.test_expired_effects_are_dropped()
    local fx = load()
    for i = 1, 50 do fx:Push(hit("perfect"), PLACE, i) end
    fx:Compute(100)
    assert(#fx.items == 0, "list cleaned up: " .. #fx.items)
end

function T.test_place_less_event_ignored()
    local fx = load()
    fx:Push(hit("perfect"), nil, 0)
    assert(#fx:Compute(0) == 0, "no place, nothing drawn")
end

function T.test_hud()
    package.loaded["view/effects"] = nil
    local Effects = require("view/effects")
    local score = { points = 2100, combo = 7, Multiplier = function() return 2 end, Accuracy = function() return 93 end }
    local h = Effects.Hud(score)
    assert(h.points == 2100 and h.combo == 7 and h.multiplier == 2 and h.accuracy == 93, "hud values")
end

function T.test_great_and_early_words()
    local gr = load(); gr:Push(hit("great"), PLACE, 0)
    local w = only(gr:Compute(0), "word")[1]
    assert(w.text == "GREAT" and near(w.rgba[2], 1) and near(w.rgba[1], 0.22), "GREAT in the perfect colour")
    assert(#only(gr:Compute(0.05), "beam") == 0 and #only(gr:Compute(0.15), "ring") == 1, "great: no beam, one ring")
    assert(#only(gr:Compute(0.1), "spark") == 12, "12 sparks for great")
    local ea = load(); ea:Push(hit("early"), PLACE, 0)
    local we = only(ea:Compute(0), "word")[1]
    assert(we.text == "EARLY" and near(we.rgba[2], 0.62), "EARLY in the near colour")
    assert(#only(ea:Compute(0.05), "beam") == 0, "early: no beam")
end

-- Combo breaker (user requests 2026-12-04): breaking a 5+ combo pops a red "COMBO BREAKER" word at the combo
-- and keeps it up until the next hit, then fades it quickly; pops large and shakes hard at the start. The cue
-- layer shakes harder than a plain miss. Push reports the break (the session plays the sound). Words-only in
-- minimal mode.
function T.test_combo_breaker_word()
    local fx = load()
    assert(fx:Push(hit("perfect"), PLACE, 0, 5) == false, "a hit is not a break")
    assert(fx:HudFx(0.1).breaker == nil, "no breaker on a hit")
    assert(fx:Push(MISS, PLACE, 2, 0) == true, "Push reports the break")
    local b = fx:HudFx(2.05).breaker
    assert(b and b.text == "COMBO BREAKER" and b.pop == true, "pops at the break")
    assert(b.rgba[1] == 1 and b.rgba[2] < 0.5, "red")
    local maxDx = 0
    for i = 0, 80 do maxDx = math.max(maxDx, math.abs(fx:HudFx(2 + i / 100).breaker.dx)) end
    assert(maxDx >= 10, "shakes hard: " .. maxDx)
    assert(fx:Push(MISS, PLACE, 3, 0) == false, "a further miss is not a new break")
    local still = fx:HudFx(9).breaker
    assert(still and still.rgba[4] == 1 and still.pop == false and still.dx == 0, "stays until the next hit")
    fx:Push(hit("perfect"), PLACE, 10, 1)
    local fading = fx:HudFx(10.15).breaker
    assert(fading and fading.rgba[4] < 1 and fading.rgba[4] > 0, "fades after the next hit")
    assert(fx:HudFx(10.31).breaker == nil, "gone 0.3 s after the next hit")
    for i = 2, 5 do fx:Push(hit("perfect"), PLACE, 10 + i, i) end
    fx:Push(MISS, PLACE, 20, 0)
    assert(fx:HudFx(20.5).breaker.rgba[4] == 1, "a second break shows it again")
    local plain = load()
    plain:Push(MISS, PLACE, 0, 0)
    local function maxShake(e, t0)
        local m = 0
        for i = 0, 60 do m = math.max(m, math.abs(e:ShakeOffset(t0 + i / 100))) end
        return m
    end
    local fresh = load()
    fresh:Push(hit("perfect"), PLACE, 0, 5)
    fresh:Push(MISS, PLACE, 2, 0)
    assert(maxShake(fresh, 2) > maxShake(plain, 0) * 2 and fresh:ShakeOffset(2.45) ~= 0, "break shakes the cues harder and longer")
    local small = load()
    small:Push(hit("perfect"), PLACE, 0, 4)
    assert(small:Push(MISS, PLACE, 1, 0) == false and small:HudFx(1.1).breaker == nil, "no breaker under combo 5")
    local m = load({ effects = "minimal" })
    m:Push(hit("perfect"), PLACE, 0, 5)
    assert(m:Push(MISS, PLACE, 1, 0) == true, "minimal still reports the break")
    local mb = m:HudFx(1.05).breaker
    assert(mb and mb.pop == false and mb.dx == 0, "minimal: word only")
end

return T
