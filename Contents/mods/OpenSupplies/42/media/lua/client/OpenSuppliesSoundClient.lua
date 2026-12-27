-- Plays the sounds of events. Each player's game decides by itself whether and from where they are heard.
OpenSuppliesSoundClient = {}

-- A sound from farther away is played at this distance in the same direction, only quieter. The range that a
-- sound's script tells is just a limit: most fade out long before.
local MAX_DISTANCE = 30
-- How loud it still is where it can hardly be heard. Farther away it does not get quieter.
local MIN_VOLUME = 0.4
local FADING_DISTANCE = 1000
local DEFAULT_RANGE = 20

-- 'listeners': who may hear it, or nil for everybody. Online IDs in multiplayer, else local player numbers.
local function isListener(player, number, listeners)
    if not listeners then return true end
    local id = isClient() and player:getOnlineID() or number
    for _, listener in pairs(listeners) do
        if listener == id then return true end
    end
    return false
end

local function getNearestPlayer(x, y, listeners)
    local nearest, nearestDistance
    for i = 0, 3 do
        local player = getSpecificPlayer(i)
        if player and not player:isDead() and not player:hasTrait(CharacterTrait.DEAF)
            and isListener(player, i, listeners) then
            local dx, dy = x - player:getX(), y - player:getY()
            local distance = math.sqrt(dx * dx + dy * dy)
            if not nearest or distance < nearestDistance then nearest, nearestDistance = player, distance end
        end
    end
    return nearest, nearestDistance
end

--- Plays a sound at a place, which does not have to be loaded.
-- @param distance how far it is heard in squares, "all" for everywhere, nil for the sound's own range
-- @param listeners who may hear it, or nil for everybody
-- @param volume 1 by default; above 1 it is louder than the game would play it
function OpenSuppliesSoundClient.play(name, x, y, z, distance, listeners, volume)
    if not GameSounds.isKnownSound(name) then
        print("[OpenSupplies] unknown sound: " .. tostring(name))
        return
    end
    local player, playerDistance = getNearestPlayer(x, y, listeners)
    if not player then
        print("[OpenSupplies] sound " .. name .. ": nobody here may hear it")
        return
    end
    local range = GameSounds.getSound(name):getMaxDistanceOfClips()
    if range <= 0 then range = DEFAULT_RANGE end
    local isHeard = distance == "all" or playerDistance <= (distance or range)
    print("[OpenSupplies] sound " .. name .. (isHeard and " played" or " is too far away") .. ", squares: "
        .. math.floor(playerDistance))
    if not isHeard then return end
    volume = volume or 1
    -- Short sounds are not heard at the usual distance.
    local nearest = math.min(MAX_DISTANCE, range * 0.6)
    if playerDistance > nearest then
        x = player:getX() + (x - player:getX()) * nearest / playerDistance
        y = player:getY() + (y - player:getY()) * nearest / playerDistance
        z = player:getZ()
        volume = volume * math.max(MIN_VOLUME, 1 - (1 - MIN_VOLUME) * (playerDistance - nearest) / FADING_DISTANCE)
    end
    -- Not playSound: in multiplayer that one tells all others to play it as well.
    local emitter = getWorld():getFreeEmitter(x, y, z)
    local sound = emitter:playSoundImpl(name, false, nil)
    if volume ~= 1 then emitter:setVolume(sound, volume) end
end

Events.OnServerCommand.Add(function(module, command, args)
    if module ~= "OpenSupplies" or command ~= "sound" then return end
    OpenSuppliesSoundClient.play(args.sound, args.x, args.y, args.z, args.distance, args.listeners, args.volume)
end)
