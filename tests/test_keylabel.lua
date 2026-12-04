---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch
local T = {}

local function KL()
    package.loaded["game/keylabel"] = nil
    return require("game/keylabel")
end

local function same(a, b)
    return a and b and a.key == b.key and a.shift == b.shift and a.ctrl == b.ctrl and a.alt == b.alt
end

function T.test_plain_letters_digits()
    local p = KL().Parse("A")
    assert(p.key == "A" and not p.shift and not p.ctrl and not p.alt, "A")
    assert(KL().Parse("2").key == "_2", "2")
    assert(KL().Parse("0").key == "_0", "0")
end

function T.test_modifier_prefixes()
    local K = KL()
    local s = K.Parse("s-D")
    assert(s.key == "D" and s.shift and not s.ctrl and not s.alt, "s-D")
    local c = K.Parse("c-1")
    assert(c.key == "_1" and c.ctrl and not c.shift, "c-1")
    local a = K.Parse("a-F5")
    assert(a.key == "F5" and a.alt, "a-F5")
end

function T.test_combined_modifiers()
    local K = KL()
    local p = K.Parse("c-s-1")
    assert(p.key == "_1" and p.ctrl and p.shift and not p.alt, "c-s-1")
    assert(same(K.Parse("S-D"), K.Parse("s-D")), "prefix case-insensitive")
end

function T.test_named_keys()
    local K = KL()
    local expect = { Del = "DELETE", Ins = "INSERT", PgDn = "PAGE_DOWN", PgUp = "PAGE_UP", Home = "HOME",
        End = "END", ["="] = "EQUALS", ["-"] = "MINUS", ["/"] = "SLASH", F1 = "F1", F12 = "F12", Space = "SPACE" }
    for label, key in pairs(expect) do
        local p = K.Parse(label)
        assert(p and p.key == key, label .. " -> " .. tostring(p and p.key))
    end
end

function T.test_unknown_labels()
    local K = KL()
    for _, label in ipairs({ "", "Num+", "Mouse4", "s-", "F13" }) do
        assert(K.Parse(label) == nil, "expected nil for '" .. label .. "'")
    end
    assert(K.Parse(nil) == nil, "nil")
end

function T.test_seen_in_game_labels_all_parse()
    local K = KL()
    local seen = { "A", "S", "R", "E", "F", "G", "D", "T", "Q", "W", "2", "s-D", "s-F", "Z", "s-E", "s-V", "s-W", "O",
        "s-Q", "s-R", "s-X", "s-C", "N", "J", "B", "K", "Del", "Ins", "PgDn", "s-F1", "C", "V", "4", "5", "1", "F5",
        "F6", "F7", "F8", "6", "7", "8", "9", "0", "U", "H", "X", "=", "/", "c-1" }
    for _, label in ipairs(seen) do assert(K.Parse(label) ~= nil, "failed to parse " .. label) end
end

function T.test_matches()
    GameKey = { D = 50, _1 = 17 }
    local K = KL()
    assert(K.Matches(K.Parse("s-D"), 50, 1) == true, "s-D shift")
    assert(K.Matches(K.Parse("s-D"), 50, 0) == false, "s-D without shift")
    assert(K.Matches(K.Parse("c-1"), 17, 2) == true, "c-1")
    assert(K.Matches(K.Parse("c-1"), 17, 3) == false, "c-1 with extra shift")
    assert(K.Matches(K.Parse("D"), 50, 8) == true, "META bit ignored")
    assert(K.Matches(nil, 50, 0) == false, "nil parsed")
end

function T.test_from_game_keys()
    GameKey = { TAB = 80, SHIFT = 81, CONTROL = 82, ALT = 83, D = 50, _1 = 17 }
    package.loaded["game/keylabel"] = nil
    local K = require("game/keylabel")
    local p = K.FromGameKeys({ 81, 80 })
    assert(p and p.key == "TAB" and p.shift and not p.ctrl and not p.alt, "shift+tab")
    p = K.FromGameKeys({ 17 })
    assert(p and p.key == "_1" and not p.shift, "digit")
    assert(K.FromGameKeys({ 81 }) == nil, "modifier only")
    assert(K.FromGameKeys({}) == nil and K.FromGameKeys(nil) == nil, "empty")
    assert(K.FromGameKeys({ 50, 80 }) == nil, "two plain keys")
    assert(K.FromGameKeys({ 999 }) == nil, "unknown id")
end

function T.test_from_game_keys_uses_from_id()
    -- The real enum may not iterate as name -> number; GameKey.FromID is the documented lookup.
    local names = { [80] = "TAB", [81] = "SHIFT" }
    GameKey = setmetatable({}, { __index = { TAB = 80, SHIFT = 81, FromID = function(v) return names[v] end } })
    package.loaded["game/keylabel"] = nil
    local p = require("game/keylabel").FromGameKeys({ 81, 80 })
    assert(p and p.key == "TAB" and p.shift, "found through FromID")
end

return T
