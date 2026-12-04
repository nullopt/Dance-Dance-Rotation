-- Draws trainer overlays on one layer under the plugin build layer, with pooled components.
-- The layer (fixed IDs) is looked up every frame: handles die when the top-level interface reloads,
-- and then everything is rebuilt. All components are clickthrough and disabled; visibility uses
-- `hidden` (`visible` is read-only).
local Score = require("run/score")

local Overlay = {}

local LAYER_ID = { 0, 4010 } -- dynamic IDs must be 0..4096 (client error otherwise)
local generation = 0 -- bumped whenever the layer is (re)created, so pools know to start over
local pools = {}
local canvas, canvasGeneration = nil, -1 -- trail + glow are drawn on one canvas, cleared every frame

local function round(v) return math.floor(v + 0.5) end

local function inert(c)
    c.clickthrough = true
    c.enabled = false
end

local function topLayer()
    local top = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP)
    ---@cast top ui.ComponentCollection|nil
    return top
end

---@return ui.Layer|nil
function Overlay.Layer()
    local top = topLayer()
    if top == nil then return nil end
    local layer = top:GetChild(LAYER_ID[1], LAYER_ID[2])
    if layer == nil or layer.type ~= ui.ComponentType.LAYER then
        layer = ui.Layer.new(top, LAYER_ID[1], LAYER_ID[2])
        if layer == nil then return nil end
        layer:SetPos(0, 0)
        layer:SetSize(0, 0, 1, 1)
        inert(layer)
        generation = generation + 1
    end
    ---@cast layer ui.Layer
    return layer
end

local Pool = {}
Pool.__index = Pool

function Pool:Begin(layer)
    if self.generation ~= generation then
        self.items, self.generation = {}, generation
    end
    self.layer, self.used = layer, 0
end

function Pool:Next()
    self.used = self.used + 1
    local c = self.items[self.used]
    if c == nil then
        c = self.create(self.layer)
        inert(c)
        self.items[self.used] = c
    end
    c.hidden = false
    return c
end

function Pool:End()
    for i = self.used + 1, #self.items do self.items[i].hidden = true end
end

-- Text labels (badges) are pooled components; squares, trails and glow are drawn on the canvas.
function Overlay.TextPool()
    if pools.text == nil then
        local function create(layer) local t = ui.Text.new(layer); t.font = id.Font.MUSEO_SANS_15PT_REGULAR; return t end
        pools.text = setmetatable({ items = {}, used = 0, create = create }, Pool)
    end
    return pools.text
end

local function v4(c) return Vector4.new(c[1], c[2], c[3], c[4]) end

-- The layer's canvas, created before any pooled component so it draws behind them. Cleared each frame;
-- Canvas:Clear is in the API stubs but not the docs, so if it is missing the canvas is rebuilt instead.
local function freshCanvas(layer)
    if canvas ~= nil and canvasGeneration == generation then
        if canvas.Clear ~= nil then canvas:Clear(); return canvas end
        layer:Delete(canvas.categoryID, canvas.dynamicID)
    end
    canvas = ui.Canvas.new(layer)
    if canvas == nil then return nil end
    canvas:SetPos(0, 0)
    canvas:SetSize(0, 0, 1, 1)
    inert(canvas)
    canvasGeneration = generation
    return canvas
end

local SEGMENTS = 4 -- triangle segments per rounded corner

-- Ring of thickness t drawn OUTSIDE the box (x, y, w, h), with corner radius r on its inner edge and
-- r + t on its outer edge: four edge bars plus a fan of quads per corner (the canvas has no rounding).
local function ring(cv, x, y, w, h, t, r, col)
    if w - 2 * r > 0 then
        cv:AddRectangle(x + r, y - t, w - 2 * r, t, col)
        cv:AddRectangle(x + r, y + h, w - 2 * r, t, col)
    end
    if h - 2 * r > 0 then
        cv:AddRectangle(x - t, y + r, t, h - 2 * r, col)
        cv:AddRectangle(x + w, y + r, t, h - 2 * r, col)
    end
    local corners = { { x + r, y + r, math.pi }, { x + w - r, y + r, 1.5 * math.pi },
                      { x + w - r, y + h - r, 0 }, { x + r, y + h - r, 0.5 * math.pi } }
    for _, c in ipairs(corners) do
        local cx, cy, start = c[1], c[2], c[3]
        local function at(radius, a) return round(cx + radius * math.cos(a)), round(cy + radius * math.sin(a)) end
        for i = 0, SEGMENTS - 1 do
            local a0, a1 = start + (i / SEGMENTS) * 0.5 * math.pi, start + ((i + 1) / SEGMENTS) * 0.5 * math.pi
            local ix0, iy0 = at(r, a0)
            local ix1, iy1 = at(r, a1)
            local ox0, oy0 = at(r + t, a0)
            local ox1, oy1 = at(r + t, a1)
            cv:AddTriangle(ix0, iy0, ox0, oy0, ox1, oy1, col)
            if r > 0 then cv:AddTriangle(ix0, iy0, ox1, oy1, ix1, iy1, col) end
        end
    end
