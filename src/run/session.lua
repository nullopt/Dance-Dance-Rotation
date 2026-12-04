-- One trainer run: arm -> setup -> trigger -> judged ticks -> end -> re-arm. War's Retreat only.
-- Wires game events to the pure modules (input, judge, score) and logs to PersistentDB "run_report".
-- Draws cues each frame through view/cues.lua (compute) and view/overlay.lua (pooled components).
-- Ability steps are graded on real casts (VarClient 4098), fed to the judge with the cast tick.
local ActionBar = require("game/actionbar")
local Backpack = require("game/backpack")
local Rotation = require("rotation/normalize")
local Cues = require("view/cues")
local Effects = require("view/effects")
local Gate = require("game/gate")
local Input = require("run/input")
local Judge = require("run/judge")
local KeyLabel = require("game/keylabel")
local Locator = require("run/locator")
local Overlay = require("view/overlay")
local Results = require("store/results")
local Score = require("run/score")
local FrameStats = require("run/framestats")

local Session = {}

local PREFIX = "[run] "
local REPORT_KEY = "run_report"
local MAX_LINES, SAVE_EVERY = 300, 50
-- Subscribed once when the module loads and never changed (the docs don't say (un)subscribing inside
-- event delivery is safe); every handler returns at once while idle.
local REFS = { ServerLogic = "ddr-run-server", Logic = "ddr-run-logic", KeyDown = "ddr-run-key",
               MiniMenuEntrySelected = "ddr-run-menu", Draw = "ddr-run-draw", VarTransmit = "ddr-run-var",
               GameStateChanged = "ddr-run-state" }
local CAST_VAR = 4098 -- VarClient COMBATV2_JUST_USED_ABILITY: struct ID of the ability just cast
local DEFAULTS = { effects = "full", hud = "player", lookAhead = 6, targetKey = "Tab", itemPref = "bar", style = "drop", palette = "default", assistTick = "on" }

local state = "idle"
local lines, unsaved = {}, 0
local onResult -- fun(result) | nil: a finished run with at least one judged step
local s = {} -- current run: rotation, opts, bars, locations, checklist, judge, score, tick, ...

