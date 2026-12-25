# FamilyLine — Product & Technical Specification

> **Status:** v0.1.0 Released | v0.2.0 Feature-Complete (Phase 7 Visual Diagrams + Full i18n & `FamilyLine_Locale_ptBR`)  
> **Addon Name:** `FamilyLine` (Slash commands: `/fl`, `/familyline`; Sync prefix: `FamLn1`; Public API: `FamilyLineAPI`)  
> **Target Client:** World of Warcraft: Forever (`## Interface: 16001, 16002, 16003`, 12.0/Midnight UI engine)  
> **Default Language:** English (`enUS`) — core, docs, UI, and tests are 100% English; translations ship only as optional satellite extension addons (`FamilyLine_Locale_*`).

---

## 1. Executive Summary

World of Warcraft: Forever introduces a native, region-wide **First Name + Surname** naming system for every character. **FamilyLine** turns surnames into a living social, kinship, and World PvP layer:

1. **Separate Family Houses, Verification & Kinship Relations:** Friend groups sharing a surname can found independent, invite/password-protected **Houses** with verified member rosters and family relations (`Father`, `Brother`, `Son`, `Spouse`, `Cousin`, `Alt`, etc.)—preventing unrelated namesakes from impersonating or tarnishing a family.
2. **Dual-Axis Family Reputation:** Catalogs both **opposite-faction families** (PvP aggression/hostility, qualitative behavior tags, and **Weekly / Monthly / All-Time** kill ledgers) and **same-faction Houses** (social trust, qualitative tags, and **Allied / Neutral / Rival** diplomacy).
3. **CLEU-Free Automatic Tracker + Continuous P2P Gossip Sync:** Automatically collects sightings, PvP outcomes, and social interactions within WoW Forever's 12.0 security boundaries, and continuously propagates signed/deduplicated data across all addon users on the faction without requiring external servers.
4. **Native Family Chat Channel:** Managed custom chat channel with password support, verification badges, impostor suppression, and quick PvP SOS broadcasts.
5. **Minimal Tooltip + Inspect-Style Family Dossier:** Keeps tooltips ultra-clean (qualitative label + weekly count) while adding a taint-safe right-click **"Inspect Family"** panel that works on **both friendly and enemy players**.
6. **Built-in Auto-Detected Integrations (`OptionalDeps`):** Zero extra downloads required—if the player already has **`Questie` / `QuestieDB`** installed, built-in **Family Quest Sync** automatically resolves prerequisite catch-up chains so you can match a family member's active quests; if **`HeadHunter - Wanted: Dead or Alive`** is installed, outlaw ranks, bully/pack badges, bounties, and PvP death reports are automatically ingested read-only and rolled up to the family level.
7. **Extension Architecture (`FamilyLineAPI`):** Modeled after `LockInventory` (`LockInventory_Locale_ptBR`) so language packs (`FamilyLine_Locale_*`) and future optional plugins can hook cleanly into the core without modifying core files.

---

## 2. Target Platform Constraints (WoW: Forever `16001`–`16003`)

All design choices explicitly obey the WoW: Forever 12.0/Midnight client engine rules (including findings verified from live Forever addons):

| Capability | WoW: Forever Runtime Behavior | Architectural Impact |
| :--- | :--- | :--- |
| **External Network** | Forbidden (Lua sandbox cannot make HTTP/socket calls). | 100% in-game P2P design. No mandatory external server or companion app. |
| **Character Surnames** | `UnitName(unit)` / `UnitFullName(unit)` return `firstName, surname`. Regional uniqueness is `(firstName, surname)`. | Normalize all character keys as `"FirstName Surname"` in `Core/ApiCompat.lua`. Provide space-split fallback for chat strings. |
| **Sender Normalization** | `CHAT_MSG_ADDON` on Forever may deliver `sender` as `"Given Family"`, `"GivenFamily"` (no space), or with `"-Realm"`. | Always compare/match addon senders using `ApiCompat.CompactName(name)` (strip `-Realm`, strip spaces, lowercase). |
| **Secret Values** | Sensitive unit/combat attributes may return opaque Secret Values during combat/encounters. | Guard every unit/combat read via `canaccessvalue(v)` / `issecretvalue(v)` wrappers before string ops, comparisons, or table indexing. |
| **Combat Log (`CLEU`)** | `COMBAT_LOG_EVENT_UNFILTERED` is blocked/restricted for third-party addons. | Passive nameplate/target/mouseover scanner + Honor/Kill/Death events + 1-click post-death confirmation toast. |
| **Addon Messaging (`CHANNEL`)** | Verified live (`1.60.1` build `71619`): `SendAddonMessage` on `"CHANNEL"` returns error **`7`** (both General and custom channels), while `"WHISPER"` returns **`0` (Success)** and delivers `CHAT_MSG_ADDON` cleanly. `AreOutgoingAddonChatMessagesRestricted()` returns `true` globally on Forever even when `WHISPER` works! | Use **3-Ring P2P Mesh Sync** strictly over `"WHISPER"`, `"GUILD"`, `"PARTY"`, `"RAID"`, and `"INSTANCE_CHAT"`. Gate retries/backoff on the numeric return code of `SendAddonMessage` (`0` = ok, `11` = encounter lockdown) — **never** block `WHISPER` based on `AreOutgoingAddonChatMessagesRestricted()`. |
| **Home Server Sharding** | Characters belong to different Forever home servers (`forever|<serverID>` in GUID), each with separate custom channel instances. | Bridge across home servers automatically via `PARTY`/`RAID` and nameplate-triggered `WHISPER` gossip. |
| **Custom Chat Channels** | Native human chat via `JoinPermanentChannel(name, password)` / `CHAT_MSG_CHANNEL` works normally. | Family chat uses a managed native custom channel; silent structured data sync uses `SendAddonMessage`. |
| **Right-Click Unit Menus** | Modern `Menu.ModifyMenu` API is available and taint-safe. | Inject **"Inspect Family"** cleanly on `MENU_UNIT_ENEMY_PLAYER`, `MENU_UNIT_PLAYER`, party/raid/guild/chat popups. |

