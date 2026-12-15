-------------------------------------------------------------------------------
-- Template .busted for addons using the shared wow-workflows test harness.
-- Copy to <addon repo>/.busted. Specs can then `require("wow_mock")`,
-- `require("secrets")` and `require("events")`.
--
-- The harness path defaults to the sibling checkout ../wow-workflows/testing
-- (relative to the addon repo root, where busted runs). Override it with the
-- WOW_TESTING environment variable, for example in CI:
--   WOW_TESTING=/path/to/wow-workflows/testing busted
-------------------------------------------------------------------------------

local testing = os.getenv("WOW_TESTING") or "../wow-workflows/testing"

return {
    _all = {
        lua = "lua",
        lpath = testing .. "/?.lua",
    },
    default = {
        ROOT = { "spec" },
        pattern = "_spec",
        verbose = true,
    },
}
