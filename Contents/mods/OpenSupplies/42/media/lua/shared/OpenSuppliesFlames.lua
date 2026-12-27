-- How the fires of events look. Shared, because a client that loads such a fire shows only a small flame.
OpenSuppliesFlames = {}

--- On a fire of an event: how it looks, one of the names below.
OpenSuppliesFlames.MARK = "OpenSuppliesFire"

-- 'stage' is one of the game's own for burning things.
local LOOKS = {
    small = { stage = 0, light = 4 },
    large = { stage = 2, light = 10 },
    smoke = { stage = 4, light = 1 },
}

-- Fires that look right already.
local isShown = {}

function OpenSuppliesFlames.isLook(look) return LOOKS[look] ~= nil end

--- The fire of an event on this square, or nil.
function OpenSuppliesFlames.find(square)
    local objects = square:getObjects()
    for i = 0, objects:size() - 1 do
        local object = objects:get(i)
        if instanceof(object, "IsoFire") and object:hasModData() and object:getModData()[OpenSuppliesFlames.MARK] then
            return object
        end
    end
    return nil
end

--- Makes a fire look right, once after it was made or loaded.
function OpenSuppliesFlames.show(fire)
    if isShown[fire] then return end
    isShown[fire] = true
    local look = LOOKS[fire:getModData()[OpenSuppliesFlames.MARK]] or LOOKS.small
    fire:setLifeStage(look.stage)
    fire:setLightRadius(look.light)
end
