-- Many outfits exist for one sex only. The game puts nothing on the other one, and gives it any other clothes
-- when its area is loaded again. Then nobody can tell any more who it was.
if isClient() then return end

OpenSuppliesOutfits = {}

-- Everyday clothes for both sexes.
local DEFAULTS = { "Generic01", "Generic02", "Generic03", "Generic04", "Generic05" }

-- Names in lower case, because the game does not care either.
local femaleOutfits, maleOutfits

local function readOutfits(isFemale)
    local names = {}
    local list = getAllOutfits(isFemale)
    for i = 0, list:size() - 1 do names[string.lower(list:get(i))] = true end
    return names
end

--- Returns an outfit and the chance of a woman that go together.
-- @param outfit nil for everyday clothes
-- @param femaleChance 0 to 100, 50 by default
function OpenSuppliesOutfits.choose(outfit, femaleChance, log)
    if not femaleOutfits then femaleOutfits, maleOutfits = readOutfits(true), readOutfits(false) end
    femaleChance = femaleChance or 50
    if not outfit then return DEFAULTS[ZombRand(#DEFAULTS) + 1], femaleChance end
    local name = string.lower(outfit)
    if femaleOutfits[name] and maleOutfits[name] then return outfit, femaleChance end
    if femaleOutfits[name] then return outfit, 100 end
    if maleOutfits[name] then return outfit, 0 end
    -- Without any names, the game does not tell them.
    if next(femaleOutfits) == nil then return outfit, femaleChance end
    log("unknown outfit: " .. tostring(outfit))
    return DEFAULTS[ZombRand(#DEFAULTS) + 1], femaleChance
end
