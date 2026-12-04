-- Judges a run on game ticks. Pure: callers feed presses with the current fractional server tick,
-- real ability casts (VarClient 4098, verified on Beta: one event per cast, on the cast tick, none for an
-- ignored press) with Cast(icon, tick), and call Advance each server tick before that tick's casts.
-- An ability trigger starts the run on its cast (tick0 = cast tick - 1); item/target triggers on the press.
-- Timeline anchor "rotation tick k was really cast on tick t": starts at (tick0 + 1, 0) for the trigger,
-- then moves to every real cast matched to the rotation, so nothing drifts.
--   ready R   = anchor.t + (step.tick - anchor.k)   (the tick the step should be cast on)
--   Castable  = R - 1                                (press window: a press is cast on the next tick)
-- Abilities hit or miss on the cast: R - 1 .. R + 1 is a hit, none by R + 2 = miss (R - 1: a press just
-- before the window casts then when the GCD is already free, seen in game after a dropped step); earlier =
-- miss (early). A hit's points and label come from Timing.Rate on the delay from C to the first press of it
-- (no press seen: by the cast tick).
-- An ability press more than one tick before the press window is a miss (the game ignores it; verified:
-- a press one tick early is queued and cast on R). Items and target actions are graded on the press:
-- [C, C+2) hit (scored by Timing.Rate on the delay from C), earlier = miss.
local Timing = require("run/timing")

local Judge = {}
Judge.__index = Judge

local AUTO_END_MISSES = 5
-- Casts and presses more than one GCD (3 ticks) before a step's window are not for that step: the
-- player skipped ahead or cast off-rotation. Without this bound one stray cast jumps the timeline forward.
local EARLY_LIMIT = 3

---@param rotation Rotation
---@param locations table<string, {primary: table, alts: table[]}>
function Judge.new(rotation, locations)
    local self = setmetatable({ rotation = rotation, locations = locations, state = "armed", setupIndex = 1,
                                records = {}, misses = 0, lastHit = {}, anchor = nil, triggerCast = false }, Judge)
    return self
end

function Judge:matches(action, press)
    if action.kind == "target" then return press.kind == "target" end
    local loc = self.locations[action.key]
    if loc == nil then return false end
    for _, p in ipairs(loc.alts) do
        if p.where == "bar" and press.kind == "slot" and p.bar == press.bar and p.slot == press.slot then return true end
        if p.where == "pack" and press.kind == "pack" and p.dyn == press.dyn then return true end
    end
    return false
end

