-- Keys of vehicles: those that a story asks for, and those that the game makes by itself and that must not exist.
if isClient() then return end

require "OpenSuppliesSquares"

OpenSuppliesKeys = {}

-- How far from a new vehicle the game may put its key.
local KEY_RADIUS = 10
local KEY_IGNITION = "ignition"
local KEY_GLOVE_BOX = "gloveBox"

--- Removes a key from a container or a key ring in it. Returns the key and what it was in, or nil.
function OpenSuppliesKeys.removeFrom(container, keyId)
    local key = container:haveThisKeyId(keyId)
    if not key then return nil end
    local holder = key:getContainer() or container
    holder:Remove(key)
    return key, holder
end

-- Keys that the game gave to some zombie and that fit nothing any more, by ID. Not saved, because the
-- zombie does not keep its key either when its area unloads.
local uselessKeys = {}

--- The zombie that has this key will lose it when it dies: until then nobody can tell which one it is.
function OpenSuppliesKeys.removeAtDeath(keyId)
    uselessKeys[keyId] = true
end

local function removeUselessKeys(zombie)
    local found = {}
    for keyId in pairs(uselessKeys) do
        if OpenSuppliesKeys.removeFrom(zombie:getInventory(), keyId) then table.insert(found, keyId) end
    end
    for _, keyId in ipairs(found) do uselessKeys[keyId] = nil end
end

-- Takes the game's own key out of the vehicle, or off the ground or out of a container near it.
local function removeSpawnedKey(vehicle, keyId)
    for i = 0, vehicle:getPartCount() - 1 do
        local container = vehicle:getPartByIndex(i):getItemContainer()
        if container and OpenSuppliesKeys.removeFrom(container, keyId) then return true end
    end
    local place = { x = math.floor(vehicle:getX()), y = math.floor(vehicle:getY()), z = math.floor(vehicle:getZ()) }
    for _, square in ipairs(OpenSuppliesSquares.get(place, KEY_RADIUS)) do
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
function OpenSuppliesKeys.changeLock(vehicle)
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

--- The key that belongs to the vehicle itself, by its 'key'.
function OpenSuppliesKeys.place(vehicle, where, log)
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
            OpenSuppliesKeys.place(vehicle, KEY_IGNITION, log)
        end
    elseif where then
        log("unknown 'key' of a vehicle: " .. tostring(where))
    end
end

Events.OnZombieDead.Add(removeUselessKeys)
