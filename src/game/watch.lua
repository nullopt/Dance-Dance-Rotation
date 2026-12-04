-- Tells when the player's action bars or backpack changed, so a page showing them can read them again.
-- Verified on Beta 2026-12-04: a bar slot change fires VarTransmit for ACTIONBAR<n>_INT<m> (ability) /
-- ACTIONBAR<n>_OBJ<m> (item), a bar swap for COMBATV2_ACTIONBAR_CURRENT_BAR_BASE_VAR_<n>, a backpack change
-- InventoryUpdated for inventory 93. The callback runs DELAY logic ticks later, after the bar redraws.
-- The watch has no Logic subscription of its own: the owner passes every Logic tick to Watch.Tick.
local Watch = {}

local REFS = { var = "ddr-watch-var", inv = "ddr-watch-inv" }
local DELAY, BACKPACK_INV = 2, 93
local onChange  -- fun(), set by Watch.Start
local logicTick -- latest tick given to Watch.Tick; nil until the first one
local dirtyAt   -- logic tick of the first unhandled change (false: changed before the first tick)

local function isBarVar(name)
    return type(name) == "string" and (name:match("^ACTIONBAR%d+_INT%d+$") or name:match("^ACTIONBAR%d+_OBJ%d+$")
        or name:match("^COMBATV2_ACTIONBAR_CURRENT_BAR_BASE_VAR_%d+$")) ~= nil
end

local function mark()
    if dirtyAt == nil then dirtyAt = logicTick or false end
end

local function onVar(e)
    if e.var ~= nil and isBarVar(e.var.configName) then mark() end
end

local function onInventory(e)
    if e.inv ~= nil and e.inv.id == BACKPACK_INV then mark() end
end

---@param fn fun() called once per burst of changes, DELAY logic ticks after the first one
function Watch.Start(fn)
    onChange = fn
    logicTick, dirtyAt = nil, nil
    Event.VarTransmit.Subscribe(REFS.var, onVar)
    Event.InventoryUpdated.Subscribe(REFS.inv, onInventory)
end

---@param tick integer the Logic event's logicTick
function Watch.Tick(tick)
    logicTick = tick
    if dirtyAt == nil then return end
    if dirtyAt == false then dirtyAt = tick return end
    if tick - dirtyAt < DELAY then return end
    dirtyAt = nil
    onChange()
end

function Watch.Stop()
    Event.VarTransmit.Unsubscribe(REFS.var)
    Event.InventoryUpdated.Unsubscribe(REFS.inv)
end

return Watch
