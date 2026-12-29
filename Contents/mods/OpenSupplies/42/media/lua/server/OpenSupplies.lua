-- OpenSupplies: the event engine. Runs on the server and in single player only.
-- The interface is in beta and may still change. It is described in docs/story-mods.md.
if isClient() then return end

require "OpenSuppliesTimes"
require "OpenSuppliesPlaces"
require "OpenSuppliesPlacement"

OpenSupplies = OpenSupplies or {}

local STATUS_PENDING = "pending"
local STATUS_PLACED = "placed"

-- Each stage of an event calls a function of its definition, then triggers a Lua event for all other mods.
local STAGE_STARTED = { name = "started", callback = "onStarted", signal = "OnOpenSuppliesStarted" }
local STAGE_PLACED = { name = "placed", callback = "onPlaced", signal = "OnOpenSuppliesPlaced" }
local STAGE_CANCELLED = { name = "cancelled", callback = "onCancelled", signal = "OnOpenSuppliesCancelled" }
local STAGE_CLEANED = { name = "cleaned", callback = "onCleaned", signal = "OnOpenSuppliesCleaned" }
local STAGES = { STAGE_STARTED, STAGE_PLACED, STAGE_CANCELLED, STAGE_CLEANED }

for _, stage in ipairs(STAGES) do LuaEventManager.AddEvent(stage.signal) end

-- Definitions hold functions, so they are never saved. Story mods register them again at every start.
local definitions = {}
-- Problems already logged since the start, so that a waiting event does not fill the log.
local warned = {}
-- What waiting events will contain. Kept until they are placed, so that a random scene does not change.
local contents = {}

local function log(text)
    print("[OpenSupplies] " .. text)
end

local function warnOnce(key, text)
    if warned[key] then return end
    warned[key] = true
    log(text)
end

local function getSaved(name)
    local data = ModData.getOrCreate("OpenSupplies")
    data[name] = data[name] or {}
    return data[name]
end

local function getEvents() return getSaved("events") end

-- What story mods and listeners get. Changes to it are not kept, except inside 'data'.
local function describe(id, event)
    return {
        id = id,
        type = event.type,
        x = event.x,
        y = event.y,
        z = event.z,
        direction = event.direction,
        worldHours = event.worldHours,
        announce = event.announce,
        data = event.data,
    }
end

-- The players that a condition allows, by the numbers that their own game knows them by.
local function getListeners(hears)
    local listeners = {}
    if isServer() then
        local players = getOnlinePlayers()
        for i = 0, players:size() - 1 do
            if hears(players:get(i)) then table.insert(listeners, players:get(i):getOnlineID()) end
        end
    else
        for i = 0, 3 do
            local player = getSpecificPlayer(i)
            if player and hears(player) then table.insert(listeners, i) end
        end
    end
    return listeners
end

--- Plays a sound for the players near a place, which does not have to be loaded.
-- @param name nil if only zombies should hear something
-- @param options optional. distance: how far it is heard in squares, or "all"; the sound's own range by default.
--   volume: how loud, 1 by default. attracts: how far zombies are attracted, not at all by default. hears: function(player) that says who may
--   hear it; everybody by default.
function OpenSupplies.playSound(name, position, options)
    options = options or {}
    if name then
        local args = { sound = name, x = position.x + 0.5, y = position.y + 0.5, z = position.z or 0,
            distance = options.distance, volume = options.volume, listeners = options.hears and getListeners(options.hears) or nil }
        if isServer() then
            sendServerCommand("OpenSupplies", "sound", args)
        else
            triggerEvent("OnServerCommand", "OpenSupplies", "sound", args)
        end
    end
    if options.attracts then
        -- The game knows this only where the map is loaded.
        addSound(nil, position.x, position.y, position.z or 0, options.attracts, options.attracts)
    end
end

local function playSounds(definition, stage, info)
    local sounds = definition and definition.sounds
    if type(sounds) == "function" then sounds = sounds(info) end
    for _, spec in ipairs(sounds or {}) do
        if spec.when == stage.name then
            OpenSupplies.playSound(spec.sound, info, {
                distance = spec.distance,
                volume = spec.volume,
                attracts = spec.attracts,
                hears = spec.hears and function(player) return spec.hears(player, info) end or nil,
            })
        end
    end
