<p align="center">
  <img src="Media/icon.png" alt="FamilyLine Icon" width="128" height="128" />
</p>

# FamilyLine

**FamilyLine** is a zero-dependency, 100% in-game **Family Houses, Kinship Verification, Dual-Axis PvP & Same-Faction Reputation, Family Chat, and P2P Gossip Sync** addon built specifically for **World of Warcraft: Forever (`1.60.x` / Interface `16001+`)** on official Blizzard servers.

World of Warcraft: Forever gives every character a native **First Name + Surname**. **FamilyLine** turns surnames into a living social, kinship, and World PvP reputation network—complete with automatic, zero-setup integrations for **HeadHunter** and **Questie / QuestieDB**.

---

## Features

- **Separate Family Houses & Member Verification (Anti-Impostor):**
  - Multiple independent friend groups sharing a common surname can each found their own **House** (`Surname#XXXX`) without colliding with unrelated namesakes.
  - Supports **multiple co-founders (`PATRIARCH`)**, **`ELDER`** officers, and **`MEMBER`** roles, plus configurable verification permission policies (**Leaders Only** or **Any Verified Member**).
  - Tag every verified relative with **Kinship Relations** (`Father`, `Mother`, `Brother`, `Sister`, `Son`, `Daughter`, `Spouse`, `Cousin`, `Uncle`, `Aunt`, `Grandparent`, `Alt`, or custom labels linked to a specific relative).
  - Optional **House Invite Password** (pure-Lua SHA-256/HMAC challenge—passwords never travel in cleartext) with **Approval** or **Auto-Approve** join modes, plus explicit **Denied / Impostor** marking.
- **Managed Family Chat Channel & PvP SOS:**
  - Automatically joins your House's custom chat channel, subscribes your default chat frame, and restores the channel password whenever a leader logs in.
  - Displays crisp **`[Patriarch]`**, **`[Elder]`**, and **`[Verified]`** chat badges while suppressing messages from denied impostors.
  - Quick **`/fc <message>`** Family Chat shortcut and **`/fl sos`** PvP backup broadcast (includes enemy target, level, class, surname, zone, and coordinates—and relays automatically to **Allied Houses**).
- **Opposite-Faction PvP Reputation & Kill Ledger:**
  - Tracks enemy surnames with a **0–1000 Aggression Bar** (`Peaceful` → `Neutral` → `Opportunistic` → `Hostile` → `Aggressive (KoS)` → `Nemesis`) and qualitative behavior tags (`KoS`, `Ganker`, `CorpseCamper`, `Pack`, `FairDuelist`, `Peaceful`).
  - Full **Weekly / Monthly / All-Time** kill ledgers separating **Faction-wide kills** and **Kills against your House**, with 60-second witness deduplication and 35-day automatic compaction into All-Time totals.
- **Same-Faction Trust & House Diplomacy:**
  - Social Trust bar (`-1000` to `+1000`, `Infamous` → `Revered`) with qualitative tags (`HelpedWPvP`, `ReliableDungeon`, `FairTrader`, `Helpful`, `Griefer`, `NinjaLoot`, `Leaver`, `Toxic`).
  - Anti-brigading safeguards: **1 active rating per author**, confidence damping, and a **72-hour proof-of-encounter gate** (group, trade, or proximity).
  - Inter-House Diplomacy (**`Allied`**, **`Neutral`**, **`Rival`**) highlighted directly in tooltips and Dossiers.
- **Minimal Tooltip & Taint-Safe Right-Click Inspect-Style Dossier:**
  - Keeps unit tooltips clean and readable (`TooltipDataProcessor`): enemy qualitative label + weekly kills (and `[WANTED]` when HeadHunter detects an active outlaw), or friendly House verification, diplomacy, and kinship.
  - Adds **"Inspect Family"** via **`Menu.ModifyMenu`** (no taint!) to right-click menus—including **hostile targets** (`MENU_UNIT_ENEMY_PLAYER`), where Blizzard's native Inspect does not work.
