-- Reads the backpack's on-screen item slots (interface 1473, TOPLEVEL_V2_INVENTORY).
-- Slots are unnamed dynamic children of TOPLEVEL_V2_INVENTORY__ITEM_LAYER, so this walks them and
-- cross-checks each against the Inventory API. Named "backpack" so it never shadows the global
-- `Inventory` API table. Pure read: never creates or changes components, never errors on missing UI.
local Backpack = {}

local BACKPACK_INTERFACE = 1473

---@class BackpackSlot
---@field dynamicID integer
---@field objID integer|nil     item ID shown in the slot (associatedObjectID; -1 = empty), nil if not a sprite
---@field invObjID integer|nil  item ID the Inventory API reports for slot dynamicID+1 (verifies the mapping)
---@field x integer|nil         global screen position / size
---@field y integer|nil
---@field w integer|nil
---@field h integer|nil
---@field visible boolean
---@field type any              component type of the child

-- Component types that carry associatedObjectID (items may be built as buttons, not sprites).
local OBJECT_TYPES = {}

local function round(v) return math.floor(v + 0.5) end

-- Item ID in the backpack at a 1-based slot index, or nil when empty/unavailable.
local function inventoryObjID(inv, index)
    if inv == nil or not inv.isValid or index < 1 or index > inv.slotCount then return nil end
    local slot = inv:GetSlot(index)
    if slot == nil or slot.obj == nil then return nil end
    return slot.obj.id
end

---@return BackpackSlot[]|nil slots
---@return string|nil err
function Backpack.ReadSlots()
    if ui.Interfaces:GetInterface(BACKPACK_INTERFACE) == nil then return nil, "backpack not loaded" end
    local itemLayer = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2_INVENTORY__ITEM_LAYER)
    if itemLayer == nil then return nil, "backpack not loaded" end
    ---@cast itemLayer ui.ComponentCollection
    for _, t in ipairs({ ui.ComponentType.SPRITE, ui.ComponentType.BUTTON, ui.ComponentType.LABEL }) do
        OBJECT_TYPES[t] = true
    end
    local inv = Inventory.Find(config.Inv.INV)

    local slots = {}
    itemLayer:IterateDynamicComponents(function(child)
        local slot = {
            dynamicID = child.dynamicID,
            type = child.type,
            -- Not the callback's flag: in-game it was false for every on-screen item.
            visible = child.visibleGlobal == true,
            x = round(child.xyGlobal.x), y = round(child.xyGlobal.y),
            w = round(child.width), h = round(child.height),
            invObjID = inventoryObjID(inv, child.dynamicID + 1),
        }
        if OBJECT_TYPES[child.type] then
            ---@cast child ui.Sprite
            slot.objID = child.associatedObjectID
        end
        slots[#slots + 1] = slot
        return false -- keep iterating
    end)
    return slots, nil
end

return Backpack
