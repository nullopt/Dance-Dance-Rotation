---@diagnostic disable: need-check-nil, duplicate-set-field, lowercase-global, param-type-mismatch
local T = {}

local function Rotation()
    package.loaded["rotation/normalize"] = nil
    return require("rotation/normalize")
end

local function example()
    return {
        id = "vorkath-no-proc", title = "Vorkath (no immediate proc)", style = "Ranged",
        steps = {
            { phase = "setup", actions = { { kind = "item", objID = 12345, name = "deathsporearrows" } } },
            { phase = "setup", actions = { { kind = "text", name = "Enter portal" } } },
            { phase = "trigger", actions = { { kind = "ability", spriteID = 21363, name = "grico" } } },
            { phase = "timed", tick = 3, actions = {
                { kind = "ability", spriteID = 14211, name = "bolg spec" },
                { kind = "ability", spriteID = 14264, name = "escape" } } },
            { phase = "timed", tick = 6, mod = "stall", actions = { { kind = "ability", spriteID = 1, name = "galeshot" } } },
            { phase = "timed", tick = 9, mod = "release", actions = {
                { kind = "target", name = "release galeshot" },
                { kind = "ability", spriteID = 2, name = "deadshot" } } },
            { phase = "timed", tick = 12, anyOf = true, note = "at 2+ primordial ice stacks", actions = {
                { kind = "ability", spriteID = 3, name = "punish" },
                { kind = "ability", spriteID = 4, name = "lengmh spec" } } },
        },
    }
end

function T.test_normalizes_example()
    local c, err = Rotation().Normalize(example())
    assert(c, err)
    assert(#c.steps == 7, "steps")
    assert(c.steps[3].phase == "trigger" and c.steps[3].tick == 0, "trigger tick 0")
    assert(c.steps[1].tick == nil, "setup has no tick")
    assert(c.steps[4].actions[2].key == "4:2", "action key")
    assert(c.steps[4].anyOf == false and c.steps[7].anyOf == true, "anyOf")
    assert(c.steps[6].mod == "release" and c.steps[7].note == "at 2+ primordial ice stacks", "mod/note")
    assert(c.title == "Vorkath (no immediate proc)" and c.id == "vorkath-no-proc", "header")
end

function T.test_first_step_becomes_trigger()
    local c, err = Rotation().Normalize({ id = "x", title = "x", steps = {
        { phase = "timed", tick = 3, actions = { { kind = "ability", spriteID = 1, name = "a" } } },
        { phase = "timed", tick = 6, actions = { { kind = "ability", spriteID = 2, name = "b" } } } } })
    assert(c, err)
    assert(c.steps[1].phase == "trigger" and c.steps[1].tick == 0, "first step trigger")
    assert(c.steps[2].tick == 6, "later tick unchanged")
end

local function bad(mutate, wantStep)
    local raw = example()
    mutate(raw.steps)
    local c, err = Rotation().Normalize(raw)
    assert(c == nil, "expected rejection")
    assert(type(err) == "string" and err:find("step " .. wantStep, 1, true), "err: " .. tostring(err))
end

function T.test_rejects_malformed()
    bad(function(s) s[5].tick = nil end, 5)
    bad(function(s) s[5].tick = 3 end, 5)                                           -- not increasing
    bad(function(s) s[4].actions[1] = { kind = "text", name = "x" } end, 4)
    bad(function(s) s[4].actions[1].kind = "spell" end, 4)
    bad(function(s) s[4].actions[1].spriteID = nil end, 4)
    bad(function(s) s[1].actions[1].objID = nil end, 1)
    bad(function(s) s[5].phase = "trigger" end, 5)                                   -- second trigger
    bad(function(s) s[4].actions = {} end, 4)
    local c, err = Rotation().Normalize({ id = "x", title = "x", steps = {} })
    assert(c == nil and err, "empty steps")
    local c2, err2 = Rotation().Normalize(nil)
    assert(c2 == nil and err2, "nil rotation")
end

return T
