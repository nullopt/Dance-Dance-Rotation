-- Location gate (Jagex ruling): the trainer only works at War's Retreat, never inside an instance.
-- Verified on Beta 2026-12-03: War's Retreat dummy area = player map square 51,158, not a region.
local Gate = {}

local WARS_SQUARE_X, WARS_SQUARE_Z = 51, 158

---@return boolean
function Gate.AtWarsRetreat()
    if World.IsRegion() then return false end
    local me = Player.GetEntity()
    local g = me and me.coordGrid
    if g == nil then return false end
    return g.mapSquareX == WARS_SQUARE_X and g.mapSquareZ == WARS_SQUARE_Z
end

return Gate
