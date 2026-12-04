-- The plugin window's log. Every build, button press, status change and error goes to PersistentDB "ui_report"
-- (the console can't be copied; read with tools/read-report.py ui_report). Capped like run_report.
local UiLog = {}

local REPORT_KEY, MAX_LINES = "ui_report", 200
local lines = {}

---@param text string
function UiLog.Write(text)
    lines[#lines + 1] = "[ui] " .. text
    if #lines > MAX_LINES then table.remove(lines, 1) end
    PersistentDB:Set(REPORT_KEY, table.concat(lines, "\n"))
end

-- Runs fn(...) in pcall: an error is printed and logged, never raised. Returns whether fn succeeded.
---@param fn function
---@return boolean
function UiLog.Safely(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        print("[ddr] window: " .. tostring(err))
        UiLog.Write("error " .. tostring(err))
    end
    return ok
end

return UiLog
