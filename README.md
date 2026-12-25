# FamilyLine

**Family Houses, Verification & Kinship, Dual-Axis PvP & Same-Faction Reputation, Family Chat, and P2P Gossip Sync for World of Warcraft: Forever (`16001`–`16003`).**

---

## Features

- **Separate Family Houses & Verification:** Multiple friend groups sharing a surname can found independent Houses (`Surname#XXXX`), promote multiple co-founders (`PATRIARCH`) and `ELDER` officers, assign kinship relations (`Brother`, `Sister`, `Son`, `Spouse`, `Cousin`, `Alt`, etc.), set invite passwords (pure-Lua SHA-256/HMAC challenge), and mark unaffiliated namesakes as `Denied`.
- **Managed Family Chat Channel:** Automatically joins your House's custom channel, subscribes your default chat frame, restores channel passwords on leader login, displays `[Patriarch]`/`[Elder]`/`[Verified]` badges, suppresses denied impostors, and adds `/fc <message>` and `/fl sos` PvP backup alerts.
- **Opposite-Faction PvP Reputation & Ledger:** Tracks aggression (`Peaceful` → `Nemesis`), qualitative tags (`KoS`, `Ganker`, `CorpseCamper`, `Pack`, `FairDuelist`, `Peaceful`), and **Weekly / Monthly / All-Time** kill ledgers (both Faction-wide and against your own House).
- **Same-Faction Trust & Diplomacy:** Social trust scoring (`Infamous` → `Revered`) protected by 1-vote-per-author and 72-hour proof-of-encounter anti-brigading gates, plus inter-House Diplomacy (`Allied`, `Neutral`, `Rival`) with Allied PvP SOS relays.
- **Minimal Tooltip + Right-Click Inspect-Style Family Dossier:** Keeps tooltips clean (qualitative label + weekly kills) and adds a taint-safe right-click **"Inspect Family"** option (`Menu.ModifyMenu`) that works on **both friendly and enemy players**.
- **Built-in Auto-Detected Integrations (`OptionalDeps` — zero extra downloads):**
  - **HeadHunter - Wanted: Dead or Alive:** Automatically reads `HeadHunter_DB` in-memory (strictly read-only, zero SavedVariables bloat) to roll up `WANTED` outlaw ranks, `Bully`/`Pack` badges, bounties, and death reports by surname—adding `[WANTED]` tooltip badges, Dossier intel, and a `WANTED Only` filter.
  - **Questie / QuestieDB (Forever v7):** Syncs active quests among verified House members and recursively solves `preQuestSingle` / `preQuestGroup` prerequisite chains so you get an ordered step-by-step **Catch-Up Checklist** (with starter NPC and zone) to match your family member's active quests.
- **Continuous 3-Ring P2P Mesh Sync:** Propagates signed House manifests, PvP events, ratings, and extension payloads over permitted channels (`WHISPER`, `GUILD`, `PARTY`, `RAID`) with Adler-32 chunking and backoff—100% in-game with no external server required.
- **Extension API (`FamilyLineAPI`):** Clean public API for optional satellite locale packs (`FamilyLine_Locale_*`) and future plugins.

---

## Screenshots

| My House | Enemy Families (Paginated & Multi-Sort) |
| :---: | :---: |
| ![My House](screenshots/familypage.png) | ![Enemy Families](screenshots/enemyfamilies.png) |

| Faction & Allies | Family Quest Sync (`QuestieDB`) |
| :---: | :---: |
| ![Faction & Allies](screenshots/allies.png) | ![Quest Sync](screenshots/questsync.png) |

| Network & Radar |
| :---: |
| ![Network & Radar](screenshots/sync.png) |

---

## Installation

1. Install via **CurseForge** / **WowUp** (or download the latest release zip from GitHub Releases).
2. Extract `FamilyLine` into your WoW: Forever AddOns folder:
   - **Windows:** `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\FamilyLine`
   - **macOS:** `/Applications/World of Warcraft/_forever_/Interface/AddOns/FamilyLine`
   - **Linux (Steam/Proton):** `~/.local/share/Steam/steamapps/compatdata/<APP_ID>/pfx/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns/FamilyLine`
3. *(Optional)* Install **QuestieDB** (Forever) to unlock automatic prerequisite catch-up chains in **Quest Sync**, and **HeadHunter - Wanted: Dead or Alive** to enrich **Enemy Families** with live `WANTED` intel.

---

## Slash Commands

| Command | Description |
| :--- | :--- |
| `/fl` | Open / toggle the main **FamilyLine** window |
| `/fc <message>` | Send a message directly to your Family House chat channel |
| `/fl inspect [Surname]` | Open the **Family Dossier** for your current target or a surname |
| `/fl sos` | Broadcast a PvP SOS alert (with target, zone, and coordinates) to your House & Allied Houses |
| `/fl house ...` | Manage House via CLI (`found`, `info`, `rename`, `channel`, `verify`, `relation`, `role`, `deny`, `policy`, `pass`, `ally`, `rival`, `neutral`) |
| `/fl rep <Surname>` | Print opposite-faction family reputation & Weekly/Monthly/All-Time kills |
| `/fl sync [First Surname]` | Trigger manual P2P sync and show network stats |
| `/fl hh` | Refresh in-memory `HeadHunter` family index |
| `/fl qsync` | Broadcast your active quests to online verified House members |
| `/fl help` | Show full command list |

---

## Development & Testing

Run the offline LuaJIT test suite (350+ tests covering Crypto, Houses, ChatChannel, Tracker, Reputation, 3-Ring Sync, UI models, HeadHunter, and QuestieDB ChainSolver):

```bash
luajit Tests/run_tests.lua
```

See [specs/specs.md](specs/specs.md) and [AGENTS.md](AGENTS.md) for the full architecture, WoW: Forever `16001`–`16003` API invariants, and roadmap (including Phase 7 Visual Family Tree & Diplomacy Diagrams).

---

## License

MIT — see [LICENSE](LICENSE).
