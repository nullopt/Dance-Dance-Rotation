-- Test rotation built from whatever is on the given bar (normally bar 1) when F9 is pressed:
-- slot 1 is the trigger, then the next 6 filled slots one global cooldown (3 ticks) apart.
-- Built at arm time because the bar's abilities change with combat style.
local TestRotation = {}

local STEPS_AFTER_TRIGGER = 6
local TICKS_APART = 3

---@param bar ActionBar.Bar|nil
---@return table|nil raw rotation
function TestRotation.FromBar(bar)
    if bar == nil then return nil end
    local filled = {}
    for _, s in ipairs(bar.slots) do
        if s.spriteID ~= nil and s.spriteID >= 0 then filled[#filled + 1] = s end
    end
    if #filled == 0 then return nil end
    local function ability(s) return { kind = "ability", spriteID = s.spriteID, name = s.key ~= "" and s.key or ("slot " .. s.index) } end
    local steps = { { phase = "trigger", actions = { ability(filled[1]) } } }
    for i = 2, math.min(#filled, STEPS_AFTER_TRIGGER + 1) do
        steps[#steps + 1] = { phase = "timed", tick = (i - 1) * TICKS_APART, actions = { ability(filled[i]) } }
    end
    return { id = "test-basic", title = "Test: bar " .. bar.index, style = "Test", steps = steps }
end

-- Combo test rotation (F6): same-tick pairs, found by keybind label on any loaded bar at arm time:
--   A (trigger) -> S -> W + R -> E -> 2 + F -> G -> D, 3 ticks apart.
-- W is the user's ammo swap, 2 their vulnerability bomb. A slot holding an item becomes an item action
-- (graded on the press), anything else an ability (graded on the cast).
local COMBO = { { "A" }, { "S" }, { "W", "R" }, { "E" }, { "2", "F" }, { "G" }, { "D" } }

---@param bars ActionBar.Bar|ActionBar.Bar[]|nil one bar or all loaded bars (searched in order)
---@return table|nil raw rotation
---@return string|nil missing comma-separated keys not found on any bar
-- Filled slots by keybind label, first loaded bar first.
local function slotsByKey(bars)
    if bars.slots ~= nil then bars = { bars } end
    local byKey = {}
    for _, bar in ipairs(bars) do
        for _, s in ipairs(bar.slots) do
            -- An item slot can read icon -1 with an item ID (vuln bomb, seen in game 2026-12-04): not empty.
            local filled = (s.spriteID ~= nil and s.spriteID >= 0) or (s.objID ~= nil and s.objID >= 0)
            if s.key ~= nil and s.key ~= "" and byKey[s.key] == nil and filled then
                byKey[s.key] = s
            end
        end
    end
    return byKey
end

-- A slot as a rotation action: an item (graded on the press) or an ability (graded on the cast).
local function slotAction(s, name)
    if s.objID ~= nil and s.objID >= 0 then return { kind = "item", objID = s.objID, name = name } end
    return { kind = "ability", spriteID = s.spriteID, name = name }
end

function TestRotation.Combo(bars)
    if bars == nil then return nil, "bars" end
    local byKey = slotsByKey(bars)
    local missing, steps = {}, {}
    for i, keys in ipairs(COMBO) do
        local actions = {}
        for _, key in ipairs(keys) do
            local s = byKey[key]
            if s == nil then
                missing[#missing + 1] = key
            else
                actions[#actions + 1] = slotAction(s, key)
            end
        end
        steps[i] = i == 1 and { phase = "trigger", actions = actions }
            or { phase = "timed", tick = (i - 1) * TICKS_APART, actions = actions }
    end
    if #missing > 0 then return nil, table.concat(missing, ",") end
    return { id = "test-combo", title = "Test: combo (W+R, 2+F)", style = "Test", steps = steps }
end

-- Rapid Fire test rotation (user, 2026-12-04): can a rotation hold a 4.8 s (8 tick) channel?
--   piercing -> grico -> piercing -> deathswift (+1 tick: arrow swap) -> imbueshadows -> bolg spec -> gale -> rapid
--   -> snipe -> bolg spec
-- The arrow swap (user request 2026-12-04) is whatever is on the slot keyed W when the rotation is built; it is off
-- the GCD, so it sits 1 tick after Death's Swiftness without moving the steps after it.
-- Abilities are named by struct ID (PvME names from combat-recorder's abilitymap_pvme.lua, IDs from
-- runescape-api-stubs csvs/Struct.csv); the icon each shows on the bar is looked up in game at build time.
-- Bolg spec = the weapon special attack ("spec") with Bow of the Last Guardian equipped; the cast may report as
-- Balance by Force, so either counts. "deathswift" accepts Death's Swiftness or its greater form (Death's Shroud).
local PIERCING, GRICO, DS, GDS, IMBUE = 14663, 45048, 19251, 46276, 52796
local SPEC, BALANCE_BY_FORCE, GALESHOT, RAPID_FIRE, SNIPE = 28430, 49551, 52799, 14670, 14666
local RAPID_TICKS = 8 -- Rapid Fire channels 4.8 s
local RAPID = {
    { name = "Piercing Shot", structs = { PIERCING } },
    { name = "Greater Ricochet", structs = { GRICO } },
    { name = "Piercing Shot", structs = { PIERCING } },
    { name = "Death's Swiftness", structs = { DS, GDS } },
    { name = "Arrow swap", key = "W", after = 1 }, -- `after` ticks past the previous step; the timeline doesn't move
    { name = "Imbue Shadows", structs = { IMBUE } },
    { name = "Bolg spec", structs = { SPEC, BALANCE_BY_FORCE } },
    { name = "Galeshot", structs = { GALESHOT } },
    { name = "Rapid Fire", structs = { RAPID_FIRE }, ticks = RAPID_TICKS },
    { name = "Snipe", structs = { SNIPE } },
    { name = "Bolg spec", structs = { SPEC, BALANCE_BY_FORCE } },
}

local function structIcon(structID)
    local ok, icon = pcall(function()
        return config.Struct.FromID(structID):GetParamValue(config.Param.COMBATV2_ABILITY_ICON)
    end)
    return ok and type(icon) == "number" and icon or nil
end

---@param bars ActionBar.Bar[]|nil loaded bars (the arrow swap is found on them by key)
---@return table|nil raw rotation
---@return string|nil err the ability whose icon could not be looked up, or the missing key
function TestRotation.Rapid(bars)
    local byKey = slotsByKey(bars or {})
    local steps, tick, last = {}, 0, 0
    for i, entry in ipairs(RAPID) do
        local actions = {}
        if entry.key ~= nil then
            local s = byKey[entry.key]
            if s == nil then return nil, entry.name .. " (key " .. entry.key .. " on your bars)" end
            actions[1] = slotAction(s, entry.name)
        else
            for _, id in ipairs(entry.structs) do
                local icon = structIcon(id)
                if icon ~= nil then actions[#actions + 1] = { kind = "ability", spriteID = icon, name = entry.name } end
            end
        end
        if #actions == 0 then return nil, entry.name end
        local at = entry.after and (last + entry.after) or tick
        local step = i == 1 and { phase = "trigger", actions = actions } or { phase = "timed", tick = at, actions = actions }
        step.anyOf = #actions > 1 or nil
        steps[i] = step
        if entry.after == nil then
            last, tick = tick, tick + (entry.ticks or TICKS_APART)
        end
    end
    return { id = "test-rapid", title = "Test: Rapid Fire (4.8 s)", style = "Ranged", steps = steps }
end

return TestRotation