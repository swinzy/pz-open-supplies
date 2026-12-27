-- How the fires of events look. Shared, because a client that loads such a fire shows only a little smoke.
OpenSuppliesFlames = {}

--- On a fire of an event: how it looks, one of the names below.
OpenSuppliesFlames.MARK = "OpenSuppliesFire"
-- How far it is drawn from the middle of its square, in pixels.
OpenSuppliesFlames.RIGHT = "OpenSuppliesFireRight"
OpenSuppliesFlames.UP = "OpenSuppliesFireUp"

-- One cloud of the game is no higher than its flame, and it cannot be made larger. So a column is made of many,
-- each { to the right, up } in pixels.
-- The lower end of the pictures is faint, so they begin below the place, and a thinner cloud fills the gap.
local COLUMN = {
    { 0, -80 }, { 4, -45 }, { -12, 25 }, { 14, 50 }, { -4, 125 }, { 34, 145 }, { 8, 220 }, { 48, 245 }, { 24, 320 },
    { 72, 340 }, { 52, 425 }, { 84, 470 },
}
local LARGE_COLUMN = {
    { 0, 0 }, { -34, 10 }, { 34, 20 }, { -12, 110 }, { 14, 135 }, { -30, 140 }, { -4, 210 }, { 34, 230 }, { 8, 305 },
    { 48, 330 }, { 24, 405 }, { 72, 425 }, { 52, 510 }, { 96, 520 }, { 60, 600 }, { 110, 640 },
}

-- 'flame' is the number of one of the game's animations; 'shade' is how bright the smoke is;
-- 'size' is what the game's sound of fire goes by.
local LOOKS = {
    small = { flame = "01", light = 4, size = 0 },
    large = { flame = "03", light = 10, size = 2, column = LARGE_COLUMN, shade = 0.35 },
    smoke = { column = COLUMN, shade = 0.5 },
}
-- A little more yellow than the light of the game's own fires, which is rather red.
local LIGHT_COLOR = { r = 0.63, g = 0.25, b = 0.03 }
local SOUND = "Fire"
local FRAMES = 30
local FRAME_STEP = 0.5

-- Fires that look right already.
local isShown = {}
-- What belongs to a fire here: { fire, light, emitter, sound }.
local effects = {}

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

local function addEffects(fire, look)
    local square = fire:getSquare()
    local x, y, z = square:getX(), square:getY(), square:getZ()
    local light = IsoLightSource.new(x, y, z, LIGHT_COLOR.r, LIGHT_COLOR.g, LIGHT_COLOR.b, look.light)
    getCell():addLamppost(light)
    local emitter = getWorld():getFreeEmitter(x + 0.5, y + 0.5, z)
    local sound = emitter:playSoundImpl(SOUND, false, nil)
    emitter:setParameterValueByName(sound, "FireSize", look.size)
    table.insert(effects, { fire = fire, light = light, emitter = emitter, sound = sound })
end

--- Makes a fire look right, once after it was made or loaded.
function OpenSuppliesFlames.show(fire)
    if isShown[fire] then return end
    isShown[fire] = true
    local data = fire:getModData()
    local look = LOOKS[data[OpenSuppliesFlames.MARK]] or LOOKS.small
    local right, up = data[OpenSuppliesFlames.RIGHT] or 0, data[OpenSuppliesFlames.UP] or 0
    -- A dedicated server draws nothing.
    if isServer() then return end
    if look.flame then addEffects(fire, look) end
    fire:RemoveAttachedAnims()
    -- The flame comes last, in front of its smoke.
    if look.column then
        local color = ColorInfo.new(look.shade, look.shade, look.shade, 1)
        if not look.flame then attach(fire, "Smoke", "01", right, up, color) end
        for _, cloud in ipairs(look.column) do attach(fire, "Smoke", "03", right + cloud[1], up + cloud[2], color) end
    end
    if look.flame then attach(fire, "Fire", look.flame, right, up, ColorInfo.new(1, 1, 1, 1)) end
end

-- Light and sound do not end with their fire, nor when its place is unloaded.
local function removeEffects()
    for i = #effects, 1, -1 do
        local effect = effects[i]
        local square = getSquare(effect.light:getX(), effect.light:getY(), effect.light:getZ())
        if not square or OpenSuppliesFlames.find(square) ~= effect.fire then
            getCell():removeLamppost(effect.light)
            effect.emitter:stopOrTriggerSoundLocal(effect.sound)
            isShown[effect.fire] = nil
            table.remove(effects, i)
        end
    end
end

if not isServer() then Events.EveryOneMinute.Add(removeEffects) end
