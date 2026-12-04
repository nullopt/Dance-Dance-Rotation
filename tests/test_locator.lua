---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch
local T = {}

local function load()
    for _, m in ipairs({ "run/locator", "rotation/normalize", "game/keylabel" }) do package.loaded[m] = nil end
    return require("run/locator"), require("rotation/normalize")
end

local function slot(index, key, spriteID, objID, visible)
    return { index = index, key = key, spriteID = spriteID, objID = objID, x = 100 + index * 36, y = 900, w = 30, h = 30,
             visible = visible ~= false }
end

local function bar(index, slots)
    local full = {}
    for n = 1, 14 do full[n] = slot(n, "", -1, nil) end
    for _, s in ipairs(slots) do full[s.index] = s end
    return { index = index, interfaceID = 1429 + index, slots = full }
end

local function rotationOf(actions)
    local _, Rotation = load()
    local c = assert(Rotation.Normalize({ id = "t", title = "t", steps = {
        { phase = "trigger", actions = actions } } }))
    return c
end

local function locate(actions, bars, pack, pref)
    local L = load()
    local c = rotationOf(actions)
    return L.Locate(c, bars, pack, pref or "bar")
end

function T.test_ability_found_first_visible_slot()
    local bars = { bar(1, { slot(2, "S", 500, nil, false) }), bar(2, { slot(4, "s-E", 500, nil) }) }
    local loc, list = locate({ { kind = "ability", spriteID = 500, name = "grico" } }, bars, nil)
    local p = loc["1:1"].primary
    assert(p.where == "bar" and p.bar == 2 and p.slot == 4, "primary")
    assert(p.parsed and p.parsed.shift and p.parsed.key == "E", "parsed label")
    assert(list[1].ok and list[1].text == "bar 2 · s-E" and list[1].name == "grico", "checklist " .. list[1].text)
end

function T.test_ability_on_two_bars_alts()
    local bars = { bar(1, { slot(3, "R", 500, nil) }), bar(3, { slot(1, "=", 500, nil) }) }
    local loc = locate({ { kind = "ability", spriteID = 500, name = "grico" } }, bars, nil)
    assert(#loc["1:1"].alts == 2, "alts")
    assert(loc["1:1"].primary.bar == 1, "primary first bar")
end

function T.test_item_bar_first_and_alts()
    local bars = { bar(4, { slot(2, "U", 14520, 49079) }) }
    local pack = { { dynamicID = 5, objID = 49079, x = 1700, y = 1150, w = 36, h = 32, visible = true },
                   { dynamicID = 6, objID = -1, x = 1741, y = 1150, w = 36, h = 32, visible = true } }
    local action = { { kind = "item", objID = 49079, name = "adrenrenewal" } }
    local loc, list = locate(action, bars, pack, "bar")
    assert(loc["1:1"].primary.where == "bar" and loc["1:1"].primary.bar == 4, "bar first")
    assert(#loc["1:1"].alts == 2, "alts bar+pack")
    assert(list[1].text == "bar 4 · U", "checklist " .. list[1].text)
    local loc2, list2 = locate(action, bars, pack, "pack")
    assert(loc2["1:1"].primary.where == "pack" and loc2["1:1"].primary.dyn == 5, "pack first")
    assert(list2[1].text == "backpack", "checklist pack")
end

function T.test_missing()
    local loc, list = locate({ { kind = "ability", spriteID = 999, name = "galeshot" },
                               { kind = "item", objID = 1, name = "wenarrows" } }, { bar(1, {}) }, {})
    assert(loc["1:1"] == nil and loc["1:2"] == nil, "missing")
    assert(list[1].ok == false and list[1].text == "not on any bar", list[1].text)
    assert(list[2].ok == false and list[2].text == "not in backpack or bars", list[2].text)
end

function T.test_unparsable_label()
    local loc, list = locate({ { kind = "ability", spriteID = 500, name = "x" } }, { bar(1, { slot(1, "Num+", 500, nil) }) }, nil)
    assert(loc["1:1"].primary.parsed == nil, "parsed nil")
    assert(list[1].ok and list[1].text == "bar 1 · no keybind (click only)", list[1].text)
end

function T.test_target_and_text_and_duplicates()
    local L, Rotation = load()
    local c = assert(Rotation.Normalize({ id = "t", title = "t", steps = {
        { phase = "setup", actions = { { kind = "text", name = "Enter portal" } } },
        { phase = "trigger", actions = { { kind = "ability", spriteID = 500, name = "grico" } } },
        { phase = "timed", tick = 3, actions = { { kind = "target", name = "tc" } } },
        { phase = "timed", tick = 6, actions = { { kind = "ability", spriteID = 500, name = "grico" } } } } }))
    local loc, list = L.Locate(c, { bar(1, { slot(1, "A", 500, nil) }) }, nil, "bar")
    assert(loc["1:1"] == nil, "text has no location")
    assert(loc["3:1"].primary.where == "target", "target place")
    assert(loc["4:1"].primary.slot == 1, "repeat located")
    assert(#list == 2, "text skipped, duplicate grico listed once: " .. #list)
    assert(list[2].text == "target", "target row")
end

-- An either-or step (anyOf) is one checklist row: ticked with the first option found, else missing.
function T.test_anyof_step_is_one_row()
    local L, Rotation = load()
    local function run(bars)
        local c = assert(Rotation.Normalize({ id = "t", title = "t", steps = {
            { phase = "trigger", anyOf = true, actions = {
                { kind = "ability", spriteID = 20185, name = "Death's Swiftness" },
                { kind = "ability", spriteID = 20186, name = "Death's Swiftness" } } } } }))
        local _, list = L.Locate(c, bars, nil, "bar")
        return list
    end
    local found = run({ bar(1, { slot(13, "s-F", 20186) }) })
    assert(#found == 1 and found[1].ok and found[1].name == "Death's Swiftness" and found[1].text == "bar 1 · s-F",
        #found .. " " .. tostring(found[1].text))
    local missing = run({ bar(1, {}) })
    assert(#missing == 1 and missing[1].ok == false and missing[1].text == "not on any bar", "one missing row")
end

return T
