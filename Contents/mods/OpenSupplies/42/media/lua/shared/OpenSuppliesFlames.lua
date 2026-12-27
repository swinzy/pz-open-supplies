-- How the fires of events look. Shared, because a client that loads such a fire shows only a small flame.
OpenSuppliesFlames = {}

--- On a fire of an event: how it looks, one of the names below.
OpenSuppliesFlames.MARK = "OpenSuppliesFire"

-- One cloud of the game is no higher than its flame, and it cannot be made larger. So a column is made of many,
-- each { to the right, up } in pixels.
local COLUMN = {
    { 0, 0 }, { -12, 70 }, { 14, 95 }, { -4, 170 }, { 34, 190 }, { 8, 265 }, { 48, 290 }, { 24, 365 }, { 72, 385 },
    { 52, 470 },
}
local LARGE_COLUMN = {
    { 0, 0 }, { -34, 10 }, { 34, 20 }, { -12, 110 }, { 14, 135 }, { -30, 140 }, { -4, 210 }, { 34, 230 }, { 8, 305 },
    { 48, 330 }, { 24, 405 }, { 72, 425 }, { 52, 510 }, { 96, 520 }, { 60, 600 }, { 110, 640 },
}

-- 'flame' is the number of one of the game's animations; 'shade' is how bright the smoke is.
local LOOKS = {
    small = { flame = "01", light = 4 },
    large = { flame = "03", light = 10, column = LARGE_COLUMN, shade = 0.35 },
    smoke = { light = 1, column = COLUMN, shade = 0.5 },
}
local FRAMES = 30
local FRAME_STEP = 0.5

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

-- Starts at a random frame, so that the clouds do not move alike.
local function attach(fire, name, animation, right, up, color)
    fire:AttachAnim(name, animation, FRAMES, FRAME_STEP, -right, up, true, 0, false, 0.7, color, true)
end

--- Makes a fire look right, once after it was made or loaded.
function OpenSuppliesFlames.show(fire)
    if isShown[fire] then return end
    isShown[fire] = true
    local look = LOOKS[fire:getModData()[OpenSuppliesFlames.MARK]] or LOOKS.small
    fire:setLightRadius(look.light)
    -- A dedicated server draws nothing.
    if isServer() then return end
    fire:RemoveAttachedAnims()
    -- The flame comes last, in front of its smoke.
    if look.column then
        local color = ColorInfo.new(look.shade, look.shade, look.shade, 1)
        for _, cloud in ipairs(look.column) do attach(fire, "Smoke", "03", cloud[1], cloud[2], color) end
    end
    if look.flame then attach(fire, "Fire", look.flame, 0, 0, ColorInfo.new(1, 1, 1, 1)) end
end
