---@diagnostic disable: need-check-nil, param-type-mismatch
local T = {}

local function CC()
    package.loaded["rotation/code"] = nil
    return require("rotation/code")
end

local EXAMPLE = "DDR1;id=vorkath-1;title=Vorkath — no SoF proc;style=Ranged|s:i12345@deathspore arrows|s:xEnter portal"
    .. "|g:a14233@Surge+t|t3:a21363@grico|t6/S:a14211@galeshot|t9/R:t+a14264@deadshot"
    .. "|t12/a:a1@punish+a2@lengmh spec~at 2+ primordial ice stacks"

local function same(a, b, path)
    path = path or "raw"
    if type(a) ~= type(b) then error(path .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end
    if type(a) ~= "table" then
        if a ~= b then error(path .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end
        return
    end
    for k, v in pairs(a) do same(v, b[k], path .. "." .. tostring(k)) end
    for k in pairs(b) do if a[k] == nil then error(path .. "." .. tostring(k) .. " missing", 2) end end
end

function T.test_decodes_example()
    local raw, err = CC().Decode(EXAMPLE)
    assert(raw, err)
    assert(raw.id == "vorkath-1" and raw.title == "Vorkath — no SoF proc" and raw.style == "Ranged", "header")
    same(raw.steps[1], { phase = "setup", actions = { { kind = "item", objID = 12345, name = "deathspore arrows" } } })
    same(raw.steps[2], { phase = "setup", actions = { { kind = "text", name = "Enter portal" } } })
    same(raw.steps[3], { phase = "trigger", actions = { { kind = "ability", spriteID = 14233, name = "Surge" },
                                                         { kind = "target", name = "target" } } })
    assert(raw.steps[4].phase == "timed" and raw.steps[4].tick == 3, "timed tick")
    assert(raw.steps[5].mod == "stall", "stall")
    assert(raw.steps[6].mod == "release" and raw.steps[6].actions[1].kind == "target"
        and raw.steps[6].actions[2].spriteID == 14264, "release")
    assert(raw.steps[7].anyOf == true and raw.steps[7].note == "at 2+ primordial ice stacks", "anyOf + note")
    assert(#raw.steps == 7, "count")
    package.loaded["rotation/normalize"] = nil
    local rotation, cerr = require("rotation/normalize").Normalize(raw)
    assert(rotation, cerr)
end

function T.test_round_trip()
    local nasty = "a|b;c:d+e~f/g@h=i%j"
    local raw = { id = "id" .. nasty, title = "Zemouregal — ✔ " .. nasty, style = nasty, steps = {
        { phase = "setup", actions = { { kind = "text", name = "say " .. nasty } } },
        { phase = "trigger", actions = { { kind = "ability", spriteID = 1, name = nasty } } },
        { phase = "timed", tick = 3, mod = "equip", anyOf = true, note = "n " .. nasty,
          actions = { { kind = "item", objID = 2, name = "x" }, { kind = "target", name = "t" .. nasty } } },
    } }
    local code = CC().Encode(raw)
    assert(not code:find("\n"), "single line")
    local back, err = CC().Decode(code)
    assert(back, err)
    same(back, raw)
end

function T.test_default_names()
    local raw = CC().Decode("DDR1;id=x|g:a5|t3:i7")
    assert(raw.steps[1].actions[1].name == "ability 5", raw.steps[1].actions[1].name)
    assert(raw.steps[2].actions[1].name == "item 7", raw.steps[2].actions[1].name)
    assert(raw.title == nil, "no title in raw (Normalize defaults it)")
end

function T.test_trims_whitespace()
    local raw, err = CC().Decode("  \n" .. EXAMPLE .. "\r\n ")
    assert(raw, err)
    assert(#raw.steps == 7, "steps")
end

function T.test_rejects_garbage()
    local bad = { "", "hello", "DDR2;id=x|g:a1", "DDR1;id=x", "DDR1;title=x|g:a1", "DDR1;id=x|t0:a1",
                  "DDR1;id=x|t3/Q:a1", "DDR1;id=x|g:z1", "DDR1;id=x|g:a", "DDR1;id=x|t3/SR:a1", "DDR1;id=x|g:",
                  "DDR1;id=x|g:a1+", "DDR1;id=x|q:a1", "DDR1;id=x|g:a1@%G1" }
    for _, code in ipairs(bad) do
        local ok, raw, err = pcall(CC().Decode, code)
        assert(ok, "errored on " .. code .. ": " .. tostring(raw))
        assert(raw == nil and type(err) == "string" and err ~= "", "accepted " .. code)
    end
    assert(select(2, CC().Decode(nil)) ~= nil, "nil input")
end

return T
