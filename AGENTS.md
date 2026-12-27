# AGENTS.md

Single source of instructions for all AI agents (Claude, Codex, Gemini, Antigravity, etc.) working on this repository.

## Project Overview

**FamilyLine** is a **World of Warcraft: Forever** (`Interface: 16001, 16002, 16003`, 12.0/Midnight UI engine) addon built as a **Modular Core + Monorepo Satellite Extensions** architecture:
- **Core (`FamilyLine`):** Separate Family Houses, pure-Lua verification & kinship relations, Family Chat & SOS, CLEU-free Tracker, Dual-Axis PvP & Same-Faction Reputation, Continuous 3-Ring P2P Gossip Sync, Core UI Host, and the public **`FamilyLineAPI`** contract.
- **Monorepo Extensions (`FamilyLine_<Name>/`):** Optional installable & runtime-toggleable satellite addons (`FamilyLine_QuestSync`, `FamilyLine_HeadHunter`, `FamilyLine_Diagrams`, `FamilyLine_Locale_ptBR`, and future plugins) that integrate with Core **exclusively via `FamilyLineAPI`**.

## Spec-Driven Subcontext Protocol (CRITICAL)

Do **NOT** load the entire repository or every spec blindly. Load ONLY the master architecture map, the local module `AGENTS.md`, and the sub-spec(s) for the exact module or extension you are working on:

### Per-Module `AGENTS.md` Index
- `Core/AGENTS.md` — Core runtime modules (`platform-storage`, `houses-chat`, `reputation-tracker`, `p2p-sync`, `extension-platform`)
- `UI/AGENTS.md` — Core UI shell (`Tooltip`, `ContextMenu`, `DossierFrame`, `LedgerFrame`, `Toast`, `InvitePopup`)
- `FamilyLine_Diagrams/AGENTS.md` — Visual Diagrams satellite addon
- `FamilyLine_HeadHunter/AGENTS.md` — HeadHunter Intel satellite addon
- `FamilyLine_QuestSync/AGENTS.md` — Family Quest Sync satellite addon
- `FamilyLine_Locale_ptBR/AGENTS.md` — Brazilian Portuguese satellite locale pack

1. **Always read first:** [specs/specs.md](specs/specs.md) — Master architecture, platform constraints, module map, and roadmap.
2. **Then read ONLY the target sub-spec(s):**
   - **Core Modules (`specs/modules/`):**
     - [specs/modules/platform-storage.md](specs/modules/platform-storage.md) — `Init.lua`, `Core/ApiCompat.lua`, `Core/Database.lua`, `Locales/*`
     - [specs/modules/houses-chat.md](specs/modules/houses-chat.md) — `Core/Crypto.lua`, `Core/House.lua`, `Core/ChatChannel.lua`, `UI/InvitePopup.lua`
     - [specs/modules/reputation-tracker.md](specs/modules/reputation-tracker.md) — `Core/Tracker.lua`, `Core/Reputation.lua`, `UI/Toast.lua`
     - [specs/modules/p2p-sync.md](specs/modules/p2p-sync.md) — `Core/Sync.lua`
     - [specs/modules/core-ui.md](specs/modules/core-ui.md) — `UI/Tooltip.lua`, `UI/ContextMenu.lua`, `UI/DossierFrame.lua`, `UI/LedgerFrame.lua`, `Bootstrap.lua`
     - [specs/modules/extension-platform.md](specs/modules/extension-platform.md) — `Core/ExtensionAPI.lua`, `.pkgmeta`, `FamilyLineAPI` v2 contract
   - **Extensions (`specs/extensions/`):**
     - [specs/extensions/questsync.md](specs/extensions/questsync.md) — `FamilyLine_QuestSync` (`QuestieDB` v7 + `ChainSolver`)
     - [specs/extensions/headhunter.md](specs/extensions/headhunter.md) — `FamilyLine_HeadHunter` (`HeadHunter_DB` read-only bridge)
     - [specs/extensions/diagrams.md](specs/extensions/diagrams.md) — `FamilyLine_Diagrams` (Family Tree & Diplomacy Canvas)
     - [specs/extensions/locales.md](specs/extensions/locales.md) — `FamilyLine_Locale_*` satellite language packs
     - [specs/extensions/template.md](specs/extensions/template.md) — Required blueprint when proposing any brand-new extension

When designing a **new extension**, copy [specs/extensions/template.md](specs/extensions/template.md) into `specs/extensions/<ext_id>.md`, register it in the table in `specs/specs.md`, and verify every hook it needs exists in `specs/modules/extension-platform.md` **before** writing Lua code.