end

-- Next-slot marker: a faint white dashed square just outside the slot the next cue lands on.
local DASH, DASH_GAP, DASH_OFFSET, DASH_THICKNESS = 4, 3, 3, 2
local DASH_COLOUR = { 1, 1, 1, 0.55 }

-- Dashes along one edge from (x, y), length len, horizontal or vertical.
local function dashEdge(cv, x, y, len, horizontal, col)
    local at = 0
    while at < len do
        local n = math.min(DASH, len - at)
        if horizontal then cv:AddRectangle(x + at, y, n, DASH_THICKNESS, col)
        else cv:AddRectangle(x, y + at, DASH_THICKNESS, n, col) end
        at = at + DASH + DASH_GAP
    end
end

local function dashedBox(cv, x, y, w, h)
    local col = v4(DASH_COLOUR)
    local x0, y0 = x - DASH_OFFSET, y - DASH_OFFSET
    local W, H = w + 2 * DASH_OFFSET, h + 2 * DASH_OFFSET
    dashEdge(cv, x0, y0, W, true, col)
    dashEdge(cv, x0, y0 + H - DASH_THICKNESS, W, true, col)
    dashEdge(cv, x0, y0, H, false, col)
    dashEdge(cv, x0 + W - DASH_THICKNESS, y0, H, false, col)
end

-- Target place --------------------------------------------------------------------

local TARGET_IF = 1490
local NO_TARGET = "Tap to find target"
local TC_ABOVE = 48

local function mainBarFirstSlot(view)
    for _, bar in ipairs(view.bars or {}) do
        local first = bar.slots[1]
        if bar.index == 1 and first and first.x ~= nil then return first end
    end
    return nil
end

-- Name in the target info panel (only NAME is read, never health/buffs); nil when there is no target.
local function targetName()
    if ui.Interfaces:GetInterface(TARGET_IF) == nil then return nil end
    local label = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2_TARGET_INFO__NAME)
    if label == nil or label.visibleGlobal ~= true then return nil end
    local name = label.content
    if name == nil or name == "" or name == NO_TARGET then return nil end
    return name
end

-- Screen bounds of an NPC's bounding box (8 corners projected), or nil if any corner is off-screen.
local function screenBounds(npc)
    if npc.aabb == nil then return nil end
    local a, b = npc.aabb.minimum, npc.aabb.maximum
    local x0, y0, x1, y1
    for _, x in ipairs({ a.x, b.x }) do
        for _, y in ipairs({ a.y, b.y }) do
            for _, z in ipairs({ a.z, b.z }) do
                local p = ScreenConvert.Vector3ToScreen(Vector3.new(x, y, z))
                if p == nil then return nil end
                x0, y0 = math.min(x0 or p.x, p.x), math.min(y0 or p.y, p.y)
                x1, y1 = math.max(x1 or p.x, p.x), math.max(y1 or p.y, p.y)
            end
        end
    end
    return x0, y0, x1, y1
end

