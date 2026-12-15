# Shared busted test harness

Shared WoW API mock and secret-value stub for the addon repositories in
`wow-addons/`. It runs on Lua 5.1 and LuaJIT and uses only Lua 5.1 syntax.

| File | Purpose |
| --- | --- |
| `secrets.lua` | Stub for Retail 12.0 secret values (`S.new`, `S.is`, `S.install`, `S.uninstall`). |
| `wow_mock.lua` | Mock WoW globals with controllable time, timers, units, spells, auras and chat. |
| `events.lua` | Dispatches events to mock frames (`E.fire`, `E.fireUnit`). |
| `busted_template.lua` | Template `.busted` for addon repositories. |
| `spec/` | Tests for the harness itself. |

## Set up an addon

1. Copy `busted_template.lua` to `<addon>/.busted`.
2. Run `busted` from the addon repository root.

The template adds the harness to `package.path` through the busted `lpath`
option. By default it uses `../wow-workflows/testing`, which is the sibling
checkout relative to the addon repository root. To use another location, set
`WOW_TESTING`:

```sh
WOW_TESTING=/path/to/wow-workflows/testing busted
```

To set the path in a spec or helper file instead:

```lua
local testing = os.getenv("WOW_TESTING") or "../wow-workflows/testing"
package.path = testing .. "/?.lua;" .. package.path
```

The template is not named `busted.lua`. With the current directory on
`package.path` (the Lua default `./?.lua`), such a file would replace the
`busted` module itself.

## Install before you load addon files

Call `M.install()` before you load any addon file. This rule is mandatory.

Addon files often capture globals at load time, for example
`local ipairs = ipairs`. If an addon file loads before the install, it keeps
the original `ipairs`, and the secret checks do not apply to that file.

```lua
local M = require("wow_mock")   -- also loads secrets.lua
local E = require("events")
local S = require("secrets")

M.install()                     -- 1. install the secret wrappers and mock globals
dofile("MyAddon/Core.lua")      -- 2. then load the addon files

describe("MyAddon", function()
    before_each(function()
        M.reset()
    end)

    it("ignores secret aura payloads", function()
        E.fireUnit("UNIT_AURA", "player", { addedAuras = S.new({}) })
    end)
end)
```

busted insulates each spec file and restores globals after the file. Call
`M.install()` in every spec file that needs the mock. A second call is safe.

Use the same module names everywhere: `require("secrets")`,
`require("wow_mock")` and `require("events")`.

## Secret values (`secrets.lua`)

On Retail 12.0, many API results are secret values. For example,
`ipairs(updateInfo.addedAuras)` can raise
`bad argument #1 to 'ipairs' (table expected, got secret)`.

Lua 5.1 and LuaJIT library functions such as `ipairs`, `pairs`, `next`,
`rawget` and `unpack` use raw access. A metatable alone cannot make them
fail. `S.install()` therefore replaces these globals with wrappers:

- `ipairs`, `pairs`, `next`, `unpack`, `rawget`, `rawset`, `rawequal`,
  `select`, and `rawlen` if present.
- `table.insert`, `table.remove`, `table.concat`, `table.sort`, and
  `table.unpack`, `table.getn`, `table.maxn`, `table.foreach`,
  `table.foreachi` if present.

Each wrapper raises `bad argument #N to '<name>' (<type> expected, got secret)`
when it gets a secret. Otherwise it calls the original function.

`S.install()` also sets `issecretvalue(x)`, `canaccesstable(t)` and
`canaccessvalue(...)`, and wraps `type`.

| Function | Behavior |
| --- | --- |
| `S.new(value)` | Returns a secret sentinel. Indexing, assignment, `#`, `..`, calls, arithmetic, and comparison of two secrets raise an error that contains `secret`. `tostring` returns `<secret>`. |
| `type(s)` | Returns the type of `value`. Returns `"table"` when `value` is a table or `nil`. |
| `S.is(x)`, `issecretvalue(x)` | Return `true` only for sentinels. |
| `S.reveal(s)` | Returns the value given to `S.new`. Use it only in tests. |
| `S.uninstall()` | Restores the original functions and removes `issecretvalue`, `canaccesstable` and `canaccessvalue`. |
| `S.originals()` | Returns the saved originals, keyed `"_G.ipairs"`, `"table.insert"` and so on. |

Sentinels are identified by a weak-keyed registry, not by a field. They are
userdata, because Lua 5.1 ignores `__len` on tables.

## Mock API (`wow_mock.lua`)

`M.install()` installs the secret wrappers and then these globals. It also
calls `M.reset()`. `M.uninstall()` restores the earlier globals.

