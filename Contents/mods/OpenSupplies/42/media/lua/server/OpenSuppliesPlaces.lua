-- Chooses the place of an event. The place does not have to be loaded.
if isClient() then return end

require "OpenSuppliesLayout"

OpenSuppliesPlaces = {}

local MAX_ATTEMPTS = 500
-- An event would appear before the eyes of a player who is already there. Farther away nobody sees it.
local MIN_PLAYER_DISTANCE = 60

function OpenSuppliesPlaces.isPosition(where)
    return type(where) == "table" and type(where.x) == "number" and type(where.y) == "number"
        and (where.z == nil or type(where.z) == "number")
        and (where.direction == nil or type(where.direction) == "number")
end

local function isRange(value)
    return type(value) == "table" and type(value.min) == "number" and type(value.max) == "number"
        and value.min >= 0 and value.max >= value.min
end

--- Returns what is wrong with a 'where', or nil.
function OpenSuppliesPlaces.getProblem(where)
    if type(where) == "function" or OpenSuppliesPlaces.isPosition(where) then return nil end
    if type(where) ~= "table" then return "'where' must be a table or a function" end
    local area = where.area
    if area ~= nil then
        if type(area) ~= "table" or type(area.x1) ~= "number" or type(area.y1) ~= "number"
            or type(area.x2) ~= "number" or type(area.y2) ~= "number" or area.x1 > area.x2 or area.y1 > area.y2 then
            return "'area' needs x1, y1, x2 and y2, the smaller ones first"
        end
    end
    if where.nearPlayer ~= nil and not isRange(where.nearPlayer) then return "'nearPlayer' needs min and max" end
    if where.zones ~= nil and type(where.zones) ~= "table" then return "'zones' must be a list" end
    if where.avoid ~= nil and type(where.avoid) ~= "table" then return "'avoid' must be a table" end
    local straight = where.straight
    if straight ~= nil then
        if type(straight) ~= "table" or type(straight.length) ~= "number" or type(straight.width) ~= "number" then
            return "'straight' needs length and width"
        end
        if not where.zones then return "'straight' needs zones" end
    end
    if not (area or where.nearPlayer or where.zones) then
        return "'where' needs a position, area, nearPlayer or zones"
    end
    return nil
end

local function pickPlayer()
    if not isServer() then return getSpecificPlayer(0) end
    local players = getOnlinePlayers()
    if players:size() == 0 then return nil end
    return players:get(ZombRand(players:size()))
end

--- True if a player is closer to a place than this distance.
function OpenSuppliesPlaces.isNearPlayer(x, y, distance)
    local players = {}
    if isServer() then
        local online = getOnlinePlayers()
        for i = 0, online:size() - 1 do table.insert(players, online:get(i)) end
    else
        for i = 0, 3 do table.insert(players, getSpecificPlayer(i)) end
    end
    for _, player in ipairs(players) do
        local dx, dy = x - player:getX(), y - player:getY()
        if math.sqrt(dx * dx + dy * dy) < distance then return true end
    end
    return false
end

-- Zone types that the game leaves out when it loads a map's objects.lua, because it takes them from the
-- biome images instead, and only when an area is first generated. Lua cannot read those images, so the
-- rectangles are read here from the same file. FarmLand and TownZone still match the images well;
-- much of Vegitation is forest now.
local MAP_FILE_TYPES = {
    DeepForest = true, Farm = true, FarmLand = true, Forest = true,
    TownZone = true, TrailerPark = true, Vegitation = true,
}

-- Rectangles of each zone type: from the map files at start, the others from the loaded map on first use.
local mapFileZones = {}
local gridZones

local function addZone(zones, key, x, y, width, height)
    if width <= 0 or height <= 0 then return end
    zones[key] = zones[key] or {}
    table.insert(zones[key], { x = x, y = y, width = width, height = height })
end

