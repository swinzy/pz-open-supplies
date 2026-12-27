-- Decides when an event type is due.
if isClient() then return end

OpenSuppliesTimes = {}

-- isDue is called once in every ten game minutes.
local CHECKS_PER_DAY = 144

--- Returns what is wrong with a 'when', or nil.
function OpenSuppliesTimes.getProblem(when)
    if type(when) ~= "table" then return "'when' must be a table" end
    local kinds = 0
    for _, key in ipairs({ "randomDays", "everyDays" }) do
        local value = when[key]
        if value ~= nil then
            kinds = kinds + 1
            if type(value) ~= "function" and not (type(value) == "number" and value > 0) then
                return "'" .. key .. "' must be a number above 0 or a function"
            end
        end
    end
    if when.once ~= nil then
        kinds = kinds + 1
        if when.once ~= true and type(when.once) ~= "number" then return "'once' must be true or a world day" end
    end
    if kinds ~= 1 then return "'when' needs exactly one of randomDays, everyDays and once" end
    return nil
end

-- A number of days, or nil for "not at present".
local function getDays(value, day)
    if type(value) == "function" then value = value(day) end
    if type(value) ~= "number" or value <= 0 then return nil end
    return value
end

--- True if an event is due now.
-- @param state a saved table of this event type, empty the first time
function OpenSuppliesTimes.isDue(when, state, hours)
    local day = math.floor(hours / 24) + 1
    local isNew = state.seen == nil
    state.seen = true

    if when.once ~= nil then
        -- A mod added to a running world does not make up for what it missed.
        if isNew and type(when.once) == "number" and day > when.once then state.done = true end
        return not state.done and (when.once == true or day >= when.once)
    end

    if when.everyDays ~= nil then
        state.last = state.last or hours
        local days = getDays(when.everyDays, day)
        return days ~= nil and hours - state.last >= days * 24
    end

    local days = getDays(when.randomDays, day)
    return days ~= nil and ZombRandFloat(0, 1) < 1 / (days * CHECKS_PER_DAY)
end

--- Call after an event has really started.
function OpenSuppliesTimes.setStarted(when, state, hours)
    if when.once ~= nil then state.done = true end
    if when.everyDays ~= nil then state.last = hours end
end
