---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch
local Mock = require("mock_api")
local T = {}

-- Fake Event table: handlers[eventName][refName] = fn
local handlers
local function eventType(name)
    return {
        Subscribe = function(ref, fn) handlers[name] = handlers[name] or {}; handlers[name][ref] = fn end,
        Unsubscribe = function(ref) if handlers[name] then handlers[name][ref] = nil end end,
    }
end
local function fire(name, payload)
    for _, fn in pairs(handlers[name] or {}) do fn(payload) end
end
local function count(name)
    local n = 0
    for _ in pairs(handlers[name] or {}) do n = n + 1 end
    return n
end

local function setup(bars, extras)
    Mock.install(bars or { Mock.fullBar() }, extras)
    handlers = {}
    Event = {}
    for _, n in ipairs({ "Logic", "ServerLogic", "KeyDown", "MiniMenuEntrySelected", "Draw", "VarTransmit" }) do Event[n] = eventType(n) end
    GameKey = { D = 50, F10 = 10, F11 = 11 }
    package.loaded["dev/target"] = nil
    package.loaded["dev/probe"] = nil
    package.loaded["game/actionbar"] = nil
    package.loaded["game/keylabel"] = nil
    return require("dev/probe")
end

local function hasLine(P, needle)
    for _, l in ipairs(P.Lines()) do if l:find(needle, 1, true) then return true end end
    return false
end

local function dump(P) return table.concat(P.Lines(), "\n") end

function T.test_start_stop_subscriptions()
    local P = setup()
    P.Start()
    assert(P.IsRunning() and count("KeyDown") == 1 and count("ServerLogic") == 1, "not subscribed")
    P.Stop()
    assert(not P.IsRunning() and count("KeyDown") == 0 and count("MiniMenuEntrySelected") == 0, "not unsubscribed")
end

function T.test_keydown_matches_slot()
    local bar = Mock.fullBar()
    bar[12] = Mock.slot("s-D", 14225, 1000, 988)
    local P = setup({ bar })
    P.Start()
    fire("KeyDown", { gameKey = 50, modifiers = 1, isRepeat = false })
    assert(hasLine(P, "slot=1:12 s-D"), dump(P))
end

