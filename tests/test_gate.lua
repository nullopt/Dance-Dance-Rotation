---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch
local Mock = require("mock_api")
local T = {}

local function gate(region, player, noPlayer)
    Mock.install({}, { world = { region = region }, target = { player = player, noPlayer = noPlayer } })
    package.loaded["game/gate"] = nil
    return require("game/gate").AtWarsRetreat()
end

local function at(msx, msz)
    return { position = { x = 0, y = 0, z = 0 }, facing = 0,
             coordGrid = { x = 3305, z = 10142, level = 0, mapSquareX = msx, mapSquareZ = msz } }
end

function T.test_gate_true_at_wars() assert(gate(false, at(51, 158)) == true) end
function T.test_gate_false_in_region() assert(gate(true, at(51, 158)) == false) end
function T.test_gate_false_elsewhere() assert(gate(false, at(51, 159)) == false) end

function T.test_gate_no_player()
    assert(gate(false, nil, true) == false, "nil entity")
    assert(gate(false, { position = { x = 0, y = 0, z = 0 }, facing = 0 }) == false, "no coordGrid")
end

return T
