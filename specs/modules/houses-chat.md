# Core Module Spec — Houses, Verification, Kinship & Family Chat (`houses-chat`)

> **Layer:** Core Runtime (`FamilyLine`)  
> **Master Spec:** [specs/specs.md](../specs.md)  
> **Status:** Active (v0.3.1)  
> **Read When:** Touching House founding, roles, kinship relations, pure-Lua manifest signing/verification, invite/password flows, diplomacy, Family Chat channel filtering, `/fc`, or PvP SOS broadcasts.

---

## 1. Purpose & Responsibility

Implements the **Same-Faction Family House** domain: independent Houses sharing a surname, cryptographic anti-forgery manifests in pure Lua, membership verification & kinship graphs, inter-House diplomacy, invite popups, and the managed Family Chat channel.

---

## 2. Owned Files & Public Internal Symbols

| File | Namespace | Responsibility |
| :--- | :--- | :--- |
| `Core/Crypto.lua` | `ns.Crypto` | Pure-Lua `SHA256`, `HMAC`, `Adler32Hex`, `GenerateSecret`, `GenerateNonce`, `DerivePublicFingerprint`, `DeriveHouseId`, password challenge hashing, deterministic `CanonicalizeManifest`, `SignManifest`, `VerifyManifestSignature`. |
| `Core/House.lua` | `ns.House` | House lifecycle (`Found`, `Rename`, `SetChannelConfig`), membership (`VerifyMember`, `RemoveMember`, `SetMemberRole`, `SetMemberRelation`, `MarkDenied`, `UnmarkDenied`), policies (`LEADERS_ONLY`, `ANY_VERIFIED_MEMBER`; `INVITE_ONLY`, `PASSWORD_APPROVAL`, `PASSWORD_AUTO`), invite/password flows, key backup export/import, diplomacy (`ALLIED`, `NEUTRAL`, `RIVAL`), remote manifest verification (`ApplyRemoteManifest`), online presence tracking. |
| `Core/ChatChannel.lua` | `ns.ChatChannel` | Auto-join House custom channel (`JoinPermanentChannel`), chat-frame subscription, automatic password restoration by `PATRIARCH`/`ELDER`, `ChatFrame_AddMessageEventFilter` for role/verification badges & denied/unverified suppression, `/fc` send helper, and `SendSOS` (channel + Ring 1 Allied relay). |
| `UI/InvitePopup.lua` | `ns.InvitePopup` | In-game confirmation popup for incoming `HOUSE_INVITE` messages. |

---

## 3. Domain Rules & Security Invariants

1. **Separate Houses (Option B):** `houseId = <Surname>#<4-char-base32>` derived from `hash(surname + pubFingerprint)`. Unrelated groups with the same surname never collide.
2. **Roles & Last-Patriarch Guard:**
   - `PATRIARCH` (multiple co-founders supported) > `ELDER` > `MEMBER`.
   - The last remaining `PATRIARCH` cannot be demoted, removed, or marked denied.
3. **Kinship Relations:** `Father`, `Mother`, `Brother`, `Sister`, `Son`, `Daughter`, `Spouse`, `Cousin`, `Uncle`, `Aunt`, `Grandparent`, `Alt`, or custom short label, with optional `relatedTo` character name.
4. **Zero-Trust Manifest Verification:**
   - Every roster, role, kinship, channel, policy, or diplomacy mutation increments `manifestVersion` and re-signs the canonical manifest with `signingKey`.
   - `signingKey` is only shared via direct `WHISPER` to authorized verifiers (`PATRIARCH`/`ELDER`, or all verified members when `ANY_VERIFIED_MEMBER` is active).
   - Remote manifests MUST pass `VerifyManifestSignature` (or direct server-authenticated verifier rules) and monotonic `manifestVersion` checks before overwriting local state.
