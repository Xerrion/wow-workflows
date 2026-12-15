-------------------------------------------------------------------------------
-- secrets.lua
-- Stub for Retail 12.0 "secret values" in busted unit tests.
--
-- Stock Lua 5.1 / LuaJIT library functions (ipairs, pairs, next, rawget,
-- unpack, table.*) use raw access, so a metatable alone can never make them
-- fail. S.install() therefore replaces those globals with wrappers that raise
-- the same error the game raises:
--
--   bad argument #1 to 'ipairs' (table expected, got secret)
--
-- Call S.install() (or wow_mock.install()) BEFORE loading addon files, so
-- that addon upvalues such as `local ipairs = ipairs` capture the wrappers.
-------------------------------------------------------------------------------

local S = {}

local newproxy = newproxy
local setmetatable = setmetatable
local error = error
local select = select

-------------------------------------------------------------------------------
-- Shared state
-- Kept in the Lua registry so that every copy of this module (for example
-- after busted insulation reloads it) shares one sentinel registry and one
-- set of saved originals.
-------------------------------------------------------------------------------

local REGISTRY_KEY = "wow-workflows.testing.secrets"
local luaRegistry = debug.getregistry()
local state = luaRegistry[REGISTRY_KEY]

if not state then
    state = {
        -- sentinel -> { value = <underlying value> }; weak keys
        sentinels = setmetatable({}, { __mode = "k" }),
        originals = nil, -- name -> original function, captured on first install
        wrappers = nil,  -- name -> wrapper function
    }
    luaRegistry[REGISTRY_KEY] = state
end

local sentinels = state.sentinels

local function isSecret(x)
    return sentinels[x] ~= nil
end

-------------------------------------------------------------------------------
-- Sentinel construction
-- Sentinels are userdata (newproxy) so that `#s` reaches __len on Lua 5.1;
-- tables ignore __len there. The `type` wrapper reports the underlying type
-- ("table" when S.new() gets a table or no value).
-------------------------------------------------------------------------------

-- Level 3 reports the position of the code that touched the secret
-- (1 = secretError, 2 = the metamethod).
local function secretError(what)
    error("attempt to " .. what .. " a secret value", 3)
end

local mt
local proto

if newproxy then
    proto = newproxy(true)
    mt = getmetatable(proto)
else
    mt = {}
end

mt.__index = function() secretError("index") end
mt.__newindex = function() secretError("index") end
mt.__len = function() secretError("get length of") end
mt.__eq = function() secretError("compare") end
mt.__lt = function() secretError("compare") end
mt.__le = function() secretError("compare") end
mt.__concat = function() secretError("concatenate") end
mt.__call = function() secretError("call") end
mt.__unm = function() secretError("perform arithmetic on") end
mt.__add = function() secretError("perform arithmetic on") end
mt.__sub = function() secretError("perform arithmetic on") end
mt.__mul = function() secretError("perform arithmetic on") end
mt.__div = function() secretError("perform arithmetic on") end
mt.__mod = function() secretError("perform arithmetic on") end
mt.__pow = function() secretError("perform arithmetic on") end
mt.__tostring = function() return "<secret>" end
mt.__metatable = "secret"

--- Create a secret sentinel.
-- @param value optional underlying value; drives what type() reports.
function S.new(value)
    local s
    if proto then
        s = newproxy(proto)
    else
        s = setmetatable({}, mt)
    end
    sentinels[s] = { value = value }
    return s
end

--- True when x is a secret sentinel.
function S.is(x)
    return sentinels[x] ~= nil
end

--- Return the underlying value of a sentinel (test-side inspection only).
function S.reveal(s)
    local entry = sentinels[s]
    if not entry then
        error("bad argument #1 to 'reveal' (secret expected, got " .. type(s) .. ")", 2)
    end
    return entry.value
end

-------------------------------------------------------------------------------
-- Global wrappers
-------------------------------------------------------------------------------

local function argError(fname, n, expected)
    error("bad argument #" .. n .. " to '" .. fname .. "' (" .. expected .. " expected, got secret)", 3)
end

