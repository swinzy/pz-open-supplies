-- In multiplayer, the zombies near a player are moved by that player's game. The server says what they should do.
if not isClient() then return end

require "OpenSuppliesWalk"

local function findZombies(ids)
    local isWanted, found = {}, {}
    for _, id in pairs(ids) do isWanted[id] = true end
    local zombies = getCell():getZombieList()
    for i = 0, zombies:size() - 1 do
        local zombie = zombies:get(i)
        if isWanted[zombie:getOnlineID()] and not zombie:isRemoteZombie() then table.insert(found, zombie) end
    end
    return found
end

Events.OnServerCommand.Add(function(module, command, args)
    if module ~= "OpenSupplies" then return end
    if command == "walk" then
        local zombie = findZombies({ args.zombie })[1]
        if zombie then OpenSuppliesWalk.start(zombie, args.x, args.y, args.z) end
    elseif command == "orders" then
        OpenSuppliesWalk.setOrders(findZombies(args.still), findZombies(args.soundless))
    end
end)