local function readMapFiles()
    mapFileZones = {}
    local directories = getLotDirectories()
    for i = 0, directories:size() - 1 do
        local file = "media/maps/" .. directories:get(i) .. "/objects.lua"
        if fileExists(file) then
            -- The file fills this global table. The game loads it the same way.
            objects = {}
            reloadLuaFile(file)
            for _, zone in ipairs(objects) do
                if MAP_FILE_TYPES[zone.type] and zone.z == 0 and zone.x and zone.width and zone.height then
                    addZone(mapFileZones, zone.type, zone.x, zone.y, zone.width, zone.height)
                end
            end
            objects = {}
        end
    end
end

local function readGrid()
    gridZones = {}
    local grid = getWorld():getMetaGrid()
    local size = getCellSizeInSquares()
    local minX, minY = getCellMinX(), getCellMinY()
    for cellX = minX, getCellMaxX() do
        for cellY = minY, getCellMaxY() do
            if grid:hasCell(cellX - minX, cellY - minY) then
                local zones = grid:getZonesIntersecting(cellX * size, cellY * size, 0, size - 1, size - 1)
                for i = 0, zones:size() - 1 do
                    local zone = zones:get(i)
                    local x, y = zone:getX(), zone:getY()
                    -- A zone across several cells is listed in each: take it from the cell of its corner.
                    if zone:getType() and math.floor(x / size) == cellX and math.floor(y / size) == cellY then
                        addZone(gridZones, zone:getType(), x, y, zone:getWidth(), zone:getHeight())
                    end
                end
            end
        end
    end
end

local function getZonesOfType(zoneType)
    if MAP_FILE_TYPES[zoneType] then return mapFileZones[zoneType] or {} end
    if not gridZones then readGrid() end
    return gridZones[zoneType] or {}
end

-- The parts of these zones inside the area, and their total size. The world is far larger than the
-- drawn map, so random points in all of it would almost never hit a zone.
local function getCandidates(zoneTypes, area)
    local candidates, total = {}, 0
    for _, zoneType in ipairs(zoneTypes) do
        for _, zone in ipairs(getZonesOfType(zoneType)) do
            local x1, y1, x2, y2 = zone.x, zone.y, zone.x + zone.width, zone.y + zone.height
            if area then
                x1, y1 = math.max(x1, area.x1), math.max(y1, area.y1)
                x2, y2 = math.min(x2, area.x2 + 1), math.min(y2, area.y2 + 1)
            end
            if x1 < x2 and y1 < y2 then
                total = total + (x2 - x1) * (y2 - y1)
                table.insert(candidates, { x1 = x1, y1 = y1, x2 = x2, y2 = y2, sum = total, zoneType = zoneType })
            end
        end
    end
    return candidates, total
end

-- A random point, with the same chance for every square of the candidates.
local function pickPoint(candidates, total)
    local target = ZombRandFloat(0, 1) * total
    local low, high = 1, #candidates
    while low < high do
        local middle = math.floor((low + high) / 2)
        if candidates[middle].sum > target then high = middle else low = middle + 1 end
    end
    local rectangle = candidates[low]
    return ZombRand(rectangle.x1, rectangle.x2), ZombRand(rectangle.y1, rectangle.y2), rectangle
end

-- Zones of the loaded map, such as roads, can have any shape inside their rectangle.
local function isInZone(x, y, zoneType)
    if not zoneType or MAP_FILE_TYPES[zoneType] then return true end
    local zones = getZones(x, y, 0)
    for i = 0, zones and zones:size() - 1 or -1 do
        if zones:get(i):getType() == zoneType then return true end
    end
    return false
end

local ROAD = "Nav"
local ROAD_LENGTH = 40

--- The direction of the road at this place in degrees, or nil if there is none.
function OpenSuppliesPlaces.getRoadDirection(x, y)
    local road = OpenSuppliesLayout.getStraight(x + 0.5, y + 0.5,
        function(squareX, squareY) return isInZone(squareX, squareY, ROAD) end, ROAD_LENGTH)
    return road and road.direction
