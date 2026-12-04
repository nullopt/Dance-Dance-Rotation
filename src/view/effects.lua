-- Hit/miss effects and HUD juice. Pure: session pushes judge events with the slot they belong to, the
-- combo after the event and a clock in seconds; Compute(now) returns what to draw (view/overlay.lua draws it).
--   perfect: 2 rings (2nd 0.08 s later), 18 sparks (two speeds, 3/5 px, gravity), a light beam above the
--            slot (0.3 s), PERFECT word that pops large and shakes
--   great:   1 ring, 12 sparks, GREAT word (perfect colour)
--   good:    1 ring, 8 sparks, GOOD word
--   early:   1 ring, 4 sparks, EARLY word (good colour)
--   miss:    MISS word + cue-layer shake; a miss at combo >= 5 is a combo break: the combo flashes red, the cue
--            layer shakes harder, and a "COMBO BREAKER" word pops at the combo, shakes, and stays until the next hit
--   combo:   HudFx pops/shakes the combo number on every increase, harder on every 5th (Milestone burst)
-- opts.effects = "minimal": words only (no rings, sparks, beams, shakes or HUD juice).
local Cues = require("view/cues")

local Effects = {}
Effects.__index = Effects

local RING_LIFE, RING_GROW, RING_THICKNESS, RING_RADIUS, RING2_DELAY = 0.35, 1.1, 3, 2, 0.08
local SPARK_LIFE, GRAVITY = 0.45, 60
local SPARKS = { perfect = 18, great = 12, good = 8, early = 4 }
-- Two speed bands: odd sparks fast and big, even sparks slow and small.
local BANDS = { { from = 24, to = 56, size = 5 }, { from = 22, to = 40, size = 3 } }
local BEAM_LIFE, BEAM_HEIGHT, BEAM_INSET, BEAM_ALPHA = 0.3, 70, 3, 0.7
local WORD_LIFE, WORD_RISE, WORD_ABOVE, WORD_POP = 0.6, 22, 32, 0.12
local WORD_SHAKE_LIFE, WORD_SHAKE_PX, WORD_SHAKE_RATE = 0.25, 4, 70
local WORDS = { perfect = "PERFECT", great = "GREAT", good = "GOOD", early = "EARLY", miss = "MISS" }
local SHAKE_LIFE, SHAKE_PX, SHAKE_RATE = 0.25, 3, 80
local MILESTONE_EVERY, BURST, BURST_FROM, BURST_TO, BURST_LIFE = 5, 24, 30, 90, 0.6
local PINK = { 1, 0.25, 0.64, 1 }
local HUD_POP, HUD_BIG_POP, HUD_SHAKE_LIFE, HUD_SHAKE_RATE, BREAK_LIFE = 0.15, 0.25, 0.3, 60, 0.4
local BREAK_COMBO = 5
-- Combo breaker word (user requests 2026-12-04: on screen until the next hit, more shake; a crack effect was
-- tried and dropped): fades over BREAKER_FADE once the next hit lands.
local BREAKER_FADE, BREAKER_POP, BREAKER_SHAKE_LIFE, BREAKER_SHAKE_PX = 0.3, 0.15, 0.8, 14
local BREAK_SHAKE_LIFE, BREAK_SHAKE_PX = 0.6, 10 -- cue layer, on a break (a plain miss: SHAKE_*)
local LONGEST = math.max(RING_LIFE + RING2_DELAY, SPARK_LIFE, BEAM_LIFE, WORD_LIFE, SHAKE_LIFE, BURST_LIFE)

local function round(v) return math.floor(v + 0.5) end

---@param opts {effects: "full"|"minimal"|nil, palette: string|nil}
function Effects.new(opts)
    return setmetatable({ items = {}, minimal = opts.effects == "minimal", palette = opts.palette }, Effects)
end

-- Colour for a grade ("perfect" | "great" | "good" | "early" | "miss") in the current palette.
function Effects:colour(grade)
    local p = Cues.Palette(self.palette)
    local c = (grade == "perfect" or grade == "great") and p.perfect
        or (grade == "good" or grade == "early") and p.near or p.far
    return { c[1], c[2], c[3], 1 }
end

