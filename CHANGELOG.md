# Changelog

All notable changes to **FamilyLine** are documented in this file.

## [0.6.0] - 2026-12-27

### Added
- **Character-Based Allies, Automatic Family Grouping & Safe Verification Auto-Upgrade:**
  - Leaders can now mark **any friendly player (`FirstName Surname`)** as `ALLIED` or `RIVAL`—even if they have not installed FamilyLine or founded a House yet—via right-click → **Inspect Family** → **Set Allied**, the new one-click **`Target`** button on the **Allies** tab, or `/fl house ally|rival|neutral <FirstName Surname | HouseId>`.
  - Pre-House character allies (`char:<FirstName> <Surname>`, signed inside the House manifest) are automatically **grouped by surname** in both the **Allies** tab and **`FamilyLine_Diagrams` (`Diplomacy & Feuds`)**, displaying tracked contact names.
  - **Safe Auto-Upgrade (`ReconcileCharacterDiplomacyForHouse`):** As soon as a verified House manifest arrives containing that exact character as a verified member, the alliance/rivalry automatically upgrades to the **Verified House (`HouseId`)** and cleans up the temporary `char:` entry—while ignoring unrelated namesake Houses that do not include that character.
  - **Tooltips:** Show `[Allied Contact]` / `[Rival Contact]` for marked pre-House characters, `(Unverified - Allied Family)` for unverified namesakes, and automatically upgrade to `[Verified - Allied]` once verified.

## [0.5.0] - 2026-12-27

### Added
- **Sworn Enemy Feuds (`SWORN_ENEMY`) & 2-Hop Allied Intelligence (`FamilyLineAPI` v3):**
  - Leaders (`PATRIARCH`/`ELDER`) can now declare opposite-faction families as **`SWORN_ENEMY`** via `/fl house feud <Surname> [sworn|clear]`, the Enemy **Family Dossier** (`Sworn Enemy` / `Clear Feud`), or the **Diplomacy & Feuds** quick action button. Declarations are signed inside the House manifest (`enemy:<surnameKey>`) and synced across peers over `FamLn1` with full wire compatibility.
  - Added `House.GetAlliedRelationsForTarget` (and `FamilyLineAPI` v3 facade methods `IsHouseLeader`, `SetHouseDiplomacy`, `SetEnemyFeud`, `GetEnemyFeud`, `GetHouseEnemyFeuds`, `GetAlliedRelationsForTarget`) to discover 2-hop relations across Allied Houses (`SWORN_ENEMY`, recent `ATTACKED_ALLY` kills, and same-faction `RIVAL`/`ALLIED` links).
  - Enemy unit **Tooltips** now display `[SWORN ENEMY]` for your own House feuds and `"Sworn Enemy of Allied: <House>"` when an Allied House declared them as a Sworn Enemy.
- **`FamilyLine_Diagrams` — Diplomacy Filters & 2-Hop Spotlight Search:**
  - Added quick filter buttons in `Diplomacy & Feuds`: **`All`**, **`Allies`** (includes known Neutral same-faction Houses so the map is never empty), **`Enemies`**, and **`Feuds`** (Sworn Enemies of your House and Allied Houses).
  - Added a live **Search** box (`BuildFocusedRelationshipLayout`) that switches the canvas into a 3-column **2-Hop Spotlight Graph** (`Your House` → `Bridging Allied Houses` → `Searched Target`), showing whether a searched family is a Sworn Enemy or Rival of your Allies, with a quick mark action for House leaders.
- **Per-Module `AGENTS.md` Context Hierarchy:** Added dedicated `AGENTS.md` files inside `Core/`, `UI/`, `FamilyLine_Diagrams/`, `FamilyLine_HeadHunter/`, `FamilyLine_QuestSync/`, and `FamilyLine_Locale_ptBR/` (excluded from release zips via `.pkgmeta`).

## [0.4.2] - 2026-12-27

### Fixed
- **Family Tree Diagram Layout (`FamilyLine_Diagrams`):**
  - Paired the House Founder and their `Spouse`/`Wife`/`Husband` side-by-side in the center of the core row with a clean gold link instead of scattering them alphabetically.
  - Placed co-Patriarchs, siblings, and other same-generation members on a dedicated sub-row below (with balanced 2-row spacing and 5-per-row wrapping) so relationship lines fan out cleanly without piercing horizontally through unrelated cards.
  - Added Portuguese kinship synonyms (`Esposa`, `Marido`, `Pai`, `Mãe`, `Filho`, `Filha`, `Irmão`, `Irmã`, `Avô`, `Avó`, etc.) and `relatedTo` context in card hover tooltips.

## [0.4.1] - 2026-12-27

### Fixed
- **Accidental Self-Demotion Protection (My House Roster):**
  - Hid the inline one-click role button on your own character's row in *My House* (preventing an accidental self-demotion when promoting another member re-sorts the roster) and guarded `CycleMemberRole` with `SELF_ROLE_PROTECTED`.
  - Added native Blizzard confirmation popups (`StaticPopup_Show`) before promoting a member to **`PATRIARCH`**, demoting a **`PATRIARCH`**, or removing a member (`X`).
