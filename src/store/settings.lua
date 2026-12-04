-- Player settings (P4 settings page): defaults, validation, PersistentDB "settings", and the options
-- Session.Arm takes. Changes save immediately and apply to the next arm.
local KeyLabel = require("game/keylabel")

local Settings = {}

local KEY = "settings"
-- Allowed values per setting, default first (spec table "Settings").
Settings.CHOICES = {
    style = { "drop", "shrink" },
    lookAhead = { 6, 3, 9 },
    palette = { "default", "colourblind" },
    effects = { "full", "minimal" },
    hud = { "player", "bar" },
    itemPref = { "bar", "pack" },
    assistTick = { "on", "off" },
}

local current

local function defaultKeys()
    return { type(GameKey) == "table" and GameKey.TAB or nil }
end

local function allowed(key, value)
    for _, v in ipairs(Settings.CHOICES[key] or {}) do if v == value then return true end end
    return false
end

local function validKeys(value)
    return type(value) == "table" and #value >= 1 and #value <= 2 and KeyLabel.FromGameKeys(value) ~= nil
end

-- Stored flat: targetKeys as "81,80" (lists in structured data are unverified in game).
local function keysToString(keys)
    local parts = {}
    for i, k in ipairs(keys) do parts[i] = tostring(k) end
    return table.concat(parts, ",")
end

local function keysFromString(text)
    if type(text) ~= "string" then return nil end
    local keys = {}
    for n in text:gmatch("[^,]+") do keys[#keys + 1] = tonumber(n) end
    return keys
end

local function copyList(list)
    local out = {}
    for i, v in ipairs(list) do out[i] = v end
    return out
end

---@return table settings
function Settings.Load()
    local stored = PersistentDB:Get(KEY)
    if type(stored) ~= "table" then stored = {} end
    current = {}
    for key, values in pairs(Settings.CHOICES) do
        current[key] = allowed(key, stored[key]) and stored[key] or values[1]
    end
    local keys = keysFromString(stored.targetKeys)
    current.targetKeys = validKeys(keys) and keys or defaultKeys()
    return current
end

---@return table settings (live; do not modify)
function Settings.Get()
    return current or Settings.Load()
end

---@param key string
---@param value any
---@return boolean ok false when the key or value is not allowed
function Settings.Set(key, value)
    local s = Settings.Get()
    if key == "targetKeys" then
        if not validKeys(value) then return false end
        s.targetKeys = copyList(value)
    elseif Settings.CHOICES[key] ~= nil and allowed(key, value) then
        s[key] = value
    else
        return false
    end
    local stored = {}
    for k, v in pairs(s) do stored[k] = v end
    stored.targetKeys = keysToString(s.targetKeys)
    PersistentDB:Set(KEY, stored)
    return true
end

---@return table opts for Session.Arm (a fresh copy)
function Settings.ToSessionOpts()
    local s = Settings.Get()
    local o = {}
    for key in pairs(Settings.CHOICES) do o[key] = s[key] end
    o.targetKey = KeyLabel.FromGameKeys(s.targetKeys)
    return o
end

return Settings
