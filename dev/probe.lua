-- TEMPORARY dev tool (F11): logs what the trainer will rely on, for one Beta session.
-- Key presses + the bar slot they match, menu selections, server-tick cadence, ability casts
-- (VarClient 4098) next to the bar-1 GCD overlay times. The log is a ring
-- buffer saved to PersistentDB key "probe_report" (read with tools/read-report.py probe_report).
local ActionBar = require("game/actionbar")
local KeyLabel = require("game/keylabel")
local Target = require("dev/target")

local Probe = {}

local PREFIX = "[probe] "
local MAX_LINES = 200
local SAVE_EVERY = 50
local REPORT_KEY = "probe_report"
local REFS = { Logic = "ddr-probe-logic", ServerLogic = "ddr-probe-server", KeyDown = "ddr-probe-key",
               MiniMenuEntrySelected = "ddr-probe-menu", Draw = "ddr-probe-draw", VarTransmit = "ddr-probe-var" }
local CAST_VAR = 4098   -- VarClient COMBATV2_JUST_USED_ABILITY: struct ID of the ability just used
local TARGET_IF = 1490
local BOX_LAYER = { 0, 4001 }   -- fixed IDs under the plugin build layer
local WINDOW = { 0, 4002 }
local GREEN = { 0.22, 1, 0.53, 1 }
local MAGENTA = { 1, 0.2, 0.9, 1 }
local TARGETING_IF = 1488
local MARKER_LAYER = { 0, 4003 }

local running = false
local lines = {}
local unsaved = 0
local logicTick, lastServerLogic, serverCount, minInterval, maxInterval
local lastNpcUid, lastTargetLog, box, boxLayer, lastSquare, lastMarkerLog
local lastChildLog = {}
local cdVisible = {}
local CD_PARTS = { "COOLDOWN", "QUEUE_ANIM", "WHITE_FLASH_RECT" }
local CD_SLOTS, CD_PROGRESS_SLOTS = 14, 3
local MAX_CHILDREN = 12

local function show(v) if v == nil then return "-" end return tostring(v) end

local function save()
    PersistentDB:Set(REPORT_KEY, table.concat(lines, "\n"))
    unsaved = 0
end

local function log(text)
    lines[#lines + 1] = PREFIX .. text
    if #lines > MAX_LINES then table.remove(lines, 1) end
    unsaved = unsaved + 1
    if unsaved >= SAVE_EVERY then save() end
end

-- First bar slot whose keybind label matches the press, as "bar:index label".
local function matchSlot(gameKey, modifiers)
    for _, bar in ipairs(ActionBar.ReadBars()) do
        for _, s in ipairs(bar.slots) do
            if KeyLabel.Matches(KeyLabel.Parse(s.key), gameKey, modifiers) then
                return bar.index .. ":" .. s.index .. " " .. s.key
            end
        end
    end
    return "none"
end

local function round(v) return math.floor(v + 0.5) end

-- Components have no single id; identify them as interface:static:category:dynamic.
local function componentRef(c)
    if c == nil then return "-" end
    return show(c.interfaceID) .. ":" .. show(c.staticID) .. ":" .. show(c.categoryID) .. ":" .. show(c.dynamicID)
end

local function topLayer()
    local top = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP)
    ---@cast top ui.ComponentCollection|nil
    return top
end

local function inert(c)
    c.clickthrough = true
    c.enabled = false
end

-- Name shown in the target info panel (interface 1490). Only NAME is read, never health/buffs.
local function targetName()
    if ui.Interfaces:GetInterface(TARGET_IF) == nil then return nil end
    local label = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2_TARGET_INFO__NAME)
    if label == nil or label.type ~= ui.ComponentType.LABEL then return nil end
    ---@cast label ui.Text
    -- The panel can stay loaded with a stale name after the target is cleared; require it on screen.
    if label.visibleGlobal ~= true then return nil end
    if label.content == nil or label.content == "" then return nil end
    return label.content
end

local function logTarget(text)
    if text ~= lastTargetLog then
        lastTargetLog = text
        log(text)
    end
end

