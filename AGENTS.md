# AGENTS.md

Single source of instructions for all AI agents (Claude, Codex, Gemini, Antigravity, etc.) working on this repository.

## Project Overview

**FamilyLine** is a **World of Warcraft: Forever** (`Interface: 16001, 16002, 16003`, 12.0/Midnight UI engine) addon for **Family Houses, Verification & Kinship Relations, PvP & Same-Faction Reputation, Family Chat, and Continuous P2P Gossip Sync**, with **built-in auto-detected optional integrations** (`Questie`/`QuestieDB` family quest catch-up sync and `HeadHunter` outlaw/bounty ingestion) and an **Extension System** (`FamilyLineAPI`) for satellite locale packs and future plugins.

## Reference Documentation (Source of Truth)

- [specs/specs.md](specs/specs.md) — Normative product & technical specification, built-in integration contracts, extension API, Phase 0 API verification checklist, and phased implementation roadmap.

Always read `specs/specs.md` before designing, implementing, or modifying any module.

## Stack & Target Runtime

- **Runtime:** World of Warcraft: Forever Lua 5.1 sandbox (`Interface: 16001, 16002, 16003`, modern 12.0/Midnight security model).
- **Testing & CI:** Offline test suite via `luajit Tests/run_tests.lua` (mocked WoW API, syntax validation from `.toc`, unit & protocol tests, and locale/extension parity checks — modeled after `LockInventory`).
- **Packaging:** `BigWigsMods/packager@v2` via `.pkgmeta` using `move-folders` so core and optional satellite locale addons ship cleanly from one monorepo.

## Planned Structure

```text
FamilyLine/
  AGENTS.md
  specs/
    specs.md                        # Master specification & roadmap
  FamilyLine.toc                    # Core addon manifest (16001, 16002, 16003)
  .pkgmeta                          # Packager config (core + satellite move-folders)
  Init.lua                          # Namespace bootstrap, logging, callback bus
  Locales/
    Locale.lua                      # Locale registry & fallback metatable (active -> enUS -> key)
    enUS.lua                        # Built-in default English strings
  Core/
    ApiCompat.lua                   # WoW Forever 16001+ wrappers, Secret Value guards & CompactName
    Database.lua                    # SavedVariables schema, migrations & 35-day compaction
    Crypto.lua                      # Pure-Lua hashing/signing for House manifests & invites
    House.lua                       # Separate Houses, roles, kinship relations, verification & diplomacy
    Reputation.lua                  # Dual-axis scoring, tags & Weekly/Monthly/All-Time ledger
    Tracker.lua                     # CLEU-free passive scanner & PvP/social correlation
    Sync.lua                        # 3-ring P2P mesh sync (WHISPER / GUILD / PARTY / RAID + channel roster gossip)
    ChatChannel.lua                 # Native family channel auto-join, password & badges
    ExtensionAPI.lua                # Public global FamilyLineAPI for locale packs & future plugins
  Integrations/                     # Built-in auto-detected optional integrations (OptionalDeps)
    QuestieAdapter.lua              # Read-only QuestieDB (GetLibQuestieDB contract v7) lookup adapter
    ChainSolver.lua                 # Recursive preQuestSingle/preQuestGroup catch-up solver
    QuestSync.lua                   # House active-quest sync & catch-up orchestration
    HeadhunterAdapter.lua           # Read-only HeadHunter_DB reader (homes["forever|<id>"])
    HeadhunterIngestor.lua          # Deduplicated surname rollup & badge-to-tag ingestion
  UI/
    Tooltip.lua                     # Minimal tooltip integration (qualitative label + weekly kills)
    ContextMenu.lua                 # Taint-safe Menu.ModifyMenu right-click hooks (friendly & enemy)
    DossierFrame.lua                # Inspect-style Family Dossier (friendly & enemy)
    LedgerFrame.lua                 # Main window (My House, Enemies, Faction, Quest Sync, Network)
    QuestSyncTab.lua                # Quest Sync & catch-up chain UI (auto-enhanced with QuestieDB)
    Toast.lua                       # 1-click post-PvP confirmation toast
  Bootstrap.lua                     # Event wiring & slash commands (/fl, /familyline)
  FamilyLine_Locale_<xxXX>/         # Future optional locale extensions (not built in Phase 1)
  Tests/
    run_tests.lua                   # LuaJIT offline test suite
```

