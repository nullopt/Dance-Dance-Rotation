-- Scores judge events: each hit's sliding-scale points (event.points, from Timing.Rate) with a combo
-- multiplier, accuracy, clear rank, and a per-ability summary (label counts + average press delay: "where you're
-- slow"). Ignores events other than hit/miss.
local Score = {}
Score.__index = Score

local FULL = 300 -- points of a press on green; accuracy is points / FULL
-- Clear rank (DDR's AAA..E, user request 2026-12-04): DDR's score cut-offs out of 1,000,000 as accuracy %.
-- Below the last is D; E is a run that was not cleared.
local RANKS = { { 99, "AAA" }, { 95, "AA+" }, { 90, "AA" }, { 89, "AA-" }, { 85, "A+" }, { 80, "A" }, { 79, "A-" },
                { 75, "B+" }, { 70, "B" }, { 69, "B-" }, { 65, "C+" }, { 60, "C" }, { 59, "C-" }, { 55, "D+" } }

function Score.new()
    return setmetatable({ points = 0, combo = 0, bestCombo = 0, judged = 0, weight = 0, rows = {}, byName = {} }, Score)
end

-- Multiplier for the next hit: 1 + floor(combo / 5), max 4.
function Score:Multiplier()
    return math.min(4, 1 + math.floor(self.combo / 5))
end

function Score:row(name)
    local r = self.byName[name]
    if r == nil then
        r = { name = name, perfect = 0, great = 0, good = 0, early = 0, miss = 0, notOnBar = 0, delaySum = 0,
              delayCount = 0 }
        self.byName[name] = r
        self.rows[#self.rows + 1] = r
    end
    return r
end

function Score:Record(event)
    if event.type ~= "hit" and event.type ~= "miss" then return end
    local r = self:row(event.action and event.action.name or "?")
    self.judged = self.judged + 1
    if event.type == "hit" then
        self.points = self.points + event.points * self:Multiplier()
        self.weight = self.weight + event.points / FULL
        self.combo = self.combo + 1
        self.bestCombo = math.max(self.bestCombo, self.combo)
        r[event.grade] = r[event.grade] + 1
        if event.delay ~= nil and event.delay >= 0 then
            r.delaySum, r.delayCount = r.delaySum + event.delay, r.delayCount + 1
        end
    else
        self.combo = 0
        r.miss = r.miss + 1
        if event.notOnBar then r.notOnBar = r.notOnBar + 1 end
    end
end

---@return number|nil percent 0..100, rounded to 0.1 (shown with one decimal, user request 2026-12-04)
function Score:Accuracy()
    if self.judged == 0 then return nil end
    return math.floor(1000 * self.weight / self.judged + 0.5) / 10
end

-- Shown with one decimal: 79.3 -> "79.3%", 95 -> "95.0%".
---@param acc number|nil
---@return string
function Score.FormatAccuracy(acc)
    if acc == nil then return "-" end
    return string.format("%.1f%%", acc)
end

-- From the exact accuracy, so 98.96% (shown as 99.0%) is AA+, not AAA.
---@param cleared boolean the run reached its end (not ended on misses or stopped)
---@return string|nil nil when nothing was judged
function Score:Rank(cleared)
    if self.judged == 0 then return nil end
    if not cleared then return "E" end
    local acc = 100 * self.weight / self.judged + 1e-9 -- float slack: 297/300 must reach 99
    for _, r in ipairs(RANKS) do if acc >= r[1] then return r[2] end end
    return "D"
end

function Score:Summary() return self.rows end

-- Average delay from green to the press over a row's timed hits (early and no-press hits excluded).
---@return integer|nil ms
function Score.AvgMs(row)
    if (row.delayCount or 0) == 0 then return nil end
    return math.floor(1000 * row.delaySum / row.delayCount + 0.5)
end

return Score
