# Core Module Spec — Extension Platform & Monorepo Packaging (`extension-platform`)

> **Layer:** Core Runtime (`FamilyLine`) — Public Contract Boundary  
> **Master Spec:** [specs/specs.md](../specs.md)  
> **Status:** v1 Active (`Core/ExtensionAPI.lua`); v2 Contract specified here for v0.4.0  
> **Read When:** Adding or changing any hook on `FamilyLineAPI`, changing extension lifecycle/enable-disable behavior, adding a new extension to `.pkgmeta`, or checking what an extension is allowed to call.

---

## 1. Purpose & Responsibility

Defines and enforces the **strict contract boundary (`FamilyLineAPI`)** between the `FamilyLine` Core addon and all optional extensions (both first-party monorepo satellite addons and future third-party community plugins).

This module is what keeps `FamilyLine` modular and maintainable as features grow:
- **Core** stays lean, stable, and focused on Houses, Reputation, P2P Sync, and the UI Host.
- **Extensions** live in isolated folders with their own `.toc`, own spec (`specs/extensions/<ext>.md`), own tests, and interact with Core **exclusively through `FamilyLineAPI`**.

---

## 2. Owned Files & Packaging Files

| File | Responsibility |
| :--- | :--- |
| `Core/ExtensionAPI.lua` | Internal `ns.Ext` registry and public global `FamilyLineAPI` table. |
| `.pkgmeta` | `BigWigsMods/packager@v2` `move-folders` mapping shipping Core + first-party satellite addons cleanly from one monorepo. |

---

## 3. Distribution & Toggle Model (Monorepo-First, Installable & Toggleable)

FamilyLine uses a **two-level enablement model**:

1. **Install / Load Level (WoW AddOn Manager):**
   - Each first-party extension lives in its own top-level folder inside the monorepo:
     - `FamilyLine_QuestSync/`
     - `FamilyLine_HeadHunter/`
     - `FamilyLine_Diagrams/`
     - `FamilyLine_Locale_ptBR/` (and future `FamilyLine_Locale_*`)
     - Future optional extensions: `FamilyLine_<Name>/`
   - Each folder has its own `.toc` declaring:
     ```toc
     ## Interface: 16001, 16002, 16003
     ## Dependencies: FamilyLine
     ```
     (plus any `## OptionalDeps:` specific to that extension, e.g., `QuestieDB, Questie` or `HeadHunter`).
   - `.pkgmeta` uses `move-folders` so a standard CurseForge / WowUp / GitHub Release install places all bundled sibling folders into `Interface/AddOns/` automatically — **zero extra downloads for players**, while allowing any player to uncheck/delete a module folder in WoW's AddOn list.
   - Heavy, niche, or experimental future extensions can optionally be packaged as separate downloads or disabled by default (`defaultEnabled = false`).
2. **Runtime Toggle Level (Inside FamilyLine):**
   - Even when an extension addon is loaded by WoW, Core tracks `FamilyLineDB.settings.disabledExtensions[extId]`.
   - Players can toggle extensions live via `/fl` -> `Network & Modules` (or Blizzard Settings) or `/fl ext disable|enable <extId>`.
   - Disabling an extension invokes `manifest.onDisable()`, hides its Main Tab / Dossier sections / Tooltip providers / Context actions / Enemy filters / Slash commands, and drops inbound `EXT` sync messages for `extId`.
   - Enabling invokes `manifest.onEnable()` and restores all registered UI & sync hooks without requiring `/reload`.

---

## 4. `FamilyLineAPI` v2 Public Contract

All extensions MUST check `if not FamilyLineAPI or (FamilyLineAPI.API_VERSION or 1) < 2 then return end` (or gracefully feature-detect v1 methods) before registering.

### 4.1 Versioning & Lifecycle
- **Versioning:** `FamilyLineAPI.API_VERSION` (`3` in v0.5.0; `2` in v0.4.x; `1` in v0.3.x — strictly additive & backward-compatible)
- `FamilyLineAPI.CORE_VERSION` (string, e.g., `"0.5.0"`)
- `FamilyLineAPI.RegisterExtension(extId, manifest)`
  - `manifest = { name, version, description, category, defaultEnabled, optionalDeps, onEnable, onDisable }`
  - `category`: `"integration" | "ui" | "social" | "locale" | "utility"`
  - Automatically runs `onEnable()` after `PLAYER_READY` (or immediately if `PLAYER_READY` already fired) unless disabled in settings.