end

local function notify(stage, id, event, details)
    local info = describe(id, event)
    local definition = definitions[event.type]
    local isPlayed, soundProblem = pcall(playSounds, definition, stage, info)
    if not isPlayed then log(event.type .. " " .. id .. ": 'sounds' failed: " .. tostring(soundProblem)) end
    local callback = definition and definition[stage.callback]
    if callback then
        local ok, problem = pcall(callback, info, details)
        if not ok then log(event.type .. " " .. id .. ": '" .. stage.callback .. "' failed: " .. tostring(problem)) end
    end
    if details ~= nil then
        triggerEvent(stage.signal, info, details)
    else
        triggerEvent(stage.signal, info)
    end
end

-- The story mod's value, or else the server owner's. Returns hours, or nil for never.
local function getExpireHours(value, option)
    if value == nil then value = SandboxVars.OpenSupplies[option] end
    if not value or value <= 0 then return nil end
    return value * 24
end

local function getSoundProblem(sounds)
    if sounds == nil or type(sounds) == "function" then return nil end
    if type(sounds) ~= "table" then return "'sounds' must be a list or a function" end
    for _, spec in ipairs(sounds) do
        local isStage = false
        for _, stage in ipairs(STAGES) do isStage = isStage or type(spec) == "table" and spec.when == stage.name end
        if not isStage then return "each of 'sounds' needs 'when': started, placed, cancelled or cleaned" end
        if type(spec.sound) ~= "string" and (spec.sound ~= nil or not spec.attracts) then
            return "each of 'sounds' needs a 'sound', or 'attracts' if only zombies hear it"
        end
        if spec.distance ~= nil and spec.distance ~= "all" and type(spec.distance) ~= "number" then
            return "'distance' of a sound must be a number or \"all\""
        end
        if spec.volume ~= nil and not (type(spec.volume) == "number" and spec.volume > 0) then
            return "'volume' of a sound must be a number above 0"
        end
        if spec.hears ~= nil and type(spec.hears) ~= "function" then return "'hears' of a sound must be a function" end
        if spec.attracts ~= nil and type(spec.attracts) ~= "number" then return "'attracts' of a sound must be a number" end
    end
    return nil
end

local function getProblem(eventType, definition)
    if type(eventType) ~= "string" or eventType == "" then return "the type must be a name" end
    if type(definition) ~= "table" then return "the definition must be a table" end
    if definition.when ~= nil then
        local problem = OpenSuppliesTimes.getProblem(definition.when)
        if problem then return problem end
    end
    local problem = OpenSuppliesPlaces.getProblem(definition.where)
    if problem then return problem end
    if type(definition.what) ~= "function" and type(definition.what) ~= "table" then
        return "'what' must be a table or a function"
    end
    local soundProblem = getSoundProblem(definition.sounds)
    if soundProblem then return soundProblem end
    if definition.announce ~= nil and type(definition.announce) ~= "string" then return "'announce' must be a text" end
    for _, key in ipairs({ "expireDays", "expireDaysAfterArrival" }) do
        local days = definition[key]
        if days ~= nil and days ~= false and not (type(days) == "number" and days > 0) then
            return "'" .. key .. "' must be a number above 0, or false"
        end
    end
    for _, stage in ipairs(STAGES) do
        local callback = definition[stage.callback]
        if callback ~= nil and type(callback) ~= "function" then
            return "'" .. stage.callback .. "' must be a function"
        end
    end
    return nil
end

--- Adds an event type. Call it while the Lua files load.
-- @param eventType a name that never changes, such as "MyMod.MyEvent"
-- @return true if the type was accepted
function OpenSupplies.register(eventType, definition)
    local problem = getProblem(eventType, definition)
    if problem then
        log("event type " .. tostring(eventType) .. " skipped: " .. problem)
        return false
    end
    definitions[eventType] = definition
    return true
end

