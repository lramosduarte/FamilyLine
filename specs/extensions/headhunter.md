# Extension Spec — HeadHunter Bridge (`FamilyLine_HeadHunter`)

> **Extension ID:** `headhunter`  
> **Addon Folder:** `FamilyLine_HeadHunter/`  
> **Dependencies:** `FamilyLine` (`FamilyLineAPI.API_VERSION >= 2`)  
> **OptionalDeps:** `HeadHunter`  
> **Category:** `integration`  
> **Default Enabled:** `true`  
> **Master Spec:** [specs/specs.md](../specs.md)  
> **Contract Reference:** [specs/modules/extension-platform.md](../modules/extension-platform.md)  
> **Status:** Active Satellite Addon (Extracted in Phase 8C)

---

## 1. Purpose & User Value

Integrates **HeadHunter - Wanted: Dead or Alive** into FamilyLine **strictly read-only and in-memory** (zero SavedVariables duplication). Rolls up individual outlaw reports, ranks (`Ganker` -> `Dead or Alive`), `Bully`/`Pack`/`Duo` badges, and active bounty posters to the **enemy family surname** level—powering `[WANTED]` tooltip badges, Dossier intel, Enemy Families scoring, and the `WANTED Only` catalog filter.

Extracting HeadHunter into a pure extension removes every single `HeadhunterAdapter` reference from `Core/Reputation.lua`, `Core/Database.lua`, `UI/LedgerFrame.lua`, `UI/Tooltip.lua`, and `Bootstrap.lua`.

---

## 2. Owned Files & Packaging

### Current Layout (v0.3.1)
- `Integrations/HeadhunterAdapter.lua`
- `Integrations/HeadhunterIngestor.lua`

### Target Satellite Layout (v0.4.0)
```text
FamilyLine_HeadHunter/
  FamilyLine_HeadHunter.toc     # ## Dependencies: FamilyLine | ## OptionalDeps: HeadHunter
  HeadhunterAdapter.lua         # Read-only in-memory HeadHunter_DB indexer (homes["forever|*"])
  HeadhunterExtension.lua       # FamilyLineAPI registration, scan loop, hooks & slash command
```
Mapped in `.pkgmeta` under `move-folders: FamilyLine/FamilyLine_HeadHunter: FamilyLine_HeadHunter`.

---

## 3. Core Integration Contract (`FamilyLineAPI` Only)

### 3.1 Core Queries Read
- `FamilyLineAPI.CompactName(name)` / `NormalizeSurnameKey(s)` / `GetServerTime()` / `InCombatLockdown()` / `After(delay, fn)`
- `FamilyLineAPI.GetMyHouse()` / `IsVerifiedMember(houseId, fullName)` *(used to compute `killsAgainstMyHouse` inside in-memory rollup)*
- `FamilyLineAPI.InvalidateReputationIndex()` / `Log("HEADHUNTER", ...)`

### 3.2 Hooks Registered
- **Lifecycle:** `RegisterExtension("headhunter", { name = "HeadHunter Intel", category = "integration", defaultEnabled = true, onEnable, onDisable })`
- **Settings:**
  - `RegisterSettingsOption({ extId = "headhunter", key = "showTooltip", locKey = "NET_OPT_HH_TIP", type = "checkbox", default = true, order = 20 })`
  - `RegisterSettingsOption({ extId = "headhunter", key = "shareToHouse", label = "Share HeadHunter summary to House", type = "checkbox", default = false, order = 21 })`
- **External Intel Provider (Tooltip `[WANTED]` & Dossier):**
  - `RegisterExternalIntelProvider("headhunter", function(ctx) ... end)` — returns `{ isWanted, rank, rankLabel, playerIntel, familySummary }` when `showTooltip` is enabled and `ctx.isEnemy` is true.
- **Enemy Ledger Contributor (Replaces Direct Call in `Core/Reputation.lua`!):**
  - `RegisterEnemyLedgerContributor("headhunter", function(surnameKey, nowTs) ... end)` — returns read-only `{ surname, scoreDelta, tags, weekly, monthly, allTime, uniqueReporters, latestTs }` computed from the in-memory index.
