# Core Module Spec — Tracker & Dual-Axis Reputation (`reputation-tracker`)

> **Layer:** Core Runtime (`FamilyLine`)  
> **Master Spec:** [specs/specs.md](../specs.md)  
> **Status:** Active (v0.3.1); HeadHunter decoupling via Contributor API targeted for v0.4.0  
> **Read When:** Touching CLEU-free unit/PvP tracking, post-death toast, enemy aggression scoring, Weekly/Monthly/All-Time ledgers, same-faction trust ratings, anti-brigading rules, or external enemy ledger contributors.

---

## 1. Purpose & Responsibility

Passively discovers players within WoW: Forever's 12.0/Midnight security boundaries (zero `CLEU`), correlates World PvP outcomes and social encounters, and computes dual-axis reputation:
1. **Opposite-Faction Families** (keyed by `surnameKey`): aggression score (`0–1000`), qualitative behavior tags, and Weekly / Monthly / All-Time kill ledgers.
2. **Same-Faction Houses & Players** (keyed by `houseId` or unlinked `compactKey`): trust score (`-1000..+1000`), social tags, and anti-brigading enforcement.

---

## 2. Owned Files & Public Internal Symbols

| File | Namespace | Responsibility |
| :--- | :--- | :--- |
| `Core/Tracker.lua` | `ns.Tracker` | Passive discovery (`NAME_PLATE_UNIT_ADDED`, `PLAYER_TARGET_CHANGED`, `UPDATE_MOUSEOVER_UNIT`), 15s rolling hostile buffer, honor/kill/death correlation (`CHAT_MSG_COMBAT_HONOR_GAIN`, `PLAYER_PVP_KILLS_CHANGED`, `PLAYER_DEAD`), 72h proof-of-encounter recording (`GROUP_ROSTER_UPDATE`, `TRADE_CLOSED`). |
| `Core/Reputation.lua` | `ns.Reputation` | Dual-axis scoring (`RecalculateEnemyScore`, `GetEnemyLedger`, `RateSameFaction`, `RecalculateSameFactionScore`, `GetSameFactionSummary`), PvP event recording & 60s witness deduplication, per-author rate caps, event index cache (`InvalidateIndex`). |
| `UI/Toast.lua` | `ns.Toast` | Non-intrusive 8-second 1-click post-death confirmation toast (`Fair Fight` / `Gank / KoS` / `Ignore`). |

---

## 3. Domain Rules & Invariants

1. **Zero `CLEU`:** Never register `COMBAT_LOG_EVENT_UNFILTERED`. All unit inspection goes through `ns.Api.SafeUnitIdentity`.
2. **Opposite-Faction Scoring (`0..1000`, default `250` Neutral):**
   - Tiers: `Peaceful` (`0–149`), `Neutral` (`150–349`), `Opportunistic` (`350–549`), `Hostile` (`550–749`), `Aggressive (KoS)` (`750–899`), `Nemesis` (`900–1000`).
   - Recency weighting (`<=7d`: `1.0`, `<=21d`: `0.7`, older: `0.45`) plus slow inactivity decay toward Neutral after 30+ days without hostile events.
   - Deduplication: identical `(victim, killerSurname, 60s bucket)` events collapse into one event with incremented `witnessCount`.
   - Temporal windows: **Weekly** (since regional weekly reset), **Monthly** (rolling 30d), **All-Time** (compacted `fam.allTime` + active 35-day events), each separating `Faction` vs `MyHouse`.
3. **Same-Faction Scoring (`-1000..+1000`, default `0` Neutral):**
   - Tiers: `Infamous`, `Distrusted`, `Neutral`, `Trusted`, `Honored`, `Revered`.
   - **1 Active Rating per Author:** A character's new rating replaces their previous rating for the same target.
   - **72h Proof-of-Encounter Gate:** Ratings require a recorded encounter via `Tracker.HasRecentEncounter` unless explicitly bypassed in unit tests.
   - Unverified namesakes are keyed separately from verified `houseId` records so impostors never tarnish a House.

---

## 4. Integration with Core & Extensions (Decoupling Target for v0.4.0)

### Current State (v0.3.1 — Technical Debt to Remove)
`Core/Reputation.lua` currently checks `ns.HeadhunterAdapter.IsAvailable()` directly inside `RecalculateEnemyScore` and `GetEnemyLedger`.

### Target Modular Contract (v0.4.0)
`Core/Reputation.lua` MUST have **zero direct references** to `HeadHunter` or any specific extension. Instead, `Core/Reputation.lua` consumes generic hooks registered via `Core/ExtensionAPI.lua`:

1. **`EnemyLedgerContributor` Hook:**
   - Extensions call `FamilyLineAPI.RegisterEnemyLedgerContributor(extId, contributorFn)`.
   - Signature: `contributorFn(surnameKey, nowTs)` returns `nil` or a read-only contribution table:
     ```lua
     {
       surname = "Frost",          -- display casing if Core has no native record
       scoreDelta = 120,           -- bounded numeric aggression adjustment
       tags = { Ganker = 3 },      -- qualitative tag counts (merged read-only)
       weekly = { killsAgainstFaction = 4, killsAgainstMyHouse = 1 },
       monthly = { killsAgainstFaction = 9, killsAgainstMyHouse = 2 },
       allTime = { killsAgainstFaction = 22, killsAgainstMyHouse = 3 },
       uniqueReporters = 5,
       latestTs = 1735000000,
     }
     ```
   - `Reputation.RecalculateEnemyScore` and `Reputation.GetEnemyLedger` iterate all enabled contributors in deterministic order, wrapping each call in `pcall` so a buggy extension can never crash Core reputation math.
2. **External Event Ingestion (`IngestExternalPvPEvent`):**
   - `Core/Reputation.lua` binds `ns._externalPvPIngestor` to accept normalized, deterministically deduplicated PvP events when an extension chooses persistent event ingestion over read-only ledger contribution.
3. **Emitted Callbacks:**
   - `PVP_EVENT_RECORDED(event)`
   - `REPUTATION_UPDATED(axis, key, summary)`
   - `CHARACTER_OBSERVED(characterRecord)`

---

## 5. Boundaries & Non-Goals

- **MUST NOT** import or check any extension namespace (`ns.HeadhunterAdapter`, `ns.QuestSync`, etc.).
- **MUST NOT** send network packets directly; instead emit callbacks or invoke `ns.Sync` push hooks cleanly.
- **MUST NOT** mutate third-party addon tables.

---

## 6. Test Coverage

- `Tracker`: hostile buffer expiry (15s), level-gap ganker detection (`>= 6` levels), encounter recording & 72h expiry, Secret Value resilience.
- `Reputation`: score tiers, recency decay, 60s witness deduplication, per-author rate cap, Weekly/Monthly/All-Time math across compaction, 1-rating-per-author replacement, proof-of-encounter enforcement, and generic `EnemyLedgerContributor` aggregation + `pcall` fault isolation.
- `Toast`: post-death prompt payload and 1-click logging actions.