---

## 3. Domain Model

### 3.1 Character Identity
- Canonical key: `fullName = firstName .. " " .. surname` (plus `compactKey = CompactName(fullName)` for sender matching).
- Tracked metadata per observed character: `fullName`, `firstName`, `surname`, `faction`, `class`, `level`, `guild`, `lastZone`, `lastCoords`, `lastSeenTs`, `houseId` (same-faction only, if verified).

### 3.2 Separate Houses (Same Faction — Option B)
Because unrelated players can share a common surname, same-faction families are modeled as **independent Houses** sharing a `surname`:

- **`houseId`**: Globally unique ID generated at founding: `<Surname>#<4-char-base32>` (e.g., `Silva#A7F2`).
- **`displayName`**: Optional house motto/label (defaults to `House <Surname>`).
- **`surname`**: Required matching surname.
- **Roles (House permissions):**
  - `PATRIARCH` (Founder / Co-Founder — multiple co-founders allowed; manages password, verification policy, promotes/demotes roles, verifies/kicks members, manages diplomacy; the last remaining `PATRIARCH` cannot be demoted, removed, or denied).
  - `ELDER` (Officer — invites/verifies/denies members, restores channel password, proposes diplomacy).
  - `MEMBER` (Verified family member — full chat badges, House sync, QuestSync; can also verify newcomers if the House enables `ANY_VERIFIED_MEMBER` policy).
- **Verification Permission Policy (per House):**
  - `LEADERS_ONLY` *(default)*: only `PATRIARCH` and `ELDER` can verify/add new members.
  - `ANY_VERIFIED_MEMBER`: any already-verified member inside the House can invite and verify new family members.
- **Kinship / Family Relations (per verified member):**
  - Each verified member can be tagged with a family relationship (`Father`, `Mother`, `Brother`, `Sister`, `Son`, `Daughter`, `Spouse`, `Cousin`, `Uncle`, `Aunt`, `Grandparent`, `Alt`, or a custom short label) optionally linked to another member (`relatedTo`, e.g., `"Brother of Arthur Silva"`).
  - Displayed in the **My House** roster and the **Family Dossier** so friends can build an actual family kinship roster.
