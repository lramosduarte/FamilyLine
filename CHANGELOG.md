# Changelog

All notable changes to **FamilyLine** are documented in this file.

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
  - Externalized all core UI frames (`LedgerFrame`, `DossierFrame`, `DiagramsTab`, `QuestSyncTab`, `Tooltip`, `ContextMenu`, `Toast`, `InvitePopup`, `SupportPopup`) into `Locales/enUS.lua` with instant live UI refresh (`LOCALE_CHANGED`).
  - Added a one-click **Language** switcher button in `/fl` → `Network` (cycles `Auto (Client)` and all installed language packs).
  - Shipped optional satellite companion addon **`FamilyLine_Locale_ptBR`** (packaged automatically alongside `FamilyLine` via `.pkgmeta` `move-folders`) with 100% key and format-placeholder parity verified by automated tests.
- **Interactive Visual Diagrams (`/fl` → Diagrams — Phase 7):**
  - **Family Tree:** Generational kinship layout (`Grandparent` → `Father`/`Mother` → `Founder`/`Spouse`/`Brother`/`Sister` → `Son`/`Daughter`) with automatic `Alt` grouping onto main cards and clickable `CreateLine()` node graph.
  - **Diplomacy & Feuds Map:** Center Hub for your House connected to `Allied` (cyan), same-faction `Rival` (orange), and top hostile Enemy Families (red, scaled by weekly kills + HeadHunter `[WANTED]`).
- **Live House Invite Popup & Password Join UI:** Incoming `WHISPER` invite popup (`Accept Invite` / `Decline`), `"Join Existing House (Password)"` form, dynamic Pending Requests `Approve`/`Reject` bar, and Adler-32 verified **House Key Backup / Restore** (`FLK1;...`).
- **Quest Sync Member Switcher:** Clickable member buttons on the `Quest Sync` tab to switch between multiple synced House members.
- **Support Tab & Happy-Moment Tip Card:** Dedicated `/fl` → `Support` tab (`/fl support`), one-click **Fill in Mailbox** button (`Golddigger Tips` on WoW: Forever PvP), and a non-intrusive out-of-combat Support Card after 5+ uses with **Remind Later (14d)** and **Don't Show Again**.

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
