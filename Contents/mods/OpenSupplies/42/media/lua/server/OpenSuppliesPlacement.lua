-- Puts the contents of an event into the loaded world.
if isClient() then return end

require "OpenSuppliesKeys"
require "OpenSuppliesGroups"
require "OpenSuppliesLayout"
require "OpenSuppliesOutfits"

OpenSuppliesPlacement = {}

-- How far from its place an event may move to find free squares.
local SEARCH_RADIUS = 5
-- Zombies stand in this larger area, and vehicles may reach into it. All of it must be loaded.
local LOAD_RADIUS = 8
-- How far a fixed scene may move along and across its axis to find room.
local SCENE_SHIFT_ALONG = 10
local SCENE_SHIFT_ACROSS = 3
-- Free squares around the middle of a vehicle without a fixed place, along it and to its sides.
local VEHICLE_HALF_LENGTH = 3
local VEHICLE_HALF_WIDTH = 1
-- How far from a new vehicle the game may put its key.
local KEY_RADIUS = 10
-- How far from its fixed place anything but a vehicle may be put, if something is in the way.
local FIXED_RADIUS = 2
-- Zombies come back when they are farther from their place than this, unless the story mod says otherwise.
local STAY_WITHIN = 12
-- On a container: the event it belongs to, and what was in it. On a square: the events placed here.
local MARK = "OpenSuppliesEvent"
local CONTENTS = "OpenSuppliesContents"
local PLACED_EVENTS = "OpenSuppliesEvents"

local CONTAINER_SPRITES = {
    militaryCrate = "location_military_generic_01_0",
}

--- True if the whole area is loaded. Chunks are 8 squares wide, so steps of 8 miss none.
-- @param radius in squares, 8 by default
function OpenSuppliesPlacement.isLoaded(position, radius)
    radius = math.ceil((radius or LOAD_RADIUS) / 8) * 8
    for dx = -radius, radius, 8 do
        for dy = -radius, radius, 8 do
            -- Ground level: other levels have no squares where nothing is built.
            if not getSquare(position.x + dx, position.y + dy, 0) then return false end
        end
    end
    return true
end

--- All squares around a position, nearest first.
local function getSquares(position, radius)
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

-- The mark is saved with the map, together with what was placed.
function OpenSuppliesPlacement.mark(position, id)
    local square = getSquares(position, 0)[1]
    local data = square:getModData()
    data[PLACED_EVENTS] = data[PLACED_EVENTS] or {}
    data[PLACED_EVENTS][id] = true
end

function OpenSuppliesPlacement.isMarked(position, id)
    local square = getSquares(position, 0)[1]
    local marks = square and square:hasModData() and square:getModData()[PLACED_EVENTS]
    return marks ~= nil and marks ~= false and marks[id] == true
end

local function getKey(x, y) return x .. "," .. y end

-- 'taken': squares used by the vehicles of this event, by key. The game does not count a new vehicle
-- as standing there before its next update.
local function isFree(square, taken)
    return square ~= nil and square:isFree(true) and not square:isWaterSquare()
        and not square:isVehicleIntersecting() and not taken[getKey(square:getX(), square:getY())]
end

local function findFreeSquares(position, radius, taken)
    local free = {}
    for _, square in ipairs(getSquares(position, radius)) do
        if isFree(square, taken) then table.insert(free, square) end
    end
    return free
end

--- True if there is any room for the event.
function OpenSuppliesPlacement.hasRoom(position)
    return #findFreeSquares(position, SEARCH_RADIUS, {}) > 0
end

-- An item is "Base.Axe" or { "Base.Axe", 2 }.
local function readItem(entry)
    if type(entry) == "table" then return entry[1], entry[2] or 1 end
    return entry, 1
end

-- Creates all items of a list and hands them to a function.
local function forEachItem(items, log, use)
    for _, entry in ipairs(items) do
        local name, count = readItem(entry)
        for _ = 1, count do
            local item = instanceItem(name)
            if not item then
                log("unknown item skipped: " .. tostring(name))
                break
            end
            use(item)
        end
    end