- **Verification States** (relative to a House):
  - `VERIFIED`: Listed in the House's latest signed manifest.
  - `UNLINKED`: Shares the surname but is not verified in any known House.
  - `DENIED`: Explicitly marked by a House as not affiliated (suppressed in that House's chat channel).
- **Alt Grouping (Optional):** A verified member can mark own characters with relation `Alt` linked to `mainName` so House rosters stay organized.

### 3.3 Access Control & Zero-Trust Verification (No Native Crypto API)
> **Important WoW API note:** WoW: Forever provides **no native family/surname-group API** and **no native cryptography or secret-storage API** (`C_Secrets` in 12.0 is solely for combat Secret Values, not passwords). All signing/hashing below runs in **pure Lua** (`Core/Crypto.lua`) invisibly behind the scenes. If Phase 0 confirms that Blizzard's **`C_Club` (Communities)** API is active and usable on WoW: Forever, a native Community may also be supported as an optional server-enforced membership/chat backing.

1. **House Keypair & Signed Manifest (Invisible Anti-Forgery Stamp):**
   - When a House is founded, `Core/Crypto.lua` generates a House signing keypair `(pubKey, privKey)` in pure Lua.
   - `privKey` is shared via direct `WHISPER` **only** with members authorized to verify others (`PATRIARCH`/`ELDER`, or all verified members if the House uses `ANY_VERIFIED_MEMBER`). Unaffiliated players never receive it.
   - Every change to the House roster, roles, kinship relations, channel name, or diplomacy increments `manifestVersion` and produces a signed **House Manifest**.
   - Any peer receiving a relayed manifest verifies its signature against `pubKey` (and `houseId` binds to `hash(surname + pubKey)` so outsiders cannot forge verification by editing their own `SavedVariables`).
   - Direct messages from verifiers also benefit from WoW's server-authenticated `sender` parameter in `CHAT_MSG_ADDON`.
2. **Joining & Verifying a Family Member (2 effortless flows):**
   - **Flow A — Direct In-Game Verification / Invite (Primary):** A Patriarch (or any authorized member inside the House) right-clicks a player (or enters their full name) -> picks kinship relation (`Brother`, `Son`, `Cousin`, etc.) -> sends `HOUSE_INVITE` via `WHISPER` -> target clicks `Accept` -> verifier adds them to the manifest, signs, broadcasts, and delivers channel info via `WHISPER`.
   - **Flow B — Invite Code / House Password (Optional):** Leader sets a House password/code (shareable out-of-band, e.g., Discord) and selects join policy: `AUTO_APPROVE_WITH_PASSWORD` or `REQUIRE_LEADER_APPROVAL`. Applicant enters `houseId + password` -> addon sends a pure-Lua hashed challenge (`HMAC(password, nonce + applicantName)`) to any online authorized verifier -> password never travels in cleartext and is not stored on regular members -> verifier validates and issues updated signed manifest.
3. **Channel Password Persistence:**
   - Because WoW resets custom channel passwords if a channel empties completely, whenever a `PATRIARCH` or `ELDER` logs into the House channel, `Core/ChatChannel.lua` automatically re-applies `SetChannelPassword` if needed.

---

## 4. Reputation & Ledger System

### 4.1 Opposite Faction (PvP Aggression & Hostility)
Cross-faction House verification is impossible, so opposite-faction entries are keyed by **`surname`**, aggregating all observed enemy characters with that surname.

- **Numerical Aggression Score (`0` to `1000`, default `250` Neutral):**
  - Tiers:
    - `0–149`: **Peaceful**
    - `150–349`: **Neutral**
    - `350–549`: **Opportunistic**
    - `550–749`: **Hostile**
    - `750–899`: **Aggressive (KoS)**
    - `900–1000`: **Nemesis**
  - Driven by weighted recent PvP events (kills/ganks push score up; `Peaceful` reports pull score down; slow inactivity decay toward Neutral over 30+ days without hostile events).
- **Qualitative Behavior Tags (unique-reporter counts):**
  - `KoS` (*Kill on Sight*), `Ganker` (*Low-level ganker*), `CorpseCamper`, `Pack` (*Zerg / Group hunter*), `FairDuelist` (*1v1 / Fair fight*), `Peaceful`.
- **Temporal Kill/Death Ledger:**
  - **Weekly:** Events since the current WoW regional weekly reset timestamp.
  - **Monthly:** Rolling 30-day window (or current calendar month—configurable, default rolling 30d).
  - **All-Time:** Compacted cumulative totals + active 35-day window.
  - Each window tracks:
    - `killsAgainstFaction` (and unique reporter count)
    - `killsAgainstMyHouse` (filtered to verified members of the player's own House)
    - `deathsToFaction` / `deathsToMyHouse` (times we killed them)

### 4.2 Same Faction (Social Trust & House Diplomacy)
Keyed by **`houseId`** for verified Houses (and separately by `fullName` for unlinked players, so unverified namesakes never pollute a verified House's reputation).

- **Numerical Trust Score (`-1000` to `+1000`, default `0` Neutral):**
  - Tiers:
    - `-1000..-600`: **Infamous**
    - `-599..-200`: **Distrusted**
    - `-199..+199`: **Neutral**
    - `+200..+549`: **Trusted**
    - `+550..+849`: **Honored**
    - `+850..+1000`: **Revered**
- **Qualitative Social Tags:**
  - Positive: `HelpedWPvP`, `ReliableDungeon`, `FairTrader`, `Helpful`.
  - Negative: `Griefer`, `NinjaLoot`, `Leaver`, `Toxic`.
- **House Diplomacy (per House, leader-managed):**
  - `ALLIED` — Highlighted in tooltips, receives shared PvP SOS alerts, prioritized in Ring 1 sync.
  - `NEUTRAL` — Default.
  - `RIVAL` — Highlighted as same-faction rival in Dossier/Tooltip.
- **Anti-Abuse & Anti-Brigading Rules:**
  - **1 Active Rating per Author:** A character can hold only 1 active rating per target House/surname (subsequent ratings replace the previous one rather than stacking).
  - **Proof-of-Encounter Gate (Same Faction):** Rating UI only unlocks if `Core/Tracker.lua` recorded a real interaction within the last 72h (shared party/raid, completed trade, or direct proximity/mouseover in open world).
  - **PvP Deduplication:** Identical `(victim, killerSurname, 60s bucket)` reports collapse into 1 event with an incremented `witnessCount`. Per-author rate cap prevents spam fabrication.
  - **Two-Layer Transparency:** Always display **Community Consensus** alongside **Your House / Personal History** and unique-source counts (`"Reported by 14 players"`).

---

## 5. Automatic Tracker (12.0-Safe, No `CLEU`)

`Core/Tracker.lua` operates strictly on permitted events and wraps every unit read in `ApiCompat.SafeUnitName` / `canaccessvalue`:

1. **Passive Discovery:**
   - `NAME_PLATE_UNIT_ADDED`, `PLAYER_TARGET_CHANGED`, `UPDATE_MOUSEOVER_UNIT`: record player metadata (`fullName`, `surname`, `class`, `level`, `guild`, `faction`, zone, coords, PvP-flagged state).
   - `GROUP_ROSTER_UPDATE`, `TRADE_ACCEPT_UPDATE` / `TRADE_CLOSED`: record same-faction proof-of-encounter tokens.
2. **PvP Event Correlation:**
   - Maintain a rolling 15-second ring buffer of hostile players observed on nameplates / target / focus that were in combat or targeting the player.
   - On `CHAT_MSG_COMBAT_HONOR_GAIN` / `PLAYER_PVP_KILLS_CHANGED`: attribute kill against current/recent enemy target (if accessible).
   - On `PLAYER_DEAD`: correlate with the recent hostile buffer (and level gap: attacker ≥ 6 levels above victim suggests `Ganker`).
   - Show non-intrusive **1-click Post-Death Toast** (`UI/Toast.lua`, auto-dismisses after 8s):
     - `"Killed near Kaelen Frost (Frost Family). Log encounter?"` -> `[Fair Fight]` `[Gank / KoS]` `[Ignore]`
     - Clicking logs the event immediately into the Weekly/Monthly/All-Time ledger and queues sync.

---

## 6. Continuous 3-Ring P2P Mesh Sync

Because `SendAddonMessage` on `"CHANNEL"` is blocked in WoW: Forever, `Core/Sync.lua` implements a continuous, epidemic **Gossip Mesh** over permitted channels (`WHISPER`, `GUILD`, `PARTY`, `RAID`, `INSTANCE_CHAT`), incorporating the proven Forever channel-roster + `WHISPER` discovery pattern:

### 6.1 Three Sync Rings
1. **Ring 1 — Real-Time House & Allies (`WHISPER`):**
   - Immediate push of House Manifest updates, verifications, diplomacy changes, PvP SOS alerts, and QuestSync snapshots to online verified House members (discovered via the House channel roster / guild / friends) and Allied House contacts.
2. **Ring 2 — Group & Guild Sync (`GUILD`, `PARTY`, `RAID`, `INSTANCE_CHAT`):**
   - On login (guild) and on `GROUP_ROSTER_UPDATE` (debounced), broadcast a compact version digest (`HELLO:<protocolVer>:<digestHash>:<newestTs>`). Peers respond with missing deltas only. Bridges data across Forever home servers (`forever|<serverID>`).
3. **Ring 3 — Continuous Faction Peer Mesh (`WHISPER` Gossip + Optional Discovery Channel Roster):**
   - Maintain a rolling LRU cache (max 200) of known same-faction addon peers discovered via guild, groups, open-world nameplates (cross-home-server bridge), or an optional silent discovery channel roster (`SetSelectedDisplayChannel` -> read roster -> `WHISPER` gossip, never sending addon traffic on `"CHANNEL"` itself).
   - Out of combat, pick 1 peer on a gentle timer (every 90–180s, per-peer cooldown ≥ 15 min) and perform a digest exchange to pull any newer community events (backing off automatically if `SendAddonMessage` returns non-zero such as lockdown `11` or throttle). Note: global `GetChannelRosterInfo` is `nil` on `16001`; use `C_ChatInfo` / `GetChannelDisplayInfo` + `SetSelectedDisplayChannel` channel roster APIs.
   - Result: even solo players continuously receive fresh community reputation and PvP data.

### 6.2 Wire Protocol & Storage Compaction
- **Prefix:** `"FamLn1"` registered via `C_ChatInfo.RegisterAddonMessagePrefix`.
- **Framing & Integrity:** Modeled after `LockInventory/Core/Share.lua`:
  - Max chunk payload `210` bytes (`C:<msgId>:<idx>:<total>:<piece>`), Adler-32 checksum, 30s reassembly TTL, max 64 chunks per message.
  - Strict token-bucket rate limiter so the client never hits chat throttle disconnects.
  - Pause outgoing sync during combat/boss encounters (`InCombatLockdown()` or `SendAddonMessage` returning lockdown result `11`).
- **Storage Compaction (`Core/Database.lua`):**
  - Granular deduplicated events retained for **35 days** (supports exact Weekly + Monthly calculations and delta sync).
  - Events older than 35 days are folded into per-family **All-Time** aggregate counters and pruned from the raw event log, keeping `SavedVariables` compact and `/reload` fast.

---

## 7. Family Chat Channel

Managed by `Core/ChatChannel.lua`:
- Uses a standard WoW custom channel (`JoinPermanentChannel(channelName, password)`) defined in the House Manifest.
- Auto-joins on `PLAYER_ENTERING_WORLD` once verified in a House.
- Registers a `ChatFrame_AddMessageEventFilter` for `CHAT_MSG_CHANNEL` matching the House channel:
  - Prepends role/verification badges (`[Patriarch]`, `[Elder]`, `[✓]`).
  - Suppresses messages from players marked `DENIED` (and optionally hides `UNLINKED` strangers, configurable).
- **Quick PvP SOS:** Button in Main Ledger / Dossier or `/fl sos` command posts current zone, coordinates, and attacker info (`Name Surname`, class, level) into the House channel and optionally relays a lightweight SOS alert to online Allied Houses via Ring 1 `WHISPER`.

---

## 8. UI & UX Specification

### 8.1 Minimal Tooltip (`UI/Tooltip.lua`)
Keep tooltips crisp and zero-clutter (max 1–2 extra lines):
- **Opposite Faction:**
  - `Frost Family • Aggressive (KoS)` *(+ `[WANTED]` if HeadHunter integration detects active outlaw)*
  - `Weekly kills: 12` *(hidden if 0)*
- **Same Faction:**
  - Verified House: `House Silva [✓ • Allied] • Honored` *(or `[✓] • Trusted`)*
  - Unlinked namesake: `Surname: Silva (Unverified)` *(subtle muted gray, configurable)*

### 8.2 Right-Click Inspect-Style Family Dossier (`UI/ContextMenu.lua` + `UI/DossierFrame.lua`)
- Uses taint-safe **`Menu.ModifyMenu`** to add **"Inspect Family"** to:
  - `MENU_UNIT_ENEMY_PLAYER` (works on hostile targets where Blizzard Inspect is unavailable!)
  - `MENU_UNIT_PLAYER`, `MENU_UNIT_PARTY`, `MENU_UNIT_RAID_PLAYER`, `MENU_UNIT_FRIEND`, guild/chat menus.
- Opens a clean, movable Inspect-style side panel (**Family Dossier**):
  1. **Header:** Full name, House/Surname badge (`Verified ✓` / `Unverified` / `Opposite Faction`), Diplomacy badge (`Allied` / `Rival`), Class, Level, Guild, Last Seen Zone.
  2. **Reputation Bar & Tags:** Color-coded progress bar (`Aggression` or `Trust`), tier label, top qualitative tags with unique-reporter counts, toggle between `Community` and `My House`.
  3. **Kill/Death Ledger (Opposite Faction):** Compact table showing **Weekly | Monthly | All-Time** (Their Kills vs. Our Kills, with `My House` sub-row).
  4. **Known Members:** Scrollable list of verified members (same faction, showing role & kinship relation such as `Brother of ...`, `Son of ...`) or observed characters (opposite faction) with class, level, and last-seen zone.
  5. **Integration & Extension Slot:** Renders built-in integration summaries (Quest Sync status for own House members; HeadHunter Intel for opposite-faction families) plus any future third-party extension sections.
  6. **Context Actions Footer:**
     - Enemy: `[Log Kill/Gank]` `[Add Tag]` `[Mark KoS / Rival]`
     - Friendly: `[Rate House]` `[Diplomacy]` *(and for authorized House verifiers on same surname: `[Invite / Verify]` `[Mark Denied]`)*

### 8.3 Main Ledger Frame (`UI/LedgerFrame.lua`)
Slash command (`/fl` or `/familyline`, or Addon Compartment button) opens the main tabbed window:
1. **My House:** Found/Join House, verification permission policy (`Leaders only` vs `Any verified member`), password/invite code management, member roster with roles & kinship relations (`Brother`, `Son`, `Spouse`, etc.), pending requests, House channel config, alliances/rivals, SOS button.
2. **Enemy Families:** Searchable/sortable catalog of opposite-faction surnames with `Weekly | Monthly | All-Time` filter, aggression tier filter (plus `WANTED Only` when HeadHunter is loaded), click row -> opens Family Dossier.
3. **Faction & Allies:** Searchable catalog of same-faction Houses, trust score, diplomacy filter (`Allied`, `Trusted`, `Rival`), click row -> opens Family Dossier.
4. **Quest Sync (Built-in):** Compare active quests with verified House members and view prerequisite catch-up chains (auto-enhanced when `QuestieDB`/`Questie` is installed).
5. **Network & Radar:** Recent sightings, recent PvP events, sync health (connected peers, last sync timestamp, database size).
6. **Extension Tabs:** Dynamically appended tabs registered by future satellite extensions via `FamilyLineAPI`.

---

## 9. Extension Architecture (`Core/ExtensionAPI.lua`)

Modeled after `LockInventory`'s satellite addon architecture (`LockInventoryAPI` + `.pkgmeta` `move-folders`), the core exports a single global table **`FamilyLineAPI`**.

### 9.1 Locale Extension Contract
Mirrors `LockInventory_Locale_ptBR`:
- `FamilyLineAPI.RegisterLocale(localeCode, displayName, stringsTable)`
- `FamilyLineAPI.GetRegisteredLocales()`
- `FamilyLineAPI.GetActiveLocale()`
- `FamilyLineAPI.SetLanguage(localeCode)` (`"AUTO"` or explicit code)
- Fallback chain in `ns.L`: `activeLocale -> enUS -> key`.
- Satellite `.toc` declares `## Dependencies: FamilyLine` and calls `FamilyLineAPI.RegisterLocale(...)`.

### 9.2 Feature Extension Contract
Allows future satellite addons to integrate cleanly without modifying core files (and serves as the internal boundary pattern used by built-in `Integrations/` modules as well):

- **Registration:** `FamilyLineAPI.RegisterExtension(extId, { name, version, onEnable, onDisable })`
- **Sync Bus (piggybacks on Core transport, chunking, throttling & House verification):**
  - `FamilyLineAPI.RegisterSyncHandler(extId, function(senderFullName, msgType, payload, meta) ... end)`
  - `FamilyLineAPI.SendToHouse(extId, msgType, payload)` *(verified online House members only)*
  - `FamilyLineAPI.SendToPeer(extId, targetFullName, msgType, payload)`
  - `FamilyLineAPI.GetVerifiedHouseMembers()` / `FamilyLineAPI.GetOnlineHouseMembers()`
- **UI Extension Points:**
  - `FamilyLineAPI.RegisterMainTab({ id, label, order, createFrame, onShow })`
  - `FamilyLineAPI.RegisterDossierSection({ id, title, order, shouldShow(ctx), render(container, ctx) })`
  - `FamilyLineAPI.RegisterContextMenuAction({ id, label, shouldShow(ctx), onClick(ctx) })`
  - `FamilyLineAPI.RegisterTooltipProvider(function(tooltip, ctx) ... end)` *(opt-in)*
- **Data Ingestion (for external-addon bridge modules):**
  - `FamilyLineAPI.IngestExternalPvPEvent(extId, event)` — accepts normalized PvP kill/death/tag records with deterministic `externalEventId` and `source = extId`; core enforces deduplication against native and relayed events so re-reads never double-count.
  - `FamilyLineAPI.RegisterExternalIntelProvider(extId, function(ctx) ... end)` — provides read-only live metadata (e.g., active HeadHunter WANTED rank/bounty) for Dossier and optional Tooltip rendering without mutating core DB state.
- **Event Bus:**
  - `FamilyLineAPI.RegisterCallback(event, fn)` for `HOUSE_UPDATED`, `MEMBER_VERIFIED`, `MEMBER_ONLINE`, `PEER_SYNCED`, `LOCALE_CHANGED`.

---

## 10. Built-in Optional Integration — Family Quest Sync (`Questie` / `QuestieDB`)

Built directly into the core addon (`Integrations/QuestieAdapter.lua`, `Integrations/ChainSolver.lua`, `Integrations/QuestSync.lua`, `UI/QuestSyncTab.lua`) with **zero extra addon installation required**.

### 10.1 Auto-Detection & Graceful Degradation
- Core `.toc` declares `## OptionalDeps: QuestieDB, Questie, HeadHunter`.
- At runtime, `QuestieAdapter.IsAvailable()` calls the verified WoW: Forever public entry point:
  ```lua
  local lib, err = GetLibQuestieDB(7, addonName)
  ```
- **Without `QuestieDB`:** Family Quest Sync still works out-of-the-box using WoW's native `C_QuestLog`, comparing `Synced`, `Completed`, and `Missing` active quests between verified House members (with a subtle hint that installing `QuestieDB` unlocks prerequisite catch-up chains).
- **With `QuestieDB` (Forever build):** Automatically activates full prerequisite graph traversal (`preQuestSingle` & `preQuestGroup`), quest level/race/class eligibility checks, zone names, and quest-giver NPC/object lookup.

### 10.2 QuestieDB Adapter (`Integrations/QuestieAdapter.lua`)
Verified directly against installed `QuestieDB` (`QuestieDB_Forever.toc`, contract v7):
- Reads via `lib.Quest`:
  - `lib.Quest.GetAll(questId, { "name", "startedBy", "requiredLevel", "requiredRaces", "requiredClasses", "preQuestGroup", "preQuestSingle", "zoneOrSort" })` (or individual field getters `lib.Quest.preQuestSingle(id)`, etc.).
  - `lib.Quest.Exists(questId)` for validation.
- Reads starter NPC name via `lib.Npc.name(npcId)`.
- Resolves zone name via `C_Map.GetAreaInfo(areaId)` when `zoneOrSort > 0`, with dungeon/category fallback via `lib.Support.Get("ZoneDB")`.
- Evaluates race/class bitmasks using `lib.Enum.factionRaceMasks`, `lib.Enum.raceMaskById`, and `lib.Enum.classKeys`.
- Never mutates QuestieDB tables; easily mockable in LuaJIT tests.

### 10.3 Family Quest Sync Protocol (`Integrations/QuestSync.lua`)
- Uses the core House sync transport (`SendToHouse("questsync", "STATE", snapshot)`) — strictly scoped to **verified members of your own House**.
- **Snapshot payload (compact):**
  - `rev`, `level`, `race`, `class`, `zoneId`
  - `active = { [questId] = { done = n, total = m, complete = bool } }`
- **Triggers:** Login + House ready, `QUEST_ACCEPTED`, `QUEST_REMOVED`, `QUEST_TURNED_IN`, `QUEST_WATCH_UPDATE` (debounced 4s), plus manual `Refresh` button.

### 10.4 Catch-Up Prerequisite Chain Solver (`Integrations/ChainSolver.lua`)
Given a verified family member **Friend A**'s active quest list and local player **B**'s state (`C_QuestLog.IsQuestFlaggedCompleted` + B's active quests + B's level/race/class):

1. **Per-Quest Classification:**
   - `SYNCED`: Both A and B have `questId` active (displays side-by-side objective progress).
   - `ALREADY_COMPLETED`: B already completed `questId`.
   - `READY_TO_PICKUP`: B has not completed `questId`, meets level/race/class checks, and all prerequisites are already satisfied (shows starter NPC + zone).
   - `NEEDS_PREREQS`: One or more prerequisite quests are incomplete on B.
   - `INELIGIBLE`: Blocked by `requiredLevel` (`"Needs Level X"`), `requiredRaces`, or `requiredClasses`.
2. **Recursive Backwards Traversal (for `NEEDS_PREREQS`):**
   - **`preQuestSingle` (OR semantics):** If *any* listed ID is already completed by B, satisfied. Otherwise evaluate race/class-compatible branches and select the **shortest remaining incomplete chain** (keeping alternative branches inspectable).
   - **`preQuestGroup` (AND semantics):** Every positive ID in the group must be completed by B (ignoring negative exclusive markers per QuestieDB rules). Recursively expand every incomplete ID.
   - **Safety guards:** `visited` set (cycle prevention), max recursion depth (`25`), graceful handling of missing/custom WoW: Forever quest IDs.
   - **Output:** Topologically ordered **Catch-Up Checklist** (`Step 1 -> Step 2 -> ... -> Target Quest`) with title, level, zone, starter NPC, `Already in your Quest Log` indicator, and shared-prerequisite deduplication across all of Friend A's active quests!

### 10.5 UI (`UI/QuestSyncTab.lua` & Dossier Section)
- **Main Ledger Tab (`Quest Sync`):** Member selector dropdown, summary banner (`Synced • Ready to Pick Up • Needs Catch-Up • Completed`), and expandable ordered Catch-Up Plan.
- **Dossier Section:** On right-click -> `Inspect Family` of an own-House member, shows compact sync summary (`"3 synced • 2 quests need 3 pre-quests"`) + `[View Catch-Up Plan]` button.

---

## 11. Built-in Optional Integration — `HeadHunter` (Wanted: Dead or Alive)

Built directly into the core addon (`Integrations/HeadhunterAdapter.lua`, `Integrations/HeadhunterIngestor.lua`) with **zero extra addon installation required**. Automatically activates whenever **HeadHunter - Wanted: Dead or Alive** (`HeadHunter/HeadHunter.toc`) is installed and loaded.

### 11.1 Auto-Detection & Verified Runtime Schema
Verified directly against installed `HeadHunter` (`schemaVersion = 7`):
- Core `.toc` declares `## OptionalDeps: QuestieDB, Questie, HeadHunter`.
- `HeadHunter` keeps its internal `ns` private and exposes **`HeadHunter_DB`** globally:
  - Active per-home-server data lives under `HeadHunter_DB.homes["forever|<serverID>"]`:
    - `reports[id]`: grow-only map of local + peer/relayed death reports (`{ id, t, victim = { key, level, class, race, faction, server }, killer, assists, mapID, x, y, confidence, helpers, classification }`).
    - `deaths`: player's own deaths.
    - `posters[id]`: active bounties (`{ id, owner, target, reason, gold, until, t }`).
    - `bountyPay[id]`, `justice`, `enemies`, `vendettas`, `duels`, `honorKills`.
  - Outlaw ranks are derived from `reports` + `justice`: `ganker` (5+), `outlaw` (10+), `desperado` (20+), `mostwanted` (30+), `deadoralive` (50+).
  - Badges derived from kills: `coward` (`"Bully"`, 10-day window), `gang` (`"Pack"`, 3+ attackers), `duo` (`"Duo"`, 2 attackers), `serialkiller`, `gunslinger`, `giantslayer`.
- **Strictly Read-Only:** Never mutates `HeadHunter_DB` or any HeadHunter frame/hook. Completely dormant with zero overhead if `HeadHunter_DB` is absent.

### 11.2 HeadHunter Adapter & Family-Level Ingestor (`Integrations/HeadhunterAdapter.lua`, `HeadhunterIngestor.lua`)
- Scans all `HeadHunter_DB.homes["forever|*"]` tables read-only on login and on a gentle out-of-combat interval (every 60s), normalizing killer/victim keys to `"FirstName Surname"` and extracting `surname`.
- **Deterministic Deduplication:** Every imported report gets `externalEventId = hash("hh:" .. victimKey .. ":" .. killerKey .. ":" .. floor(t / 60))` and is ingested via `IngestExternalPvPEvent("headhunter", ...)`, deduplicating against native `Tracker` and P2P-relayed events so kills are **never double-counted**.
- **Badge-to-Tag Mapping:**
  - `coward` (`Bully`) -> feeds `Ganker` qualitative signal.
  - `gang` (`Pack`) / `duo` (`Duo`) -> feeds `Pack` qualitative signal.
  - Derived active `WANTED` rank (`ganker`..`deadoralive`) & active `posters` bounties -> live **WANTED** indicator and aggression boost.
- **Anti-Flood Policy:** Tagged `source = "headhunter"`, defaults to local enrichment (with optional rate-capped House summary toggle) so multiple users running both addons never amplify HeadHunter traffic over FamilyLine's P2P mesh.

### 11.3 UI Integration (Auto-Enabled When HeadHunter Is Loaded)
- **Family Dossier Section (`HeadHunter Intel`):** Shows active `WANTED` banner + derived rank, badges (`Bully`, `Pack`, `Duo`), active bounties (`posters`), other `WANTED` members sharing that surname, and recent hotspot zones.
- **Minimal Tooltip Indicator (opt-in toggle, on by default when HeadHunter is present):** Appends `[WANTED]` to the enemy tooltip line when the target or their family has an active outlaw status/bounty.
- **Enemy Families Filter:** Surfaces `WANTED Only` quick filter in the Enemy Families tab.

---

## 12. Pre-Implementation API Smoke Tests (Phase 0 Gate — Completed)

Verified live on **WoW: Forever `1.60.1`** (`build 71619`, `toc 16001`, `WOW_PROJECT_ID = 18`, `GetRealmName() == ""`):

| # | Check | Status & Verified Live Results |
| :--- | :--- | :--- |
| **1** | **Dual-Return Surname & Secret Values** | **Verified Live:** `UnitName` & `UnitFullName` return `(firstName, surname)` (e.g., `"Wolwexx", "Bodock"`; `"Orcäne", "Mage"`; `"Lokc", "Jaw"` even while `inCombat = true`, `sec = false`, `acc = true`). `GetUnitName(u, true)` returns `"FirstName Surname"`. `issecretvalue`, `canaccessvalue`, `issecrettable`, `C_Secrets` all exist. Targets confirmed across distinct home servers (`Player-6934`, `Player-6798`, `Player-6924`). |
| **2** | **Addon Whisper & `CHANNEL` Block** | **Verified Live:** `C_ChatInfo.RegisterAddonMessagePrefix("FamLnP")` -> `0`. `SendAddonMessage("FamLnP", "self_ping", "WHISPER", "Wolwexx Bodock")` -> **`0` (Success)**, delivered `CHAT_MSG_ADDON` with `sender = "Wolwexx Bodock"`. `SendAddonMessage` on `"CHANNEL"` (both General `1` and custom `FLProbeChan99`) -> **`7` (Blocked)**. **Critical catch:** `AreOutgoingAddonChatMessagesRestricted()` returns `true` globally even while `WHISPER` succeeds — do not use it to gate `WHISPER`. |
| **3** | **Right-Click Context Menus** | **Verified Available:** `Menu` (`table`) and `Menu.ModifyMenu` (`function`) exist and register cleanly without Lua errors on `MENU_UNIT_ENEMY_PLAYER` and `MENU_UNIT_PLAYER`. *(Runtime `contextData` click fields will be logged during Phase 5 UI testing.)* |
| **4** | **Custom Channel API** | **Verified Live:** `JoinPermanentChannel("FLProbeChan99", "abc123")` -> `0` (`channelId = 1`), `SetChannelPassword` -> ok, `LeaveChannelByName` -> ok. `ChannelKick`, `ChannelBan`, `SetSelectedDisplayChannel`, `GetChannelDisplayInfo` exist. **Catch:** global `GetChannelRosterInfo` is `nil` (use `C_ChatInfo` / display channel APIs). |
| **5** | **QuestieDB Contract** | **Verified Live:** `GetLibQuestieDB(7, "FamilyLine")` succeeded (`loaded = true`). Quest `7` returned `name = "Kobold Camp Cleanup"`, `preQuestSingle = "783"`, `zoneOrSort = "9"` -> `C_Map.GetAreaInfo(9) == "Northshire Valley"`, `starterNpcId = 197` -> `lib.Npc.name(197) == "Marshal McBride"`. |
| **6** | **HeadHunter Runtime Schema** | **Verified Live:** `HeadHunter_DB` (`schemaVersion = 7`) loaded in memory under `homes["forever|6934"]` with **5,000 reports**, **425 enemies**, **84 bounty posters**, **77 justice entries**, and **24 own deaths**. |
| **7** | **Communities (`C_Club`) & `SavedVariables` Persistence** | **Verified Live:** `C_Club` is active (`C_Club.GetSubscribedClubs()` returned 2 Battle.net Clubs, `clubType = 0`; `CreateClub`, `GetClubMembers`, `GetStreams` all present). `FamilyLineProbeDB` persisted cleanly across reloads (`reloadCounter = 2`, both runs saved). |

---

## 13. Phased Implementation Order

Implementation follows a strict vertical, testable order—no phase starts until the previous phase passes `luajit Tests/run_tests.lua`:

| Phase | Scope | Key Deliverables |
| :--- | :--- | :--- |
| **Phase 0** | **Live API Verification Probe** | Run temporary `FamilyLine` (`Probe.lua`) in WoW: Forever, inspect `FamilyLineProbeDB` after `/reload`, record verified quirks in Section 12, then remove `Probe.lua`. |
| **Phase 1** | **Core Foundation & Extension Contract** | Production `FamilyLine.toc` (`16001, 16002, 16003`, `OptionalDeps: QuestieDB, Questie, HeadHunter`), `Init.lua`, `Core/ApiCompat.lua` (Secret Value guards + `CompactName`), `Locales/Locale.lua` + `enUS.lua`, `Core/Database.lua`, `Core/ExtensionAPI.lua` (`FamilyLineAPI`), `.pkgmeta`, GitHub Actions CI, `Tests/run_tests.lua`. |
| **Phase 2** | **Houses, Verification, Kinship & Family Chat** | `Core/Crypto.lua` (pure-Lua hashing & signing), `Core/House.lua` (separate Houses, roles, `LEADERS_ONLY`/`ANY_VERIFIED_MEMBER` policy, kinship relations `Brother`/`Son`/etc., direct invite + password challenge, signed manifests), `Core/ChatChannel.lua` (auto-join, password restore, badges, impostor filter, `/fl sos`), unit tests. |
| **Phase 3** | **Tracker & Dual-Axis Reputation Engine** | `Core/Tracker.lua` (CLEU-free scanner, proof-of-encounter, PvP correlation), `Core/Reputation.lua` (numerical bars, qualitative tags, Weekly/Monthly/All-Time windows, 35-day compaction, anti-brigading, House Diplomacy), `UI/Toast.lua`, unit tests. |
| **Phase 4** | **3-Ring P2P Mesh Sync** | `Core/Sync.lua` (`FamLn1` wire format, chunking + Adler-32, throttle, Ring 1 `WHISPER`, Ring 2 `GUILD`/`PARTY`/`RAID`, Ring 3 peer gossip + channel-roster discovery, cross-home-server bridge, signature verification, dedup), protocol simulation tests. |
| **Phase 5** | **UI Layer (Tooltip, Dossier & Ledger)** | `UI/Tooltip.lua` (minimal weekly + qualitative lines), `UI/ContextMenu.lua` (`Menu.ModifyMenu` friendly + enemy), `UI/DossierFrame.lua` (Inspect-style panel + integration/extension slot), `UI/LedgerFrame.lua` (5 core tabs + dynamic extension tabs), `Bootstrap.lua`. |
| **Phase 6** | **Built-in Optional Integrations (`QuestieDB` & `HeadHunter`) + Locale Template** | `Integrations/QuestieAdapter.lua`, `Integrations/ChainSolver.lua`, `Integrations/QuestSync.lua`, `UI/QuestSyncTab.lua` (with full graph unit tests); `Integrations/HeadhunterAdapter.lua`, `Integrations/HeadhunterIngestor.lua` (with dedup & badge-mapping tests + auto-shown Dossier/Tooltip hooks); optional `FamilyLine_Locale_ptBR` satellite scaffold after English release is verified. |
| **Phase 7** | **Visual Diagrams (Family Tree & Diplomacy Graph)** | `UI/DiagramsTab.lua` interactive node-and-edge canvas (`CreateLine()`) in `LedgerFrame`: (1) **Family Tree** visualizing verified House kinship relations by generation (`Grandparent` -> `Father`/`Mother` -> `Founder`/`Spouse`/`Brother`/`Sister` -> `Son`/`Daughter`, with `Alt` grouped on main card), and (2) **Diplomacy & Feud Map** centering your House with color-coded links to `Allied` Houses, same-faction `Rivals`, and top hostile enemy families scaled by weekly kills (clickable nodes open the Family Dossier). |
