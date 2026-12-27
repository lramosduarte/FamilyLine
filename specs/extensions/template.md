# Extension Spec Template — `<Display Name>` (`FamilyLine_<AddonSuffix>`)

> **Extension ID:** `<ext_id>` (lowercase, alphanumeric + underscore)  
> **Addon Folder:** `FamilyLine_<AddonSuffix>/` (monorepo sibling via `.pkgmeta` `move-folders`)  
> **Dependencies:** `FamilyLine` (`FamilyLineAPI.API_VERSION >= 2`)  
> **OptionalDeps:** `<ExternalAddon1, ExternalAddon2 | None>`  
> **Category:** `integration | ui | social | locale | utility`  
> **Default Enabled:** `true | false`  
> **Master Spec:** [specs/specs.md](../specs.md)  
> **Contract Reference:** [specs/modules/extension-platform.md](../modules/extension-platform.md)  
> **Status:** Draft | Planned | Active

---

## 1. Purpose & User Value

Describe in 2–4 sentences what this extension adds to FamilyLine and why it is decoupled from Core (e.g., optional external addon dependency, specialized UI canvas, niche social feature).

---

## 2. Owned Files & Packaging

```text
FamilyLine_<AddonSuffix>/
  FamilyLine_<AddonSuffix>.toc
  Init.lua
  ...
```

- **`.toc` Header Requirements:**
  - `## Interface: 16001, 16002, 16003`
  - `## Dependencies: FamilyLine`
  - `## OptionalDeps: ...` *(if bridging a third-party addon)*
  - `## IconTexture: Interface\AddOns\FamilyLine\Media\Icon`
- **`.pkgmeta` Entry:**
  ```yaml
  move-folders:
    FamilyLine/FamilyLine_<AddonSuffix>: FamilyLine_<AddonSuffix>
  ```

---

## 3. Core Integration Contract (`FamilyLineAPI` Only)

Explicitly enumerate EVERY interaction with Core. If an item is not needed, write `None`.

### 3.1 Core Queries Read
- List read-only `FamilyLineAPI.*` functions called (e.g., `GetMyHouse`, `GetVerifiedHouseMembers`, `GetEnemyLedger`).

### 3.2 Hooks Registered
- **Lifecycle:** `RegisterExtension("<ext_id>", { ... })`
- **Storage:** `GetExtensionDB("<ext_id>")` / `GetExtensionCharDB("<ext_id>")` (document exact schema below)
- **Settings:** `RegisterSettingsOption(...)`
- **Sync Bus (`EXT`):** `RegisterSyncHandler("<ext_id>", ...)` / `SendToHouse` / `SendToPeer` (document wire format & authorization rules)
- **UI Slots:** `RegisterMainTab` / `RegisterDossierSection` / `RegisterContextMenuAction` / `RegisterTooltipProvider`
- **Enemy Intel / Catalog:** `RegisterExternalIntelProvider` / `RegisterEnemyLedgerContributor` / `RegisterEnemyCatalogProvider` / `RegisterEnemyFilter` / `RegisterEnemySortMode` / `IngestExternalPvPEvent`
- **Slash Commands:** `RegisterSlashCommand("<subcmd>", ...)`
- **Callbacks Subscribed:** `RegisterCallback(...)`
- **Strings:** `RegisterExtensionStrings("<ext_id>", "enUS", ...)`

---

## 4. Extension Data Model & Wire Protocol

- **Account DB (`FamilyLineDB.extensions.<ext_id>`):** schema & retention/size bounds.
- **Char DB (`FamilyLineCharDB.extensions.<ext_id>`):** schema & retention/size bounds.
- **Sync Payload Format (`EXT`):** message types, compact encoding, and sender verification rules.

---

## 5. Graceful Degradation & Lifecycle Behavior

- Behavior when optional external addons are missing.
- Behavior when toggled off via `SetExtensionEnabled("<ext_id>", false)` (`onDisable` stops timers/events cleanly; `onEnable` resumes cleanly).
- Behavior during combat (`InCombatLockdown()` safety and Secret Value hygiene).

---

## 6. Boundaries & Non-Goals

- **MUST NOT** modify any Core file (`Core/*`, `UI/*`, `Bootstrap.lua`, `FamilyLine.toc`).
- **MUST NOT** access Core's private `ns` table or mutate Core SavedVariables directly (`FamilyLineDB.houses`, `FamilyLineDB.events`, etc.).
- **MUST NOT** mutate third-party addon tables (read-only adapters only).

---

## 7. Offline Test Plan

- Test file: `Tests/test_<ext_id>.lua` (invoked by `Tests/run_tests.lua`).
- List deterministic unit tests, mock contracts, and enable/disable lifecycle checks.
