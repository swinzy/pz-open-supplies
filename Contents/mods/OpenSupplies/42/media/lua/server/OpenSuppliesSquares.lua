-- Finds squares of the loaded map where something can stand.
if isClient() then return end

require "OpenSuppliesLayout"

OpenSuppliesSquares = {}

-- How far from its place an event may move to find free squares.
OpenSuppliesSquares.SEARCH_RADIUS = 5
-- Zombies stand in this larger area, and vehicles may reach into it. All of it must be loaded.
OpenSuppliesSquares.LOAD_RADIUS = 8
-- How far from its fixed place anything but a vehicle may be put, if something is in the way.
OpenSuppliesSquares.FIXED_RADIUS = 2

--- True if the whole area is loaded. Chunks are 8 squares wide, so steps of 8 miss none.
-- @param radius in squares, 8 by default
function OpenSuppliesSquares.isLoaded(position, radius)
    radius = math.ceil((radius or OpenSuppliesSquares.LOAD_RADIUS) / 8) * 8
    for dx = -radius, radius, 8 do
        for dy = -radius, radius, 8 do
            -- Ground level: other levels have no squares where nothing is built.
            if not getSquare(position.x + dx, position.y + dy, 0) then return false end
        end
    end
    return true
end

--- All squares around a position, nearest first.
function OpenSuppliesSquares.get(position, radius)
    local found = {}
    for dx = -radius, radius do
        for dy = -radius, radius do
            local square = getSquare(position.x + dx, position.y + dy, position.z)
            if square then
                table.insert(found, { square = square, distance = dx * dx + dy * dy, dx = dx, dy = dy })
            end
        end
    end
    table.sort(found, function(a, b)
        if a.distance ~= b.distance then return a.distance < b.distance end
        if a.dx ~= b.dx then return a.dx < b.dx end
        return a.dy < b.dy
    end)
    local squares = {}
    for _, entry in ipairs(found) do table.insert(squares, entry.square) end
    return squares
end

--- The key of a square in tables such as 'taken'.
function OpenSuppliesSquares.getKey(x, y) return x .. "," .. y end

--- True if somebody can stand there.
-- @param taken squares used by the vehicles of this event, by key. The game does not count a
--   new vehicle as standing there before its next update.
function OpenSuppliesSquares.isFree(square, taken)
    return square ~= nil and square:isFree(true) and not square:isWaterSquare()
        and not square:isVehicleIntersecting()
        and not taken[OpenSuppliesSquares.getKey(square:getX(), square:getY())]
end

--- The free squares around a position, nearest first.
function OpenSuppliesSquares.findFree(position, radius, taken)
    local free = {}
    for _, square in ipairs(OpenSuppliesSquares.get(position, radius)) do
        if OpenSuppliesSquares.isFree(square, taken) then table.insert(free, square) end
    end
    return free
end

--- The free squares around a fixed place, nearest first.
function OpenSuppliesSquares.findAt(at, scene, radius, taken)
    local x, y = OpenSuppliesLayout.toWorld(OpenSuppliesLayout.getPose(at), scene.origin, scene.direction)
    return OpenSuppliesSquares.findFree({ x = math.floor(x), y = math.floor(y), z = scene.origin.z }, radius, taken)
end

-- Things that a person can pass, but that stop a vehicle although their square counts as free: lamp posts
-- and whatever has a shape of its own for the physics.
local function hasPost(square)
    local properties = square:getProperties()
    if properties:has(IsoFlagType.blocksight) or properties:has("PhysicsMesh") then return true end
    local shape = properties:get("PhysicsShape")
    if shape and shape ~= "Floor" and not string.find(shape, "^Wall") then return true end
    local objects = square:getObjects()
    for i = 0, objects:size() - 1 do
        local sprite = objects:get(i):getSprite()
        local name = sprite and sprite:getName()
        if name and string.find(name, "lighting_outdoor_", 1, true) then return true end
    end
    return false
end

-- Walls and fences stand on an edge of their square, usually the north or west one.
local function getWalls(square)
    local properties = square:getProperties()
    local shape = properties:get("PhysicsShape")
    return {
        { 0, -1, properties:has(IsoFlagType.collideN) or properties:has(IsoFlagType.windowN)
            or properties:has(IsoFlagType.doorN) or shape == "WallN" },
        { -1, 0, properties:has(IsoFlagType.collideW) or properties:has(IsoFlagType.windowW)
            or properties:has(IsoFlagType.doorW) or shape == "WallW" },
        { 0, 1, shape == "WallS" },
        { 1, 0, shape == "WallE" },
    }
end

--- True if a vehicle can stand on all these squares. One that touches anything solid would be thrown into the air.
function OpenSuppliesSquares.isRoom(footprint, z, taken)
    local isCovered = {}
    for _, point in ipairs(footprint) do isCovered[OpenSuppliesSquares.getKey(point.x, point.y)] = true end
    for _, point in ipairs(footprint) do
        local square = getSquare(point.x, point.y, z)
        if not OpenSuppliesSquares.isFree(square, taken) or not square:isOutside() or hasPost(square) then
            return false
        end
        for _, wall in ipairs(getWalls(square)) do
            local neighbor = OpenSuppliesSquares.getKey(point.x + wall[1], point.y + wall[2])
            if wall[3] and isCovered[neighbor] then return false end
        end
    end
    return true
end
