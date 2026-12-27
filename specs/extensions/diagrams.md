# Extension Spec — Visual Diagrams (`FamilyLine_Diagrams`)

> **Extension ID:** `diagrams`  
> **Addon Folder:** `FamilyLine_Diagrams/`  
> **Dependencies:** `FamilyLine` (`FamilyLineAPI.API_VERSION >= 2`)  
> **OptionalDeps:** None  
> **Category:** `ui`  
> **Default Enabled:** `true`  
> **Master Spec:** [specs/specs.md](../specs.md)  
> **Contract Reference:** [specs/modules/extension-platform.md](../modules/extension-platform.md)  
> **Status:** Active Satellite Addon (Extracted in Phase 8B)

---

## 1. Purpose & User Value

Adds an interactive node-and-edge canvas tab (**Diagrams**) to FamilyLine's main window using native WoW `CreateLine()` graphics:
1. **Family Tree:** Arranges verified members of your House by generation (`Grandparent` -> `Father`/`Mother` -> `Founder`/`Spouse`/`Brother`/`Sister` -> `Son`/`Daughter`), groups `Alt` characters onto their main's card (`+N Alt`), and links kinship edges.
2. **Diplomacy & Feud Map (Filterable + 2-Hop Spotlight Search):**
   - **Quick Filters:** `ALL` (Allies/Rivals left, Top Enemies & Sworn Feuds right), `ALLIES` (Allied, Rival, and known Neutral same-faction Houses), `ENEMIES` (Hostile enemy families + declared Sworn Enemies), `FEUDS` (only Sworn Enemies of your House or of your Allied Houses).
   - **Live Name Search (`BuildFocusedRelationshipLayout`):** Typing a surname or House name switches the canvas into a **3-column 2-Hop Spotlight Graph**:
     - Left: `Your House (Hub)`
     - Middle: Allied Houses bridging you to the searched target (highlighting **`SWORN ENEMY`**, **`ATTACKED ALLY`**, **`RIVAL`**, or **`ALLIED`** links)
     - Right: Searched Enemy Family or Same-Faction House in spotlight, with direct relation edge from your House and a leader quick-action button (`Mark Sworn Enemy` / `Clear Feud` or `Cycle Diplomacy`).

Extracting Diagrams into a satellite addon keeps 590+ lines of layout geometry and canvas rendering completely isolated from Core UI (`UI/LedgerFrame.lua`).

---

## 2. Owned Files & Packaging

### Current Layout (v0.3.1)
- `UI/DiagramsTab.lua`

### Target Satellite Layout (v0.4.0)
```text
FamilyLine_Diagrams/
  FamilyLine_Diagrams.toc       # ## Dependencies: FamilyLine
  LayoutEngine.lua              # Pure geometry/layout math (BuildFamilyTreeLayout, BuildDiplomacyGraphLayout)
  DiagramsTab.lua               # Native CreateLine() canvas renderer + FamilyLineAPI tab registration
```
Mapped in `.pkgmeta` under `move-folders: FamilyLine/FamilyLine_Diagrams: FamilyLine_Diagrams`.

---

## 3. Core Integration Contract (`FamilyLineAPI` Only)

### 3.1 Core Queries Read
- `FamilyLineAPI.GetMyHouse()`
- `FamilyLineAPI.GetVerifiedHouseMembers(houseId)`
- `FamilyLineAPI.GetHouse(houseId)` / `GetAllHouses()` / `GetHouseDiplomacy(targetHouseId)` / `GetGroupedSameFactionFamilies(houseId)` / `IsHouseLeader(houseId)`
- `FamilyLineAPI.GetEnemyFeud(surname, houseId)` / `GetHouseEnemyFeuds(houseId)` / `GetAlliedRelationsForTarget(target, opts)`
- `FamilyLineAPI.SetEnemyFeud(surname, status)` / `SetHouseDiplomacy(houseId, status)` *(leader-guarded quick mark buttons)*
- `FamilyLineAPI.ListEnemyFamilies()` / `GetEnemyLedger(surname)`
- `FamilyLineAPI.GetExternalIntelProviders()` *(read-only optional check for `[WANTED]` badge on enemy feud nodes)*
- `FamilyLineAPI.OpenDossierForPlayer(fullName)` / `OpenDossierForHouse(houseId)` / `OpenDossierForSurname(surname, true)` *(node click actions)*
- `FamilyLineAPI.GetString(key, fallback)`

### 3.2 Hooks Registered
- **Lifecycle:** `RegisterExtension("diagrams", { name = "Visual Diagrams", category = "ui", defaultEnabled = true, onEnable, onDisable })`
- **Storage:** `GetExtensionCharDB("diagrams")` -> `{ lastMode = "tree" | "diplomacy", lastFilter = "ALL" | "ALLIES" | "ENEMIES" | "FEUDS" }`.
- **UI Slots:**
  - `RegisterMainTab({ id = "diagrams", extId = "diagrams", locKey = "TAB_DIAGRAMS", order = 40, width = 86, createFrame, onShow })`
- **Callbacks Subscribed:**
  - `HOUSE_UPDATED`, `DIPLOMACY_UPDATED`, `FEUD_UPDATED`, `REPUTATION_UPDATED`, `LOCALE_CHANGED` (marks canvas dirty so next `onShow` or live view refreshes cleanly).
- **Strings:** `RegisterExtensionStrings("diagrams", "enUS", ...)`

---

## 4. Layout & Visual Invariants

1. **Pure Layout Separation:** `BuildFamilyTreeLayout(house, canvasW, canvasH)` and `BuildDiplomacyGraphLayout(house, canvasW, canvasH, opts)` MUST remain pure Lua functions returning `{ nodes = {}, edges = {}, summary = {} }` with zero frame creation so layout geometry is 100% testable in `luajit`.
2. **Generation Tiers (Family Tree):**
   - Tier 0: `Grandparent`
   - Tier 1: `Father`, `Mother`, `Uncle`, `Aunt`
   - Tier 2: `Founder` / `PATRIARCH` root, `Spouse`, `Brother`, `Sister`, `Cousin`, untagged members
   - Tier 3: `Son`, `Daughter`
   - `Alt` characters fold onto their `relatedTo` main card (`altCount`, `+N Alt` badge) instead of cluttering the tree.
3. **Interactive Nodes:** Clicking any member node opens that member's Family Dossier; clicking an Allied/Rival House opens its House Dossier; clicking an Enemy Family opens its Enemy Surname Dossier.
4. **No Frame Leaks:** Reuse pooled node frames and line textures across redraws (`SetMode`, `HOUSE_UPDATED`).

---

## 5. Boundaries & Non-Goals

- **MUST NOT** mutate House rosters, diplomacy, or reputation directly (read-only visualization + Dossier navigation).
- **MUST NOT** send any network traffic (`EXT` sync unused).
- **MUST NOT** directly access Core's private `ns` table.

---

## 6. Offline Test Coverage

- `BuildFamilyTreeLayout`: multi-generation placement, `Alt` grouping onto main card, orphan/custom relation fallback, empty/no-house state, bounding box inside `(canvasW, canvasH)`.
- `BuildDiplomacyGraphLayout`: center hub placement, Allied/Rival left-column placement, top-N hostile Enemy Families right-column placement, edge thickness scaling with weekly kills.
- `SetMode` / `GetMode` state switching and tab visibility when toggled via `SetExtensionEnabled("diagrams", false)`.