## Language Policy

- **Everything in English (`enUS`)** at launch: specifications, `AGENTS.md`, code, identifiers, comments, commit messages, tests, and all in-game UI strings.
- Non-English translations MUST live exclusively in optional satellite addons (`FamilyLine_Locale_<locale>`), never mixed into core files.

## Architectural Invariants

1. **Spec-First Workflow:** Update `specs/specs.md` before changing data models, sync wire formats, extension contracts, or security rules.
2. **WoW Forever 12.0/Midnight API Safety:**
   - **Never** rely on `COMBAT_LOG_EVENT_UNFILTERED` (blocked on `16001+`).
   - **Always** guard unit names, GUIDs, and combat attributes with `canaccessvalue` / `issecretvalue` helpers in `Core/ApiCompat.lua` before string ops, comparisons, or table indexing.
   - **Never** rely on `C_ChatInfo.SendAddonMessage` over `"CHANNEL"` (verified returning error `7` on `16001`); restrict addon messages to `"WHISPER"`, `"PARTY"`, `"RAID"`, `"GUILD"`, and `"INSTANCE_CHAT"`. **Do NOT gate `WHISPER`/`PARTY`/`RAID`/`GUILD` on `C_ChatInfo.AreOutgoingAddonChatMessagesRestricted()`**, which returns `true` globally on Forever `16001` even while `WHISPER` succeeds (`0`); instead check the numeric `SendAddonMessage` result code (`0` = success, `11` = lockdown, etc.).
   - **Never** taint Blizzard secure unit popups; use `Menu.ModifyMenu` for right-click menu entries.
3. **Surname & Sender Normalization:** Always handle `UnitName` / `UnitFullName` dual return (`firstName, surname`) via `Core/ApiCompat.lua`, never key characters by first name alone, and always normalize `CHAT_MSG_ADDON` `sender` values via `CompactName` (strip `-Realm`, strip spaces, lowercase) because WoW: Forever may deliver `"Given Family"`, `"GivenFamily"`, or `"Given Family-Realm"`.
4. **Zero-Trust P2P Security:** WoW provides no native crypto/secret API; `Core/Crypto.lua` runs in pure Lua. Never trust relayed House roster changes without verifying the House manifest signature (or server-authenticated `sender` for direct verifier messages). Enforce 1 active rating per author and proof-of-encounter gates for same-faction ratings.
5. **Bounded Storage & Network:** Keep granular events for 35 days (for exact Weekly/Monthly stats) and compact older records into All-Time totals. All addon traffic must use chunking, checksums, and strict throttling.
6. **Optional Integrations & Extension Decoupling:** Core declares `## OptionalDeps: QuestieDB, Questie, HeadHunter` and **auto-detects** them at runtime—zero hard dependencies, zero overhead when absent, graceful degradation, and strictly read-only (never mutating `QuestieDB` or `HeadHunter_DB`). External satellite addons (such as locale packs `FamilyLine_Locale_*`) integrate exclusively through the public `FamilyLineAPI` contract.
7. **Deterministic Offline Tests:** Every core module and integration solver (crypto, reputation math, sync chunking/dedup, QuestieDB prerequisite graph traversal, HeadHunter ingestion/dedup) must be covered by `luajit Tests/run_tests.lua`.

## Contribution Workflow

1. Check or update `specs/specs.md` first.
2. Implement the current phase in small, testable slices following the roadmap order in `specs/specs.md`.
3. Run `luajit Tests/run_tests.lua` after changes and verify zero warnings/failures.
4. Keep `Core/ApiCompat.lua` as the single boundary for WoW client globals so tests remain mockable.
