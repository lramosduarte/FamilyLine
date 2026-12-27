# FamilyLine — Master Product & Modular Architecture Specification

> **Status:** v0.6.0 Released — Modular Core (`FamilyLineAPI` v3), Character Allies with Safe Auto-Upgrade, Sworn Enemy Feuds, 2-Hop Allied Spotlight Diagrams & Per-Module `AGENTS.md` (678 Offline Tests Passing)  
> **Addon Name:** `FamilyLine` (Slash commands: `/fl`, `/familyline`, `/fc`; Sync prefix: `FamLn1`; Public API: `FamilyLineAPI` v3)  
> **Target Client:** World of Warcraft: Forever (`## Interface: 16001, 16002, 16003`, 12.0/Midnight UI engine)  
> **Default Language:** English (`enUS`) — core, docs, UI, and tests are 100% English; translations ship exclusively as optional satellite addons (`FamilyLine_Locale_*`).

---

## 1. Executive Summary

World of Warcraft: Forever introduces a native, region-wide **First Name + Surname** naming system for every character. **FamilyLine** turns surnames into a living social, kinship, and World PvP layer through a **lean, rock-solid Core** paired with **modular, installable & toggleable Extensions** developed in a single monorepo:

1. **Separate Family Houses, Verification & Kinship Relations:** Friend groups sharing a surname can found independent, invite/password-protected **Houses** (`Surname#XXXX`) with pure-Lua signed manifests, verified rosters, multiple co-founders (`PATRIARCH`), kinship relations (`Father`, `Brother`, `Son`, `Spouse`, `Cousin`, `Alt`, etc.), and inter-House diplomacy (`Allied`, `Neutral`, `Rival`).
2. **Dual-Axis Family Reputation:** Catalogs **opposite-faction families** (PvP aggression score, behavior tags, Weekly/Monthly/All-Time kill ledgers) and **same-faction Houses** (social trust score, tags, anti-brigading gates).
3. **CLEU-Free Tracker + Continuous 3-Ring P2P Gossip Sync:** Collects sightings, PvP outcomes, and encounters within WoW: Forever's 12.0/Midnight security boundaries and continuously synchronizes signed/deduplicated data across the faction over permitted channels (`WHISPER`, `GUILD`, `PARTY`, `RAID`, `INSTANCE_CHAT`) with zero external servers.
4. **Managed Family Chat Channel:** Auto-joined custom chat channel with password restoration, role/verification badges, denied-impostor suppression, `/fc`, and `/fl sos` broadcasts.
5. **Minimal Tooltip + Taint-Safe Family Dossier & Ledger Shell:** Keeps tooltips clean (1–2 lines) and adds right-click **"Inspect Family"** (`Menu.ModifyMenu`) for both friendly and enemy players, plus a tabbed Ledger host window.
6. **Modular Monorepo Extension Ecosystem (`FamilyLineAPI` v2):** Optional features—such as **Family Quest Sync (`QuestieDB`)**, **HeadHunter Intel (`HeadHunter_DB`)**, **Visual Diagrams**, **Locale Packs**, and future community/first-party features—live in isolated satellite folders (`FamilyLine_<Name>/`) with their own `.toc`, their own spec, and their own tests, communicating with Core **exclusively through `FamilyLineAPI`**.

---

## 2. Modular Architecture & Specification Map

To prevent complexity creep and keep every subsystem easy to reason about (for both humans and AI agents), FamilyLine is partitioned into **6 Core Modules** and **N Installable/Toggleable Extensions**.

Each module and extension owns a focused sub-specification that defines its **subcontext** (files, data schema, invariants, tests) and its exact **integration contract with Core**.

