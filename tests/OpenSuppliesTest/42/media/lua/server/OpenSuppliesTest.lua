if isClient() then return end

require "OpenSupplies"

OpenSupplies.register("OpenSuppliesTest.Crate", {
    where = { x = 10900, y = 10030, z = 0 },
    what = {
        supplies = { { container = "militaryCrate", items = { "Base.Axe", { "Base.Bandage", 3 } } } },
    },
    announce = "test",
})

-- Two crates that disappear after some minutes if nobody touches them.
OpenSupplies.register("OpenSuppliesTest.ShortLived", {
    where = function() return { x = 10900, y = 10030, z = 0 }, { recipient = "Bob" } end,
    what = function(event)
        return { supplies = { { container = "militaryCrate", count = 2, items = { "Base.Axe" } } } }
    end,
    expireDays = false,
    expireDaysAfterArrival = 0.006,
    sounds = {
        { sound = "BinDumpsterClose", when = "placed", distance = 60, volume = 8 },
        { when = "placed", attracts = 40 },
    },
    onStarted = function(event) print("[OpenSuppliesTest] onStarted for " .. event.data.recipient) end,
    onPlaced = function(event, objects)
        print("[OpenSuppliesTest] onPlaced for " .. event.data.recipient .. ", containers: " .. #objects.containers)
    end,
    onCancelled = function(event) print("[OpenSuppliesTest] onCancelled for " .. event.data.recipient) end,
    onCleaned = function(event, result)
        print("[OpenSuppliesTest] onCleaned for " .. event.data.recipient .. ", removed: " .. result.removed)
    end,
})

-- An intact van with belongings. One of the zombies around it has the key.
OpenSupplies.register("OpenSuppliesTest.Group", {
    where = { x = 10900, y = 10030, z = 0 },
    what = {
        vehicles = {
            {
                id = "van", script = { { "Missing.Vehicle", 100 }, { "Base.Van", 1 } },
                condition = 90, fuel = 0.5, items = { { "Base.Axe", 2 } },
            },
            { script = "Base.CarNormal", smashed = "Front", condition = 10, rust = 0.5 },
        },
        zombies = { { outfit = "Survivalist", count = 4, keyFor = "van" }, { outfit = "AirCrew", count = 2 } },
    },
})

-- Fixed scenes. Best started with "Start here" on a straight road.
local CARS = { "Base.CarNormal", "Base.SmallCar", "Base.SUV", "Base.PickUpTruck", "Base.CarStationWagon", "Base.ModernCar" }
local function pickCar() return CARS[ZombRand(#CARS) + 1] end

OpenSupplies.register("OpenSuppliesTest.HeadOn", {
    where = { x = 10900, y = 10030, z = 0 },
    what = function()
        return { vehicles = {
            { id = "a", script = pickCar(), smashed = "Front", condition = 30, at = { angle = 180 } },
            { script = pickCar(), smashed = "Front", condition = 30, at = { along = -9, across = 0.6, angle = 8 }, hits = "a" },
        } }
    end,
})

OpenSupplies.register("OpenSuppliesTest.PileUp", {
    where = { x = 10900, y = 10030, z = 0 },
    what = function()
        local vehicles = {}
        for i = 1, 4 do
            vehicles[i] = {
                id = "car" .. i, script = pickCar(), condition = 40, smashed = i == 1 and "Rear" or "Front",
                at = { along = 9 - 6 * i, across = ZombRandFloat(-0.4, 0.4), angle = ZombRand(-8, 9) },
                hits = i > 1 and "car" .. (i - 1) or nil,
            }
        end
        return { vehicles = vehicles }
    end,
})

-- A car on its roof, somebody beside it, their things on the road and two traffic cones.
OpenSupplies.register("OpenSuppliesTest.Flipped", {
    where = { x = 10900, y = 10030, z = 0 },
    what = function()
        return {
            vehicles = { { script = pickCar(), flipped = true, condition = 15, at = { angle = 30 } } },
            corpses = { { outfit = "Tourist", blood = 10, at = { across = 3, angle = 90 } } },
            groundItems = { { items = { "Base.Wrench", { "Base.Nails", 3 }, "Base.Bandage" }, scatter = true, at = { along = 3, across = 2 } } },
            scenery = { { sprite = "construction_01_8", at = { along = 6 } }, { sprite = "construction_01_8", at = { along = -6 } } },
            supplies = { { container = "militaryCrate", items = { "Base.Axe" }, at = { along = -4, across = 2 } } },
        }
    end,
})

-- They stand still until somebody comes. Only the foreman has the key of the van, which has none itself.
OpenSupplies.register("OpenSuppliesTest.Statues", {
    where = { x = 10900, y = 10030, z = 0 },
    what = {
        vehicles = { { id = "van", script = "Base.Van", condition = 90, fuel = 0.5, key = false, at = {} } },
        zombies = {
            { outfit = "Foreman", count = 1, keyFor = "van", stayStill = true, at = { along = 5 } },
            { outfit = "Survivalist", count = 4, stayStill = true, at = { along = -5 } },
        },
    },
})

-- Four cars: key in the ignition, in the glove box, on a corpse and in a crate.
OpenSupplies.register("OpenSuppliesTest.Keys", {
    where = { x = 10900, y = 10030, z = 0 },
    what = {
        vehicles = {
            { script = "Base.CarNormal", key = "ignition", condition = 90, fuel = 0.5, at = { along = -12 } },
            { script = "Base.CarNormal", key = "gloveBox", condition = 90, fuel = 0.5, at = { along = -4 } },
            { id = "corpse", script = "Base.CarNormal", key = false, condition = 90, fuel = 0.5, at = { along = 4 } },
            { id = "crate", script = "Base.CarNormal", key = false, condition = 90, fuel = 0.5, at = { along = 12 } },
        },
        corpses = { { outfit = "Tourist", keyFor = "corpse", items = { "Base.Bandage" }, at = { along = 4, across = 3 } } },
        supplies = { { container = "militaryCrate", keyFor = "crate", items = {}, at = { along = 12, across = 3 } } },
    },
    expireDays = false,
    expireDaysAfterArrival = false,
})

-- A far explosion that everybody hears. When somebody comes near, zombies walk there as if they had heard it too.
OpenSupplies.register("OpenSuppliesTest.Sounds", {
    where = { x = 10900, y = 10030, z = 0 },
    what = { vehicles = { { script = "Base.CarNormal", smashed = "Front", at = {} } } },
    sounds = {
        { sound = "PipeBombExplode", when = "started", distance = "all" },
        { when = "placed", attracts = 60 },
    },
})

-- Left of the car: guards that leave their place only for somebody they see. Right: others that follow sounds.
-- After one game hour a message in console.txt says that the guards follow sounds as well.
local guardedEvents = {}
Events.EveryHours.Add(function()
    for id, hours in pairs(guardedEvents) do
        if getGameTime():getWorldAgeHours() - hours >= 1 then
            guardedEvents[id] = nil
            print("[OpenSuppliesTest] guards follow sounds now, groups: "
                .. OpenSupplies.changeZombies(id, { ignoresSounds = false }, "guards"))
            return
        end
    end
end)
OpenSupplies.register("OpenSuppliesTest.Guards", {
    where = { x = 10900, y = 10030, z = 0 },
    what = {
        vehicles = { { script = "Base.CarNormal", at = {} } },
        zombies = {
            { id = "guards", outfit = "Foreman", count = 3, stayStill = true, ignoresSounds = true, at = { across = -5 } },
            { outfit = "Tourist", count = 3, stayStill = true, at = { across = 5 } },
        },
    },
    onPlaced = function(event) guardedEvents[event.id] = getGameTime():getWorldAgeHours() end,
})

-- The three kinds of fire, for one game hour. They must not spread, not even in a field.
OpenSupplies.register("OpenSuppliesTest.Fires", {
    where = { x = 10900, y = 10030, z = 0 },
    what = {
        fires = {
            { look = "large", hours = 1, at = { along = -4 } },
            { look = "small", hours = 1, at = {} },
            { look = "smoke", hours = 1, at = { along = 4 } },
        },
    },
})

for _, name in ipairs({ "Started", "Placed", "Cancelled", "Cleaned" }) do
    Events["OnOpenSupplies" .. name].Add(function(event)
        print("[OpenSuppliesTest] signal " .. name .. " " .. event.type .. " " .. event.x .. "," .. event.y)
    end)
end

-- Only admins hear the explosion. Other players must not, even if they stand beside it.
OpenSupplies.register("OpenSuppliesTest.OnlyAdminsHear", {
    where = { x = 10900, y = 10030, z = 0 },
    what = {},
    sounds = { {
        sound = "PipeBombExplode", when = "started", distance = "all",
        hears = function(player) return not isServer() or player:getRole():hasCapability(Capability.CreateStory) end,
    } },
})