end

-- The straight piece of the zone around a point, if it is long and wide enough.
local function findStraight(x, y, rectangle, straight)
    local function isInside(squareX, squareY)
        -- Zones from the map files are known only as rectangles.
        if MAP_FILE_TYPES[rectangle.zoneType] then
            return squareX >= rectangle.x1 and squareX < rectangle.x2 and squareY >= rectangle.y1
                and squareY < rectangle.y2
        end
        return isInZone(squareX, squareY, rectangle.zoneType)
    end
    local found = OpenSuppliesLayout.getStraight(x + 0.5, y + 0.5, isInside, math.max(straight.length, ROAD_LENGTH))
    if found and found.length >= straight.length and found.width >= straight.width then return found end
    return nil
end

--- True if a safehouse is closer to a place than this distance.
function OpenSuppliesPlaces.isNearSafehouse(x, y, distance)
    return SafeHouse.getSafehouseOverlapping(x - distance, y - distance, x + distance + 1, y + distance + 1) ~= nil
end

local function isAvoided(x, y, avoid)
    if avoid.buildings then
        local distance = avoid.buildings
        local buildings = ArrayList.new()
        getWorld():getMetaGrid():getBuildingsIntersecting(x - distance, y - distance,
            distance * 2 + 1, distance * 2 + 1, buildings)
        if buildings:size() > 0 then return true end
    end
    return avoid.safehouses ~= nil and OpenSuppliesPlaces.isNearSafehouse(x, y, avoid.safehouses)
end

local function intersect(a, b)
    return {
        x1 = math.max(a.x1, b.x1), y1 = math.max(a.y1, b.y1),
        x2 = math.min(a.x2, b.x2), y2 = math.min(a.y2, b.y2),
    }
end

local function isInRange(x, y, player, range)
    local dx, dy = x - player:getX(), y - player:getY()
    local distance = math.sqrt(dx * dx + dy * dy)
    return distance >= range.min and distance <= range.max
end

--- Returns a position that meets the rules, or nil if none was found.
function OpenSuppliesPlaces.choose(where)
    if OpenSuppliesPlaces.isPosition(where) then return where end

    local area = where.area
    local range = where.nearPlayer
    local player
    if range then
        player = pickPlayer()
        if not player then return nil end
        local x, y = math.floor(player:getX()), math.floor(player:getY())
        local around = { x1 = x - range.max, y1 = y - range.max, x2 = x + range.max, y2 = y + range.max }
        area = area and intersect(area, around) or around
    end

    local candidates, total
    if where.zones then
        candidates, total = getCandidates(where.zones, area)
    elseif area.x1 <= area.x2 and area.y1 <= area.y2 then
        total = (area.x2 + 1 - area.x1) * (area.y2 + 1 - area.y1)
        candidates = { { x1 = area.x1, y1 = area.y1, x2 = area.x2 + 1, y2 = area.y2 + 1, sum = total } }
    end
    if not candidates or #candidates == 0 then return nil end

    for _ = 1, MAX_ATTEMPTS do
        local x, y, rectangle = pickPoint(candidates, total)
        local direction
        local isGood = isInZone(x, y, rectangle.zoneType)
        if isGood and where.straight then
            local found = findStraight(x, y, rectangle, where.straight)
            isGood = found ~= nil
            if found then x, y, direction = math.floor(found.x), math.floor(found.y), found.direction + ZombRand(2) * 180 end
        end
        -- With 'nearPlayer', the story mod says how near it may be.
        if player then
            isGood = isGood and isInRange(x, y, player, range)
        else
            isGood = isGood and not OpenSuppliesPlaces.isNearPlayer(x, y, MIN_PLAYER_DISTANCE)
        end
        if isGood and not (where.avoid and isAvoided(x, y, where.avoid)) then
            return { x = x, y = y, z = 0, direction = direction }
        end
    end
    return nil
end

Events.OnLoadMapZones.Add(readMapFiles)
