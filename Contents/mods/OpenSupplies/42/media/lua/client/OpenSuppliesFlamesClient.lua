-- In multiplayer, shows the fires of events as they should look.
if not isClient() then return end

require "OpenSuppliesFlames"

Events.OnServerCommand.Add(function(module, command, args)
    if module ~= "OpenSupplies" or command ~= "fires" then return end
    for _, place in pairs(args.places) do
        local square = getSquare(place.x, place.y, place.z)
        local fire = square and OpenSuppliesFlames.find(square)
        if fire then OpenSuppliesFlames.show(fire) end
    end
end)
