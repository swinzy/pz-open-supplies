-- Creates items, and the crates and piles that hold them.
if isClient() then return end

require "OpenSuppliesSquares"

OpenSuppliesItems = {}

-- On a container: the event it belongs to, and what was in it.
local MARK = "OpenSuppliesEvent"
local CONTENTS = "OpenSuppliesContents"

local CONTAINER_SPRITES = {
    militaryCrate = "location_military_generic_01_0",
}

-- An item is "Base.Axe", { "Base.Axe", 2 } or a bag with things in it: { "Base.Suitcase", contains = { ... } }.
local function readItem(entry)
    if type(entry) == "table" then return entry[1], entry[2] or 1, entry.contains end
    return entry, 1, nil
end

-- Creates all items of a list and hands them to a function.
function OpenSuppliesItems.forEach(items, log, use)
    for _, entry in ipairs(items) do
        local name, count, contents = readItem(entry)
        for _ = 1, count do
            local item = instanceItem(name)
            if not item then
                log("unknown item skipped: " .. tostring(name))
                break
            end
            if contents then
                if instanceof(item, "InventoryContainer") then
                    OpenSuppliesItems.fill(item:getInventory(), contents, log)
                else
                    log(name .. " is no bag, so nothing was put into it")
                end
            end
            use(item)
        end
    end
end

function OpenSuppliesItems.fill(container, items, log)
    OpenSuppliesItems.forEach(items, log, function(item) container:AddItem(item) end)
end

local function placeContainer(square, sprite, items, id, log)
    local object = IsoObject.new(getCell(), square, sprite)
    object:getModData()[MARK] = id
    object:createContainersFromSpriteProperties()
    local container = object:getContainer()
    -- Explored: the game must not add its own loot.
    container:setExplored(true)
    OpenSuppliesItems.fill(container, items, log)
    square:AddTileObject(object)
    object:transmitCompleteItemToClients()
    return object
end

-- 'fixed': free squares for supplies with an 'at', by supply.
function OpenSuppliesItems.placeContainers(supplies, squares, fixed, vehiclesById, id, log)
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

--- Puts items on the ground. Returns them.
function OpenSuppliesItems.placeOnGround(spec, scene, position, taken, log)
    local items = {}
    local squares
    if spec.at then
        squares = OpenSuppliesSquares.findAt(spec.at, scene, OpenSuppliesSquares.FIXED_RADIUS, taken)
    else
        squares = OpenSuppliesSquares.findFree(position, OpenSuppliesSquares.SEARCH_RADIUS, taken)
    end
    if #squares == 0 then return items end
    OpenSuppliesItems.forEach(spec.items or {}, log, function(item)
        local square = squares[1]
        if not spec.at or spec.scatter then square = squares[ZombRand(#squares) + 1] end
        square:AddWorldInventoryItem(item, ZombRandFloat(0.1, 0.9), ZombRandFloat(0.1, 0.9), 0)
        -- Sandbox options can remove items that lie around for some hours. These are waiting to be found.
        if item:getWorldItem() then item:getWorldItem():setIgnoreRemoveSandbox(true) end
        table.insert(items, item)
    end)
    return items
end

-- The IDs of all items. It changes when somebody takes something out or puts something in.
local function describeContents(object)
    local items = object:getContainer():getItems()
    local ids = {}
    for i = 0, items:size() - 1 do table.insert(ids, items:get(i):getID()) end
    table.sort(ids)
    return table.concat(ids, ",")
end

--- Remembers what is in containers, to see later whether somebody touched them.
function OpenSuppliesItems.rememberContents(containers)
    for _, object in ipairs(containers) do
        if object:getContainer() then object:getModData()[CONTENTS] = describeContents(object) end
    end
end

--- Removes the containers of an event that nobody touched, and returns how many were removed and kept.
function OpenSuppliesItems.clean(position, id)
    local result = { removed = 0, kept = 0 }
    for _, square in ipairs(OpenSuppliesSquares.get(position, OpenSuppliesSquares.SEARCH_RADIUS)) do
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