end

local function fill(container, items, log)
    forEachItem(items, log, function(item) container:AddItem(item) end)
end

local function placeContainer(square, sprite, items, id, log)
    local object = IsoObject.new(getCell(), square, sprite)
    object:getModData()[MARK] = id
    object:createContainersFromSpriteProperties()
    local container = object:getContainer()
    -- Explored: the game must not add its own loot.
    container:setExplored(true)
    fill(container, items, log)
    square:AddTileObject(object)
    object:transmitCompleteItemToClients()
    return object
end

-- 'fixed': free squares for supplies with an 'at', by supply.
local function placeContainers(supplies, squares, fixed, vehiclesById, id, log)
    local containers, used = {}, 0
    for _, supply in ipairs(supplies) do
        local sprite = CONTAINER_SPRITES[supply.container]
        if not sprite then
            log("unknown container skipped: " .. tostring(supply.container))
        else
            for i = 1, supply.count or 1 do
                local square
                if fixed[supply] then
                    square = fixed[supply][i]
                else
                    used = used + 1
                    square = squares[used]
                end
                if not square then
                    log("not enough free squares, some containers of " .. id .. " are missing")
                    return containers
                end
                local container = placeContainer(square, sprite, supply.items or {}, id, log)
                local vehicle = i == 1 and supply.keyFor and vehiclesById[supply.keyFor]
                if vehicle then
                    local key = vehicle:createVehicleKey()
                    container:getContainer():AddItem(key)
                    sendAddItemToContainer(container:getContainer(), key)
                end
                table.insert(containers, container)
            end
        end
    end
    return containers
end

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

-- True if a vehicle can stand on all these squares. One that touches anything solid would be thrown into the air.
local function isRoom(footprint, z, taken)
    local isCovered = {}
    for _, point in ipairs(footprint) do isCovered[getKey(point.x, point.y)] = true end
    for _, point in ipairs(footprint) do
        local square = getSquare(point.x, point.y, z)
        if not isFree(square, taken) or not square:isOutside() or hasPost(square) then return false end
        for _, wall in ipairs(getWalls(square)) do
            if wall[3] and isCovered[getKey(point.x + wall[1], point.y + wall[2])] then return false end
        end
    end
    return true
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

-- How far a vehicle without a fixed place may be turned from its axis, in degrees. With more it would leave
-- the squares that were checked.
local MAX_TURN = 4
local MAX_VEHICLE_ATTEMPTS = 20

-- Tries the free places one after the other. Returns the vehicle, or nil.
local function spawnVehicle(script, skin, position, taken)
    local attempts = 0
    local isNorthSouthFirst = ZombRand(2) == 0
    for _, square in ipairs(getSquares(position, SEARCH_RADIUS)) do
        for _, isNorthSouth in ipairs({ isNorthSouthFirst, not isNorthSouthFirst }) do
            local footprint = getFootprint(square, isNorthSouth)
            if isRoom(footprint, square:getZ(), taken) then
                local degrees = (isNorthSouth and 90 or 0) + ZombRand(2) * 180 + ZombRand(-MAX_TURN, MAX_TURN + 1)
                local vehicle = spawnAt(script, skin, square:getX() + 0.5, square:getY() + 0.5, square:getZ(), degrees, false)
                if vehicle then
                    for _, point in ipairs(footprint) do taken[getKey(point.x, point.y)] = true end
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

