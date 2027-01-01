-- Lets players drag a corpse that lies on the square of a fire of an event. The game refuses that on any square with a
-- fire or smoke, whether the corpse burns or not, and the fires of events burn nobody. It asks in three places, all of
-- them on the client. Only while it asks, our fires are left out; a real fire on the same square still counts.
require "OpenSuppliesFlames"
require "ISUI/ISWorldObjectContextMenu"
require "Vehicles/TimedActions/ISPathFindAction"
require "TimedActions/ISGrabCorpseAction"

-- Calls a function while the fires of events on these squares are not in the game's lists. Something else from the
-- same square stands in for each, so that nothing moves in the list.
local function callWithoutFires(squares, func, ...)
    local hidden = {}
    for _, square in ipairs(squares) do
        local objects = square:getObjects()
        local fire = OpenSuppliesFlames.find(square)
        while fire do
            local index = objects:indexOf(fire)
            -- The ground comes first, so a fire is never there.
            if index < 1 then break end
            objects:set(index, objects:get(0))
            table.insert(hidden, { objects = objects, index = index, fire = fire })
            fire = OpenSuppliesFlames.find(square)
        end
    end
    local isOk, result = pcall(func, ...)
    for _, entry in ipairs(hidden) do entry.objects:set(entry.index, entry.fire) end
    if not isOk then error(result) end
    return result
end

local function hasRealFire(square)
    return callWithoutFires({ square }, function() return square:haveFire() end)
end

-- The menu: the game calls this right after it has made the option, and has greyed it out if there is a fire.
local initHighlight = ISWorldObjectContextMenu.initWorldItemHighlightOption
function ISWorldObjectContextMenu.initWorldItemHighlightOption(option, object, ...)
    local toolTip = option.notAvailable and option.toolTip
    if toolTip and toolTip.description == getText("Tooltip_GrappleCorpseFire") and object:getSquare()
        and not hasRealFire(object:getSquare()) then
        option.notAvailable = false
        toolTip.description = getText("Tooltip_GrappleCorpse")
    end
    return initHighlight(option, object, ...)
end

-- The way to the corpse, after a click in the menu.
local startPath = ISPathFindAction.start
function ISPathFindAction:start(...)
    local corpse = self.goal and self.goal[1] == "GrabCorpse" and self.goal[2]
    local square = corpse and corpse:getSquare()
    if not square then return startPath(self, ...) end
    return callWithoutFires({ square }, startPath, self, ...)
end

-- The key: the game looks for the nearest corpse around the player.
local performGrab = ISGrabCorpseAction.PerformGrabCorpse
function ISGrabCorpseAction.PerformGrabCorpse(...)
    local player = getPlayer()
    local center = player and player:getCurrentSquare()
    if not center then return performGrab(...) end
    local squares = {}
    for dx = -2, 2 do
        for dy = -2, 2 do
            local square = getSquare(center:getX() + dx, center:getY() + dy, center:getZ())
            if square then table.insert(squares, square) end
        end
    end
    return callWithoutFires(squares, performGrab, ...)
end
