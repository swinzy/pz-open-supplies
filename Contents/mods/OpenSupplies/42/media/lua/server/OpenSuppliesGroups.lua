-- The zombies of an event belong together: they stay near their place, and one of them may have a key.
-- The game does not help to know them again. It lets them wander, forgets everything about them when their
-- area unloads except how they look, and may remove some when there are too many.
if isClient() then return end

require "OpenSuppliesWalk"

OpenSuppliesGroups = {}

-- A zombie seen again after its area was unloaded may have moved this far.
local MAX_DISTANCE = 100
-- Groups without a key are forgotten after this time.
local MAX_DAYS = 60
-- A zombie is gone if it is not there all this time, in real milliseconds and in game minutes, while a player is
-- near. The game has zombies only around players, and brings them back some time after the map.
local TIME_UNTIL_LOST = 30000
local MINUTES_UNTIL_LOST = 3
local SEEN_DISTANCE = 40
-- The way home in one go. Longer ways may lead through places that are not loaded.
local MAX_STEP = 30
-- One that stands still goes back to its own square if it is farther away than this.
local STILL_DISTANCE = 2
-- A lost zombie with a key comes back near its place, but not in front of a player.
local MIN_PLAYER_DISTANCE = 15
local RESPAWN_RADIUS = 8
-- If a player stays there for this many game minutes, it comes from farther away and walks to its place.
local MINUTES_UNTIL_COMING = 3
local COMING_MIN_DISTANCE = 25
local COMING_MAX_DISTANCE = 35
local ARRIVED_DISTANCE = 4
local NO_HAT = 32768

-- On a zombie, while it is loaded: which one it is. The game clears it when it uses the zombie again.
local MARK = "OpenSuppliesMember"

local function getGroups()
    local data = ModData.getOrCreate("OpenSupplies")
    data.groups = data.groups or {}
    return data.groups
end

-- The game saves this number with each zombie: its outfit, sex and one of 500 looks. The names of outfits
-- are not reliable after an area was unloaded. Without the bit for a lost hat, it never changes.
local function getLook(zombie)
    local id = zombie:getPersistentOutfitID()
    local low = id % 65536
    if low < 0 then low = low + 65536 end
    if low >= NO_HAT then id = id - NO_HAT end
    return id
end

local function getDistance(a, x, y)
    local dx, dy = a.x - x, a.y - y
    return math.sqrt(dx * dx + dy * dy)
end

local function newMember(zombie)
    local member = {
        id = getRandomUUID(),
        look = getLook(zombie),
        x = zombie:getX(),
        y = zombie:getY(),
        homeX = zombie:getX(),
        homeY = zombie:getY(),
    }
    zombie:getModData()[MARK] = member.id
    return member
end

--- Remembers zombies that were just placed.
-- @param options eventId, name: to change the group later; the name is optional.
--   stayWithin: distance in squares they come back from, or false.
--   stayStill: they do not move until something attracts them.
--   ignoresSounds: only what they see or smell attracts them.
--   key: { id, name } of the key one of them has.
function OpenSuppliesGroups.add(zombies, position, options)
    if #zombies == 0 then return end
    -- Nothing to do for them, now or later.
    if not (options.name or options.stayWithin or options.stayStill or options.ignoresSounds or options.key) then return end
    local members = {}
    for _, zombie in ipairs(zombies) do table.insert(members, newMember(zombie)) end
    table.insert(getGroups(), {
        eventId = options.eventId,
        name = options.name,
        x = position.x,
        y = position.y,
        z = position.z,
        stayWithin = options.stayWithin,
        stayStill = options.stayStill,
        ignoresSounds = options.ignoresSounds,
        key = options.key,
        members = members,
        worldHours = getGameTime():getWorldAgeHours(),
    })
end

local function getZombies()
    local zombies = {}
    local list = getCell():getZombieList()
    for i = 0, list:size() - 1 do table.insert(zombies, list:get(i)) end
    return zombies
