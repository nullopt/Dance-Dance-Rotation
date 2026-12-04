---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch
local Mock = require("mock_api")
local T = {}

local function readBars()
    package.loaded["game/actionbar"] = nil
    return require("game/actionbar").ReadBars()
end

-- Slots of the first returned bar (the main bar in single-bar tests).
local function mainSlots()
    return readBars()[1].slots
end

function T.test_reads_all_slots()
    Mock.install({ Mock.fullBar() })
    local slots = mainSlots()
    assert(#slots == 14, "expected 14 slots, got " .. tostring(slots and #slots))
    local s = slots[1]
    assert(s.index == 1)
    assert(s.key == "A", "key " .. tostring(s.key))
    assert(s.spriteID == 14271, "spriteID " .. tostring(s.spriteID))
    assert(s.x == 612 and s.y == 988, "xy")
    assert(s.w == 34 and s.h == 34, "wh")
    assert(s.visible == true, "visible")
    assert(s.restricted == false, "restricted")
end

function T.test_reads_only_loaded_bars()
    Mock.install({ [1] = Mock.fullBar(), [3] = Mock.fullBar() })
    local bars = readBars()
    assert(#bars == 2, "bars " .. #bars)
    assert(bars[1].index == 1 and bars[1].interfaceID == 1430, "bar 1")
    assert(bars[2].index == 3 and bars[2].interfaceID == 1671, "bar 3: " .. bars[2].index .. "/" .. bars[2].interfaceID)
    assert(#bars[2].slots == 14, "bar 3 slots")
end

function T.test_bar_uses_its_own_components()
    local bar2 = Mock.fullBar()
    bar2[1] = Mock.slot("B2", 99, 10, 20)
    Mock.install({ Mock.fullBar(), bar2 })
    local bars = readBars()
    assert(bars[1].slots[1].key == "A", "bar 1 key " .. tostring(bars[1].slots[1].key))
    assert(bars[2].slots[1].key == "B2", "bar 2 key " .. tostring(bars[2].slots[1].key))
    assert(bars[2].slots[1].spriteID == 99, "bar 2 sprite")
end

function T.test_no_bars_loaded()
    Mock.install({})
    assert(#readBars() == 0, "expected no bars")
end

-- In-game finding: with the bar visible, interface 640 (COMBATV2_ACTIONBAR) was not the main bar.
function T.test_only_extra_bar_template_loaded_counts_as_not_loaded()
    Mock.install({}, { loadedInterfaces = { 640 } })
    assert(#readBars() == 0, "640 alone must not count as a bar")
end

function T.test_restricted_text()
    local bar = Mock.fullBar()
    bar[3].text.isRestricted = true
    bar[3].text.content = ""
    Mock.install({ bar })
    local slots = mainSlots()
    assert(slots[3].restricted == true, "restricted")
    assert(slots[3].key == "", "key " .. tostring(slots[3].key))
end

function T.test_wrong_type()
    local bar = Mock.fullBar()
    bar[4].graphic = { type = "RECTANGLE", isRestricted = false }
    Mock.install({ bar })
    local slots = mainSlots()
    assert(slots[4].spriteID == nil, "spriteID should be nil")
    assert(slots[4].types.graphic == "RECTANGLE", "type " .. tostring(slots[4].types.graphic))
end

function T.test_missing_component()
    local bar = Mock.fullBar()
    bar[5].text = nil
    Mock.install({ bar })
    local slots = mainSlots()
    assert(slots[5].key == nil, "key should be nil")
    assert(slots[5].types.text == nil, "type should be nil")
end

function T.test_hidden()
    local bar = Mock.fullBar()
    bar[6].button.visibleGlobal = false
    Mock.install({ bar })
    assert(mainSlots()[6].visible == false, "visible should be false")
end

function T.test_rounds_fractional_coords()
    local bar = Mock.fullBar()
    bar[1].button.xyGlobal = { x = 612.6, y = 988.4 }
    bar[1].button.width, bar[1].button.height = 33.5, 34.2
    Mock.install({ bar })
    local s = mainSlots()[1]
    assert(s.x == 613 and s.y == 988, "xy " .. tostring(s.x) .. "," .. tostring(s.y))
    assert(s.w == 34 and s.h == 34, "wh " .. tostring(s.w) .. "," .. tostring(s.h))
end

function T.test_graphic_object_id()
    local bar = Mock.fullBar()
    bar[2].graphic.associatedObjectID = 23541
    Mock.install({ bar })
    local slots = mainSlots()
    assert(slots[2].objID == 23541, 'objID ' .. tostring(slots[2].objID))
    assert(slots[1].objID == nil, 'slot without object should be nil')
end

return T