- `FamilyLineAPI.GetExtensions()` -> list/map of registered extension descriptors + live `enabled` state.
- `FamilyLineAPI.IsExtensionEnabled(extId)` -> `boolean`
- `FamilyLineAPI.SetExtensionEnabled(extId, enabled)` -> `ok, err` (persists to `db.settings.disabledExtensions`, calls `onEnable`/`onDisable`, fires `EXTENSION_TOGGLED(extId, enabled)`).

### 4.2 Namespaced Storage & Settings
- `FamilyLineAPI.GetExtensionDB(extId)` -> `FamilyLineDB.extensions[extId]` (auto-created table).
- `FamilyLineAPI.GetExtensionCharDB(extId)` -> `FamilyLineCharDB.extensions[extId]` (auto-created table).
- `FamilyLineAPI.RegisterSettingsOption(optDef)`
  - `{ extId, key, label, locKey, tooltip, type = "checkbox", default, order, onChange(newVal) }`
- `FamilyLineAPI.GetExtensionSetting(extId, key, fallback)`
- `FamilyLineAPI.SetExtensionSetting(extId, key, value)`

### 4.3 Localization
- `FamilyLineAPI.RegisterLocale(localeCode, displayName, stringsTable)` *(full locale packs like `FamilyLine_Locale_ptBR`)*
- `FamilyLineAPI.RegisterExtensionStrings(extId, localeCode, stringsTable)` *(allows extensions to supply default `enUS` strings and allows locale packs to override them)*
- `FamilyLineAPI.GetString(key, fallback)` / `FamilyLineAPI.GetActiveLocale()` / `FamilyLineAPI.GetRegisteredLocales()` / `FamilyLineAPI.SetLanguage(localeCode)`

### 4.4 Read-Only Core Query & Platform Facade
Extensions MUST use these instead of reaching into Core internals (`ns.*` is private to `FamilyLine`):
- **Platform:** `GetPlayerIdentity()`, `CompactName(name)`, `NormalizeSurnameKey(s)`, `SameCharacter(a, b)`, `GetServerTime()`, `InCombatLockdown()`, `After(delay, fn)`, `GetActiveQuests()`, `IsQuestCompleted(qid)`, `Log(level, extId, msg)`, `Print(msg)`, `Warn(msg)`.
- **Houses & Feuds:** `GetMyHouse()`, `GetHouse(houseId)`, `GetVerifiedHouseMembers(houseId)`, `GetOnlineHouseMembers(houseId)`, `IsVerifiedMember(houseId, fullName)`, `IsHouseLeader(houseId)`, `GetHouseDiplomacy(targetHouseId)`, `GetCharacterDiplomacy(fullName)`, `GetGroupedSameFactionFamilies(houseId)`, `SetHouseDiplomacy(targetHouseIdOrFullName, status)` *(leader-guarded)*, `GetEnemyFeud(surname, houseId)`, `GetHouseEnemyFeuds(houseId)`, `SetEnemyFeud(surname, status)` *(leader-guarded)*, `GetAlliedRelationsForTarget(targetKeyOrSurname, opts)`, `GetAllHouses()`.
- **Reputation:** `GetEnemyLedger(surname)`, `ListEnemyFamilies()`, `GetSameFactionSummary(targetKey)`, `InvalidateReputationIndex()`.
- **Navigation:** `OpenDossierForSurname(surname, isEnemy)`, `OpenDossierForHouse(houseId)`, `OpenDossierForPlayer(fullName)`.

### 4.5 Sync Bus (`EXT` Envelopes)
- `FamilyLineAPI.RegisterSyncHandler(extId, function(senderFullName, msgType, payload, meta) ... end)`
- `FamilyLineAPI.SendToHouse(extId, msgType, payload)` *(online verified House members only)*
- `FamilyLineAPI.SendToPeer(extId, targetFullName, msgType, payload)`