```mermaid
flowchart TB
  subgraph Core["FamilyLine Core Addon (Always Loaded)"]
    PS["platform-storage\nInit • ApiCompat • Database • Locales"]
    HC["houses-chat\nCrypto • House • ChatChannel • InvitePopup"]
    RT["reputation-tracker\nTracker • Reputation • Toast"]
    SYNC["p2p-sync\n3-Ring Mesh • FamLn1 • EXT Envelope"]
    UI["core-ui\nTooltip • ContextMenu • Dossier • Ledger Shell • Bootstrap"]
    EXT["extension-platform\nPublic Contract: FamilyLineAPI v2"]

    PS --> HC
    PS --> RT
    PS --> SYNC
    HC --> SYNC
    RT --> SYNC
    HC --> UI
    RT --> UI
    SYNC --> UI
    PS --> EXT
    HC --> EXT
    RT --> EXT
    SYNC --> EXT
    EXT --> UI
  end

  subgraph Extensions["Monorepo Satellite Extensions (.pkgmeta move-folders)"]
    QS["FamilyLine_QuestSync\nQuestieDB v7 • ChainSolver • QuestSyncTab"]
    HH["FamilyLine_HeadHunter\nHeadHunter_DB Read-Only • Ledger Contributor • WANTED"]
    DG["FamilyLine_Diagrams\nFamily Tree • Diplomacy & Feuds Canvas"]
    LOC["FamilyLine_Locale_*\nptBR & Future Language Packs"]
    FUT["Future Extensions\nFamilyLine_<Feature> (template.md)"]
  end

  QS -->|FamilyLineAPI only| EXT
  HH -->|FamilyLineAPI only| EXT
  DG -->|FamilyLineAPI only| EXT
  LOC -->|FamilyLineAPI only| EXT
  FUT -->|FamilyLineAPI only| EXT
```

### 2.1 Core Module Specifications (`specs/modules/`)

| Module | Spec Document | Primary Files | Role in Core |
| :--- | :--- | :--- | :--- |
| **Platform, Storage & Locales** | [specs/modules/platform-storage.md](modules/platform-storage.md) | `Init.lua`, `Core/ApiCompat.lua`, `Core/Database.lua`, `Locales/*` | Forever 12.0 safety, Secret Values, `CompactName`, SavedVariables, migrations, 35-day compaction, callback bus, i18n engine. |
| **Houses, Crypto & Chat** | [specs/modules/houses-chat.md](modules/houses-chat.md) | `Core/Crypto.lua`, `Core/House.lua`, `Core/ChatChannel.lua`, `UI/InvitePopup.lua` | Separate Houses, pure-Lua signing, roles, kinship relations, invite/password flows, diplomacy, Family Chat & SOS. |
| **Tracker & Reputation** | [specs/modules/reputation-tracker.md](modules/reputation-tracker.md) | `Core/Tracker.lua`, `Core/Reputation.lua`, `UI/Toast.lua` | CLEU-free passive scanner, PvP correlation, dual-axis scoring, Weekly/Monthly/All-Time ledgers, generic `EnemyLedgerContributor` hooks. |
| **3-Ring P2P Mesh Sync** | [specs/modules/p2p-sync.md](modules/p2p-sync.md) | `Core/Sync.lua` | `FamLn1` wire protocol, Adler-32 chunking, rate limiting, 3-ring gossip, and `EXT` envelope transport for extensions. |
| **Core UI Shell & Router** | [specs/modules/core-ui.md](modules/core-ui.md) | `UI/Tooltip.lua`, `UI/ContextMenu.lua`, `UI/DossierFrame.lua`, `UI/LedgerFrame.lua`, `Bootstrap.lua` | Tooltip, taint-safe right-click menu, Inspect-style Dossier, Main Ledger host shell, Blizzard Settings, `/fl` & `/fl ext` command router. |
| **Extension Platform (`FamilyLineAPI`)** | [specs/modules/extension-platform.md](modules/extension-platform.md) | `Core/ExtensionAPI.lua`, `.pkgmeta` | Public `FamilyLineAPI` v2 contract, enable/disable lifecycle, isolated storage/settings, UI/data/slash hooks, monorepo packaging. |

### 2.2 Extension Specifications (`specs/extensions/`)

