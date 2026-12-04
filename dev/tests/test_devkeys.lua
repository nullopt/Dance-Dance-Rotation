---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global
-- Dev keys (dev/devkeys.lua): F12 toggles the inspector, F11 toggles the probe on the next Logic event.
local T = {}

local function load()
    local runs = { count = 0, probe = { running = false, starts = 0, stops = 0 } }
    local handlers = {}
    local function eventType(name) return { Subscribe = function(_, fn) handlers[name] = fn end } end
    Event = { KeyDown = eventType("KeyDown"), Logic = eventType("Logic") }
    GameKey = { F12 = 12, F11 = 11 }
    package.loaded["dev/probe"] = {
        IsRunning = function() return runs.probe.running end,
        Start = function() runs.probe.running = true; runs.probe.starts = runs.probe.starts + 1 end,
        Stop = function() runs.probe.running = false; runs.probe.stops = runs.probe.stops + 1 end,
    }
    package.loaded["dev/inspector"] = {
        Run = function() runs.count = runs.count + 1 end,
        Clear = function() runs.cleared = (runs.cleared or 0) + 1 end,
    }
    package.loaded["dev/devkeys"] = nil
    local DevKeys = require("dev/devkeys")
    DevKeys.Init()
    return runs, handlers, DevKeys
end

function T.test_does_not_run_on_init()
    local runs = load()
    assert(runs.count == 0, "inspector must not draw on init: " .. runs.count)
end

function T.test_f12_toggles_inspector()
    local runs, h = load()
    h.KeyDown({ gameKey = GameKey.F12, isRepeat = false })
    assert(runs.count == 1, "first F12 runs")
    h.KeyDown({ gameKey = GameKey.F12, isRepeat = false })
    assert(runs.count == 1 and runs.cleared == 1, "second F12 clears")
    h.KeyDown({ gameKey = GameKey.F12, isRepeat = false })
    assert(runs.count == 2, "third F12 runs again")
end

function T.test_repeat_and_other_keys_ignored()
    local runs, h = load()
    h.KeyDown({ gameKey = GameKey.F12, isRepeat = true })
    h.KeyDown({ gameKey = 1, isRepeat = false })
    assert(runs.count == 0, "runs " .. runs.count)
end

function T.test_f11_toggles_probe_on_next_logic()
    local runs, h = load()
    h.KeyDown({ gameKey = GameKey.F11, isRepeat = false })
    assert(runs.probe.starts == 0, "probe started inside KeyDown delivery (must defer)")
    h.Logic({ logicTick = 1 })
    assert(runs.probe.starts == 1 and runs.probe.running, "probe not started on next Logic")
    h.KeyDown({ gameKey = GameKey.F11, isRepeat = false })
    h.Logic({ logicTick = 2 })
    assert(runs.probe.stops == 1 and not runs.probe.running, "probe not stopped")
    h.Logic({ logicTick = 3 })
    assert(runs.probe.starts == 1, "toggle applied twice")
    assert(runs.count == 0, "F11 must not run the inspector")
end

function T.test_shutdown_stops_probe_and_clears_inspector()
    local runs, _, DevKeys = load()
    DevKeys.Shutdown()
    assert(runs.probe.stops == 1 and runs.cleared == 1, "shutdown cleanup")
end

return T
