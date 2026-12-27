-- Admin menu in the world's context menu. The server checks every command again.
local MODULE = "OpenSupplies"

-- The last list from the server. It is asked for again each time the menu opens.
local list = { types = {}, pending = {} }

local function isAllowed(player)
    if not isClient() then return isDebugEnabled() end
    local role = player:getRole()
    return role ~= nil and role:hasCapability(Capability.CreateStory)
end

local function send(player, command, args)
    sendClientCommand(player, MODULE, command, args)
end

local function addSubMenu(context, text)
    local option = context:addOption(text)
    local subMenu = ISContextMenu:getNew(context)
    context:addSubMenu(option, subMenu)
    return subMenu
end

local function fillMenu(playerIndex, context, worldObjects, test)
    if test then return end
    local player = getSpecificPlayer(playerIndex)
    if not player or not isAllowed(player) then return end

    local square = worldObjects[1] and worldObjects[1]:getSquare()
    local menu = addSubMenu(context, "OpenSupplies")
    for _, eventType in ipairs(list.types) do
        local typeMenu = addSubMenu(menu, eventType)
        typeMenu:addOption(getText("ContextMenu_OpenSupplies_Start"), player, send, "start", { type = eventType })
        if square then
            typeMenu:addOption(getText("ContextMenu_OpenSupplies_StartHere"), player, send, "start",
                { type = eventType, x = square:getX(), y = square:getY(), z = square:getZ() })
        end
    end
    for _, event in ipairs(list.pending) do
        local text = getText("ContextMenu_OpenSupplies_Cancel", event.type, tostring(event.x), tostring(event.y))
        menu:addOption(text, player, send, "cancel", { id = event.id })
    end
    if #list.types == 0 then
        menu:addOption(getText("ContextMenu_OpenSupplies_Empty")).notAvailable = true
    end
    send(player, "list", {})
end

Events.OnServerCommand.Add(function(module, command, args)
    if module == MODULE and command == "list" then
        list = { types = args.types or {}, pending = args.pending or {} }
    end
end)

Events.OnCreatePlayer.Add(function(_, player)
    if isAllowed(player) then send(player, "list", {}) end
end)

Events.OnFillWorldObjectContextMenu.Add(fillMenu)