-- Wrapper that rejects a secret first argument.
local function guardFirst(fname, orig, expected)
    return function(...)
        if isSecret((...)) then
            argError(fname, 1, expected)
        end
        return orig(...)
    end
end

-- Target paths: { container, key, display name, expected type }.
-- `container` is nil for _G and "table" for the table library.
local TARGETS = {
    { nil,     "ipairs",   "ipairs",   "table" },
    { nil,     "pairs",    "pairs",    "table" },
    { nil,     "next",     "next",     "table" },
    { nil,     "unpack",   "unpack",   "table" },
    { nil,     "rawget",   "rawget",   "table" },
    { nil,     "rawset",   "rawset",   "table" },
    { nil,     "rawlen",   "rawlen",   "table" },
    { nil,     "select",   "select",   "number" },
    { "table", "insert",   "insert",   "table" },
    { "table", "remove",   "remove",   "table" },
    { "table", "concat",   "concat",   "table" },
    { "table", "sort",     "sort",     "table" },
    { "table", "unpack",   "unpack",   "table" },
    { "table", "getn",     "getn",     "table" },
    { "table", "maxn",     "maxn",     "table" },
    { "table", "foreach",  "foreach",  "table" },
    { "table", "foreachi", "foreachi", "table" },
}

local function containerOf(name)
    if name == nil then
        return _G
    end
    return _G[name]
end

local function keyOf(target)
    return (target[1] or "_G") .. "." .. target[2]
end

local function buildWrappers(originals)
    local wrappers = {}
    for _, target in ipairs(TARGETS) do
        local key = keyOf(target)
        local orig = originals[key]
        if orig then
            wrappers[key] = guardFirst(target[3], orig, target[4])
        end
    end

    local origRawequal = originals["_G.rawequal"]
    wrappers["_G.rawequal"] = function(a, b)
        if isSecret(a) then argError("rawequal", 1, "value") end
        if isSecret(b) then argError("rawequal", 2, "value") end
        return origRawequal(a, b)
    end

    local origType = originals["_G.type"]
    wrappers["_G.type"] = function(...)
        local x = ...
        local entry = sentinels[x]
        if entry then
            if entry.value == nil then
                return "table"
            end
            return origType(entry.value)
        end
        return origType(...)
    end

    return wrappers
end

local function captureOriginals()
    local originals = {}
    for _, target in ipairs(TARGETS) do
        local container = containerOf(target[1])
        if container then
            originals[keyOf(target)] = container[target[2]]
        end
    end
    originals["_G.rawequal"] = rawequal
    originals["_G.type"] = type
    return originals
end

local function setAll(source)
    for _, target in ipairs(TARGETS) do
        local container = containerOf(target[1])
        local fn = source[keyOf(target)]
        if container and fn then
            container[target[2]] = fn
        end
    end
    _G.rawequal = source["_G.rawequal"]
    _G.type = source["_G.type"]
end

local function issecretvalue(x)
    return sentinels[x] ~= nil
end

local function canaccessvalue(...)
    for i = 1, select("#", ...) do
        if sentinels[(select(i, ...))] ~= nil then
            return false
        end
    end
    return true
end

local function canaccesstable(t)
    return sentinels[t] == nil
end

--- Install the secret-aware wrappers and the issecretvalue family of globals.
-- Idempotent. Must run before addon files load.
function S.install()
    if state.wrappers and _G.ipairs == state.wrappers["_G.ipairs"] then
        return
    end
    if not state.originals then
        state.originals = captureOriginals()
        state.wrappers = buildWrappers(state.originals)
    end
    setAll(state.wrappers)
    _G.issecretvalue = issecretvalue
    _G.canaccessvalue = canaccessvalue
    _G.canaccesstable = canaccesstable
end

--- Restore the original globals and remove the issecretvalue family.
function S.uninstall()
    if not state.originals then
        return
    end
    setAll(state.originals)
    _G.issecretvalue = nil
    _G.canaccessvalue = nil
    _G.canaccesstable = nil
end

--- The original (unwrapped) functions, keyed "_G.ipairs", "table.insert", ...
-- Nil until the first S.install().
function S.originals()
    return state.originals
end

return S