| Extension | Addon Folder (Target v0.4.0) | Spec Document | Integration Surface |
| :--- | :--- | :--- | :--- |
| **Family Quest Sync** | `FamilyLine_QuestSync/` | [specs/extensions/questsync.md](extensions/questsync.md) | `OptionalDeps: QuestieDB, Questie`; uses `EXT` House sync, Main Tab, Dossier Section, `/fl qsync`, CharDB. |
| **HeadHunter Intel** | `FamilyLine_HeadHunter/` | [specs/extensions/headhunter.md](extensions/headhunter.md) | `OptionalDeps: HeadHunter`; read-only `HeadHunter_DB` indexer, `EnemyLedgerContributor`, `EnemyCatalogProvider`, `WANTED Only` filter/sort, Dossier Section, Tooltip intel, `/fl hh`. |
| **Visual Diagrams** | `FamilyLine_Diagrams/` | [specs/extensions/diagrams.md](extensions/diagrams.md) | Pure-Lua layout engine + `CreateLine()` canvas; uses read-only House/Diplomacy/Enemy queries, Main Tab, Dossier navigation. |
| **Locale Packs** | `FamilyLine_Locale_<xxXX>/` | [specs/extensions/locales.md](extensions/locales.md) | `FamilyLine_Locale_ptBR` (shipped) & future translations; uses `RegisterLocale` & `RegisterExtensionStrings`. |
| **New Extension Blueprint** | `FamilyLine_<Name>/` | [specs/extensions/template.md](extensions/template.md) | Standardized spec & contract checklist required before implementing any new extension. |

---

## 3. Target Platform Constraints (WoW: Forever `16001`–`16003`)

All Core modules and Extensions MUST obey WoW: Forever's 12.0/Midnight engine constraints (verified live in Phase 0):

| Capability | Verified Forever Behavior | Architectural Invariant |
| :--- | :--- | :--- |
| **External Network** | Forbidden (no HTTP/sockets in Lua sandbox). | 100% in-game P2P design. No external server required. |
| **Dual-Return Surnames** | `UnitName` / `UnitFullName` return `(firstName, surname)`. | Normalize character keys as `"FirstName Surname"` via `ApiCompat`; never key by first name alone. |
| **Sender Normalization** | `CHAT_MSG_ADDON` `sender` may arrive as `"Given Family"`, `"GivenFamily"`, or with `"-Realm"`. | Always match senders via `CompactName(name)` (strip `-Realm`, strip spaces, lowercase). |
| **Secret Values** | Sensitive unit/combat attributes may return opaque Secret Values. | Guard reads via `canaccessvalue(v)` / `issecretvalue(v)` in `Core/ApiCompat.lua`. |
| **Combat Log (`CLEU`)** | `COMBAT_LOG_EVENT_UNFILTERED` is blocked/restricted. | Passive nameplate/target/mouseover scanner + Honor/Kill/Death events + 1-click Toast. |
| **Addon Messaging (`CHANNEL`)** | `SendAddonMessage` on `"CHANNEL"` returns error **`7`**; `"WHISPER"` returns **`0`**. `AreOutgoingAddonChatMessagesRestricted()` returns `true` globally even when `WHISPER` works! | Restrict addon traffic strictly to `"WHISPER"`, `"GUILD"`, `"PARTY"`, `"RAID"`, `"INSTANCE_CHAT"`. Gate backoff on numeric return code (`0` = ok, `11` = lockdown) — never block on `AreOutgoingAddonChatMessagesRestricted()`. |
| **Home Server Sharding** | Characters belong to distinct home servers (`forever|<serverID>`). | Bridge automatically via `PARTY`/`RAID` and nameplate-triggered `WHISPER` gossip. |
| **Custom Chat Channels** | `JoinPermanentChannel` / `CHAT_MSG_CHANNEL` work normally; global `GetChannelRosterInfo` is `nil`. | Native custom channel for human Family Chat; `C_ChatInfo` / display channel APIs for roster discovery. |
| **Right-Click Unit Menus** | `Menu.ModifyMenu` is available and taint-safe. | Never hook legacy `UnitPopup_ShowMenu`; inject via `Menu.ModifyMenu`. |

---

## 4. Core Domain Overview (Summary)