end

local function isNearPlayer(x, y, minDistance)
    local players = {}
    if isServer() then
        local online = getOnlinePlayers()
        for i = 0, online:size() - 1 do table.insert(players, online:get(i)) end
    else
        for i = 0, 3 do table.insert(players, getSpecificPlayer(i)) end
    end
    for _, player in ipairs(players) do
        if getDistance({ x = x, y = y }, player:getX(), player:getY()) < minDistance then return true end
    end
    return false
end

-- Members that are not where they should be, by ID: since when, and for how many game minutes. Not saved, because
-- it must not go on over a restart.
local absences = {}

local function updateAbsence(member, group, isPresent)
    local isExpected = not isPresent and getSquare(math.floor(member.x), math.floor(member.y), group.z) ~= nil
        and isNearPlayer(member.x, member.y, SEEN_DISTANCE)
    if not isExpected then
        absences[member.id] = nil
        return
    end
    local absence = absences[member.id] or { since = getTimestampMs(), minutes = 0 }
    absence.minutes = absence.minutes + 1
    absences[member.id] = absence
end

-- Where a member was last seen. As long as that is not loaded, the member is there, and no other zombie is it.
local function isPlaceLoaded(member, group)
    return getSquare(math.floor(member.x), math.floor(member.y), group.z) ~= nil
end

-- Finds the zombie of each member that is loaded. Marked ones are certain. After an area was loaded again, the
-- nearest pairs of a member and a zombie that looks the same are taken.
local function findMembers(zombies)
    local membersById, zombiesById, isMissing = {}, {}, {}
    for _, group in ipairs(getGroups()) do
        for _, member in ipairs(group.members) do
            membersById[member.id] = member
            isMissing[member.id] = isPlaceLoaded(member, group)
        end
    end
    local unknownByLook = {}
    for _, zombie in ipairs(zombies) do
        local id = zombie:hasModData() and zombie:getModData()[MARK]
        if id then
            if membersById[id] then zombiesById[id] = zombie end
        else
            local look = getLook(zombie)
            unknownByLook[look] = unknownByLook[look] or {}
            table.insert(unknownByLook[look], zombie)
        end
    end
    local pairsFound = {}
    for id, member in pairs(membersById) do
        for _, zombie in ipairs(isMissing[id] and not zombiesById[id] and unknownByLook[member.look] or {}) do
            local distance = getDistance(member, zombie:getX(), zombie:getY())
            if distance <= MAX_DISTANCE then
                table.insert(pairsFound, { id = id, zombie = zombie, distance = distance })
            end
        end
    end
    table.sort(pairsFound, function(a, b) return a.distance < b.distance end)
    local isTaken, recognized = {}, 0
    for _, pair in ipairs(pairsFound) do
        if not zombiesById[pair.id] and not isTaken[pair.zombie] then
            isTaken[pair.zombie] = true
            zombiesById[pair.id] = pair.zombie
            pair.zombie:getModData()[MARK] = pair.id
            recognized = recognized + 1
        end
    end
    if recognized > 0 then print("[OpenSupplies] zombies of events recognized again: " .. recognized) end
    return zombiesById
end

-- A free square near a place, or on the way there.
local function findWay(zombie, x, y, z, spread)
    local distance = getDistance({ x = x, y = y }, zombie:getX(), zombie:getY())
    if distance > MAX_STEP then
        x = zombie:getX() + (x - zombie:getX()) * MAX_STEP / distance
        y = zombie:getY() + (y - zombie:getY()) * MAX_STEP / distance
        spread = math.max(spread, 3)
    end
    for _ = 1, 10 do
        local square = getSquare(math.floor(x) + ZombRand(-spread, spread + 1),
            math.floor(y) + ZombRand(-spread, spread + 1), z)
        if square and square:isFree(false) then return square end
    end
    return nil
end