--- Starts an event now. Its contents appear when the place is loaded.
-- @param position optional { x, y, z } in place of the type's own
-- @param data optional table to save with the event
-- @return the event's ID, or nil
function OpenSupplies.start(eventType, position, data)
    local definition = definitions[eventType]
    if not definition then
        log("cannot start unknown event type " .. tostring(eventType))
        return nil
    end
    local where = position or definition.where
    -- Also with a position of its own, because the function may give the data that the event needs.
    if type(definition.where) == "function" and (not position or data == nil) then
        local ok, result, resultData = pcall(definition.where)
        if not ok then
            log(eventType .. " not started: 'where' failed: " .. tostring(result))
            return nil
        end
        if not position then where = result end
        if data == nil then data = resultData end
    end
    -- A function may also return rules for the engine to choose by.
    local avoidSafehouses
    if where ~= nil and type(where) ~= "function" and not OpenSuppliesPlaces.getProblem(where) then
        -- Not for an exact position: somebody wanted the event just there.
        if not OpenSuppliesPlaces.isPosition(where) then avoidSafehouses = where.avoid and where.avoid.safehouses end
        where = OpenSuppliesPlaces.choose(where)
    else
        where = nil
    end
    if not where then
        log(eventType .. " not started: no place found")
        return nil
    end

    local hours = getGameTime():getWorldAgeHours()
    local expireHours = getExpireHours(definition.expireDays, "ExpireDays")
    local direction = where.direction or OpenSuppliesPlaces.getRoadDirection(math.floor(where.x), math.floor(where.y))
    -- Random, not counted: a counter would hand out the same ID again after a crash without saving.
    local id = getRandomUUID()
    local event = {
        type = eventType,
        status = STATUS_PENDING,
        x = math.floor(where.x),
        y = math.floor(where.y),
        z = math.floor(where.z or 0),
        -- Fixed scenes stand along the road, one way or the other.
        direction = where.direction or (direction or ZombRand(2) * 90) + ZombRand(2) * 180,
        -- Away from roads another direction is as good, if the scene does not fit this way.
        isAnyDirection = direction == nil or nil,
        worldHours = hours,
        expires = expireHours and hours + expireHours or nil,
        hoursAfterArrival = getExpireHours(definition.expireDaysAfterArrival, "ExpireDaysAfterArrival"),
        announce = definition.announce,
        avoidSafehouses = avoidSafehouses,
        data = data,
    }
    getEvents()[id] = event
    log(eventType .. " " .. id .. " started at " .. event.x .. "," .. event.y .. "," .. event.z)
    notify(STAGE_STARTED, id, event)
    return id
end

--- Cancels an event that is still waiting for its place to load.
function OpenSupplies.cancel(id)
    local events = getEvents()
    local event = events[id]
    if not event or event.status ~= STATUS_PENDING then return false end
    events[id] = nil
    contents[id] = nil
    log(event.type .. " " .. id .. " cancelled")
    notify(STAGE_CANCELLED, id, event)
    return true
end

local ZOMBIE_CHANGES = { stayStill = "boolean", ignoresSounds = "boolean", stayWithin = "number" }

--- Changes how the zombies of an event behave from now on. Works from 'onPlaced' until they are dead.
-- @param changes a table with any of stayStill, ignoresSounds and stayWithin
-- @param zombieId optional: only the zombies with this 'id'
-- @return the number of groups that were changed
function OpenSupplies.changeZombies(eventId, changes, zombieId)
    for key, value in pairs(changes) do
        local isRight = type(value) == ZOMBIE_CHANGES[key] or key == "stayWithin" and value == false
        if not isRight then
            log("changeZombies: '" .. tostring(key) .. "' cannot be " .. tostring(value))
            return 0
        end
    end
    return OpenSuppliesGroups.change(eventId, changes, zombieId)
end

--- The names of all event types, sorted.
function OpenSupplies.getTypes()
    local types = {}
    for eventType in pairs(definitions) do table.insert(types, eventType) end
    table.sort(types)
    return types
end

--- All events that still wait for their place to load, oldest first.
function OpenSupplies.getPending()
    local pending = {}
    for id, event in pairs(getEvents()) do
        if event.status == STATUS_PENDING then table.insert(pending, describe(id, event)) end
    end
    table.sort(pending, function(a, b) return a.worldHours < b.worldHours end)
    return pending
end

local function hasExpired(event)
    return event.expires ~= nil and getGameTime():getWorldAgeHours() >= event.expires
end

