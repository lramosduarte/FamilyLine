# Extension Spec — Family Quest Sync (`FamilyLine_QuestSync`)

> **Extension ID:** `questsync`  
> **Addon Folder:** `FamilyLine_QuestSync/`  
> **Dependencies:** `FamilyLine` (`FamilyLineAPI.API_VERSION >= 2`)  
> **OptionalDeps:** `QuestieDB, Questie`  
> **Category:** `integration`  
> **Default Enabled:** `true`  
> **Master Spec:** [specs/specs.md](../specs.md)  
> **Contract Reference:** [specs/modules/extension-platform.md](../modules/extension-platform.md)  
> **Status:** Active Satellite Addon (Extracted in Phase 8D)

---

## 1. Purpose & User Value

Compares active quests among **verified members of your own House** and—when `QuestieDB` (WoW: Forever contract v7) is installed—recursively solves prerequisite chains (`preQuestSingle` OR-branches and `preQuestGroup` AND-groups) to build an ordered **Catch-Up Checklist** with starter NPCs and zones.

Separating Quest Sync as an optional monorepo extension keeps Core free of quest-graph traversal, QuestieDB coupling, and quest event listeners for players who do not use quest catch-up.

---

## 2. Owned Files & Packaging

### Current Layout (v0.3.1)
- `Integrations/QuestieAdapter.lua`
- `Integrations/ChainSolver.lua`
- `Integrations/QuestSync.lua`
- `UI/QuestSyncTab.lua`

### Target Satellite Layout (v0.4.0)
```text
FamilyLine_QuestSync/
  FamilyLine_QuestSync.toc      # ## Dependencies: FamilyLine | ## OptionalDeps: QuestieDB, Questie
  QuestieAdapter.lua            # Read-only QuestieDB (GetLibQuestieDB contract v7) adapter
  ChainSolver.lua               # Pure recursive preQuestSingle/preQuestGroup catch-up solver
  QuestSync.lua                 # Snapshot serialization, debounced House sync & lifecycle
  QuestSyncTab.lua              # Main tab UI registered via FamilyLineAPI.RegisterMainTab
```
Mapped in `.pkgmeta` under `move-folders: FamilyLine/FamilyLine_QuestSync: FamilyLine_QuestSync`.

---

## 3. Core Integration Contract (`FamilyLineAPI` Only)

### 3.1 Core Queries Read
- `FamilyLineAPI.GetPlayerIdentity()`
- `FamilyLineAPI.CompactName(name)` / `SameCharacter(a, b)` / `GetServerTime()` / `After(delay, fn)`
- `FamilyLineAPI.GetActiveQuests()` / `IsQuestCompleted(questId)`
- `FamilyLineAPI.GetMyHouse()` / `IsVerifiedMember(houseId, fullName)`

### 3.2 Hooks Registered
- **Lifecycle:** `RegisterExtension("questsync", { name = "Family Quest Sync", category = "integration", defaultEnabled = true, onEnable, onDisable })`
- **Storage:** `GetExtensionCharDB("questsync")` -> `{ lastRev = 0, memberSnapshots = { [compactKey] = Snapshot } }` (migrated from legacy `FamilyLineCharDB.questSync` by Core v1->v2 migration).
- **Sync Bus (`EXT`):**
  - `RegisterSyncHandler("questsync", OnHouseMessage)`
  - Outbound: `SendToHouse("questsync", "STATE", payload)` and `SendToHouse("questsync", "REQ", "1")`
- **UI Slots:**
  - `RegisterMainTab({ id = "questsync", extId = "questsync", locKey = "TAB_QUEST_SYNC", order = 50, createFrame, onShow })`
  - `RegisterDossierSection({ id = "questsync_summary", extId = "questsync", title = "Quest Sync", order = 15, shouldShow, render })` *(shown only for verified members of `myHouse`, excluding self)*
- **Slash Command:**
  - `RegisterSlashCommand("qsync", { extId = "questsync", usage = "/fl qsync", helpText = "Broadcast active quests to online House members", handler })`
