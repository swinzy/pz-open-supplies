-- Puts the contents of an event into the loaded world.
if isClient() then return end

require "OpenSuppliesFires"
require "OpenSuppliesGroups"
require "OpenSuppliesItems"
require "OpenSuppliesLayout"
require "OpenSuppliesOutfits"
require "OpenSuppliesSquares"
require "OpenSuppliesVehicles"

OpenSuppliesPlacement = {}

-- How far a fixed scene may move along and across its axis to find room.
local SCENE_SHIFT_ALONG = 10
local SCENE_SHIFT_ACROSS = 3
-- Kept free around each fixed vehicle, in squares.
local CLEARANCE = 0.2
-- Zombies come back when they are farther from their place than this, unless the story mod says otherwise.
local STAY_WITHIN = 12
-- On a square: the events placed here.
local PLACED_EVENTS = "OpenSuppliesEvents"

OpenSuppliesPlacement.isLoaded = OpenSuppliesSquares.isLoaded
OpenSuppliesPlacement.rememberContents = OpenSuppliesItems.rememberContents
OpenSuppliesPlacement.clean = OpenSuppliesItems.clean

-- The mark is saved with the map, together with what was placed.
function OpenSuppliesPlacement.mark(position, id)
    local square = OpenSuppliesSquares.get(position, 0)[1]
    local data = square:getModData()
    data[PLACED_EVENTS] = data[PLACED_EVENTS] or {}
    data[PLACED_EVENTS][id] = true
end

function OpenSuppliesPlacement.isMarked(position, id)
    local square = OpenSuppliesSquares.get(position, 0)[1]
    local marks = square and square:hasModData() and square:getModData()[PLACED_EVENTS]
    return marks ~= nil and marks ~= false and marks[id] == true
end

--- True if there is any room for the event.
function OpenSuppliesPlacement.hasRoom(position)
    return #OpenSuppliesSquares.findFree(position, OpenSuppliesSquares.SEARCH_RADIUS, {}) > 0
end

local function getSceneRadius(what, vehicles)
    local radius = 0
    local function add(pose, extra)
        radius = math.max(radius, math.sqrt(pose.along * pose.along + pose.across * pose.across) + extra)
    end
    for _, entry in ipairs(vehicles) do
        if entry.pose then add(entry.pose, entry.size.length) end
    end
    for _, kind in ipairs({ "supplies", "zombies", "corpses", "groundItems", "scenery", "fires" }) do
        for _, spec in ipairs(what[kind] or {}) do
            -- On a vehicle, the vehicle itself was counted before.
            if spec.at and not spec.on then add(OpenSuppliesLayout.getPose(spec.at), OpenSuppliesSquares.FIXED_RADIUS) end
        end
    end
    return radius
end

local function isSceneFree(vehicles, origin, direction)
    for _, entry in ipairs(vehicles) do
        if entry.pose then
            local footprint = OpenSuppliesLayout.getSquares(entry.pose, entry.size, origin, direction, CLEARANCE)
            if not OpenSuppliesSquares.isRoom(footprint, origin.z, {}) then return false end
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
        vehicles = OpenSuppliesVehicles.prepare(what, log),
        direction = position.direction or 0,
        origin = { x = position.x + 0.5, y = position.y + 0.5, z = position.z },
    }
    local radius = getSceneRadius(what, scene.vehicles)
    if radius == 0 then return scene end
    if not OpenSuppliesSquares.isLoaded(position, radius + SCENE_SHIFT_ALONG + SCENE_SHIFT_ACROSS) then
        return { isWaiting = true }
    end
    local first = scene.direction
    for turn = 0, position.isAnyDirection and 270 or 0, 90 do
        scene.direction = (first + turn) % 360
        scene.origin = findSceneOrigin(scene.vehicles, position, scene.direction)
        if scene.origin then return scene end
    end
    return { isTooLarge = true }
end