- `GetTime`, `InCombatLockdown`, `UnitAffectingCombat`
- `CreateFrame(type, name, parent, template)`: frames record `RegisterEvent`,
  `RegisterUnitEvent`, `UnregisterEvent`, `UnregisterAllEvents`,
  `IsEventRegistered`, `SetScript`, `GetScript` and `HookScript`. They also
  support `Show`, `Hide`, `IsShown`, `SetPoint`, `ClearAllPoints`, size and
  alpha methods. A named frame is also set as a global. Unnamed frames are
  supported. All frames are in `M.frames`.
- `UnitGUID`, `UnitName`, `UnitExists`, `UnitIsUnit`
- `C_Spell.GetSpellName`, `C_Spell.GetSpellInfo`, `GetSpellInfo`
- `C_UnitAuras.GetUnitAuras(unit, filter)`,
  `C_UnitAuras.GetAuraDataByAuraInstanceID(unit, id)`
- `C_Timer.After`, `C_Timer.NewTimer`, `C_Timer.NewTicker`
- `SendChatMessage`, `C_ChatInfo.SendChatMessage`,
  `C_ChatInfo.SendAddonMessage`, `C_ChatInfo.RegisterAddonMessagePrefix`,
  `C_ChatInfo.IsAddonMessagePrefixRegistered`
- `CombatLogGetCurrentEventInfo`, `GetLocale`
- `wipe`, `tinsert`, `tremove`, `strsplit`, `strtrim`, `format`

Helpers:

| Helper | Effect |
| --- | --- |
| `M.reset()` | Clears frames (and their globals), the clock, timers, combat state, units, spells, auras, chat records and combat log info. Then adds the `player` unit (GUID `Player-0000-00000001`, name `TestPlayer`). |
| `M.SetTime(t)` | Sets `GetTime()`. Does not fire timers. |
| `M.AdvanceTime(dt)` | Moves the clock forward and fires due timers in due-time order. During a callback, `GetTime()` returns that timer's due time. `M.AdvanceTime(0)` fires zero-delay timers. |
| `M.GetPendingTimerCount()` | Number of timers that are not fired or cancelled. |
| `M.SetInCombat(bool)` | Sets `InCombatLockdown()` and `UnitAffectingCombat("player")`. |
| `M.SetUnit(token, { guid =, name =, realm = })` | Defines a unit token. `nil` removes it. |
| `M.SetSpell(id, { name =, icon =, castTime =, minRange =, maxRange = })` | Defines a spell. |
| `M.SetUnitAuras(unit, filter, list)` | Sets the result of `GetUnitAuras`. The default is an empty table. A secret `list` is returned unchanged. A plain list is returned as a shallow copy. |
| `M.SetCombatLogEventInfo(...)` | Sets the values that `CombatLogGetCurrentEventInfo()` returns. |
| `M.SetLocale(locale)` | Sets `GetLocale()`. The default is `enUS`. |

`M.sentMessages` records each message:

- `{ api = "SendChatMessage", msg =, chatType =, language =, target = }`
- `{ api = "SendAddonMessage", prefix =, msg =, chatType =, target = }`

`M.reset()` clears `M.frames` and `M.sentMessages` in place, so references
held by a spec stay valid.

## Events (`events.lua`)

- `E.fire(event, ...)` calls `OnEvent` as `script(frame, event, ...)` on each
  frame that registered `event`. It does not apply unit filters.
- `E.fireUnit(event, unit, ...)` calls `script(frame, event, unit, ...)`.
  A frame registered with `RegisterEvent` always gets the event. A frame
  registered with `RegisterUnitEvent` gets it only for its units.

Both functions return the number of frames called. Frames are called in
creation order. Frames created or unregistered by a handler do not change
the current dispatch.

## Limits

- No taint, secure execution, or protected-function checks.
- No real combat state. `InCombatLockdown()` changes only when a test calls
  `M.SetInCombat`.
- No real game data. Units, spells and auras exist only when a test defines
  them.
- `OnUpdate` scripts do not run. `M.AdvanceTime` fires only `C_Timer` timers.
- Comparing a secret with a non-secret, for example `s < 1`, fails with the
  VM message `attempt to compare userdata with number`. Lua 5.1 and LuaJIT
  reject mixed-type comparisons before any metamethod runs, so the message
  cannot contain `secret`. `s == 1` returns `false` and does not raise.
- Frames support only the methods listed above.

## Run the harness tests

```sh
cd wow-workflows/testing
busted                 # Lua 5.1
busted --lua=luajit    # LuaJIT
```
