---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch
local T = {}

-- Loads src/main.lua with a fake Event table and stubs for the modules it wires together.
local function loadMain()
    local runs = {}
    local handlers = {}
    local function eventType(name)
        return { Subscribe = function(_, fn) handlers[name] = fn end }
    end
    Event = { KeyDown = eventType("KeyDown"), GameStateChanged = eventType("GameStateChanged"), Logic = eventType("Logic") }
    GameKey = { F12 = 12, F11 = 11, F9 = 9, F8 = 8, F7 = 7, F6 = 6 }
    GameState = { LOBBY = 20, GAME = 30 }
    runs.session = { state = "idle", arms = 0, disarms = 0 }
    package.loaded["run/session"] = {
        State = function() return runs.session.state end,
        Arm = function(c, o) runs.session.state = "armed"; runs.session.arms = runs.session.arms + 1; runs.session.rotation = c; runs.session.opts = o; return true, "armed" end,
        Disarm = function() runs.session.state = "idle"; runs.session.disarms = runs.session.disarms + 1 end,
        OnResult = function(fn) runs.session.onResult = fn end,
    }
    runs.window = { shutdowns = 0 }
    package.loaded["view/window"] = {
        Init = function(deps) runs.window.deps = deps end,
        ShowResult = function(r) runs.window.shown = r end,
        Shutdown = function() runs.window.shutdowns = runs.window.shutdowns + 1 end,
    }
    runs.loaded = { settings = 0, library = 0 }
    package.loaded["store/settings"] = { Load = function() runs.loaded.settings = runs.loaded.settings + 1 end }
    package.loaded["rotation/library"] = { Load = function() runs.loaded.library = runs.loaded.library + 1 end }
    package.loaded["store/results"] = { Save = function(r) runs.saved = r end }
    PluginShutdown = nil
    package.loaded["main"] = nil
    require("main")
    return runs, handlers
end

function T.test_shutdown_disarms_session()
    local runs = loadMain()
    runs.session.state = "armed"
    PluginShutdown()
    assert(runs.session.disarms == 1, "session not disarmed on shutdown")
end

function T.test_no_dev_keys_in_release()
    local _, h = loadMain()
    assert(h.KeyDown == nil and h.Logic == nil, "main.lua must not subscribe key/logic events (dev keys live in dev/)")
end

function T.test_window_wired_to_session()
    local runs = loadMain()
    assert(runs.loaded.settings == 1 and runs.loaded.library == 1, "settings and rotations loaded at start")
    local ok, msg = runs.window.deps.arm({ id = "x" }, { style = "shrink" })
    assert(ok and msg == "armed" and runs.session.rotation.id == "x" and runs.session.opts.style == "shrink", "arm")
    runs.window.deps.disarm()
    assert(runs.session.disarms == 1, "disarm")
end

function T.test_result_saved_and_shown()
    local runs = loadMain()
    local result = { title = "Vorkath" }
    runs.session.onResult(result)
    assert(runs.saved == result and runs.window.shown == result, "result saved and shown")
end

function T.test_shutdown_closes_window()
    local runs = loadMain()
    PluginShutdown()
    assert(runs.window.shutdowns == 1, "window shut down")
end

-- Ledger (P1): a failing window shutdown must not leave the run armed (its overlay would stay on screen).
function T.test_shutdown_disarms_when_window_shutdown_fails()
    local runs = loadMain()
    package.loaded["view/window"].Shutdown = function() error("layer gone") end
    local ok, err = pcall(PluginShutdown)
    assert(ok, "shutdown raised: " .. tostring(err))
    assert(runs.session.disarms == 1, "session not disarmed after the window failed")
end

return T
