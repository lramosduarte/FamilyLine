# Core Module Spec — Core UI Shell & Command Router (`core-ui`)

> **Layer:** Core Runtime (`FamilyLine`)  
> **Master Spec:** [specs/specs.md](../specs.md)  
> **Status:** Active (v0.3.1); Shell split & dynamic Extension Manager targeted for v0.4.0  
> **Read When:** Touching tooltips, right-click context menus, the Family Dossier, the main Ledger window (`My House`, `Enemies`, `Allies`, `Network & Modules`), Blizzard Settings panel, Addon Compartment, or `/fl` slash command dispatch.

---

## 1. Purpose & Responsibility

Renders FamilyLine's core in-game user interface and acts as the **host container** for all extension UI slots (dynamic main tabs, Dossier sections, tooltip badges/lines, right-click actions, Enemy catalog filters/sorts, Settings options, and `/fl <subcmd>` routing).

---

## 2. Owned Files & Public Internal Symbols

| File | Namespace | Responsibility |
| :--- | :--- | :--- |
| `UI/Tooltip.lua` | `ns.Tooltip` | Minimal 1–2 line unit tooltip via `TooltipDataProcessor` (enemy qualitative tier + weekly kills + external intel badge; friendly House verification, diplomacy & kinship; opt-in extension tooltip providers). |
| `UI/ContextMenu.lua` | `ns.ContextMenu` | Taint-safe `Menu.ModifyMenu` hooks on `MENU_UNIT_ENEMY_PLAYER`, `MENU_UNIT_PLAYER`, party/raid/friend/chat menus; renders **"Inspect Family"** plus registered extension context actions. |
| `UI/DossierFrame.lua` | `ns.DossierFrame` | Inspect-style side panel working on **both friendly and enemy players**: header, reputation bar & tags, Weekly/Monthly/All-Time kill ledger, verified/observed member list, dynamic **Extension Sections Slot**, and context action footer. |
| `UI/LedgerFrame.lua` *(target: split into thin shell + core tab files in v0.4.0)* | `ns.LedgerFrame` | Main tabbed window (`/fl`, Addon Compartment), Blizzard Settings panel, core tabs (`My House`, `Enemy Families`, `Faction & Allies`, `Network & Modules`), and dynamic tab bar for extensions registered via `FamilyLineAPI.RegisterMainTab`. |
| `Bootstrap.lua` | `ns.Bootstrap` | `ADDON_LOADED` / `PLAYER_LOGIN` initialization order, `/fl` (`/familyline`) & `/fc` slash command router, dynamic extension subcommand dispatch, Addon Compartment click handler. |

---

## 3. Core UI Architecture & Refactoring Plan (v0.3.1 -> v0.4.0)

In v0.3.1, `UI/LedgerFrame.lua` reached **1,368 lines** because it builds all core tabs, hosts Blizzard Settings, and directly wires `DiagramsTab`, `QuestSyncTab`, and `HeadHunter` filters/checkboxes.

### v0.4.0 Structural Split
1. **Decompose Core Tabs inside `UI/` (optional internal cleanup):**
   - `UI/LedgerFrame.lua` -> thin window shell, dynamic tab bar, shared widget helpers (`UI/Widgets.lua`), Blizzard Settings host (auto-rendering Core + registered Extension settings).
   - `UI/Tabs/MyHouseTab.lua`, `UI/Tabs/EnemiesTab.lua`, `UI/Tabs/AlliesTab.lua`, `UI/Tabs/NetworkModulesTab.lua`.
2. **Zero Extension Hardcoding in Core UI:**
   - **Tabs:** `Diagrams` and `Quest Sync` move out of `coreTabs` and register themselves via `FamilyLineAPI.RegisterMainTab`. `LedgerFrame` rebuilds or hides/shows tab buttons dynamically whenever `EXTENSION_REGISTERED` or `EXTENSION_TOGGLED` fires (even if an extension loads or toggles after `LedgerFrame` is first created).
   - **Enemy Families Catalog (`EnemiesTab`):** Discovers extra surnames, badges, filter buttons (like `WANTED Only`), and sort modes (like `WANTED`) strictly from `FamilyLineAPI` (`GetEnemyCatalogProviders`, `GetEnemyFilters`, `GetEnemySortModes`) — zero direct calls to `ns.HeadhunterAdapter`.
   - **Settings & Blizzard Options:** Renders Core checkboxes plus an **Extensions / Modules** section showing every registered extension with an Enable/Disable checkbox and any options registered via `FamilyLineAPI.RegisterSettingsOption`.
   - **Slash Commands (`Bootstrap.lua`):** Handles core commands (`/fl`, `help`, `inspect`, `status`, `house`, `rep`, `logkill`, `rate`, `sync`, `sos`, `ext`, `debug`, `lang`, `version`) and delegates unknown subcommands to `ns.Ext.DispatchSlashCommand(cmd, arg)` (removing hardcoded `hh` and `qsync` branches from `Bootstrap.lua`).
   - **Module Manager Subcommand (`/fl ext`):**
     - `/fl ext` or `/fl ext list` — lists installed extensions, versions, status (`ENABLED`/`DISABLED`), and category.
     - `/fl ext enable <extId>` / `/fl ext disable <extId>` — toggles runtime state immediately and persists to `FamilyLineDB.settings.disabledExtensions`.

---

## 4. Extension Slot Rendering Contract

Every UI host slot in `core-ui` MUST enforce:
1. **Enabled Check:** Skip any tab, Dossier section, context menu action, tooltip provider, filter, sort, or settings option whose `extId` is currently disabled.
2. **Fault Isolation (`pcall`):** Wrap every extension callback (`createFrame`, `onShow`, `shouldShow`, `render`, `onClick`, `predicate`) in `pcall`; log errors via `ns.Warn` without breaking Core UI rendering.
3. **Deterministic Ordering:** Render slots sorted by `(order ASC, registrationSeq ASC)`.
4. **Live Localization:** Re-resolve labels on `LOCALE_CHANGED` when a `locKey` or `getLabel` function is provided.

---

## 5. Boundaries & Non-Goals

- **MUST NOT** taint Blizzard secure unit frames or popups (use `Menu.ModifyMenu`, never hook `UnitPopup_ShowMenu`).
- **MUST NOT** directly call `ns.HeadhunterAdapter`, `ns.HeadhunterIngestor`, `ns.QuestSync`, `ns.QuestSyncTab`, or `ns.DiagramsTab` once v0.4.0 extraction completes.
- **MUST NOT** own business logic or data mutations (delegate to `House`, `Reputation`, `Sync`, `ChatChannel`).

---

## 6. Test Coverage

- `Tooltip.BuildLines`: enemy tier + weekly count + external intel `[WANTED]` badge; friendly verified/unlinked/allied/rival formatting; disabled provider skipped.
- `ContextMenu.ResolveContext` & `BuildMenuEntries`: friendly & enemy targets + extension action injection.
- `DossierFrame.BuildViewModel`: enemy & friendly view models, dynamic Dossier sections ordering & fault isolation.
- `Bootstrap.HandleSlashCommand`: core commands, `/fl ext list|enable|disable`, and extension slash command delegation.
