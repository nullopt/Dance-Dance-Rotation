-- Run results for the Results tab (P4): built from the run's Score, last one kept in PersistentDB
-- "last_result"; ui_state.unseen marks a result the player has not opened yet.
local Score = require("run/score")

local Results = {}

local RESULT_KEY, UI_KEY = "last_result", "ui_state"

-- Stored flat: rows as one string, a line per row of tab-separated fields (lists in structured data are
-- unverified in game). Tabs/newlines in names become spaces. Fields: name, perfect, great, good, early, miss,
-- notOnBar, avgMs (empty = none). Results saved before the sliding scale have 5 fields (no great/early/avgMs).
local function rowsToString(rows)
    local lines = {}
    for i, r in ipairs(rows) do
        lines[i] = table.concat({ (r.name:gsub("[\t\n\r]", " ")), r.perfect, r.great or 0, r.good, r.early or 0, r.miss,
                                  r.notOnBar, r.avgMs or "" }, "\t")
    end
    return table.concat(lines, "\n")
end

local function rowsFromString(text)
    local rows = {}
    for line in (text or ""):gmatch("[^\n]+") do
        local name, p, gr, g, e, m, n, ms = line:match("^(.*)\t(%d+)\t(%d+)\t(%d+)\t(%d+)\t(%d+)\t(%d+)\t(%d*)$")
        if name == nil then
            name, p, g, m, n = line:match("^(.*)\t(%d+)\t(%d+)\t(%d+)\t(%d+)$")
            gr, e = "0", "0"
        end
        if name ~= nil then
            rows[#rows + 1] = { name = name, perfect = tonumber(p), great = tonumber(gr), good = tonumber(g),
                                early = tonumber(e), miss = tonumber(m), notOnBar = tonumber(n),
                                avgMs = tonumber(ms or "") }
        end
    end
    return rows
end

---@param rotation Rotation
---@param score table Score instance
---@param reason string the judge's end reason: "complete" clears; "misses" / "disarmed" rank E
---@return table|nil result nil when no step was judged; `grade` is the clear rank
function Results.FromScore(rotation, score, reason)
    if score.judged == 0 then return nil end
    local rows = {}
    for i, r in ipairs(score:Summary()) do
        rows[i] = { name = r.name, perfect = r.perfect, great = r.great, good = r.good, early = r.early, miss = r.miss,
                    notOnBar = r.notOnBar, avgMs = Score.AvgMs(r) }
    end
    return { rotationID = rotation.id, title = rotation.title, points = score.points, accuracy = score:Accuracy(),
             grade = score:Rank(reason == "complete"), bestCombo = score.bestCombo, rows = rows }
end

local function uiState()
    local ui = PersistentDB:Get(UI_KEY)
    return type(ui) == "table" and ui or {}
end

---@param result table
function Results.Save(result)
    local flat = {}
    for k, v in pairs(result) do flat[k] = v end
    flat.rows = rowsToString(result.rows or {})
    PersistentDB:Set(RESULT_KEY, flat)
    local ui = uiState()
    ui.unseen = true
    PersistentDB:Set(UI_KEY, ui)
end

---@return table|nil
function Results.Last()
    local stored = PersistentDB:Get(RESULT_KEY)
    if type(stored) ~= "table" then return nil end
    local r = {}
    for k, v in pairs(stored) do r[k] = v end
    r.rotationID, r.chartID = r.rotationID or r.chartID, nil -- results saved before the chart -> rotation rename
    r.rows = rowsFromString(type(stored.rows) == "string" and stored.rows or "")
    return r
end

-- True once per saved result (then cleared): the page opens on the Results tab.
---@return boolean
function Results.TakeUnseen()
    local ui = uiState()
    if ui.unseen ~= true then return false end
    ui.unseen = false
    PersistentDB:Set(UI_KEY, ui)
    return true
end

return Results
