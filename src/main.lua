-- Dance Dance Rotation — entry point.
-- The plugin window (ribbon icon: Rotations + Results; settings cog: Settings) arms runs; see view/window.lua.
local Library = require("rotation/library")
local Results = require("store/results")
local Session = require("run/session")
local Settings = require("store/settings")
local Window = require("view/window")

Settings.Load()
Library.Load()

-- Session subscribes once at load and never inside Arm/Disarm, so the window may call them directly.
Window.Init({ arm = Session.Arm, disarm = Session.Disarm })
Session.OnResult(function(result)
    Results.Save(result)
    Window.ShowResult(result)
end)

-- Called by the client when the plugin is disabled or the client closes (must be global).
-- Each step runs on its own: a failing window shutdown must not leave the run's overlay on screen.
function PluginShutdown()
    for _, step in ipairs({ Window.Shutdown, Session.Disarm }) do
        local ok, err = pcall(step)
        if not ok then print("[ddr] shutdown: " .. tostring(err)) end
    end
end