-- The layer is looked up every frame: handles die when the top-level interface reloads, and then
-- GetChild returns nil and everything is rebuilt. A leftover layer (e.g. after a crash) is cleared.
local function getBox(top)
    local layer = top:GetChild(BOX_LAYER[1], BOX_LAYER[2])
    if layer == nil or layer.type ~= ui.ComponentType.LAYER then
        layer = ui.Layer.new(top, BOX_LAYER[1], BOX_LAYER[2])
        if layer == nil then return nil end
        layer:SetPos(0, 0)
        layer:SetSize(0, 0, 1, 1)
        inert(layer)
        box = nil
    end
    ---@cast layer ui.Layer
    boxLayer = layer
    if box ~= nil then return box end
    layer:DeleteAll()
    box = ui.Rectangle.new(layer)
    box.fill = false
    box.outlineThickness = 2
    box.colour = Vector4.new(GREEN[1], GREEN[2], GREEN[3], GREEN[4])
    inert(box)
    return box
end

-- Screen bounds of an NPC's bounding box (8 corners projected), or nil if any corner is off-screen.
local function screenBounds(npc)
    if npc.aabb == nil then return nil end
    local a, b = npc.aabb.minimum, npc.aabb.maximum
    local x0, y0, x1, y1
    for _, x in ipairs({ a.x, b.x }) do
        for _, y in ipairs({ a.y, b.y }) do
            for _, z in ipairs({ a.z, b.z }) do
                local p = ScreenConvert.Vector3ToScreen(Vector3.new(x, y, z))
                if p == nil then return nil end
                x0, y0 = math.min(x0 or p.x, p.x), math.min(y0 or p.y, p.y)
                x1, y1 = math.max(x1 or p.x, p.x), math.max(y1 or p.y, p.y)
            end
        end
    end
    return x0, y0, x1, y1
end

local function hideBox() if box ~= nil then box.hidden = true end end

