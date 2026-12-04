-- The settings page (client settings cog), built with PrettyUI: one choice row per setting + the Target Cycle
-- key. view/window owns the view (when it is built, rebuilt on resize and destroyed); this module fills it.
local Settings = require("store/settings")
local UiLog = require("view/uilog")

local SettingsPage = {}

-- Settings rows in page order: label and choices (text, value) in display order.
local SETTING_ROWS = {
    { key = "style", label = "Cues", choices = { { "Drop", "drop" }, { "Shrink", "shrink" } } },
    { key = "lookAhead", label = "Look-ahead (ticks)", choices = { { "3", 3 }, { "6", 6 }, { "9", 9 } } },
    { key = "palette", label = "Colours", choices = { { "Default", "default" }, { "Colour-blind", "colourblind" } } },
    { key = "effects", label = "Effects", choices = { { "Full", "full" }, { "Minimal", "minimal" } } },
    { key = "hud", label = "Score next to", choices = { { "Character", "player" }, { "Bar", "bar" } } },
    { key = "itemPref", label = "Items from", choices = { { "Bar first", "bar" }, { "Backpack first", "pack" } } },
    { key = "assistTick", label = "Assist tick", choices = { { "On", "on" }, { "Off", "off" } } },
}
local LABEL_WIDTH, KEY_WIDTH = 150, 160 -- one label column so the choices line up

-- Fills an empty view. Every widget is registered with `sk`, the page's resize skeleton (view/skeleton).
---@param view PrettyUI.SimpleView
---@param sk table
function SettingsPage.Build(view, sk)
    local function t(widget) return sk:Track(widget) end
    -- No title: the client's settings window already shows one. PrettyUI `inline` joins the PREVIOUS row, so
    -- each label starts a row and its control joins it.
    local s = Settings.Get()
    for _, row in ipairs(SETTING_ROWS) do
        t(view:AddText({ text = row.label, width = LABEL_WIDTH }))
        local values = {}
        for i, c in ipairs(row.choices) do values[i] = { text = c[1], value = c[2] } end
        local key = row.key
        t(view:AddRadioButton(values, {
            selectedValue = s[key],
            inline = true,
            onChange = function(_, value) Settings.Set(key, value) end,
        }))
    end
    t(view:AddText({ text = "Target Cycle key", width = LABEL_WIDTH }))
    local keyField
    keyField = t(view:AddKeybindField({
        inline = true,
        width = KEY_WIDTH,
        value = s.targetKeys,
        defaultValue = type(GameKey) == "table" and { GameKey.TAB } or nil,
        -- A rejected value (cleared, or a modifier alone) puts the key still in use back in the field.
        onChange = function(_, value)
            if not Settings.Set("targetKeys", value) then
                UiLog.Safely(function() keyField:SetValue(Settings.Get().targetKeys) end)
            end
        end,
    }))
    t(view:AddText("Saved immediately; used from the next Start."))
end

return SettingsPage
