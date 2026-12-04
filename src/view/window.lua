-- The plugin's pages (P4), built with PrettyUI:
--   ribbon page (client Plugins window): tabs Rotations (list, paste + Import, requirements, Start/Stop/Delete,
--   status) and Results (last run);
--   settings page (client settings cog): filled by view/settingspage.
-- A page is built once per layer event (the client re-sends the layer when it reopens it) and then updated in
-- place; every later update runs in pcall because the layer may already belong to another page. While the
-- window is being resized, view/skeleton draws placeholder blocks and the page is built once resizing stops.
-- The requirements table follows bar and backpack changes (game/watch). Everything is logged by view/uilog.
local ActionBar = require("game/actionbar")
local Backpack = require("game/backpack")
local Rotation = require("rotation/normalize")
local Library = require("rotation/library")
local Locator = require("run/locator")
local Results = require("store/results")
local Score = require("run/score")
local Settings = require("store/settings")
local SettingsPage = require("view/settingspage")
local Skeleton = require("view/skeleton")
local UiLog = require("view/uilog")
local Watch = require("game/watch")

local Window = {}

local REFS = { content = "ddr-window-content", settings = "ddr-window-settings", logic = "ddr-window-logic" }
local EMPTY_RESULT = "No runs yet. Pick a rotation and press Start at War's Retreat."

local deps                -- { arm = fun(raw, opts) -> ok, msg, disarm = fun() }
local contentView, settingsView
local w = {}              -- widget handles of the current ribbon page

local log, safely = UiLog.Write, UiLog.Safely

local function setStatus(text)
    log("status " .. text)
    safely(function() w.status.content = text end)
end

local function withCommas(n)
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

local function targetKeyText()
    local ok, text = pcall(prettyui.KeybindField.FormatValue, Settings.Get().targetKeys)
    return ok and text ~= "" and text or "Target Cycle key"
end

-- Requirement rows for a rotation: ok (boolean, drawn as a sprite by markCell), name, where it is.
-- The game font has no check glyphs (✔ ✘ drew "?" in game, 2026-12-04): draw game sprites instead, the
-- tick UnifiedLogs uses (MAD_MAY_16_ICON_CASE_COMPLETE) and a cross (TRH190_ICON_CROSS).
local TICK_SPRITE, CROSS_SPRITE, MARK_SIZE = 26606, 25889, 16

local function markCell(cell, row, width, height)
    local mark = ui.Sprite.new(cell)
    mark.spriteID = row.ok and TICK_SPRITE or CROSS_SPRITE
    mark.clickthrough = true
    mark:SetPos(math.floor((width - MARK_SIZE) / 2), math.floor((height - MARK_SIZE) / 2))
    mark:SetSize(MARK_SIZE, MARK_SIZE)
end

local function requirementRows(id)
    local bars = ActionBar.ReadBars()
    local raw, err = Library.Build(id, bars)
    if raw == nil then return { { ok = false, name = err or "can't build rotation", where = "" } } end
    local rotation, cerr = Rotation.Normalize(raw)
    if rotation == nil then return { { ok = false, name = cerr or "invalid rotation", where = "" } } end
    local _, checklist = Locator.Locate(rotation, bars, Backpack.ReadSlots(), Settings.Get().itemPref)
    local rows = {}
    for i, c in ipairs(checklist) do
        local where = c.text == "target" and targetKeyText() or c.text
        rows[i] = { ok = c.ok == true, name = c.name, where = where }
    end
    return rows
end

local function listEntries()
    local out = {}
    for i, e in ipairs(Library.Entries()) do
        out[i] = { label = e.label, id = e.id, selected = e.id == Library.Selected() }
    end
    return out
end

local function refreshRotations()
    safely(function() w.list:SetEntries(listEntries()) end)
    safely(function() w.requirements:SetRows(requirementRows(Library.Selected())) end)
end

local function titleOf(id)
    for _, e in ipairs(Library.Entries()) do
        if e.id == id then return (e.label:gsub(" · %d+ steps$", "")) end
    end
    return id
end

local function onImport()
    local ok, msg, id = Library.Import(w.field:GetText())
    if ok and id ~= nil then
        Library.Select(id)
        safely(function() w.field:SetText("") end)
        refreshRotations()
    end
    setStatus(msg)
end

local function onStart()
    local id = Library.Selected()
    local raw, err = Library.Build(id, ActionBar.ReadBars())
    if raw == nil then setStatus(err or "can't build rotation"); return end
    local ok, msg = deps.arm(raw, Settings.ToSessionOpts())
    setStatus(ok and ("Armed " .. titleOf(id) .. ": press the trigger to start") or msg)
end

local function onStop()
    deps.disarm()
    setStatus("Stopped")
end

local function onDelete()
    local id = Library.Selected()
    if Library.IsBuiltin(id) then setStatus("Built-in rotations can't be deleted"); return end
    local title = titleOf(id)
    if Library.Delete(id) then
        refreshRotations()
        setStatus("Deleted " .. title)
    end
end