local function callBack(zombie, member, group)
    if member.isComing and getDistance(group, zombie:getX(), zombie:getY()) <= ARRIVED_DISTANCE then
        member.isComing = nil
    end
    if not group.stayWithin and not member.isComing then return end
    local square
    if member.isComing then
        square = findWay(zombie, group.x, group.y, group.z, 2)
    elseif group.stayStill then
        if getDistance({ x = member.homeX, y = member.homeY }, zombie:getX(), zombie:getY()) > STILL_DISTANCE then
            square = findWay(zombie, member.homeX, member.homeY, group.z, 0)
        end
    elseif getDistance(group, zombie:getX(), zombie:getY()) > group.stayWithin then
        square = findWay(zombie, group.x, group.y, group.z, math.max(1, math.floor(group.stayWithin / 2)))
    end
    if not square then return end
    local x, y, z = square:getX(), square:getY(), square:getZ()
    -- A server moves no zombies itself: one without an owner stands still until a player comes near.
    local owner = isServer() and zombie:getOwnerPlayer()
    if owner then
        sendServerCommand(owner, "OpenSupplies", "walk", { zombie = zombie:getOnlineID(), x = x, y = y, z = z })
    else
        OpenSuppliesWalk.start(zombie, x, y, z)
    end
end

-- Players whose games were last told about zombies with orders, by online ID.
local isTold = {}

-- In multiplayer each zombie obeys the game of the player that moves it.
local function giveOrders(still, soundless)
    if not isServer() then
        OpenSuppliesWalk.setOrders(still, soundless)
        return
    end
    local ordersByPlayer = {}
    local function add(zombies, kind)
        for _, zombie in ipairs(zombies) do
            local owner = zombie:getOwnerPlayer()
            if owner then
                local playerId = owner:getOnlineID()
                ordersByPlayer[playerId] = ordersByPlayer[playerId] or { still = {}, soundless = {} }
                table.insert(ordersByPlayer[playerId][kind], zombie:getOnlineID())
            end
        end
    end
    add(still, "still")
    add(soundless, "soundless")
    local players = getOnlinePlayers()
    for i = 0, players:size() - 1 do
        local player = players:get(i)
        local playerId = player:getOnlineID()
        if ordersByPlayer[playerId] or isTold[playerId] then
            sendServerCommand(player, "OpenSupplies", "orders", ordersByPlayer[playerId] or { still = {}, soundless = {} })
        end
    end
    isTold = ordersByPlayer
end

local function isLost(member)
    local absence = absences[member.id]
    return absence ~= nil and absence.minutes >= MINUTES_UNTIL_LOST
        and getTimestampMs() - absence.since >= TIME_UNTIL_LOST
end

local function areAllLost(group)
    for _, member in ipairs(group.members) do
        if not isLost(member) then return false end
    end
    return true
end

local function addHolder(group, square, isComing)
    local zombie = addZombiesInOutfit(square:getX(), square:getY(), group.z, 1, nil, 50):get(0)
    -- The same person, as far as anybody can see.
    if group.members[1].look ~= 0 then zombie:dressInPersistentOutfitID(group.members[1].look) end
    print("[OpenSupplies] the zombies with the key at " .. group.x .. "," .. group.y .. " vanished, added one"
        .. (isComing and " that walks there" or ""))
    local member = newMember(zombie)
    if isComing then
        member.isComing = true
        member.homeX, member.homeY = group.members[1].homeX, group.members[1].homeY
    end
    group.members = { member }
    group.minutesWaited = nil
end

