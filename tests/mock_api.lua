---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, missing-fields
-- Fake RS3 Client API globals (ui, id, ...) for running plugin modules under plain Lua.
local Mock = {}

-- Action bars (ids from stubs Component.csv): main bar 1430, bars 2-5 = 1670-1673, 14 slots each.
local BARS = {
    { 1430, "TOPLEVEL_V2_COMBAT_BAR__" },
    { 1670, "TOPLEVEL_V2_COMBAT_BAR2__" },
    { 1671, "TOPLEVEL_V2_COMBAT_BAR3__" },
    { 1672, "TOPLEVEL_V2_COMBAT_BAR4__" },
    { 1673, "TOPLEVEL_V2_COMBAT_BAR5__" },
}
local SLOT_COUNT = 14
local PARTS = { BUTTON = 0, GRAPHIC = 1, TEXT = 2, COOLDOWN = 3, QUEUE_ANIM = 4, WHITE_FLASH_RECT = 5 }
local TOP_LAYER_ID = 96797567
local BACKPACK_IF = 1473
local ITEM_LAYER_ID = BACKPACK_IF * 65536 + 5
local TARGET_IF = 1490
local TARGET_NAME_ID = TARGET_IF * 65536 + 21
local TARGETING_IF = 1488
local MARKER_ID = 97517572 -- TOPLEVEL_V2_TARGETING__TARGET

-- Unique fake combined IDs; the code under test only looks them up by name.
local function combined(interfaceID, slot, part)
    return interfaceID * 65536 + 100 + slot * 10 + PARTS[part]
end

