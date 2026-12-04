---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch
local Mock = require("mock_api")
local T = {}

local function load()
    Mock.install({})
    GameKey = { D = 50, TAB = 80, A = 48 }
    for _, m in ipairs({ "run/input", "game/keylabel" }) do package.loaded[m] = nil end
    return require("run/input"), require("game/keylabel")
end

local function bars(spec)
    local out = {}
    for b, labels in pairs(spec) do
        local slots = {}
        for n = 1, 14 do slots[n] = { index = n, key = labels[n] or "" } end
        out[#out + 1] = { index = b, interfaceID = 1429 + b, slots = slots }
    end
    table.sort(out, function(x, y) return x.index < y.index end)
    return out
end

local function staticOf(prefix, n) return id.Component[prefix .. "GRAPHIC_" .. n] % 65536 end

function T.test_key_to_slot()
    local I = load()
    local presses = I.FromKey(50, 1, bars({ [1] = { [12] = "s-D" } }), nil)
    assert(#presses == 1 and presses[1].kind == "slot" and presses[1].bar == 1 and presses[1].slot == 12, "s-D")
end

function T.test_same_key_two_bars()
    local I = load()
    local presses = I.FromKey(48, 0, bars({ [1] = { [1] = "A" }, [2] = { [5] = "A" } }), nil)
    assert(#presses == 2 and presses[2].bar == 2 and presses[2].slot == 5, "two presses")
end

function T.test_target_key()
    local I, KL = load()
    local presses = I.FromKey(80, 0, bars({ [1] = {} }), KL.Parse("Tab"))
    assert(#presses == 1 and presses[1].kind == "target" and presses[1].tabbed == true, "tab")
end

function T.test_unmatched_key()
    local I = load()
    assert(#I.FromKey(50, 0, bars({ [1] = { [12] = "s-D" } }), nil) == 0, "no press")
end

function T.test_menu_bar_click()
    local I = load()
    local p = I.FromMenu({ verbText = "Activate",
        componentData = { component = { interfaceID = 1430, staticID = staticOf("TOPLEVEL_V2_COMBAT_BAR__", 10) } } })
    assert(p and p.kind == "slot" and p.bar == 1 and p.slot == 10, "bar 1 slot 10")
    local p3 = I.FromMenu({ verbText = "Activate",
        componentData = { component = { interfaceID = 1671, staticID = staticOf("TOPLEVEL_V2_COMBAT_BAR3__", 2) } } })
    assert(p3 and p3.bar == 3 and p3.slot == 2, "bar 3 slot 2")
    local other = I.FromMenu({ verbText = "Activate",
        componentData = { component = { interfaceID = 1430, staticID = 9999 } } })
    assert(other == nil, "non-slot component on the bar interface")
end

function T.test_menu_backpack_click()
    local I = load()
    local p = I.FromMenu({ verbText = "Drink",
        componentData = { component = { interfaceID = 1473, staticID = 5, categoryID = 0, dynamicID = 1 } } })
    assert(p and p.kind == "pack" and p.dyn == 1, "pack dyn 1")
end

function T.test_menu_attack()
    local I = load()
    local p = I.FromMenu({ verbText = "Attack", npcData = { entity = { uid = 90664 } } })
    assert(p and p.kind == "target" and p.uid == 90664, "attack")
    assert(I.FromMenu({ verbText = "Examine", npcData = { entity = { uid = 1 } } }) == nil, "examine")
    assert(I.FromMenu({ verbText = "Walk here" }) == nil, "walk")
    assert(I.FromMenu({}) == nil and I.FromMenu(nil) == nil, "empty")
end

-- In the real client a MiniMenuEntry is userdata, not a table (a clicked Rapid Fire run, 2026-12-04, scored no
-- click because FromMenu rejected non-tables). Lua 5.1 newproxy stands in for a native object.
local function native(fields)
    local u = newproxy(true)
    getmetatable(u).__index = fields
    return u
end

function T.test_menu_entry_userdata()
    local I = load()
    local comp = native({ interfaceID = 1430, staticID = staticOf("TOPLEVEL_V2_COMBAT_BAR__", 10) })
    local p = I.FromMenu(native({ verbText = "Activate", componentData = native({ component = comp }) }))
    assert(p and p.kind == "slot" and p.bar == 1 and p.slot == 10, "native entry: bar 1 slot 10")
end

return T
