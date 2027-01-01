-- With two real clients: a corpse on the square of a fire of an event can be dragged, a real fire still prevents it.
-- Run it with: pz-dev test tests/client/corpses.lua --container
local X, Y = 10690, 9366 -- open ground
-- The fire belongs to the car and stands a square nearer to the viewer, where a corpse of the event lies.
local FIRE_X, FIRE_Y = X + 6, Y + 4

local function getFireSquare() return getCell():getGridSquare(FIRE_X, FIRE_Y, 0) end

local function findCorpse()
	local square = getFireSquare()
	local bodies = square and square:getStaticMovingObjects()
	for i = 0, bodies and bodies:size() - 1 or -1 do
		if instanceof(bodies:get(i), "IsoDeadBody") then return bodies:get(i) end
	end
end

local function findFire()
	local square = getFireSquare()
	return square and OpenSuppliesFlames.find(square)
end

local function countFires()
	local objects, count = getFireSquare():getObjects(), 0
	for i = 0, objects:size() - 1 do
		if instanceof(objects:get(i), "IsoFire") then count = count + 1 end
	end
	return count
end

local function moveTo(x, y)
	local player = getPlayer()
	player:setX(x) player:setY(y) player:setZ(0)
	player:setLastX(x) player:setLastY(y) player:setLastZ(0)
end

local function findOther()
	local players = getOnlinePlayers()
	for i = 0, players:size() - 1 do
		if players:get(i) ~= getPlayer() then return players:get(i) end
	end
end

-- The options of the menu that grab a corpse, also in its submenus.
local function findOptions(menu, found)
	for _, option in ipairs(menu.options) do
		if option.param1 == ISWorldObjectContextMenu.onGrabCorpseItem then table.insert(found, option) end
		if option.subOption then findOptions(menu:getSubMenu(option.subOption), found) end
	end
	return found
end

local function openMenu()
	local corpse = findCorpse()
	local objects = { getFireSquare():getObjects():get(0) }
	local menu = ISWorldObjectContextMenu.createMenu(0, objects, 400, 300, false)
	if not menu then return nil end
	for _, option in ipairs(findOptions(menu, {})) do
		if option.param3 == corpse or option.param4 == corpse then return option, menu end
	end
	return nil, menu
end

local function isDragging()
	if getPlayer():isDead() then error("the player died") end
	return getPlayer():isDraggingCorpse()
end

-- Nothing about the fire may change.
local function checkFire(t, expected)
	local fire = findFire()
	t.ok(fire, "the fire is gone")
	t.equal(countFires(), expected or 1, "number of fires")
	t.ok(getFireSquare():haveFire(), "the game does not see the fire any more")
	t.ok(getFireSquare():getObjects():indexOf(fire) > 0, "the fire lost its place in the list")
end

-- A zombie that does nothing, on the square of the fire or beside it.
local function addVictim(dx, dy)
	local zombie = addZombiesInOutfit(FIRE_X + dx, FIRE_Y + dy, 0, 1, "Tourist", 50):get(0)
	zombie:getModData().isVictim = true
	zombie:setUseless(true)
	zombie:setX(FIRE_X + dx + 0.5) zombie:setY(FIRE_Y + dy + 0.5)
end

-- On the client of the nearest player, for the whole test. That client decides about a zombie: if only the server
-- kills it, it is alive again a moment later.
local function killVictims()
	local seen = {}
	Events.OnTick.Add(function()
		local zombies = getCell():getZombieList()
		for i = zombies:size() - 1, 0, -1 do
			local zombie = zombies:get(i)
			if not zombie:isDead() and not zombie:isReanimatedForGrappleOnly()
				and math.abs(zombie:getX() - FIRE_X - 0.5) < 2 and math.abs(zombie:getY() - FIRE_Y - 0.5) < 2 then
				seen[zombie] = seen[zombie] or getTimestampMs()
				if getTimestampMs() - seen[zombie] > 700 then
					seen[zombie] = nil
					zombie:Kill(getPlayer())
				end
			end
		end
	end)
end

-- On the server, for the whole test: nobody is bitten on the way. A corpse that is dragged is a zombie too.
local function keepZombiesAway()
	Events.OnTick.Add(function()
		local zombies = getCell():getZombieList()
		for i = zombies:size() - 1, 0, -1 do
			local zombie = zombies:get(i)
			if not zombie:isDead() and not zombie:isReanimatedForGrappleOnly() and not zombie:getModData().isVictim then
				zombie:removeFromWorld()
				zombie:removeFromSquare()
			end
		end
	end)
