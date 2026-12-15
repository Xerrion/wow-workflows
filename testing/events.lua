-------------------------------------------------------------------------------
-- events.lua
-- Event dispatch for frames created through the wow_mock CreateFrame.
-------------------------------------------------------------------------------

local M = require("wow_mock")

local E = {}

-- Snapshot so handlers may create, register or unregister frames safely.
local function snapshot()
    local list = {}
    for i, frame in ipairs(M.frames) do
        list[i] = frame
    end
    return list
end

--- Dispatch `event` to every frame that registered it, with RegisterEvent or
-- RegisterUnitEvent (unit filters are not applied). Calls each OnEvent
-- script as script(frame, event, ...). Returns the number of frames called.
function E.fire(event, ...)
    local count = 0
    for _, frame in ipairs(snapshot()) do
        if frame._events[event] ~= nil then
            local script = frame._scripts.OnEvent
            if script then
                script(frame, event, ...)
                count = count + 1
            end
        end
    end
    return count
end

--- Dispatch a unit event. Frames that used RegisterEvent always receive it;
-- frames that used RegisterUnitEvent receive it only for their units.
-- Calls script(frame, event, unit, ...). Returns the number of frames called.
function E.fireUnit(event, unit, ...)
    local count = 0
    for _, frame in ipairs(snapshot()) do
        local registration = frame._events[event]
        if registration == true or (registration and registration[unit]) then
            local script = frame._scripts.OnEvent
            if script then
                script(frame, event, unit, ...)
                count = count + 1
            end
        end
    end
    return count
end

return E
