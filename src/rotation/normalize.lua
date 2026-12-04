-- Validates and normalises a rotation (the v1 <-> v2 contract, see the trainer spec).
-- Ticks are explicit; tick 0 is the trigger press. Never errors on bad input: returns nil, message.
local Rotation = {}

local KINDS = { ability = true, item = true, target = true, text = true }
local PHASES = { setup = true, trigger = true, timed = true }
local MODS = { stall = true, release = true, equip = true }

---@class Rotation.Action
---@field kind "ability"|"item"|"target"|"text"
---@field name string
---@field spriteID integer|nil
---@field objID integer|nil
---@field key string            "<step index>:<action index>"

---@class Rotation.Step
---@field index integer
---@field phase "setup"|"trigger"|"timed"
---@field tick integer|nil      trigger 0, timed >= 1, setup nil
---@field actions Rotation.Action[]
---@field anyOf boolean
---@field mod "stall"|"release"|"equip"|nil
---@field note string|nil

---@class Rotation
---@field id string
---@field title string
---@field style string|nil
---@field steps Rotation.Step[]

local function checkAction(raw, phase, where)
    if type(raw) ~= "table" or not KINDS[raw.kind] then return nil, where .. ": unknown action kind" end
    if raw.kind == "text" and phase ~= "setup" then return nil, where .. ": text actions are setup-only" end
    if raw.kind == "ability" and type(raw.spriteID) ~= "number" then return nil, where .. ": ability needs spriteID" end
    if raw.kind == "item" and type(raw.objID) ~= "number" then return nil, where .. ": item needs objID" end
    return true
end

---@param raw table|nil
---@return Rotation|nil rotation
---@return string|nil err
function Rotation.Normalize(raw)
    if type(raw) ~= "table" or type(raw.steps) ~= "table" or #raw.steps == 0 then
        return nil, "rotation has no steps"
    end
    local hasTrigger = false
    for _, s in ipairs(raw.steps) do if type(s) == "table" and s.phase == "trigger" then hasTrigger = true end end

    local rotation = { id = raw.id, title = raw.title or raw.id or "Untitled", style = raw.style, steps = {} }
    local triggers, lastTick, seenTimed = 0, 0, false
    for i, rs in ipairs(raw.steps) do
        local where = "step " .. i
        if type(rs) ~= "table" or not PHASES[rs.phase] then return nil, where .. ": unknown phase" end
        local phase = rs.phase
        if not hasTrigger and i == 1 then phase = "trigger" end
        if rs.mod ~= nil and not MODS[rs.mod] then return nil, where .. ": unknown mod" end
        if type(rs.actions) ~= "table" or #rs.actions == 0 then return nil, where .. ": no actions" end

        local tick
        if phase == "trigger" then
            triggers = triggers + 1
            if triggers > 1 then return nil, where .. ": more than one trigger" end
            if seenTimed then return nil, where .. ": trigger after timed steps" end
            tick = 0
        elseif phase == "timed" then
            seenTimed = true
            if type(rs.tick) ~= "number" or rs.tick <= lastTick then
                return nil, where .. ": timed steps need strictly increasing ticks >= 1"
            end
            tick = rs.tick
            lastTick = tick
        elseif triggers > 0 or seenTimed then
            return nil, where .. ": setup steps must come before the trigger"
        end

        local step = { index = i, phase = phase, tick = tick, actions = {}, anyOf = rs.anyOf == true,
                       mod = rs.mod, note = rs.note }
        for j, ra in ipairs(rs.actions) do
            local ok, err = checkAction(ra, phase, where)
            if not ok then return nil, err end
            step.actions[j] = { kind = ra.kind, name = ra.name or ra.kind, spriteID = ra.spriteID, objID = ra.objID,
                                key = i .. ":" .. j }
        end
        rotation.steps[i] = step
    end
    return rotation, nil
end

return Rotation