end

local function grabFromMenu(t)
	local option, menu = openMenu()
	t.ok(menu, "no menu")
	t.ok(option, "no option for the corpse")
	t.ok(not option.notAvailable, "the option is greyed out")
	checkFire(t)
	option.onSelect(option.target, option.param1, option.param2, option.param3, option.param4, option.param5)
	menu:hideAndChildren()
end

-- Says what the player was doing if the drag does not begin.
local function waitForDrag(t)
	if isDragging() then return true end
	t.data.chosen = t.data.chosen or getTimestampMs()
	if getTimestampMs() - t.data.chosen < 20000 then return false end
	local names = {}
	for _, action in ipairs(ISTimedActionQueue.getTimedActionQueue(getPlayer()).queue) do table.insert(names, tostring(action.Type)) end
	local player, corpse = getPlayer(), findCorpse()
	error("no drag, actions: [" .. table.concat(names, ", ") .. "], player at " .. player:getX() .. "," .. player:getY()
		.. ", grappling " .. tostring(player:isGrappling()) .. ", corpse there " .. tostring(corpse ~= nil))
end

local function goThere() moveTo(FIRE_X + 0.5, FIRE_Y + 2.5) end
local function isReady() return getPlayer() and findFire() and findCorpse() end
local function drop(name)
	return { on = "client1", name = name, run = function() moveTo(FIRE_X + 5.5, FIRE_Y + 5.5) getPlayer():setDoGrappleLetGo() end,
		wait = function() return not isDragging() end }
end
-- Takes away what fell on other squares, or else the key could find that one.
local function clearAround()
	for x = FIRE_X - 3, FIRE_X + 3 do
		for y = FIRE_Y - 3, FIRE_Y + 3 do
			local square = getCell():getGridSquare(x, y, 0)
			local bodies = square:getStaticMovingObjects()
			for i = bodies:size() - 1, 0, -1 do
				if instanceof(bodies:get(i), "IsoDeadBody") then square:removeCorpse(bodies:get(i), false) end
			end
		end
	end
	local zombies = getCell():getZombieList()
	for i = zombies:size() - 1, 0, -1 do
		local zombie = zombies:get(i)
		if zombie:getModData().isVictim then zombie:removeFromWorld() zombie:removeFromSquare() end
	end
end

