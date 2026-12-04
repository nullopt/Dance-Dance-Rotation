-- Computes where each cue square is, how big, and what colour, from the run state and the current
-- (fractional) tick. Pure: view/overlay.lua draws the result.
-- Each step has a press window C (judge:Castable = ready tick - 1, counted from the last real cast). The cue appears
-- lookAhead ticks before C and lands on the slot at C; red -> orange while approaching; green (thick)
-- during Perfect [C, C+1); orange -> red during Good [C+1, C+2); gone at C+2.
local Cues = {}

local PALETTES = {
    default = { far = { 1, 0.29, 0.29, 1 }, near = { 1, 0.62, 0.18, 1 }, perfect = { 0.22, 1, 0.53, 1 } },
    colourblind = { far = { 0.25, 0.45, 1, 1 }, near = { 1, 0.85, 0.2, 1 }, perfect = { 1, 1, 1, 1 } },
}
local SHRINK_START = 3.5
local THIN, THICK = 3, 3 -- same stroke in every state (user request 2026-12-04); drawn outside the box
local RADIUS = 2 -- inner corner radius (outer = RADIUS + stroke), from the logo's 8 px corners
-- Visibility (user request 2026-12-04: look like listing/logo.html, scaled from its 66 px slots to 30 px).
-- Shrink trail: outline ghosts of earlier sizes while moving.
local TRAIL_STEP, TRAIL_ALPHA, TRAIL_THICKNESS = 0.12, { 0.45, 0.3, 0.18, 0.08 }, 2
-- Drop trail (.drop::before): a bar above the square, inset 3 px, 2 px gap, 36 px tall, transparent -> 35%.
local BAR_INSET, BAR_GAP, BAR_HEIGHT, BAR_ALPHA = 3, 2, 36, 0.35
-- Glow (box-shadow): four soft outer rings and one inner ring (inset glow); stronger when green.
-- Offsets start at the main stroke (3 px), since every stroke is drawn outside its box.
local GLOW_OFFSETS, GLOW_THICKNESS = { 3, 5, 7, 9, -4 }, 2
local GLOW_ALPHA = { normal = { 0.35, 0.22, 0.12, 0.05, 0.2 }, perfect = { 0.5, 0.32, 0.18, 0.08, 0.35 } }
local BADGES = { stall = "S", release = "R", equip = "E" }

-- The palette by name (default when unknown); effects use the same colours.
function Cues.Palette(name) return PALETTES[name] or PALETTES.default end

local function round(v) return math.floor(v + 0.5) end
local function clamp01(v) if v < 0 then return 0 elseif v > 1 then return 1 end return v end

local function mix(a, b, k)
    k = clamp01(k)
    return { a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k, a[3] + (b[3] - a[3]) * k, 1 }
end

-- Colour and outline thickness at time `now` for a step castable at C.
local function colourAt(now, C, lookAhead, palette)
    local p = PALETTES[palette] or PALETTES.default
    if now < C then
        return mix(p.far, p.near, (now - (C - lookAhead)) / lookAhead), THIN
    elseif now < C + 1 then
        return p.perfect, THICK
    end
    return mix(p.near, p.far, now - (C + 1)), THIN
end

-- Drop: falls at a constant DROP_SPEED px per tick (so a longer look-ahead shows more squares at once,
-- like DDR) and fades in over the first DROP_FADE of the fall (user requests 2026-12-04).
local DROP_SPEED, DROP_FADE = 60, 0.4

-- Position, size and opacity at `now`. The square reaches the slot exactly at C, when Perfect opens and
-- it turns green (user request 2026-12-04: green while still moving feels laggy).
local function geometry(place, now, C, lookAhead, style)
    local k = clamp01((now - (C - lookAhead)) / lookAhead)
    if style == "drop" then
        return place.x, round(place.y - DROP_SPEED * lookAhead * (1 - k)), place.w, place.h, clamp01(k / DROP_FADE)
    end
    local scale = SHRINK_START - (SHRINK_START - 1) * k
    local w, h = round(place.w * scale), round(place.h * scale)
    return round(place.x + place.w / 2 - w / 2), round(place.y + place.h / 2 - h / 2), w, h, 1
