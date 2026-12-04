-- TEMPORARY debug tool: logs every action bar's slots and the backpack's item slots, and outlines
-- them on screen. Delete once the readers are confirmed in-game.
local ActionBar = require("game/actionbar")
local Backpack = require("game/backpack")

local Inspector = {}

local PREFIX = "[ddr-inspector] "
local BAR_HEADER = "slot key  spriteID    objID     x     y   w   h vis restr types"
local BAR_ROW = "%2d %-4s %8s %8s %5s %5s %3s %3s %3s %-5s %s"
local PACK_HEADER = " dyn    objID invObjID     x     y   w   h vis type"
local PACK_ROW = "%4d %8s %8s %5s %5s %3s %3s %3s %s"
local GREEN = { 0.22, 1, 0.53, 1 } -- action-bar slots
local CYAN = { 0.2, 0.85, 1, 1 }   -- backpack items
local REPORT_KEY = "inspector_report"

-- The overlay layer gets fixed IDs so it can be found again instead of cached: a cached handle
-- dies when the top-level interface reloads (logout/login), and a plugin reload would otherwise
-- leave the old layer behind.
local OVERLAY_CATEGORY = 0
local OVERLAY_DYNAMIC_ID = 4000

local function show(v) if v == nil then return "-" end return tostring(v) end
local function yesno(b) if b then return "yes" end return "no" end
local function round(v) return math.floor(v + 0.5) end

---@param lines string[]
---@param bar ActionBar.Bar
local function formatBar(lines, bar)
    lines[#lines + 1] = PREFIX .. "bar " .. bar.index .. " (interface " .. bar.interfaceID .. "): "
        .. #bar.slots .. " slots"
    lines[#lines + 1] = BAR_HEADER
    for _, s in ipairs(bar.slots) do
        local types = show(s.types.button) .. "/" .. show(s.types.graphic) .. "/" .. show(s.types.text)
        lines[#lines + 1] = string.format(BAR_ROW, s.index, show(s.key), show(s.spriteID), show(s.objID), show(s.x),
            show(s.y), show(s.w), show(s.h), yesno(s.visible), yesno(s.restricted), types)
    end
end

---@param bars ActionBar.Bar[]
---@param packSlots BackpackSlot[]|nil
---@param packErr string|nil
---@return string
function Inspector.FormatReport(bars, packSlots, packErr)
    local lines = {}
    if #bars == 0 then lines[1] = PREFIX .. "no action bars loaded" end
    for _, bar in ipairs(bars) do formatBar(lines, bar) end
    if packSlots == nil then
        lines[#lines + 1] = PREFIX .. (packErr or "backpack unavailable")
    else
        lines[#lines + 1] = PREFIX .. "backpack: " .. #packSlots .. " slots"
        lines[#lines + 1] = PACK_HEADER
        for _, p in ipairs(packSlots) do
            lines[#lines + 1] = string.format(PACK_ROW, p.dynamicID, show(p.objID), show(p.invObjID),
                show(p.x), show(p.y), show(p.w), show(p.h), yesno(p.visible), show(p.type))
        end
    end
    return table.concat(lines, "\n")
end

-- Makes a component purely visual: never takes or blocks clicks on the game UI.
local function inert(c)
    c.clickthrough = true
    c.enabled = false
end

---@return ui.ComponentCollection|nil
local function topLayer()
    local top = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP)
    ---@cast top ui.ComponentCollection|nil
    return top
end

---@param top ui.ComponentCollection
---@return ui.Layer|nil
local function findOverlay(top)
    local existing = top:GetChild(OVERLAY_CATEGORY, OVERLAY_DYNAMIC_ID)
    if existing ~= nil and existing.type == ui.ComponentType.LAYER then
        ---@cast existing ui.Layer
        return existing
    end
    return nil
end

---@param top ui.ComponentCollection
---@return ui.Layer|nil
local function getOverlay(top)
    local layer = findOverlay(top)
    if layer ~= nil then return layer end
    layer = ui.Layer.new(top, OVERLAY_CATEGORY, OVERLAY_DYNAMIC_ID)
    if layer == nil then return nil end
    layer:SetPos(0, 0)
    layer:SetSize(0, 0, 1, 1)
    inert(layer)
    return layer
end

-- Outline at a global screen box, with a one-line tag alternating above/below by `index`.
---@param layer ui.Layer
local function outline(layer, index, x, y, w, h, label, rgba)
    local ox, oy = x - round(layer.xyGlobal.x), y - round(layer.xyGlobal.y)
    local colour = Vector4.new(rgba[1], rgba[2], rgba[3], rgba[4])

    local box = ui.Rectangle.new(layer)
    box.fill = false
    box.outlineThickness = 2
    box.colour = colour
    box:SetPos(ox, oy)
    box:SetSize(w, h)
    inert(box)

    local tag = ui.Text.new(layer)
    tag.content = label
    tag.font = id.Font.MUSEO_SANS_15PT_REGULAR
    tag.colour = colour
    tag:SetSize(80, 18)
    if index % 2 == 1 then tag:SetPos(ox, oy - 20) else tag:SetPos(ox, oy + h + 2) end
    inert(tag)
end

function Inspector.Run()
    local bars = ActionBar.ReadBars()
    local packSlots, packErr = Backpack.ReadSlots()
    local report = Inspector.FormatReport(bars, packSlots, packErr)
    print(report)
    -- The client console can't be copied from; PersistentDB lands in
    -- RuneScape-BETA\plugins\PluginData.db (SQLite), which can be read off disk.
    PersistentDB:Set(REPORT_KEY, report)

    local top = topLayer()
    local layer = top and getOverlay(top)
    if layer == nil then
        print(PREFIX .. "plugin layer missing")
        return
    end
    layer:DeleteAll()
    for _, bar in ipairs(bars) do
        for _, s in ipairs(bar.slots) do
            if s.visible and s.x ~= nil then
                local label = "b" .. bar.index .. ":" .. (s.key or "?") .. " " .. show(s.spriteID)
                outline(layer, s.index, s.x, s.y, s.w, s.h, label, GREEN)
            end
        end
    end
    for i, p in ipairs(packSlots or {}) do
        if p.visible and p.objID ~= nil and p.objID >= 0 then
            outline(layer, i, p.x, p.y, p.w, p.h, tostring(p.objID), CYAN)
        end
    end
end

-- Removes the overlay entirely (called on plugin shutdown).
function Inspector.Clear()
    local top = topLayer()
    if top ~= nil and findOverlay(top) ~= nil then
        top:Delete(OVERLAY_CATEGORY, OVERLAY_DYNAMIC_ID)
    end
end

return Inspector