Detailed algorithms, data structures, and invariants live in each Core module spec:

- **Houses, Diplomacy & Sworn Enemy Feuds ([houses-chat.md](modules/houses-chat.md)):** Independent same-faction Houses (`Surname#XXXX`), roles (`PATRIARCH` co-founders, `ELDER`, `MEMBER`), configurable verification policy (`LEADERS_ONLY` | `ANY_VERIFIED_MEMBER`), kinship relations (`Father`, `Mother`, `Brother`, `Sister`, `Son`, `Daughter`, `Spouse`, `Cousin`, `Uncle`, `Aunt`, `Grandparent`, `Alt`), pure-Lua SHA-256/HMAC manifest signing & password challenges, same-faction diplomacy (`ALLIED`, `NEUTRAL`, `RIVAL`), opposite-faction Sworn Enemy declarations (`SWORN_ENEMY` synced inside the signed manifest), 2-hop allied relation queries (`GetAlliedRelationsForTarget`), and managed Family Chat channel + `/fl sos`.
- **Dual-Axis Reputation & Tracker ([reputation-tracker.md](modules/reputation-tracker.md)):** Opposite-faction aggression score (`0–1000`, `Peaceful` -> `Nemesis`) + behavior tags (`KoS`, `Ganker`, `CorpseCamper`, `Pack`, `FairDuelist`, `Peaceful`) + Weekly/Monthly/All-Time kill ledgers with 60s witness dedup and 35-day compaction. Same-faction trust score (`-1000..+1000`, `Infamous` -> `Revered`) + social tags + 1-rating-per-author + 72h proof-of-encounter gate.
- **3-Ring P2P Sync ([p2p-sync.md](modules/p2p-sync.md)):** Ring 1 (`WHISPER` to House & Allies), Ring 2 (`GUILD`/`PARTY`/`RAID` digest `HELLO`), Ring 3 (continuous out-of-combat peer `WHISPER` gossip), 210-byte Adler-32 chunking, token-bucket throttling, and `EXT` envelope routing for extensions.
- **Core UI Shell ([core-ui.md](modules/core-ui.md)):** Minimal 1–2 line Tooltip, taint-safe right-click Family Dossier (friendly & enemy), main Ledger host window (`My House`, `Enemy Families`, `Faction & Allies`, `Network & Modules` + dynamic extension tabs), Blizzard Settings host, and `/fl` slash router.

---

## 5. Extension & Monorepo Design Principles (`FamilyLineAPI` v2)

Full contract documented in [specs/modules/extension-platform.md](modules/extension-platform.md).

1. **Monorepo-First, Installable as Sibling Addons:**
   - First-party extensions live as top-level directories (`FamilyLine_QuestSync/`, `FamilyLine_HeadHunter/`, `FamilyLine_Diagrams/`, `FamilyLine_Locale_ptBR/`) with their own `.toc` (`## Dependencies: FamilyLine`) and `.pkgmeta` `move-folders` entries.
   - Players installing from CurseForge / WowUp / GitHub Releases get the standard bundle automatically, and can still enable/disable or uninstall individual modules in WoW's AddOn list OR live in-game via `/fl ext` / Settings.
2. **Strict Boundary (`FamilyLineAPI` Only):**
   - Extensions NEVER touch Core's private `ns` table or mutate Core SavedVariables directly.
   - Core NEVER hardcodes extension names (`headhunter`, `questsync`, `diagrams`, etc.) inside `Core/*`, `UI/*`, or `Bootstrap.lua`.
3. **Two-Level Toggle & Fault Isolation:**
   - Every registered hook (`MainTab`, `DossierSection`, `ContextMenuAction`, `TooltipProvider`, `ExternalIntelProvider`, `EnemyLedgerContributor`, `EnemyCatalogProvider`, `EnemyFilter`, `EnemySortMode`, `SettingsOption`, `SlashCommand`, `SyncHandler`) is tagged with `extId`, skipped when disabled, and wrapped in `pcall`.
