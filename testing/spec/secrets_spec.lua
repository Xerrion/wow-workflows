local S = require("secrets")

local function errorOf(fn)
    local ok, err = pcall(fn)
    assert.is_false(ok, "expected an error")
    return tostring(err)
end

describe("secrets", function()
    local originalIpairs

    setup(function()
        originalIpairs = ipairs
        S.install()
    end)

    teardown(function()
        S.uninstall()
    end)

    describe("library wrappers", function()
        local cases = {
            ipairs = function(s) return ipairs(s) end,
            pairs = function(s) return pairs(s) end,
            next = function(s) return next(s) end,
            unpack = function(s) return unpack(s) end,
            rawget = function(s) return rawget(s, 1) end,
            ["table.insert"] = function(s) table.insert(s, 1) end,
            ["table.remove"] = function(s) return table.remove(s) end,
            ["table.concat"] = function(s) return table.concat(s) end,
            ["table.sort"] = function(s) table.sort(s) end,
        }

        for name, call in pairs(cases) do
            it(name .. " rejects a secret table with 'got secret'", function()
                local err = errorOf(function() return call(S.new({ 1, 2 })) end)
                assert.matches("table expected, got secret", err, 1, true)
                assert.matches("bad argument #1", err, 1, true)
            end)
        end

        it("names the wrapped function in the error", function()
            local err = errorOf(function() for _ in ipairs(S.new({})) do end end)
            assert.matches("bad argument #1 to 'ipairs' (table expected, got secret)", err, 1, true)
        end)

        it("reports the caller's position", function()
            local err = errorOf(function()
                local _ = ipairs(S.new({})); return _
            end)
            assert.matches("secrets_spec.lua:%d+:", err)
        end)

        it("leaves normal tables unaffected", function()
            local t = { 10, 20, 30 }
            local seen = {}
            for i, v in ipairs(t) do seen[i] = v end
            assert.same(t, seen)

            local count = 0
            for _ in pairs({ a = 1, b = 2 }) do count = count + 1 end
            assert.equal(2, count)

            assert.equal(1, next({ 1 }))
            assert.same({ 1, 2 }, { unpack({ 1, 2 }) })
            assert.equal(20, rawget(t, 2))

            table.insert(t, 40)
            assert.equal(40, table.remove(t))
            assert.equal("10,20,30", table.concat(t, ","))
            table.sort(t, function(a, b) return a > b end)
            assert.same({ 30, 20, 10 }, t)
        end)

        it("allows secrets as values inside normal tables", function()
            local s = S.new(5)
            local t = {}
            table.insert(t, s)
            assert.is_true(S.is(t[1]))
            assert.equal(3, select("#", 1, s, 3))
            assert.equal(s, (select(2, 1, s, 3)))
        end)

        it("rawequal rejects secrets", function()
            local s = S.new({})
            assert.matches("got secret", errorOf(function() return rawequal(s, s) end), 1, true)
            assert.is_true(rawequal(ipairs, ipairs))
        end)
    end)

    describe("operators", function()
        it("indexing a secret raises", function()
            local s = S.new({ 1 })
            assert.matches("secret", errorOf(function() return s[1] end), 1, true)
            assert.matches("secret", errorOf(function() return s.field end), 1, true)
            assert.matches("secret", errorOf(function() s[1] = 2 end), 1, true)
        end)

        it("length of a secret raises", function()
            local s = S.new({ 1, 2 })
            assert.matches("secret", errorOf(function() return #s end), 1, true)
        end)

        it("comparing two secrets raises", function()
            local a, b = S.new(1), S.new(1)
            assert.matches("secret", errorOf(function() return a == b end), 1, true)
            assert.matches("secret", errorOf(function() return a < b end), 1, true)
            assert.matches("secret", errorOf(function() return a <= b end), 1, true)
        end)

        it("comparing a secret with a number raises", function()
            -- Lua 5.1 and LuaJIT reject mixed-type ordering before any
            -- metamethod runs, so the VM message cannot mention "secret".
            local s = S.new(1)
            assert.matches("attempt to compare", errorOf(function() return s < 1 end), 1, true)
        end)

        it("concatenation raises", function()
            local s = S.new("name")
            assert.matches("secret", errorOf(function() return s .. "" end), 1, true)
            assert.matches("secret", errorOf(function() return "x" .. s end), 1, true)
        end)

        it("arithmetic and calls raise", function()
            local s = S.new(10)
            assert.matches("secret", errorOf(function() return s + 1 end), 1, true)
            assert.matches("secret", errorOf(function() return 1 - s end), 1, true)
            assert.matches("secret", errorOf(function() return -s end), 1, true)
            assert.matches("secret", errorOf(function() return s() end), 1, true)
        end)

        it("tostring does not raise", function()
            assert.equal("<secret>", tostring(S.new(1)))
        end)
    end)

    describe("identification", function()
        it("type reports the underlying type", function()
            assert.equal("table", type(S.new({})))
            assert.equal("table", type(S.new()))
            assert.equal("number", type(S.new(42)))
            assert.equal("string", type(S.new("Fireball")))
            assert.equal("table", type({}))
            assert.equal("number", type(1))
        end)

        it("issecretvalue identifies sentinels only", function()
            assert.is_true(issecretvalue(S.new({})))
            assert.is_true(issecretvalue(S.new(1)))
            assert.is_false(issecretvalue({}))
            assert.is_false(issecretvalue(1))
            assert.is_false(issecretvalue(nil))
            assert.is_true(S.is(S.new()))
            assert.is_false(S.is("x"))
        end)

        it("canaccesstable and canaccessvalue reflect secrecy", function()
            assert.is_false(canaccesstable(S.new({})))
            assert.is_true(canaccesstable({}))
            assert.is_false(canaccessvalue(1, S.new(2)))
            assert.is_true(canaccessvalue(1, "a", nil))
        end)

        it("exposes no readable marker field", function()
            local s = S.new({})
            assert.equal("secret", getmetatable(s))
        end)

        it("reveal returns the underlying value", function()
            local inner = { 1 }
            assert.equal(inner, S.reveal(S.new(inner)))
        end)
    end)

    describe("install lifecycle", function()
        it("install is idempotent", function()
            local wrapped = ipairs
            S.install()
            assert.equal(wrapped, ipairs)
            assert.are_not.equal(originalIpairs, ipairs)
        end)

        it("uninstall restores the original functions", function()
            local insert = S.originals()["table.insert"]
            S.uninstall()
            finally(S.install)
            assert.equal(originalIpairs, ipairs)
            assert.equal(insert, table.insert)
            assert.is_nil(issecretvalue)
            assert.is_nil(canaccesstable)
            assert.is_nil(canaccessvalue)
            -- raw ipairs on a secret userdata no longer says "secret"
            local err = errorOf(function() return ipairs(S.new({})) end)
            assert.is_nil(err:find("got secret", 1, true))
        end)
    end)
end)