function Session.Log(text)
    lines[#lines + 1] = PREFIX .. text
    if #lines > MAX_LINES then table.remove(lines, 1) end
    unsaved = unsaved + 1
    if unsaved >= SAVE_EVERY then Session.Save() end
end

function Session.Save()
    PersistentDB:Set(REPORT_KEY, table.concat(lines, "\n"))
    unsaved = 0
end

function Session.State() return state end

-- Called with Results.FromScore(...) at the end of every run that judged at least one step.
---@param fn fun(result: table)|nil
function Session.OnResult(fn) onResult = fn end

function Session.View() return s end

-- Re-read bars/backpack and where every rotation action is (bars may change while armed).
local function relocate()
    s.bars = ActionBar.ReadBars()
    s.pack = Backpack.ReadSlots()
    s.locations, s.checklist = Locator.Locate(s.rotation, s.bars, s.pack, s.opts.itemPref)
    if s.judge ~= nil then s.judge.locations = s.locations end
end

local function triggerName(rotation)
    for _, step in ipairs(rotation.steps) do
        if step.phase == "trigger" then return step.actions[1].name end
    end
    return "?"
end

local function newRun()
    relocate()
    s.judge = Judge.new(s.rotation, s.locations)
    s.score = Score.new()
    s.frames = FrameStats.new()
    s.tick, s.fraction = 0, 0
    if not s.judge:CanStart() then return false, "trigger " .. triggerName(s.rotation) .. " is not on your bars" end
    state = "armed"
    Session.Log("armed " .. s.rotation.title)
    for _, row in ipairs(s.checklist) do
        Session.Log("  " .. (row.ok and "ok " or "MISSING ") .. row.name .. " - " .. row.text)
    end
    return true, "armed"
end

local function stop()
    Overlay.Clear()
    state = "idle"
    Session.Save()
end

local function logEnd(reason)
    local sc = s.score
    if onResult ~= nil then
        local result = Results.FromScore(s.rotation, sc, reason)
        if result ~= nil then onResult(result) end
    end
    Session.Log("end " .. reason .. " score=" .. sc.points .. " acc=" .. Score.FormatAccuracy(sc:Accuracy()) .. " rank="
        .. tostring(sc:Rank(reason == "complete")) .. " best=" .. sc.bestCombo)
    if s.frames ~= nil then Session.Log(s.frames:Summary()) end
    for _, r in ipairs(sc:Summary()) do
        local ms = Score.AvgMs(r)
        Session.Log("  " .. r.name .. ": perfect " .. r.perfect .. ", great " .. r.great .. ", good " .. r.good
            .. ", early " .. r.early .. ", miss " .. r.miss .. ", avg " .. (ms and (ms .. "ms") or "-")
            .. (r.notOnBar > 0 and (" (" .. r.notOnBar .. " not on bar)") or ""))
    end
end

-- Effects clock in seconds: logic ticks (20 ms) keep counting across re-arms, unlike the run's tick.
local function fxNow() return (s.logicTick or 0) * 0.02 end

-- Sounds in resources/ (Ogg Vorbis, made from tools/sounds/*.mp3 with leading silence trimmed): combo_breaker
-- on a 5+ combo break, perfect on a Perfect hit. Verified in game 2026-12-04: plays, but the client only sees
-- resource files present when it starts (restart after adding one). All are loaded when a run is armed so the
-- first play isn't late. A failure never breaks the run; it is logged (resources the client does see, or the
-- error) so the report shows why nothing played.
-- Levels are matched to combo_breaker (mean about -10 dB): quieter clips were hard to hear in game.
-- perfect.ogg: tools/sounds/Perfect.mp3, silence trimmed, then -af "...,volume=22dB,asoftclip=type=tanh,
--   alimiter=limit=0.97:attack=0.5:release=20:level=disabled" (soft-clipped: still too quiet at +17 dB). assist_tick.ogg is synthesised (120 ms, mono):
--   ffmpeg -f lavfi -i "aevalsrc='0.7*sin(2*PI*1800*t)*exp(-35*t)+0.5*(2*random(0)-1)*exp(-120*t)':s=44100:d=0.12"
--     -af "volume=10dB,alimiter=limit=0.95:attack=0.5:release=20:level=disabled" -ac 1 -c:a libvorbis -q:a 6
--     src/resources/assist_tick.ogg
local SOUNDS = { "combo_breaker", "perfect", "assist_tick" }

local function preloadSounds()
    for _, name in ipairs(SOUNDS) do pcall(function() Plugin.resources[name]:Load() end) end
end

-- fallbackID: a built-in sound (id.Sound) played instead, silently, when the client hasn't loaded the file.
local function playSound(name, fallbackID)
    local ok, msg = pcall(function()
        local res = Plugin.resources[name]
        if res == nil and fallbackID ~= nil then res = fallbackID end
        if res == nil then
            local keys = {}
            pcall(function() for k in pairs(Plugin.resources) do keys[#keys + 1] = tostring(k) end end)
            return "no resource; resources: " .. table.concat(keys, ",")
        end
        if audio.Play(res) == nil then return "no sound instance" end
        return nil
    end)
    if not ok then msg = "error: " .. tostring(msg) end
    if msg ~= nil and not s.soundErrorLogged then
        s.soundErrorLogged = true -- once per run: Perfect plays on every Perfect hit
        Session.Log("sound " .. name .. " " .. msg)
    end
end

-- Assist tick (DDR's option, setting "assistTick"): a tick the moment each step's press window opens (Castable,
-- when its square lands and turns green), once per step, checked every logic frame (20 ms).
local function assistTick()
    if s.opts == nil or s.opts.assistTick ~= "on" or state ~= "running" then return end
    local j = s.judge
    if j == nil or j.state ~= "running" then return end
    local now = Session.Now()
    s.ticked = s.ticked or {}
    for _, rec in ipairs(j.records) do
        if not rec.stepDone and not s.ticked[rec] then
            local c = j:Castable(rec)
            if now >= c and now < c + 0.5 then
                s.ticked[rec] = true
                playSound("assist_tick", id.Sound and id.Sound.ACS_INTERFACE_CLICK)
            end
        end
    end
end

-- Where a judged action's cue lands: its slot, or the target place.
local function placeOf(action)
    if action == nil then return nil end
    if action.kind == "target" then return Overlay.TargetPlace(s) end
    local loc = s.locations and s.locations[action.key]
    return loc and loc.primary
end

-- HUD: next to the player model (user request 2026-12-04); right of the main bar's last slot when the
-- model can't be projected.
local function hudSpot(view)
    if view.opts == nil or view.opts.hud ~= "bar" then
        local px, py = Overlay.PlayerSpot()
        if px ~= nil then return px, py end
    end
    for _, bar in ipairs(view.bars or {}) do
        if bar.index == 1 then
            local last
            for _, slot in ipairs(bar.slots) do
                if slot.x ~= nil and (last == nil or slot.x > last.x) then last = slot end
            end
            if last then return last.x + last.w + 24, last.y end
        end
    end
    return nil
end

local function handle(events)
    for _, e in ipairs(events) do
        s.score:Record(e)
        if e.type == "hit" or e.type == "miss" then
            local combo = s.score.combo
            if s.effects:Push(e, placeOf(e.action), fxNow(), combo) then
                playSound("combo_breaker")
            elseif e.type == "hit" and e.grade == "perfect" then
                playSound("perfect")
            end
            if e.type == "hit" and combo > 0 and combo % 5 == 0 then
                local hx, hy = hudSpot(s)
                if hx ~= nil then s.effects:Milestone({ x = hx, y = hy - 60, w = 120, h = 40 }, fxNow(), combo) end
            end
        end
        if e.type == "start" then
            state = "running"
            Session.Log("start tick0=" .. e.tick0)
        elseif e.type == "hit" then
            Session.Log("hit " .. e.action.name .. " " .. e.grade .. " " .. e.points .. "pts "
                .. (e.delay and (math.floor(e.delay * 1000 + 0.5) .. "ms") or "-") .. " tick=" .. s.tick)
        elseif e.type == "miss" then
            Session.Log("miss " .. e.action.name .. (e.notOnBar and " notOnBar" or "") .. " tick=" .. s.tick)
        elseif e.type == "equip" then
            Session.Log("equip step " .. e.step.index)
        elseif e.type == "setup" then
            Session.Log("setup " .. e.step.index .. " " .. e.step.actions[1].name)
        elseif e.type == "end" then
            logEnd(e.reason)
            if e.reason == "left" then
                stop()
            else
                local ok, msg = newRun()
                if not ok then Session.Log(msg); stop() else Session.Save() end
            end
            return
        end
    end
end



-- Name and icon of the ability struct a cast reports; nil when the struct or param is unknown.
local function abilityInfo(structID)
    local ok, name, icon = pcall(function()
        local st = config.Struct.FromID(structID)
        if st == nil then return nil, nil end
        return st:GetParamValue(config.Param.COMBATV2_ABILITY_NAME), st:GetParamValue(config.Param.COMBATV2_ABILITY_ICON)
    end)
    if not ok then return nil, nil end
    return name, icon
end

-- Every click while armed/running, with what it hit and the slot it matched (like the key press line).
local function logClick(entry, press)
    if state ~= "armed" and state ~= "running" then return end
    if type(entry) ~= "table" and type(entry) ~= "userdata" then entry = nil end -- native MiniMenuEntry is userdata
    local c = entry ~= nil and entry.componentData and entry.componentData.component
    local comp = c and (tostring(c.interfaceID) .. ":" .. tostring(c.staticID) .. ":" .. tostring(c.categoryID) .. ":"
        .. tostring(c.dynamicID)) or "-"
    local label = "-"
    if press ~= nil and press.kind == "slot" then
        label = press.bar .. ":" .. press.slot
        for _, b in ipairs(s.bars or {}) do
            if b.index == press.bar and b.slots[press.slot] then label = b.slots[press.slot].key end
        end
    elseif press ~= nil then
        label = press.kind
    end
    Session.Log("click " .. label .. " verb=" .. tostring(entry ~= nil and entry.verbText or "-") .. " comp="
        .. comp .. " tick=" .. tostring(s.tick))
end

local handlers
handlers = {
    -- Logging out / switching worlds ends the run (spec Flow 6); the gate only runs on ServerLogic.
    GameStateChanged = function(e)
        if e.newState == GameState.GAME then return end
        handle(s.judge:Abort("left"))
        if state ~= "idle" then stop() end
    end,
    Logic = function(e)
        s.logicTick = e.logicTick
        assistTick()
    end,
    ServerLogic = function()
        s.tick = s.tick + 1
        s.logicAtTick = s.logicTick
        -- Diagnostic: more than one ServerLogic within 600 ms means packets, not ticks, drive the count.
        local lt = s.logicTick or 0
        if s.windowStart == nil or lt - s.windowStart >= 30 then
            if (s.windowCount or 0) > 1 then Session.Log("serverlogic burst=" .. s.windowCount .. " logic=" .. lt) end
            s.windowStart, s.windowCount = lt, 1
        else
            s.windowCount = s.windowCount + 1
        end
        if not Gate.AtWarsRetreat() then
            handle(s.judge:Abort("left"))
            if state ~= "idle" then stop() end
            return
        end
        handle(s.judge:Advance(s.tick))
    end,
    KeyDown = function(e)
        if e.isRepeat then return end
        if state == "armed" then relocate() end
        local presses = Input.FromKey(e.gameKey, e.modifiers or 0, s.bars, s.targetKey)
        for _, p in ipairs(presses) do if p.kind == "target" then s.tabbedSinceAttack = true end end
        if #presses > 0 then
            local labels = {}
            for _, p in ipairs(presses) do
                if p.kind == "slot" then
                    local bar
                    for _, b in ipairs(s.bars) do if b.index == p.bar then bar = b end end
                    labels[#labels + 1] = bar and bar.slots[p.slot].key or (p.bar .. ":" .. p.slot)
                else
                    labels[#labels + 1] = p.kind
                end
            end
            Session.Log("press " .. table.concat(labels, "+") .. " tick=" .. s.tick .. " logic=" .. tostring(s.logicTick))
            handle(s.judge:Press(presses, Session.Now()))
        end
    end,
    Draw = function(e)
        if not s.drawSeen then
            s.drawSeen = true
            Session.Log("draw frames arriving")
        end
        local o = s.opts
        -- The console can't be copied, so a drawing error goes to the report (once per run).
        local ok, err = pcall(function()
            local now = fxNow()
            local hud
            if state == "running" then
                local hx, hy = hudSpot(s)
                if hx ~= nil then
                    hud = Effects.Hud(s.score)
                    hud.x, hud.y = hx, hy
                    local juice = s.effects:HudFx(now)
                    hud.pop, hud.dx, hud.flash, hud.breaker = juice.pop, juice.dx, juice.flash, juice.breaker
                end
            end
            local cues = Cues.Compute(s, Session.Now(), { style = o.style, lookAhead = o.lookAhead,
                                                         palette = o.palette, targetPlace = Overlay.TargetPlace })
            local effects = s.effects:Compute(now)
            Overlay.DrawCues(cues, { effects = effects, shake = s.effects:ShakeOffset(now), hud = hud,
                                     card = state == "armed" and Overlay.ArmedCard(s, now) or nil })
            if s.frames ~= nil and e ~= nil then s.frames:Add(state, e.timeDeltaSecs, #cues, #effects) end
        end)
        if not ok and not s.drawErrorLogged then
            s.drawErrorLogged = true
            Session.Log("draw error: " .. tostring(err))
            Session.Save()
        end
    end,
    -- A real cast. It lands on a tick boundary but can arrive just before or just after that tick's
    -- ServerLogic (seen on Beta), so the cast tick is the clock rounded, not the ServerLogic count.
    VarTransmit = function(e)
        if e.var == nil or e.var.id ~= CAST_VAR or type(e.newValue) ~= "number" then return end
        local name, icon = abilityInfo(e.newValue)
        local now = Session.Now()
        local castTick = math.floor(now + 0.5)
        Session.Log(string.format("cast %s icon=%s tick=%d now=%.2f", tostring(name or "-"), tostring(icon or "-"),
            castTick, now))
        if type(icon) == "number" then handle(s.judge:Cast(icon, castTick)) end
    end,
    MiniMenuEntrySelected = function(e)
        if state == "armed" then relocate() end
        local p = Input.FromMenu(e.entry)
        logClick(e.entry, p)
        if p == nil then return end
        if p.kind == "target" and p.uid ~= nil then
            s.lastTargetUid, s.tabbedSinceAttack = p.uid, false
        end
        handle(s.judge:Press(p, Session.Now()))
    end,
}

-- Fractional tick for animation: progress through the current 600 ms tick (30 logic ticks).
function Session.Now()
    if s.logicTick == nil or s.logicAtTick == nil then return s.tick or 0 end
    local f = (s.logicTick - s.logicAtTick) / 30
    if f < 0 then f = 0 elseif f >= 1 then f = 0.999 end
    return s.tick + f
end

---@param rawRotation table
---@param opts table|nil
---@return boolean ok
---@return string message
function Session.Arm(rawRotation, opts)
    if state ~= "idle" then Session.Disarm() end
    if not Gate.AtWarsRetreat() then return false, "not at War's Retreat" end
    local rotation, err = Rotation.Normalize(rawRotation)
    if rotation == nil then return false, err or "invalid rotation" end
    preloadSounds()
    local o = {}
    for k, v in pairs(DEFAULTS) do o[k] = v end
    for k, v in pairs(opts or {}) do o[k] = v end
    s = { rotation = rotation, opts = o, targetKey = type(o.targetKey) == "table" and o.targetKey or KeyLabel.Parse(o.targetKey),
          effects = Effects.new({ effects = o.effects, palette = o.palette }) }
    local ok, msg = newRun()
    if not ok then
        state = "idle"
        return false, msg
    end
    Session.Save()
    return true, msg
end

function Session.Disarm()
    if state == "idle" then return end
    if s.judge ~= nil then
        local events = s.judge:Abort("disarmed")
        if #events > 0 and state == "running" then logEnd("disarmed") end
    end
    Session.Log("disarmed")
    stop()
end

for name, ref in pairs(REFS) do
    local fn = handlers[name]
    Event[name].Subscribe(ref, function(e) if state ~= "idle" then fn(e) end end)
end

return Session