- **CLEU-Free Tracker & 1-Click Post-Death Toast:**
  - Built natively for WoW: Forever's 12.0/Midnight security boundaries (no `COMBAT_LOG_EVENT_UNFILTERED`, full Secret-Value guards).
  - Correlates nearby hostiles and level gaps on PvP death and displays a compact 8-second **1-click Toast** (`Fair Fight` | `Gank / KoS` | `Ignore`).
- **Continuous 3-Ring P2P Mesh Sync (No External Server Needed):**
  - Propagates signed House manifests, PvP events, social ratings, SOS alerts, and extension messages over permitted channels (`WHISPER`, `GUILD`, `PARTY`, `RAID`) using 210-byte Adler-32 chunked framing and automatic lockdown/throttle backoff.
- **Modular Monorepo Extensions (`FamilyLineAPI` v2 — Bundled & Toggleable):**
  - Ships as a lean **Core** (`FamilyLine`) plus bundled optional satellite addons that you can toggle live in-game (`/fl ext` or **Installed Modules** in Settings) or enable/disable in WoW's AddOns list:
  - **`FamilyLine_HeadHunter` (HeadHunter - Wanted: Dead or Alive):** Strictly read-only in-memory rollup of `HeadHunter_DB` reports, outlaw ranks (`Ganker` → `Dead or Alive`), `Bully`/`Pack` badges, active bounties, `[WANTED]` tooltip badges, Dossier intel, and the **`WANTED Only`** filter.
  - **`FamilyLine_QuestSync` (Questie / QuestieDB Contract v7):** Syncs active quests among verified members of your House and recursively traverses `preQuestSingle` (OR shortest branch) and `preQuestGroup` (AND) graphs to generate an ordered **Catch-Up Checklist** (with starter NPC and zone).
  - **`FamilyLine_Diagrams` (Interactive Visual Diagrams — `/fl` → Diagrams):**
    - **Family Tree:** Automatically arranges verified relatives by generation (`Grandparent` → `Father`/`Mother` → `Founder`/`Spouse`/`Brother`/`Sister` → `Son`/`Daughter`), groups `Alt` characters onto their main's card (`+N Alt`), and connects kinship edges with native WoW `CreateLine()` graphics—click any card to open its Dossier.
    - **Diplomacy & Feuds Map (Filterable + 2-Hop Spotlight Search):** Filter by **All**, **Allies** (including Neutral Houses), **Enemies**, or **Feuds**, or search any surname/House to open a 3-column **2-Hop Spotlight Graph** showing whether the searched family is a **Sworn Enemy** or **Rival** of your Allied Houses—plus a quick leader action to declare or clear Sworn Enemies.
  - **`FamilyLine_Locale_*`:** Ships in **English (`enUS`)** by default with optional satellite language packs (`FamilyLine_Locale_ptBR`) and a stable public **`FamilyLineAPI` v2** contract for future plugins.

---

## Screenshots

### My House Management (`/fl` → My House)
Found or rename your House, configure your Family Chat channel and password, set invite passwords and verification policies (`Leaders Only` or `Any Verified Member`), verify relatives with kinship labels (`Brother`, `Son`, `Spouse`, `Alt`), and trigger PvP SOS alerts in one click.

![My House Management](screenshots/familypage.png)

### Enemy Families Catalog (`/fl` → Enemy Families)
Browse thousands of opposite-faction surnames cleanly with **pagination**, live search, **Weekly / Monthly / All-Time** windows, **5 sort modes** (`Kills`, `Recent`, `Score`, `WANTED`, `A-Z`), and a **`WANTED Only`** filter powered automatically by HeadHunter when installed. Click any row to open its **Family Dossier**.

![Enemy Families Paginated Catalog](screenshots/enemyfamilies.png)

### Faction & Allies (`/fl` → Faction & Allies)
Track same-faction Houses, filter by **All**, **Allied**, **Trusted**, or **Rival**, review verified member counts and social trust tiers, and click any House to open its Dossier or adjust diplomacy.

![Faction and Allies Directory](screenshots/allies.png)