-- bars[b] = 14 slot tables for bar b (1-5), nil => that bar's interface is not loaded.
-- slot = { button = {...}, graphic = {...}, text = {...} } (any part may be omitted).
-- extras.loadedInterfaces: extra interface IDs reported as loaded (e.g. {640}).
-- extras.backpack: nil => inventory interface not loaded; else
--   { children = { Mock.item(...), ... }, inv = { [slotIndex] = objID | false } }
--   (inv = nil => Inventory.Find returns nil).
-- extras.target: { panelName = "Training dummy" | nil, npcs = { Mock.npc(...) }, player = { position, facing } }
--   Projection: ScreenConvert.Vector3ToScreen(v) = (v.x * 10, v.z * 10).
function Mock.install(bars, extras)
    bars, extras = bars or {}, extras or {}
    local components = {}
    local loaded = {}
    for _, i in ipairs(extras.loadedInterfaces or {}) do loaded[i] = true end
    id = { Component = {} }
    for b, bar in ipairs(BARS) do
        local interfaceID, prefix = bar[1], bar[2]
        local slots = bars[b]
        if slots then loaded[interfaceID] = true end
        for n = 1, SLOT_COUNT do
            for part in pairs(PARTS) do
                id.Component[prefix .. part .. "_" .. n] = combined(interfaceID, n, part)
            end
            local s = slots and slots[n]
            if s then
                components[combined(interfaceID, n, "BUTTON")] = s.button
                components[combined(interfaceID, n, "GRAPHIC")] = s.graphic
                components[combined(interfaceID, n, "TEXT")] = s.text
                components[combined(interfaceID, n, "COOLDOWN")] = s.cooldown
                components[combined(interfaceID, n, "QUEUE_ANIM")] = s.queue
                components[combined(interfaceID, n, "WHITE_FLASH_RECT")] = s.flash
            end
        end
    end
    id.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = TOP_LAYER_ID
    id.Component.TOPLEVEL_V2_INVENTORY__ITEM_LAYER = ITEM_LAYER_ID
    local pack = extras.backpack
    if pack then
        loaded[BACKPACK_IF] = true
        local itemLayer = { type = "LAYER" }
        function itemLayer:IterateDynamicComponents(callback)
            for _, child in ipairs(pack.children or {}) do
                -- In-game (Beta 2026-12-03) the flag was false for every on-screen item; model that.
                if callback(child, false) then return end
            end
        end
        components[ITEM_LAYER_ID] = itemLayer
    end
    id.Component.TOPLEVEL_V2_TARGET_INFO__NAME = TARGET_NAME_ID
    local tgt = extras.target or {}
    if tgt.panelName then
        loaded[TARGET_IF] = true
        components[TARGET_NAME_ID] = { type = "LABEL", content = tgt.panelName, visibleGlobal = tgt.panelVisible ~= false }
    end
    NPCList = {}
    function NPCList.ByName(name)
        local out = {}
        for _, n in ipairs(tgt.npcs or {}) do if n.displayName == name then out[#out + 1] = n end end
        return out
    end
    Player = { GetEntity = function()
        if tgt.noPlayer then return nil end
        return tgt.player or { position = { x = 0, y = 0, z = 0 }, facing = 0 }
    end }
    Vector3 = { new = function(x, y, z) return { x = x, y = y, z = z } end }
    id.Component.TOPLEVEL_V2_TARGETING__TARGET = MARKER_ID
    if extras.marker then
        loaded[TARGETING_IF] = true
        components[MARKER_ID] = extras.marker
    end
    local where = extras.world or {}
    World = {
        IsRegion = function() return where.region == true end,
        GetMapSquareBounds = function() return where.bounds end,
    }
    ScreenConvert = { Vector3ToScreen = function(v) return { x = v.x * 10, y = v.z * 10 } end }
    config = { Inv = { INV = { id = 93 } } }
    Inventory = {}
    function Inventory.Find(cfg)
        if not (pack and pack.inv) or cfg ~= config.Inv.INV then return nil end
        local inv = { isValid = pack.invValid ~= false, slotCount = pack.slotCount or 28 }
        function inv:GetSlot(index)
            local objID = pack.inv[index]
            if objID then return { obj = { id = objID }, count = 1 } end
            return { obj = nil, count = 0 }
        end
        return inv
    end
    id.Font = { MUSEO_SANS_15PT_REGULAR = 1, MUSEO_SANS_19PT_BOLD = 19, MUSEO_SANS_24PT_BOLD = 24,
                CINZEL_48PT_BOLD = 48, CINZEL_72PT_BOLD = 72, CINZEL_90PT_BOLD = 90 }
    id.StyleSheet = { DEFAULT = 101, BUTTON_DEFAULT = 102 }
    ui = {
        ComponentType = { SPRITE = "SPRITE", LABEL = "LABEL", BUTTON = "BUTTON", RECTANGLE = "RECTANGLE",
                          LAYER = "LAYER", PANEL = "PANEL", CANVAS = "CANVAS" },
        Hook = { ONBUTTONPRESSED = "ONBUTTONPRESSED", ONRESIZE = "ONRESIZE" },
        AlignMode = { TOPLEFT = "TOPLEFT", CENTRE = "CENTRE", BOTTOMRIGHT = "BOTTOMRIGHT", JUSTIFY = "JUSTIFY" },
        GroupBoxHeaderAlignMode = { LEFT = "LEFT", CENTRE = "CENTRE", RIGHT = "RIGHT" },
        Interfaces = {},
    }
    function ui.Interfaces:GetInterface(interfaceID)
        if loaded[interfaceID] then return { id = interfaceID } end
        return nil
    end
    function ui.Interfaces:GetComponent(combinedID)
        if combinedID == TOP_LAYER_ID then return Mock.top end
        return components[combinedID]
    end
    Vector4 = { new = function(x, y, z, w) return { x = x, y = y, z = z, w = w } end }
    Mock.db = {}
    PersistentDB = {}
    function PersistentDB:Set(key, value) Mock.db[key] = value return true end
    function PersistentDB:Get(key) return Mock.db[key] end
    function PersistentDB:Delete(key) Mock.db[key] = nil return true end
    Mock.created = { LAYER = 0, RECTANGLE = 0, LABEL = 0, PANEL = 0, BUTTON = 0, GROUPBOX = 0, CANVAS = 0, SPRITE = 0 }
    -- Canvas: records draw calls in `ops` ({kind, x, y, w, h, ...}); Clear empties them.
    ui.Canvas = { new = function(parent, cat, dyn)
        local c = Mock.newChild(parent, "CANVAS", cat, dyn)
        c.ops, c.clears = {}, 0
        function c:Clear() self.ops = {}; self.clears = self.clears + 1 end
        function c:AddOutline(x, y, w, h, t, col) self.ops[#self.ops + 1] = { kind = "outline", x = x, y = y, w = w, h = h, t = t, col = col } end
        function c:AddRectangle(x, y, w, h, col) self.ops[#self.ops + 1] = { kind = "rect", x = x, y = y, w = w, h = h, col = col } end
        function c:AddTriangle(x0, y0, x1, y1, x2, y2, col) self.ops[#self.ops + 1] = { kind = "tri", pts = { x0, y0, x1, y1, x2, y2 }, col = col } end
        function c:AddGradientV(x, y, w, h, a, b) self.ops[#self.ops + 1] = { kind = "gradientV", x = x, y = y, w = w, h = h, top = a, bottom = b } end
        return c
    end }
    ui.Layer = { new = function(parent, cat, dyn) return Mock.newChild(parent, "LAYER", cat, dyn) end }
    ui.Rectangle = { new = function(parent, cat, dyn) return Mock.newChild(parent, "RECTANGLE", cat, dyn) end }
    ui.Sprite = { new = function(parent, cat, dyn) return Mock.newChild(parent, "SPRITE", cat, dyn) end }
    ui.Text = { new = function(parent, cat, dyn)
        local t = Mock.newChild(parent, "LABEL", cat, dyn)
        function t:AlignTo(h, v) self.align = { h, v or h } end
        return t
    end }
    ui.Panel = { new = function(parent, cat, dyn) return Mock.newChild(parent, "PANEL", cat, dyn) end }
    ui.GroupBox = { new = function(parent, cat, dyn)
        local g = Mock.newChild(parent, "GROUPBOX", cat, dyn)
        function g:SetHeaderLayout(...) self.header = { ... } end
        return g
    end }
    ui.Button = { new = function(parent, cat, dyn)
        local b = Mock.newChild(parent, "BUTTON", cat, dyn)
        b.hooks = {}
        function b:Subscribe(hook, ref, fn) if fn == nil then fn = ref end self.hooks[hook] = fn end
        return b
    end }
    Mock.top = Mock.collection("LAYER", 0, 0)
end

-- A fake component; collections (layers) also track children.
function Mock.collection(ctype, gx, gy)
    local c = { type = ctype, xyGlobal = { x = gx, y = gy }, children = {}, byId = {} }
    function c:SetPos(x, y) self.pos = { x = x, y = y } end
    function c:SetSize(...) self.sizeArgs = { ... } end
    function c:Subscribe(hook, ref, fn) self.hooks = self.hooks or {}; self.hooks[hook] = fn end
    function c:GetChild(cat, dyn) return self.byId[cat .. ":" .. dyn] end
    function c:DeleteAll() self.children, self.byId = {}, {} end
    function c:Delete(cat, dyn)
        local key = cat .. ":" .. dyn
        local victim = self.byId[key]
        self.byId[key] = nil
        for i, ch in ipairs(self.children) do
            if ch == victim then table.remove(self.children, i) break end
        end
    end
    return c
end

function Mock.newChild(parent, ctype, cat, dyn)
    -- Real client (Beta 2026-12-03): dynamic IDs must be 0..4096.
    if dyn ~= nil and (dyn < 0 or dyn > 4096) then
        error("Failed to create " .. ctype .. " (category=" .. tostring(cat) .. " ID=" .. dyn .. ") - invalid dynamic ID, expected a value between 0 and 4096", 2)
    end
    -- New children report their global position as the parent's (offset applied by SetPos is ignored).
    local c = Mock.collection(ctype, parent.xyGlobal.x, parent.xyGlobal.y)
    -- Real components: `visible` is read-only (docs ui/component.md); `hidden` is the writable flag.
    setmetatable(c, { __newindex = function(t, k, v)
        if k == "visible" then error("visible is read-only", 2) end
        rawset(t, k, v)
    end })
    parent.children[#parent.children + 1] = c
    if cat ~= nil and dyn ~= nil then parent.byId[cat .. ":" .. dyn] = c end
    Mock.created[ctype] = Mock.created[ctype] + 1
    return c
end

function Mock.childrenOfType(parent, ctype)
    local out = {}
    for _, ch in ipairs(parent.children) do if ch.type == ctype then out[#out + 1] = ch end end
    return out
end

-- A normal, fully visible slot.
function Mock.slot(key, spriteID, x, y)
    return {
        button = { type = "BUTTON", xyGlobal = { x = x, y = y }, width = 34, height = 34,
                   visibleGlobal = true, isRestricted = false },
        graphic = { type = "SPRITE", spriteID = spriteID, isRestricted = false },
        text = { type = "LABEL", content = key, isRestricted = false },
    }
end

function Mock.fullBar()
    local slots = {}
    for n = 1, SLOT_COUNT do slots[n] = Mock.slot("K" .. n, 14000 + n, 575 + 37 * n, 988) end
    slots[1] = Mock.slot("A", 14271, 612, 988)
    return slots
end

-- A backpack item-layer child (item sprite) at dynamic ID dyn.
function Mock.item(dyn, objID, x, y)
    return { dynamicID = dyn, type = "SPRITE", associatedObjectID = objID, xyGlobal = { x = x, y = y },
             width = 36, height = 32, visibleGlobal = true }
end

-- A target candidate NPC; aabb spans (x0,y0,z0)-(x1,y1,z1) around position.
function Mock.npc(uid, name, x, z, aabb)
    return { uid = uid, displayName = name, isValid = true, position = { x = x, y = 0, z = z },
             aabb = aabb or { minimum = { x = x - 1, y = 0, z = z - 1 }, maximum = { x = x + 1, y = 2, z = z + 1 } } }
end

return Mock
