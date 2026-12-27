-- Geometry of fixed scenes. A scene is described along its own axis, usually a road:
-- 'along' is forward, 'across' is to the right, both in squares from the middle of the scene;
-- 'angle' is where something faces, in degrees clockwise from forward.
-- In the world, y grows to the south, so a direction of 0 is east and 90 is south.
if isClient() then return end

OpenSuppliesLayout = {}

-- Left between two vehicles: the game refuses one that touches another.
local GAP = 0.1
local STEP = 0.05
local MAX_DRIVE = 20

local function rotate(x, y, degrees)
    local angle = math.rad(degrees)
    local cos, sin = math.cos(angle), math.sin(angle)
    return x * cos - y * sin, x * sin + y * cos
end

--- Returns the pose of an 'at' table: a copy with all three values.
function OpenSuppliesLayout.getPose(at)
    return { along = at.along or 0, across = at.across or 0, angle = at.angle or 0 }
end

--- World coordinates and direction of a pose.
function OpenSuppliesLayout.toWorld(pose, origin, direction)
    local x, y = rotate(pose.along, pose.across, direction)
    return origin.x + x, origin.y + y, direction + pose.angle
end

--- The pose of a place on a vehicle: 'at' is seen from the driver, 'along' and 'across' from the vehicle's middle.
function OpenSuppliesLayout.getPoseOn(vehiclePose, at)
    local along, across = rotate(at.along or 0, at.across or 0, vehiclePose.angle)
    return { along = vehiclePose.along + along, across = vehiclePose.across + across, angle = vehiclePose.angle + (at.angle or 0) }
end

-- 'size': { length, width, forward }, the last one how far the middle of the body is before the position.
local function getBox(pose, size, margin)
    local forwardX, forwardY = rotate(1, 0, pose.angle)
    return {
        x = pose.along + forwardX * size.forward,
        y = pose.across + forwardY * size.forward,
        forwardX = forwardX,
        forwardY = forwardY,
        halfLength = size.length / 2 + margin,
        halfWidth = size.width / 2 + margin,
    }
end

-- Half of the box's extent in this direction.
local function getReach(box, x, y)
    return box.halfLength * math.abs(box.forwardX * x + box.forwardY * y)
        + box.halfWidth * math.abs(-box.forwardY * x + box.forwardX * y)
end

local function isApart(a, b, x, y)
    return math.abs((a.x - b.x) * x + (a.y - b.y) * y) > getReach(a, x, y) + getReach(b, x, y)
end

--- True if two vehicles would touch.
function OpenSuppliesLayout.isTouching(poseA, sizeA, poseB, sizeB)
    local a, b = getBox(poseA, sizeA, GAP / 2), getBox(poseB, sizeB, GAP / 2)
    return not (isApart(a, b, a.forwardX, a.forwardY) or isApart(a, b, -a.forwardY, a.forwardX)
        or isApart(a, b, b.forwardX, b.forwardY) or isApart(a, b, -b.forwardY, b.forwardX))
end

--- Moves a vehicle forward until it stands right before the other one. Returns false if it would miss it.
function OpenSuppliesLayout.driveInto(pose, size, otherPose, otherSize)
    local forwardX, forwardY = rotate(1, 0, pose.angle)
    local along, across = pose.along, pose.across
    local function move(distance)
        pose.along, pose.across = along + forwardX * distance, across + forwardY * distance
        return OpenSuppliesLayout.isTouching(pose, size, otherPose, otherSize)
    end
    local distance = 0
    -- It may start too near, or even inside.
    while move(distance) do
        distance = distance - STEP
        if distance < -MAX_DRIVE then break end
    end
    while distance <= MAX_DRIVE do
        if move(distance + STEP) then
            move(distance)
            return true
        end
        distance = distance + STEP
    end
    move(0)
    return false
end

--- The squares under a vehicle, as a list of { x, y }.
-- @param margin optional: how far around it as well
function OpenSuppliesLayout.getSquares(pose, size, origin, direction, margin)
    local x, y, angle = OpenSuppliesLayout.toWorld(pose, origin, direction)
    local box = getBox({ along = x, across = y, angle = angle }, size, margin or 0)
    local squares, seen = {}, {}
    local stepsAlong, stepsAcross = math.ceil(box.halfLength * 4), math.ceil(box.halfWidth * 4)
    for i = 0, stepsAlong do
        for j = 0, stepsAcross do
            local a = box.halfLength * (2 * i / stepsAlong - 1)
            local b = box.halfWidth * (2 * j / stepsAcross - 1)
            local squareX = math.floor(box.x + a * box.forwardX - b * box.forwardY)
            local squareY = math.floor(box.y + a * box.forwardY + b * box.forwardX)
            local key = squareX .. "," .. squareY
            if not seen[key] then
                seen[key] = true
                table.insert(squares, { x = squareX, y = squareY })
            end
        end
    end
    return squares
end

-- Most roads run along the map's axes. On a wide road the lines next to the right one can be as long, so
-- they come last, and must be clearly better.
local DIRECTIONS = { 0, 90, 45, 135, 15, 30, 60, 75, 105, 120, 150, 165 }

--- How the longest straight line through a point runs, where 'isInside(x, y)' says what belongs to the road
-- or field. Returns a table with the direction, the length and width there, and the middle of the width.
function OpenSuppliesLayout.getStraight(x, y, isInside, maxLength)
    local function measure(startX, startY, degrees, limit)
        local dx, dy = rotate(1, 0, degrees)
        local steps = 0
        while steps < limit and isInside(math.floor(startX + dx * (steps + 1)), math.floor(startY + dy * (steps + 1))) do
            steps = steps + 1
        end
        return steps
    end
    if not isInside(math.floor(x), math.floor(y)) then return nil end
    local best
    local half = math.ceil(maxLength / 2)
    for _, degrees in ipairs(DIRECTIONS) do
        local width1 = measure(x, y, degrees - 90, half)
        local width2 = measure(x, y, degrees + 90, half)
        -- From the middle of the road, or else a line along its edge would seem short.
        local shiftX, shiftY = rotate(1, 0, degrees + 90)
        local shift = (width2 - width1) / 2
        local middleX, middleY = x + shiftX * shift, y + shiftY * shift
        local length = 1 + measure(middleX, middleY, degrees, half) + measure(middleX, middleY, degrees + 180, half)
        local width = 1 + width1 + width2
        -- Of two equally long ones, the line with less beside it runs along the road and not across it.
        if not best or length > best.length or (length == best.length and width < best.width - 2) then
            best = { x = middleX, y = middleY, direction = degrees, length = length, width = width }
        end
    end
    return best
end