-- A body may fall on the next square. Then another zombie comes and dies a square farther to one side.
local STARTS = { { 0, 0 }, { 0, -1 }, { -1, 0 }, { 0, 1 }, { 1, 0 } }
local function addUntilOneLiesThere(t)
	if findCorpse() then return true end
	local now = getTimestampMs()
	if not t.data.time or now - t.data.time > 8000 then
		clearAround()
		t.data.time, t.data.attempts = now, (t.data.attempts or 0) + 1
		local start = STARTS[(t.data.attempts - 1) % #STARTS + 1]
		addVictim(start[1], start[2])
	end
	return false
end

local function addCorpse()
	clearAround()
	RandomizedWorldBase.createRandomDeadBody(getFireSquare(), nil, false, 5, 0, "Tourist", 50)
end

return {
	clients = 2,
	mods = { "../../Contents/mods/OpenSupplies" },
	steps = {
		{ on = "server", name = "keep zombies away", run = keepZombiesAway },
		{ on = "client1", name = "client1 goes there", run = goThere, wait = function() return getFireSquare() end },
		{ on = "client2", name = "client2 goes there", run = function() moveTo(FIRE_X - 2.5, FIRE_Y + 4.5) end,
			wait = function() return getFireSquare() end },
		{ on = "server", name = "start the event", timeout = 60,
			run = function()
				OpenSupplies.register("Check.Corpse", {
					where = { x = X, y = Y, z = 0, direction = 0 },
					what = {
						vehicles = { { id = "car", script = "Base.CarNormal", at = {} } },
						corpses = { { outfit = "Tourist", at = { along = 6, across = 4 } } },
						fires = { { look = "small", hours = 24, on = "car", at = { along = 5, across = 3, up = 0.5 } } },
					},
				})
				OpenSupplies.start("Check.Corpse")
			end,
			wait = function() return getFireSquare() and findFire() and findCorpse() end },
		{ on = "client1", name = "client1 sees corpse and fire", wait = isReady, check = checkFire },

		{ on = "client1", name = "drag the event's corpse from the menu", timeout = 40, run = grabFromMenu, wait = waitForDrag,
			check = function(t) checkFire(t) end },
		{ on = "client2", name = "client2 sees it", wait = function() return findOther() and findOther():isDraggingCorpse() end,
			check = function(t) checkFire(t) end },
		drop("drop it"),

		{ on = "client1", name = "be near", run = function() goThere() killVictims() end },
		{ on = "server", name = "a zombie dies there", timeout = 90, wait = addUntilOneLiesThere },
		{ on = "client1", name = "client1 sees it", wait = isReady },
		-- The key looks no farther than the next square. On its own, the game finds nothing there because of the fire.
		{ on = "client1", name = "stand beside it", run = function() moveTo(FIRE_X + 0.5, FIRE_Y + 1.5) end,
			wait = function() return getPlayer():getCurrentSquare() == getCell():getGridSquare(FIRE_X, FIRE_Y + 1, 0) end,
			check = function(t) t.ok(not getPlayer():findClosestCorpseOnGroundToPickup(), "the game finds it anyway") end },
		{ on = "client1", name = "hold E", action = "keys", keys = "down:e wait:1.5 up:e" },
		{ on = "client1", name = "dragging after the key", timeout = 20, wait = isDragging, check = function(t) checkFire(t) end },
		{ on = "client2", name = "client2 sees that too", wait = function() return findOther() and findOther():isDraggingCorpse() end },
		drop("drop it again"),

		{ on = "server", name = "another corpse", run = addCorpse },
		{ on = "client1", name = "client1 leaves", action = "stop" },
		{ on = "client1", name = "client1 comes back", action = "start", timeout = 300 },
		{ on = "client1", name = "near the fire again", timeout = 60, run = goThere, wait = isReady },
		-- This step fails now and then: after joining again beside another player, the game sometimes drops the action, for
		-- any corpse and without any mod (seen in 42.23.0). Run the test again then.
		{ on = "client1", name = "drag after joining again", timeout = 40, run = grabFromMenu, wait = waitForDrag },
		drop("drop that one"),

		{ on = "server", name = "a third corpse", run = addCorpse },
		{ on = "client2", name = "client2 walks far away", timeout = 60, run = function() moveTo(X + 400, Y) end,
			wait = function() return not getFireSquare() end },
		{ on = "client1", name = "client1 walks far away", timeout = 60, run = function() moveTo(X + 400, Y) end,
			wait = function() return not getFireSquare() and getPlayer():getCurrentSquare() end },
		{ on = "server", name = "the server has saved and unloaded the fire", timeout = 90, wait = function() return not getFireSquare() end },
		{ on = "client1", name = "return to the area", timeout = 60, run = goThere, wait = isReady },
		{ on = "client1", name = "drag after returning", timeout = 40, run = grabFromMenu, wait = waitForDrag },
		drop("drop the last one"),

		{ on = "server", name = "a corpse in a real fire", run = addCorpse },
		{ on = "server", name = "light a real fire on the same square", run = function()
			local fire = IsoFire.new(getCell(), getFireSquare(), true, 100, 3000)
			getFireSquare():AddTileObject(fire)
			fire:transmitCompleteItemToClients()
		end },
		{ on = "client1", name = "a real fire still prevents it", timeout = 30, run = goThere,
			wait = function() return isReady() and countFires() == 2 end,
			check = function(t)
				local option, menu = openMenu()
				t.ok(option, "no option for the corpse")
				t.ok(option.notAvailable, "the option is not greyed out")
				t.equal(option.toolTip.description, getText("Tooltip_GrappleCorpseFire"))
				menu:hideAndChildren()
				moveTo(FIRE_X + 0.5, FIRE_Y + 1.5)
				ISGrabCorpseAction.PerformGrabCorpse()
				checkFire(t, 2)
			end },
		{ on = "client1", name = "nor with the key", timeout = 6, run = function(t) t.data.start = getTimestampMs() end,
			wait = function(t) return isDragging() or getTimestampMs() - t.data.start > 4000 end,
			check = function(t) t.ok(not isDragging(), "dragging out of a real fire") end },
	},
}
