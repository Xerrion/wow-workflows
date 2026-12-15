local M = require("wow_mock")
local E = require("events")
local S = require("secrets")

describe("events", function()
    setup(function()
        M.install()
    end)

    teardown(function()
        M.uninstall()
    end)

    before_each(function()
        M.reset()
    end)

    local function recorder(calls)
        return function(frame, event, ...)
            calls[#calls + 1] = { frame = frame, event = event, n = select("#", ...), ... }
        end
    end

    it("fire dispatches to every registered frame with (frame, event, ...)", function()
        local calls = {}
        local a = CreateFrame("Frame")
        local b = CreateFrame("Frame")
        local other = CreateFrame("Frame")
        for _, f in ipairs({ a, b, other }) do f:SetScript("OnEvent", recorder(calls)) end
        a:RegisterEvent("PLAYER_LOGIN")
        b:RegisterEvent("PLAYER_LOGIN")
        other:RegisterEvent("PLAYER_LOGOUT")

        assert.equal(2, E.fire("PLAYER_LOGIN", "x", nil))
        assert.equal(2, #calls)
        assert.equal(a, calls[1].frame)
        assert.equal(b, calls[2].frame)
        assert.equal("PLAYER_LOGIN", calls[1].event)
        assert.equal("x", calls[1][1])
        assert.equal(2, calls[1].n)
    end)

    it("fire skips unregistered frames and frames without OnEvent", function()
        local calls = {}
        local a = CreateFrame("Frame")
        a:RegisterEvent("PLAYER_LOGIN")
        a:SetScript("OnEvent", recorder(calls))
        a:UnregisterEvent("PLAYER_LOGIN")
        CreateFrame("Frame"):RegisterEvent("PLAYER_LOGIN")
        assert.equal(0, E.fire("PLAYER_LOGIN"))
        assert.equal(0, #calls)
    end)

    it("fireUnit honours RegisterUnitEvent filters", function()
        local calls = {}
        local playerOnly = CreateFrame("Frame")
        local any = CreateFrame("Frame")
        playerOnly:RegisterUnitEvent("UNIT_AURA", "player")
        any:RegisterEvent("UNIT_AURA")
        playerOnly:SetScript("OnEvent", recorder(calls))
        any:SetScript("OnEvent", recorder(calls))

        assert.equal(1, E.fireUnit("UNIT_AURA", "target", { isFullUpdate = true }))
        assert.equal(any, calls[1].frame)
        assert.equal("target", calls[1][1])

        assert.equal(2, E.fireUnit("UNIT_AURA", "player"))
        assert.equal(playerOnly, calls[2].frame)
        assert.equal("player", calls[2][1])
    end)

    it("RegisterEvent after RegisterUnitEvent removes the unit filter", function()
        local calls = {}
        local f = CreateFrame("Frame")
        f:RegisterUnitEvent("UNIT_AURA", "player")
        f:RegisterEvent("UNIT_AURA")
        f:SetScript("OnEvent", recorder(calls))
        assert.equal(1, E.fireUnit("UNIT_AURA", "party1"))
    end)

    it("tolerates handlers that create or unregister frames", function()
        local f = CreateFrame("Frame")
        f:RegisterEvent("PLAYER_LOGIN")
        f:SetScript("OnEvent", function(self)
            self:UnregisterEvent("PLAYER_LOGIN")
            CreateFrame("Frame"):RegisterEvent("PLAYER_LOGIN")
        end)
        assert.equal(1, E.fire("PLAYER_LOGIN"))
        assert.equal(0, E.fire("PLAYER_LOGIN"))
    end)

    it("delivers secret payloads so handlers hit the secret wrappers", function()
        local f = CreateFrame("Frame")
        f:RegisterUnitEvent("UNIT_AURA", "player")
        f:SetScript("OnEvent", function(_, _, _, updateInfo)
            for _ in ipairs(updateInfo.addedAuras) do end
        end)
        local updateInfo = { addedAuras = S.new({}) }
        assert.has_error(function() E.fireUnit("UNIT_AURA", "player", updateInfo) end,
            "bad argument #1 to 'ipairs' (table expected, got secret)")
    end)
end)