### Family Quest Sync & Catch-Up Chains (`/fl` → Quest Sync)
Automatically detects **QuestieDB (v7)** to sync active quests with verified members of your House and generate an ordered prerequisite **Catch-Up Checklist** showing exactly which quests (and starter NPCs/zones) you need to pick up to match your family member.

![Family Quest Sync with QuestieDB](screenshots/questsync.png)

### Network & Radar (`/fl` → Network & Radar)
Monitor 3-ring P2P sync peers, packet stats, auto-detected optional integrations (`QuestieDB`, `HeadHunter`), trigger manual sync or target inspection, and view the recent activity log.

![Network and Radar Status](screenshots/sync.png)

---

## Quick Start

1. Type **`/fl`** (or click **FamilyLine** in the minimap **Addon Compartment**) to open the main window.
2. In **My House**, click **Found Family House** (or use `/fl house found`) to create your House and auto-join your Family Chat channel.
3. Type **`/fc <message>`** anytime to chat directly in your Family House channel.
4. **Right-click any friendly or enemy player's Target Frame** and select **Inspect Family** to open their **Family Dossier**.
5. If you have **HeadHunter** and/or **QuestieDB** installed, FamilyLine detects them automatically—no configuration needed.

---

## Slash Commands

| Command | Description |
| :--- | :--- |
| `/fl` or `/familyline` | Open / toggle the main **FamilyLine** window |
| `/fc <message>` | Send a message directly to your Family House chat channel |
| `/fl inspect [Surname]` | Open the **Family Dossier** for your current target or a specific surname |
| `/fl sos` | Broadcast a PvP SOS alert (with target, zone, and coordinates) to your House & Allied Houses |
| `/fl house found [Name] [Chan] [Pass]` | Found a new Family House |
| `/fl house info` | Show your House roster, roles, and kinship relations |
| `/fl house rename <Display Name>` | Rename your House display name (Patriarch only) |
| `/fl house channel <Name> [Pass]` | Change your House chat channel / password (Leaders) |
| `/fl house verify <First Last> [Rel] [Of]` | Verify a family member and set optional kinship relation |
| `/fl house relation <First Last> <Rel> [Of]` | Update a verified member's kinship relation |
| `/fl house role <First Last> <PATRIARCH\|ELDER\|MEMBER>` | Promote or demote a member (multiple co-founders supported) |
| `/fl house deny <First Last> [Reason]` | Mark an unaffiliated namesake as Denied/Impostor |
| `/fl house policy <leaders\|any>` | Set who can verify new members |
| `/fl house pass <Pass> [auto\|approval]` | Configure optional House invite password and join policy |
| `/fl house <ally\|rival\|neutral> <First Last \| HouseId>` | Set diplomacy with a friendly player (auto-grouped by surname & auto-upgraded on House verification) or verified HouseId |
| `/fl house feud <Surname> [sworn\|clear]` | Declare or clear an opposite-faction family as a Sworn Enemy (synced in manifest) |
| `/fl house reclaim` | Reclaim `PATRIARCH` role if you hold the House's local signing key |
| `/fl rep <Surname>` | Print opposite-faction family reputation & Weekly/Monthly/All-Time kills |
| `/fl logkill <First Last> [gank\|kos\|fair\|pack]` | Manually record an enemy PvP kill |
| `/fl rate <HouseId> <pos\|neu\|neg> [tag]` | Rate a same-faction House (requires 72h encounter) |
| `/fl sync [First Last]` | Trigger P2P sync and display network stats |
| `/fl ext [list\|enable\|disable <id>]` | List or toggle installed FamilyLine extension modules live |
| `/fl hh` | Refresh in-memory `HeadHunter` family index *(requires `FamilyLine_HeadHunter`)* |
| `/fl qsync` | Broadcast your active quests to online verified House members *(requires `FamilyLine_QuestSync`)* |
| `/fl help` | Show full slash command reference |

---

## Installation

