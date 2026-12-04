-- Dev keys (not shipped; see dev/README.md): F12 toggles the inspector outlines, F11 starts/stops the probe
-- (F10 inside the probe opens its smoke-test window).
local Inspector = require("dev/inspector")
local Probe = require("dev/probe")

local DevKeys = {}

local REFS = { key = "ddr-dev-keys", logic = "ddr-dev-logic" }

function DevKeys.Init()
    -- The inspector only draws on F12 (toggle); it never runs on load or on entering the game.
    local inspectorShown = false
    -- F11 is applied on the next Logic event, not inside KeyDown delivery: the probe adds/removes event
    -- subscriptions, and the docs don't say that is safe mid-delivery.
    local probeTogglePending = false

    Event.KeyDown.Subscribe(REFS.key, function(e)
        if e.isRepeat then return end
        if e.gameKey == GameKey.F12 then
            if inspectorShown then Inspector.Clear() else Inspector.Run() end
            inspectorShown = not inspectorShown
        elseif e.gameKey == GameKey.F11 then
            probeTogglePending = true
        end
    end)

    Event.Logic.Subscribe(REFS.logic, function()
        if probeTogglePending then
            probeTogglePending = false
            if Probe.IsRunning() then Probe.Stop() else Probe.Start() end
        end
    end)
end

function DevKeys.Shutdown()
    Probe.Stop()
    Inspector.Clear()
end

return DevKeys
