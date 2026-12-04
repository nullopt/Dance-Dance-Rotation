-- Reads the player's action bars: main bar (interface 1430, TOPLEVEL_V2_COMBAT_BAR) and bars 2-5
-- (1670-1673, TOPLEVEL_V2_COMBAT_BAR2..5), 14 slots each.
-- Not interface 640 (COMBATV2_ACTIONBAR): in-game, that was not loaded with the main bar visible.
-- Pure read: never creates or changes components, never errors on missing ones.
local ActionBar = {}

ActionBar.SLOT_COUNT = 14

-- { interface ID, component name prefix } per bar index 1-5 (also used by run/input.lua; read-only).
local BARS = {
    { 1430, "TOPLEVEL_V2_COMBAT_BAR__" },
    { 1670, "TOPLEVEL_V2_COMBAT_BAR2__" },
    { 1671, "TOPLEVEL_V2_COMBAT_BAR3__" },
    { 1672, "TOPLEVEL_V2_COMBAT_BAR4__" },
    { 1673, "TOPLEVEL_V2_COMBAT_BAR5__" },
}
ActionBar.BARS = BARS

---@class ActionBarSlot
---@field index integer
---@field key string|nil        keybind text shown on the slot ("" if restricted)
---@field spriteID integer|nil  ability icon sprite ID
---@field objID integer|nil     item ID when the slot holds an item (GRAPHIC associatedObjectID)
---@field x integer|nil         global screen X of the slot button
---@field y integer|nil
---@field w integer|nil
---@field h integer|nil
---@field visible boolean
---@field restricted boolean    true if any of the slot's components is restricted
---@field types {button: any, graphic: any, text: any}

---@class ActionBar.Bar
---@field index integer        bar number 1-5
---@field interfaceID integer
---@field slots ActionBarSlot[]

-- xyGlobal is a Float Vector2 and may be fractional under UI scaling; SetPos takes Int.
local function round(v) return math.floor(v + 0.5) end

local function component(prefix, part, n)
    local combinedID = id.Component[prefix .. part .. "_" .. n]
    if combinedID == nil then return nil end
    return ui.Interfaces:GetComponent(combinedID)
end

---@param prefix string
---@param n integer
---@return ActionBarSlot
local function readSlot(prefix, n)
    local button = component(prefix, "BUTTON", n)
    local graphic = component(prefix, "GRAPHIC", n)
    local text = component(prefix, "TEXT", n)
    local slot = {
        index = n,
        visible = false,
        restricted = false,
        types = {
            button = button and button.type,
            graphic = graphic and graphic.type,
            text = text and text.type,
        },
    }
    if button then
        slot.x, slot.y = round(button.xyGlobal.x), round(button.xyGlobal.y)
        slot.w, slot.h = round(button.width), round(button.height)
        slot.visible = button.visibleGlobal == true
        slot.restricted = button.isRestricted == true
    end
    if graphic then
        if graphic.type == ui.ComponentType.SPRITE then
            ---@cast graphic ui.Sprite
            slot.spriteID = graphic.spriteID
            slot.objID = graphic.associatedObjectID
        end
        slot.restricted = slot.restricted or graphic.isRestricted == true
    end
    if text then
        if text.type == ui.ComponentType.LABEL then slot.key = text.content end
        slot.restricted = slot.restricted or text.isRestricted == true
    end
    return slot
end

-- Loaded bars only, in bar order; empty when none are loaded.
---@return ActionBar.Bar[]
function ActionBar.ReadBars()
    local bars = {}
    for index, bar in ipairs(BARS) do
        local interfaceID, prefix = bar[1], bar[2]
        if ui.Interfaces:GetInterface(interfaceID) ~= nil then
            local slots = {}
            for n = 1, ActionBar.SLOT_COUNT do slots[n] = readSlot(prefix, n) end
            bars[#bars + 1] = { index = index, interfaceID = interfaceID, slots = slots }
        end
    end
    return bars
end

return ActionBar