5. **Password Privacy:** House join passwords NEVER travel in cleartext; applicants send `HMAC(passwordHash, nonce + applicantCompactKey)`.
6. **Channel Hygiene:** Custom channel passwords reset when empty in WoW; leaders auto-restore the password on join. Denied impostors are suppressed in chat output.
7. **Diplomacy, Character Allies & Sworn Enemy Feuds (Signed in Manifest):**
   - Same-faction verified Houses: `ALLIED`, `NEUTRAL`, `RIVAL` (`house.diplomacy[targetHouseId]`).
   - Same-faction pre-House characters (when the friend has no House yet): `house.diplomacy["char:<FirstName> <Surname>"] = "ALLIED" | "RIVAL"`, grouped automatically by surname into unverified family entries in UI and Diagrams.
   - **Automatic Verification Upgrade (`ReconcileCharacterDiplomacyForHouse`):** When a verified House manifest arrives (via P2P sync or local founding) containing a marked `char:<FullName>` as a verified member, that character entry is automatically promoted to the verified `houseId` alliance/rivalry (a namesake House that does NOT include that specific character is NEVER auto-upgraded).
   - Opposite-faction Enemy Families: `SWORN_ENEMY` stored inside `house.diplomacy["enemy:" .. surnameKey] = "SWORN_ENEMY"` (100% backward-compatible with `FamLn1` v1 wire framing & `Crypto.CanonicalizeManifest`).
   - Managed by leaders (`PATRIARCH`/`ELDER`) via `House.SetDiplomacy(houseIdOrFullName, status)`, `House.SetEnemyFeud(surname, status)`, or `/fl house ally|rival|neutral <FirstName Surname | HouseId>`.
   - **2-Hop Allied Relation Discovery (`House.GetAlliedRelationsForTarget`):** For any enemy surname or same-faction House, inspects all `ALLIED` Houses' synced manifests (`SWORN_ENEMY`, `RIVAL`, `ALLIED`) plus recent PvP events against verified members of Allied Houses (`ATTACKED_ALLY`).
8. **Signing-Key Recovery (`House.ReclaimPatriarchWithKey`):** Verified members holding the House's valid local signing key can reclaim `PATRIARCH` via `/fl house reclaim`.

---

## 4. Integration with Core & Extensions

- **Depends On:** `platform-storage` (`ns.Api`, `ns.DB`, `ns.L`, `ns.FireCallback`), `p2p-sync` (calls `ns.Sync.BroadcastHouseUpdate`, `SendHouseInvite`, `RelaySOS` when wired).
- **Consumed By:**
  - `reputation-tracker` (checks whether a victim belongs to `myHouse` for `againstMyHouse` metrics; reads House diplomacy).
  - `p2p-sync` (uses `GetOnlineMembers`, `GetVerifiedMembers`, `ApplyRemoteManifest`, diplomacy for Ring 1 routing).
  - `core-ui` (`My House` tab, `Faction & Allies` tab, `DossierFrame`, `Tooltip`).
  - Extensions via `FamilyLineAPI`:
    - `FamilyLine_QuestSync` (scopes sync strictly to verified members of `myHouse`).
    - `FamilyLine_Diagrams` (reads verified members, kinship relations, and House diplomacy to draw Family Tree and Diplomacy Graph).
- **Emitted Callbacks:**
  - `HOUSE_UPDATED(houseId, house)`
  - `MEMBER_VERIFIED(houseId, member)`
  - `MEMBER_ONLINE(houseId, fullName, isOnline)`
  - `DIPLOMACY_UPDATED(targetHouseId, status)`
  - `HOUSE_INVITE_RECEIVED(invite)`
  - `HOUSE_SOS_RECEIVED(sosData)`

---

## 5. Boundaries & Non-Goals

- **MUST NOT** depend on `Reputation`, `Tracker`, `QuestSync`, `HeadHunter`, or `Diagrams`.
- **MUST NOT** render main window tabs (UI belongs to `core-ui` or extensions; only the self-contained `UI/InvitePopup.lua` modal lives here).
- **MUST NOT** use `SendAddonMessage` over `"CHANNEL"`.

---

## 6. Test Coverage

- `Crypto`: SHA-256 test vectors, HMAC determinism, Adler-32, House ID derivation, challenge verification, manifest canonicalization & tamper rejection.
- `House`: founding, co-founder promotion/last-patriarch guard, `LEADERS_ONLY` vs `ANY_VERIFIED_MEMBER`, kinship assignment, invite/password flows, key backup export/import, diplomacy, remote manifest rejection on invalid signature or stale version.
- `ChatChannel`: badge formatting, denied/unverified filtering, password restoration, `/fl sos` payload and Allied relay.