## Stack & Target Runtime

- **Runtime:** World of Warcraft: Forever Lua 5.1 sandbox (`Interface: 16001, 16002, 16003`, modern 12.0/Midnight security model).
- **Testing & CI:** Offline test suite via `luajit Tests/run_tests.lua` (mocked WoW API, syntax validation from `.toc`, Core-only & Extension unit/protocol tests, and locale parity checks).
- **Packaging:** `BigWigsMods/packager@v2` via `.pkgmeta` using `move-folders` so Core and all first-party satellite addons ship cleanly from one monorepo.

## Language Policy

- **Everything in English (`enUS`)** in code and repository artifacts: specifications, `AGENTS.md`, Lua identifiers, comments, commit messages, tests, and default in-game UI strings.
- Non-English translations MUST live exclusively in optional satellite addons (`FamilyLine_Locale_<locale>`), never mixed into Core or feature-extension source files.

## Architectural Invariants

1. **Spec-First Workflow:** Update the relevant sub-spec in `specs/modules/` or `specs/extensions/` (and `specs/specs.md` when contracts or boundaries change) **before** changing code, schemas, wire formats, or `FamilyLineAPI`.
2. **Strict Core vs. Extension Isolation:**
   - Extensions MUST integrate **exclusively** via `FamilyLineAPI` — never peek into Core's private `ns` table or mutate Core SavedVariables (`FamilyLineDB.houses`, `FamilyLineDB.events`, etc.) directly.
   - Core files (`Core/*`, `UI/*`, `Bootstrap.lua`) MUST NOT add new hardcoded references to any extension ID or adapter (existing v0.3.1 `HeadHunter`/`QuestSync`/`Diagrams` couplings are scheduled for removal in Phase 8).
   - Every extension callback invoked by Core MUST check `IsExtensionEnabled(extId)` and be wrapped in `pcall`.
3. **WoW Forever 12.0/Midnight API Safety:**
   - **Never** rely on `COMBAT_LOG_EVENT_UNFILTERED` (blocked on `16001+`).
   - **Always** guard unit names, GUIDs, and combat attributes with `canaccessvalue` / `issecretvalue` helpers in `Core/ApiCompat.lua` before string ops, comparisons, or table indexing.
   - **Never** rely on `C_ChatInfo.SendAddonMessage` over `"CHANNEL"` (verified returning error `7` on `16001`); restrict addon messages to `"WHISPER"`, `"PARTY"`, `"RAID"`, `"GUILD"`, and `"INSTANCE_CHAT"`. **Do NOT gate `WHISPER`/`PARTY`/`RAID`/`GUILD` on `C_ChatInfo.AreOutgoingAddonChatMessagesRestricted()`** (returns `true` globally on Forever `16001` even while `WHISPER` succeeds); check the numeric `SendAddonMessage` result code (`0` = ok, `11` = lockdown).
   - **Never** taint Blizzard secure unit popups; use `Menu.ModifyMenu` for right-click menu entries.
4. **Surname & Sender Normalization:** Always handle `UnitName` / `UnitFullName` dual return (`firstName, surname`) via `Core/ApiCompat.lua`, never key characters by first name alone, and always normalize `CHAT_MSG_ADDON` `sender` via `CompactName`.
5. **Zero-Trust P2P Security:** `Core/Crypto.lua` runs in pure Lua. Never trust relayed House roster changes without verifying the manifest signature (or server-authenticated `sender` for direct verifier messages). Enforce 1 active rating per author and 72h proof-of-encounter gates for same-faction ratings.
6. **Bounded Storage & Read-Only External Bridges:** Keep granular events for 35 days and compact older records into All-Time totals. External addon bridges (`QuestieDB`, `HeadHunter_DB`) MUST be strictly read-only, zero-overhead when absent, and never clone third-party databases into `FamilyLineDB`.
7. **Deterministic Offline Tests:** Every Core module and every Extension MUST be covered by `luajit Tests/run_tests.lua`, including Core-only operation (no extensions loaded) and enable/disable toggling.

## Contribution Workflow

1. Read `specs/specs.md` + ONLY the relevant `specs/modules/*.md` or `specs/extensions/*.md`.
2. Update the relevant sub-spec(s) first if behavior, schema, or `FamilyLineAPI` changes.
3. Implement changes strictly within the owned files of the target module/extension.
4. Run `luajit Tests/run_tests.lua` after changes and verify zero warnings/failures.
5. Keep `Core/ApiCompat.lua` as the single boundary for WoW client globals so tests remain mockable.
