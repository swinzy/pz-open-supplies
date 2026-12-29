if isClient() then return end
require "OpenSupplies"

local X, Y = 10900, 10030

local function placeNow(what, position, id, withSupplies, log)
    local scene = OpenSuppliesPlacement.prepare(what, position, log)
    if scene.isWaiting or scene.isTooLarge then return nil, scene end
    return OpenSuppliesPlacement.place(scene, position, id, withSupplies, log), scene
end

-- What stands around the place, to understand why something did not fit.
local function describeRoom()
    local counts = { nothing = 0, blocked = 0, moving = 0, vehicle = 0 }
    for x = X - 12, X + 12 do
        for y = Y - 12, Y + 12 do
            local square = getSquare(x, y, 0)
            if not square then
                counts.nothing = counts.nothing + 1
            elseif square:isVehicleIntersecting() then
                counts.vehicle = counts.vehicle + 1
            elseif not square:isFree(false) then
                counts.blocked = counts.blocked + 1
            elseif not square:isFree(true) then
                counts.moving = counts.moving + 1
            end
        end
    end
    return "of 625 squares: missing=" .. counts.nothing .. " blocked=" .. counts.blocked .. " moving=" .. counts.moving
        .. " vehicle=" .. counts.vehicle
end

local function report()
    if not getSquare(X, Y, 0) then
        print("[Check] unloaded pending=" .. #OpenSupplies.getPending())
        return
    end
    local crates, items = 0, 0
    for x = X - 7, X + 7 do
        for y = Y - 7, Y + 7 do
            local square = getSquare(x, y, 0)
            local objects = square and square:getObjects()
            for i = 0, objects and objects:size() - 1 or -1 do
                local object = objects:get(i)
                if object:hasModData() and object:getModData().OpenSuppliesEvent then
                    crates = crates + 1
                    items = items + object:getContainer():getItems():size()
                end
            end
        end
    end
    print("[Check] loaded crates=" .. crates .. " items=" .. items .. " pending=" .. #OpenSupplies.getPending())
end

-- The rules for places need the real map.
local function checkPlaces(zoneType, distance)
    local where = { zones = { zoneType } }
    if distance then where.avoid = { buildings = distance, safehouses = 100 } end
    local found, wrong = 0, 0
    local text = ""
    local before = getTimestampMs()
    for _ = 1, 50 do
        local place = OpenSuppliesPlaces.choose(where)
        if place then
            found = found + 1
            text = text .. " " .. place.x .. "," .. place.y
            for x = place.x - (distance or 0), place.x + (distance or -1), 5 do
                for y = place.y - (distance or 0), place.y + (distance or -1), 5 do
                    if getWorld():getMetaGrid():getRoomAt(x, y, 0) then wrong = wrong + 1 end
                end
            end
        end
    end
    print("[Check] points " .. zoneType .. text)
    print("[Check] places " .. zoneType .. " found=" .. found .. " wrong=" .. wrong
        .. " ms=" .. (getTimestampMs() - before))
end

-- Somebody takes the axe out of one of the two crates.
Events.OnOpenSuppliesPlaced.Add(function(event)
    if event.type ~= "OpenSuppliesTest.ShortLived" then return end
    ModData.getOrCreate("OpenSuppliesCheck").touch = 2
end)

local function touch()
    local data = ModData.getOrCreate("OpenSuppliesCheck")
    if not data.touch then return end
    data.touch = data.touch - 1
    if data.touch > 0 then return end
    data.touch = nil
    local objects = getSquare(X, Y, 0):getObjects()
    for i = 0, objects:size() - 1 do
        local container = objects:get(i):getContainer()
        if container and objects:get(i):hasModData() then container:getItems():clear() end
    end
    print("[Check] touched one crate")
end

local function findVehicles(radius)
    radius = radius or 8
    local found, seen = {}, {}
    for x = X - radius, X + radius do
        for y = Y - radius, Y + radius do
            local square = getSquare(x, y, 0)
            local vehicle = square and square:getVehicleContainer()
            if vehicle and not seen[vehicle:getId()] then
                seen[vehicle:getId()] = true
                table.insert(found, vehicle)
            end
        end
    end
    return found
end

-- All zombies near the place, or those with one outfit. A zombie that was loaded again may tell the wrong
-- outfit until it dies.
local function findZombies(outfit)
    local found = {}
    local zombies = getCell():getZombieList()
    for i = 0, zombies:size() - 1 do
        local zombie = zombies:get(i)
        if (not outfit or zombie:getOutfitName() == outfit) and math.abs(zombie:getX() - X) < 60 and math.abs(zombie:getY() - Y) < 60 then
            table.insert(found, zombie)
        end
    end
    return found
end

-- Removes the cars that the map has parked near the place. Its squares are free from the next tick on.
local function clearVehicles()
    local vehicles = findVehicles(40)
    for _, vehicle in ipairs(vehicles) do vehicle:permanentlyRemove() end
    print("[Check] removed parked vehicles: " .. #vehicles)
end

-- Removes zombies and bodies, those of earlier rounds too, so that they do not fill the place.
local function clearZombies()
    for _, zombie in ipairs(findZombies(nil)) do
        zombie:removeFromWorld()
        zombie:removeFromSquare()
    end
    for x = X - 40, X + 40 do
        for y = Y - 40, Y + 40 do
            local square = getSquare(x, y, 0)
            local bodies = square and square:getStaticMovingObjects()
            for i = bodies and bodies:size() - 1 or -1, 0, -1 do
                if instanceof(bodies:get(i), "IsoDeadBody") then square:removeCorpse(bodies:get(i), false) end
            end
        end
    end
end

-- After the group was unloaded and loaded again: kill it and look for the key.
local wasUnloaded, isDone = false, false
local function checkGroup()
    if require("OpenSuppliesCheckScenario") ~= "group" or isDone then return end
    local events = ModData.getOrCreate("OpenSupplies")
    if not getSquare(X, Y, 0) then wasUnloaded = events.groups ~= nil and #events.groups > 0 return end
    local van
    for _, vehicle in ipairs(findVehicles()) do
        local axes = 0
        local bed = vehicle:getPartById("TruckBed")
        if bed and bed:getItemContainer() then axes = bed:getItemContainer():getCountType("Base.Axe") end
        print("[Check] vehicle " .. vehicle:getScriptName() .. " engine=" .. tostring(vehicle:getPartById("Engine")
            and vehicle:getPartById("Engine"):getCondition()) .. " axes=" .. axes)
        -- By its items: the map may have parked another van here.
        if vehicle:getScriptName() == "Base.Van" and axes == 2 then van = vehicle end
    end
    local survivors, crew = findZombies("Survivalist"), findZombies("AirCrew")
    print("[Check] group survivors=" .. #survivors .. " crew=" .. #crew)
    local all = findZombies(nil)
    if not wasUnloaded or not van or #all < 6 then return end
    isDone = true
    local keys = 0
    local function look(zombie)
        print("[Check] dead " .. tostring(zombie:getOutfitName()) .. " at " .. zombie:getX() .. "," .. zombie:getY()
            .. " groups left=" .. #events.groups)
        local items = zombie:getInventory():getItems()
        for i = 0, items:size() - 1 do
            if items:get(i):getFullType() == "Base.CarKey" and items:get(i):getKeyId() == van:getKeyId() then
                print("[Check] found " .. items:get(i):getName())
                keys = keys + 1
            end
        end
    end
    Events.OnZombieDead.Add(look)
    for _, zombie in ipairs(all) do zombie:Kill(nil) end
    print("[Check] matching keys=" .. keys)
end

-- Starts the event once per new world; a restart must find it again.
Events.EveryOneMinute.Add(function()
    local data = ModData.getOrCreate("OpenSuppliesCheck")
    if not data.started then
        data.started = true
        -- run.sh puts the name of the scenario into this file.
        local types = { clean = "OpenSuppliesTest.ShortLived", group = "OpenSuppliesTest.Group" }
        OpenSupplies.start(types[require("OpenSuppliesCheckScenario")] or "OpenSuppliesTest.Crate")
        checkPlaces("FarmLand", 30)
        checkPlaces("Nav", 5)
        checkPlaces("TownZone", nil)
    end
    touch()
    checkGroup()
    report()
end)

-- Places a van again and again among zombies that were there before, beside a counter. Only the key given
-- to the group may be left, never the game's own.
local ROUNDS = 40
local round, ticks, isReady, wrong, badRounds = 0, 0, false, 0, 0
local where = { zombie = 0, counter = 0, ground = 0, vehicle = 0 }
local counter, van, right, dying
local others = 0

-- The key of a vehicle that the map parked near here is a proper key.
local function fitsOther(key)
    local vehicles = getCell():getVehicles():iterator()
    while vehicles:hasNext() do
        local vehicle = vehicles:next()
        if vehicle ~= van and vehicle:getKeyId() == key:getKeyId() then return true end
    end
    return false
end

local function countKey(key, place)
    if key:getFullType() ~= "Base.CarKey" then return end
    if key:getKeyId() == van:getKeyId() then
        right = right + 1
    elseif key:getName() == van:createVehicleKey():getName() then
        if fitsOther(key) then others = others + 1 return end
        print("[Check] useless key " .. key:getKeyId() .. " in round " .. round .. " " .. place)
        wrong = wrong + 1
        where[place] = where[place] + 1
    end
end

local function countKeys(container, place)
    local items = container:getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        countKey(item, place)
        if instanceof(item, "InventoryContainer") then countKeys(item:getInventory(), place) end
    end
end

local function runRound()
    right = 0
    local placed = placeNow({
        vehicles = { { id = "van", script = "Base.Van" } },
        zombies = { { outfit = "AirCrew", count = 2, keyFor = "van" } },
    }, { x = X, y = Y, z = 0 }, "stray" .. round, false, print)
    van = placed.vehicles[1]
    if not van then print("[Check] no van in round " .. round) return end
    local isInIgnition = van:isKeysInIgnition()
    dying = true
    for _, zombie in ipairs(findZombies(nil)) do zombie:Kill(nil) end
    dying = false
    countKeys(counter:getContainer(), "counter")
    counter:getContainer():getItems():clear()
    for i = 0, van:getPartCount() - 1 do
        local container = van:getPartByIndex(i):getItemContainer()
        if container and not isInIgnition then countKeys(container, "vehicle") end
    end
    for x = X - 16, X + 16 do
        for y = Y - 16, Y + 16 do
            local square = getSquare(x, y, 0)
            local objects = square and square:getWorldObjects()
            for i = objects and objects:size() - 1 or -1, 0, -1 do
                local item = objects:get(i):getItem()
                countKey(item, "ground")
                if instanceof(item, "InventoryContainer") then countKeys(item:getInventory(), "ground") end
                square:transmitRemoveItemFromSquare(objects:get(i))
            end
        end
    end
    if right ~= 1 then badRounds = badRounds + 1 end
    van:permanentlyRemove()
end

if require("OpenSuppliesCheckScenario") == "stray" then
    Events.OnZombieDead.Add(function(zombie)
        if dying then countKeys(zombie:getInventory(), "zombie") end
    end)
    Events.OnTick.Add(function()
        if round >= ROUNDS or not OpenSuppliesPlacement.isLoaded({ x = X, y = Y, z = 0 }) then return end
        ticks = ticks + 1
        if ticks % 5 ~= 0 then return end
        if not counter then
            local square = getSquare(X + 7, Y + 7, 0)
            counter = IsoObject.new(getCell(), square, "fixtures_counters_01_0")
            counter:createContainersFromSpriteProperties()
            square:AddTileObject(counter)
        end
        if not isReady then
            counter:getContainer():setExplored(round % 2 == 0)
            for _ = 1, 6 do
                addZombiesInOutfit(X + ZombRand(-7, 8), Y + ZombRand(-7, 8), 0, 1, "Survivalist", 50)
            end
            isReady = true
            return
        end
        isReady = false
        round = round + 1
        runRound()
        if round == ROUNDS then
            print("[Check] stray rounds=" .. round .. " bad=" .. badRounds .. " useless=" .. wrong .. " zombie="
                .. where.zombie .. " counter=" .. where.counter .. " ground=" .. where.ground
                .. " vehicle=" .. where.vehicle .. " others=" .. others)
        end
    end)
end

-- Two groups are led away from their place. One should be called back, the other is free to roam. A server
-- moves no zombies itself, so whoever is told to walk is put there.
if require("OpenSuppliesCheckScenario") == "home" then
    local groups, minutes = nil, 0
    local realStart = OpenSuppliesWalk.start
    OpenSuppliesWalk.start = function(zombie, x, y, z)
        print("[Check] told to walk to " .. x .. "," .. y .. ", idle=" .. tostring(realStart(zombie, x, y, z)))
        zombie:setX(x + 0.5)
        zombie:setY(y + 0.5)
    end
    local function describeGroup(name)
        local far, sum = 0, 0
        for _, zombie in ipairs(groups[name]) do
            local distance = math.sqrt((zombie:getX() - X) ^ 2 + (zombie:getY() - Y) ^ 2)
            sum = sum + distance
            if distance > 14 then far = far + 1 end
        end
        return " " .. name .. " far=" .. far .. " average=" .. math.floor(sum / #groups[name])
    end
    Events.EveryOneMinute.Add(function()
        if not OpenSuppliesPlacement.isLoaded({ x = X, y = Y, z = 0 }) then return end
        if not groups then
            groups = {}
            for name, stayWithin in pairs({ home = 12, free = false }) do
                groups[name] = placeNow({
                    zombies = { { outfit = "AirCrew", count = 6, stayWithin = stayWithin } },
                }, { x = X, y = Y, z = 0 }, name, false, print).zombies
            end
            -- Afterwards: placing an event calls everybody back at once.
            for _, group in pairs(groups) do
                for i, zombie in ipairs(group) do
                    zombie:setX(X - 6 + i)
                    zombie:setY(Y + 22)
                end
            end
        end
        -- One of the free group looks exactly like one that has to come back.
        if minutes == 0 then groups.free[1]:setPersistentOutfitID(groups.home[1]:getPersistentOutfitID()) end
        minutes = minutes + 1
        print("[Check] minute " .. minutes .. describeGroup("home") .. describeGroup("free"))
    end)
end

-- Fixed scenes in all directions, with all kinds of contents.
if require("OpenSuppliesCheckScenario") == "scenes" then
    local MODELS = { "Base.CarNormal", "Base.SmallCar", "Base.SUV", "Base.PickUpTruck", "Base.Van", "Base.StepVan",
        "Base.CarStationWagon", "Base.OffRoad", "Base.ModernCar" }
    local function pickModel() return MODELS[ZombRand(#MODELS) + 1] end
    local kinds = {
        side = function()
            return { vehicles = {
                { id = "a", script = pickModel(), at = { angle = 90 + ZombRand(-20, 21) }, smashed = "Right" },
                { script = pickModel(), at = { along = -8, across = ZombRandFloat(-0.7, 0.7) }, hits = "a", smashed = "Front" },
            } }
        end,
        headOn = function()
            return { vehicles = {
                { id = "a", script = pickModel(), at = { angle = 180 }, smashed = "Front" },
                { script = pickModel(), at = { along = -9, across = 0.5, angle = 5 }, hits = "a", smashed = "Front" },
            } }
        end,
        pileUp = function()
            local vehicles = {}
            for i = 1, 4 do
                vehicles[i] = { id = "car" .. i, script = pickModel(), hits = i > 1 and "car" .. (i - 1) or nil,
                    at = { along = 9 - 7 * i, across = ZombRandFloat(-0.4, 0.4), angle = ZombRand(-10, 11) } }
            end
            return { vehicles = vehicles }
        end,
        camp = function()
            return {
                vehicles = { { script = pickModel(), at = { angle = 30 }, flipped = true, condition = 20 } },
                supplies = { { container = "militaryCrate", items = { "Base.Axe" }, at = { along = -4 } } },
                corpses = { { outfit = "Tourist", count = 2, at = { along = 4, angle = 45 } }, { count = 1 } },
                groundItems = { { items = { "Base.Wrench", { "Base.Nails", 3 } }, at = { along = 0, across = 4 } } },
                scenery = { { sprite = "construction_01_8", at = { along = 6 } }, { sprite = "missing_01_1" } },
                zombies = { { outfit = "Tourist", count = 2, at = { along = -6 } } },
            }
        end,
    }
    local names = { "side", "headOn", "pileUp", "camp" }
    local round, ticks, last, isCleared, isDone = 0, 0, nil, false, false
    local result = { missing = 0, turned = 0, moved = 0, noRoom = 0, other = 0, widest = 0 }
    Events.OnTick.Add(function()
        if isDone or not OpenSuppliesPlacement.isLoaded({ x = X, y = Y, z = 0 }, 32) then return end
        ticks = ticks + 1
        if ticks % 2 ~= 0 then return end
        if last then
            for _, vehicle in ipairs(last.vehicles) do vehicle:permanentlyRemove() end
            for _, zombie in ipairs(last.zombies) do zombie:removeFromWorld() zombie:removeFromSquare() end
            for _, kind in ipairs({ "containers", "scenery" }) do
                for _, object in ipairs(last[kind]) do object:getSquare():transmitRemoveItemFromSquare(object) end
            end
            for _, corpse in ipairs(last.corpses) do corpse:getSquare():removeCorpse(corpse, false) end
            last = nil
            return
        end
        if round == 0 and not isCleared then
            isCleared = true
            clearVehicles()
            return
        end
        clearZombies()
        if round == 96 then
            isDone = true
            print("[Check] scenes rounds=" .. round .. " missing=" .. result.missing .. " turned=" .. result.turned
                .. " moved=" .. result.moved .. " other=" .. result.other .. " noRoom=" .. result.noRoom)
            return
        end
        round = round + 1
        local name = names[round % 4 + 1]
        local what = kinds[name]()
        local objects, scene = placeNow(what, { x = X, y = Y, z = 0, direction = (round * 15) % 360 }, "scene" .. round, true, print)
        if not objects then
            result.noRoom = result.noRoom + 1
            print("[Check] scene " .. name .. " no room, waiting=" .. tostring(scene.isWaiting))
            return
        end
        last = objects
        result.missing = result.missing + #what.vehicles - #objects.vehicles
        if #what.vehicles == #objects.vehicles then
            for i, entry in ipairs(scene.vehicles) do
                local vehicle = objects.vehicles[i]
                local x, y, degrees = OpenSuppliesLayout.toWorld(entry.pose, scene.origin, scene.direction)
                local forward = vehicle:getForwardVector(Vector3f.new())
                local dot = forward:x() * math.cos(math.rad(degrees)) + forward:z() * math.sin(math.rad(degrees))
                if dot < 0.99 and not entry.spec.flipped then
                    result.turned = result.turned + 1
                    print("[Check] turned " .. name .. " dot=" .. dot)
                end
                if math.abs(vehicle:getX() - x) + math.abs(vehicle:getY() - y) > 0.1 then result.moved = result.moved + 1 end
            end
        end
        if name == "camp" and (#objects.containers ~= 1 or #objects.corpses ~= 3 or #objects.groundItems ~= 4
            or #objects.scenery ~= 1 or #objects.zombies ~= 2) then
            result.other = result.other + 1
            print("[Check] camp containers=" .. #objects.containers .. " corpses=" .. #objects.corpses .. " items="
                .. #objects.groundItems .. " scenery=" .. #objects.scenery .. " zombies=" .. #objects.zombies .. " " .. describeRoom())
        end
    end)
end

-- Who has the key: every way to say it, again and again.
if require("OpenSuppliesCheckScenario") == "keys" then
    local MODELS = { "Base.CarNormal", "Base.SmallCar", "Base.SUV", "Base.PickUpTruck", "Base.Van", "Base.StepVan" }
    local KINDS = { "ignition", "gloveBox", "none", "supply", "corpse", "holder", "vanished", "coming" }
    local ROUNDS = 104
    local round, ticks, wrong, isCleared, isDone = 0, 0, 0, false, false

    local function countIn(container, keyId)
        local count = 0
        local items = container:getItems()
        for i = 0, items:size() - 1 do
            local item = items:get(i)
            if item:getFullType() == "Base.CarKey" and item:getKeyId() == keyId then count = count + 1 end
            if instanceof(item, "InventoryContainer") then count = count + countIn(item:getInventory(), keyId) end
        end
        return count
    end

    local function kill(zombie, keyId)
        zombie:Kill(nil)
        return countIn(zombie:getInventory(), keyId)
    end

    local function run(kind)
        ModData.getOrCreate("OpenSupplies").groups = {}
        local car = { id = "car", script = MODELS[ZombRand(#MODELS) + 1], at = { angle = 0 } }
        local what = { vehicles = { car } }
        if kind == "ignition" or kind == "gloveBox" then car.key = kind end
        if kind == "none" then car.key = false end
        if kind == "supply" then what.supplies = { { container = "militaryCrate", items = { "Base.Axe" }, keyFor = "car", at = { across = 4 } } } end
        if kind == "corpse" then what.corpses = { { outfit = "Tourist", count = 2, items = { "Base.Axe" }, keyFor = "car", at = { across = 4 } } } end
        if kind == "holder" or kind == "vanished" or kind == "coming" then
            what.zombies = {
                { outfit = "Foreman", count = 1, keyFor = "car", at = { across = 4 } },
                { outfit = "Foreman", count = 3, at = { across = -4 } },
            }
        end
        local objects, scene = placeNow(what, { x = X, y = Y, z = 0, direction = 0 }, "keys" .. round, true, print)
        local vehicle = objects and objects.vehicles[1]
        if not vehicle then
            return "no vehicle, waiting=" .. tostring(scene.isWaiting) .. " tooLarge=" .. tostring(scene.isTooLarge) .. " "
                .. describeRoom()
        end
        local keyId = vehicle:getKeyId()
        local isInIgnition = vehicle:isKeysInIgnition()
        local problem
        if kind == "ignition" then
            if not isInIgnition or vehicle:getCurrentKey():getKeyId() ~= keyId then problem = "not in the ignition" end
            if not vehicle:haveOneDoorUnlocked() then problem = "locked" end
        elseif kind == "gloveBox" then
            local part = vehicle:getPartById("GloveBox")
            if part and countIn(part:getItemContainer(), keyId) ~= 1 then problem = "not in the glove box" end
        elseif kind == "none" then
            local count = isInIgnition and 1 or 0
            for i = 0, vehicle:getPartCount() - 1 do
                local container = vehicle:getPartByIndex(i):getItemContainer()
                if container then count = count + countIn(container, keyId) end
            end
            if count > 0 then problem = "has a key" end
        elseif kind == "supply" then
            if countIn(objects.containers[1]:getContainer(), keyId) ~= 1 then problem = "not in the crate" end
        elseif kind == "corpse" then
            local first, second = objects.corpses[1]:getContainer(), objects.corpses[2]:getContainer()
            if countIn(first, keyId) ~= 1 or countIn(second, keyId) ~= 0 then problem = "wrong corpse" end
            if first:getCountType("Base.Axe") ~= 1 or second:getCountType("Base.Axe") ~= 1 then problem = "no axe" end
        else
            local holder = objects.zombies[1]
            for _, zombie in ipairs(objects.zombies) do
                if zombie:getPersistentOutfitID() == 0 then problem = "no look" end
                if zombie:isFemale() then problem = "a woman, but this outfit is for men only" end
            end
            local look = holder:getPersistentOutfitID()
            if OpenSupplies.changeZombies("keys" .. round, { stayStill = true, ignoresSounds = true }) ~= 2 then problem = "not changed" end
            for i = 2, 4 do objects.zombies[i]:setPersistentOutfitID(holder:getPersistentOutfitID()) end
            if kill(objects.zombies[2], keyId) ~= 0 then problem = "the wrong one had the key" end
            if kind ~= "holder" then
                holder:removeFromWorld()
                holder:removeFromSquare()
                -- The other ones must not be taken for the lost one: they were never loaded again.
                objects.zombies[3]:getModData().OpenSuppliesMember = "other"
                objects.zombies[4]:getModData().OpenSuppliesMember = "other"
                -- A player who stays beside the car, or a bit away from it, as far as the engine can see. Each game
                -- minute seems to last ten seconds.
                local realGetPlayers, realGetTime = getOnlinePlayers, getTimestampMs
                local playerX, now = kind == "coming" and X or X + 28, realGetTime()
                local player = { getX = function() return playerX end, getY = function() return Y end, getOnlineID = function() return 1 end }
                getOnlinePlayers = function()
                    return { size = function() return 1 end, get = function() return player end }
                end
                getTimestampMs = function() return now end
                for _ = 1, 10 do
                    now = now + 10000
                    OpenSuppliesGroups.update()
                end
                getTimestampMs = realGetTime
                getOnlinePlayers = realGetPlayers
                holder = nil
                local group = ModData.getOrCreate("OpenSupplies").groups[1]
                for _, zombie in ipairs(findZombies(nil)) do
                    if group and group.members[1] and zombie:hasModData() and zombie:getModData().OpenSuppliesMember == group.members[1].id then
                        holder = zombie
                    end
                end
            end
            if holder and kind == "coming" then
                local distance = math.sqrt((holder:getX() - X) ^ 2 + (holder:getY() - Y) ^ 2)
                if distance < 24 or distance > 37 then problem = "came from " .. distance end
            end
            if holder and holder:getPersistentOutfitID() ~= look then problem = "looks different" end
            if not holder then
                problem = "nobody has the key"
            elseif kill(holder, keyId) ~= 1 then
                problem = "the holder had no key"
            end
        end
        for _, zombie in ipairs(objects.zombies) do
            if not zombie:isDead() then zombie:removeFromWorld() zombie:removeFromSquare() end
        end
        for _, object in ipairs(objects.containers) do object:getSquare():transmitRemoveItemFromSquare(object) end
        for _, corpse in ipairs(objects.corpses) do corpse:getSquare():removeCorpse(corpse, false) end
        vehicle:permanentlyRemove()
        return problem
    end

    Events.OnTick.Add(function()
        if isDone or not OpenSuppliesPlacement.isLoaded({ x = X, y = Y, z = 0 }, 32) then return end
        ticks = ticks + 1
        if ticks % 2 ~= 0 then return end
        if not isCleared then
            isCleared = true
            clearVehicles()
            return
        end
        clearZombies()
        round = round + 1
        local kind = KINDS[round % #KINDS + 1]
        local problem = run(kind)
        if problem then
            wrong = wrong + 1
            print("[Check] keys " .. kind .. ": " .. problem)
        end
        if round == ROUNDS then
            isDone = true
            print("[Check] keys rounds=" .. round .. " wrong=" .. wrong)
        end
    end)
end

-- Fences and a lamp post through the place. A vehicle across one of them would be thrown into the air.
if require("OpenSuppliesCheckScenario") == "fences" then
    local FENCES = { { "fencing_01_57", true }, { "fencing_01_58", false } }
    local LAMP = "lighting_outdoor_01_0"
    local ROUNDS = 120
    local round, ticks, isBuilt, isDone = 0, 0, false, false
    local result = { placed = 0, known = 0, across = 0, onLamp = 0 }
    local last
    local unloaded = 0
    local lampX, lampY = X + 4, Y + 4

    local function add(sprite, x, y)
        local square = getSquare(x, y, 0)
        square:AddTileObject(IsoObject.new(getCell(), square, sprite))
        square:RecalcProperties()
    end

    local function build()
        -- One line to the east and west, one to the north and south, whichever sides these fences stand on.
        for i = -20, 20 do
            add(FENCES[1][1], X + i, Y)
            add(FENCES[2][1], X, Y + i)
        end
        add(LAMP, lampX, lampY)
        local function describe(square)
            local properties = square:getProperties()
            return "N=" .. tostring(properties:has(IsoFlagType.collideN)) .. " W=" .. tostring(properties:has(IsoFlagType.collideW))
        end
        print("[Check] fences " .. describe(getSquare(X + 5, Y, 0)) .. " / " .. describe(getSquare(X, Y + 5, 0)))
    end

    -- A fence is on the north or west edge of its square: a vehicle on both sides of that edge stands on it.
    local function isAcross(vehicle)
        for x = X - 12, X + 12 do
            for y = Y - 12, Y + 12 do
                if vehicle:isIntersectingSquare(x, y, 0) then
                    local properties = getSquare(x, y, 0):getProperties()
                    if properties:has(IsoFlagType.collideN) and vehicle:isIntersectingSquare(x, y - 1, 0)
                        or properties:has(IsoFlagType.collideW) and vehicle:isIntersectingSquare(x - 1, y, 0) then
                        return true
                    end
                end
            end
        end
        return false
    end

    Events.OnTick.Add(function()
        if isDone then return end
        if not OpenSuppliesPlacement.isLoaded({ x = X, y = Y, z = 0 }, 32) then
            unloaded = unloaded + 1
            if unloaded % 100 == 0 then print("[Check] fences wait for the map, round=" .. round) end
            return
        end
        ticks = ticks + 1
        if ticks % 2 ~= 0 then return end
        if not isBuilt then
            isBuilt = true
            build()
            return
        end
        -- The game knows only later which squares a new vehicle covers.
        if last then
            for _, vehicle in ipairs(last) do
                result.placed = result.placed + 1
                if vehicle:isIntersectingSquare(math.floor(vehicle:getX()), math.floor(vehicle:getY()), 0) then
                    result.known = result.known + 1
                end
                if isAcross(vehicle) then result.across = result.across + 1 end
                if vehicle:isIntersectingSquare(lampX, lampY, 0) then result.onLamp = result.onLamp + 1 end
            end
            for _, vehicle in ipairs(last) do vehicle:permanentlyRemove() end
            last = nil
        else
            round = round + 1
            local isFixed = round % 2 == 0
            local objects = placeNow({ vehicles = {
                { script = "Base.Van", at = isFixed and { angle = 0 } or nil },
                { script = "Base.CarNormal", at = isFixed and { along = 7, angle = 20 } or nil },
            } }, { x = X + ZombRand(-3, 4), y = Y + ZombRand(-3, 4), z = 0, direction = ZombRand(24) * 15 }, "fence" .. round, false, print)
            last = objects and objects.vehicles or nil
        end
        if round >= ROUNDS and not last then
            isDone = true
            print("[Check] fences rounds=" .. round .. " placed=" .. result.placed .. " unknown="
                .. result.placed - result.known .. " across=" .. result.across
                .. " onLamp=" .. result.onLamp .. ".")
        end
    end)
end

-- Fires burn for a while, do not spread, and go out.
if require("OpenSuppliesCheckScenario") == "fires" then
    local minutes, isPlaced = 0, false
    local function count()
        local events, others, dangerous = 0, 0, 0
        for x = X - 12, X + 12 do
            for y = Y - 12, Y + 12 do
                local objects = getSquare(x, y, 0):getObjects()
                for i = 0, objects:size() - 1 do
                    if instanceof(objects:get(i), "IsoFire") then
                        if OpenSuppliesFlames.find(getSquare(x, y, 0)) then events = events + 1 else others = others + 1 end
                        -- The game does this where a player is near.
                        objects:get(i):update()
                    end
                end
                if getSquare(x, y, 0):getProperties():has(IsoFlagType.burning) then dangerous = dangerous + 1 end
            end
        end
        return events, others, dangerous
    end
    Events.EveryOneMinute.Add(function()
        if not OpenSuppliesPlacement.isLoaded({ x = X, y = Y, z = 0 }, 32) then return end
        if not isPlaced then
            isPlaced = true
            local objects = placeNow({ fires = {
                { look = "large", hours = 0.1, at = { along = -4 } }, { look = "small", hours = 0.1, at = {} },
                { hours = 0.2, at = { along = 4 } },
            } }, { x = X, y = Y, z = 0, direction = 0 }, "fires", true, print)
            print("[Check] fires placed=" .. #objects.fires)
        end
        minutes = minutes + 1
        local events, others, dangerous = count()
        print("[Check] fires minute=" .. minutes .. " burning=" .. events .. " others=" .. others .. ".")
        print("[Check] dangerous squares=" .. dangerous .. " minute=" .. minutes .. ".")
    end)
end

-- Nothing appears in front of a player who is already there, or beside a safehouse that is newer than the event.
if require("OpenSuppliesCheckScenario") == "neighbors" then
    local area = { x1 = X - 1, y1 = Y - 1, x2 = X + 1, y2 = Y + 1 }
    OpenSupplies.register("Check.Neighbor", {
        where = { area = area, avoid = { safehouses = 20 } },
        what = { supplies = { { container = "militaryCrate", items = { "Base.Axe" } } } },
        onCancelled = function() print("[Check] neighbor cancelled") end,
        onPlaced = function() print("[Check] neighbor placed") end,
    })

    local function checkPlayer()
        local realGetPlayers = getOnlinePlayers
        local player = { getX = function() return X end, getY = function() return Y end }
        getOnlinePlayers = function()
            return { size = function() return 1 end, get = function() return player end }
        end
        local around = { x1 = X - 100, y1 = Y - 100, x2 = X + 100, y2 = Y + 100 }
        local nearest = math.huge
        for _ = 1, 500 do
            local place = OpenSuppliesPlaces.choose({ area = around })
            nearest = math.min(nearest, math.sqrt((place.x - X) ^ 2 + (place.y - Y) ^ 2))
        end
        local isStarted = OpenSupplies.start("Check.Neighbor") ~= nil
        getOnlinePlayers = realGetPlayers
        print("[Check] player nearest=" .. math.floor(nearest) .. " started=" .. tostring(isStarted) .. ".")
    end

    local minutes = 0
    Events.EveryOneMinute.Add(function()
        minutes = minutes + 1
        if minutes ~= 3 then return end
        checkPlayer()
        local isStarted = OpenSupplies.start("Check.Neighbor") ~= nil
        SafeHouse.addSafeHouse(X + 10, Y, 5, 5, "Somebody")
        local isRefused = OpenSupplies.start("Check.Neighbor") == nil
        print("[Check] neighbor started=" .. tostring(isStarted) .. " refused=" .. tostring(isRefused) .. ".")
    end)
    Events.OnOpenSuppliesCancelled.Add(function()
        local inside, outside = getSquare(X + 12, Y + 2, 0), getSquare(X, Y, 0)
        print("[Check] safehouse inside=" .. tostring(SafeHouse.getSafeHouse(inside) ~= nil) .. " outside="
            .. tostring(SafeHouse.getSafeHouse(outside) ~= nil) .. ".")
    end)
end