local function drawTarget()
    local name = targetName()
    if name == nil then hideBox(); logTarget("target none"); return end
    local npcs = NPCList.ByName(name)
    local candidates = {}
    for _, npc in ipairs(npcs) do
        -- Assumes y is height, so x/z are the ground plane (the log lets us confirm).
        candidates[#candidates + 1] = { uid = npc.uid, x = npc.position.x, y = npc.position.z, npc = npc }
    end
    local me = Player.GetEntity()
    if me == nil or me.position == nil then hideBox(); logTarget("target name=" .. name .. " no player"); return end
    local player = { x = me.position.x, y = me.position.z, facing = me.facing or 0 }
    local picked = Target.Pick(candidates, player, lastNpcUid)
    if picked == nil then hideBox(); logTarget("target name=" .. name .. " picked=- of 0"); return end
    local facingPick = Target.Pick(candidates, player, nil)
    local x0, y0, x1, y1 = screenBounds(picked.npc)
    -- Dedupe on what was picked, not on facing/bearing (those change every frame while moving).
    local key = "target name=" .. name .. " picked=" .. picked.uid .. " facingPick=" .. show(facingPick and facingPick.uid)
        .. " of " .. #candidates
    if key ~= lastTargetLog then
        lastTargetLog = key
        log(key .. " facing=" .. show(me.facing)
            .. " bearing=" .. Target.Bearing(player.x, player.y, picked.x, picked.y)
            .. " player=" .. round(player.x) .. "," .. round(player.y)
            .. " npc=" .. round(picked.x) .. "," .. round(picked.y)
            .. " screen=" .. (x0 and (round(x0) .. "," .. round(y0) .. "-" .. round(x1) .. "," .. round(y1)) or "-"))
    end
    local top = topLayer()
    local b = top and getBox(top)
    if b == nil then return end
    if x0 == nil then hideBox(); return end
    local ox, oy = round(boxLayer.xyGlobal.x), round(boxLayer.xyGlobal.y)
    b:SetPos(round(x0) - ox, round(y0) - oy)
    b:SetSize(round(x1 - x0), round(y1 - y0))
    b.hidden = false
end

local function toggleWindow()
    local top = topLayer()
    if top == nil then return end
    if top:GetChild(WINDOW[1], WINDOW[2]) ~= nil then
        top:Delete(WINDOW[1], WINDOW[2])
        log("window closed")
        return
    end
    -- Styled like the API tutorial: without a stylesheet a component is invisible.
    local win = ui.GroupBox.new(top, WINDOW[1], WINDOW[2])
    if win == nil then log("window: GroupBox.new returned nil"); return end
    win.stylesheetID = id.StyleSheet.DEFAULT
    win:SetHeaderLayout(0, 0, 0, 0, ui.GroupBoxHeaderAlignMode.LEFT)
    win:SetSize(440, 160)
    win:SetPos(200, 200)
    -- SPIKE (P4 rotation import): does the game's text box accept a pasted rotation code, and how long?
    local input
    if ui.InputField ~= nil then
        input = ui.InputField.new(win)
        if input ~= nil then
            input.stylesheetID = id.StyleSheet.INPUT_DEFAULT
            input:Setup(ui.TextContentVisibilityMode.VISIBLE, ui.InputFieldFilterMode.NONE, 8000)
            input:SetSize(400, 30)
            input:SetPos(20, 100)
            input:Subscribe(ui.Hook.ONCONTENTCHANGED, "ddr-probe-input", function(c, cause, newContent)
                local text = newContent or (c and c.content) or ""
                log("paste cause=" .. show(cause) .. " len=" .. #text .. " head=" .. text:sub(1, 12)
                    .. " tail=" .. text:sub(-8) .. " max=" .. show(c and c.maxLength))
                save()
            end)
        else
            log("window: InputField.new returned nil")
        end
    end
    local button = ui.Button.new(win)
    if button == nil then log("window: Button.new returned nil"); return end
    button.stylesheetID = id.StyleSheet.BUTTON_DEFAULT
    button:SetSize(180, 40)
    button:SetPos(20, 40)
    button.label = "Probe"
    button:Subscribe(ui.Hook.ONBUTTONPRESSED, "ddr-probe-button", function()
        local text = input and input.content or ""
        log("window button pressed input len=" .. #text .. " tail=" .. text:sub(-8))
        save()
    end)
    log("window opened")
end

-- Where the player is: for the War's Retreat gate (region flag, loaded map squares, tile, map square).
local function logWhere()
    local me = Player.GetEntity()
    local g = me and me.coordGrid
    local square = g and (g.mapSquareX .. "," .. g.mapSquareZ) or "-"
    if square == lastSquare then return end
    lastSquare = square
    local b = World.GetMapSquareBounds()
    log("where region=" .. tostring(World.IsRegion())
        .. " bounds=" .. (b and (b.x .. "," .. b.y .. "," .. b.width .. "," .. b.height) or "-")
        .. " tile=" .. (g and (g.x .. "," .. g.z .. "," .. g.level) or "-")
        .. " square=" .. square)
end

-- The game's own targeting marker (interface 1488 TOPLEVEL_V2_TARGETING__TARGET): on screen already,
-- so its position may track the target even when Tab-targeting between identical NPCs.
local function readMarker()
    if ui.Interfaces:GetInterface(TARGETING_IF) == nil then return nil end
    return ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2_TARGETING__TARGET)
end

-- The TARGET component itself is a full-screen container (seen in game); the marker is a child.
-- Children are listed static first, then dynamic; pcall because the container's type is unverified.
local function markerChildren(mk)
    local out = {}
    local function collect(kind)
        return function(c)
            if #out >= MAX_CHILDREN then return true end
            local ref = kind == "s" and ("s" .. show(c.staticID)) or ("d" .. show(c.dynamicID))
            out[#out + 1] = { ref = ref, c = c }
            return false
        end
    end
    if mk.IterateStaticComponents ~= nil then pcall(mk.IterateStaticComponents, mk, collect("s")) end
    if mk.IterateDynamicComponents ~= nil then pcall(mk.IterateDynamicComponents, mk, collect("d")) end
    return out
end

local function describe(c)
    return show(c.type) .. " at " .. round(c.xyGlobal.x) .. "," .. round(c.xyGlobal.y) .. " size "
        .. round(c.width) .. "x" .. round(c.height) .. " vis=" .. tostring(c.visibleGlobal == true)
end

local function logMarker()
    local mk = readMarker()
    local text = mk == nil and "marker none" or ("marker " .. describe(mk))
    if text ~= lastMarkerLog then
        lastMarkerLog = text
        log(text)
    end
    if mk == nil then return end
    for _, ch in ipairs(markerChildren(mk)) do
        local line = "marker child " .. ch.ref .. " " .. describe(ch.c)
        if lastChildLog[ch.ref] ~= line then
            lastChildLog[ch.ref] = line
            log(line)
        end
    end
end

-- First visible child clearly smaller than the container: the likely on-target marker.
local function markerTarget(mk)
    for _, ch in ipairs(markerChildren(mk)) do
        local c = ch.c
        if c.visibleGlobal == true and c.width < mk.width / 2 and c.height < mk.height / 2 then return c end
    end
    return nil
end

-- Magenta outline wherever the marker is, so the user can see whether it follows the target.
local function drawMarker()
    local container = readMarker()
    local mk = container and markerTarget(container)
    local top = topLayer()
    if top == nil then return end
    local layer = top:GetChild(MARKER_LAYER[1], MARKER_LAYER[2])
    if mk == nil then
        if layer ~= nil then top:Delete(MARKER_LAYER[1], MARKER_LAYER[2]) end
        return
    end
    if layer == nil or layer.type ~= ui.ComponentType.LAYER then
        layer = ui.Layer.new(top, MARKER_LAYER[1], MARKER_LAYER[2])
        if layer == nil then return end
        layer:SetPos(0, 0)
        layer:SetSize(0, 0, 1, 1)
        inert(layer)
    end
    ---@cast layer ui.Layer
    local rect = layer:GetChild(0, 1)
    if rect == nil then
        rect = ui.Rectangle.new(layer, 0, 1)
        if rect == nil then return end
        ---@cast rect ui.Rectangle
        rect.fill = false
        rect.outlineThickness = 2
        rect.colour = Vector4.new(MAGENTA[1], MAGENTA[2], MAGENTA[3], MAGENTA[4])
        inert(rect)
    end
    rect:SetPos(round(mk.xyGlobal.x) - round(layer.xyGlobal.x), round(mk.xyGlobal.y) - round(layer.xyGlobal.y))
    rect:SetSize(round(mk.width), round(mk.height))
end

-- Cast/GCD state on bar 1: visibility changes of each slot's cooldown sweep, queued animation and
-- white flash (checked every frame), plus cooldown progress for slots 1-3 once per server tick.
local function cdComponent(part, n)
    local cid = id.Component["TOPLEVEL_V2_COMBAT_BAR__" .. part .. "_" .. n]
    return cid and ui.Interfaces:GetComponent(cid)
end

local function field(c, name)
    local ok, v = pcall(function() return c[name] end)
    if not ok or v == nil then return "-" end
    if type(v) == "number" then return tostring(math.floor(v * 100 + 0.5) / 100) end
    return tostring(v)
end

local function logCooldownVisibility()
    for n = 1, CD_SLOTS do
        for _, part in ipairs(CD_PARTS) do
            local c = cdComponent(part, n)
            local vis = c ~= nil and c.visibleGlobal == true
            local key = part .. n
            if cdVisible[key] ~= vis and (vis or cdVisible[key] ~= nil) then
                log("cd slot=" .. n .. " " .. part .. " vis=" .. tostring(vis) .. " logic=" .. show(logicTick)
                    .. " type=" .. show(c and c.type))
            end
            cdVisible[key] = vis
        end
    end
end

local function logCooldownProgress()
    for n = 1, CD_PROGRESS_SLOTS do
        local c = cdComponent("COOLDOWN", n)
        if c ~= nil and c.visibleGlobal == true then
            log("cd slot=" .. n .. " progress=" .. field(c, "progress") .. " cur=" .. field(c, "curValue")
                .. " init=" .. field(c, "initialValue") .. " end=" .. field(c, "endValue") .. " logic=" .. show(logicTick))
        end
    end
end

-- Ability name/icon from the cast struct; pcall because the param shapes are unverified in game.
local function abilityParam(structID, param)
    local ok, v = pcall(function()
        local st = config.Struct.FromID(structID)
        return st and st:GetParamValue(param)
    end)
    if ok then return v end
    return nil
end

-- Logged next to the cd lines so cast times can be compared with the GCD overlay.
local function logCast(e)
    if e.var == nil or e.var.id ~= CAST_VAR then return end
    local new = e.newValue
    log("cast var=" .. CAST_VAR .. " old=" .. show(e.oldValue) .. " new=" .. show(new)
        .. " name=" .. show(type(new) == "number" and abilityParam(new, config.Param.COMBATV2_ABILITY_NAME) or nil)
        .. " icon=" .. show(type(new) == "number" and abilityParam(new, config.Param.COMBATV2_ABILITY_ICON) or nil)
        .. " logic=" .. show(logicTick) .. " tick=" .. serverCount)
end

local handlers = {
    Logic = function(e) logicTick = e.logicTick end,
    ServerLogic = function()
        serverCount = serverCount + 1
        logWhere()
        logMarker()
        logCooldownVisibility()
        logCooldownProgress()
        if logicTick ~= nil and lastServerLogic ~= nil then
            local interval = logicTick - lastServerLogic
            minInterval = math.min(minInterval or interval, interval)
            maxInterval = math.max(maxInterval or interval, interval)
            if serverCount % 20 == 0 then log("tick n=" .. serverCount .. " interval=" .. interval) end
        end
        lastServerLogic = logicTick
    end,
    KeyDown = function(e)
        if e.isRepeat then return end
        if e.gameKey == GameKey.F10 then toggleWindow() return end
        log("key gameKey=" .. show(e.gameKey) .. " mods=" .. show(e.modifiers) .. " tick=" .. serverCount
            .. " slot=" .. matchSlot(e.gameKey, e.modifiers or 0))
    end,
    MiniMenuEntrySelected = function(e)
        local entry = e.entry or {}
        local comp = entry.componentData
        local npc = entry.npcData and entry.npcData.entity
        local verb = entry.verbText and entry.verbText:lower() or ""
        if npc ~= nil and verb:find("attack", 1, true) then lastNpcUid = npc.uid end
        log("menu type=" .. show(entry.actionEntryType) .. " verb=" .. show(entry.verbText)
            .. " subject=" .. show(entry.subjectText)
            .. " comp=" .. componentRef(comp and comp.component)
            .. " op=" .. show(comp and comp.opIndex)
            .. " npc=" .. show(npc and npc.uid)
            .. " obj=" .. show(comp and comp.objConfig and comp.objConfig.id))
    end,
    Draw = function() drawTarget(); drawMarker(); logCooldownVisibility() end,
    VarTransmit = logCast,
}

function Probe.IsRunning() return running end

---@return string[]
function Probe.Lines() return lines end

function Probe.Start()
    if running then return end
    running = true
    lines, unsaved = {}, 0
    logicTick, lastServerLogic, serverCount, minInterval, maxInterval = nil, nil, 0, nil, nil
    lastNpcUid, lastTargetLog, box, lastSquare, lastMarkerLog = nil, nil, nil, nil, nil
    lastChildLog = {}
    cdVisible = {}
    for name, ref in pairs(REFS) do Event[name].Subscribe(ref, handlers[name]) end
    log("started")
    logWhere()
end

function Probe.Stop()
    if not running then return end
    for name, ref in pairs(REFS) do Event[name].Unsubscribe(ref) end
    running = false
    local top = topLayer()
    if top ~= nil then
        if top:GetChild(BOX_LAYER[1], BOX_LAYER[2]) ~= nil then top:Delete(BOX_LAYER[1], BOX_LAYER[2]) end
        if top:GetChild(WINDOW[1], WINDOW[2]) ~= nil then top:Delete(WINDOW[1], WINDOW[2]) end
        if top:GetChild(MARKER_LAYER[1], MARKER_LAYER[2]) ~= nil then top:Delete(MARKER_LAYER[1], MARKER_LAYER[2]) end
    end
    box, boxLayer = nil, nil
    log("ticks n=" .. serverCount .. " interval min=" .. show(minInterval) .. " max=" .. show(maxInterval)
        .. " (logic ticks of 20 ms)")
    log("stopped")
    save()
end

return Probe
