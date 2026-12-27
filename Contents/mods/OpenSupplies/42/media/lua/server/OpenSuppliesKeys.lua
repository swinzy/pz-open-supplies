-- The keys that the game itself makes for new vehicles, where they must not exist.
if isClient() then return end

OpenSuppliesKeys = {}

--- Removes a key from a container or a key ring in it. Returns the key and what it was in, or nil.
function OpenSuppliesKeys.removeFrom(container, keyId)
    local key = container:haveThisKeyId(keyId)
    if not key then return nil end
    local holder = key:getContainer() or container
    holder:Remove(key)
    return key, holder
end

-- Keys that the game gave to some zombie and that fit nothing any more, by ID. Not saved, because the
-- zombie does not keep its key either when its area unloads.
local uselessKeys = {}

--- The zombie that has this key will lose it when it dies: until then nobody can tell which one it is.
function OpenSuppliesKeys.removeAtDeath(keyId)
    uselessKeys[keyId] = true
end

local function removeUselessKeys(zombie)
    local found = {}
    for keyId in pairs(uselessKeys) do
        if OpenSuppliesKeys.removeFrom(zombie:getInventory(), keyId) then table.insert(found, keyId) end
    end
    for _, keyId in ipairs(found) do uselessKeys[keyId] = nil end
end

Events.OnZombieDead.Add(removeUselessKeys)
