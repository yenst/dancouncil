# AGENTS.md

Dancouncil is a minimal private guild Loot Council addon for World of Warcraft (Forever, Lua 5.1).

## Commands

Run from the repository root:

- Unit tests (pure Lua, no UI): `lua5.1 tests/run.lua`
- Smoke tests (mocked WoW API): `lua5.1 tests/smoke.lua`
- Install symlink into WoW Forever: `tools/install.sh`
- Package guild release zip (runs tests first): `tools/package.sh`

## Architecture & Boundaries

- **Namespace & load order:** Every file receives `local ADDON, ns = ...` and loads in the order listed in `Dancouncil.toc`. Keep everything `local` unless intentionally exposed on `ns` or required by WoW (`DancouncilDB`, `SLASH_*`, `SlashCmdList`).
- **UI separation:** Keep `Init.lua`, `Store.lua`, `AutoPass.lua`, `Session.lua`, and `Sync.lua` free of WoW frame/UI dependencies so they stay testable under plain `lua5.1`.
- **Lua 5.1 target:** Do not use Lua 5.2+ features (`goto`, `//`, bitwise operators, `_ENV`).
- **Do not hand-edit:** `Libs/` (third-party embedded libraries).

## Readable & Writeable Code

- **Shallow nesting (max 3 levels):** Flatten conditionals with guard clauses and early `return`. Extract multi-condition loop bodies into small `local` helpers.
- **Small, single-purpose functions:** Aim for under ~40 lines per function. Split when a function mixes data, transformation, and UI updates.
- **Explicit over clever:** Avoid nested `a and b or c` expressions (and never use `a and b or c` when `b` can be `false` or `nil`).
- **No magic numbers or strings:** Lift layout dimensions, timeouts, protocol limits, and repeated keys into `UPPER_SNAKE_CASE` constants near the top of the file.
- **Consistent conventions:**
  - 4-space indentation.
  - `PascalCase` for public module functions (`Session.RecordResponse`, `ns.Refresh`).
  - `camelCase` for local helpers and variables (`commitSetupChange`, `itemLink`).
  - `UPPER_SNAKE_CASE` for file-level constants (`MAX_LINE`, `CAND_ROW_H`).
- **Predictable state:** Prefer returning new tables or values over silently mutating caller-owned arguments, unless mutation is the function's explicit purpose.

## Comments & Documentation

- **Explain *why*, not *what*:** Comment non-obvious invariants, WoW Forever quirks (`UnitName` two-part `"First Last"` names, guild hello-echo self-learning, Master Loot timing), and wire formats.
- **Document contracts and table shapes:** Start each module with a brief responsibility summary and document structured inputs/outputs concisely.
- **Section dividers:** Group related functions under `-- Section Name ---`.
- **No dead code:** Remove unused functions and commented-out blocks.

## Verification

- Always run `lua5.1 tests/run.lua` and `lua5.1 tests/smoke.lua` before finishing.
- Add unit tests in `tests/run.lua` for non-UI logic and smoke assertions in `tests/smoke.lua` for UI, slash commands, or event flows.
