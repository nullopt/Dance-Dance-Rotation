---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch
local Mock = require("mock_api")
local T = {}

local function inspector()
    package.loaded["dev/inspector"] = nil
    package.loaded["game/actionbar"] = nil
    package.loaded["game/backpack"] = nil
    return require("dev/inspector")
end

local function slot(index, key, spriteID, x, y, visible, restricted)
    return { index = index, key = key, spriteID = spriteID, x = x, y = y, w = 34, h = 34,
             visible = visible, restricted = restricted, types = {} }
end

local function contains(haystack, needle)
    return haystack:find(needle, 1, true) ~= nil
end

-- Silence Run()'s console output during tests.
local function quietly(fn)
    local realPrint = print
    print = function() end
    local ok, err = pcall(fn)
    print = realPrint
    if not ok then error(err, 0) end
end

local function overlayOf(top)
    return Mock.childrenOfType(top, "LAYER")[1]
end

-- FormatReport ---------------------------------------------------------------

local function bar(index, interfaceID, slots) return { index = index, interfaceID = interfaceID, slots = slots } end

local function fourteen()
    local slots = {}
    for n = 1, 14 do slots[n] = slot(n, "K" .. n, 14000 + n, 600 + n, 988, true, false) end
    return slots
end

function T.test_report_sections()
    local s1 = slot(1, "A", 14271, 612, 988, true, false)
    s1.types = { button = "BUTTON", graphic = "SPRITE", text = "LABEL" }
    local mainSlots = fourteen()
    mainSlots[1] = s1
    mainSlots[2] = slot(2, nil, nil, nil, nil, false, true)
    local pack = {
        { dynamicID = 0, objID = 4151, invObjID = 4151, x = 1701, y = 900, w = 36, h = 32, visible = true, type = "SPRITE" },
        { dynamicID = 1, objID = -1, invObjID = nil, x = 1740, y = 900, w = 36, h = 32, visible = true, type = "SPRITE" },
    }
    local out = inspector().FormatReport({ bar(1, 1430, mainSlots), bar(3, 1671, fourteen()) }, pack, nil)
    assert(contains(out, "[ddr-inspector] bar 1 (interface 1430): 14 slots"), "bar 1 header:\n" .. out)
    assert(contains(out, "[ddr-inspector] bar 3 (interface 1671): 14 slots"), "bar 3 header:\n" .. out)
    assert(contains(out, "slot key  spriteID    objID     x     y   w   h vis restr types"), "slot header missing")
    assert(contains(out, " 1 A       14271        -   612   988  34  34 yes no    BUTTON/SPRITE/LABEL"), "bar row 1:\n" .. out)
    assert(contains(out, " 2 -           -        -     -     -  34  34  no yes   -/-/-"), "bar row 2:\n" .. out)
    assert(contains(out, "[ddr-inspector] backpack: 2 slots"), "backpack header:\n" .. out)
    assert(contains(out, " dyn    objID invObjID     x     y   w   h vis type"), "backpack column header")
    assert(contains(out, "   0     4151     4151  1701   900  36  32 yes SPRITE"), "pack row 1:\n" .. out)
    assert(contains(out, "   1       -1        -  1740   900  36  32 yes SPRITE"), "pack row 2:\n" .. out)
end

function T.test_report_no_bars_and_backpack_error()
    local out = inspector().FormatReport({}, nil, "backpack not loaded")
    assert(contains(out, "[ddr-inspector] no action bars loaded"), "got:\n" .. out)
    assert(contains(out, "[ddr-inspector] backpack not loaded"), "got:\n" .. out)
end

-- Run: overlay drawing --------------------------------------------------------

