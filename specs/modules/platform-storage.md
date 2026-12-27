# Core Module Spec — Platform, Storage & Localization (`platform-storage`)

> **Layer:** Core Runtime (`FamilyLine`)  
> **Master Spec:** [specs/specs.md](../specs.md)  
> **Status:** Active (v0.3.1); Extensions Storage & Migration additions targeted for v0.4.0  
> **Read When:** Touching WoW: Forever API compatibility, Secret Value guards, SavedVariables schema/migrations/compaction, logging, callback bus, or base locale engine.

---

## 1. Purpose & Responsibility

Provides the single portability, persistence, logging, event-bus, and localization foundation for `FamilyLine`. Every WoW client global and SavedVariables mutation passes through this module so the rest of Core and all Extensions remain testable offline under `luajit`.

---

## 2. Owned Files & Public Internal Symbols

| File | Namespace | Responsibility |
| :--- | :--- | :--- |
| `Init.lua` | `ns` | Addon metadata (`ns.name`, `ns.version`, `ns.ADDON_PREFIX = "FamLn1"`, `ns.PROTOCOL_VERSION`, `ns.SCHEMA_VERSION`), `ns.Print`/`Warn`/`Debug`/`RecordLog`, deterministic callback bus (`RegisterCallback`, `UnregisterCallback`, `FireCallback`). |
| `Core/ApiCompat.lua` | `ns.Api` | WoW: Forever (`16001`–`16003`, 12.0/Midnight) compatibility wrappers, Secret Value guards, dual-return surname normalization, sender `CompactName`, chat/addon message wrappers, timer/combat helpers. |
| `Core/Database.lua` | `ns.DB` | `FamilyLineDB` (account-wide) and `FamilyLineCharDB` (per-character) initialization, defaults, schema migrations, weekly/monthly window math, 35-day event compaction, and namespaced extension storage. |
| `Locales/Locale.lua` | `ns.Locale`, `ns.L` | Locale registry, fallback metatable (`activeLocale -> enUS -> key`), live language switching (`AUTO` or explicit code). |
| `Locales/enUS.lua` | `ns.Locale` | Built-in default English (`enUS`) string table for Core UI and commands. |

---

## 3. WoW: Forever Platform Contract (`Core/ApiCompat.lua`)

All callers MUST rely on `ns.Api` rather than reading unsafe WoW globals directly:

1. **Secret Values:** Wrap unit/combat attributes with `canaccessvalue(v)` / `issecretvalue(v)` before any string operation, comparison, or table indexing.
2. **Character Identity:** `SafeUnitIdentity(unit)` handles `UnitName`/`UnitFullName` dual return `(firstName, surname)` and normalizes `fullName = "FirstName Surname"`. Never key characters by first name alone.
3. **Sender Normalization:** `CompactName(name)` strips `-Realm`, strips spaces, and lowercases. Required for `CHAT_MSG_ADDON` because WoW: Forever may deliver `"Given Family"`, `"GivenFamily"`, or `"Given Family-Realm"`.
4. **Surname Keys:** `NormalizeSurnameKey(surname)` produces canonical lowercase lookup keys.
5. **Addon Messaging:** `SendAddonMessage` wraps `C_ChatInfo.SendAddonMessage` and returns the numeric status code (`0` = ok, `11` = encounter lockdown, `7` = channel blocked). **Never** gate `WHISPER`/`GUILD`/`PARTY`/`RAID` on `C_ChatInfo.AreOutgoingAddonChatMessagesRestricted()`.
6. **Quest/Character Helpers (v0.4.0 Boundary Note):** Quest log helpers (`GetActiveQuests`, `IsQuestCompleted`) remain in `ApiCompat.lua` as thin raw-API wrappers exposed to `FamilyLineAPI` (or moved directly into `FamilyLine_QuestSync` if no other Core module uses them).

---

## 4. SavedVariables Schema (`Core/Database.lua`)

### 4.1 Account-Wide (`FamilyLineDB`)
- `schemaVersion`: integer (`1` in v0.3.x; bumped to `2` when migrating extension sub-tables).
- `settings`: Core-only settings:
  - `language` (`"AUTO"` default)
  - `debug` (defaults to `ns.isDevBuild`)
  - `showUnverifiedTooltip` (`true`)
  - `hideUnverifiedInChannel` (`false`)
  - `monthlyMode` (`"ROLLING_30D"`)
  - `disabledExtensions` *(v0.4.0)*: `{ [extId] = true }` — persists runtime-disabled extensions.
  - `extensionSettings` *(v0.4.0)*: `{ [extId] = { [key] = value } }` — managed via `FamilyLineAPI.RegisterSettingsOption`.