-- Where target cues go: a box around the NPC last attacked (Attack click, view.lastTargetUid) while the
-- target panel shows it and no Tab press has happened since (Tab can't be followed); else the "TC"
-- spot above the main bar's first slot. nil when the main bar isn't read.
function Overlay.TargetPlace(view)
    local first = mainBarFirstSlot(view)
    local name = targetName()
    if name ~= nil and view.lastTargetUid ~= nil and not view.tabbedSinceAttack then
        for _, npc in ipairs(NPCList.ByName(name)) do
            if npc.uid == view.lastTargetUid then
                local x0, y0, x1, y1 = screenBounds(npc)
                if x0 ~= nil then
                    return { where = "target", x = round(x0), y = round(y0), w = round(x1 - x0), h = round(y1 - y0) }
                end
            end
        end
    end
    if first == nil then return nil end
    return { where = "tc", x = first.x, y = first.y - TC_ABOVE, w = first.w, h = first.h, tag = "TC" }
end

-- HUD anchor next to the player model: right of its projected bounding box, at its vertical middle
-- (or offset from the projected feet when there are no bounds). nil when off-screen or no player.
local PLAYER_GAP, FEET_DX, FEET_DY = 24, 40, 60
function Overlay.PlayerSpot()
    local me = Player.GetEntity()
    if me == nil then return nil end
    if me.aabb ~= nil then
        local x0, y0, x1, y1 = screenBounds(me)
        if x0 == nil then return nil end
        return round(x1 + PLAYER_GAP), round((y0 + y1) / 2)
    end
    if me.position == nil then return nil end
    local p = ScreenConvert.Vector3ToScreen(Vector3.new(me.position.x, me.position.y, me.position.z))
    if p == nil then return nil end
    return round(p.x + FEET_DX), round(p.y - FEET_DY)
end

-- Armed card ----------------------------------------------------------------------

local PULSE_COLOUR = { 0.22, 1, 0.53, 1 }

-- Lines shown above the bar while armed, and the pulsing outline on the trigger slot (2 <-> 4 px, 1 Hz).
-- ASCII markers: the game fonts may lack check-mark glyphs.
---@param now number seconds
function Overlay.ArmedCard(view, now)
    local lines = { view.rotation.title }
    local current = view.judge and view.judge.setupIndex or 1
    local trigger
    for i, step in ipairs(view.rotation.steps) do
        if step.phase == "setup" then
            local name = step.actions[1].name
            local mark = i < current and "[x] " or i == current and "> " or "[ ] "
            lines[#lines + 1] = mark .. name
        elseif step.phase == "trigger" and trigger == nil then
            trigger = step
        end
    end
    local pulse
    if trigger ~= nil then
        local action = trigger.actions[1]
        for _, a in ipairs(trigger.actions) do if a.kind ~= "target" then action = a; break end end
        local loc = view.locations and view.locations[action.key]
        local place = loc and loc.primary
        local key = place and place.label
        lines[#lines + 1] = "Starts when you press " .. action.name .. ((key and key ~= "") and (" (" .. key .. ")") or "")
        if place and place.x ~= nil then
            pulse = { x = place.x, y = place.y, w = place.w, h = place.h,
                      thickness = round(3 - math.cos(2 * math.pi * now)), rgba = PULSE_COLOUR }
        end
    end
    local first = mainBarFirstSlot(view)
    return { lines = lines, pulse = pulse, x = first and first.x, y = first and first.y }
end

local HUD_PINK = { 1, 0.25, 0.64, 1 } -- the logo's combo colour
local CARD_LINE, CARD_ABOVE = 20, 50
local COMBO_FONTS, COMBO_BOX = { "CINZEL_48PT_BOLD", "CINZEL_72PT_BOLD", "CINZEL_90PT_BOLD" }, 110
local WORD_W, WORD_H = 140, 26
local BREAKER_W, BREAKER_H, BREAKER_ABOVE_COMBO = 520, 64, 80

local function font(name) return id.Font[name] or id.Font.MUSEO_SANS_15PT_REGULAR end

-- 12300 -> "12,300"
local function thousands(n)
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

-- Pooled labels change roles between frames, so every property is set on every use.
local function label(texts, content, fontName, rgba, x, y, w, h, centre, shadow, bottom)
    local t = texts:Next()
    t.content, t.font, t.colour = content, font(fontName), v4(rgba)
    t.alignHorizontal = centre and ui.AlignMode.CENTRE or ui.AlignMode.TOPLEFT
    t.alignVertical = bottom and ui.AlignMode.BOTTOMRIGHT or ui.AlignMode.TOPLEFT
    t.isShadowed = shadow == true
    t:SetSize(w, h)
    t:SetPos(x, y)
    return t
end

---@param cues table[] from Cues.Compute
---@param extras {effects: table[]|nil, shake: integer|nil, hud: table|nil, card: table|nil}|nil Effects output + Overlay.ArmedCard
function Overlay.DrawCues(cues, extras)
    extras = extras or {}
    local layer = Overlay.Layer()
    if layer == nil then return end
    local ox, oy = round(layer.xyGlobal.x), round(layer.xyGlobal.y)
    local sx = ox - (extras.shake or 0) -- the cue layer shakes after a miss; effects and HUD don't
    local cv = freshCanvas(layer)
    local texts = Overlay.TextPool()
    texts:Begin(layer)
    if cv ~= nil then -- under the cues, and not shaken: it marks the slot, not the square
        for _, c in ipairs(cues) do
            if c.next and c.slot then dashedBox(cv, c.slot.x - ox, c.slot.y - oy, c.slot.w, c.slot.h) end
        end
    end
    for _, c in ipairs(cues) do
        if cv ~= nil then
            for _, g in ipairs(c.ghosts or {}) do -- trail + glow, behind the square
                if g.gradient then
                    cv:AddGradientV(g.x - sx, g.y - oy, g.w, g.h, v4(g.gradient.top), v4(g.gradient.bottom))
                else
                    ring(cv, g.x - sx, g.y - oy, g.w, g.h, g.thickness, g.radius or 0, v4(g.rgba))
                end
            end
            ring(cv, c.x - sx, c.y - oy, c.w, c.h, c.thickness, c.radius or 0, v4(c.rgba))
        end
        if c.badge ~= nil then
            label(texts, c.badge, "MUSEO_SANS_15PT_REGULAR", c.rgba, c.x - sx + 2, c.y - oy - 18 - c.thickness, 20, 18)
        end
        if c.tag ~= nil then -- "TC" on the Target Cycle spot
            label(texts, c.tag, "MUSEO_SANS_13PT_BOLD", c.rgba, c.x - sx, c.y - oy + c.h / 2 - 8, c.w, 16, true)
        end
        if c.note ~= nil then -- rotation note (e.g. "skip if already equipped"), right of the square
            label(texts, c.note, "MUSEO_SANS_13PT_BOLD", c.rgba, c.x - sx + c.w + c.thickness + 6, c.y - oy + c.h / 2 - 8,
                220, 16, false, true)
        end
    end
    for _, e in ipairs(extras.effects or {}) do
        if e.kind == "ring" and cv ~= nil then
            ring(cv, e.x - ox, e.y - oy, e.w, e.h, e.thickness, e.radius or 0, v4(e.rgba))
        elseif e.kind == "spark" and cv ~= nil then
            cv:AddRectangle(e.x - ox, e.y - oy, e.w, e.h, v4(e.rgba))
        elseif e.kind == "beam" and cv ~= nil then
            cv:AddGradientV(e.x - ox, e.y - oy, e.w, e.h, v4(e.gradient.top), v4(e.gradient.bottom))
        elseif e.kind == "word" then
            local big = e.pop == true
            label(texts, e.text, big and "MUSEO_SANS_24PT_BOLD" or "MUSEO_SANS_19PT_BOLD", e.rgba,
                e.cx - ox - WORD_W / 2 + (e.dx or 0), e.y - oy - (big and 4 or 0), WORD_W, WORD_H + 8, true, true)
        end
    end
    local card = extras.card
    if card ~= nil then
        if card.pulse ~= nil and cv ~= nil then
            local p = card.pulse
            ring(cv, p.x - ox, p.y - oy, p.w, p.h, p.thickness, 2, v4(p.rgba))
        end
        if card.x ~= nil then
            local n = #card.lines
            for i, line in ipairs(card.lines) do
                local y = card.y - oy - CARD_ABOVE - CARD_LINE * (n - i + 1)
                label(texts, line, i == 1 and "MUSEO_SANS_17PT_BOLD" or "MUSEO_SANS_15PT_REGULAR",
                    i == 1 and { 1, 1, 1, 1 } or { 0.85, 0.83, 1, 1 }, card.x - ox, y, 420, 20, false, true)
            end
        end
    end
    local hud = extras.hud
    if hud ~= nil then
        local x, y = hud.x - ox, hud.y - oy
        if hud.combo > 0 then
            -- Big number that pops (72 pt on an increase, 90 pt every 5th) and shakes; bottom-aligned so it
            -- grows upwards from a fixed baseline. Flashes red on a combo break.
            local size = (hud.pop == 2 and COMBO_FONTS[3]) or (hud.pop == 1 and COMBO_FONTS[2]) or COMBO_FONTS[1]
            label(texts, "x" .. hud.combo, size, hud.flash or { 1, 1, 1, 1 }, x + (hud.dx or 0), y - 6 - COMBO_BOX,
                COMBO_BOX * 2, COMBO_BOX, false, true, true)
            label(texts, "COMBO", "MUSEO_SANS_15PT_BOLD", HUD_PINK, x, y - 4, 120, 18)
        end
        local b = hud.breaker
        if b ~= nil then
            -- Where the combo number sits (it is gone at combo 0); above it if a new combo already started.
            local bottom = y - 6 - (hud.combo > 0 and BREAKER_ABOVE_COMBO or 0)
            label(texts, b.text, b.pop and "CINZEL_48PT_BOLD" or "CINZEL_35PT_BOLD", b.rgba, x + (b.dx or 0),
                bottom - BREAKER_H, BREAKER_W, BREAKER_H, false, true, true)
        end
        local acc = Score.FormatAccuracy(hud.accuracy)
        label(texts, thousands(hud.points) .. "  " .. acc .. "  x" .. hud.multiplier, "MUSEO_SANS_15PT_REGULAR",
            { 0.85, 0.83, 1, 1 }, x, y + 16, 160, 18)
    end
    texts:End()
end

function Overlay.Clear()
    local top = topLayer()
    if top ~= nil and top:GetChild(LAYER_ID[1], LAYER_ID[2]) ~= nil then top:Delete(LAYER_ID[1], LAYER_ID[2]) end
    pools, canvas, canvasGeneration = {}, nil, -1
end

return Overlay
