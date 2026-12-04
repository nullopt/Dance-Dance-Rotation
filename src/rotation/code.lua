-- DDR1 rotation codes: one pasteable line that carries a whole rotation (the v1 <-> v2 contract, P4 spec).
--   DDR1;id=<id>[;title=..][;style=..]|<step>|<step>...
--   step   = <phase>[<tick>][/<flags>]:<action>[+<action>...][~<note>]   (split at the first ~)
--   phase  = s (setup) | g (trigger) | t<tick> (timed, tick >= 1);  flags: a anyOf, S/R/E stall/release/equip
--   action = a<spriteID>[@name] | i<objID>[@name] | t[@name] | x<text>
-- Reserved characters % | ; : + ~ / @ = are percent-encoded inside fields. Decode never errors.
-- Returns the raw rotation table; Rotation.Normalize validates phase order and ticks.
local RotationCode = {}

local MODS = { S = "stall", R = "release", E = "equip" }
local MOD_FLAGS = { stall = "S", release = "R", equip = "E" }
local RESERVED = "[%%|;:+~/@=%c]"

local function encodeField(text)
    return (tostring(text):gsub(RESERVED, function(c) return string.format("%%%02X", c:byte()) end))
end

-- nil when a % is not followed by two hex digits.
local function decodeField(text)
    if text:find("%%%X") or text:find("%%%x%X") or text:find("%%$") or text:find("%%%x$") then return nil end
    return (text:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function split(text, sep)
    local out, start = {}, 1
    while true do
        local i = text:find(sep, start, true)
        if i == nil then out[#out + 1] = text:sub(start); return out end
        out[#out + 1] = text:sub(start, i - 1)
        start = i + 1
    end
end

local DEFAULT_NAME = { a = "ability ", i = "item " }

local function decodeAction(text, where)
    local kind, rest = text:match("^([aitx])(.*)$")
    if kind == nil then return nil, where .. ": unknown action '" .. text:sub(1, 1) .. "'" end
    if kind == "x" then
        local name = decodeField(rest)
        if name == nil or name == "" then return nil, where .. ": bad text" end
        return { kind = "text", name = name }
    end
    local body, rawName = rest, nil
    local at = rest:find("@", 1, true)
    if at then body, rawName = rest:sub(1, at - 1), rest:sub(at + 1) end
    local name
    if rawName ~= nil then
        name = decodeField(rawName)
        if name == nil or name == "" then return nil, where .. ": bad name" end
    end
    if kind == "t" then
        if body ~= "" then return nil, where .. ": target takes no ID" end
        return { kind = "target", name = name or "target" }
    end
    if not body:match("^%d+$") then return nil, where .. ": " .. (kind == "a" and "ability" or "item") .. " needs an ID" end
    local idValue = tonumber(body)
    local action = { kind = kind == "a" and "ability" or "item", name = name or (DEFAULT_NAME[kind] .. body) }
    if kind == "a" then action.spriteID = idValue else action.objID = idValue end
    return action
end

local function decodeStep(text, index)
    local where = "step " .. index
    local note
    local tilde = text:find("~", 1, true)
    if tilde then
        note = decodeField(text:sub(tilde + 1))
        if note == nil then return nil, where .. ": bad note" end
        text = text:sub(1, tilde - 1)
    end
    local phase, tick, flags, actionsText = text:match("^([sgt])(%d*)/?([%a]*):(.*)$")
    if phase == nil then return nil, where .. ": expected s:, g: or t<tick>:" end
    local step = { note = note }
    if phase == "t" then
        local n = tonumber(tick)
        if n == nil or n < 1 then return nil, where .. ": timed steps need a tick >= 1" end
        step.phase, step.tick = "timed", n
    elseif tick ~= "" then
        return nil, where .. ": only timed steps have a tick"
    else
        step.phase = phase == "s" and "setup" or "trigger"
    end
    for i = 1, #flags do
        local f = flags:sub(i, i)
        if f == "a" then
            step.anyOf = true
        elseif MODS[f] then
            if step.mod ~= nil then return nil, where .. ": more than one of S/R/E" end
            step.mod = MODS[f]
        else
            return nil, where .. ": unknown flag " .. f
        end
    end
    if actionsText == "" then return nil, where .. ": no actions" end
    step.actions = {}
    for _, a in ipairs(split(actionsText, "+")) do
        if a == "" then return nil, where .. ": empty action" end
        local action, err = decodeAction(a, where)
        if action == nil then return nil, err end
        step.actions[#step.actions + 1] = action
    end
    return step
end

---@param code string|nil
---@return table|nil raw
---@return string|nil err
function RotationCode.Decode(code)
    if type(code) ~= "string" then return nil, "not a DDR1 code" end
    code = code:match("^%s*(.-)%s*$")
    local fields = split(code, "|")
    local header = split(fields[1], ";")
    if header[1] ~= "DDR1" then return nil, "not a DDR1 code" end
    local raw = { steps = {} }
    for i = 2, #header do
        local k, v = header[i]:match("^(%w+)=(.*)$")
        if k ~= nil then
            v = decodeField(v)
            if v == nil then return nil, "bad header field " .. k end
            if k == "id" or k == "title" or k == "style" then raw[k] = v end
        end
    end
    if raw.id == nil or raw.id == "" then return nil, "code has no rotation id" end
    if #fields < 2 then return nil, "rotation has no steps" end
    for i = 2, #fields do
        local step, err = decodeStep(fields[i], i - 1)
        if step == nil then return nil, err end
        raw.steps[#raw.steps + 1] = step
    end
    return raw, nil
end

local function encodeAction(a)
    if a.kind == "text" then return "x" .. encodeField(a.name) end
    local head = a.kind == "ability" and ("a" .. a.spriteID) or a.kind == "item" and ("i" .. a.objID) or "t"
    if a.name ~= nil then head = head .. "@" .. encodeField(a.name) end
    return head
end

---@param raw table rotation table (v1 shape)
---@return string code
function RotationCode.Encode(raw)
    local header = { "DDR1", "id=" .. encodeField(raw.id) }
    if raw.title ~= nil then header[#header + 1] = "title=" .. encodeField(raw.title) end
    if raw.style ~= nil then header[#header + 1] = "style=" .. encodeField(raw.style) end
    local parts = { table.concat(header, ";") }
    for _, s in ipairs(raw.steps) do
        local head = s.phase == "setup" and "s" or s.phase == "trigger" and "g" or ("t" .. s.tick)
        local flags = (s.anyOf and "a" or "") .. (s.mod and MOD_FLAGS[s.mod] or "")
        if flags ~= "" then head = head .. "/" .. flags end
        local actions = {}
        for i, a in ipairs(s.actions) do actions[i] = encodeAction(a) end
        local step = head .. ":" .. table.concat(actions, "+")
        if s.note ~= nil then step = step .. "~" .. encodeField(s.note) end
        parts[#parts + 1] = step
    end
    return table.concat(parts, "|")
end

return RotationCode