- **Signing-Key Patriarch Recovery:**
  - Added **`/fl house reclaim`** and an automatic **`Reclaim Patriarch` / `Recuperar Patriarca`** button in *My House* for any verified member holding the House's valid local signing key who lost their `PATRIARCH` role.

## [0.4.0] - 2026-12-27

### Added
- **Modular Core & Monorepo Satellite Extensions (`FamilyLineAPI` v2):**
  - Expanded `FamilyLineAPI` to **v2** (`API_VERSION = 2`) with extension lifecycle (`onEnable`/`onDisable`), runtime enable/disable toggling, isolated account/character storage (`GetExtensionDB`/`GetExtensionCharDB`), dynamic settings options (`RegisterSettingsOption`), read-only Core query facade, generic enemy hooks (`RegisterEnemyLedgerContributor`, `RegisterEnemyCatalogProvider`, `RegisterEnemyFilter`, `RegisterEnemySortMode`), dynamic slash subcommands (`RegisterSlashCommand`), and extension localization strings (`RegisterExtensionStrings`).
  - Added **`/fl ext [list|enable <id>|disable <id>]`** slash command and live **Installed Modules** / **Extension Settings** controls in `/fl` → `Network` and Blizzard `Options > AddOns > FamilyLine`.
  - Added per-module and per-extension specifications (`specs/modules/*.md`, `specs/extensions/*.md`, `specs/extensions/template.md`) for clean subcontext isolation.
- **Bundled Optional Satellite Addons (`.pkgmeta` `move-folders`):**
  - **`FamilyLine_Diagrams`:** Extracted interactive **Family Tree** and **Diplomacy & Feuds** canvas (`LayoutEngine.lua` + `DiagramsTab.lua`) into an independent optional addon.
  - **`FamilyLine_HeadHunter`:** Extracted strictly read-only in-memory `HeadHunter_DB` outlaw/bounty bridge into an independent optional addon using `FamilyLineAPI` v2 hooks.
  - **`FamilyLine_QuestSync`:** Extracted House quest comparison and `QuestieDB` v7 recursive prerequisite catch-up solver into an independent optional addon.

### Changed
- **Core Decoupling & Schema v2 Migration:**
  - Removed all hardcoded extension references and `OptionalDeps` from `FamilyLine` Core (`Core/Reputation.lua`, `Core/Sync.lua`, `UI/LedgerFrame.lua`, `UI/Tooltip.lua`, `Bootstrap.lua`, `FamilyLine.toc`).
  - Generalized P2P anti-flood protection in `Core/Sync.lua` so all external extension-ingested PvP events stay local-only by default.
  - Added automatic, idempotent **SavedVariables v1 → v2 migration** preserving existing `HeadHunter` tooltip preferences and `QuestSync` snapshots seamlessly.
- **Modular Offline Test Suite:** Expanded offline LuaJIT test suite to **620 passing assertions** covering Core-only mode, isolated extension `.toc` suites (`Tests/test_ext_*.lua`), live runtime toggling, v1→v2 migration, `.pkgmeta` packaging, and `enUS`/`ptBR` parity.

## [0.3.1] - 2026-12-26

### Removed
- **Compliance Cleanup:** Removed the in-game tip/support tab, popup card, Mailbox auto-fill, and README solicitation section to stay strictly compliant with game rules.

## [0.3.0] - 2026-12-25

### Added
- **100% UI Management (Zero Slash Commands Required):**
  - **My House Roster Controls:** Inline per-member **Role** cycle (`MEMBER` → `ELDER` → `PATRIARCH`), one-click **Rel** edit pre-fill, **Remove (`X`)** button, **Set Rel** & **Deny** action buttons, plus roster pagination for large Houses.
  - **Enemies Quick PvP Logger:** Built-in **Log PvP Kill** bar on the `Enemies` tab with a one-click **Target** auto-fill button and tag cycler (`Ganker` / `KoS` / `FairDuelist` / `Pack`) replacing `/fl logkill`.
  - **Allies Inline Diplomacy:** One-click inline diplomacy cycle (`NEUTRAL` → `ALLIED` → `RIVAL`) on every same-faction House row, a direct `House ID` diplomacy bar, and full 3-state diplomacy cycling in the Family Dossier.
  - **Settings Checkboxes & Blizzard `Options > AddOns` Panel:** Added checkboxes for Unverified Tooltip, HeadHunter `[WANTED]` Tooltip, and Debug Logging, plus **Scan HeadHunter** button on the `Network` tab and a native Blizzard Settings canvas category (`FamilyLine`).
  - Full `enUS` and `ptBR` localization parity for all new controls.

## [0.2.0] - 2026-12-25

