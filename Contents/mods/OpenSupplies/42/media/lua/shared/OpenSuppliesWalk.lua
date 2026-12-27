-- Makes zombies walk or stand still. Shared, because each zombie is moved by the server or by one of the clients.
OpenSuppliesWalk = {}

-- Zombies that stand still until something attracts them, those that follow no sounds, and those that were told
-- to walk and are on their way.
local still, soundless, returning = {}, {}, {}

--- Only a zombie with nothing to do walks: never one that chases somebody or follows a sound.
function OpenSuppliesWalk.start(zombie, x, y, z)
    if zombie:isDead() or zombie:getTarget() then return false end
    if not zombie:isCurrentState(ZombieIdleState.instance()) then return false end
    returning[zombie] = true
    zombie:pathToLocation(x, y, z)
    return true
end

--- Replaces the lists of zombies that stand still and of those that follow no sounds.
function OpenSuppliesWalk.setOrders(stillZombies, soundlessZombies)
    local before = returning
    still, soundless, returning = {}, {}, {}
    for _, zombie in ipairs(stillZombies) do
        still[zombie] = true
        returning[zombie] = before[zombie]
    end
    for _, zombie in ipairs(soundlessZombies) do soundless[zombie] = true end
end

-- Called before each zombie decides what to do. The game makes idle zombies walk for two reasons: they wander,
-- after a timer, and they join others. Walking to a sound has another kind of goal.
function OpenSuppliesWalk.update(zombie)
    local isStill, isSoundless = still[zombie], soundless[zombie]
    if not (isStill or isSoundless) or zombie:getTarget() then return end
    local isAboutToWalk = zombie:isMoving() or zombie:getVariableBoolean("bPathfind")
    if isStill and zombie:isCurrentState(ZombieIdleState.instance()) then
        zombie:setStateEventDelayTimer(100)
        if not isAboutToWalk then returning[zombie] = nil end
    end
    if not isAboutToWalk then return end
    local path = zombie:getPathFindBehavior2()
    if isStill and not returning[zombie] and path:isGoalLocation() or isSoundless and path:isGoalSound() then
        zombie:setVariable("bPathfind", false)
        zombie:setVariable("bMoving", false)
        zombie:setPath2(nil)
    end
end

Events.OnZombieUpdate.Add(OpenSuppliesWalk.update)
