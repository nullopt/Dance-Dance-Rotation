-- Turns game input into presses the judge understands. Pure apart from reading id.Component names.
-- Key presses match slot keybind labels; menu selections cover mouse clicks on bar slots, backpack
-- items, and "Attack" on an NPC (all verified on Beta 2026-12-03).
local ActionBar = require("game/actionbar")
local KeyLabel = require("game/keylabel")

local Input = {}

local BACKPACK_INTERFACE, BACKPACK_ITEM_LAYER_STATIC = 1473, 5

---@class Input.Press
---@field kind "slot"|"pack"|"target"
---@field bar integer|nil
---@field slot integer|nil
---@field dyn integer|nil
---@field uid integer|nil      NPC uid for an Attack click
---@field tabbed boolean|nil   true for a Target Cycle key press

---@param gameKey integer
---@param modifiers integer
---@param bars ActionBar.Bar[]
---@param targetKey KeyLabel.Parsed|nil
---@return Input.Press[]
function Input.FromKey(gameKey, modifiers, bars, targetKey)
    local presses = {}
    for _, bar in ipairs(bars) do
        for _, s in ipairs(bar.slots) do
            if KeyLabel.Matches(KeyLabel.Parse(s.key), gameKey, modifiers) then
                presses[#presses + 1] = { kind = "slot", bar = bar.index, slot = s.index }
            end
        end
    end
    if KeyLabel.Matches(targetKey, gameKey, modifiers) then
        presses[#presses + 1] = { kind = "target", tabbed = true }
    end
    return presses
end

-- Slot number whose GRAPHIC_n component has this static ID on the given bar, or nil.
local function slotForStatic(prefix, staticID)
    for n = 1, ActionBar.SLOT_COUNT do
        local combined = id.Component[prefix .. "GRAPHIC_" .. n]
        if combined ~= nil and combined % 65536 == staticID then return n end
    end
    return nil
end

---@param entry table|nil MiniMenuEntry
---@return Input.Press|nil
function Input.FromMenu(entry)
    -- The real client passes userdata (a native MiniMenuEntry), tests pass tables.
    if type(entry) ~= "table" and type(entry) ~= "userdata" then return nil end
    local npc = entry.npcData and entry.npcData.entity
    local verb = type(entry.verbText) == "string" and entry.verbText:lower() or ""
    if npc ~= nil and verb:find("attack", 1, true) then return { kind = "target", uid = npc.uid } end
    local c = entry.componentData and entry.componentData.component
    if c == nil then return nil end
    if c.interfaceID == BACKPACK_INTERFACE and c.staticID == BACKPACK_ITEM_LAYER_STATIC then
        return { kind = "pack", dyn = c.dynamicID }
    end
    for index, bar in ipairs(ActionBar.BARS) do
        if c.interfaceID == bar[1] then
            local n = slotForStatic(bar[2], c.staticID)
            if n ~= nil then return { kind = "slot", bar = index, slot = n } end
            return nil
        end
    end
    return nil
end

return Input