### Added
- **Internationalization & Brazilian Portuguese Language Pack (`FamilyLine_Locale_ptBR`):**
  - Externalized all core UI frames (`LedgerFrame`, `DossierFrame`, `DiagramsTab`, `QuestSyncTab`, `Tooltip`, `ContextMenu`, `Toast`, `InvitePopup`) into `Locales/enUS.lua` with instant live UI refresh (`LOCALE_CHANGED`).
  - Added a one-click **Language** switcher button in `/fl` → `Network` (cycles `Auto (Client)` and all installed language packs).
  - Shipped optional satellite companion addon **`FamilyLine_Locale_ptBR`** (packaged automatically alongside `FamilyLine` via `.pkgmeta` `move-folders`) with 100% key and format-placeholder parity verified by automated tests.
- **Interactive Visual Diagrams (`/fl` → Diagrams — Phase 7):**
  - **Family Tree:** Generational kinship layout (`Grandparent` → `Father`/`Mother` → `Founder`/`Spouse`/`Brother`/`Sister` → `Son`/`Daughter`) with automatic `Alt` grouping onto main cards and clickable `CreateLine()` node graph.
  - **Diplomacy & Feuds Map:** Center Hub for your House connected to `Allied` (cyan), same-faction `Rival` (orange), and top hostile Enemy Families (red, scaled by weekly kills + HeadHunter `[WANTED]`).
- **Live House Invite Popup & Password Join UI:** Incoming `WHISPER` invite popup (`Accept Invite` / `Decline`), `"Join Existing House (Password)"` form, dynamic Pending Requests `Approve`/`Reject` bar, and Adler-32 verified **House Key Backup / Restore** (`FLK1;...`).
- **Quest Sync Member Switcher:** Clickable member buttons on the `Quest Sync` tab to switch between multiple synced House members.

## [0.1.0] - 2026-12-25

### Added
- **Separate Family Houses & Verification:** Found independent Houses per surname (`<Surname>#XXXX`) with co-founders (`PATRIARCH`), `ELDER`, and `MEMBER` roles, configurable verification policy (`LEADERS_ONLY` / `ANY_VERIFIED_MEMBER`), kinship relations (`Father`, `Mother`, `Brother`, `Sister`, `Son`, `Daughter`, `Spouse`, `Cousin`, `Uncle`, `Aunt`, `Grandparent`, `Alt`), optional invite password challenge (pure-Lua SHA-256/HMAC), signed manifests, and impostor suppression (`DENIED`).
- **Native Family Chat Channel & PvP SOS:** Auto-join custom House channel with automatic chat-frame subscription, leader password restore on login, `[Patriarch]`/`[Elder]`/`[Verified]` chat badges, `/fc <message>` shortcut, and `/fl sos` alerts with zone & coordinates (relayed to Allied Houses).
- **Dual-Axis Family Reputation:**
  - *Opposite Faction (PvP):* Aggression bar (`0..1000`, `Peaceful` -> `Nemesis`), qualitative tags (`KoS`, `Ganker`, `CorpseCamper`, `Pack`, `FairDuelist`, `Peaceful`), and **Weekly / Monthly / All-Time** kill ledgers (Faction + My House).
  - *Same Faction (Social & Diplomacy):* Trust bar (`-1000..+1000`, `Infamous` -> `Revered`), 1 active rating per author, 72h proof-of-encounter anti-brigading gate, and House Diplomacy (`ALLIED` / `NEUTRAL` / `RIVAL`).
- **CLEU-Free Tracker & 1-Click PvP Toast:** 12.0/Forever-safe passive unit scanner (Secret-Value guarded), honor/kill & death correlation, and 8s auto-dismissing post-death confirmation toast.
- **Continuous 3-Ring P2P Mesh Sync:** Chunked Adler-32 protocol (`FamLn1`) over `WHISPER`, `GUILD`, `PARTY`, and `RAID` with combat/lockdown/throttle backoff and rolling peer gossip (never uses blocked `"CHANNEL"` addon messages).
- **UI Layer:** Minimal unit tooltip (`TooltipDataProcessor`), taint-safe right-click **"Inspect Family"** menu (`Menu.ModifyMenu`, works on hostile players), Inspect-style **Family Dossier**, and 5-tab **Main Ledger** (`/fl`) with Enemy Families pagination and 5 sort modes (`Kills`, `Recent`, `Score`, `WANTED`, `A-Z`).
- **Built-in Auto-Detected Integrations (`OptionalDeps`):**
  - **HeadHunter - Wanted: Dead or Alive:** Zero-duplication in-memory read-only rollup of outlaw ranks, `Bully`/`Pack` badges, active bounties, `[WANTED]` tooltip badges, `WANTED Only` filter, and Dossier intel.
  - **Questie / QuestieDB (Contract v7):** House-scoped active quest sync and recursive prerequisite catch-up chain solver (`preQuestSingle` OR shortest-branch, `preQuestGroup` AND, cycle guard, level/race/class checks, NPC & zone hints).
- **Extension System (`FamilyLineAPI`):** Public contract for optional satellite locale packs (`FamilyLine_Locale_*`) and third-party plugins.