---@param event table judge hit/miss event
---@param place {x: number, y: number, w: number, h: number}|nil where the step's cue landed
---@param now number seconds
---@param combo integer|nil the combo after this event (drives the HUD juice)
---@return boolean broke this miss broke a combo of BREAK_COMBO or more
function Effects:Push(event, place, now, combo)
    if event.type ~= "hit" and event.type ~= "miss" then return false end
    local broke = false
    if combo ~= nil then
        local before = self.combo or 0
        if combo > before then self.comboAt, self.bigPop = now, combo % MILESTONE_EVERY == 0 end
        if event.type == "miss" and before >= BREAK_COMBO then
            self.breakAt, self.breakEndAt, broke = now, nil, true
        end
        self.combo = combo
    end
    if event.type == "hit" and self.breakAt ~= nil and self.breakEndAt == nil then self.breakEndAt = now end
    if place == nil then return broke end
    local grade = event.type == "hit" and event.grade or "miss"
    self.items[#self.items + 1] = { grade = grade, place = place, t0 = now }
    return broke
end

-- Every 5th combo: a burst of particles from the combo number and a "<n> COMBO!" word.
function Effects:Milestone(place, now, combo)
    self.items[#self.items + 1] = { grade = "milestone", place = place, t0 = now, combo = combo }
end

local function faded(rgba, k) return { rgba[1], rgba[2], rgba[3], rgba[4] * (1 - k) } end

local function ringAt(out, cx, cy, p, col, k)
    local w, h = round(p.w * (1 + RING_GROW * k)), round(p.h * (1 + RING_GROW * k))
    out[#out + 1] = { kind = "ring", x = round(cx - w / 2), y = round(cy - h / 2), w = w, h = h,
                      rgba = faded(col, k), thickness = RING_THICKNESS, radius = RING_RADIUS }
end

local function sparksAt(out, cx, cy, n, col, k, bands)
    for i = 1, n do
        local band = bands[(i - 1) % #bands + 1]
        local a = 2 * math.pi * (i - 1) / n
        local d = band.from + (band.to - band.from) * k
        local size = band.size
        out[#out + 1] = { kind = "spark", x = round(cx + d * math.cos(a) - size / 2),
                          y = round(cy + d * math.sin(a) + GRAVITY * k * k - size / 2), w = size, h = size,
                          rgba = faded(col, k) }
    end
end

local function shake(age, life, px, rate)
    if age < 0 or age >= life then return 0 end
    return round(px * math.sin(age * rate) * (1 - age / life))
end

---@param now number seconds
---@return table[] sprites: ring/spark {kind, x, y, w, h, rgba, thickness?, radius?}, beam {kind, x, y, w, h,
---  gradient}, word {kind, cx, y, text, rgba, pop, dx}
function Effects:Compute(now)
    local out, keep = {}, {}
    for _, it in ipairs(self.items) do
        local age = now - it.t0
        if age < LONGEST then keep[#keep + 1] = it end
        local p = it.place
        local cx, cy = p.x + p.w / 2, p.y + p.h / 2
        local full = not self.minimal
        if it.grade == "milestone" then
            if full and age >= 0 and age < BURST_LIFE then
                sparksAt(out, cx, cy, BURST, PINK, age / BURST_LIFE, { { from = BURST_FROM, to = BURST_TO, size = 5 },
                                                                       { from = BURST_FROM * 0.7, to = BURST_TO * 0.6, size = 3 } })
            end
            if age >= 0 and age < WORD_LIFE then
                local k = age / WORD_LIFE
                out[#out + 1] = { kind = "word", cx = round(cx), y = round(p.y - WORD_ABOVE - WORD_RISE * k),
                                  text = it.combo .. " COMBO!", rgba = faded(PINK, k), pop = age < WORD_POP,
                                  dx = full and shake(age, WORD_SHAKE_LIFE, WORD_SHAKE_PX, WORD_SHAKE_RATE) or 0 }
            end
        else
            local col = self:colour(it.grade)
            local hitFx = it.grade ~= "miss" and full
            if hitFx and age >= 0 and age < RING_LIFE then ringAt(out, cx, cy, p, col, age / RING_LIFE) end
            local age2 = age - RING2_DELAY
            if hitFx and it.grade == "perfect" and age2 >= 0 and age2 < RING_LIFE then
                ringAt(out, cx, cy, p, col, age2 / RING_LIFE)
            end
            if hitFx and age >= 0 and age < SPARK_LIFE then
                sparksAt(out, cx, cy, SPARKS[it.grade] or 0, col, age / SPARK_LIFE, BANDS)
            end
            if hitFx and it.grade == "perfect" and age >= 0 and age < BEAM_LIFE then
                local k = age / BEAM_LIFE
                out[#out + 1] = { kind = "beam", x = p.x + BEAM_INSET, y = p.y - 2 - BEAM_HEIGHT, w = p.w - 2 * BEAM_INSET,
                                  h = BEAM_HEIGHT, gradient = { top = { col[1], col[2], col[3], 0 },
                                  bottom = { col[1], col[2], col[3], BEAM_ALPHA * (1 - k) } } }
            end
            if age >= 0 and age < WORD_LIFE then
                local k = age / WORD_LIFE
                local perfect = it.grade == "perfect"
                out[#out + 1] = { kind = "word", cx = round(cx), y = round(p.y - WORD_ABOVE - WORD_RISE * k),
                                  text = WORDS[it.grade], rgba = faded(col, k), pop = perfect and age < WORD_POP,
                                  dx = (perfect and full) and shake(age, WORD_SHAKE_LIFE, WORD_SHAKE_PX, WORD_SHAKE_RATE) or 0 }
            end
        end
    end
    self.items = keep
    return out
end

local function breakAge(self, now)
    local age = self.breakAt and now - self.breakAt
    if age == nil or age < 0 then return nil end
    return age
end

-- "COMBO BREAKER" word from a break until the next hit: pops, shakes, holds, fades (word only in minimal).
local function breakerAt(self, now)
    local age = breakAge(self, now)
    if age == nil then return nil end
    local k = self.breakEndAt and math.max(0, (now - self.breakEndAt) / BREAKER_FADE) or 0
    if k >= 1 then return nil end
    local full = not self.minimal
    return { text = "COMBO BREAKER", rgba = faded(self:colour("miss"), k), pop = full and age < BREAKER_POP,
             dx = full and shake(age, BREAKER_SHAKE_LIFE, BREAKER_SHAKE_PX, HUD_SHAKE_RATE) or 0 }
end

-- Combo number juice: pop (0 none, 1 on increase, 2 on every 5th), horizontal shake, red flash on a break,
-- plus the combo breaker word.
---@param now number seconds
---@return {pop: integer, dx: integer, flash: number[]|nil, breaker: {text: string, rgba: number[], pop: boolean, dx: integer}|nil}
function Effects:HudFx(now)
    if self.minimal then return { pop = 0, dx = 0, breaker = breakerAt(self, now) } end
    local out = { pop = 0, dx = 0, breaker = breakerAt(self, now) }
    if self.comboAt ~= nil then
        local age = now - self.comboAt
        if self.bigPop and age >= 0 and age < HUD_BIG_POP then out.pop = 2
        elseif age >= 0 and age < HUD_POP then out.pop = 1 end
        out.dx = shake(age, HUD_SHAKE_LIFE, self.bigPop and 6 or 3, HUD_SHAKE_RATE)
    end
    if self.breakAt ~= nil and now - self.breakAt >= 0 and now - self.breakAt < BREAK_LIFE then
        out.flash = self:colour("miss")
    end
    return out
end

-- Horizontal offset for the cue layer: a short shake after the latest miss, harder after a combo break
-- (full effects only).
---@param now number seconds
---@return integer
function Effects:ShakeOffset(now)
    if self.minimal then return 0 end
    local age = breakAge(self, now)
    if age ~= nil and age < BREAK_SHAKE_LIFE then return shake(age, BREAK_SHAKE_LIFE, BREAK_SHAKE_PX, SHAKE_RATE) end
    for i = #self.items, 1, -1 do
        local it = self.items[i]
        local age = now - it.t0
        if it.grade == "miss" and age >= 0 and age < SHAKE_LIFE then
            return round(SHAKE_PX * math.sin(age * SHAKE_RATE) * (1 - age / SHAKE_LIFE))
        end
    end
    return 0
end

-- Values for the HUD next to the bar.
---@param score table Score instance
function Effects.Hud(score)
    return { points = score.points, combo = score.combo, multiplier = score:Multiplier(), accuracy = score:Accuracy() }
end

return Effects