-- Button actions never let an error escape into PrettyUI's click hook: the status line shows it.
local function guarded(name, fn)
    return function()
        log("press " .. name)
        local ok, err = pcall(fn)
        if not ok then setStatus("Error: " .. tostring(err)) end
    end
end

local function resultRows(result)
    local rows = {}
    for i, r in ipairs(result and result.rows or {}) do
        rows[i] = { name = r.name .. ((r.notOnBar or 0) > 0 and " (not on bar)" or ""), perfect = r.perfect,
                    great = r.great or 0, good = r.good, early = r.early or 0, miss = r.miss,
                    avg = r.avgMs and tostring(r.avgMs) or "–" }
    end
    return rows
end

local function summaryText(result)
    if result == nil then return EMPTY_RESULT end
    return string.format("%s · %s accuracy · best combo %d · %s pts", tostring(result.grade),
        Score.FormatAccuracy(result.accuracy or 0), result.bestCombo or 0, withCommas(result.points or 0))
end

-- Minimum heights; on each page the growing blocks share the page's spare height equally.
local LIST_HEIGHT, REQUIREMENTS_HEIGHT, RESULTS_HEIGHT = 76, 96, 120

-- PrettyUI has no flex layout. After a page is built, its spare height (visible minus laid out; contentHeight
-- is exact on a fresh build, and every resize rebuilds) is split equally between `growers`, each
-- { base = minimum height, set = function(height) }. The page is then re-laid out so the rows below move
-- down (List:SetSize does not reflow on its own).
local function grow(page, growers)
    safely(function()
        local spare = (page.root and page.root.height or 0) - (page.contentHeight or 0)
        if spare <= 0 then return end
        local share = math.floor(spare / #growers)
        for i, g in ipairs(growers) do
            g.set(g.base + share + (i == #growers and spare - share * #growers or 0))
        end
        page:RefreshLayout()
    end)
end

-- `t` registers each widget with the page's resize skeleton and returns it.
local function buildRotations(page, width, t)
    w.list = t(page:AddList({
        maxSelected = 1,
        height = LIST_HEIGHT,
        entries = listEntries(),
        onChange = function(_, entryID, selected)
            if not selected then return end
            Library.Select(entryID)
            safely(function() w.requirements:SetRows(requirementRows(entryID)) end)
        end,
    }))
    w.field = t(page:AddTextField({ placeholder = "Paste a rotation code from the website...", maxLength = 8000 }))
    t(page:AddSimpleButton("Import", guarded("Import", onImport)))
    w.requirements = t(page:AddTable({
        width = width,
        height = REQUIREMENTS_HEIGHT,
        rowHeight = 20,
        stretch = true,
        columns = {
            { key = "ok", label = "", width = 20, render = markCell },
            { key = "name", label = "Requirement", width = 89 },
            { key = "where", label = "Where", width = 80 },
        },
        rows = requirementRows(Library.Selected()),
    }))
    -- PrettyUI `inline` joins the previous row, so Start opens a new row and Stop/Delete sit beside it.
    t(page:AddSimpleButton("Start", guarded("Start", onStart)))
    t(page:AddSimpleButton("Stop", guarded("Stop", onStop), { inline = true }))
    t(page:AddSimpleButton("Delete", guarded("Delete", onDelete), { inline = true }))
    w.status = t(page:AddText("Ready: pick a rotation and press Start (War's Retreat only)"))
    grow(page, {
        { base = LIST_HEIGHT, set = function(h) w.list:SetSize(nil, h, w.list.widthAnchor, 0) end },
        { base = REQUIREMENTS_HEIGHT, set = function(h) w.requirements:SetSize(nil, h) end },
    })
end

local function buildResults(page, width, t)
    local last = Results.Last()
    w.resultTitle = t(page:AddText(last and last.title or ""))
    w.summary = t(page:AddText(summaryText(last)))
    w.resultTable = t(page:AddTable({
        width = width,
        height = RESULTS_HEIGHT,
        rowHeight = 20,
        stretch = true,
        padding = 2,
        columns = {
            -- Seven columns in a 189 px table (229 px page): short labels, tight padding (final review).
            { key = "name", label = "Step", width = 64 },
            { key = "perfect", label = "P", width = 20 },
            { key = "great", label = "Gr", width = 20 },
            { key = "good", label = "Gd", width = 20 },
            { key = "early", label = "Ea", width = 20 },
            { key = "miss", label = "Mi", width = 20 },
            { key = "avg", label = "ms", width = 24 },
        },
        rows = resultRows(last),
    }))
    grow(page, { { base = RESULTS_HEIGHT, set = function(h) w.resultTable:SetSize(nil, h) end } })
end

local VIEW_TOP, VIEW_BOTTOM = 12, 8 -- ribbon view padding above and below the tabs

local function tracker(sk, group) return function(widget) return sk:Track(widget, group) end end

local function buildContent(parent, sk, onTab)
    w = {}
    -- The view's own padding plus the tabs must add up to the layer height exactly, or the whole view gets a
    -- scrollbar (PrettyUI's defaults are 12 above and 14 below). The tab pages scroll on their own.
    contentView = prettyui.SimpleView.new(parent, { categoryID = "auto", width = parent.width, height = parent.height,
        layout = { startY = VIEW_TOP, paddingBottom = VIEW_BOTTOM } })
    local tabs = contentView:AddTabs({ { text = "Rotations" }, { text = "Results" } },
        { height = parent.height - VIEW_TOP - VIEW_BOTTOM, onChange = onTab })
    w.tabs = tabs
    safely(function() tabs:SetScrollable(true) end)
    for i = 1, 2 do sk:Track({ root = tabs:GetTab(i).visual }) end
    local width = parent.width - 40
    buildRotations(tabs:GetPage(1), width, tracker(sk, 1))
    buildResults(tabs:GetPage(2), width, tracker(sk, 2))
    if Results.TakeUnseen() then tabs:SetActive(2) end
end

local function buildSettings(parent, sk)
    settingsView = prettyui.SimpleView.new(parent, { categoryID = "auto", width = parent.width, height = parent.height })
    SettingsPage.Build(settingsView, sk)
end

local function destroy(view)
    if view ~= nil then safely(function() view:Destroy() end) end
end

-- Resizing the Plugins window clears the layer and fires its Ready event on every step. Rebuilding the whole
-- PrettyUI page each time froze the client, so while events keep coming each step only draws the page's
-- placeholder blocks (view/skeleton), and the latest layer is built once the events have been quiet for
-- QUIET_TICKS logic ticks (30 = one 600 ms server tick). A built page is measured on the next Logic tick,
-- once the client has laid it out, and again when the Rotations/Results tab changes.
local QUIET_TICKS = 10
local logicTick                 -- latest Logic tick; nil until the first one arrives
local layers = {}               -- per page: { build, group, skeleton, layer, measure, pending, lastEvent }

local function buildContentLayer(layer, p)
    destroy(contentView)
    contentView = nil
    layer.skeleton = Skeleton.new()
    local onTab = function() layer.measure = true end
    if safely(buildContent, p, layer.skeleton, onTab) then
        log("content built w=" .. tostring(p and p.width) .. " h=" .. tostring(p and p.height))
    end
end

local function buildSettingsLayer(layer, p)
    destroy(settingsView)
    settingsView = nil
    layer.skeleton = Skeleton.new()
    if safely(buildSettings, p, layer.skeleton) then log("settings built") end
end

local function build(layer, component)
    layer.layer, layer.measure = component, true
    layer.build(layer, component)
end

-- A Ready event: build at once unless another came within QUIET_TICKS (a resize in progress).
local function onLayerReady(layer, component)
    local resizing = logicTick ~= nil and layer.lastEvent ~= nil and logicTick - layer.lastEvent < QUIET_TICKS
    layer.lastEvent = logicTick
    if resizing then
        layer.pending = component
        if layer.skeleton ~= nil then safely(function() layer.skeleton:Draw(component) end) end
    else
        layer.pending = nil
        build(layer, component)
    end
end

-- Live requirements: the bars or the backpack changed (game/watch), so the table reads them again.
local function onLoadoutChange()
    if w.requirements ~= nil then
        safely(function() w.requirements:SetRows(requirementRows(Library.Selected())) end)
    end
end

local function onLogic(e)
    logicTick = e.logicTick
    Watch.Tick(logicTick)
    for _, layer in pairs(layers) do
        if layer.pending ~= nil and logicTick - (layer.lastEvent or logicTick) >= QUIET_TICKS then
            local component = layer.pending
            layer.pending = nil
            safely(function() component:DeleteAll() end) -- the placeholder blocks
            build(layer, component)
        elseif layer.measure and layer.pending == nil and layer.skeleton ~= nil and layer.layer ~= nil then
            layer.measure = false
            safely(function() layer.skeleton:Measure(layer.layer, layer.group and layer.group()) end)
        end
    end
end

---@param d {arm: (fun(raw: table, opts: table): boolean, string), disarm: fun()}
function Window.Init(d)
    deps = d
    logicTick = nil
    layers = {
        content = { build = buildContentLayer, group = function() return w.tabs and w.tabs:GetActiveIndex() end },
        settings = { build = buildSettingsLayer },
    }
    Event.ContentLayerReady.Subscribe(REFS.content, function(e) onLayerReady(layers.content, e.component) end)
    Event.SettingsLayerReady.Subscribe(REFS.settings, function(e) onLayerReady(layers.settings, e.component) end)
    Event.Logic.Subscribe(REFS.logic, onLogic)
    Watch.Start(onLoadoutChange)
end

-- A run just finished: update the Results tab of the current page in place.
---@param result table
function Window.ShowResult(result)
    if contentView == nil then return end
    safely(function() w.resultTitle.content = result.title or "" end)
    safely(function() w.summary.content = summaryText(result) end)
    safely(function() w.resultTable:SetRows(resultRows(result)) end)
end

function Window.Shutdown()
    Event.ContentLayerReady.Unsubscribe(REFS.content)
    Event.SettingsLayerReady.Unsubscribe(REFS.settings)
    Event.Logic.Unsubscribe(REFS.logic)
    Watch.Stop()
    layers = {}
    destroy(contentView)
    destroy(settingsView)
    contentView, settingsView, w = nil, nil, {}
end

return Window