- `houses`: `[houseId] = HouseRecord` (owned by `houses-chat`).
- `characters`: `[compactKey] = ObservedCharacter` (owned by `reputation-tracker`).
- `enemyFamilies`: `[surnameKey] = EnemyFamilyRecord` (owned by `reputation-tracker`).
- `sameFactionRep`: `[targetKey] = SameFactionRepRecord` (owned by `reputation-tracker`).
- `events`: `[eventId] = GranularEvent` (retained 35 days, compacted into `enemyFamilies[k].allTime`).
- `peers`: `[compactKey] = PeerRecord` (LRU capped at `MAX_PEERS = 200`, owned by `p2p-sync`).
- `extensions` *(v0.4.0)*: `{ [extId] = {} }` — isolated account-wide storage per extension.
- `debugLog`: ring buffer (max 200 entries).
- `meta`: `{ createdAt, lastCompactionTs, lastSyncTs }`.

### 4.2 Per-Character (`FamilyLineCharDB`)
- `schemaVersion`: integer.
- `myHouseId`: active verified House ID for this character.
- `mySigningKey`, `myPasswordHash`: verifier secrets (owned by `houses-chat`).
- `encounters`: `[compactKey] = { ts, kind }` (pruned after 72h, owned by `reputation-tracker`).
- `extensions` *(v0.4.0)*: `{ [extId] = {} }` — isolated per-character storage per extension.

### 4.3 Migration Policy (v0.3.1 -> v0.4.0)
When upgrading from `schemaVersion = 1` to `2`:
- Migrate legacy `FamilyLineDB.settings.showHeadhunterTooltip` and `shareHeadhunterToHouse` into `FamilyLineDB.settings.extensionSettings.headhunter` without data loss.
- Migrate legacy `FamilyLineCharDB.questSync` into `FamilyLineCharDB.extensions.questsync` and `FamilyLineCharDB.headhunter` into `FamilyLineCharDB.extensions.headhunter`.
- Migrations MUST be idempotent.

---

## 5. Events & Integration Contract

- **Emitted Callbacks:**
  - `LOCALE_CHANGED(activeLocale, preference)`
  - `SETTINGS_CHANGED(key, value, extId)`
- **Exposed to Extensions via `FamilyLineAPI`:**
  - Identity/compat helpers (`GetPlayerIdentity`, `CompactName`, `NormalizeSurnameKey`, `SameCharacter`, `GetServerTime`, `InCombatLockdown`, `After`)
  - Namespaced storage (`GetExtensionDB(extId)`, `GetExtensionCharDB(extId)`)
  - Locale functions (`RegisterLocale`, `RegisterExtensionStrings`, `GetRegisteredLocales`, `GetActiveLocale`, `SetLanguage`, `GetString`)
  - Logging (`Log`, `Print`, `Warn`) and Callback Bus (`RegisterCallback`, `UnregisterCallback`).

---

## 6. Boundaries & Non-Goals

- **MUST NOT** depend on any UI frame, domain module (`House`, `Reputation`, `Sync`), or any extension (`HeadHunter`, `QuestSync`, `Diagrams`).
- **MUST NOT** store extension-specific default keys directly in Core `DEFAULT_SETTINGS` once v0.4.0 `extensionSettings` lands.
- **MUST NOT** embed non-English strings in `Locales/enUS.lua` or any Core file.

---

## 7. Test Coverage

- `ApiCompat`: dual-return `UnitName`, Secret Value guards, `CompactName` variants (`"Given Family"`, `"GivenFamily"`, `"Given Family-Realm"`), `NormalizeSurnameKey`.
- `Database`: defaults, idempotent v1->v2 migration, weekly reset calculation, 35-day compaction into `allTime`, 72h encounter pruning, isolated `extensions[extId]` tables.
- `Locale`: fallback chain (`active -> enUS -> key`), live switching, `RegisterExtensionStrings`, enUS/ptBR key parity.