-- All zombies of a group vanished without dying, and nobody could get the key any more: a new one has it.
local function replaceHolder(group)
    for _ = 1, 20 do
        local x = group.x + ZombRand(-RESPAWN_RADIUS, RESPAWN_RADIUS + 1)
        local y = group.y + ZombRand(-RESPAWN_RADIUS, RESPAWN_RADIUS + 1)
        local square = getSquare(x, y, group.z)
        if square and square:isFree(true) and not isNearPlayer(x, y, MIN_PLAYER_DISTANCE) then
            addHolder(group, square, false)
            return
        end
    end
    group.minutesWaited = (group.minutesWaited or 0) + 1
    if group.minutesWaited <= MINUTES_UNTIL_COMING then return end
    for _ = 1, 40 do
        local angle = ZombRandFloat(0, 2 * math.pi)
        local distance = ZombRandFloat(COMING_MIN_DISTANCE, COMING_MAX_DISTANCE)
        local x = math.floor(group.x + math.cos(angle) * distance)
        local y = math.floor(group.y + math.sin(angle) * distance)
        local square = getSquare(x, y, group.z)
        if square and square:isFree(true) and square:isOutside() and not isNearPlayer(x, y, COMING_MIN_DISTANCE) then
            addHolder(group, square, true)
            return
        end
    end
end

local function update()
    local groups = getGroups()
    local now = getGameTime():getWorldAgeHours()
    for i = #groups, 1, -1 do
        local group = groups[i]
        -- Without 'members': saved by an earlier version.
        if not group.members or not group.key and now - group.worldHours > MAX_DAYS * 24 then table.remove(groups, i) end
    end
    local still, soundless = {}, {}
    if #groups > 0 then
        local zombiesById = findMembers(getZombies())
        for _, group in ipairs(groups) do
            for _, member in ipairs(group.members) do
                local zombie = zombiesById[member.id]
                if zombie then
                    member.x, member.y, member.look = zombie:getX(), zombie:getY(), getLook(zombie)
                    if group.stayStill then table.insert(still, zombie) end
                    if group.ignoresSounds then table.insert(soundless, zombie) end
                    callBack(zombie, member, group)
                end
                updateAbsence(member, group, zombie ~= nil)
            end
            if group.key and areAllLost(group) and getSquare(group.x, group.y, group.z) then replaceHolder(group) end
        end
    end
    giveOrders(still, soundless)
end

-- The game empties a zombie's pockets when it dies, so the key is handed out only now.
local function giveKey(zombie, key)
    local item = instanceItem("Base.CarKey")
    item:setKeyId(key.id)
    item:setName(key.name)
    zombie:getInventory():AddItem(item)
end

local function onZombieDead(zombie)
    local groups = getGroups()
    if #groups == 0 then return end
    local id = zombie:hasModData() and zombie:getModData()[MARK]
    if not id then
        -- It may have died before the next update after its area was loaded.
        local zombies = getZombies()
        table.insert(zombies, zombie)
        for memberId, found in pairs(findMembers(zombies)) do
            if found == zombie then id = memberId end
        end
        if not id then return end
    end
    for i, group in ipairs(groups) do
        for j, member in ipairs(group.members) do
            if member.id == id then
                table.remove(group.members, j)
                local others = 0
                for _, other in ipairs(group.members) do
                    if not isLost(other) then others = others + 1 end
                end
                -- Each one has the same chance; the last one has it for certain.
                if group.key and ZombRand(others + 1) == 0 then
                    giveKey(zombie, group.key)
                    group.key = nil
                end
                if #group.members == 0 then table.remove(groups, i) end
                return
            end
        end
    end
end

--- Changes stayWithin, stayStill and ignoresSounds of the zombies of an event, also while they are not loaded.
-- @param name only the group with this name, or nil for all
-- @return the number of groups that were changed
function OpenSuppliesGroups.change(eventId, changes, name)
    local count = 0
    for _, group in ipairs(getGroups()) do
        if group.eventId == eventId and (name == nil or group.name == name) then
            for key, value in pairs(changes) do group[key] = value end
            count = count + 1
        end
    end
    if count > 0 then update() end
    return count
end

--- Right after an event is placed, so that its zombies do not walk away in the first minute.
OpenSuppliesGroups.update = update

Events.EveryOneMinute.Add(update)
Events.OnZombieDead.Add(onZombieDead)