- **Enemy Catalog Provider, Filter & Sort (Replaces Direct Calls in `UI/LedgerFrame.lua`!):**
  - `RegisterEnemyCatalogProvider("headhunter", { listSurnames, getBadge, getSortRank })` — exposes HeadHunter-only enemy surnames in the Enemy Families list without writing them into `FamilyLineDB.enemyFamilies`.
  - `RegisterEnemyFilter({ id = "wanted_only", extId = "headhunter", locKey = "ENEMY_FILTER_WANTED", order = 10, predicate })`
  - `RegisterEnemySortMode({ id = "wanted", extId = "headhunter", locKey = "ENEMY_SORT_WANTED", order = 40, compare })`
- **Dossier Section:**
  - `RegisterDossierSection({ id = "headhunter_intel", extId = "headhunter", title = "HeadHunter Intel", order = 10, shouldShow, render })`
- **Slash Command:**
  - `RegisterSlashCommand("hh", { extId = "headhunter", usage = "/fl hh", helpText = "Refresh in-memory HeadHunter family index", handler })`
- **Strings:** `RegisterExtensionStrings("headhunter", "enUS", ...)`

---

## 4. Verified External Runtime Schema (`HeadHunter_DB`, `schemaVersion = 7`)

Verified live on WoW: Forever `1.60.1`:
- Global table: `_G.HeadHunter_DB` (`HeadHunter`'s internal `ns` is private).
- Active data lives under `HeadHunter_DB.homes["forever|<serverID>"]`:
  - `reports[id]`: `{ id, t, victim = { key, level, class, race, faction, server }, killer, assists, mapID, x, y, confidence, helpers, classification }`
  - `posters[id]`: active bounties `{ id, owner, target, reason, gold, until, t }`
  - `justice`, `enemies`, `deaths`, `vendettas`, `duels`, `honorKills`
- Derived outlaw ranks: `ganker` (5+), `outlaw` (10+), `desperado` (20+), `mostwanted` (30+), `deadoralive` (50+).
- Badge-to-tag signals:
  - `coward` (`Bully`, 10-day window) -> `Ganker`
  - `gang` (`Pack`, 3+ attackers) / `duo` (`Duo`, 2 attackers) -> `Pack`
- **Single-Pass `O(N)` In-Memory Indexing:** Scans `HeadHunter_DB.homes["forever|*"]` on `onEnable` and every `60s` out of combat. Zero writes to `FamilyLineDB.events` or `FamilyLineDB.enemyFamilies`.
- **Anti-Flood Policy:** Never relays raw `HeadHunter_DB` reports over FamilyLine's P2P mesh.

---

## 5. Graceful Degradation & Lifecycle

- **When `HeadHunter` is not installed (`type(_G.HeadHunter_DB) ~= "table"`):** Extension registers cleanly, reports dormant status, skips scan loop, hides `WANTED Only` filter and Dossier section, zero runtime overhead.
- **When Disabled (`onDisable`):** Cancels/stops periodic 60s scan loop, clears in-memory index, invalidates Core's reputation index so scores revert immediately to native-only values.

---

## 6. Boundaries & Non-Goals

- **MUST NOT** mutate `_G.HeadHunter_DB` or hook any HeadHunter UI frame.
- **MUST NOT** persist cloned HeadHunter reports into `FamilyLineDB`.
- **MUST NOT** require any special-case branch inside `Core/Reputation.lua`, `UI/LedgerFrame.lua`, `UI/Tooltip.lua`, or `Bootstrap.lua`.

---

## 7. Offline Test Coverage

- `HeadhunterAdapter`: multi-home-server scan (`forever|6934`, `forever|6798`), rank derivation (`ganker`..`deadoralive`), `Bully`/`Pack`/`Duo` badge mapping, active bounty expiry filtering, surname rollup, `againstMyHouse` detection.
- `HeadhunterExtension`: `EnemyLedgerContributor` integration with `Core/Reputation.lua`, `EnemyCatalogProvider` + `WANTED Only` filter, `[WANTED]` intel provider, dormant behavior when `HeadHunter_DB` is absent, clean revert on `SetExtensionEnabled("headhunter", false)`.
