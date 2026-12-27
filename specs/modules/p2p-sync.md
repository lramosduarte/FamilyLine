# Core Module Spec — 3-Ring P2P Mesh Sync (`p2p-sync`)

> **Layer:** Core Runtime (`FamilyLine`)  
> **Master Spec:** [specs/specs.md](../specs.md)  
> **Status:** Active (v0.3.1)  
> **Read When:** Touching the `FamLn1` wire protocol, chunking/Adler-32 reassembly, token-bucket throttling, combat/lockdown backoff, 3-ring gossip routing, delta sync, or extension message envelopes (`EXT`).

---

## 1. Purpose & Responsibility

Provides a 100% in-game, server-less, epidemic P2P sync transport for both Core state (signed House manifests, PvP events, same-faction ratings, SOS alerts, invite/join flows) and Extension payloads (`EXT` envelopes) over WoW: Forever's permitted addon channels.

---

## 2. Owned Files & Public Internal Symbols

| File | Namespace | Responsibility |
| :--- | :--- | :--- |
| `Core/Sync.lua` | `ns.Sync` | Wire framing (`PackEnvelope`, `UnpackEnvelope`, `ChunkEnvelope`, `ReassembleChunk`), serializers for manifests/events/ratings, `ComputeDigest`, LRU peer registry (`TouchPeer`, max 200), throttled send queue (`Enqueue`, `FlushQueue`), 3-ring sync triggers (`SendHello`, `PushHouseManifest`, `BroadcastHouseUpdate`, `GossipTick`, `SendDeltaToPeer`, `TriggerManualSync`), and extension transport (`SendToHouse`, `SendToPeer`, `EXT` dispatch). |

---

## 3. Wire Protocol & Transport Invariants

1. **Addon Prefix:** `"FamLn1"` (`ns.ADDON_PREFIX`), registered at `ADDON_LOADED`.
2. **Permitted Channels ONLY:** `"WHISPER"`, `"GUILD"`, `"PARTY"`, `"RAID"`, `"INSTANCE_CHAT"`.
   - **NEVER** send addon traffic over `"CHANNEL"` (verified returning error `7` on WoW: Forever `16001`).
   - **NEVER** block sends on `AreOutgoingAddonChatMessagesRestricted()` (returns `true` globally on Forever `16001` even when `WHISPER` returns `0`).
   - Gate backoff strictly on `InCombatLockdown()` and the numeric return value of `SendAddonMessage` (`0` = ok, `11` = encounter lockdown).
3. **Chunking & Integrity:**
   - Max chunk payload: `210` bytes (`C:<msgId>:<idx>:<total>:<piece>`).
   - Adler-32 checksum verification, 30s reassembly TTL, max 64 chunks per message.
   - Token-bucket rate limiter prevents client chat-throttle disconnects.
4. **3-Ring Topology:**
   - **Ring 1 (Real-Time House & Allies — `WHISPER`):** House manifest updates, invites/acks, diplomacy, SOS alerts, and `SendToHouse` extension traffic.
   - **Ring 2 (Group & Guild — `GUILD`/`PARTY`/`RAID`/`INSTANCE_CHAT`):** Compact `HELLO:<ver>:<digest>:<newestTs>` broadcasts bridging WoW: Forever home servers (`forever|<serverID>`).
   - **Ring 3 (Continuous Faction Peer Mesh — `WHISPER` Gossip):** Periodic out-of-combat digest exchange with 1 known same-faction peer (90–180s tick, >=15 min per-peer cooldown) to pull missing deltas.
5. **Sender Verification:** Every inbound `CHAT_MSG_ADDON` `sender` is normalized via `ns.Api.CompactName`.

---

## 4. Extension Transport Contract (`EXT` Envelope)

`Core/Sync.lua` binds `ns._transport` so extensions piggyback on chunking, checksums, rate limiting, lockdown backoff, and House membership scoping without touching `SendAddonMessage` directly:

- **Wire format:** `msgType = "EXT"`, payload = `<extId>|<extMsgType>|<escapedExtPayload>`.
- **Outbound APIs (exposed via `FamilyLineAPI`):**
  - `SendToHouse(extId, msgType, payload)` — delivers via `WHISPER` only to online verified members of `myHouse`. Rejects if `extId` is disabled or player has no House.
  - `SendToPeer(extId, targetFullName, msgType, payload)` — delivers via `WHISPER` to a specific peer (subject to rate limit & payload size cap).
- **Inbound Dispatch:**
  - `Sync.OnAddonMessage` parses `EXT` and calls `ns.Ext.DispatchSyncMessage(extId, cleanSender, extType, extData, meta)`.
  - If `extId` is unregistered or disabled, the message is silently ignored (zero errors, zero side effects).
  - Extensions with strict security scopes (like `FamilyLine_QuestSync`) STILL verify sender membership/permissions inside their handler.

---

## 5. Integration with Core & Extensions

- **Depends On:** `platform-storage` (`ns.Api`, `ns.DB`), `houses-chat` (`ns.Crypto`, `ns.House`), `reputation-tracker` (`ns.Reputation`), `extension-platform` (`ns.Ext.DispatchSyncMessage`).
- **Emitted Callbacks:**
  - `PEER_SYNCED(peerFullName, stats)`
  - `SYNC_QUEUE_FLUSHED(stats)`

---

## 6. Boundaries & Non-Goals

- **MUST NOT** inspect or hardcode logic for any extension's internal payload format (e.g., never parse QuestSync snapshots or HeadHunter reports inside `Core/Sync.lua`).
- **MUST NOT** relay third-party bulk databases (e.g., `HeadHunter_DB`) across the P2P mesh.

---

## 7. Test Coverage

- Escape/unescape round-trip, envelope packing, chunking & out-of-order reassembly, Adler-32 corruption rejection, TTL expiry, max-chunk rejection.
- House manifest, PvP event, and same-faction rating serialization/deserialization.
- Multi-peer simulation: Ring 1 House push, Ring 2 `HELLO`/delta exchange, Ring 3 gossip cooldowns, lockdown (`11`) retry backoff, and `EXT` envelope routing to registered/disabled handlers.
