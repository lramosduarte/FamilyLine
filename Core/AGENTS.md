# AGENTS.md — FamilyLine Core (`Core/`)

Local agent instructions for `FamilyLine/Core/`.

## Required Reading (Load ONLY What Matches Your Task)
1. [../specs/specs.md](../specs/specs.md) — Master architecture & platform constraints.
2. Target module spec(s):
   - `ApiCompat.lua`, `Database.lua` -> [../specs/modules/platform-storage.md](../specs/modules/platform-storage.md)
   - `Crypto.lua`, `House.lua`, `ChatChannel.lua` -> [../specs/modules/houses-chat.md](../specs/modules/houses-chat.md)
   - `Tracker.lua`, `Reputation.lua` -> [../specs/modules/reputation-tracker.md](../specs/modules/reputation-tracker.md)
   - `Sync.lua` -> [../specs/modules/p2p-sync.md](../specs/modules/p2p-sync.md)
   - `ExtensionAPI.lua` -> [../specs/modules/extension-platform.md](../specs/modules/extension-platform.md)

## Non-Negotiable Boundaries
- **Zero Extension Hardcoding:** NEVER reference specific extension IDs or adapters (`HeadHunter`, `QuestSync`, `Diagrams`, etc.) inside `Core/` runtime logic (only idempotent legacy DB migrations in `Database.lua` are exempt).
- **WoW: Forever 12.0 Safety:** Never register `CLEU`; guard all unit reads via `ApiCompat`; never send addon traffic on `"CHANNEL"`; never gate `WHISPER`/`GUILD`/`PARTY`/`RAID` on `AreOutgoingAddonChatMessagesRestricted()`.
- **Fault Isolation:** Every extension callback invoked by `Core/` MUST check `IsExtensionEnabled(extId)` and run inside `pcall`.
- **Backward Compatibility:** `FamilyLineAPI` changes MUST be additive (never break v1/v2 callers).

## Verification
```bash
luajit Tests/run_tests.lua
```
