# AGENTS.md — FamilyLine_HeadHunter Satellite Extension

Local agent instructions for `FamilyLine_HeadHunter/` (Read-Only HeadHunter Outlaw & Bounty Bridge).

## Required Reading
1. [../specs/specs.md](../specs/specs.md) — Master architecture overview.
2. [../specs/extensions/headhunter.md](../specs/extensions/headhunter.md) — Normative specification & verified `HeadHunter_DB` schema v7.
3. [../specs/modules/extension-platform.md](../specs/modules/extension-platform.md) — Allowed `FamilyLineAPI` contract.

## Owned Files
- `FamilyLine_HeadHunter.toc`
- `HeadhunterAdapter.lua` — Strictly read-only in-memory indexer over `_G.HeadHunter_DB.homes["forever|*"]`.
- `HeadhunterExtension.lua` — `FamilyLineAPI` v2 registration (`EnemyLedgerContributor`, `EnemyCatalogProvider`, `EnemyFilter`, `EnemySortMode`, `ExternalIntelProvider`, `DossierSection`, `SettingsOption`, `/fl hh`).
- Tests: [../Tests/test_ext_headhunter.lua](../Tests/test_ext_headhunter.lua)

## Strict Boundaries
- **NEVER** access Core's private `ns.*` table; use `FamilyLineAPI` exclusively.
- **NEVER** mutate `_G.HeadHunter_DB` or hook HeadHunter UI frames.
- **NEVER** clone HeadHunter reports into `FamilyLineDB.events` (zero SavedVariables bloat) or flood them over FamilyLine P2P sync.
- Cleanly stop timers, clear the in-memory index, and invalidate reputation cache on `onDisable`.

## Verification
```bash
luajit Tests/run_tests.lua
```
