-- Usage (from repo root): lua tests/run.lua
-- src/ is the plugin root; dev/ tools (not shipped) resolve as "dev/..." from the repo root.
package.path = "src/?.lua;tests/?.lua;dev/tests/?.lua;./?.lua;" .. package.path

local FILES = { "test_actionbar", "test_backpack", "test_rotation", "test_rotation_code", "test_cues", "test_effects", "test_framestats", "test_gate", "test_input", "test_inspector", "test_judge", "test_keylabel", "test_library", "test_locator", "test_main", "test_overlay", "test_probe", "test_results", "test_score", "test_session", "test_settings", "test_target", "test_timing", "test_window",
                "test_devkeys", "test_skeleton" }
local passed, failed = 0, 0

for _, file in ipairs(FILES) do
    local ok, suite = pcall(require, file)
    if not ok then
        failed = failed + 1
        print("FAIL " .. file .. " (load): " .. tostring(suite))
    else
        local names = {}
        for name in pairs(suite) do names[#names + 1] = name end
        table.sort(names)
        for _, name in ipairs(names) do
            local ok2, err = pcall(suite[name])
            if ok2 then
                passed = passed + 1
                print("PASS " .. file .. "." .. name)
            else
                failed = failed + 1
                print("FAIL " .. file .. "." .. name .. ": " .. tostring(err))
            end
        end
    end
end

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