### 4.6 UI Extension Slots
Every UI slot accepts an optional `extId` (required for extensions so runtime enable/disable hides the slot cleanly):
- `FamilyLineAPI.RegisterMainTab({ id, extId, label, locKey, order, width, createFrame(panel), onShow(panel), onHide(panel) })`
- `FamilyLineAPI.RegisterDossierSection({ id, extId, title, locKey, order, shouldShow(ctx), render(container, ctx) })`
- `FamilyLineAPI.RegisterContextMenuAction({ id, extId, label, locKey, order, shouldShow(ctx), onClick(ctx) })`
- `FamilyLineAPI.RegisterTooltipProvider(extId, providerFn)` *(backward-compatible with 1-arg `RegisterTooltipProvider(providerFn)`)*

### 4.7 Enemy Intelligence & Catalog Hooks (Data & Filtering)
- `FamilyLineAPI.IngestExternalPvPEvent(extId, event)` *(persistent deduplicated event ingestion)*
- `FamilyLineAPI.RegisterExternalIntelProvider(extId, function(ctx) ... end)` *(read-only live metadata for Tooltip `[WANTED]` & Dossier)*
- `FamilyLineAPI.RegisterEnemyLedgerContributor(extId, function(surnameKey, nowTs) ... end)` *(read-only score/tag/window contribution merged by `Core/Reputation.lua`)*
- `FamilyLineAPI.RegisterEnemyCatalogProvider(extId, { listSurnames(), getBadge(surnameKey), getSortRank(surnameKey) })` *(surfaces external-only surnames in Enemy Families catalog without bloating `FamilyLineDB`)*
- `FamilyLineAPI.RegisterEnemyFilter({ id, extId, label, locKey, order, predicate(entry) })`
- `FamilyLineAPI.RegisterEnemySortMode({ id, extId, label, locKey, order, compare(a, b) })`

### 4.8 Slash Command Extension Hook
- `FamilyLineAPI.RegisterSlashCommand(subcmd, { extId, usage, helpText, handler(args) })`
  - Core reserves built-in subcommands (`help`, `inspect`, `status`, `house`, `rep`, `logkill`, `rate`, `sync`, `sos`, `ext`, `debug`, `lang`, `version`) and rejects collisions.

### 4.9 Event Bus
- `FamilyLineAPI.RegisterCallback(event, fn)` / `UnregisterCallback(event, fn)`
- Standard events: `ADDON_INITIALIZED`, `PLAYER_READY`, `HOUSE_UPDATED`, `MEMBER_VERIFIED`, `MEMBER_ONLINE`, `DIPLOMACY_UPDATED`, `FEUD_UPDATED`, `PVP_EVENT_RECORDED`, `REPUTATION_UPDATED`, `PEER_SYNCED`, `LOCALE_CHANGED`, `SETTINGS_CHANGED`, `EXTENSION_REGISTERED`, `EXTENSION_TOGGLED`.

---

## 5. Strict Isolation Rules (The "Anti-Spaghetti" Contract)

1. **No Private Namespace Peeking:** Satellite addons NEVER access `FamilyLine`'s private `ns` table. Everything crosses `FamilyLineAPI`.
2. **Core Never Knows Extension Names:** Core files (`Core/*`, `UI/*`, `Bootstrap.lua`) MUST NOT contain hardcoded references to `headhunter`, `questsync`, `diagrams`, or any future extension ID.
3. **Fault Tolerance:** Every extension callback invoked by Core is wrapped in `pcall`. A failing extension logs a warning and cannot break House management, Reputation, Sync, or Core UI.
4. **Backward Compatibility:** All v1 `FamilyLineAPI` methods from v0.3.x MUST keep working in v2 so existing locale packs (`FamilyLine_Locale_ptBR`) require zero breaking changes.

---

## 6. Test Coverage

- Extension registration, idempotent re-registration, `SetExtensionEnabled` enable/disable lifecycle & persistence.
- Disabled extension filtering across Main Tabs, Dossier Sections, Tooltip Providers, Context Actions, Enemy Filters/Contributors, Slash Commands, and `EXT` Sync Dispatch.
- Isolated `GetExtensionDB` / `GetExtensionCharDB` and `RegisterSettingsOption` persistence.
- Reserved slash-command collision rejection and `pcall` crash isolation.