### Option 1: Install via CurseForge or WowUp (Recommended — Automatic Updates)
- Search for **FamilyLine** in the **CurseForge** app (for **World of Warcraft: Forever**), **or**
- In **WowUp** (`_forever_`), go to **Get Addons → Install from URL** and paste:
  ```text
  https://github.com/lramosduarte/FamilyLine
  ```

### Option 2: Manual Installation
1. Download the latest `FamilyLine-*.zip` from [GitHub Releases](https://github.com/lramosduarte/FamilyLine/releases/latest).
2. Extract `FamilyLine` into your WoW: Forever AddOns folder:
   - **Windows:**
     ```text
     C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\FamilyLine
     ```
   - **macOS:**
     ```text
     /Applications/World of Warcraft/_forever_/Interface/AddOns/FamilyLine
     ```
   - **Linux (Steam / Proton):**
     ```text
     ~/.local/share/Steam/steamapps/compatdata/<APP_ID>/pfx/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns/FamilyLine
     ```
3. Restart World of Warcraft completely so the client detects the addon.

---

## Bundled Optional Extensions

All first-party extensions ship automatically inside the standard CurseForge / WowUp / GitHub Release package as sibling addons and can be enabled/disabled individually in WoW's AddOns menu or live via `/fl ext`:

| Addon | Integration / Feature Behavior |
| :--- | :--- |
| **`FamilyLine_HeadHunter`** *(auto-detects [HeadHunter - Wanted: Dead or Alive](https://www.curseforge.com/wow/addons/headhunter-wanted-dead-or-alive))* | Strictly read-only in-memory rollup of `HeadHunter_DB` reports, outlaw ranks, `Bully`/`Pack` badges, and bounties by surname—powers `[WANTED]` tooltips, Dossier intel, and the `WANTED Only` filter with zero extra disk bloat. |
| **`FamilyLine_QuestSync`** *(auto-detects [Questie](https://www.curseforge.com/wow/addons/questie) / [QuestieDB](https://www.curseforge.com/wow/addons/questiedb))* | Uses `GetLibQuestieDB(7, "FamilyLine_QuestSync")` to solve recursive `preQuestSingle` / `preQuestGroup` prerequisite chains and show ordered Catch-Up Checklists (with starter NPC and zone) for your House members' active quests. |
| **`FamilyLine_Diagrams`** | Interactive **Family Tree** and **Diplomacy & Feuds** node-and-edge canvas using native WoW `CreateLine()` graphics. |
| **`FamilyLine_Locale_ptBR`** | Brazilian Portuguese (`ptBR`) language pack with live switching (`/fl lang ptBR`) and 100% key parity. |

---

## Localization & Extension API

**FamilyLine** is English-first (`enUS`) by default and ships with an optional Brazilian Portuguese companion pack (**`FamilyLine_Locale_ptBR`**) bundled alongside the main addon. Enable it in the WoW AddOns list and switch languages live anytime via **`/fl` → Network → Language** or **`/fl lang ptBR`** (or **`/fl lang AUTO`**).

Additional language packs (`FamilyLine_Locale_<code>`) and third-party plugins integrate cleanly through the public **`FamilyLineAPI`** global without modifying core files.

---

## Development & Offline Tests

```bash
luajit Tests/run_tests.lua
```

Runs 675+ offline unit and protocol simulation tests covering Core-only operation, pure-Lua SHA-256/HMAC, separate Houses, kinship verification, character-based allies with automatic surname grouping & safe House verification auto-upgrade, Sworn Enemy feuds & 2-hop Allied relation discovery, Family Chat filtering, CLEU-free tracking, dual-axis reputation, 3-ring P2P chunked sync, `FamilyLineAPI` v3 lifecycle & v1→v2 DB migration, isolated satellite extension suites (`FamilyLine_HeadHunter`, `FamilyLine_QuestSync`, `FamilyLine_Diagrams`), `.pkgmeta` packaging, and strict `enUS`/`ptBR` localization parity.

See [specs/specs.md](specs/specs.md) and [AGENTS.md](AGENTS.md) for the complete architecture and roadmap.

---

## License

MIT — see [LICENSE](LICENSE).