- **Callbacks Subscribed:**
  - `HOUSE_UPDATED` (triggers debounced snapshot broadcast)
- **Strings:** `RegisterExtensionStrings("questsync", "enUS", ...)`

---

## 4. Technical Design & Verified External Contract

### 4.1 QuestieDB Adapter (`QuestieAdapter.lua`)
- Runtime detection: `local lib, err = GetLibQuestieDB(7, addonName)` (verified live on WoW: Forever `16001`).
- Read-only queries:
  - `lib.Quest.GetAll(questId, { "name", "startedBy", "requiredLevel", "requiredRaces", "requiredClasses", "preQuestGroup", "preQuestSingle", "zoneOrSort" })`
  - `lib.Quest.Exists(questId)`
  - `lib.Npc.name(npcId)` for starter NPC lookup
  - `C_Map.GetAreaInfo(areaId)` when `zoneOrSort > 0`, with `lib.Support.Get("ZoneDB")` fallback
  - `lib.Enum.factionRaceMasks`, `lib.Enum.raceMaskById`, `lib.Enum.classKeys` for eligibility bitmasks
- **Graceful Degradation without `QuestieDB`:** Still compares `SYNCED`, `ALREADY_COMPLETED`, and `READY_TO_PICKUP` using native `C_QuestLog`, displaying a subtle notice that installing `QuestieDB` unlocks prerequisite catch-up chains.

### 4.2 Prerequisite Chain Solver (`ChainSolver.lua`)
Pure, side-effect-free solver taking `(friendSnapshot, localState, questieAdapter)`:
1. Classifies each active quest of Friend A as `SYNCED`, `ALREADY_COMPLETED`, `READY_TO_PICKUP`, `NEEDS_PREREQS`, or `INELIGIBLE` (level/race/class mismatch).
2. **`preQuestSingle` (OR):** Satisfied if any listed ID is completed; otherwise chooses the shortest eligible incomplete branch.
3. **`preQuestGroup` (AND):** Every positive ID must be completed (ignores negative exclusive markers per QuestieDB conventions).
4. **Safety Guards:** `visited` set (cycle prevention), max recursion depth `25`, tolerant of custom/unknown Forever quest IDs.
5. **Output:** Topologically ordered, shared-prerequisite deduplicated Catch-Up Checklist (`Step 1 -> Step 2 -> ... -> Target Quest`) with title, level, zone, starter NPC, and `Already in your Quest Log` flag.

### 4.3 Wire Protocol (`EXT` `questsync`)
- Compact `STATE` payload: `<rev>|<level>|<raceMask>|<classMask>|<qid>:<done>:<total>:<complete>,...`
- Triggers: `QUEST_ACCEPTED`, `QUEST_REMOVED`, `QUEST_TURNED_IN`, `QUEST_WATCH_UPDATE` (debounced `4s`, skips unchanged signatures unless forced) + manual `Refresh`/`Request` buttons + `REQ` reply.
- **Security Scope:** `OnHouseMessage` strictly rejects any sender who is not a verified member of `myHouse`.

---

## 5. Lifecycle & Boundaries

- **When Disabled (`onDisable`):** Unregisters WoW quest events on its private frame, clears pending debounce flag, stops broadcasting snapshots; Core automatically hides the `Quest Sync` tab, Dossier section, `/fl qsync`, and drops inbound `questsync` `EXT` packets.
- **MUST NOT** modify `QuestieDB` tables or touch Core's `ns` internals.
- **MUST NOT** sync quest data outside verified members of `myHouse`.

---

## 6. Offline Test Coverage

- `QuestSync`: snapshot serialize/deserialize round-trip, unchanged-signature suppression, House-member-only security filter, `REQ` response, `onDisable`/`onEnable` lifecycle.
- `ChainSolver`: `SYNCED`/`COMPLETED`/`READY`/`INELIGIBLE`, `preQuestSingle` shortest OR-branch selection, `preQuestGroup` AND expansion + negative exclusive ignore, cycle detection, depth-25 cap, shared-prereq deduplication, graceful no-QuestieDB mode.