-- Trigger actions that can start the clock: its non-target actions when it has any (an Attack click
-- while walking up must not start the run), else the target action.
local function triggerActions(step)
    local out = {}
    for _, a in ipairs(step.actions) do if a.kind ~= "target" and a.kind ~= "text" then out[#out + 1] = a end end
    if #out == 0 then return step.actions end
    return out
end

local function triggerStep(rotation)
    for _, step in ipairs(rotation.steps) do if step.phase == "trigger" then return step end end
    return nil
end

-- False when the trigger can never be pressed (its ability/item is not on the bars or backpack).
function Judge:CanStart()
    local step = triggerStep(self.rotation)
    if step == nil then return false end
    for _, a in ipairs(triggerActions(step)) do
        if a.kind == "target" or self.locations[a.key] ~= nil then return true end
    end
    return false
end

local function placeKey(press)
    if press.kind == "slot" then return "s:" .. press.bar .. ":" .. press.slot end
    if press.kind == "pack" then return "p:" .. tostring(press.dyn) end
    return "t"
end

function Judge:isMissing(action)
    return action.kind ~= "target" and self.locations[action.key] == nil
end

-- Start the run: rotation tick 0 is cast on tick0 + 1.
function Judge:start(events, tick0, triggerCast)
    self.state, self.tick0, self.triggerCast = "running", tick0, triggerCast == true
    self.anchor = { time = tick0 + 1, tick = 0 }
    for _, s in ipairs(self.rotation.steps) do
        if s.phase == "timed" then
            self.records[#self.records + 1] = { step = s, done = {}, cast = {}, pressDelay = {}, stepDone = false }
        end
    end
    events[#events + 1] = { type = "start", tick0 = tick0 }
    if #self.records == 0 then return self:finish(events, "complete") end
    return events
end

-- Armed: setup steps advance in order (text steps pass when a later step is done), then the trigger starts the
-- run. Abilities count on their real cast (Cast), items and target clicks on the press (they cast no event):
-- typing an ability's key in a chat box presses it without casting (user reports 2026-12-04).
-- `done(action)` says whether this input completes the action.
function Judge:armedInput(done, startTick)
    local events = {}
    local steps = self.rotation.steps
    local i, skipped = self.setupIndex, {}
    while steps[i] ~= nil and steps[i].phase == "setup" do
        local step = steps[i]
        if step.actions[1].kind == "text" then
            skipped[#skipped + 1] = step
        else
            for _, a in ipairs(step.actions) do
                if done(a) then
                    for _, s in ipairs(skipped) do events[#events + 1] = { type = "setup", step = s } end
                    events[#events + 1] = { type = "setup", step = step }
                    self.setupIndex = i + 1
                    return events
                end
            end
            break
        end
        i = i + 1
    end
    local trig = triggerStep(self.rotation)
    if trig ~= nil then
        for _, a in ipairs(triggerActions(trig)) do
            if done(a) then return self:start(events, startTick, a.kind == "ability") end
        end
    end
    return events
end

function Judge:pressArmed(press, tick)
    return self:armedInput(function(a) return a.kind ~= "ability" and a.kind ~= "text" and self:matches(a, press) end,
        math.floor(tick))
end

function Judge:finish(events, reason)
    self.state = "done"
    events[#events + 1] = { type = "end", reason = reason }
    return events
end

function Judge:checkComplete(events)
    for _, rec in ipairs(self.records) do if not rec.stepDone then return events end end
    return self:finish(events, "complete")
end

-- The tick this step should be cast on, counted from the last real cast.
function Judge:Ready(rec)
    return self.anchor.time + (rec.step.tick - self.anchor.tick)
end

-- When the press window for this step opens (one tick before it can be cast).
function Judge:Castable(rec)
    return self:Ready(rec) - 1
end

local function allDone(rec)
    for i = 1, #rec.step.actions do if not rec.done[i] then return false end end
    return true
end

-- One keystroke may produce several presses (a key bound on two bars): pass them as a list; at most
-- one of them scores. A slot/backpack slot also scores at most once per tick (mashing).
---@param press Input.Press|Input.Press[]
---@param tick number fractional server tick of the press
function Judge:Press(press, tick)
    local list = press.kind == nil and press or { press }
    for _, p in ipairs(list) do
        local events = self:pressOne(p, tick)
        if #events > 0 then return events end
    end
    return {}
end

function Judge:pressOne(press, tick)
    if self.state == "armed" then return self:pressArmed(press, tick) end
    if self.state ~= "running" then return {} end
    local key = placeKey(press)
    local whole = math.floor(tick)
    if self.lastHit[key] == whole then return {} end
    for _, rec in ipairs(self.records) do
        if not rec.stepDone and rec.step.mod ~= "equip" then
            local c = self:Castable(rec)
            for i, action in ipairs(rec.step.actions) do
                if not rec.done[i] and self:matches(action, press) then
                    if tick < c - EARLY_LIMIT then return {} end
                    local isAbility = action.kind == "ability"
                    if tick < (isAbility and c - 1 or c) then
                        -- Pressed before it can be cast: a miss, and the trainer moves on.
                        self.lastHit[key] = whole
                        rec.stepDone, rec.earlyPressed = true, true
                        return self:addMiss({ { type = "miss", step = rec.step, action = action, notOnBar = false,
                                                early = true } })
                    end
                    if isAbility then
                        -- Scored when the cast arrives, from the first press (mashing never improves it). The
                        -- delay is taken now, against the green the player saw: a later cast moves the anchor.
                        rec.pressDelay[i] = rec.pressDelay[i] or (tick - c) * Timing.TICK
                        return {}
                    end
                    if tick < c + 2 then
                        self.lastHit[key] = whole
                        return self:hit(rec, i, action, (tick - c) * Timing.TICK)
                    end
                end
            end
        end
    end
    return {}
end

function Judge:addMiss(events)
    self.misses = self.misses + 1
    if self.misses >= AUTO_END_MISSES then return self:finish(events, "misses") end
    return self:checkComplete(events)
end

-- delay: seconds from green to the press (nil: none seen); castLate: no press and the cast was one tick late.
function Judge:hit(rec, i, action, delay, castLate)
    local points, grade = Timing.Rate(delay, castLate)
    if rec.step.anyOf then rec.stepDone = true else
        rec.done[i] = true
        rec.stepDone = allDone(rec)
    end
    self.misses = 0
    return self:checkComplete({ { type = "hit", step = rec.step, action = action, grade = grade,
                                         points = points, delay = delay } })
end

local function abilityIndex(step, icon)
    for i, a in ipairs(step.actions) do
        if a.kind == "ability" and a.spriteID == icon then return i end
    end
    return nil
end

-- A real ability cast (icon = the ability's sprite ID) on server tick `tick`. It belongs to the earliest
-- record not yet cast whose ability has this icon and with R - 3 <= tick <= R + 2 (deadline). Open: graded. Already closed (deadline miss, early press): only moves the timeline.
---@param icon integer
---@param tick integer
function Judge:Cast(icon, tick)
    if self.state == "armed" then
        return self:armedInput(function(a) return a.kind == "ability" and a.spriteID == icon end, tick - 1)
    end
    if self.state ~= "running" then return {} end
    if not self.triggerCast then
        local trig = triggerStep(self.rotation)
        if trig ~= nil and abilityIndex(trig, icon) ~= nil and tick <= self.tick0 + EARLY_LIMIT then
            self.triggerCast = true
            self.anchor = { time = tick, tick = 0 }
            return {}
        end
    end
    for _, rec in ipairs(self.records) do
        local i = abilityIndex(rec.step, icon)
        -- An either-or step takes one cast: its other option, cast afterwards, is not this step's.
        local taken = rec.step.anyOf and next(rec.cast) ~= nil
        if i ~= nil and not taken and not rec.cast[i] and not rec.done[i] and tick <= self:Ready(rec) + 2
            and tick >= self:Ready(rec) - EARLY_LIMIT then
            local d = tick - self:Ready(rec)
            rec.cast[i] = true
            self.triggerCast = true
            self.anchor = { time = tick, tick = rec.step.tick }
            if rec.stepDone or rec.step.mod == "equip" then return {} end
            if d < -1 then
                rec.stepDone = true
                return self:addMiss({ { type = "miss", step = rec.step, action = rec.step.actions[i], notOnBar = false,
                                        early = true } })
            end
            if d >= 2 then return {} end
            return self:hit(rec, i, rec.step.actions[i], rec.pressDelay[i], d == 1)
        end
    end
    return {}
end

-- Call once per server tick: emits misses (and equip passes) whose window has closed.
---@param tick integer
function Judge:Advance(tick)
    if self.state ~= "running" then return {} end
    local events = {}
    for _, rec in ipairs(self.records) do
        if not rec.stepDone and tick >= self:Ready(rec) + 2 then
            rec.stepDone = true
            if rec.step.mod == "equip" then
                events[#events + 1] = { type = "equip", step = rec.step }
            else
                local missed = {}
                if rec.step.anyOf then
                    -- One miss, filed under the option the player has (where its cue was), else the first.
                    missed[1] = rec.step.actions[1]
                    for _, a in ipairs(rec.step.actions) do
                        if not self:isMissing(a) then missed[1] = a; break end
                    end
                else
                    for i, action in ipairs(rec.step.actions) do if not rec.done[i] then missed[#missed + 1] = action end end
                end
                for _, action in ipairs(missed) do
                    local notOnBar = self:isMissing(action)
                    events[#events + 1] = { type = "miss", step = rec.step, action = action, notOnBar = notOnBar }
                    if not notOnBar then
                        self.misses = self.misses + 1
                        if self.misses >= AUTO_END_MISSES then return self:finish(events, "misses") end
                    end
                end
            end
        end
    end
    return self:checkComplete(events)
end

---@param reason string
function Judge:Abort(reason)
    if self.state == "done" then return {} end
    return self:finish({}, reason)
end

return Judge
