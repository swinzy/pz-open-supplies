-- Commands from the admin menu. Every one is checked here, whatever the client shows.
if isClient() then return end

require "OpenSupplies"

local MODULE = "OpenSupplies"

local function isAllowed(player)
    return not isServer() or player:getRole():hasCapability(Capability.CreateStory)
end

local function sendList(player)
    local args = { types = OpenSupplies.getTypes(), pending = OpenSupplies.getPending() }
    if isServer() then
        sendServerCommand(player, MODULE, "list", args)
    else
        -- sendServerCommand does nothing in single player.
        triggerEvent("OnServerCommand", MODULE, "list", args)
    end
end

local commands = {}

function commands.list() end

function commands.start(args)
    local position
    if args.x ~= nil then position = { x = args.x, y = args.y, z = args.z } end
    OpenSupplies.start(args.type, position)
end

function commands.cancel(args)
    OpenSupplies.cancel(args.id)
end

Events.OnClientCommand.Add(function(module, command, player, args)
    if module ~= MODULE or not commands[command] then return end
    if not isAllowed(player) then
        print("[OpenSupplies] " .. command .. " denied for " .. tostring(player:getUsername()))
        return
    end
    commands[command](args or {})
    sendList(player)
end)
