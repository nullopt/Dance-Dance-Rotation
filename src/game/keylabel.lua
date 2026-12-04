-- Parses action-bar keybind labels ("s-D", "c-1", "PgDn") into a GameKey name plus modifiers, and
-- matches them against Event.KeyDown payloads. Pure: no game state is read.
local KeyLabel = {}

-- ModifierKey bits (docs/api/core/keyboard.md); META (8) is excluded from the comparison.
local SHIFT, CTRL, ALT = 1, 2, 4

-- Non-letter, non-digit labels -> GameKey field names.
local NAMED = {
    DEL = "DELETE", INS = "INSERT", PGDN = "PAGE_DOWN", PGUP = "PAGE_UP", HOME = "HOME", END = "END",
    SPACE = "SPACE", TAB = "TAB", ESC = "ESCAPE", ["="] = "EQUALS", ["-"] = "MINUS", ["/"] = "SLASH",
    ["\\"] = "BACKSLASH", [","] = "COMMA", ["."] = "FULLSTOP", [";"] = "SEMICOLON", ["'"] = "APOSTROPHE",
    ["#"] = "HASH", ["["] = "LEFT_BRACKET", ["]"] = "RIGHT_BRACKET",
}

local function bitSet(value, bit) return math.floor(value / bit) % 2 == 1 end

---@class KeyLabel.Parsed
---@field key string    GameKey field name, e.g. "D", "_1", "PAGE_DOWN"
---@field shift boolean
---@field ctrl boolean
---@field alt boolean

---@param label string|nil
---@return KeyLabel.Parsed|nil
function KeyLabel.Parse(label)
    if type(label) ~= "string" or label == "" then return nil end
    local parsed = { shift = false, ctrl = false, alt = false }
    local rest = label
    while true do
        local prefix, tail = rest:match("^([sScCaA])%-(.+)$")
        if prefix == nil then break end
        prefix = prefix:lower()
        if prefix == "s" then parsed.shift = true elseif prefix == "c" then parsed.ctrl = true else parsed.alt = true end
        rest = tail
    end
    local upper = rest:upper()
    if upper:match("^%a$") then
        parsed.key = upper
    elseif upper:match("^%d$") then
        parsed.key = "_" .. upper
    elseif upper:match("^F%d%d?$") and tonumber(upper:sub(2)) <= 12 then
        parsed.key = upper
    else
        parsed.key = NAMED[upper]
    end
    if parsed.key == nil then return nil end
    return parsed
end

local MODIFIER_KEYS = { SHIFT = "shift", CONTROL = "ctrl", ALT = "alt" }

-- A PrettyUI KeybindField value (list of GameKey IDs, modifiers are keys) -> parsed form.
-- Exactly one non-modifier key is required.
---@param ids integer[]|nil
---@return KeyLabel.Parsed|nil
function KeyLabel.FromGameKeys(ids)
    if type(ids) ~= "table" or type(GameKey) ~= "table" then return nil end
    -- GameKey.FromID is the documented lookup (PrettyUI's KeybindField uses it); the enum's iteration order
    -- is not documented, so pairs() is only a fallback (plain tables in the test mock).
    local nameOf = {}
    if type(GameKey.FromID) ~= "function" then
        for name, value in pairs(GameKey) do
            if type(value) == "number" then nameOf[value] = name end
        end
    end
    local function lookup(id)
        if type(GameKey.FromID) == "function" then return GameKey.FromID(id) end
        return nameOf[id]
    end
    local parsed = { shift = false, ctrl = false, alt = false }
    for _, id in ipairs(ids) do
        local name = type(id) == "number" and lookup(id) or nil
        if name == nil then return nil end
        if MODIFIER_KEYS[name] then
            parsed[MODIFIER_KEYS[name]] = true
        elseif parsed.key ~= nil then
            return nil
        else
            parsed.key = name
        end
    end
    if parsed.key == nil then return nil end
    return parsed
end

---@param parsed KeyLabel.Parsed|nil
---@param gameKey integer
---@param modifiers integer
---@return boolean
function KeyLabel.Matches(parsed, gameKey, modifiers)
    if parsed == nil or GameKey[parsed.key] ~= gameKey then return false end
    local m = modifiers or 0
    return bitSet(m, SHIFT) == parsed.shift and bitSet(m, CTRL) == parsed.ctrl and bitSet(m, ALT) == parsed.alt
end

return KeyLabel
