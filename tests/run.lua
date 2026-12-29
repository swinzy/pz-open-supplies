-- Quick checks with a stubbed game: times, places near a player, callbacks.
-- Usage: luajit tests/run.lua     The real game is tested by tests/server/run.sh.
local root = (arg[0]:gsub("tests/run%.lua$", "")) .. "Contents/mods/OpenSupplies/42/media/lua/server/"
if root:sub(1, 1) ~= "/" then root = "./" .. root end
local realRequire = require
function require(name)
    if name:find("^OpenSupplies") then
        if not package.loaded[name] then 
            package.loaded[name] = true
            local path = root .. name .. ".lua"
            local file = io.open(path)
            if file then file:close() else path = path:gsub("/server/", "/shared/") end
            dofile(path)
        end
        return true
    end
    return realRequire(name)
end

local realPrint, output = print, {}
function print(text) output[#output + 1] = text end
local function wasLogged(text)
    for _, line in ipairs(output) do if line:find(text, 1, true) then return true end end
    return false
end

local hours, saved, handlers, nextId = 0, {}, {}, 0
math.randomseed(1)
function isClient() return false end
local milliseconds = 0
function getTimestampMs() return milliseconds end
function isServer() return false end
function ZombRand(a, b) if b then return math.random(a, b - 1) end return math.random(0, a - 1) end
function ZombRandFloat(a, b) return a + math.random() * (b - a) end
function getRandomUUID() nextId = nextId + 1 return "id" .. nextId end
function getGameTime() return { getWorldAgeHours = function() return hours end } end
function getSpecificPlayer() return { getX = function() return 1000.5 end, getY = function() return 2000.5 end } end
function getSquare() return nil end
function getZones() return nil end
local safehouse
SafeHouse = {
    getSafehouseOverlapping = function(x1, y1, x2, y2)
        return safehouse and x1 < safehouse.x2 and x2 > safehouse.x1 and y1 < safehouse.y2 and y2 > safehouse.y1 and safehouse or nil
    end,
    getSafeHouse = function() return safehouse end,
}
SandboxVars = { OpenSupplies = { ExpireDays = 10, ExpireDaysAfterArrival = 5 } }
ModData = { getOrCreate = function(tag) saved[tag] = saved[tag] or {} return saved[tag] end }
local function addHandler(name) return { Add = function(f) handlers[name] = handlers[name] or {} table.insert(handlers[name], f) end } end
Events = setmetatable({}, { __index = function(t, k) t[k] = addHandler(k) return t[k] end })
LuaEventManager = { AddEvent = function() end }
function triggerEvent(name, ...) for _, f in ipairs(handlers[name] or {}) do f(...) end end

require("OpenSupplies")

local failed = 0
local function check(name, ok)
    realPrint((ok and "ok   " or "FAIL ") .. name)
    if not ok then failed = failed + 1 end
end

local starts = {}
Events.OnOpenSuppliesStarted.Add(function(event)
    starts[event.type] = starts[event.type] or {}
    table.insert(starts[event.type], event.worldHours / 24)
end)
local function runUntil(day)
    while hours < day * 24 do
        hours = hours + 1 / 6
        triggerEvent("EveryTenMinutes")
    end
end
local function count(eventType, from, to)
    local n = 0
    for _, day in ipairs(starts[eventType] or {}) do if day >= from and day < to then n = n + 1 end end
    return n
end
local here = { x = 1, y = 2 }
local function add(name, when) return OpenSupplies.register(name, { when = when, where = here, what = {} }) end

-- As if the mod was added to a world of 24 days.
hours = 24 * 24
add("Once", { once = true })
add("OncePast", { once = 5 })
add("OnceFuture", { once = 30 })
add("Every", { everyDays = 2 })
add("Random", { randomDays = 3 })
add("Falling", { randomDays = function(day) if day < 1000 then return 1 end return nil end })
add("Broken", { randomDays = function() error("oops") end })
add("Manual", nil)
runUntil(2024)
check("once: exactly one", #starts.Once == 1)
check("once: a missed day is not made up for", starts.OncePast == nil)
check("once: on its day", #starts.OnceFuture == 1 and starts.OnceFuture[1] >= 29 and starts.OnceFuture[1] < 29.1)
check("everyDays: 2000 days give about 1000", math.abs(#starts.Every - 1000) <= 5 and starts.Every[1] >= 26)
check("randomDays: 2000 days give about 667 (" .. #starts.Random .. ")", math.abs(#starts.Random - 667) < 80)
check("randomDays: a function can stop it", count("Falling", 1000, 3000) == 0 and count("Falling", 24, 999) > 850)
check("a failing function is logged and stops nothing else", wasLogged("'when' failed") and starts.Broken == nil)
check("no 'when': never by itself", starts.Manual == nil)
local before = #starts.Every
hours = hours + 24 * 100
triggerEvent("EveryTenMinutes")
check("everyDays: one event after a long gap, not fifty", #starts.Every == before + 1)

local minimum, maximum = math.huge, 0
for _ = 1, 2000 do
    local place = OpenSuppliesPlaces.choose({ nearPlayer = { min = 50, max = 200 } })
    local distance = math.sqrt((place.x - 1000.5) ^ 2 + (place.y - 2000.5) ^ 2)
    minimum, maximum = math.min(minimum, distance), math.max(maximum, distance)
end
check("nearPlayer stays in its range", minimum >= 50 and maximum <= 200)
check("nearPlayer outside the area finds nothing",
    OpenSuppliesPlaces.choose({ nearPlayer = { min = 0, max = 50 }, area = { x1 = 0, y1 = 0, x2 = 100, y2 = 100 } }) == nil)

-- The player stands at 1000, 2000.
local around = { x1 = 900, y1 = 1900, x2 = 1100, y2 = 2100 }
minimum = math.huge
for _ = 1, 2000 do
    local place = OpenSuppliesPlaces.choose({ area = around })
    minimum = math.min(minimum, math.sqrt((place.x - 1000.5) ^ 2 + (place.y - 2000.5) ^ 2))
end
check("nothing appears before the eyes of a player", minimum >= 60 and minimum < 65)
check("no place if a player is everywhere near", OpenSuppliesPlaces.choose({ area = { x1 = 980, y1 = 1980, x2 = 1020, y2 = 2020 } }) == nil)
check("an exact position may be near a player", OpenSuppliesPlaces.choose({ x = 1000, y = 2000 }).x == 1000)

local cancelled, seen
OpenSupplies.register("Calls", {
    where = function() return here, { recipient = "Bob" } end,
    what = {},
    onStarted = function() error("oops") end,
    onCancelled = function(event) cancelled = event.data.recipient end,
})
Events.OnOpenSuppliesCancelled.Add(function(event) seen = event.id end)
local id = OpenSupplies.start("Calls")
check("a failing callback is logged and does not stop the event", id ~= nil and wasLogged("'onStarted' failed"))
check("cancel calls the callback with the data", OpenSupplies.cancel(id) and cancelled == "Bob" and seen == id)
check("cancel works once", OpenSupplies.cancel(id) == false)

-- "Start here" in the admin menu.
local placeHere = { x = 77, y = 88, z = 0 }
local started
OpenSupplies.register("WithData", {
    where = function() return here, { recipient = "Bob" } end, what = {},
    onStarted = function(event) started = event end,
})
OpenSupplies.start("WithData", placeHere)
check("an event started at a given place has its data too", started.x == 77 and started.data.recipient == "Bob")
OpenSupplies.start("WithData", placeHere, { recipient = "Eve" })
check("data that is given counts more", started.data.recipient == "Eve")

-- Outfits for one sex only.
function getAllOutfits(isFemale)
    local names = isFemale and { "Nurse", "Tourist" } or { "Foreman", "Tourist" }
    return { size = function() return #names end, get = function(_, n) return names[n + 1] end }
end
local function choose(outfit, chance)
    local name, femaleChance = OpenSuppliesOutfits.choose(outfit, chance, print)
    return name .. " " .. femaleChance
end
check("nobody gets clothes that the game does not have for them", choose("Foreman") == "Foreman 0" and choose("nurse", 20) == "nurse 100"
    and choose("Tourist") == "Tourist 50" and choose("Tourist", 80) == "Tourist 80")
check("unknown outfits are logged and replaced", choose("Clown"):find("^Generic0") ~= nil and wasLogged("unknown outfit: Clown")
    and choose(nil):find("^Generic0") ~= nil)

local bad = {
    { where = {}, what = {} }, { where = here }, { where = here, what = {}, when = {} },
    { where = here, what = {}, when = { once = true, everyDays = 1 } }, { where = here, what = {}, expireDays = 0 },
    { where = here, what = {}, onPlaced = "x" }, { where = { zones = { "Nav" }, straight = 5 }, what = {} },
    { where = here, what = {}, sounds = { { sound = "Boom", when = "later" } } },
    { where = here, what = {}, sounds = { { when = "placed" } } },
    { where = { area = { x1 = 5, y1 = 0, x2 = 1, y2 = 0 } }, what = {} },
}
local accepted = 0
for i, definition in ipairs(bad) do if OpenSupplies.register("Bad" .. i, definition) then accepted = accepted + 1 end end
check("wrong definitions are refused", accepted == 0)

-- Sounds: what is asked for, and what a player hears.
local requests, attracted, played = {}, {}, {}
CharacterTrait = { DEAF = "deaf" }
GameSounds = {
    isKnownSound = function(name) return name == "Boom" end,
    getSound = function() return { getMaxDistanceOfClips = function() return 100 end } end,
}
function getWorld()
    return { getFreeEmitter = function(_, soundX, soundY)
        return {
            playSoundImpl = function(_, name) table.insert(played, { name = name, x = soundX, y = soundY, volume = 1 }) return #played end,
            setVolume = function(_, sound, volume) played[sound].volume = volume end,
        }
    end }
end
function addSound(_, soundX, _, _, radius) table.insert(attracted, { x = soundX, radius = radius }) end
dofile((root:gsub("/server/$", "/client/")) .. "OpenSuppliesSoundClient.lua")
Events.OnServerCommand.Add(function(_, command, args) if command == "sound" then table.insert(requests, args) end end)
local listener = { x = 0, isDeaf = false }
function listener:getX() return self.x end
function listener:getY() return 0 end
function listener:getZ() return 0 end
function listener:isDead() return false end
function listener:hasTrait() return self.isDeaf end
local realPlayer = getSpecificPlayer
function getSpecificPlayer(i) return i == 0 and listener or nil end
OpenSupplies.register("Loud", {
    where = { x = 1000, y = 0, z = 0 }, what = {},
    sounds = { { sound = "Boom", when = "started", distance = "all", attracts = 80 }, { sound = "Boom", when = "placed" } },
})
OpenSupplies.start("Loud")
check("a sound is played at its stage only, and attracts zombies if asked", #requests == 1 and #attracted == 1
    and attracted[1].radius == 80 and requests[1].x == 1000.5)
check("a far sound comes from the right direction, near enough to hear, but quieter",
    #played == 1 and math.abs(played[1].x - 30) < 0.1 and math.abs(played[1].y) < 0.1
    and played[1].volume >= 0.4 and played[1].volume < 0.5)
OpenSupplies.register("Silent", {
    where = here, what = {}, sounds = { { when = "started", attracts = 50 } },
})
requests, attracted, played = {}, {}, {}
OpenSupplies.start("Silent")
check("zombies can hear something that players do not", #requests == 0 and #played == 0 and #attracted == 1)
local function hear(soundX, distance)
    played = {}
    OpenSupplies.playSound("Boom", { x = soundX, y = 0 }, { distance = distance })
    return played[1] and played[1].x
end
check("near sounds stay where they are", hear(20) == 20.5)
played = {}
OpenSupplies.playSound("Boom", { x = 20, y = 0 }, { volume = 3 })
check("a sound can be louder", played[1].volume == 3)
check("sounds have their own range, or the one asked for", hear(150) == nil and hear(150, 200) ~= nil and hear(30, 25) == nil)
local asked
OpenSupplies.register("Secret", {
    where = function() return here, { driver = "Bob" } end, what = {},
    sounds = { { sound = "Boom", when = "started", distance = "all",
        hears = function(player, event) asked = event.data.driver return player.name ~= event.data.driver end } },
})
listener.name = "Bob"
played = {}
OpenSupplies.start("Secret")
local heardByBob = #played
listener.name = "Eve"
OpenSupplies.start("Secret")
check("a story can say who hears a sound", asked == "Bob" and heardByBob == 0 and #played == 1)
-- In multiplayer the server decides, and each game looks whether its own player is meant.
local sent
local players = { { name = "Bob", id = 5 }, { name = "Eve", id = 7 } }
for _, player in ipairs(players) do function player:getOnlineID() return self.id end end
local realIsServer, realGetPlayers = isServer, getOnlinePlayers
function isServer() return true end
function getOnlinePlayers() return { size = function() return 2 end, get = function(_, i) return players[i + 1] end } end
function sendServerCommand(_, _, args) sent = args end
OpenSupplies.playSound("Boom", here, { hears = function(player) return player.name == "Eve" end })
isServer, getOnlinePlayers = realIsServer, realGetPlayers
function isClient() return true end
local heard = {}
for _, player in ipairs(players) do
    played = {}
    listener.getOnlineID = function() return player.id end
    OpenSuppliesSoundClient.play(sent.sound, 0, 0, 0, "all", sent.listeners)
    heard[player.name] = #played
end
function isClient() return false end
check("in multiplayer only the player who is meant hears it", heard.Eve == 1 and heard.Bob == 0)
listener.isDeaf = true
check("deaf players hear nothing", hear(30) == nil)
getSpecificPlayer = realPlayer

-- Fixed scenes.
local Layout = OpenSuppliesLayout
local function isNear(a, b, tolerance) return math.abs(a - b) <= (tolerance or 0.001) end
local x, y, direction = Layout.toWorld({ along = 3, across = 1, angle = 90 }, { x = 10, y = 20 }, 90)
check("forward is south and right is west when a scene faces south", isNear(x, 9) and isNear(y, 23) and direction == 180)
local size = { length = 4, width = 2, forward = 0 }
local gapsAreRight = true
for degrees = 0, 330, 30 do
    -- Another direction of the pair must not change the result.
    local dx, dy = math.cos(math.rad(degrees)), math.sin(math.rad(degrees))
    local target = { along = 0, across = 0, angle = degrees + 90 }
    local car = { along = -9 * dx, across = -9 * dy, angle = degrees }
    local hit = Layout.driveInto(car, size, target, size)
    local distance = math.sqrt(car.along ^ 2 + car.across ^ 2)
    if not hit or distance < 3 or distance > 3.2 or Layout.isTouching(car, size, target, size) then gapsAreRight = false end
end
check("a car stops right before the side of another one", gapsAreRight)
local inside = { along = 0, across = 0, angle = 0 }
check("a car that starts too near is moved back",
    Layout.driveInto(inside, size, { along = 1, across = 0, angle = 0 }, size) and inside.along < -3 and inside.along > -3.3)
local spot = Layout.getPoseOn({ along = 5, across = -2, angle = 90 }, { along = 3, across = 1 })
check("a place on a turned vehicle", math.abs(spot.along - 4) < 0.001 and math.abs(spot.across - 1) < 0.001 and spot.angle == 90)
check("a car that misses says so", not Layout.driveInto({ along = -9, across = 5, angle = 0 }, size, { along = 0, across = 0, angle = 0 }, size))
check("a vehicle covers its squares", #Layout.getSquares({ along = 0, across = 0, angle = 0 }, size, { x = 0.5, y = 0.5 }, 0) == 15
    and #Layout.getSquares({ along = 0, across = 0, angle = 0 }, size, { x = 0.5, y = 0.5 }, 90) == 15)
local function road(degrees, width)
    local dx, dy = math.cos(math.rad(degrees)), math.sin(math.rad(degrees))
    return function(squareX, squareY) return math.abs(-dy * (squareX + 0.5) + dx * (squareY + 0.5)) <= width / 2 end
end
local wrongRoads = ""
for _, case in ipairs({ { 0, 8 }, { 45, 8 }, { 90, 8 }, { 135, 8 }, { 0, 13 }, { 90, 13 }, { 0, 5 }, { 90, 16 } }) do
    local degrees, width = case[1], case[2]
    for offset = -2, 2 do
        local dx, dy = math.cos(math.rad(degrees + 90)), math.sin(math.rad(degrees + 90))
        local found = Layout.getStraight(offset * dx + 0.5, offset * dy + 0.5, road(degrees, width), 40)
        if not found or found.direction ~= degrees or found.length < 30 or found.width < width - 2 or found.width > width + 4
            or math.abs(found.x * dx + found.y * dy) > 1.5 then
            wrongRoads = wrongRoads .. " " .. degrees .. "/" .. width .. "/" .. offset
        end
    end
end
check("the direction and the middle of a road are found" .. wrongRoads, wrongRoads == "")

-- Groups: keys and the way home. The game's numbers for looks are signed; 32768 is a lost hat.
function instanceItem() return { setKeyId = function(self, id) self.id = id end, setName = function() end } end
local crowd, called = {}, {}
function getCell() return { getZombieList = function() return { size = function() return #crowd end, get = function(_, i) return crowd[i + 1] end } end } end
local function newZombie(look, x)
    local zombie = { look = look, x = x, items = {} }
    function zombie:getPersistentOutfitID() return self.look end
    function zombie:getX() return self.x end
    function zombie:getY() return 0 end
    zombie.data = {}
    function zombie:hasModData() return true end
    function zombie:getModData() return self.data end
    function zombie:getInventory()
        return { AddItem = function(_, item) table.insert(self.items, item) end, haveThisKeyId = function() end }
    end
    return zombie
end
saved.OpenSupplies.events = {}
local realGetSquare = getSquare
function getSquare(x, y, z)
    return { isFree = function() return true end, isOutside = function() return true end, getX = function() return x end, getY = function() return y end, getZ = function() return z end }
end
-- What the game does when an area unloads: the marks are lost, and hats may be too.
local function reload(zombies, moved)
    for _, zombie in ipairs(zombies) do
        zombie.data = {}
        zombie.x = zombie.x + moved
        if zombie.look % 65536 < 32768 then zombie.look = zombie.look + 32768 end
    end
end
local place = { x = 0, y = 0, z = 0 }
local key = { id = 42, name = "Key" }
local wrongKeys, wrongHolders = 0, 0
for _ = 1, 200 do
    saved.OpenSupplies.groups = {}
    local group = {}
    for i = 1, 5 do group[i] = newZombie((i % 2 == 0 and -2147483648 or 0) + 7 * 65536 + i, i) end
    OpenSuppliesGroups.add(group, place, { key = key })
    crowd = { group[1], group[2], group[3], group[4], group[5] }
    triggerEvent("EveryOneMinute")
    reload(group, 30)
    local keys = 0
    for i, zombie in ipairs(group) do
        if i == 3 then triggerEvent("EveryOneMinute") end
        table.remove(crowd, 1)
        triggerEvent("OnZombieDead", zombie)
        keys = keys + #zombie.items
    end
    if keys ~= 1 or #saved.OpenSupplies.groups > 0 then wrongKeys = wrongKeys + 1 end

    -- One holder among others that look exactly the same.
    local holder, twin, later = newZombie(99, 5), newZombie(99, 6), newZombie(99, 40)
    OpenSuppliesGroups.add({ holder }, place, { key = key })
    crowd = { twin, holder }
    triggerEvent("OnZombieDead", twin)
    crowd = { holder, later }
    triggerEvent("EveryOneMinute")
    reload(crowd, 3)
    triggerEvent("OnZombieDead", later)
    triggerEvent("OnZombieDead", holder)
    if #twin.items + #later.items > 0 or #holder.items ~= 1 then wrongHolders = wrongHolders + 1 end
end
-- The holder is where nothing is loaded, and one that looks the same dies elsewhere.
saved.OpenSupplies.groups = {}
local away, lookalike = newZombie(99, 60), newZombie(99, 5)
OpenSuppliesGroups.add({ away }, place, { key = key })
away.data = {}
crowd = { lookalike }
local loadedGetSquare = getSquare
getSquare = function(squareX, ...) if squareX < 50 then return loadedGetSquare(squareX, ...) end end
triggerEvent("OnZombieDead", lookalike)
check("nobody takes the place of a holder that is only out of reach", #lookalike.items == 0)
getSquare = loadedGetSquare
check("a group has one key, also after its area was unloaded", wrongKeys == 0)
check("a single holder always has the key, never one that looks the same", wrongHolders == 0)

saved.OpenSupplies.groups = {}
local realStart = OpenSuppliesWalk.start
OpenSuppliesWalk.start = function(zombie, x) called[zombie] = x end
local near12, far50, roaming, other = newZombie(1, 11), newZombie(2, 50), newZombie(3, 50), newZombie(4, 50)
local twin = newZombie(2, 50)
local statue, moved = newZombie(5, 8), newZombie(6, 8)
crowd = { near12, far50, twin, roaming, other, statue, moved }
OpenSuppliesGroups.add({ near12, far50 }, place, { stayWithin = 12 })
OpenSuppliesGroups.add({ roaming }, place, { stayWithin = false, key = key })
OpenSuppliesGroups.add({ statue, moved }, place, { stayWithin = 12, stayStill = true })
moved.x = 20
triggerEvent("EveryOneMinute")
check("only the far zombies of a group that stays are called back, in steps",
    called[far50] and math.abs(called[far50] - 20) <= 6 and not called[near12] and not called[roaming]
    and not called[other] and not called[twin])
check("one that stands still goes back to its own square", called[moved] == 8 and not called[statue])

-- The holder vanishes: a new one is added, but not in front of a player.
saved.OpenSupplies.groups = {}
local added = {}
function addZombiesInOutfit(newX)
    added[#added + 1] = newZombie(77, newX)
    added[#added].dressInPersistentOutfitID = function(self, look) self.look = look end
    crowd[#crowd + 1] = added[#added]
    return { get = function() return added[#added] end }
end
local playerX = 0
local realGetPlayer = getSpecificPlayer
function getSpecificPlayer(i) return i == 0 and { getX = function() return playerX end, getY = function() return 0 end } or nil end
-- One game minute is some seconds long.
local function pass(count)
    for _ = 1, count do
        milliseconds = milliseconds + 5000
        triggerEvent("EveryOneMinute")
    end
end
-- A player goes far away and comes back: the map is there at once, the zombies are not.
local returning = newZombie(9, 0)
OpenSuppliesGroups.add({ returning }, place, { key = key })
crowd = { returning }
pass(2)
crowd = {}
pass(1)
playerX = 5000
pass(20)
playerX = 5
pass(4)
returning.data = {}
crowd = { returning }
pass(2)
local countAfterReturn = #added
triggerEvent("OnZombieDead", returning)
check("a holder that loads later than the map is not replaced", countAfterReturn == 0 and #returning.items == 1)

OpenSuppliesGroups.add({ newZombie(9, 0) }, place, { key = key })
crowd, playerX = {}, 25
pass(5)
local countBefore = #added
pass(5)
if added[1] then triggerEvent("OnZombieDead", added[1]) end
check("a holder that vanished near a player is replaced once, with the key",
    countBefore == 0 and #added == 1 and added[1].look == 9 and #added[1].items == 1)

-- Nobody new appears in a safehouse, neither at the place nor on the way there.
saved.OpenSupplies.groups, crowd, added, playerX = {}, {}, {}, 25
OpenSuppliesGroups.add({ newZombie(9, 0) }, place, { key = key })
safehouse = {}
pass(20)
local countInSafehouse = #added
safehouse = nil
pass(1)
check("a lost holder is not replaced inside a safehouse", countInSafehouse == 0 and #added == 1)

-- A player stays there: it comes from out of sight and walks to its place, also if it should stand still.
saved.OpenSupplies.groups, crowd, added, playerX = {}, {}, {}, 0
OpenSuppliesGroups.add({ newZombie(9, 3) }, place, { key = key, stayWithin = false, stayStill = true })
local minutes = 0
while #added == 0 and minutes < 20 do
    pass(1)
    minutes = minutes + 1
end
local comer = added[1]
-- These zombies have no y, so it may seem to have arrived already.
if comer then comer.x = 30 end
triggerEvent("EveryOneMinute")
local isWalking = comer and called[comer] ~= nil
if comer then
    comer.x = 1
    triggerEvent("EveryOneMinute")
    called[comer] = nil
    comer.x = 9
    triggerEvent("EveryOneMinute")
    triggerEvent("OnZombieDead", comer)
end
check("if a player stays, the new holder walks there from out of sight, once",
    #added == 1 and minutes > 7 and minutes < 13 and isWalking and not called[comer] and #comer.items == 1)
getSpecificPlayer = realGetPlayer

-- Standing still.
ZombieIdleState = { instance = function() return "idle" end }
local function newWalker(goal)
    local walker = { state = "idle", variables = { bPathfind = true }, goal = goal, timer = 0 }
    function walker:getTarget() return self.target end
    function walker:isDead() return false end
    function walker:isMoving() return self.variables.bMoving == true end
    function walker:getVariableBoolean(name) return self.variables[name] == true end
    function walker:setVariable(name, value) self.variables[name] = value end
    function walker:isCurrentState(state) return self.state == state end
    function walker:setStateEventDelayTimer(value) self.timer = value end
    function walker:getPathFindBehavior2() 
        return {
            isGoalLocation = function() return self.goal == "location" end,
            isGoalSound = function() return self.goal == "sound" end,
        }
    end
    function walker:setPath2() end
    function walker:pathToLocation() self.goal, self.variables.bPathfind = "location", true end
    return walker
end
local wanderer, listener, hunter, stranger, returner = newWalker("location"), newWalker("sound"), newWalker("location"),
    newWalker("location"), newWalker("location")
hunter.target = "player"
OpenSuppliesWalk.setOrders({ wanderer, listener, hunter, returner }, {})
realStart(returner, 1, 1, 0)
OpenSuppliesWalk.setOrders({ wanderer, listener, hunter, returner }, {})
for _, walker in ipairs({ wanderer, listener, hunter, stranger, returner }) do OpenSuppliesWalk.update(walker) end
check("only walking about is stopped: not to a sound, to a player or back home",
    not wanderer.variables.bPathfind and wanderer.timer > 0 and listener.variables.bPathfind and hunter.variables.bPathfind
    and stranger.variables.bPathfind and stranger.timer == 0 and returner.variables.bPathfind)
returner.variables.bPathfind = false
OpenSuppliesWalk.update(returner)
returner.variables.bPathfind = true
OpenSuppliesWalk.update(returner)
local guard, deafWanderer, deafHunter = newWalker("sound"), newWalker("location"), newWalker("sound")
deafHunter.target = "player"
OpenSuppliesWalk.setOrders({}, { guard, deafWanderer, deafHunter })
for _, walker in ipairs({ guard, deafWanderer, deafHunter }) do OpenSuppliesWalk.update(walker) end
check("one that ignores sounds follows none, but may wander and chase", not guard.variables.bPathfind
    and deafWanderer.variables.bPathfind and deafHunter.variables.bPathfind)
check("once back, it stands still again", not returner.variables.bPathfind)

-- Changes while the story goes on.
saved.OpenSupplies.groups = {}
local guardA, guardB, visitor = newZombie(1, 1), newZombie(2, 2), newZombie(3, 3)
crowd = { guardA, guardB, visitor }
OpenSuppliesGroups.add({ guardA, guardB }, place, { eventId = "e1", name = "guards", stayStill = true, ignoresSounds = true, stayWithin = 12 })
OpenSuppliesGroups.add({ visitor }, place, { eventId = "e1", name = "visitors" })
local realOrders, ordered = OpenSuppliesWalk.setOrders, nil
OpenSuppliesWalk.setOrders = function(still, soundless) ordered = #still .. "/" .. #soundless end
local changed = OpenSupplies.changeZombies("e1", { ignoresSounds = false }, "guards")
check("a story can change one group at once", changed == 1 and ordered == "2/0")
changed = OpenSupplies.changeZombies("e1", { stayStill = true, ignoresSounds = true, stayWithin = false })
check("or all of an event", changed == 2 and ordered == "3/3" and saved.OpenSupplies.groups[1].stayWithin == false)
check("wrong changes are refused", OpenSupplies.changeZombies("e1", { ignoresSounds = 1 }) == 0
    and OpenSupplies.changeZombies("e1", { key = false }) == 0 and OpenSupplies.changeZombies("other", { stayStill = true }) == 0)
OpenSuppliesWalk.setOrders = realOrders

saved.OpenSupplies.groups = {}
crowd = {}
OpenSuppliesGroups.add({ newZombie(1, 0) }, place, { stayWithin = 12 })
OpenSuppliesGroups.add({ newZombie(1, 0) }, { x = 5000, y = 0, z = 0 }, { key = key })
getSquare = function() return nil end
hours = hours + 61 * 24
triggerEvent("EveryOneMinute")
check("old groups are forgotten, except with a key", #saved.OpenSupplies.groups == 1)
saved.OpenSupplies.groups = {}
hours, crowd, getSquare = hours - 61 * 24, {}, realGetSquare

-- Expiry, with a stubbed world. 'near' says whether somebody is there.
local near, withSupplies, cleanedAt = false, nil, nil
OpenSuppliesPlacement.isLoaded = function() return near end
OpenSuppliesPlacement.isMarked = function() return false end
OpenSuppliesPlacement.prepare = function() return {} end
OpenSuppliesPlacement.hasRoom = function() return true end
OpenSuppliesPlacement.mark = function() end
OpenSuppliesPlacement.place = function(_, _, _, with)
    withSupplies = with
    return { containers = {}, vehicles = {}, zombies = {} }
end
OpenSuppliesPlacement.rememberContents = function() end
OpenSuppliesPlacement.clean = function() return { removed = 1, kept = 0 } end
-- Returns whether supplies were placed on arrival, and the day they were removed, counted from the event.
local function live(arrivalDay, definition)
    near, withSupplies, cleanedAt = false, nil, nil
    saved.OpenSupplies.events = {}
    local start = hours
    definition.where, definition.what = here, {}
    definition.onCleaned = function() cleanedAt = (hours - start) / 24 end
    OpenSupplies.register("Expiry", definition)
    OpenSupplies.start("Expiry")
    while hours < start + 40 * 24 do
        hours = hours + 1
        near = hours >= start + arrivalDay * 24
        triggerEvent("EveryOneMinute")
    end
    return withSupplies, cleanedAt
end
local function isAbout(value, expected) return value ~= nil and math.abs(value - expected) < 0.1 end
local with, at = live(1, {})
check("arrival on day 1: gone on day 6", with and isAbout(at, 6))
with, at = live(8, {})
check("arrival on day 8: gone on day 10", with and isAbout(at, 10))
with, at = live(12, {})
check("arrival on day 12: no supplies", with == false)
with, at = live(1, { expireDays = 3, expireDaysAfterArrival = false })
check("a story mod can change both times", with and isAbout(at, 3))
with, at = live(1, { expireDays = false, expireDaysAfterArrival = false })
check("a story mod can keep supplies forever", with and at == nil)

-- Somebody claims a safehouse beside an event that still waits.
local function arrive(position)
    near, withSupplies, saved.OpenSupplies.events = false, nil, {}
    OpenSupplies.register("Neighbor", {
        where = { area = { x1 = 5000, y1 = 5000, x2 = 5010, y2 = 5010 }, avoid = { safehouses = 20 } }, what = {},
    })
    OpenSupplies.start("Neighbor", position)
    safehouse = { x1 = 5020, y1 = 5000, x2 = 5030, y2 = 5010 }
    near = true
    triggerEvent("EveryOneMinute")
    safehouse = nil
    return withSupplies ~= nil, #OpenSupplies.getPending()
end
local wasPlaced, waiting = arrive(nil)
check("cancelled beside a new safehouse", not wasPlaced and waiting == 0 and wasLogged("a safehouse is too near now"))
check("not at an exact position", (arrive({ x = 5005, y = 5005 })))

if failed > 0 then os.exit(1) end
