-- Resize placeholders for the plugin's pages. While the Plugins window is being resized the client clears
-- the layer on every step, and rebuilding the PrettyUI page each time froze the client. Instead, the built
-- page's blocks (one per tracked widget) are measured once, and each resize step draws them as plain
-- rectangles at the new width, so the player sees the layout they will get. The real page is built once
-- the resize stops (view/window.lua).
local Skeleton = {}
Skeleton.__index = Skeleton

local COLOUR = { 0.227, 0.192, 0.157, 1.0 } -- #3a3128, one step lighter than the window background
local LABEL_COLOUR = { 0.725, 0.682, 0.6, 1.0 } -- #b9ae99
local FILL_GAP = 24 -- a block ending within this many px of the right edge stretches with the window
local LABEL_MARGIN = 12 -- px between the size label and the bottom edge

---@return table
function Skeleton.new()
    return setmetatable({ tracked = {}, blocks = nil, width = 0 }, Skeleton)
end

-- Remembers a widget (a PrettyUI object with `.root`, or a bare component) to measure later.
-- `group` (optional) names the tab page it sits on; ungrouped widgets are always measured.
---@generic W
---@param widget W
---@param group any
---@return W
function Skeleton:Track(widget, group)
    if widget ~= nil then self.tracked[#self.tracked + 1] = { widget = widget, group = group } end
    return widget
end

-- Records each visible tracked block (ungrouped, or in `group`) relative to `layer`. Returns the count.
---@param layer table
---@param group any
---@return integer
function Skeleton:Measure(layer, group)
    local blocks = {}
    local ox, oy = layer.xyGlobal.x, layer.xyGlobal.y
    self.width = layer.width or 0
    for _, t in ipairs(self.tracked) do
        if t.group == nil or t.group == group then
            -- PrettyUI widgets are tables with `.root`; AddText returns the client component itself, and
            -- reading an unknown field on a client component may throw, hence the pcall.
            local ok, block = pcall(function()
                local c = t.widget
                if type(c) == "table" and c.root ~= nil then c = c.root end
                if c.hidden == true or c.visibleGlobal == false or c.xyGlobal == nil then return nil end
                if (c.width or 0) <= 0 or (c.height or 0) <= 0 then return nil end
                local x, y = c.xyGlobal.x - ox, c.xyGlobal.y - oy
                local gap = self.width - (x + c.width)
                return { x = x, y = y, w = c.width, h = c.height, gap = gap <= FILL_GAP and gap or nil }
            end)
            if ok and block ~= nil then blocks[#blocks + 1] = block end
        end
    end
    self.blocks = blocks
    return #blocks
end

local function v4(c) return Vector4.new(c[1], c[2], c[3], c[4]) end

local function inert(c)
    c.clickthrough = true
    c.enabled = false
end

-- Draws the measured blocks onto `layer` (an empty layer at its new size). Returns the number drawn.
-- Blocks that reached the right edge are anchored to the layer's width and the label spans the layer, so
-- the client stretches them live while the window is dragged, between Ready events.
---@param layer table
---@return integer
function Skeleton:Draw(layer)
    if self.blocks == nil or #self.blocks == 0 then return 0 end
    for _, b in ipairs(self.blocks) do
        local r = ui.Rectangle.new(layer)
        inert(r)
        r.fill = true
        r.colour = v4(COLOUR)
        r:SetPos(b.x, b.y)
        if b.gap then r:SetSize(-(b.x + b.gap), b.h, 1.0, 0) else r:SetSize(b.w, b.h) end
    end
    local label = ui.Text.new(layer)
    inert(label)
    label.font = id.Font.MUSEO_SANS_15PT_REGULAR
    label.colour = v4(LABEL_COLOUR)
    if ui.AlignMode ~= nil then label:AlignTo(ui.AlignMode.CENTRE, ui.AlignMode.BOTTOMRIGHT) end
    label:SetPos(0, 0)
    label:SetSize(0, -LABEL_MARGIN, 1.0, 1.0)
    local function showSize()
        label.content = string.format("%d × %d · release to build", layer.width or 0, layer.height or 0)
    end
    showSize()
    label:Subscribe(ui.Hook.ONRESIZE, "ddr-skeleton-size", showSize)
    return #self.blocks
end

return Skeleton