end

-- One square (position, size, colour with opacity, outline) at time `at`.
local function sample(place, at, C, opts)
    local x, y, w, h, alpha = geometry(place, at, C, opts.lookAhead, opts.style)
    local rgba, thickness = colourAt(at, C, opts.lookAhead, opts.palette)
    return { x = x, y = y, w = w, h = h, rgba = { rgba[1], rgba[2], rgba[3], (rgba[4] or 1) * alpha },
             thickness = thickness, radius = RADIUS }
end

-- Trail (only while moving) then glow rings; drawn behind the square.
local function ghosts(place, now, C, opts, main)
    local out = {}
    local r, g, b, a = main.rgba[1], main.rgba[2], main.rgba[3], main.rgba[4]
    if now < C and opts.style == "drop" then
        out[#out + 1] = { x = main.x + BAR_INSET, y = main.y - BAR_GAP - BAR_HEIGHT, w = main.w - 2 * BAR_INSET,
                          h = BAR_HEIGHT, fx = "trail",
                          gradient = { top = { r, g, b, 0 }, bottom = { r, g, b, a * BAR_ALPHA } } }
    elseif now < C then
        for i, ta in ipairs(TRAIL_ALPHA) do
            local at = now - TRAIL_STEP * i
            if at >= C - opts.lookAhead then
                local ghost = sample(place, at, C, opts)
                ghost.rgba[4], ghost.thickness, ghost.fx = ghost.rgba[4] * ta, TRAIL_THICKNESS, "trail"
                out[#out + 1] = ghost
            end
        end
    end
    local alphas = (now >= C and now < C + 1) and GLOW_ALPHA.perfect or GLOW_ALPHA.normal
    for i, d in ipairs(GLOW_OFFSETS) do
        out[#out + 1] = { x = main.x - d, y = main.y - d, w = main.w + 2 * d, h = main.h + 2 * d, fx = "glow",
                          rgba = { r, g, b, a * alphas[i] }, thickness = GLOW_THICKNESS,
                          radius = math.max(0, RADIUS + d) }
    end
    return out
end

---@param view table Session.View(): rotation, judge, locations
---@param now number fractional server tick
---@param opts {style: "shrink"|"drop", lookAhead: integer, palette: "default"|"colourblind", targetPlace: (fun(view): table)|nil}
-- The earliest pending step's cues carry `next` and `slot` (the box they land on), so the overlay can mark
-- the slot being dropped onto (user request 2026-12-04: hard to tell with stacked bars).
---@return {x: integer, y: integer, w: integer, h: integer, rgba: number[], thickness: integer, badge: string|nil, note: string|nil, ghosts: table[], next: true|nil, slot: table}[]
function Cues.Compute(view, now, opts)
    local out = {}
    local judge = view.judge
    if judge == nil or judge.state ~= "running" then return out end
    local nextRec
    for _, rec in ipairs(judge.records) do
        local t = judge:Castable(rec)
        if not rec.stepDone and now >= t - opts.lookAhead and now < t + 2 then
            for i, action in ipairs(rec.step.actions) do
                if not rec.done[i] then
                    local place
                    if action.kind == "target" then
                        place = opts.targetPlace and opts.targetPlace(view) or nil
                    else
                        local loc = view.locations[action.key]
                        place = loc and loc.primary
                    end
                    if place ~= nil and place.x ~= nil then
                        local c = sample(place, now, t, opts)
                        c.ghosts = ghosts(place, now, t, opts, c)
                        c.badge, c.note, c.tag = BADGES[rec.step.mod], rec.step.note, place.tag
                        nextRec = nextRec or rec
                        c.slot, c.next = place, (rec == nextRec) or nil
                        out[#out + 1] = c
                    end
                end
            end
        end
    end
    return out
end

return Cues
