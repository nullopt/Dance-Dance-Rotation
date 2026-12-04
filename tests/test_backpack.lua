---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch
local Mock = require("mock_api")
local T = {}

local function read()
    package.loaded["game/backpack"] = nil
    return require("game/backpack").ReadSlots()
end

local function threeItems()
    return {
        Mock.item(0, 4151, 1700.6, 900.4),
        Mock.item(1, 1215, 1740, 900),
        Mock.item(2, -1, 1780, 900),
    }
end

function T.test_reads_items_with_inventory_crosscheck()
    Mock.install({}, { backpack = { children = threeItems(), inv = { 4151, 1215, false } } })
    local slots = read()
    assert(#slots == 3, "slots " .. tostring(slots and #slots))
    assert(slots[1].dynamicID == 0, "dyn")
    assert(slots[1].objID == 4151 and slots[1].invObjID == 4151, "slot 1 ids")
    assert(slots[2].objID == 1215 and slots[2].invObjID == 1215, "slot 2 ids")
    assert(slots[1].x == 1701 and slots[1].y == 900, "rounded xy " .. slots[1].x .. "," .. slots[1].y)
    assert(slots[1].w == 36 and slots[1].h == 32, "wh")
    assert(slots[1].visible == true, "visible")
end

function T.test_empty_slot()
    Mock.install({}, { backpack = { children = threeItems(), inv = { 4151, 1215, false } } })
    local s = read()[3]
    assert(s.objID == -1, "objID " .. tostring(s.objID))
    assert(s.invObjID == nil, "invObjID " .. tostring(s.invObjID))
end

function T.test_not_loaded()
    Mock.install({})
    local slots, err = read()
    assert(slots == nil, "slots should be nil")
    assert(err == "backpack not loaded", "err " .. tostring(err))
end

function T.test_inventory_api_invalid()
    Mock.install({}, { backpack = { children = threeItems(), inv = nil } })
    local slots = read()
    assert(#slots == 3, "UI data should still be returned")
    for i, s in ipairs(slots) do assert(s.invObjID == nil, "slot " .. i .. " invObjID") end
end

function T.test_non_sprite_child()
    local children = threeItems()
    children[2] = { dynamicID = 1, type = "RECTANGLE", xyGlobal = { x = 1, y = 2 }, width = 36, height = 32,
                    visibleGlobal = true }
    Mock.install({}, { backpack = { children = children, inv = { 4151, 1215, false } } })
    local s = read()[2]
    assert(s.objID == nil, "objID should be nil")
    assert(s.type == "RECTANGLE", "type " .. tostring(s.type))
end

function T.test_button_item_reads_object_id()
    local children = threeItems()
    children[1].type = "BUTTON"
    Mock.install({}, { backpack = { children = children, inv = { 4151, 1215, false } } })
    assert(read()[1].objID == 4151, "BUTTON item objID " .. tostring(read()[1].objID))
end

function T.test_hidden_tab_not_visible()
    local children = threeItems()
    children[1].visibleGlobal = false -- an ancestor (tab) is hidden
    Mock.install({}, { backpack = { children = children, inv = { 4151, 1215, false } } })
    local s = read()[1]
    assert(s.visible == false, "slot under hidden tab reported visible")
end

function T.test_inventory_invalid_flag()
    Mock.install({}, { backpack = { children = threeItems(), inv = { 4151, 1215, false }, invValid = false } })
    for i, s in ipairs(read()) do assert(s.invObjID == nil, "slot " .. i .. " read from invalid inv") end
end

function T.test_slot_beyond_slot_count()
    Mock.install({}, { backpack = { children = threeItems(), inv = { 4151, 1215, 999 }, slotCount = 2 } })
    assert(read()[3].invObjID == nil, "read past slotCount")
end

return T
