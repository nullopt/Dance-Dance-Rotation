---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch, missing-fields
local Mock = require("mock_api")
local Fake = require("fake_prettyui")
local T = {}

local CODE = "DDR1;id=v1;title=Vorkath|g:a10@grico|t3:a11@snipe"

local handlers, skeletons, barSlots
local function setup(stored)
    Mock.install({}, {})
    Fake.install()
    GameKey = { TAB = 80, SHIFT = 81, A = 48 }
    for k, v in pairs(stored or {}) do Mock.db[k] = v end
    handlers = {}
    Event = {}
    for _, n in ipairs({ "ContentLayerReady", "SettingsLayerReady", "Logic", "VarTransmit", "InventoryUpdated" }) do
        Event[n] = {
            Subscribe = function(ref, fn) handlers[n] = handlers[n] or {}; handlers[n][ref] = fn end,
            Unsubscribe = function(ref) if handlers[n] then handlers[n][ref] = nil end end,
        }
    end
    -- Bars: slot A holds icon 10 (grico); snipe (11) is missing.
    barSlots = { { index = 1, key = "A", spriteID = 10, visible = true, x = 0, y = 0, w = 30, h = 30 } }
    package.loaded["game/actionbar"] = { ReadBars = function() return { { index = 1, slots = barSlots } } end }
    package.loaded["game/backpack"] = { ReadSlots = function() return {} end }
    for _, m in ipairs({ "view/window", "view/settingspage", "view/uilog", "game/watch", "rotation/library", "store/settings", "store/results", "rotation/code", "rotation/normalize", "rotation/builtin",
                         "run/locator", "game/keylabel" }) do
        package.loaded[m] = nil
    end
    -- Stub skeleton: records tracked widgets, measures and draws (view/skeleton has its own tests).
    skeletons = {}
    package.loaded["view/skeleton"] = { new = function()
        local sk = { tracked = {}, measures = {}, draws = {} }
        function sk:Track(widget, group) self.tracked[#self.tracked + 1] = { widget = widget, group = group }; return widget end
        function sk:Measure(layer, group) self.measures[#self.measures + 1] = { layer = layer, group = group }; return 1 end
        function sk:Draw(layer) self.draws[#self.draws + 1] = layer; return 1 end
        skeletons[#skeletons + 1] = sk
        return sk
    end }
    require("store/settings").Load()
    require("rotation/library").Load()
    local W = require("view/window")
    local calls = { arms = {}, disarms = 0 }
    W.Init({
        arm = function(raw, opts) calls.arms[#calls.arms + 1] = { raw = raw, opts = opts }; return true, "armed" end,
        disarm = function() calls.disarms = calls.disarms + 1 end,
    })
    return W, calls
end

local function fire(name, payload) for _, fn in pairs(handlers[name] or {}) do fn(payload) end end
local function open() fire("ContentLayerReady", { component = { width = 229, height = 243 } }); return Fake.views[#Fake.views] end
local function rotations(view) return view.tabs:GetPage(1) end
local function results(view) return view.tabs:GetPage(2) end
local function ids(list)
    local out = {}
    for _, e in ipairs(list.entries) do out[#out + 1] = e.id end
    return table.concat(out, ",")
end
-- Rotations page: the status line is its last text label. Results page: title, then summary.
local function status(page) return page.labels[#page.labels].content end
local function summary(page) return page.labels[2] end
local function title(page) return page.labels[1] end

function T.test_builds_rotations_page()
    setup({ rotations = CODE })
    local view = open()
    local page = rotations(view)
    assert(ids(page.list) == "test-combo,test-basic,test-rapid,v1", ids(page.list))
    assert(page.list.entries[1].selected == true, "selected entry marked")
    assert(page.buttons.Import and page.buttons.Start and page.buttons.Stop and page.buttons.Delete, "buttons")
    assert(page.field.options.maxLength == 8000, "paste length")
    assert(view.tabs.active == 1, "Rotations tab first")
end

-- Resizing the Plugins window clears the layer and fires ContentLayerReady on every step; rebuilding the
-- whole PrettyUI page each time froze the client. Only the last layer is built, once resizing is quiet.
function T.test_resize_rebuilds_once_when_quiet()
    setup()
    fire("Logic", { logicTick = 100 })
    fire("ContentLayerReady", { component = { width = 229, height = 243 } })
    assert(#Fake.views == 1, "first open builds at once")
    fire("Logic", { logicTick = 102 })
    fire("ContentLayerReady", { component = { width = 300, height = 243 } })
    fire("Logic", { logicTick = 105 })
    fire("ContentLayerReady", { component = { width = 400, height = 500 } })
    fire("Logic", { logicTick = 114 })
    assert(#Fake.views == 1, "no rebuild while resizing: " .. #Fake.views)
    fire("Logic", { logicTick = 115 })
    assert(#Fake.views == 2 and Fake.views[2].parent.width == 400, "one rebuild with the last layer")
    assert(Fake.views[1].destroyed, "old view destroyed")
    fire("Logic", { logicTick = 200 })
    assert(#Fake.views == 2, "built only once")
end

local function layer(width, height)
    local l = { width = width, height = height, cleared = 0 }
    function l:DeleteAll() self.cleared = self.cleared + 1 end
    return l
end

function T.test_built_page_is_measured_on_next_logic()
    setup()
    fire("Logic", { logicTick = 100 })
    local first = layer(229, 243)
    fire("ContentLayerReady", { component = first })
    local sk = skeletons[1]
    assert(#sk.tracked >= 10, "tabs and page widgets tracked: " .. #sk.tracked)
    assert(#sk.measures == 0, "measured after layout, not during the build")
    fire("Logic", { logicTick = 101 })
    assert(#sk.measures == 1 and sk.measures[1].layer == first and sk.measures[1].group == 1, "measured with the active tab")
    fire("Logic", { logicTick = 102 })
    assert(#sk.measures == 1, "measured once")
end

function T.test_resize_draws_placeholders_then_clears_them()
    setup()
    fire("Logic", { logicTick = 100 })
    fire("ContentLayerReady", { component = layer(229, 243) })
    fire("Logic", { logicTick = 101 })
    local sk = skeletons[1]
    local step = layer(400, 500)
    fire("ContentLayerReady", { component = step })
    assert(#sk.draws == 1 and sk.draws[1] == step, "placeholders drawn on the resize step")
    fire("Logic", { logicTick = 111 })
    assert(step.cleared == 1, "placeholders cleared before the real build")
    assert(#Fake.views == 2, "rebuilt once")
end

function T.test_switching_tab_remeasures()
    setup()
    fire("Logic", { logicTick = 100 })
    fire("ContentLayerReady", { component = layer(229, 243) })
    fire("Logic", { logicTick = 101 })
    local view = Fake.views[1]
    view.tabs.active = 2
    view.tabs.options.onChange(view.tabs, 2)
    fire("Logic", { logicTick = 102 })
    local sk = skeletons[1]
    assert(#sk.measures == 2 and sk.measures[2].group == 2, "measured again for the Results tab")
end

function T.test_settings_resize_rebuilds_once_when_quiet()
    setup()
    fire("Logic", { logicTick = 100 })
    fire("SettingsLayerReady", { component = { width = 572, height = 300 } })
    fire("Logic", { logicTick = 101 })
    fire("SettingsLayerReady", { component = { width = 600, height = 300 } })
    assert(#Fake.views == 1, "no rebuild while resizing")
    fire("Logic", { logicTick = 111 })
    assert(#Fake.views == 2 and Fake.views[2].parent.width == 600, "rebuilt once with the last layer")
end

-- The ribbon view must not scroll: its padding plus the tabs fit the layer exactly (the tab pages scroll).
function T.test_tabs_fit_the_view_without_outer_scrollbar()
    setup()
    local view = open() -- layer 229x243
    local layout = view.options.layout
    local tabsHeight = view.tabs.options.height
    assert(layout and layout.startY and layout.paddingBottom, "view padding set explicitly")
    assert(layout.startY + tabsHeight + layout.paddingBottom == 243,
        "padding + tabs = layer height: " .. tostring(layout.startY + tabsHeight + layout.paddingBottom))
end

function T.test_list_and_requirements_share_leftover_height()
    setup()
    local page = rotations(open())
    -- Fake page: 400 visible, 250 laid out, so 150 spare split 1:1.
    assert(page.list.height == 76 + 75, "list grows by half: " .. tostring(page.list.height))
    assert(page.list.widthAnchor == 1.0, "list keeps filling the width")
    assert(page.tables[1].height == 96 + 75, "table grows by half: " .. tostring(page.tables[1].height))
    assert(page.relaidOut, "page re-laid out so the rows below move down")
end

function T.test_results_table_fills_leftover_height()
    setup()
    local page = results(open())
    -- Fake page: 400 visible, 250 laid out; the results table is the only block that grows.
    assert(page.tables[1].height == 120 + 150, "results table grows by all the spare: " .. tostring(page.tables[1].height))
    assert(page.relaidOut, "results page re-laid out")
end

function T.test_import_good_code()
    setup()
    local page = rotations(open())
    page.field.text = "  " .. CODE .. "\n"
    page.buttons.Import.action()
    assert(ids(page.list) == "test-combo,test-basic,test-rapid,v1", ids(page.list))
    assert(status(page) == "Imported Vorkath · 2 steps", status(page))
    assert(page.field.text == "", "field cleared")
    assert(require("rotation/library").Selected() == "v1", "imported rotation selected")
    local req = page.tables[1].rows
    assert(req[1].ok == true and req[1].name == "grico" and req[1].where == "bar 1 · A", "grico found")
    assert(req[2].ok == false and req[2].where == "not on any bar", "snipe missing")
end

-- The game font has no check glyphs: the mark column draws a game sprite (tick as in UnifiedLogs, a cross for
-- missing), clickthrough, centred in the cell.
function T.test_requirement_marks_are_sprites()
    setup({ rotations = CODE, ui_state = { selected = "v1" } })
    local page = rotations(open())
    local col = page.tables[1].options.columns[1]
    assert(col.key == "ok" and type(col.render) == "function", "mark column renders")
    local function draw(ok)
        local cell = Mock.collection("LAYER", 0, 0)
        col.render(cell, { ok = ok }, 20, 20, 1)
        local sprites = Mock.childrenOfType(cell, "SPRITE")
        assert(#sprites == 1, "one sprite")
        return sprites[1]
    end
    local tick, cross = draw(true), draw(false)
    assert(tick.spriteID == 26606 and cross.spriteID == 25889, "tick / cross: " .. tostring(tick.spriteID) .. " " .. tostring(cross.spriteID))
    assert(tick.clickthrough == true and tick.pos.x == 2 and tick.pos.y == 2, "clickthrough, centred 16 px")
end

function T.test_import_bad_code_shows_message()
    setup()
    local page = rotations(open())
    page.field.text = "hello"
    page.buttons.Import.action()
    assert(status(page) == "not a DDR1 code", status(page))
    assert(page.field.text == "hello", "kept for fixing")
    assert(Mock.db.rotations == nil, "nothing saved")
end

function T.test_start_arms_with_settings()
    local _, calls = setup({ rotations = CODE, ui_state = { selected = "v1" }, settings = { style = "shrink" } })
    local page = rotations(open())
    page.buttons.Start.action()
    assert(#calls.arms == 1 and calls.arms[1].raw.id == "v1", "armed v1")
    assert(calls.arms[1].opts.style == "shrink" and calls.arms[1].opts.targetKey.key == "TAB", "settings")
    assert(status(page):find("Armed Vorkath", 1, true), status(page))
    page.buttons.Stop.action()
    assert(calls.disarms == 1 and status(page) == "Stopped", status(page))
end

function T.test_start_reports_build_error()
    local _, calls = setup()
    local page = rotations(open())
    page.buttons.Start.action() -- test-combo needs keys S, W, ... that are not on the bars
    assert(#calls.arms == 0, "not armed")
    assert(status(page):find("combo rotation needs keys", 1, true), status(page))
end

function T.test_select_updates_requirements()
    setup({ rotations = CODE })
    local page = rotations(open())
    page.list.options.onChange(page.list, "v1", true)
    assert(require("rotation/library").Selected() == "v1", "selected")
    assert(page.tables[1].rows[1].name == "grico", "requirements for v1")
    page.list.options.onChange(page.list, "v1", false) -- deselect events are ignored
    assert(require("rotation/library").Selected() == "v1", "still v1")
end

function T.test_delete_builtin_refused()
    setup({ rotations = CODE, ui_state = { selected = "v1" } })
    local page = rotations(open())
    page.buttons.Delete.action()
    assert(ids(page.list) == "test-combo,test-basic,test-rapid", ids(page.list))
    assert(status(page) == "Deleted Vorkath", status(page))
    page.buttons.Delete.action()
    assert(status(page) == "Built-in rotations can't be deleted", status(page))
end

function T.test_unseen_result_opens_results_tab()
    local W = setup()
    local view = open()
    assert(summary(results(view)).content:find("No runs yet", 1, true), "empty state")
    local result = { rotationID = "v1", title = "Vorkath", points = 8400, accuracy = 96, grade = "S", bestCombo = 12,
                     rows = { { name = "grico", perfect = 2, good = 0, miss = 0, notOnBar = 0 },
                              { name = "ballista", perfect = 0, good = 0, miss = 1, notOnBar = 1 } } }
    require("store/results").Save(result)
    W.ShowResult(result)
    assert(summary(results(view)).content == "S · 96.0% accuracy · best combo 12 · 8,400 pts", summary(results(view)).content)
    assert(results(view).tables[1].rows[2].name == "ballista (not on bar)", "row name")
    view = open()
    assert(view.tabs.active == 2, "opens on Results once")
    assert(title(results(view)).content == "Vorkath", "title")
    view = open()
    assert(view.tabs.active == 1, "then Rotations again")
end

function T.test_settings_change_saves()
    setup()
    fire("SettingsLayerReady", { component = { width = 572, height = 300 } })
    local view = Fake.views[#Fake.views]
    assert(#view.radios == 7, "seven radio rows")
    local look
    for _, r in ipairs(view.radios) do if r.options.selectedValue == 6 then look = r end end
    assert(look, "look-ahead row selects 6")
    look.options.onChange(nil, 9)
    assert(Mock.db.settings.lookAhead == 9, "saved")
    view.keybind.options.onChange(nil, { 81, 48 })
    assert(Mock.db.settings.targetKeys == "81,48", "key saved")
end

function T.test_layer_resent_destroys_old_view()
    local W = setup()
    local first = open()
    local second = open()
    assert(first.destroyed and not second.destroyed, "old view destroyed")
    W.Shutdown()
    assert(second.destroyed and handlers.ContentLayerReady["ddr-window-content"] == nil, "shutdown cleans up")
end

function T.test_widget_errors_do_not_escape()
    local W = setup()
    local view = open()
    local label = results(view).labels[2]
    label.content = nil
    setmetatable(label, { __newindex = function() error("component gone") end })
    W.ShowResult({ title = "x", points = 1, accuracy = 1, grade = "D", bestCombo = 0, rows = {} })
end

function T.test_rejected_keybind_reverts_field()
    setup()
    fire("SettingsLayerReady", { component = { width = 572, height = 300 } })
    local view = Fake.views[#Fake.views]
    assert(view.keybind.options.defaultValue[1] == 80, "clear button falls back to Tab")
    view.keybind.options.onChange(nil, {})
    assert(view.keybind.value[1] == 80, "field shows the key still in use")
end

function T.test_requirements_columns_fit()
    setup()
    local page = rotations(open())
    local t = page.tables[1].options
    local sum = 0
    for _, c in ipairs(t.columns) do sum = sum + c.width end
    assert(sum <= t.width, "columns " .. sum .. " wider than table " .. t.width)
end

function T.test_button_errors_do_not_escape()
    setup()
    package.loaded["view/window"] = nil
    local W = require("view/window")
    W.Init({ arm = function() error("boom") end, disarm = function() error("boom") end })
    local page = rotations(open())
    page.buttons.Start.action()
    page.buttons.Stop.action()
end

function T.test_actions_logged_to_ui_report()
    setup({ rotations = CODE, ui_state = { selected = "v1" } })
    local page = rotations(open())
    assert(status(page) == "Ready: pick a rotation and press Start (War's Retreat only)", status(page))
    page.buttons.Start.action()
    local r = Mock.db.ui_report or ""
    assert(r:find("content built", 1, true), "build logged: " .. r)
    assert(r:find("press Start", 1, true) and r:find("status Armed Vorkath", 1, true), "press + status logged: " .. r)
end

function T.test_results_columns_and_avg_ms()
    local W = setup()
    local view = open()
    local result = { rotationID = "v1", title = "V", points = 2700, accuracy = 92, grade = "S", bestCombo = 7,
                     rows = { { name = "Snipe", perfect = 1, great = 2, good = 0, early = 1, miss = 0, notOnBar = 0,
                                avgMs = 312 },
                              { name = "Galeshot", perfect = 0, great = 0, good = 0, early = 0, miss = 1,
                                notOnBar = 0 } } }
    require("store/results").Save(result)
    W.ShowResult(result)
    local tbl = results(view).tables[1]
    local keys = {}
    for i, c in ipairs(tbl.options.columns) do keys[i] = c.key end
    assert(table.concat(keys, ",") == "name,perfect,great,good,early,miss,avg", table.concat(keys, ","))
    assert(tbl.rows[1].avg == "312" and tbl.rows[2].avg == "–", "avg ms cell")
    assert(tbl.rows[1].great == 2 and tbl.rows[1].early == 1, "label counts")
    assert(summary(results(view)).content == "S · 92.0% accuracy · best combo 7 · 2,700 pts",
        summary(results(view)).content)
end

function T.test_results_columns_fit()
    setup()
    local t = results(open()).tables[1].options
    local sum = 0
    for _, c in ipairs(t.columns) do sum = sum + c.width end
    assert(sum <= t.width, "columns " .. sum .. " wider than table " .. t.width)
end

-- PrettyUI `inline` joins the PREVIOUS row: each setting's label starts its own row and its control joins it.
-- No page title (the client's settings window already shows "Dance Dance Rotation settings").
function T.test_settings_one_row_per_setting()
    setup()
    fire("SettingsLayerReady", { component = { width = 572, height = 300 } })
    local view = Fake.views[#Fake.views]
    local seq = {}
    for _, c in ipairs(view.calls) do
        local opts = c.method == "AddText" and c.args[1] or c.args[#c.args]
        local inline = type(opts) == "table" and opts.inline == true
        seq[#seq + 1] = c.method .. (inline and "+" or "")
    end
    local want = {}
    for _ = 1, 7 do want[#want + 1] = "AddText"; want[#want + 1] = "AddRadioButton+" end
    want[#want + 1] = "AddText"; want[#want + 1] = "AddKeybindField+"; want[#want + 1] = "AddText"
    assert(table.concat(seq, ",") == table.concat(want, ","), table.concat(seq, ","))
end

-- Labels share one width so the choices line up in a column; the key box is short, not the full row.
function T.test_settings_labels_align()
    setup()
    fire("SettingsLayerReady", { component = { width = 572, height = 300 } })
    local view = Fake.views[#Fake.views]
    local widths = {}
    for _, c in ipairs(view.calls) do
        if c.method == "AddText" and type(c.args[1]) == "table" then widths[#widths + 1] = c.args[1].width end
        if c.method == "AddKeybindField" then assert(c.args[1].width == 160, "key box width") end
    end
    assert(#widths == 8, "8 labelled rows: " .. #widths)
    for _, w in ipairs(widths) do assert(w == 150, "label width " .. tostring(w)) end
end

-- Live requirements (verified on Beta 2026-12-04): a slot change fires VarTransmit for ACTIONBAR<n>_INT<m> /
-- ACTIONBAR<n>_OBJ<m>, a bar swap for COMBATV2_ACTIONBAR_CURRENT_BAR_BASE_VAR_<n>, a backpack change
-- InventoryUpdated for inventory 93. The table refreshes two logic ticks later (the bar redraws first).
local function liveSetup()
    setup({ rotations = CODE, ui_state = { selected = "v1" } })
    local page = rotations(open())
    fire("Logic", { logicTick = 100 })
    assert(page.tables[1].rows[2].ok == false, "snipe missing at first")
    barSlots[2] = { index = 2, key = "S", spriteID = 11, visible = true, x = 36, y = 0, w = 30, h = 30 }
    return page
end

local function snipeOk(page) return page.tables[1].rows[2].ok end

function T.test_requirements_follow_bar_slot_change()
    local page = liveSetup()
    fire("VarTransmit", { var = { id = 8788, configName = "ACTIONBAR13_INT2" } })
    fire("Logic", { logicTick = 101 })
    assert(snipeOk(page) == false, "waits for the bar to redraw")
    fire("Logic", { logicTick = 102 })
    assert(snipeOk(page) == true, "refreshed two ticks after the change")
end

function T.test_requirements_follow_bar_item_and_swap()
    local page = liveSetup()
    fire("VarTransmit", { var = { id = 8830, configName = "ACTIONBAR13_OBJ2" } })
    fire("Logic", { logicTick = 102 })
    assert(snipeOk(page) == true, "item slot var")
    barSlots[2] = nil
    fire("VarTransmit", { var = { id = 10160, configName = "COMBATV2_ACTIONBAR_CURRENT_BAR_BASE_VAR_1" } })
    fire("Logic", { logicTick = 104 })
    assert(snipeOk(page) == false, "bar swap")
end

function T.test_requirements_follow_backpack()
    local page = liveSetup()
    fire("InventoryUpdated", { inv = { id = 773 } })
    fire("Logic", { logicTick = 102 })
    assert(snipeOk(page) == false, "loot pile ignored")
    fire("InventoryUpdated", { inv = { id = 93 } })
    fire("Logic", { logicTick = 104 })
    assert(snipeOk(page) == true, "backpack change refreshes")
end

function T.test_unrelated_var_ignored()
    local page = liveSetup()
    fire("VarTransmit", { var = { id = 11489, configName = "CLOCK_TIME_DATE_MINUTES" } })
    fire("VarTransmit", { var = { id = 4098, configName = "COMBATV2_JUST_USED_ABILITY" } })
    fire("VarTransmit", { var = nil })
    fire("Logic", { logicTick = 102 })
    assert(snipeOk(page) == false, "no refresh")
end

function T.test_live_listeners_removed_on_shutdown()
    local W = setup()
    W.Shutdown()
    assert(next(handlers.VarTransmit or {}) == nil and next(handlers.InventoryUpdated or {}) == nil, "unsubscribed")
end

return T
