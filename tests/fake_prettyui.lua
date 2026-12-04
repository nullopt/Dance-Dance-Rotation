---@diagnostic disable: lowercase-global
-- A recording stand-in for PrettyUI (only the API view/window.lua uses). Each view/page keeps `calls`
-- ({method, ...}) and returns widget objects whose callbacks tests can fire.
local Fake = {}

local function newContainer()
    local c = { calls = {}, buttons = {}, destroyed = false }
    local function record(method, ...)
        local entry = { method = method, args = { ... } }
        c.calls[#c.calls + 1] = entry
        return entry
    end
    function c:AddTitle(value) record("AddTitle", value); return { content = type(value) == "table" and value.text or value } end
    c.labels = {}
    function c:AddText(value)
        record("AddText", value)
        local label = { content = type(value) == "table" and value.text or value }
        c.labels[#c.labels + 1] = label
        return label
    end
    function c:AddTabs(values, options)
        record("AddTabs", values, options)
        local tabs = { pages = {}, active = 1, options = options }
        for i = 1, #values do
            local page = newContainer()
            page.root, page.contentHeight = { height = 400 }, 250 -- visible height vs laid-out content
            tabs.pages[i] = page
        end
        function tabs:GetPage(i) return self.pages[i] end
        function tabs:GetTab(i) return { visual = { tab = i } } end
        function tabs:SetActive(i) self.active = i end
        function tabs:GetActiveIndex() return self.active end
        function tabs:SetScrollable() end
        c.tabs = tabs
        return tabs
    end
    function c:AddList(options)
        record("AddList", options)
        local list = { entries = options.entries, options = options }
        function list:SetEntries(e) self.entries = e end
        list.widthAnchor = 1.0
        function list:SetSize(width, height, widthAnchor, heightAnchor)
            self.height, self.widthAnchor, self.heightAnchor = height, widthAnchor, heightAnchor
        end
        c.list = list
        return list
    end
    function c:AddTextField(options)
        record("AddTextField", options)
        local f = { text = "", options = options }
        function f:GetText() return self.text end
        function f:SetText(v) self.text = v end
        c.field = f
        return f
    end
    function c:AddSimpleButton(content, action, options)
        record("AddSimpleButton", content, action, options)
        local b = { content = content, action = action }
        function b:SetDisabled(d) self.disabled = d end
        c.buttons[content] = b
        return b
    end
    function c:AddTable(options)
        record("AddTable", options)
        local t = { rows = options.rows or {}, options = options }
        function t:SetRows(rows) self.rows = rows end
        function t:SetSize(width, height) self.width, self.height = width or self.width, height or self.height end
        c.tables = c.tables or {}
        c.tables[#c.tables + 1] = t
        return t
    end
    function c:AddRadioButton(values, options)
        record("AddRadioButton", values, options)
        c.radios = c.radios or {}
        c.radios[#c.radios + 1] = { values = values, options = options }
        return {}
    end
    function c:AddKeybindField(options)
        record("AddKeybindField", options)
        c.keybind = { options = options, value = options.value }
        function c.keybind:SetValue(v) self.value = v end
        return c.keybind
    end
    function c:RefreshLayout() self.relaidOut = true end
    function c:Destroy() self.destroyed = true end
    return c
end

function Fake.install()
    Fake.views = {}
    prettyui = {
        SimpleView = { new = function(parent, options)
            local v = newContainer()
            v.parent, v.options = parent, options
            Fake.views[#Fake.views + 1] = v
            return v
        end },
        KeybindField = { FormatValue = function(value)
            local names = {}
            for i, k in ipairs(value or {}) do names[i] = tostring(k) end
            return table.concat(names, " + ")
        end },
    }
    return Fake
end

return Fake
