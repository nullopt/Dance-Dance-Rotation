-- The rotation list (P4): two built-in test rotations (built from the live bars at Start) and rotations imported
-- from DDR1 codes. Imported rotations are stored as one string in PersistentDB "rotations": their codes joined by
-- newlines (a code never holds a raw newline: the encoder percent-encodes control characters). A plain string
-- avoids relying on list round trips in structured data, unverified in game. The selected rotation is in
-- "ui_state". Stored lines that no longer decode are skipped but kept in storage (never lost).
local Rotation = require("rotation/normalize")
local RotationCode = require("rotation/code")
local TestRotation = require("rotation/builtin")

local Library = {}

local ROTATIONS_KEY, UI_KEY = "rotations", "ui_state"
local OLD_KEY = "charts" -- used before the chart -> rotation rename (2026-12-04); moved over on load
local BUILTINS = {
    { id = "test-combo", label = "Test: combo (built-in)" },
    { id = "test-basic", label = "Test: bar 1 (built-in)" },
    { id = "test-rapid", label = "Test: Rapid Fire 4.8 s (built-in)" },
}

local stored = {}   -- stored codes (lines of PersistentDB "rotations"), in order (good and bad)
local imported = {} -- { id, title, steps, code, raw } for entries that decode, in order
local selected

local function isBuiltin(id)
    for _, b in ipairs(BUILTINS) do if b.id == id then return true end end
    return false
end

-- Decoded + validated rotation for a code, or nil, message.
local function parse(code)
    local raw, err = RotationCode.Decode(code)
    if raw == nil then return nil, err end
    local rotation, cerr = Rotation.Normalize(raw)
    if rotation == nil then return nil, cerr end
    return { id = raw.id, title = rotation.title, steps = #rotation.steps, code = code, raw = raw }
end

local function rebuild()
    imported = {}
    for _, code in ipairs(stored) do
        local item = parse(code)
        if item ~= nil and not isBuiltin(item.id) then imported[#imported + 1] = item end
    end
end

local function exists(id)
    if isBuiltin(id) then return true end
    for _, item in ipairs(imported) do if item.id == id then return true end end
    return false
end

local function saveRotations() PersistentDB:Set(ROTATIONS_KEY, table.concat(stored, "\n")) end

-- Index in `stored` of the code whose rotation id is `id`, or nil.
local function storedIndex(id)
    for i, code in ipairs(stored) do
        local raw = RotationCode.Decode(code)
        if raw ~= nil and raw.id == id then return i end
    end
    return nil
end

local function saveState()
    local ui = PersistentDB:Get(UI_KEY)
    if type(ui) ~= "table" then ui = {} end
    ui.selected = selected
    PersistentDB:Set(UI_KEY, ui)
end

function Library.Load()
    local list = PersistentDB:Get(ROTATIONS_KEY)
    if list == nil then
        list = PersistentDB:Get(OLD_KEY)
        if type(list) == "string" then
            PersistentDB:Set(ROTATIONS_KEY, list)
            PersistentDB:Delete(OLD_KEY)
        end
    end
    stored = {}
    if type(list) == "string" then
        for line in list:gmatch("[^\n]+") do stored[#stored + 1] = line end
    end
    rebuild()
    local ui = PersistentDB:Get(UI_KEY)
    selected = type(ui) == "table" and ui.selected or nil
    if not exists(selected) then selected = BUILTINS[1].id end
end

---@return {id: string, label: string, builtin: boolean, steps: integer|nil}[]
function Library.Entries()
    local out = {}
    for _, b in ipairs(BUILTINS) do out[#out + 1] = { id = b.id, label = b.label, builtin = true } end
    for _, item in ipairs(imported) do
        out[#out + 1] = { id = item.id, label = item.title .. " · " .. item.steps .. " steps", builtin = false,
                          steps = item.steps }
    end
    return out
end

---@param code string
---@return boolean ok
---@return string message
---@return string|nil id the imported rotation's id
function Library.Import(code)
    local item, err = parse(type(code) == "string" and code:match("^%s*(.-)%s*$") or code)
    if item == nil then return false, err or "invalid rotation" end
    if isBuiltin(item.id) then return false, "id " .. item.id .. " is a built-in rotation" end
    stored[storedIndex(item.id) or (#stored + 1)] = item.code
    saveRotations()
    rebuild()
    return true, "Imported " .. item.title .. " · " .. item.steps .. " steps", item.id
end

---@param id string
---@return boolean deleted false for built-ins and unknown ids
function Library.Delete(id)
    if isBuiltin(id) then return false end
    local i = storedIndex(id)
    if i == nil then return false end
    table.remove(stored, i)
    saveRotations()
    rebuild()
    if selected == id then selected = BUILTINS[1].id; saveState() end
    return true
end

---@return string id
function Library.Selected() return selected end

---@param id string
function Library.Select(id)
    if not exists(id) then return end
    selected = id
    saveState()
end

---@param id string
---@return boolean
function Library.IsBuiltin(id) return isBuiltin(id) end

-- The raw rotation to arm (built-ins are built from the bars now).
---@param id string
---@param bars ActionBar.Bar[]
---@return table|nil raw
---@return string|nil err
function Library.Build(id, bars)
    if id == "test-combo" then
        local raw, missing = TestRotation.Combo(bars)
        if raw == nil then return nil, "combo rotation needs keys on your bars: " .. tostring(missing) end
        return raw
    elseif id == "test-basic" then
        local bar1
        for _, b in ipairs(bars or {}) do if b.index == 1 then bar1 = b end end
        local raw = TestRotation.FromBar(bar1)
        if raw == nil then return nil, "no abilities on bar 1" end
        return raw
    elseif id == "test-rapid" then
        local raw, missing = TestRotation.Rapid(bars)
        if raw == nil then return nil, "can't look up " .. tostring(missing) end
        return raw
    end
    for _, item in ipairs(imported) do
        if item.id == id then return RotationCode.Decode(item.code) end
    end
    return nil, "unknown rotation"
end

return Library