-- Takes the game's own key out of the vehicle, or off the ground or out of a container near it.
local function removeSpawnedKey(vehicle, keyId)
    for i = 0, vehicle:getPartCount() - 1 do
        local container = vehicle:getPartByIndex(i):getItemContainer()
        if container and OpenSuppliesKeys.removeFrom(container, keyId) then return true end
    end
    local place = { x = math.floor(vehicle:getX()), y = math.floor(vehicle:getY()), z = math.floor(vehicle:getZ()) }
    for _, square in ipairs(getSquares(place, KEY_RADIUS)) do
        local worldObjects = square:getWorldObjects()
        for i = worldObjects:size() - 1, 0, -1 do
            local object = worldObjects:get(i)
            local item = object:getItem()
            -- The key may be on a key ring.
            if item and (item:getKeyId() == keyId or instanceof(item, "InventoryContainer")
                and item:getInventory():haveThisKeyId(keyId)) then
                square:transmitRemoveItemFromSquare(object)
                return true
            end
        end
        local objects = square:getObjects()
        for i = 0, objects:size() - 1 do
            local container = objects:get(i):getContainer()
            local key, holder = nil, nil
            if container then key, holder = OpenSuppliesKeys.removeFrom(container, keyId) end
            if key then
                sendRemoveItemFromContainer(holder, key)
                return true
            end
        end
    end
    return false
end

-- The game often leaves a key near a new vehicle, or gives it to a zombie that was already there. Where the
-- event says who has the key, that one must not exist.
local function changeLock(vehicle)
    -- The game may add a key each time the vehicle loads, unless it was moved before.
    vehicle:setPreviouslyMoved(true)
    -- The game's key in the ignition fits, so it may stay.
    if vehicle:isKeysInIgnition() then return end
    local old = vehicle:getKeyId()
    if vehicle:getKeySpawned() and not removeSpawnedKey(vehicle, old) then
        OpenSuppliesKeys.removeAtDeath(old)
    end
    vehicle:setKeyId(ZombRand(100000000))
end

-- How often a vehicle is made again because it has a key that it must not have.
local MAX_KEY_ATTEMPTS = 10
local KEY_IGNITION = "ignition"
local KEY_GLOVE_BOX = "gloveBox"

-- The key that belongs to the vehicle itself, by its 'key'.
local function placeKey(vehicle, where, log)
    if where == KEY_IGNITION then
        if not vehicle:isKeysInIgnition() then vehicle:setCurrentKey(vehicle:createVehicleKey()) end
        -- Nobody can use it behind locked doors.
        for _, name in ipairs({ "DoorFrontLeft", "DoorFrontRight" }) do
            local part = vehicle:getPartById(name)
            if part and part:getDoor() then part:getDoor():setLocked(false) end
        end
    elseif where == KEY_GLOVE_BOX then
        local part = vehicle:getPartById("GloveBox")
        if part and part:getItemContainer() then
            part:getItemContainer():AddItem(vehicle:createVehicleKey())
        else
            log("no glove box for the key of " .. vehicle:getScriptName() .. ", it is in the ignition")
            placeKey(vehicle, KEY_IGNITION, log)
        end
    elseif where then
        log("unknown 'key' of a vehicle: " .. tostring(where))
    end
end

local function placeVehicle(entry, scene, position, isKeyHeld, taken, log)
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
        if trunk then fill(trunk, spec.items, log) else log(entry.script .. " has no trunk for its items") end
    end
    if isKeyHeld or spec.key ~= nil then changeLock(vehicle) end
    if spec.key then placeKey(vehicle, spec.key, log) end
    return vehicle
end

-- The free squares around a fixed place, nearest first.
local function findSquaresAt(at, scene, radius, taken)
    local x, y = OpenSuppliesLayout.toWorld(OpenSuppliesLayout.getPose(at), scene.origin, scene.direction)
    return findFreeSquares({ x = math.floor(x), y = math.floor(y), z = scene.origin.z }, radius, taken)
end

