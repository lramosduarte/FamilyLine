# AGENTS.md — FamilyLine_QuestSync Satellite Extension

Local agent instructions for `FamilyLine_QuestSync/` (House Quest Comparison & QuestieDB Catch-Up Solver).

## Required Reading
1. [../specs/specs.md](../specs/specs.md) — Master architecture overview.
2. [../specs/extensions/questsync.md](../specs/extensions/questsync.md) — Normative specification & `QuestieDB` v7 contract.
3. [../specs/modules/extension-platform.md](../specs/modules/extension-platform.md) — Allowed `FamilyLineAPI` contract.

## Owned Files
- `FamilyLine_QuestSync.toc`
- `QuestieAdapter.lua` — Strictly read-only adapter for `GetLibQuestieDB(7, addonName)`.
- `ChainSolver.lua` — Pure recursive `preQuestSingle` (OR shortest branch) & `preQuestGroup` (AND) solver with cycle & depth-25 guards.
- `QuestSync.lua` — House-scoped `EXT` sync, debounced quest listeners, `GetExtensionCharDB("questsync")` storage, Dossier section, `/fl qsync`.
- `QuestSyncTab.lua` — Main tab UI registered via `FamilyLineAPI.RegisterMainTab`.
- Tests: [../Tests/test_ext_questsync.lua](../Tests/test_ext_questsync.lua)

## Strict Boundaries
- **NEVER** access Core's private `ns.*` table; use `FamilyLineAPI` exclusively.
- **NEVER** mutate `QuestieDB` tables; degrade gracefully to basic mode when `QuestieDB` is absent.
- **House-Only Security Scope:** Reject any `EXT` sync message from players not verified in `FamilyLineAPI.GetMyHouse()`.
- Unregister all WoW quest events and callbacks cleanly in `onDisable`.

## Verification
```bash
luajit Tests/run_tests.lua
```