local function placeZombies(spec, scene, position, taken, log)
    local zombies = {}
    local squares
    if spec.at then
        squares = OpenSuppliesSquares.findAt(spec.at, scene, OpenSuppliesSquares.FIXED_RADIUS, taken)
    else
        squares = OpenSuppliesSquares.findFree(position, OpenSuppliesSquares.LOAD_RADIUS, taken)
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
        squares = OpenSuppliesSquares.findAt(spec.at, scene, OpenSuppliesSquares.FIXED_RADIUS, taken)
    else
        squares = OpenSuppliesSquares.findFree(position, OpenSuppliesSquares.SEARCH_RADIUS, taken)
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
            OpenSuppliesItems.forEach(spec.items or {}, log, function(item) addToCorpse(corpse, item) end)
            table.insert(corpses, corpse)
        end
    end
    return corpses
end

local function placeScenery(spec, scene, position, taken, log)
    if not spec.sprite or not IsoSpriteManager.instance:getNamedMap():containsKey(spec.sprite) then
        log("unknown sprite skipped: " .. tostring(spec.sprite))
        return nil
    end
    local squares
    if spec.at then
        squares = OpenSuppliesSquares.findAt(spec.at, scene, 1, taken)
    else
        squares = OpenSuppliesSquares.findFree(position, OpenSuppliesSquares.SEARCH_RADIUS, taken)
    end
    local square = squares[1]
    if not square then return nil end
    local object = IsoObject.new(getCell(), square, spec.sprite)
    square:AddTileObject(object)
    object:transmitCompleteItemToClients()
    return object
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
    local objects = {
        containers = {}, vehicles = {}, zombies = {}, corpses = {}, groundItems = {}, scenery = {}, fires = {},
    }
    local isKeyHeld, vehiclesById, posesById, taken = {}, {}, {}, {}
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
            local footprint = OpenSuppliesLayout.getSquares(entry.pose, entry.size, scene.origin, scene.direction)
            for _, point in ipairs(footprint) do
                taken[OpenSuppliesSquares.getKey(point.x, point.y)] = true
            end
        end
    end
    for _, entry in ipairs(scene.vehicles) do
        local vehicleId = entry.spec.id
        local isHeld = vehicleId ~= nil and isKeyHeld[vehicleId]
        local vehicle = OpenSuppliesVehicles.place(entry, scene, position, isHeld, taken, log)
        if vehicle then
            table.insert(objects.vehicles, vehicle)
            if vehicleId then
                vehiclesById[vehicleId] = vehicle
                posesById[vehicleId] = entry.pose
            end
        end
    end
    for _, spec in ipairs(what.scenery or {}) do
        local object = placeScenery(spec, scene, position, taken, log)
        if object then table.insert(objects.scenery, object) end
    end
    for _, spec in ipairs(what.fires or {}) do
        local fire = OpenSuppliesFires.place(spec, scene, position, taken, posesById, log)
        if fire then table.insert(objects.fires, fire) end
    end
    if withSupplies then
        local fixed = {}
        for _, supply in ipairs(what.supplies or {}) do
            if supply.at then
                fixed[supply] = OpenSuppliesSquares.findAt(supply.at, scene, OpenSuppliesSquares.FIXED_RADIUS, taken)
                for i = 1, math.min(supply.count or 1, #fixed[supply]) do
                    taken[OpenSuppliesSquares.getKey(fixed[supply][i]:getX(), fixed[supply][i]:getY())] = true
                end
            end
        end
        local squares = OpenSuppliesSquares.findFree(position, OpenSuppliesSquares.SEARCH_RADIUS, taken)
        objects.containers = OpenSuppliesItems.placeContainers(what.supplies or {}, squares, fixed, vehiclesById, id, log)
        for _, spec in ipairs(what.groundItems or {}) do
            addAll(objects.groundItems, OpenSuppliesItems.placeOnGround(spec, scene, position, taken, log))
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
