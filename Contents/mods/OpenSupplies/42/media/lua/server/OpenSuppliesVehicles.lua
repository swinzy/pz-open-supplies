-- Chooses and places the vehicles of an event.
if isClient() then return end

require "OpenSuppliesItems"
require "OpenSuppliesKeys"
require "OpenSuppliesLayout"
require "OpenSuppliesSquares"

OpenSuppliesVehicles = {}

-- Free squares around the middle of a vehicle without a fixed place, along it and to its sides.
local VEHICLE_HALF_LENGTH = 3
local VEHICLE_HALF_WIDTH = 1
-- How far a vehicle without a fixed place may be turned from its axis, in degrees. With more it would leave
-- the squares that were checked.
local MAX_TURN = 4
local MAX_VEHICLE_ATTEMPTS = 20
-- How often a vehicle is made again because it has a key that it must not have.
local MAX_KEY_ATTEMPTS = 10
-- Used if the game does not know the size of a vehicle.
local DEFAULT_SIZE = { length = 4.6, width = 2, forward = 0 }

-- A script is "Base.Van" or a list of { "Base.Van", weight }. Vehicles of mods that are missing are left out.
local function pickScript(scripts, log)
    if type(scripts) == "string" then scripts = { { scripts, 1 } } end
    local known, total = {}, 0
    for _, entry in ipairs(scripts or {}) do
        local weight = entry[2] or 1
        if weight > 0 and getScriptManager():getVehicle(entry[1]) then
            total = total + weight
            table.insert(known, { name = entry[1], sum = total })
        end
    end
    local target = ZombRandFloat(0, 1) * total
    for _, entry in ipairs(known) do
        if target < entry.sum then return entry.name end
    end
    if #known > 0 then return known[#known].name end
    log("vehicle skipped: none of its scripts exists")
    return nil
end

-- The smashed version of a vehicle and its skin, or the vehicle itself if the game has none.
local function getSmashedScript(script, side)
    local definition = SmashedCarDefinitions and SmashedCarDefinitions.cars[script]
    local smashed = definition and definition[string.lower(side)]
    if not smashed then return script, nil end
    return smashed, definition.skin
end

local function getSize(scriptName)
    local script = getScriptManager():getVehicle(scriptName)
    local extents = script and script:getExtents()
    if not extents then return DEFAULT_SIZE end
    return { length = extents:z(), width = extents:x(), forward = script:getCenterOfMassOffset():z() }
end

--- Chooses the vehicles and works out where the fixed ones stand in their scene.
function OpenSuppliesVehicles.prepare(what, log)
    local vehicles, byId = {}, {}
    for _, spec in ipairs(what.vehicles or {}) do
        local script = pickScript(spec.script, log)
        if script then
            -- Spawned directly: setSmashed on a new vehicle removes it, and the game then refuses the smashed one.
            local skin
            if spec.smashed then script, skin = getSmashedScript(script, spec.smashed) end
            local entry = { spec = spec, script = script, skin = skin }
            if spec.at then
                entry.pose, entry.size = OpenSuppliesLayout.getPose(spec.at), getSize(script)
                if spec.hits then
                    local other = byId[spec.hits]
                    if not other or not other.pose then
                        log("'hits' needs the 'id' of a vehicle listed before, with an 'at': " .. tostring(spec.hits))
                    elseif not OpenSuppliesLayout.driveInto(entry.pose, entry.size, other.pose, other.size) then
                        log(script .. " misses the vehicle that it should hit")
                    end
                end
            end
            if spec.id then byId[spec.id] = entry end
            table.insert(vehicles, entry)
        end
    end
    return vehicles
end

-- The coordinates a vehicle in the middle of this square would cover.
local function getFootprint(square, isNorthSouth)
    local halfX = isNorthSouth and VEHICLE_HALF_WIDTH or VEHICLE_HALF_LENGTH
    local halfY = isNorthSouth and VEHICLE_HALF_LENGTH or VEHICLE_HALF_WIDTH
    local footprint = {}
    for dx = -halfX, halfX do
        for dy = -halfY, halfY do
            table.insert(footprint, { x = square:getX() + dx, y = square:getY() + dy })
        end
    end
    return footprint
end

-- The game's own stories put their vehicles at any place and angle. Any story has the functions for it.
local builder