-- Somebody is near for the first time. Supplies expire at whichever time comes first.
local function setPlaced(event)
    event.status = STATUS_PLACED
    if event.hoursAfterArrival then
        local expires = getGameTime():getWorldAgeHours() + event.hoursAfterArrival
        if event.expires == nil or expires < event.expires then event.expires = expires end
    end
end

local function tryPlace(id, event)
    -- The map can be saved before the global data. After a crash in between, everything is there
    -- although the event still counts as waiting.
    if OpenSuppliesPlacement.isMarked(event, id) then
        setPlaced(event)
        log(event.type .. " " .. id .. " was already placed")
        return
    end

    local definition = definitions[event.type]
    if not definition then
        warnOnce(id, event.type .. " " .. id .. " waits: no mod registers this type any more")
        return
    end

    -- Somebody may have claimed a safehouse there since the event started.
    if event.avoidSafehouses and OpenSuppliesPlaces.isNearSafehouse(event.x, event.y, event.avoidSafehouses) then
        log(event.type .. " " .. id .. ": a safehouse is too near now")
        OpenSupplies.cancel(id)
        return
    end

    local what = contents[id] or definition.what
    if type(what) == "function" then
        local ok, result = pcall(what, describe(id, event))
        if not ok or type(result) ~= "table" then
            warnOnce(id, event.type .. " " .. id .. " waits: 'what' failed: " .. tostring(result))
            return
        end
        what = result
        contents[id] = what
    end

    local ok, scene = pcall(OpenSuppliesPlacement.prepare, what, event, log)
    if not ok then
        warnOnce(id, event.type .. " " .. id .. " waits: its contents are wrong: " .. tostring(scene))
        return
    end
    -- A large scene needs more of the map than was checked before.
    if scene.isWaiting then return end
    if scene.isTooLarge then
        log(event.type .. " " .. id .. ": no room for its scene")
        OpenSupplies.cancel(id)
        return
    end
    if not OpenSuppliesPlacement.hasRoom(event) then
        warnOnce(id, event.type .. " " .. id .. " waits: no free square near its place")
        return
    end

    -- Before placing: an error halfway must not repeat the event every minute.
    -- Nobody came in time: the supplies are gone, the rest is still there.
    local withSupplies = not hasExpired(event)
    event.direction = scene.direction
    setPlaced(event)
    OpenSuppliesPlacement.mark(event, id)
    contents[id] = nil
    local objects = OpenSuppliesPlacement.place(scene, event, id, withSupplies, log)
    log(event.type .. " " .. id .. " placed, containers: " .. #objects.containers
        .. ", vehicles: " .. #objects.vehicles .. ", zombies: " .. #objects.zombies)
    notify(STAGE_PLACED, id, event, objects)
    -- After the callbacks, which may have changed the contents.
    OpenSuppliesPlacement.rememberContents(objects.containers)
end

local function clean(id, event)
    local result = OpenSuppliesPlacement.clean(event, id)
    getEvents()[id] = nil
    log(event.type .. " " .. id .. " cleaned, removed: " .. result.removed .. ", kept: " .. result.kept)
    notify(STAGE_CLEANED, id, event, result)
end

local function update()
    -- Collected first, because callbacks may start or cancel events.
    local events = getEvents()
    local ids = {}
    for id, event in pairs(events) do
        if event.status == STATUS_PENDING or hasExpired(event) then table.insert(ids, id) end
    end
    for _, id in ipairs(ids) do
        local event = events[id]
        if event and OpenSuppliesPlacement.isLoaded(event) then
            if event.status == STATUS_PENDING then tryPlace(id, event) else clean(id, event) end
        end
    end
end

local function startDueEvents()
    local states = getSaved("times")
    for _, eventType in ipairs(OpenSupplies.getTypes()) do
        local when = definitions[eventType].when
        if when then
            local hours = getGameTime():getWorldAgeHours()
            states[eventType] = states[eventType] or {}
            local ok, due = pcall(OpenSuppliesTimes.isDue, when, states[eventType], hours)
            if not ok then
                warnOnce(eventType, eventType .. " does not start: 'when' failed: " .. tostring(due))
            elseif due and OpenSupplies.start(eventType) then
                OpenSuppliesTimes.setStarted(when, states[eventType], hours)
            end
        end
    end
end

Events.EveryOneMinute.Add(update)
Events.EveryTenMinutes.Add(startDueEvents)