function T.test_keydown_unmatched_and_repeat()
    local P = setup()
    P.Start()
    fire("KeyDown", { gameKey = 50, modifiers = 0, isRepeat = false })
    assert(hasLine(P, "slot=none"), dump(P))
    local before = #P.Lines()
    fire("KeyDown", { gameKey = 50, modifiers = 0, isRepeat = true })
    assert(#P.Lines() == before, "repeat was logged")
end

function T.test_server_tick_intervals()
    local P = setup()
    P.Start()
    for tick = 0, 60 do
        fire("Logic", { logicTick = tick })
        if tick % 30 == 0 then fire("ServerLogic", {}) end
    end
    P.Stop()
    assert(hasLine(P, "interval min=30 max=30"), dump(P))
end

function T.test_menu_without_data()
    local P = setup()
    P.Start()
    fire("MiniMenuEntrySelected", { entry = { verbText = "Attack" } })
    assert(hasLine(P, "verb=Attack") and hasLine(P, "comp=- op=- npc=- obj=-"), dump(P))
end

function T.test_menu_with_data()
    local P = setup()
    P.Start()
    fire("MiniMenuEntrySelected", { entry = { actionEntryType = 3, verbText = "Attack", subjectText = "Training dummy",
        npcData = { entity = { uid = 77 } }, componentData = { opIndex = 1, objConfig = { id = 23541 },
        component = { interfaceID = 1473, staticID = 5, categoryID = 0, dynamicID = 3 } } } })
    assert(hasLine(P, "comp=1473:5:0:3 op=1 npc=77 obj=23541"), dump(P))
end

function T.test_ring_buffer_cap_and_save()
    local P = setup()
    P.Start()
    for _ = 1, 250 do fire("KeyDown", { gameKey = 1, modifiers = 0, isRepeat = false }) end
    assert(#P.Lines() == 200, "lines " .. #P.Lines())
    P.Stop()
    assert(type(Mock.db["probe_report"]) == "string" and Mock.db["probe_report"]:find("stopped", 1, true), "not saved on stop")
end

-- Target box + smoke window ---------------------------------------------------

local function dummies()
    return { Mock.npc(1, "Training dummy", 5, 0), Mock.npc(2, "Training dummy", 0, 5,
                 { minimum = { x = 1, y = 0, z = 2 }, maximum = { x = 3, y = 5, z = 4 } }),
             Mock.npc(3, "Training dummy", -5, 0), Mock.npc(9, "Goblin", 1, 1) }
end

local function countLines(P, needle)
    local n = 0
    for _, l in ipairs(P.Lines()) do if l:find(needle, 1, true) then n = n + 1 end end
    return n
end

function T.test_no_panel()
    local P = setup()
    P.Start()
    for _ = 1, 3 do fire("Draw", { timeDeltaSecs = 0.016 }) end
    assert(countLines(P, "target none") == 1, dump(P))
end

function T.test_picks_and_logs_target()
    local P = setup(nil, { target = { panelName = "Training dummy", npcs = dummies(),
        player = { position = { x = 0, y = 0, z = 0 }, facing = 90 } } })
    P.Start()
    fire("MiniMenuEntrySelected", { entry = { verbText = "Attack", npcData = { entity = { uid = 2 } } } })
    fire("Draw", { timeDeltaSecs = 0.016 })
    fire("Draw", { timeDeltaSecs = 0.016 })
    assert(countLines(P, "picked=2 facingPick=1 of 3") == 1, dump(P))
end

function T.test_box_bounds()
    local P = setup(nil, { target = { panelName = "Training dummy", npcs = dummies(),
        player = { position = { x = 0, y = 0, z = 0 }, facing = 0 } } })
    P.Start()
    fire("MiniMenuEntrySelected", { entry = { npcData = { entity = { uid = 2 } } } })
    fire("Draw", { timeDeltaSecs = 0.016 })
    local layer = Mock.top:GetChild(0, 4001)
    local box = Mock.childrenOfType(layer, "RECTANGLE")[1]
    assert(box and box.pos.x == 10 and box.pos.y == 20, "pos " .. tostring(box and box.pos and box.pos.x))
    assert(box.sizeArgs[1] == 20 and box.sizeArgs[2] == 20, "size")
    assert(box.clickthrough == true and box.enabled == false, "box not inert")
    fire("Draw", { timeDeltaSecs = 0.016 })
    assert(#Mock.childrenOfType(layer, "RECTANGLE") == 1, "box recreated per frame")
end

function T.test_smoke_window_button_logs()
    local P = setup()
    P.Start()
    fire("KeyDown", { gameKey = 10, modifiers = 0, isRepeat = false })
    local win = Mock.top:GetChild(0, 4002)
    assert(win and win.type == "GROUPBOX", "window should be a styled GroupBox")
    assert(win.stylesheetID == 101, "window stylesheet missing (invisible without it)")
    local button = Mock.childrenOfType(win, "BUTTON")[1]
    assert(button.stylesheetID == 102, "button stylesheet missing")
    button.hooks.ONBUTTONPRESSED(button)
    assert(countLines(P, "window button pressed") == 1, dump(P))
    fire("KeyDown", { gameKey = 10, modifiers = 0, isRepeat = false })
    assert(Mock.top:GetChild(0, 4002) == nil, "window not closed")
end

local function targetSetup(extra)
    local tgt = { panelName = "Training dummy", npcs = dummies(), player = { position = { x = 0, y = 0, z = 0 }, facing = 0 } }
    for k, v in pairs(extra or {}) do tgt[k] = v end
    local P = setup(nil, { target = tgt })
    P.Start()
    return P, tgt
end

function T.test_turning_does_not_flood_log()
    local P, tgt = targetSetup()
    fire("MiniMenuEntrySelected", { entry = { verbText = "Attack", npcData = { entity = { uid = 2 } } } })
    for deg = 0, 30 do tgt.player.facing = deg; fire("Draw", { timeDeltaSecs = 0.016 }) end -- same picks throughout
    assert(countLines(P, "picked=") == 1, dump(P))
end

function T.test_logs_facing_pick_separately()
    local P, tgt = targetSetup()
    tgt.player.facing = 90
    fire("MiniMenuEntrySelected", { entry = { verbText = "Attack", npcData = { entity = { uid = 2 } } } })
    fire("Draw", { timeDeltaSecs = 0.016 })
    assert(hasLine(P, "picked=2 facingPick=1 of 3"), dump(P))
end

function T.test_examine_does_not_set_last_target()
    local P, tgt = targetSetup()
    tgt.player.facing = 90
    fire("MiniMenuEntrySelected", { entry = { verbText = "Examine", npcData = { entity = { uid = 2 } } } })
    fire("Draw", { timeDeltaSecs = 0.016 })
    assert(hasLine(P, "picked=1 facingPick=1"), dump(P))
end

function T.test_hidden_panel_means_no_target()
    local P = targetSetup({ panelVisible = false })
    fire("Draw", { timeDeltaSecs = 0.016 })
    assert(countLines(P, "target none") == 1, dump(P))
end

function T.test_box_survives_interface_reload()
    local P = targetSetup()
    fire("MiniMenuEntrySelected", { entry = { verbText = "Attack", npcData = { entity = { uid = 2 } } } })
    fire("Draw", { timeDeltaSecs = 0.016 })
    Mock.top:DeleteAll() -- top-level interface reloaded: old layer and box are gone
    fire("Draw", { timeDeltaSecs = 0.016 })
    local layer = Mock.top:GetChild(0, 4001)
    assert(layer and #Mock.childrenOfType(layer, "RECTANGLE") == 1, "box not recreated after reload")
end

function T.test_no_player_entity()
    local P = targetSetup({ noPlayer = true })
    fire("Draw", { timeDeltaSecs = 0.016 }) -- must not error
    assert(P.IsRunning())
end

function T.test_logs_location_on_start_and_square_change()
    local player = { position = { x = 0, y = 0, z = 0 }, facing = 0,
                     coordGrid = { x = 3295, z = 10131, level = 0, mapSquareX = 51, mapSquareZ = 158 } }
    local P = setup(nil, { world = { region = false, bounds = { x = 0, y = 0, width = 100, height = 200 } },
                           target = { player = player } })
    P.Start()
    assert(hasLine(P, "where region=false bounds=0,0,100,200 tile=3295,10131,0 square=51,158"), dump(P))
    fire("ServerLogic", {})
    assert(countLines(P, "where ") == 1, "logged again without moving")
    player.coordGrid = { x = 3360, z = 10131, level = 0, mapSquareX = 52, mapSquareZ = 158 }
    fire("ServerLogic", {})
    assert(countLines(P, "where ") == 2, dump(P))
end

-- Targeting marker (interface 1488 TOPLEVEL_V2_TARGETING__TARGET) -------------------------

local function container(children)
    local c = { type = "LAYER", xyGlobal = { x = 0, y = 0 }, width = 2560, height = 1369, visibleGlobal = true }
    function c:IterateStaticComponents(cb) for _, ch in ipairs(children.static or {}) do if cb(ch, true) then return end end end
    function c:IterateDynamicComponents(cb) for _, ch in ipairs(children.dynamic or {}) do if cb(ch, true) then return end end end
    return c
end

local function child(staticID, dyn, x, y, w, h, vis)
    return { type = "SPRITE", staticID = staticID, dynamicID = dyn, xyGlobal = { x = x, y = y }, width = w, height = h,
             visibleGlobal = vis ~= false }
end

function T.test_marker_logged_and_boxed()
    local reticle = child(-1, 0, 1400.4, 450.6, 80, 110)
    local mk = container({ static = { child(5, -1, 0, 0, 2560, 1369) }, dynamic = { child(-1, 1, 10, 10, 20, 20, false), reticle } })
    local P = setup(nil, { marker = mk })
    P.Start()
    fire("ServerLogic", {})
    assert(hasLine(P, "marker child d0 SPRITE at 1400,451 size 80x110 vis=true"), dump(P))
    assert(hasLine(P, "marker child s5 SPRITE at 0,0 size 2560x1369 vis=true"), dump(P))
    fire("ServerLogic", {})
    assert(countLines(P, "marker child d0") == 1, "logged again without moving")
    fire("Draw", { timeDeltaSecs = 0.016 })
    local layer = Mock.top:GetChild(0, 4003)
    local box = layer and Mock.childrenOfType(layer, "RECTANGLE")[1]
    assert(box and box.pos.x == 1400 and box.pos.y == 451, "box should follow the small visible child")
    assert(box.sizeArgs[1] == 80 and box.sizeArgs[2] == 110, "marker box size")
    assert(box.clickthrough == true and box.enabled == false, "marker box not inert")
    reticle.xyGlobal = { x = 1600, y = 450 }
    fire("ServerLogic", {})
    assert(countLines(P, "marker child d0") == 2, dump(P))
end

function T.test_marker_missing()
    local P = setup()
    P.Start()
    fire("ServerLogic", {})
    fire("ServerLogic", {})
    fire("Draw", { timeDeltaSecs = 0.016 })
    assert(countLines(P, "marker none") == 1, dump(P))
end

-- Cooldown / GCD probe (bar 1 COOLDOWN_n, QUEUE_ANIM_n, WHITE_FLASH_RECT_n) -------------------

function T.test_cooldown_visibility_and_progress_logged()
    local bar = Mock.fullBar()
    local cd = { type = "RADIAL", visibleGlobal = false, progress = 0, curValue = 0, initialValue = 0, endValue = 0 }
    bar[2].cooldown = cd
    bar[2].queue = { type = "MODEL", visibleGlobal = false }
    bar[2].flash = { type = "RECTANGLE", visibleGlobal = false }
    local P = setup({ bar })
    P.Start()
    fire("Logic", { logicTick = 100 })
    fire("ServerLogic", {})
    cd.visibleGlobal, cd.progress, cd.curValue, cd.initialValue, cd.endValue = true, 0.25, 25, 0, 100
    fire("Logic", { logicTick = 130 })
    fire("ServerLogic", {})
    assert(hasLine(P, "cd slot=2 COOLDOWN vis=true logic=130"), dump(P))
    assert(hasLine(P, "cd slot=2 progress=0.25 cur=25 init=0 end=100 logic=130"), dump(P))
    bar[2].queue.visibleGlobal = true
    fire("Draw", { timeDeltaSecs = 0.016 })
    assert(hasLine(P, "cd slot=2 QUEUE_ANIM vis=true"), dump(P))
    fire("Draw", { timeDeltaSecs = 0.016 })
    assert(countLines(P, "cd slot=2 QUEUE_ANIM vis=true") == 1, "visibility logged only on change")
end

-- Cast probe: VarClient 4098 COMBATV2_JUST_USED_ABILITY holds the struct ID of the ability just used.

local function castSetup()
    local P = setup()
    local NAME, ICON = { id = 2794 }, { id = 2802 }
    config.Param = { COMBATV2_ABILITY_NAME = NAME, COMBATV2_ABILITY_ICON = ICON }
    config.Struct = { FromID = function(sid)
        if sid ~= 777 then return nil end
        return { GetParamValue = function(_, p)
            if p == NAME then return "Surge" end
            if p == ICON then return 14225 end
        end }
    end }
    return P
end

function T.test_cast_var_logged_with_name_icon_and_tick()
    local P = castSetup()
    P.Start()
    fire("Logic", { logicTick = 300 })
    fire("ServerLogic", {})
    fire("VarTransmit", { var = { id = 4098 }, oldValue = -1, newValue = 777 })
    assert(hasLine(P, "cast var=4098 old=-1 new=777 name=Surge icon=14225 logic=300 tick=1"), dump(P))
end

function T.test_cast_var_unknown_struct_and_other_vars()
    local P = castSetup()
    P.Start()
    fire("VarTransmit", { var = { id = 4098 }, oldValue = 777, newValue = -1 })
    assert(hasLine(P, "cast var=4098 old=777 new=-1 name=- icon=-"), dump(P))
    local before = #P.Lines()
    fire("VarTransmit", { var = { id = 1234 }, oldValue = 1, newValue = 2 })
    assert(#P.Lines() == before, "other vars must not be logged")
    P.Stop()
    assert(count("VarTransmit") == 0, "not unsubscribed")
end

return T