4. **Namespaced Extension Storage:**
   - `FamilyLineDB.extensions[extId]` (account) and `FamilyLineCharDB.extensions[extId]` (character), plus `FamilyLineDB.settings.extensionSettings[extId]` and `FamilyLineDB.settings.disabledExtensions[extId]`.
5. **Isolated Subcontext & Tests:**
   - Every new feature or integration MUST start with a spec copied from [specs/extensions/template.md](extensions/template.md) and its own deterministic test suite (`Tests/test_<ext>.lua` orchestrated by `Tests/run_tests.lua`).

---

## 6. Target Repository Layout (v0.4.0 Modular Monorepo)

```text
FamilyLine/
  AGENTS.md
  .pkgmeta                          # Core + move-folders for all monorepo satellite addons
  FamilyLine.toc                    # Lean Core manifest (no OptionalDeps needed for extracted bridges)
  Init.lua
  Bootstrap.lua
  Locales/
    Locale.lua
    enUS.lua
  Core/
    ApiCompat.lua
    Database.lua
    Crypto.lua
    House.lua
    ChatChannel.lua
    Reputation.lua
    Tracker.lua
    Sync.lua
    ExtensionAPI.lua                # FamilyLineAPI v2
  UI/
    Widgets.lua                     # Shared frame/button/checkbox helpers (optional split)
    Toast.lua
    InvitePopup.lua
    Tooltip.lua
    ContextMenu.lua
    DossierFrame.lua
    LedgerFrame.lua                 # Core shell + dynamic Extension Tabs & Modules settings
    Tabs/                           # Optional clean split of core LedgerFrame tabs
      MyHouseTab.lua
      EnemiesTab.lua
      AlliesTab.lua
      NetworkModulesTab.lua
  FamilyLine_QuestSync/             # Satellite extension addon (QuestieDB v7 + ChainSolver)
  FamilyLine_HeadHunter/            # Satellite extension addon (HeadHunter_DB read-only bridge)
  FamilyLine_Diagrams/              # Satellite extension addon (Family Tree & Diplomacy Canvas)
  FamilyLine_Locale_ptBR/           # Satellite locale pack (already live)
  specs/
    specs.md                        # Master architecture & spec index (this file)
    modules/                        # 6 Core module sub-specs
    extensions/                     # Per-extension sub-specs + template.md
  Tests/
    run_tests.lua                   # Suite runner loading core & per-extension test modules
    test_core_*.lua                 # Core module tests
    test_ext_*.lua                  # Per-extension isolated tests
```

---

## 7. Pre-Implementation API Smoke Tests (Phase 0 Gate — Completed)

Verified live on **WoW: Forever `1.60.1`** (`build 71619`, `toc 16001`, `WOW_PROJECT_ID = 18`, `GetRealmName() == ""`):

| # | Check | Verified Live Result |
| :--- | :--- | :--- |
| **1** | **Dual-Return Surname & Secret Values** | `UnitName`/`UnitFullName` return `(firstName, surname)` even in combat (`sec = false`, `acc = true`). `issecretvalue`, `canaccessvalue`, `issecrettable`, `C_Secrets` exist. Cross-home-server GUIDs confirmed (`Player-6934`, `Player-6798`, `Player-6924`). |
| **2** | **Addon Whisper & `CHANNEL` Block** | `SendAddonMessage` on `"WHISPER"` -> `0` (Success), delivered `CHAT_MSG_ADDON`. `"CHANNEL"` (General & custom) -> `7` (Blocked). `AreOutgoingAddonChatMessagesRestricted()` returns `true` globally even while `WHISPER` succeeds — do not gate on it. |
| **3** | **Right-Click Context Menus** | `Menu.ModifyMenu` registers cleanly without taint on `MENU_UNIT_ENEMY_PLAYER` and `MENU_UNIT_PLAYER`. |
| **4** | **Custom Channel API** | `JoinPermanentChannel`, `SetChannelPassword`, `LeaveChannelByName`, `SetSelectedDisplayChannel`, `GetChannelDisplayInfo` work. Global `GetChannelRosterInfo` is `nil`. |
| **5** | **QuestieDB Contract** | `GetLibQuestieDB(7, "FamilyLine")` verified live (`Quest.GetAll`, `Npc.name`, `C_Map.GetAreaInfo`). |
| **6** | **HeadHunter Runtime Schema** | `HeadHunter_DB` (`schemaVersion = 7`) verified live under `homes["forever|6934"]` with `reports`, `enemies`, `posters`, `justice`, `deaths`. |
| **7** | **Communities & SavedVariables** | `C_Club` active; `SavedVariables` persisted cleanly across `/reload`. |

