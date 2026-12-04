---@diagnostic disable: need-check-nil, missing-fields
-- view/skeleton: measures the built page's blocks, then draws them as plain rectangles on a resized layer.
local Mock = require("mock_api")
local T = {}

local function setup()
    Mock.install({}, {})
    package.loaded["view/skeleton"] = nil
    return require("view/skeleton")
end

local function comp(x, y, w, h, extra)
    local c = { xyGlobal = { x = x, y = y }, width = w, height = h }
    for k, v in pairs(extra or {}) do c[k] = v end
    return c
end

-- Old layer at global 100,50, 400x600.
local function measured(Skeleton)
    local sk = Skeleton.new()
    sk:Track({ root = comp(114, 90, 372, 76) })              -- list: 14 px from both edges, fills the width
    sk:Track({ root = comp(114, 180, 60, 24) })              -- button: fixed width
    sk:Track({ root = comp(114, 300, 372, 96) }, 2)          -- other tab's table: not on screen
    sk:Track({ root = comp(114, 400, 372, 20, { hidden = true }) })
    sk:Track(comp(114, 220, 200, 18))                         -- a bare component (Text) has no root
    local n = sk:Measure(comp(100, 50, 400, 600), 1)
    return sk, n
end

function T.test_measures_visible_blocks_of_active_group()
    local Skeleton = setup()
    local _, n = measured(Skeleton)
    assert(n == 3, "list, button, text: " .. n)
end

function T.test_draws_blocks_at_new_width()
    local Skeleton = setup()
    local sk = measured(Skeleton)
    local layer = Mock.collection("LAYER", 0, 0)
    layer.width, layer.height = 600, 700
    assert(sk:Draw(layer) == 3, "three blocks")
    local rects = Mock.childrenOfType(layer, "RECTANGLE")
    assert(#rects == 3, "rects " .. #rects)
    local list, button, text = rects[1], rects[2], rects[3]
    assert(list.pos.x == 14 and list.pos.y == 40, "list position kept")
    -- Anchored to the layer's width (live while dragging): 100% minus its x and its 14 px right gap.
    local a = list.sizeArgs
    assert(a[1] == -28 and a[2] == 76 and a[3] == 1.0 and a[4] == 0, "list stretches with the layer: " .. tostring(a[1]))
    assert(button.sizeArgs[1] == 60 and button.sizeArgs[2] == 24 and button.sizeArgs[3] == nil, "button keeps its width")
    assert(text.sizeArgs[1] == 200, "text keeps its width")
    assert(list.fill == true and list.clickthrough == true and list.colour ~= nil, "solid, clickthrough block")
    local labels = Mock.childrenOfType(layer, "LABEL")
    assert(#labels == 1 and labels[1].content == "600 × 700 · release to build", tostring(labels[1] and labels[1].content))
    assert(labels[1].sizeArgs[3] == 1.0 and labels[1].sizeArgs[4] == 1.0, "label spans the layer, so it resizes with it")
    layer.width, layer.height = 650, 720
    labels[1].hooks.ONRESIZE(labels[1])
    assert(labels[1].content == "650 × 720 · release to build", "label follows the live size: " .. labels[1].content)
end

function T.test_nothing_measured_draws_nothing()
    local Skeleton = setup()
    local layer = Mock.collection("LAYER", 0, 0)
    layer.width, layer.height = 600, 700
    assert(Skeleton.new():Draw(layer) == 0, "no blocks")
    assert(#Mock.childrenOfType(layer, "RECTANGLE") == 0 and #Mock.childrenOfType(layer, "LABEL") == 0, "layer untouched")
end

return T
