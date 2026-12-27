-- Fires that belong to a scene. They are the kind that the game uses for campfires: they give light and warmth,
-- but do not spread and burn nothing. The game never puts them out, so that is done here.
if isClient() then return end

require "OpenSuppliesFlames"
require "OpenSuppliesSquares"

OpenSuppliesFires = {}

local DEFAULT_HOURS = 6

local function getFires()
    local data = ModData.getOrCreate("OpenSupplies")
    data.fires = data.fires or {}
    return data.fires
end

--- Lights a fire. Returns it, or nil if there is no room.
function OpenSuppliesFires.place(spec, scene, position, taken, log)
    local look = spec.look or "large"
    if not OpenSuppliesFlames.isLook(look) then
        log("unknown 'look' of a fire: " .. tostring(look))
        look = "large"
    end
    local squares
    if spec.at then
        squares = OpenSuppliesSquares.findAt(spec.at, scene, 1, taken)
    else
        squares = OpenSuppliesSquares.findFree(position, OpenSuppliesSquares.SEARCH_RADIUS, taken)
    end
    local square = squares[1]
    if not square then return nil end
    local fire = IsoFire.new(getCell(), square)
    fire:getModData()[OpenSuppliesFlames.MARK] = look
    square:AddTileObject(fire)
    fire:transmitCompleteItemToClients()
    OpenSuppliesFlames.show(fire)
    -- Nothing else belongs into the flames.
    taken[OpenSuppliesSquares.getKey(square:getX(), square:getY())] = true
    table.insert(getFires(), {
        x = square:getX(),
        y = square:getY(),
        z = square:getZ(),
        ends = getGameTime():getWorldAgeHours() + (spec.hours or DEFAULT_HOURS),
    })
    return fire
end

local function update()
    local fires = getFires()
    local now = getGameTime():getWorldAgeHours()
    local burning = {}
    for i = #fires, 1, -1 do
        local place = fires[i]
        local square = getSquare(place.x, place.y, place.z)
        if square then
            local fire = OpenSuppliesFlames.find(square)
            if not fire then
                -- Somebody removed it.
                table.remove(fires, i)
            elseif now >= place.ends then
                square:transmitRemoveItemFromSquare(fire)
                table.remove(fires, i)
            else
                OpenSuppliesFlames.show(fire)
                table.insert(burning, { x = place.x, y = place.y, z = place.z })
            end
        end
    end
    if #burning > 0 and isServer() then sendServerCommand("OpenSupplies", "fires", { places = burning }) end
end

Events.EveryOneMinute.Add(update)