---

## 8. Phased Roadmap

### Completed Phases (v0.1.0 – v0.3.1)
| Phase | Scope | Status |
| :--- | :--- | :--- |
| **Phase 0** | Live WoW: Forever `16001` API verification probe | Done |
| **Phase 1** | Core foundation (`ApiCompat`, `Database`, `Locale`, `ExtensionAPI` v1, CI, tests) | Done |
| **Phase 2** | Separate Houses, pure-Lua Crypto, kinship relations, invite/password flows, Family Chat | Done |
| **Phase 3** | CLEU-free Tracker, dual-axis Reputation engine, 35-day compaction, post-death Toast | Done |
| **Phase 4** | Continuous 3-ring P2P mesh sync (`FamLn1`, Adler-32 chunking, throttle, `EXT` transport) | Done |
| **Phase 5** | Core UI (`Tooltip`, `ContextMenu`, `DossierFrame`, `LedgerFrame`, Blizzard Settings) | Done |
| **Phase 6** | Built-in `QuestieDB` Quest Sync & `HeadHunter` Intel + `FamilyLine_Locale_ptBR` satellite | Done |
| **Phase 7** | Visual Diagrams (`Family Tree` & `Diplomacy & Feuds` canvas) | Done |

### Modularization Phases (v0.4.0 — Completed)
All phases passed `luajit Tests/run_tests.lua` (620 passed, 0 failed) with idempotent `FamilyLineDB` v1->v2 migration:

| Phase | Scope | Status |
| :--- | :--- | :--- |
| **Phase 8A** | **`FamilyLineAPI` v2 & Core Decoupling** (`ExtensionAPI` v2, DB v1->v2 migration, `EnemyLedgerContributor`, `EnemyCatalogProvider`, `EnemyFilter`, `EnemySortMode`, `RegisterSettingsOption`, `RegisterSlashCommand`, `/fl ext`, dynamic Modules UI, generic P2P anti-flood) | Done |
| **Phase 8B** | **Extract `FamilyLine_Diagrams`** (`FamilyLine_Diagrams/` satellite addon + `.pkgmeta` + `Tests/test_ext_diagrams.lua`) | Done |
| **Phase 8C** | **Extract `FamilyLine_HeadHunter`** (`FamilyLine_HeadHunter/` satellite addon + `.pkgmeta` + `Tests/test_ext_headhunter.lua`) | Done |
| **Phase 8D** | **Extract `FamilyLine_QuestSync`** (`FamilyLine_QuestSync/` satellite addon + `.pkgmeta` + `Tests/test_ext_questsync.lua`, removed legacy `Integrations/`) | Done |
| **Phase 8E** | **Modular Test Suite & Packaging Verification** (Core-only + Full-bundle + live enable/disable toggle + locale parity + `.pkgmeta` verification) | Done |

### Future Candidate Extensions (Backlog — Spec First via `specs/extensions/template.md`)
- **`FamilyLine_Professions` / `FamilyLine_Alts`:** Shared House crafting & alt profession directory synced over `EXT` (`SendToHouse`).
- **`FamilyLine_Calendar`:** House event scheduling (dungeons, World PvP defense, quest nights) synced via `EXT`.
- **`FamilyLine_PvPAlerts`:** Opt-in sound/banner alerts when a `Nemesis` or `WANTED` enemy surname appears on nearby nameplates.
- **Additional Locale Packs (`FamilyLine_Locale_esES`, `esMX`, `deDE`, `frFR`):** Community or first-party satellite language packs.