local function placeZombies(spec, scene, position, taken, log)
    local zombies = {}
    local squares
    if spec.at then
        squares = findSquaresAt(spec.at, scene, FIXED_RADIUS, taken)
    else
        squares = findFreeSquares(position, LOAD_RADIUS, taken)
    end
    if #squares == 0 then return zombies end
    local outfit, femaleChance = OpenSuppliesOutfits.choose(spec.outfit, spec.femaleChance, log)
    for _ = 1, spec.count or 1 do
        local square = squares[ZombRand(#squares) + 1]
        -- Without an outfit, everybody has other clothes.
        if not spec.outfit then outfit = OpenSuppliesOutfits.choose(nil, nil, log) end
        local added = addZombiesInOutfit(square:getX(), square:getY(), square:getZ(), 1, outfit, femaleChance)
        for i = 0, added:size() - 1 do table.insert(zombies, added:get(i)) end
    end
    return zombies
end

-- Clients already know the corpse, but not what is added now.
local function addToCorpse(corpse, item)
    corpse:getContainer():AddItem(item)
    sendAddItemToContainer(corpse:getContainer(), item)
end

local function placeCorpses(spec, scene, position, taken, log)
    local corpses = {}
    local squares
    if spec.at then
        squares = findSquaresAt(spec.at, scene, FIXED_RADIUS, taken)
    else
        squares = findFreeSquares(position, SEARCH_RADIUS, taken)
    end
    for i = 1, spec.count or 1 do
        -- At a fixed place the nearest ones, or else anywhere.
        local square = spec.at and squares[i] or squares[ZombRand(math.max(1, #squares)) + 1]
        if not square then break end
        local direction = nil
        if spec.at and spec.at.angle then
            direction = IsoDirections.fromAngle(math.rad((scene.direction + spec.at.angle) % 360))
        end
        local outfit, femaleChance = OpenSuppliesOutfits.choose(spec.outfit, spec.femaleChance, log)
        local corpse = RandomizedWorldBase.createRandomDeadBody(square, direction, false, spec.blood or 5, 0,
            outfit, femaleChance)
        if corpse then
            -- The game lets some of them stand up again.
            corpse:setFakeDead(false)
            forEachItem(spec.items or {}, log, function(item) addToCorpse(corpse, item) end)
            table.insert(corpses, corpse)
        end
    end
    return corpses
end

local function placeGroundItems(spec, scene, position, taken, log)
    local items = {}
    local squares
    if spec.at then
        squares = findSquaresAt(spec.at, scene, FIXED_RADIUS, taken)
    else
        squares = findFreeSquares(position, SEARCH_RADIUS, taken)
    end
    if #squares == 0 then return items end
    forEachItem(spec.items or {}, log, function(item)
        local square = squares[1]
        if not spec.at or spec.scatter then square = squares[ZombRand(#squares) + 1] end
        square:AddWorldInventoryItem(item, ZombRandFloat(0.1, 0.9), ZombRandFloat(0.1, 0.9), 0)
        table.insert(items, item)
    end)
    return items
end

local function placeScenery(spec, scene, position, taken, log)
    if not spec.sprite or not IsoSpriteManager.instance:getNamedMap():containsKey(spec.sprite) then
        log("unknown sprite skipped: " .. tostring(spec.sprite))
        return nil
    end
    local squares
    if spec.at then
        squares = findSquaresAt(spec.at, scene, 1, taken)
    else
        squares = findFreeSquares(position, SEARCH_RADIUS, taken)
    end
    local square = squares[1]
    if not square then return nil end
    local object = IsoObject.new(getCell(), square, spec.sprite)
    square:AddTileObject(object)
    object:transmitCompleteItemToClients()
    return object
end

-- Used if the game does not know the size of a vehicle.
local DEFAULT_SIZE = { length = 4.6, width = 2, forward = 0 }

local function getSize(scriptName)
    local script = getScriptManager():getVehicle(scriptName)
    local extents = script and script:getExtents()
    if not extents then return DEFAULT_SIZE end
    return { length = extents:z(), width = extents:x(), forward = script:getCenterOfMassOffset():z() }
end

-- Chooses the vehicles and works out where the fixed ones stand in their scene.
local function prepareVehicles(what, log)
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

local function getSceneRadius(what, vehicles)
    local radius = 0
    local function add(pose, extra)
        radius = math.max(radius, math.sqrt(pose.along * pose.along + pose.across * pose.across) + extra)
    end
    for _, entry in ipairs(vehicles) do
        if entry.pose then add(entry.pose, entry.size.length) end
    end
    for _, kind in ipairs({ "supplies", "zombies", "corpses", "groundItems", "scenery" }) do
        for _, spec in ipairs(what[kind] or {}) do
            if spec.at then add(OpenSuppliesLayout.getPose(spec.at), FIXED_RADIUS) end
        end
    end
    return radius
end

-- Kept free around each fixed vehicle, in squares.
local CLEARANCE = 0.2

local function isSceneFree(vehicles, origin, direction)
    for _, entry in ipairs(vehicles) do
        if entry.pose then
            local footprint = OpenSuppliesLayout.getSquares(entry.pose, entry.size, origin, direction, CLEARANCE)
            if not isRoom(footprint, origin.z, {}) then return false end
        end
    end
    return true
end

-- Moves the scene as little as possible until all its vehicles have room.
local function findSceneOrigin(vehicles, position, direction)
    local shifts = {}
    for along = -SCENE_SHIFT_ALONG, SCENE_SHIFT_ALONG do
        for across = -SCENE_SHIFT_ACROSS, SCENE_SHIFT_ACROSS do
            -- Rather along the road than off it.
            table.insert(shifts, { along = along, across = across, angle = 0,
                cost = math.abs(along) + 3 * math.abs(across) + (along < 0 and 0.2 or 0) + (across < 0 and 0.1 or 0) })
        end
    end
    table.sort(shifts, function(a, b) return a.cost < b.cost end)
    local middle = { x = position.x + 0.5, y = position.y + 0.5 }
    for _, shift in ipairs(shifts) do
        local x, y = OpenSuppliesLayout.toWorld(shift, middle, direction)
        local origin = { x = x, y = y, z = position.z }
        if isSceneFree(vehicles, origin, direction) then return origin end
    end
    return nil
end

--- Makes a scene from contents, before anything is placed: its vehicles are chosen and its place is found.
-- The result says instead if the map around is not loaded yet (isWaiting) or has no room (isTooLarge).
function OpenSuppliesPlacement.prepare(what, position, log)
    local scene = {
        what = what,
        vehicles = prepareVehicles(what, log),
        direction = position.direction or 0,
        origin = { x = position.x + 0.5, y = position.y + 0.5, z = position.z },
    }
    local radius = getSceneRadius(what, scene.vehicles)
    if radius == 0 then return scene end
    if not OpenSuppliesPlacement.isLoaded(position, radius + SCENE_SHIFT_ALONG + SCENE_SHIFT_ACROSS) then
        return { isWaiting = true }
    end
    scene.origin = findSceneOrigin(scene.vehicles, position, scene.direction)
    if not scene.origin then return { isTooLarge = true } end
    return scene
end

local function hasVehicle(what, id)
    for _, spec in ipairs(what.vehicles or {}) do
        if spec.id == id then return true end
    end
    return false
end

local function addAll(list, others)
    for _, other in ipairs(others) do table.insert(list, other) end
end

--- Places a scene and returns the new objects, as lists by kind.
function OpenSuppliesPlacement.place(scene, position, id, withSupplies, log)
    local what = scene.what
    local objects = { containers = {}, vehicles = {}, zombies = {}, corpses = {}, groundItems = {}, scenery = {} }
    local isKeyHeld, vehiclesById, taken = {}, {}, {}
    for _, specs in ipairs({ what.zombies or {}, what.corpses or {}, withSupplies and what.supplies or {} }) do
        for _, spec in ipairs(specs) do
            if spec.keyFor then
                isKeyHeld[spec.keyFor] = true
                if not hasVehicle(what, spec.keyFor) then
                    log("'keyFor' needs the 'id' of a vehicle: " .. tostring(spec.keyFor))
                end
            end
        end
    end
    -- The largest first, while there is room. Nothing else may stand where a fixed vehicle will be.
    for _, entry in ipairs(scene.vehicles) do
        if entry.pose then
            for _, point in ipairs(OpenSuppliesLayout.getSquares(entry.pose, entry.size, scene.origin, scene.direction)) do
                taken[getKey(point.x, point.y)] = true
            end
        end
    end
    for _, entry in ipairs(scene.vehicles) do
        local vehicleId = entry.spec.id
        local vehicle = placeVehicle(entry, scene, position, vehicleId ~= nil and isKeyHeld[vehicleId], taken, log)
        if vehicle then
            table.insert(objects.vehicles, vehicle)
            if vehicleId then vehiclesById[vehicleId] = vehicle end
        end
    end
    for _, spec in ipairs(what.scenery or {}) do
        local object = placeScenery(spec, scene, position, taken, log)
        if object then table.insert(objects.scenery, object) end
    end
    if withSupplies then
        local fixed = {}
        for _, supply in ipairs(what.supplies or {}) do
            if supply.at then
                fixed[supply] = findSquaresAt(supply.at, scene, FIXED_RADIUS, taken)
                for i = 1, math.min(supply.count or 1, #fixed[supply]) do
                    taken[getKey(fixed[supply][i]:getX(), fixed[supply][i]:getY())] = true
                end
            end
        end
        objects.containers = placeContainers(what.supplies or {}, findFreeSquares(position, SEARCH_RADIUS, taken),
            fixed, vehiclesById, id, log)
        for _, spec in ipairs(what.groundItems or {}) do
            addAll(objects.groundItems, placeGroundItems(spec, scene, position, taken, log))
        end
    end
    for _, spec in ipairs(what.corpses or {}) do
        local corpses = placeCorpses(spec, scene, position, taken, log)
        local vehicle = spec.keyFor and vehiclesById[spec.keyFor]
        if vehicle and corpses[1] then addToCorpse(corpses[1], vehicle:createVehicleKey()) end
        addAll(objects.corpses, corpses)
    end
    for _, spec in ipairs(what.zombies or {}) do
        local group = placeZombies(spec, scene, position, taken, log)
        addAll(objects.zombies, group)
        local vehicle = spec.keyFor and vehiclesById[spec.keyFor]
        local key = vehicle and { id = vehicle:getKeyId(), name = vehicle:createVehicleKey():getName() } or nil
        local stayWithin = spec.stayWithin
        if stayWithin == nil then stayWithin = STAY_WITHIN end
        OpenSuppliesGroups.add(group, position, {
            eventId = id, name = spec.id,
            stayWithin = stayWithin, stayStill = spec.stayStill, ignoresSounds = spec.ignoresSounds, key = key,
        })
    end
    OpenSuppliesGroups.update()
    return objects
end

-- The IDs of all items. It changes when somebody takes something out or puts something in.
local function describeContents(object)
    local items = object:getContainer():getItems()
    local ids = {}
    for i = 0, items:size() - 1 do table.insert(ids, items:get(i):getID()) end
    table.sort(ids)
    return table.concat(ids, ",")
end

function OpenSuppliesPlacement.rememberContents(containers)
    for _, object in ipairs(containers) do
        if object:getContainer() then object:getModData()[CONTENTS] = describeContents(object) end
    end
end

--- Removes the containers of an event that nobody touched, and returns how many were removed and kept.
function OpenSuppliesPlacement.clean(position, id)
    local result = { removed = 0, kept = 0 }
    for _, square in ipairs(getSquares(position, SEARCH_RADIUS)) do
        local objects = square:getObjects()
        for i = objects:size() - 1, 0, -1 do
            local object = objects:get(i)
            if object:hasModData() and object:getModData()[MARK] == id then
                if object:getContainer() and object:getModData()[CONTENTS] == describeContents(object) then
                    square:transmitRemoveItemFromSquare(object)
                    result.removed = result.removed + 1
                else
                    result.kept = result.kept + 1
                end
            end
        end
    end
    return result
end
