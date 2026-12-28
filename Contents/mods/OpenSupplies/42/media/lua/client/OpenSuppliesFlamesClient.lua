-- In multiplayer, shows the fires of events as they should look.
if not isClient() then return end

require "OpenSuppliesFlames"

-- A fire of the game has no sprite. While somebody sneaks, the game looks at every object between them and each other
-- player, and expects a sprite on all of them: without one it stops in the middle of drawing, so that the wheat, the
-- vehicles and parts of the screen are gone. An empty sprite draws nothing.
local emptySprite

local function addSprite(fire)
    if fire:getSprite() then return end
    if not emptySprite then
        emptySprite = IsoSprite.new()
        emptySprite:setName("")
    end
    fire:setSprite(emptySprite)
end

local function addSpriteOn(square)
    -- Asked for each square that loads, so the quick question comes first.
    local fire = square:getFire() and OpenSuppliesFlames.find(square)
    if fire then addSprite(fire) end
end

-- At once in both cases, because the game may look at the fire in the next frame.
Events.LoadGridsquare.Add(addSpriteOn)
Events.OnObjectAdded.Add(function(object)
    if instanceof(object, "IsoFire") and object:getSquare() then addSpriteOn(object:getSquare()) end
end)

Events.OnServerCommand.Add(function(module, command, args)
    if module ~= "OpenSupplies" or command ~= "fires" then return end
    for _, place in pairs(args.places) do
        local square = getSquare(place.x, place.y, place.z)
        local fire = square and OpenSuppliesFlames.find(square)
        if fire then
            addSprite(fire)
            OpenSuppliesFlames.show(fire)
        end
    end
end)
