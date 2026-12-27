-- Fires that belong to a scene. They only look like fires: whoever walks into a real one burns, zombies by the dozen,
-- and sets the grass alight. The game's smoke is harmless, so each of them is one, and gets its flames in
-- OpenSuppliesFlames.lua.
if isClient() then return end

require "OpenSuppliesFlames"
require "OpenSuppliesLayout"
require "OpenSuppliesSquares"

OpenSuppliesFires = {}

local DEFAULT_HOURS = 6

-- Smoke has a life of its own, counted in steps of 1/30 second. While its place is not loaded these are seconds of the
-- game's clock. It changes its look after a twelfth of its life, so it gets much more than it needs.
local STEPS_PER_HOUR = 3600 * 1000 / 30
local LIFE_FACTOR = 13
local MAX_LIFE = 2000000000
-- Any number above 0 keeps it going.
local ENERGY = 100

-- The size of the world on the screen. A step along x goes to the right and down, one along y to the left and down.
local PIXELS_ACROSS, PIXELS_DOWN = 64, 32
-- A level is 192 pixels high, and as high as 2.44949 squares are long.
local PIXELS_UP = 192 / 2.44949
-- How many squares nearer to the viewer a fire on a vehicle may stand.
local MAX_NEARER = 4

local function getFires()
    local data = ModData.getOrCreate("OpenSupplies")
    data.fires = data.fires or {}
    return data.fires
end

-- A fire on a vehicle stands on a square nearer to the viewer and is drawn further up, or else the vehicle would
-- hide it. Returns the square and how far from its middle to draw the fire, in pixels.
local function findOnVehicle(at, pose, scene)
    local x, y = OpenSuppliesLayout.toWorld(OpenSuppliesLayout.getPoseOn(pose, at), scene.origin, scene.direction)
    for nearer = 1, MAX_NEARER do
        local square = getSquare(math.floor(x) + nearer, math.floor(y) + nearer, scene.origin.z)
        -- Only one fire on each square can be found again.
        if square and not OpenSuppliesFlames.find(square) then
            local dx, dy = x - square:getX() - 0.5, y - square:getY() - 0.5
            return square, (dx - dy) * PIXELS_ACROSS, (at.up or 0) * PIXELS_UP - (dx + dy) * PIXELS_DOWN
        end
    end
    return nil
end

--- Lights a fire. Returns it, or nil if there is no room.
-- @param poses the fixed vehicles that were placed: their poses by the 'id' of the vehicle
function OpenSuppliesFires.place(spec, scene, position, taken, poses, log)
    local look = spec.look or "large"
    if not OpenSuppliesFlames.isLook(look) then
        log("unknown 'look' of a fire: " .. tostring(look))
        look = "large"
    end
    local square, right, up
    if spec.on then
        if not poses[spec.on] then
            log("a fire is left out: no vehicle with an 'at' and this 'id' was placed: " .. tostring(spec.on))
            return nil
        end
        square, right, up = findOnVehicle(spec.at or {}, poses[spec.on], scene)
    elseif spec.at then
        square = OpenSuppliesSquares.findAt(spec.at, scene, 1, taken)[1]
    else
        square = OpenSuppliesSquares.findFree(position, OpenSuppliesSquares.SEARCH_RADIUS, taken)[1]
    end
    if not square then return nil end
    local hours = spec.hours or DEFAULT_HOURS
    local life = math.floor(math.min((hours + 1) * STEPS_PER_HOUR * LIFE_FACTOR, MAX_LIFE))
    local fire = IsoFire.new(getCell(), square, true, ENERGY, life, true)
    fire:getModData()[OpenSuppliesFlames.MARK] = look
    if spec.on then
        fire:getModData()[OpenSuppliesFlames.RIGHT] = math.floor(right + 0.5)
        fire:getModData()[OpenSuppliesFlames.UP] = math.floor(up + 0.5)
    end
    square:AddTileObject(fire)
    fire:transmitCompleteItemToClients()
    OpenSuppliesFlames.show(fire)
    -- Nothing else belongs into the flames.
    if not spec.on then taken[OpenSuppliesSquares.getKey(square:getX(), square:getY())] = true end
    table.insert(getFires(), {
        x = square:getX(),
        y = square:getY(),
        z = square:getZ(),
        ends = getGameTime():getWorldAgeHours() + hours,
    })
    return fire
end

local function update()
    local fires = getFires()
    local now = getGameTime():getWorldAgeHours()
    local burning = {}
    for i = #fires, 1, -1 do
        local place = fires[i]
        local square = getSquare(place.x, place.y, place.z)
        if square then
            local fire = OpenSuppliesFlames.find(square)
            if not fire then
                -- Somebody removed it.
                table.remove(fires, i)
            elseif now >= place.ends then
                square:transmitRemoveItemFromSquare(fire)
                table.remove(fires, i)
            else
                OpenSuppliesFlames.show(fire)
                table.insert(burning, { x = place.x, y = place.y, z = place.z })
            end
        end
    end
    if #burning > 0 and isServer() then sendServerCommand("OpenSupplies", "fires", { places = burning }) end
end

Events.EveryOneMinute.Add(update)