function T.test_run_outlines_visible_slots_clickthrough()
    Mock.install({ Mock.fullBar() })
    local I = inspector()
    quietly(I.Run)
    local layer = overlayOf(Mock.top)
    assert(layer and layer.clickthrough == true and layer.enabled == false, "overlay layer not inert")
    local boxes = Mock.childrenOfType(layer, "RECTANGLE")
    assert(#boxes == 14, "boxes " .. #boxes)
    for _, c in ipairs(layer.children) do
        assert(c.clickthrough == true and c.enabled == false, c.type .. " not inert")
    end
end

function T.test_run_offsets_by_rounded_layer_position()
    Mock.install({ Mock.fullBar() })
    Mock.top.xyGlobal = { x = 10.4, y = 20.6 }
    local I = inspector()
    quietly(I.Run)
    local box = Mock.childrenOfType(overlayOf(Mock.top), "RECTANGLE")[1]
    assert(box.pos.x == 602 and box.pos.y == 967, "pos " .. box.pos.x .. "," .. box.pos.y)
end

function T.test_run_skips_hidden_slots()
    local bar = Mock.fullBar()
    bar[6].button.visibleGlobal = false
    Mock.install({ bar })
    local I = inspector()
    quietly(I.Run)
    assert(#Mock.childrenOfType(overlayOf(Mock.top), "RECTANGLE") == 13, "hidden slot outlined")
end

function T.test_run_bar_tag_prefix()
    Mock.install({ Mock.fullBar() })
    local I = inspector()
    quietly(I.Run)
    local tag = Mock.childrenOfType(overlayOf(Mock.top), "LABEL")[1]
    assert(tag.content == "b1:A 14271", "tag " .. tostring(tag.content))
end

function T.test_run_twice_reuses_layer_and_redraws()
    Mock.install({ Mock.fullBar() })
    local I = inspector()
    quietly(I.Run)
    quietly(I.Run)
    assert(Mock.created.LAYER == 1, "layers created " .. Mock.created.LAYER)
    assert(#Mock.childrenOfType(overlayOf(Mock.top), "RECTANGLE") == 14, "old boxes not cleared")
end

function T.test_run_after_interface_reload_draws_on_new_layer()
    Mock.install({ Mock.fullBar() })
    local I = inspector()
    quietly(I.Run)
    Mock.top = Mock.collection("LAYER", 0, 0) -- top-level interface reloaded (logout/login)
    quietly(I.Run)
    local layer = overlayOf(Mock.top)
    assert(layer ~= nil, "no overlay on reloaded interface")
    assert(#Mock.childrenOfType(layer, "RECTANGLE") == 14, "nothing drawn after reload")
end

function T.test_run_bar_not_loaded_draws_nothing()
    Mock.install({})
    local I = inspector()
    quietly(I.Run)
    local layer = overlayOf(Mock.top)
    assert(layer == nil or #layer.children == 0, "drew boxes without a bar")
end

-- The console can't be copied from, so each scan is also saved where it can be read off disk.
function T.test_run_saves_report_to_persistentdb()
    Mock.install({ Mock.fullBar() })
    local I = inspector()
    quietly(I.Run)
    local report = Mock.db["inspector_report"]
    assert(type(report) == "string", "no report saved")
    assert(contains(report, "bar 1 (interface 1430): 14 slots"), "report:\n" .. tostring(report))
    assert(contains(report, " 1 A       14271"), "row 1 missing from report")
end

function T.test_run_saves_error_report_when_bar_missing()
    Mock.install({})
    local I = inspector()
    quietly(I.Run)
    local report = Mock.db["inspector_report"]
    assert(contains(report, "no action bars loaded") and contains(report, "backpack not loaded"),
        "report: " .. tostring(report))
end

local GREEN = { 0.22, 1, 0.53, 1 }
local CYAN = { 0.2, 0.85, 1, 1 }
local function isColour(c, rgba) return c and c.x == rgba[1] and c.y == rgba[2] and c.z == rgba[3] and c.w == rgba[4] end

function T.test_run_outlines_all_bars_and_items()
    Mock.install({ Mock.fullBar(), Mock.fullBar() }, { backpack = {
        children = { Mock.item(0, 4151, 1700, 900), Mock.item(1, 1215, 1740, 900), Mock.item(2, -1, 1780, 900) },
        inv = { 4151, 1215, false } } })
    local I = inspector()
    quietly(I.Run)
    local layer = overlayOf(Mock.top)
    local green, cyan = 0, 0
    for _, r in ipairs(Mock.childrenOfType(layer, "RECTANGLE")) do
        if isColour(r.colour, GREEN) then green = green + 1 elseif isColour(r.colour, CYAN) then cyan = cyan + 1 end
    end
    assert(green == 28, "green " .. green)
    assert(cyan == 2, "cyan " .. cyan .. " (empty slot must not be outlined)")
    for _, c in ipairs(layer.children) do
        assert(c.clickthrough == true and c.enabled == false, c.type .. " not inert")
    end
end

function T.test_run_draws_bars_when_backpack_missing()
    Mock.install({ Mock.fullBar() })
    local I = inspector()
    quietly(I.Run)
    assert(#Mock.childrenOfType(overlayOf(Mock.top), "RECTANGLE") == 14, "bars not drawn")
    assert(contains(Mock.db["inspector_report"], "backpack not loaded"), "report missing backpack error")
end

function T.test_clear_removes_overlay()
    Mock.install({ Mock.fullBar() })
    local I = inspector()
    quietly(I.Run)
    I.Clear()
    assert(overlayOf(Mock.top) == nil, "overlay still present")
end

return T
