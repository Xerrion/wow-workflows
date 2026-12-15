-------------------------------------------------------------------------------
-- wow_mock.lua
-- Shared lightweight WoW API mock for busted unit tests.
--
-- Usage (in a spec, before loading any addon file):
--   local M = require("wow_mock")
--   M.install()   -- sets globals and installs the secret-value wrappers
--   M.reset()     -- per-test state reset (frames, time, timers, units, ...)
-------------------------------------------------------------------------------

local S = require("secrets")

local M = {}

-------------------------------------------------------------------------------
-- State
-- Containers are cleared in place by M.reset(), so references held by specs
-- (for example `local sent = M.sentMessages`) stay valid.
-------------------------------------------------------------------------------

M.frames = {}       -- every frame created through CreateFrame, in creation order
M.sentMessages = {} -- SendChatMessage / C_ChatInfo.* records

local now = 0
local inCombat = false
local units = {}
local spells = {}
local auras = {} -- auras[unit][filter] = list
local timers = {}
local timerSeq = 0
local combatLogEvent = { n = 0 }
local locale = "enUS"

local DEFAULT_PLAYER = { guid = "Player-0000-00000001", name = "TestPlayer" }

local function clear(t)
    for k in pairs(t) do
        t[k] = nil
    end
end

-------------------------------------------------------------------------------
-- Helpers for specs
-------------------------------------------------------------------------------

function M.SetTime(t)
    now = t
end

function M.SetInCombat(flag)
    inCombat = flag and true or false
end

--- Define or remove a unit token. info = { guid =, name =, realm = } or nil.
function M.SetUnit(token, info)
    units[token] = info
end

--- Define a spell. info = { name =, icon =, castTime =, minRange =, maxRange = }.
function M.SetSpell(spellID, info)
    spells[spellID] = info
end

--- Configure what C_UnitAuras.GetUnitAuras(unit, filter) returns.
-- `list` may be a plain array of aura tables or a secret sentinel.
function M.SetUnitAuras(unit, filter, list)
    auras[unit] = auras[unit] or {}
    auras[unit][filter or ""] = list
end

--- Configure what CombatLogGetCurrentEventInfo() returns.
function M.SetCombatLogEventInfo(...)
    clear(combatLogEvent)
    combatLogEvent.n = select("#", ...)
    for i = 1, combatLogEvent.n do
        combatLogEvent[i] = (select(i, ...))
    end
end

function M.SetLocale(value)
    locale = value
end

--- Number of scheduled, not yet fired or cancelled timers.
function M.GetPendingTimerCount()
    local count = 0
    for _, timer in ipairs(timers) do
        if not timer.cancelled then
            count = count + 1
        end
    end
    return count
end

local function popDueTimer(limit)
    local best, bestIndex
    for i, timer in ipairs(timers) do
        if not timer.cancelled and timer.due <= limit then
            if not best or timer.due < best.due or (timer.due == best.due and timer.seq < best.seq) then
                best, bestIndex = timer, i
            end
        end
    end
    if bestIndex then
        table.remove(timers, bestIndex)
    end
    return best
end

