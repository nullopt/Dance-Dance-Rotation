-- Finds where each rotation action lives on the player's bars/backpack and builds the pre-start checklist.
-- Abilities match by icon (spriteID); items by item ID on a bar slot (objID) or in the backpack.
-- Only visible slots count: a hidden bar or closed backpack tab can't be pressed.
local KeyLabel = require("game/keylabel")

local Locator = {}

local function barPlace(bar, s)
    return { where = "bar", bar = bar.index, slot = s.index, label = s.key, parsed = KeyLabel.Parse(s.key),
             x = s.x, y = s.y, w = s.w, h = s.h }
end

local function packPlace(p)
    return { where = "pack", dyn = p.dynamicID, x = p.x, y = p.y, w = p.w, h = p.h }
end

local function barPlaces(bars, matches)
    local out = {}
    for _, bar in ipairs(bars) do
        for _, s in ipairs(bar.slots) do
            if s.visible and s.x ~= nil and matches(s) then out[#out + 1] = barPlace(bar, s) end
        end
    end
    return out
end

local function packPlaces(packSlots, objID)
    local out = {}
    for _, p in ipairs(packSlots or {}) do
        if p.visible and p.objID == objID then out[#out + 1] = packPlace(p) end
    end
    return out
end

local function describe(place)
    if place.where == "target" then return "target" end
    if place.where == "pack" then return "backpack" end
    if place.parsed == nil then return "bar " .. place.bar .. " · no keybind (click only)" end
    return "bar " .. place.bar .. " · " .. place.label
end

local function concat(a, b)
    local out = {}
    for _, v in ipairs(a) do out[#out + 1] = v end
    for _, v in ipairs(b) do out[#out + 1] = v end
    return out
end

-- Places for one action, primary first; nil when it can't be found.
local function placesFor(action, bars, packSlots, itemPref)
    if action.kind == "target" then return { { where = "target" } } end
    if action.kind == "ability" then
        return barPlaces(bars, function(s) return s.spriteID == action.spriteID end)
    end
    if action.kind == "item" then
        local onBars = barPlaces(bars, function(s) return s.objID == action.objID end)
        local inPack = packPlaces(packSlots, action.objID)
        if itemPref == "pack" then return concat(inPack, onBars) end
        return concat(onBars, inPack)
    end
    return {}
end

---@param rotation Rotation
---@param bars ActionBar.Bar[]
---@param packSlots BackpackSlot[]|nil
---@param itemPref "bar"|"pack"
---@return table<string, {primary: table, alts: table[]}> locations
---@return {name: string, ok: boolean, text: string}[] checklist
function Locator.Locate(rotation, bars, packSlots, itemPref)
    local locations, checklist, listed = {}, {}, {}
    local function row(id, action, places)
        if listed[id] then return end
        listed[id] = true
        local text
        if #places > 0 then text = describe(places[1])
        elseif action.kind == "item" then text = "not in backpack or bars"
        else text = "not on any bar" end
        checklist[#checklist + 1] = { name = action.name, ok = #places > 0, text = text }
    end
    for _, step in ipairs(rotation.steps) do
        -- An either-or step is one row: the first option found (else the first option, missing).
        local anyIDs, anyAction, anyPlaces = {}, nil, {}
        for _, action in ipairs(step.actions) do
            if action.kind ~= "text" then
                local places = placesFor(action, bars, packSlots, itemPref)
                if #places > 0 then locations[action.key] = { primary = places[1], alts = places } end
                local id = action.kind .. ":" .. tostring(action.spriteID or action.objID or "")
                if step.anyOf then
                    anyIDs[#anyIDs + 1] = id
                    if anyAction == nil or (#anyPlaces == 0 and #places > 0) then anyAction, anyPlaces = action, places end
                else
                    row(id, action, places)
                end
            end
        end
        if anyAction ~= nil then row("any:" .. table.concat(anyIDs, ","), anyAction, anyPlaces) end
    end
    return locations, checklist
end

return Locator
