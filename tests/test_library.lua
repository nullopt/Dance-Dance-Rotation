---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch, missing-fields
local Mock = require("mock_api")
local T = {}

local CODE = "DDR1;id=v1;title=Vorkath|g:a10@grico|t3:a11@snipe"
local CODE2 = "DDR1;id=z1;title=Zemouregal|g:a20|t3:a21|t6:a22"

local function load(stored, uiState)
    Mock.install({}, {})
    Mock.db.rotations, Mock.db.ui_state = stored, uiState
    for _, m in ipairs({ "rotation/library", "rotation/code", "rotation/normalize", "rotation/builtin" }) do package.loaded[m] = nil end
    local L = require("rotation/library")
    L.Load()
    return L
end

local function ids(L)
    local out = {}
    for _, e in ipairs(L.Entries()) do out[#out + 1] = e.id end
    return table.concat(out, ",")
end

function T.test_builtins_first()
    local L = load(CODE)
    assert(ids(L) == "test-combo,test-basic,test-rapid,v1", ids(L))
    local e = L.Entries()
    assert(e[1].builtin and e[2].builtin and e[3].builtin and not e[4].builtin, "builtin flags")
    assert(e[4].label == "Vorkath · 2 steps" and e[4].steps == 2, e[4].label)
end

function T.test_import_saves_code()
    local L = load(nil)
    local ok, msg, id = L.Import("  " .. CODE .. "\n")
    assert(ok and msg == "Imported Vorkath · 2 steps" and id == "v1", msg)
    assert(Mock.db.rotations == CODE, "stored trimmed code")
    assert(ids(L) == "test-combo,test-basic,test-rapid,v1", ids(L))
end

function T.test_import_rejects_bad_and_invalid()
    local L = load(nil)
    local ok, msg = L.Import("hello")
    assert(not ok and msg == "not a DDR1 code", msg)
    ok, msg = L.Import("DDR1;id=x|g:a1|t3:a2|t3:a3")
    assert(not ok and msg:find("increasing"), msg)
    ok, msg = L.Import("DDR1;id=test-combo|g:a1")
    assert(not ok and msg:find("built%-in"), msg)
    assert(Mock.db.rotations == nil, "nothing saved")
end

function T.test_reimport_replaces()
    local L = load(nil)
    L.Import(CODE); L.Import(CODE2)
    local ok = L.Import("DDR1;id=v1;title=Vorkath v2|g:a10")
    assert(ok and ids(L) == "test-combo,test-basic,test-rapid,v1,z1", ids(L))
    assert(L.Entries()[4].label == "Vorkath v2 · 1 steps" and select(2, Mock.db.rotations:gsub(string.char(10), "")) == 1, "replaced in place")
end

function T.test_delete_imported_only()
    local L = load(CODE .. string.char(10) .. CODE2)
    assert(L.Delete("test-combo") == false, "built-in kept")
    assert(L.Delete("v1") == true and ids(L) == "test-combo,test-basic,test-rapid,z1", ids(L))
    assert(Mock.db.rotations == CODE2, "saved")
    assert(L.Delete("nope") == false, "unknown")
end

function T.test_skips_bad_stored_codes()
    local L = load("garbage" .. string.char(10) .. CODE)
    assert(ids(L) == "test-combo,test-basic,test-rapid,v1", ids(L))
    L.Import(CODE2)
    assert(Mock.db.rotations == "garbage" .. string.char(10) .. CODE .. string.char(10) .. CODE2, "bad entries kept in storage, not lost")
    assert(ids(load({ "old", "table" })) == "test-combo,test-basic,test-rapid", "non-string storage")
end

function T.test_selection_persists()
    local L = load(CODE)
    assert(L.Selected() == "test-combo", "default")
    L.Select("v1")
    assert(Mock.db.ui_state.selected == "v1", "saved")
    L = load(CODE, { selected = "v1" })
    assert(L.Selected() == "v1", "restored")
    L = load(nil, { selected = "gone" })
    assert(L.Selected() == "test-combo", "unknown falls back")
    L = load(CODE, { selected = "v1" })
    L.Delete("v1")
    assert(L.Selected() == "test-combo", "deleting the selected rotation selects the first")
end

function T.test_build()
    local L = load(CODE)
    local raw = L.Build("v1", {})
    assert(raw and raw.id == "v1" and #raw.steps == 2, "imported")
    local r, err = L.Build("test-combo", { { index = 1, slots = {} } })
    assert(r == nil and err == "combo rotation needs keys on your bars: A,S,W,R,E,2,F,G,D", tostring(err))
    r, err = L.Build("test-basic", { { index = 1, slots = {} } })
    assert(r == nil and err == "no abilities on bar 1", tostring(err))
    r = L.Build("test-basic", { { index = 1, slots = { { index = 1, key = "A", spriteID = 5 } } } })
    assert(r and r.id == "test-basic", "basic from bar 1")
    r, err = L.Build("nope", {})
    assert(r == nil and err == "unknown rotation", tostring(err))
end

function T.test_rotations_stored_as_one_string()
    local L = load(nil)
    L.Import(CODE); L.Import(CODE2)
    local NL = string.char(10)
    assert(Mock.db.rotations == CODE .. NL .. CODE2, "codes joined by newline: " .. tostring(Mock.db.rotations))
    L = load(CODE .. NL .. NL .. "garbage" .. NL .. CODE2)
    assert(ids(L) == "test-combo,test-basic,test-rapid,v1,z1", ids(L))
end

-- Saved before the rename to "rotations" (2026-12-04): the old "charts" key is moved over once, never lost.
function T.test_old_charts_key_migrated()
    Mock.install({}, {})
    Mock.db.charts = CODE
    for _, m in ipairs({ "rotation/library", "rotation/code", "rotation/normalize", "rotation/builtin" }) do package.loaded[m] = nil end
    local L = require("rotation/library")
    L.Load()
    assert(ids(L) == "test-combo,test-basic,test-rapid,v1", "old rotations kept: " .. ids(L))
    assert(Mock.db.rotations == CODE, "moved to the new key")
    assert(Mock.db.charts == nil, "old key cleared")
    Mock.db.charts = "DDR1;id=stale|g:a1|t3:a2"
    L.Load()
    assert(ids(L) == "test-combo,test-basic,test-rapid,v1", "the new key wins once it exists")
end

-- Rapid Fire test rotation: abilities named by struct ID (combat-recorder's abilitymap_pvme), icons looked up in
-- game when the rotation is built. Struct IDs from runescape-api-stubs csvs/Struct.csv.
local ICONS = { [14663] = 23727, [45048] = 15039, [19251] = 20185, [46276] = 20186, [52796] = 23761,
                [28430] = 900, [49551] = 901, [52799] = 23731, [14670] = 14250, [14666] = 23729 }
local function structs(missing)
    config.Param = { COMBATV2_ABILITY_ICON = "icon", COMBATV2_ABILITY_NAME = "name" }
    config.Struct = { FromID = function(id)
        if id == missing then return nil end
        return { GetParamValue = function(_, param) return param == "icon" and ICONS[id] or ("s" .. id) end }
    end }
end

-- The arrow swap (user request 2026-12-04) is whatever sits on the slot keyed W: an item here.
local function wBars(slot)
    return { { index = 1, slots = { { index = 1, key = "A", spriteID = 5, objID = -1 }, slot } } }
end
local W_ITEM = { index = 2, key = "W", spriteID = 14520, objID = 892 }

function T.test_rapid_rotation_from_structs()
    local L = load()
    structs()
    local raw = assert(L.Build("test-rapid", wBars(W_ITEM)))
    local rotation = assert(require("rotation/normalize").Normalize(raw))
    local ticks, icons = {}, {}
    for i, st in ipairs(rotation.steps) do
        ticks[i] = tostring(st.tick)
        local list = {}
        for j, a in ipairs(st.actions) do list[j] = tostring(a.spriteID or ("i" .. a.objID)) end
        icons[i] = table.concat(list, "/")
    end
    assert(table.concat(ticks, ",") == "0,3,6,9,10,12,15,18,21,29,32",
        "arrow swap 1 tick after Death's Swiftness, Snipe 8 ticks after Rapid Fire: " .. table.concat(ticks, ","))
    assert(table.concat(icons, ",") == "23727,15039,23727,20185/20186,i892,23761,900/901,23731,14250,23729,900/901",
        table.concat(icons, ","))
    assert(rotation.steps[1].phase == "trigger" and rotation.steps[4].anyOf and rotation.steps[7].anyOf, "trigger, either-or steps")
    assert(rotation.steps[5].actions[1].kind == "item" and rotation.steps[5].actions[1].name == "Arrow swap", "arrow swap item")
    assert(rotation.steps[7].actions[1].name == "Bolg spec" and rotation.steps[9].actions[1].name == "Rapid Fire", "names")
    -- An ability on W (e.g. an ammo-swap ability) is graded on its cast instead.
    local ab = assert(require("rotation/normalize").Normalize(assert(L.Build("test-rapid",
        wBars({ index = 2, key = "W", spriteID = 777, objID = -1 })))))
    assert(ab.steps[5].actions[1].kind == "ability" and ab.steps[5].actions[1].spriteID == 777, "ability on W")
end

function T.test_rapid_rotation_needs_w()
    local L = load()
    structs()
    local raw, err = L.Build("test-rapid", wBars({ index = 2, key = "Q", spriteID = 1, objID = -1 }))
    assert(raw == nil and err:find("W", 1, true), tostring(err))
end

function T.test_rapid_rotation_lookup_failure()
    local L = load()
    structs(14670)
    local raw, err = L.Build("test-rapid", wBars(W_ITEM))
    assert(raw == nil and err:find("Rapid Fire", 1, true), tostring(err))
end

return T