-- Returns the vehicle, or nil if the game refuses it because it touches another one.
local function spawnAt(script, skin, x, y, z, degrees, isFlipped)
    builder = builder or RVSCarCrash.new()
    local angle = math.rad(degrees % 360)
    local vehicle
    -- "bad" is only a list of vehicles that the game needs to know; the script decides.
    if isFlipped then
        vehicle = builder:addVehicleFlipped(nil, x, y, z + 0.25, angle, "bad", script, skin, nil)
    else
        vehicle = builder:addVehicle(nil, x, y, z, angle, "bad", script, skin, nil, false)
    end
    -- Only a vehicle that was added to the world has physics. The others are returned all the same.
    if not vehicle or not vehicle:getController() then return nil end
    -- Those functions make wrecks. Without other orders, all vehicles of an event are in the same good state.
    vehicle:setGeneralPartCondition(1.3, 10)
    vehicle:setRust(0)
    return vehicle
end

-- Tries the free places one after the other. Returns the vehicle, or nil.
local function spawnVehicle(script, skin, position, taken)
    local attempts = 0
    local isNorthSouthFirst = ZombRand(2) == 0
    for _, square in ipairs(OpenSuppliesSquares.get(position, OpenSuppliesSquares.SEARCH_RADIUS)) do
        for _, isNorthSouth in ipairs({ isNorthSouthFirst, not isNorthSouthFirst }) do
            local footprint = getFootprint(square, isNorthSouth)
            if OpenSuppliesSquares.isRoom(footprint, square:getZ(), taken) then
                local degrees = (isNorthSouth and 90 or 0) + ZombRand(2) * 180 + ZombRand(-MAX_TURN, MAX_TURN + 1)
                local x, y = square:getX() + 0.5, square:getY() + 0.5
                local vehicle = spawnAt(script, skin, x, y, square:getZ(), degrees, false)
                if vehicle then
                    for _, point in ipairs(footprint) do taken[OpenSuppliesSquares.getKey(point.x, point.y)] = true end
                    return vehicle
                end
                attempts = attempts + 1
                if attempts >= MAX_VEHICLE_ATTEMPTS then return nil end
            end
        end
    end
    return nil
end

-- A vehicle in a fixed scene. Returns nil if the game refuses it.
local function spawnFixedVehicle(entry, origin, direction)
    local x, y, degrees = OpenSuppliesLayout.toWorld(entry.pose, origin, direction)
    return spawnAt(entry.script, entry.skin, x, y, origin.z, degrees, entry.spec.flipped)
end

local function setCondition(vehicle, condition)
    for i = 0, vehicle:getPartCount() - 1 do
        local value = condition + ZombRand(-10, 11)
        vehicle:getPartByIndex(i):setCondition(math.max(0, math.min(100, value)))
    end
end

local function getTrunk(vehicle)
    for _, name in ipairs({ "TruckBed", "TruckBedOpen", "TrailerTrunk" }) do
        local part = vehicle:getPartById(name)
        if part and part:getItemContainer() then return part:getItemContainer() end
    end
    return nil
end

--- Places one of the prepared vehicles. Returns it, or nil if there is no room.
function OpenSuppliesVehicles.place(entry, scene, position, isKeyHeld, taken, log)
    local spec = entry.spec
    local vehicle
    for _ = 1, MAX_KEY_ATTEMPTS do
        if entry.pose then
            vehicle = spawnFixedVehicle(entry, scene.origin, scene.direction)
        else
            vehicle = spawnVehicle(entry.script, entry.skin, position, taken)
        end
        -- A key in the ignition cannot be taken out from here.
        if not vehicle or spec.key ~= false or not vehicle:isKeysInIgnition() then break end
        vehicle:permanentlyRemove()
        vehicle = nil
    end
    if not vehicle then
        log("no room for " .. entry.script)
        return nil
    end
    if spec.condition then setCondition(vehicle, spec.condition) end
    if spec.rust then vehicle:setRust(spec.rust) end
    if spec.fuel then
        local tank = vehicle:getPartById("GasTank")
        if tank then tank:setContainerContentAmount(tank:getContainerCapacity() * spec.fuel) end
    end
    if spec.items then
        local trunk = getTrunk(vehicle)
        if trunk then
            OpenSuppliesItems.fill(trunk, spec.items, log)
        else
            log(entry.script .. " has no trunk for its items")
        end
    end
    if isKeyHeld or spec.key ~= nil then OpenSuppliesKeys.changeLock(vehicle) end
    if spec.key then OpenSuppliesKeys.place(vehicle, spec.key, log) end
    return vehicle
end