local function schedule(timer)
    timerSeq = timerSeq + 1
    timer.seq = timerSeq
    timers[#timers + 1] = timer
end

--- Advance the clock by dt seconds, firing due timers in due-time order.
-- GetTime() returns each timer's due time while its callback runs.
function M.AdvanceTime(dt)
    local target = now + (dt or 0)
    while true do
        local timer = popDueTimer(target)
        if not timer then
            break
        end
        now = timer.due
        if timer.handle then
            timer.callback(timer.handle)
        else
            timer.callback()
        end
        if timer.ticker and not timer.cancelled then
            timer.remaining = timer.remaining and (timer.remaining - 1)
            if timer.remaining == nil or timer.remaining > 0 then
                timer.due = timer.due + timer.interval
                schedule(timer)
            end
        end
    end
    now = target
end

-------------------------------------------------------------------------------
-- Frames
-------------------------------------------------------------------------------

local Frame = {}
Frame.__index = Frame

function Frame:RegisterEvent(event)
    self._events[event] = true
    return true
end

--- Records the unit filter; events.fireUnit honours it.
function Frame:RegisterUnitEvent(event, ...)
    local filter = {}
    for i = 1, select("#", ...) do
        local unit = select(i, ...)
        if unit then
            filter[unit] = true
        end
    end
    self._events[event] = filter
    return true
end

function Frame:UnregisterEvent(event)
    self._events[event] = nil
end

function Frame:UnregisterAllEvents()
    clear(self._events)
end

function Frame:IsEventRegistered(event)
    return self._events[event] ~= nil
end

function Frame:SetScript(name, fn)
    self._scripts[name] = fn
end

function Frame:GetScript(name)
    return self._scripts[name]
end

function Frame:HookScript(name, fn)
    local prev = self._scripts[name]
    if prev then
        self._scripts[name] = function(...)
            prev(...)
            fn(...)
        end
    else
        self._scripts[name] = fn
    end
end

function Frame:GetName()
    return self._name
end

function Frame:GetObjectType()
    return self._type
end

function Frame:GetParent()
    return self._parent
end

function Frame:SetParent(parent)
    self._parent = parent
end

function Frame:Show()
    self._shown = true
end

function Frame:Hide()
    self._shown = false
end

function Frame:SetShown(shown)
    self._shown = shown and true or false
end

function Frame:IsShown()
    return self._shown
end

function Frame:SetPoint(point, relativeTo, relativePoint, x, y)
    self._points[#self._points + 1] = {
        point = point, relativeTo = relativeTo, relativePoint = relativePoint, x = x, y = y,
    }
end

function Frame:ClearAllPoints()
    clear(self._points)
end

function Frame:SetSize(w, h)
    self._width, self._height = w, h
end

function Frame:SetWidth(w)
    self._width = w
end

function Frame:SetHeight(h)
    self._height = h
end

function Frame:GetWidth()
    return self._width
end

function Frame:GetHeight()
    return self._height
end

function Frame:GetSize()
    return self._width, self._height
end

function Frame:SetAlpha(a)
    self._alpha = a
end

function Frame:GetAlpha()
    return self._alpha
end

local function CreateFrame(frameType, name, parent, template)
    local frame = setmetatable({
        _type = frameType or "Frame",
        _name = name,
        _parent = parent,
        _template = template,
        _events = {},
        _scripts = {},
        _points = {},
        _shown = true,
        _width = 0,
        _height = 0,
        _alpha = 1,
    }, Frame)
    M.frames[#M.frames + 1] = frame
    if name then
        _G[name] = frame
    end
    return frame
end

-------------------------------------------------------------------------------
-- Global API
-------------------------------------------------------------------------------

local function GetTime()
    return now
end

local function InCombatLockdown()
    return inCombat
end

local function UnitGUID(token)
    local unit = units[token]
    return unit and unit.guid
end

local function UnitName(token)
    local unit = units[token]
    if not unit then
        return nil
    end
    return unit.name, unit.realm
end

local function UnitExists(token)
    return units[token] ~= nil
end

local function UnitIsUnit(a, b)
    local ua, ub = units[a], units[b]
    return ua ~= nil and ub ~= nil and ua.guid == ub.guid
end

local function UnitAffectingCombat(token)
    return token == "player" and inCombat
end

local function GetSpellName(spellID)
    local spell = spells[spellID]
    return spell and spell.name
end

local function GetSpellInfoTable(spellID)
    local spell = spells[spellID]
    if not spell then
        return nil
    end
    return {
        name = spell.name,
        spellID = spellID,
        iconID = spell.icon,
        originalIconID = spell.icon,
        castTime = spell.castTime or 0,
        minRange = spell.minRange or 0,
        maxRange = spell.maxRange or 0,
    }
end

-- Classic-style multi-return GetSpellInfo.
local function GetSpellInfo(spellID)
    local info = GetSpellInfoTable(spellID)
    if not info then
        return nil
    end
    return info.name, nil, info.iconID, info.castTime, info.minRange, info.maxRange, info.spellID,
        info.originalIconID
end

local function GetUnitAuras(unit, filter)
    local byFilter = auras[unit]
    local list = byFilter and byFilter[filter or ""]
    if list == nil then
        return {}
    end
    if S.is(list) then
        return list
    end
    local copy = {}
    for i = 1, #list do
        copy[i] = list[i]
    end
    return copy
end

local function GetAuraDataByAuraInstanceID(unit, auraInstanceID)
    local byFilter = auras[unit]
    if not byFilter then
        return nil
    end
    for _, list in pairs(byFilter) do
        if not S.is(list) then
            for i = 1, #list do
                local aura = list[i]
                if not S.is(aura) and aura.auraInstanceID == auraInstanceID then
                    return aura
                end
            end
        end
    end
    return nil
end

local function SendChatMessage(msg, chatType, languageID, target)
    M.sentMessages[#M.sentMessages + 1] = {
        api = "SendChatMessage", msg = msg, chatType = chatType, language = languageID, target = target,
    }
end

local function SendAddonMessage(prefix, msg, chatType, target)
    M.sentMessages[#M.sentMessages + 1] = {
        api = "SendAddonMessage", prefix = prefix, msg = msg, chatType = chatType, target = target,
    }
    return true
end

local registeredPrefixes = {}

local function newTimerHandle(timer)
    local handle = {}
    function handle:Cancel()
        timer.cancelled = true
    end

    function handle:IsCancelled()
        return timer.cancelled == true
    end

    timer.handle = handle
    return handle
end

local C_Timer = {
    After = function(delay, callback)
        schedule({ due = now + delay, callback = callback })
    end,
    NewTimer = function(delay, callback)
        local timer = { due = now + delay, callback = callback }
        schedule(timer)
        return newTimerHandle(timer)
    end,
    NewTicker = function(interval, callback, iterations)
        local timer = {
            due = now + interval,
            interval = interval,
            callback = callback,
            ticker = true,
            remaining = iterations,
        }
        schedule(timer)
        return newTimerHandle(timer)
    end,
}

local function wipe(t)
    clear(t)
    return t
end

local function strsplit(delimiter, str, pieces)
    local result = {}
    local start = 1
    while true do
        if pieces and #result == pieces - 1 then
            result[#result + 1] = str:sub(start)
            break
        end
        local i, j = str:find(delimiter, start, true)
        if not i then
            result[#result + 1] = str:sub(start)
            break
        end
        result[#result + 1] = str:sub(start, i - 1)
        start = j + 1
    end
    return unpack(result)
end

local function strtrim(str)
    return (str:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- name -> value; built on install so table.insert etc. are the wrapped ones.
local function buildGlobals()
    return {
        GetTime = GetTime,
        InCombatLockdown = InCombatLockdown,
        CreateFrame = CreateFrame,
        UnitGUID = UnitGUID,
        UnitName = UnitName,
        UnitExists = UnitExists,
        UnitIsUnit = UnitIsUnit,
        UnitAffectingCombat = UnitAffectingCombat,
        GetSpellInfo = GetSpellInfo,
        C_Spell = {
            GetSpellName = GetSpellName,
            GetSpellInfo = GetSpellInfoTable,
        },
        C_UnitAuras = {
            GetUnitAuras = GetUnitAuras,
            GetAuraDataByAuraInstanceID = GetAuraDataByAuraInstanceID,
        },
        C_Timer = C_Timer,
        SendChatMessage = SendChatMessage,
        C_ChatInfo = {
            SendChatMessage = SendChatMessage,
            SendAddonMessage = SendAddonMessage,
            RegisterAddonMessagePrefix = function(prefix)
                registeredPrefixes[prefix] = true
                return true
            end,
            IsAddonMessagePrefixRegistered = function(prefix)
                return registeredPrefixes[prefix] == true
            end,
        },
        CombatLogGetCurrentEventInfo = function()
            return unpack(combatLogEvent, 1, combatLogEvent.n)
        end,
        GetLocale = function()
            return locale
        end,
        wipe = wipe,
        tinsert = table.insert,
        tremove = table.remove,
        strsplit = strsplit,
        strtrim = strtrim,
        format = string.format,
    }
end

-------------------------------------------------------------------------------
-- Install / uninstall / reset
-------------------------------------------------------------------------------

local NIL = {}
local saved -- name -> previous global value (NIL for absent)

--- Install the secret wrappers, then the mock globals. Idempotent.
-- Must run before addon files load.
function M.install()
    S.install()
    -- Re-install if something (for example busted insulation) restored _G.
    if saved and _G.CreateFrame == CreateFrame then
        return
    end
    saved = {}
    for name, value in pairs(buildGlobals()) do
        local prev = _G[name]
        if prev == nil then
            prev = NIL
        end
        saved[name] = prev
        _G[name] = value
    end
    M.reset()
end

--- Restore the globals replaced by M.install() and the secret wrappers.
-- Named frames stay in _G until M.reset().
function M.uninstall()
    if saved then
        for name, prev in pairs(saved) do
            if prev == NIL then
                _G[name] = nil
            else
                _G[name] = prev
            end
        end
        saved = nil
    end
    S.uninstall()
end

--- Clear frames, clock, timers, combat state, units, spells, auras, chat log.
-- Re-seeds the "player" unit (guid "Player-0000-00000001", name "TestPlayer").
function M.reset()
    for _, frame in ipairs(M.frames) do
        if frame._name and _G[frame._name] == frame then
            _G[frame._name] = nil
        end
    end
    clear(M.frames)
    clear(M.sentMessages)
    now = 0
    inCombat = false
    clear(units)
    clear(spells)
    clear(auras)
    clear(timers)
    timerSeq = 0
    clear(combatLogEvent)
    combatLogEvent.n = 0
    clear(registeredPrefixes)
    locale = "enUS"
    units.player = { guid = DEFAULT_PLAYER.guid, name = DEFAULT_PLAYER.name }
end

return M
