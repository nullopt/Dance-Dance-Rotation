---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch
local Mock = require("mock_api")
local T = {}

local function load(stored)
    Mock.install({}, {})
    GameKey = { TAB = 80, SHIFT = 81, CONTROL = 82, ALT = 83, D = 50 }
    Mock.db.settings = stored
    package.loaded["store/settings"], package.loaded["game/keylabel"] = nil, nil
    local S = require("store/settings")
    S.Load()
    return S
end

function T.test_defaults()
    local s = load(nil).Get()
    assert(s.style == "drop" and s.lookAhead == 6 and s.palette == "default" and s.effects == "full", "cues")
    assert(s.hud == "player" and s.itemPref == "bar", "hud/items")
    assert(s.assistTick == "on", "assist tick on by default")
    assert(#s.targetKeys == 1 and s.targetKeys[1] == 80, "Tab")
end

function T.test_set_saves_and_validates()
    local S = load(nil)
    assert(S.Set("lookAhead", 9) == true, "valid")
    assert(Mock.db.settings.lookAhead == 9 and S.Get().lookAhead == 9, "saved")
    assert(S.Set("lookAhead", 4) == false and S.Get().lookAhead == 9, "invalid refused")
    assert(S.Set("nonsense", 1) == false, "unknown key")
    assert(S.Set("targetKeys", { 81, 50 }) == true and Mock.db.settings.targetKeys == "81,50", "keys")
    assert(S.Set("targetKeys", { 81 }) == false, "modifier only refused")
end

function T.test_invalid_values_default()
    local s = load({ style = 5, lookAhead = "x", hud = "bar", targetKeys = "Tab" }).Get()
    assert(s.style == "drop" and s.lookAhead == 6 and s.hud == "bar", "fallbacks")
    assert(s.targetKeys[1] == 80, "keys fallback")
    s = load("garbage").Get()
    assert(s.style == "drop", "non-table stored")
end

function T.test_to_session_opts()
    local S = load({ style = "shrink", targetKeys = "81,50" })
    local o = S.ToSessionOpts()
    assert(o.style == "shrink" and o.lookAhead == 6 and o.hud == "player" and o.itemPref == "bar", "values")
    assert(o.assistTick == "on", "assist tick passed to the session")
    assert(o.targetKey.key == "D" and o.targetKey.shift == true and o.targetKey.ctrl == false, "parsed key")
    o.style = "x"
    assert(S.Get().style == "shrink", "copy, not the live table")
end

function T.test_saved_flat()
    local S = load(nil)
    S.Set("targetKeys", { 81, 50 })
    for k, v in pairs(Mock.db.settings) do assert(type(v) ~= "table", "settings." .. k .. " is a nested table") end
    S = load(Mock.db.settings)
    assert(S.Get().targetKeys[1] == 81 and S.Get().targetKeys[2] == 50, "keys round trip")
end

return T
