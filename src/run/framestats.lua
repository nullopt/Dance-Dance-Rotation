-- Frame-time stats for one run, from Event.Draw's timeDeltaSecs (plugins have no os.clock to time their own code):
-- per phase ("armed": the waiting card only; "running": cues, effects, HUD) frame count, average and worst frame,
-- frames slower than 33 ms (under 30 fps), and the average cues / effect items on screen while running.
local FrameStats = {}
FrameStats.__index = FrameStats

local SLOW = 1 / 30
local PHASES = { "armed", "running" }

function FrameStats.new()
    return setmetatable({ phases = {} }, FrameStats)
end

---@param phase "armed"|"running"
---@param delta number|nil seconds since the previous frame
---@param cues integer cues drawn this frame
---@param fx integer effect items drawn this frame
function FrameStats:Add(phase, delta, cues, fx)
    if type(delta) ~= "number" or delta <= 0 then return end
    local p = self.phases[phase]
    if p == nil then
        p = { n = 0, sum = 0, worst = 0, slow = 0, cues = 0, fx = 0 }
        self.phases[phase] = p
    end
    p.n, p.sum = p.n + 1, p.sum + delta
    if delta > p.worst then p.worst = delta end
    if delta > SLOW then p.slow = p.slow + 1 end
    p.cues, p.fx = p.cues + (cues or 0), p.fx + (fx or 0)
end

---@return string
function FrameStats:Summary()
    local parts = {}
    for _, name in ipairs(PHASES) do
        local p = self.phases[name]
        if p ~= nil then
            local avg = p.sum / p.n
            local text = string.format("%s n=%d avg=%.1fms (%dfps) worst=%.1fms slow=%d", name, p.n, avg * 1000,
                math.floor(1 / avg + 0.5), p.worst * 1000, p.slow)
            if name == "running" then text = text .. string.format(" cues=%.1f fx=%.1f", p.cues / p.n, p.fx / p.n) end
            parts[#parts + 1] = text
        end
    end
    if #parts == 0 then return "frames none" end
    return "frames " .. table.concat(parts, " | ")
end

return FrameStats
