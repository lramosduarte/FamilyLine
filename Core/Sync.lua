local _, ns = ...

local Sync = {}
ns.Sync = Sync

Sync.FORMAT_VERSION = "FL1"
Sync.CHUNK_SIZE = 210
Sync.MAX_CHUNKS = 64
Sync.REASSEMBLY_TTL = 30
Sync.GOSSIP_INTERVAL = 120          -- 2 minutes out-of-combat gossip tick
Sync.PEER_SYNC_COOLDOWN = 900       -- 15 minutes per-peer gossip cooldown
Sync.MAX_DELTA_EVENTS = 40
Sync.FLUSH_INTERVAL = 0.5
Sync.MAX_SEND_PER_FLUSH = 2

local outQueue = {}                 -- FIFO queue of { chatType, target, text }
local reassembly = {}               -- [senderCompact:msgId] = { total, count, pieces, ts }
local msgSeq = 0
local backoffUntil = 0
local lastGroupHelloTs = 0
local enabled = false
local eventFrame = nil
local flushScheduled = false

Sync.stats = {
    sentPackets = 0,
    receivedPackets = 0,
    receivedMessages = 0,
    corruptDropped = 0,
    lockdownBackoffs = 0,
    throttleBackoffs = 0,
    lastSyncTs = 0,
}

local function Now(nowTs)
    return nowTs or ns.Api.GetServerTime()
end

-- ============================================================
-- Percent-Encoding & Wire Framing (Adler-32 + 210B Chunks)
-- ============================================================
function Sync.Escape(str)
    if str == nil then return "" end
    return (tostring(str):gsub("([%%|;=,#\r\n:])", function(c)
        return string.format("%%%02X", string.byte(c))
    end))
end

function Sync.Unescape(str)
    if not str then return "" end
    return (tostring(str):gsub("%%(%x%x)", function(hex)
        return string.char(tonumber(hex, 16))
    end))
end

function Sync.PackEnvelope(msgType, payload)
    local body = Sync.FORMAT_VERSION .. ";" .. tostring(msgType) .. ";" .. tostring(payload or "")
    local csum = ns.Crypto.Adler32Hex(body)
    return body .. "#" .. csum
end

function Sync.UnpackEnvelope(raw)
    if type(raw) ~= "string" then return nil, nil, "NOT_STRING" end
    local body, csum = raw:match("^(.-)#(%x%x%x%x%x%x%x%x)$")
    if not body or not csum then
        return nil, nil, "BAD_FORMAT"
    end
    if ns.Crypto.Adler32Hex(body) ~= csum:lower() then
        return nil, nil, "BAD_CHECKSUM"
    end
    local ver, msgType, payload = body:match("^([^;]+);([^;]+);(.*)$")
    if ver ~= Sync.FORMAT_VERSION or not msgType then
        return nil, nil, "BAD_VERSION"
    end
    return msgType, payload, nil
end

function Sync.ChunkEnvelope(envelope)
    if #envelope <= Sync.CHUNK_SIZE then
        return { envelope }
    end
    msgSeq = (msgSeq % 65535) + 1
    local msgId = string.format("%x", msgSeq)
    local headerOverhead = #("C:" .. msgId .. ":64:64:")
    local pieceLen = math.max(32, Sync.CHUNK_SIZE - headerOverhead)
    local total = math.ceil(#envelope / pieceLen)
    if total > Sync.MAX_CHUNKS then
        return nil, "MESSAGE_TOO_LARGE"
    end
    local chunks = {}
    for idx = 1, total do
        local startPos = (idx - 1) * pieceLen + 1
        local piece = envelope:sub(startPos, startPos + pieceLen - 1)
        chunks[idx] = string.format("C:%s:%d:%d:%s", msgId, idx, total, piece)
    end
    return chunks, nil
end

local function PruneReassembly(now)
    for k, entry in pairs(reassembly) do
        if (now - (entry.ts or 0)) > Sync.REASSEMBLY_TTL then
            reassembly[k] = nil
        end
    end
end

function Sync.ReassembleChunk(senderCompact, rawChunk, nowTs)
    local now = Now(nowTs)
    PruneReassembly(now)

    if not rawChunk:match("^C:") then
        return rawChunk, true
    end

    local msgId, idxStr, totalStr, piece = rawChunk:match("^C:([^:]+):(%d+):(%d+):(.*)$")
    local idx = tonumber(idxStr)
    local total = tonumber(totalStr)
    if not msgId or not idx or not total or idx < 1 or idx > total or total > Sync.MAX_CHUNKS then
        Sync.stats.corruptDropped = Sync.stats.corruptDropped + 1
        return nil, false
    end

    local key = tostring(senderCompact or "unknown") .. ":" .. msgId
    local entry = reassembly[key]
    if not entry or entry.total ~= total then
        entry = { total = total, count = 0, pieces = {}, ts = now }
        reassembly[key] = entry
    end
    if not entry.pieces[idx] then
        entry.pieces[idx] = piece
        entry.count = entry.count + 1
    end
    entry.ts = now

    if entry.count == entry.total then
        reassembly[key] = nil
        return table.concat(entry.pieces), true
    end
    return nil, false
end

-- ============================================================
-- Domain Serializers (House, PvP Event, Same-Faction Rating)
-- ============================================================
function Sync.SerializeHouseManifest(house)
    if type(house) ~= "table" then return nil end
    local E = Sync.Escape
    local memParts = {}
    for ck, m in pairs(house.members or {}) do
        memParts[#memParts + 1] = table.concat({
            E(ck),
            E(m.fullName or ""),
            E(m.role or "MEMBER"),
            E(m.relation or ""),
            E(m.relatedTo or ""),
            E(m.verifiedBy or ""),
            tostring(m.verifiedAt or 0),
        }, ":")
    end
    local denParts = {}
    for ck, d in pairs(house.denied or {}) do
        denParts[#denParts + 1] = E(ck) .. ":" .. E((type(d) == "table" and d.fullName) or "")
    end
    local dipParts = {}
    for hid, st in pairs(house.diplomacy or {}) do
        dipParts[#dipParts + 1] = E(hid) .. "=" .. E(st)
    end

    return table.concat({
        E(house.houseId),
        E(house.surname),
        E(house.displayName),
        E(house.founderKey),
        E(house.founderName),
        E(house.pubFingerprint),
        tostring(house.manifestVersion or 1),
        E(house.verifyPolicy),
        E(house.joinPolicy),
        E(house.channelName or ""),
        E(house.signature or ""),
        E(house.lastSigner or ""),
        tostring(house.updatedAt or 0),
        table.concat(memParts, ","),
        table.concat(denParts, ","),
        table.concat(dipParts, ","),
    }, "|")
end

local function SplitFields(str, sep)
    local out = {}
    local start = 1
    while true do
        local pos = str:find(sep, start, true)
        if not pos then
            out[#out + 1] = str:sub(start)
            break
        end
        out[#out + 1] = str:sub(start, pos - 1)
        start = pos + #sep
    end
    return out
end

function Sync.DeserializeHouseManifest(payload)
    if type(payload) ~= "string" then return nil end
    local U = Sync.Unescape
    local f = SplitFields(payload, "|")
    if #f < 16 then return nil end

    local members = {}
    if f[14] ~= "" then
        for _, item in ipairs(SplitFields(f[14], ",")) do
            local mp = SplitFields(item, ":")
            if #mp >= 3 then
                local ck = U(mp[1])
                members[ck] = {
                    compactKey = ck,
                    fullName = U(mp[2]),
                    role = U(mp[3]),
                    relation = mp[4] ~= "" and U(mp[4]) or nil,
                    relatedTo = mp[5] ~= "" and U(mp[5]) or nil,
                    verifiedBy = mp[6] ~= "" and U(mp[6]) or nil,
                    verifiedAt = tonumber(mp[7]) or 0,
                }
            end
        end
    end

    local denied = {}
    if f[15] ~= "" then
        for _, item in ipairs(SplitFields(f[15], ",")) do
            local dp = SplitFields(item, ":")
            if #dp >= 1 and dp[1] ~= "" then
                local ck = U(dp[1])
                denied[ck] = { fullName = dp[2] and U(dp[2]) or ck }
            end
        end
    end

    local diplomacy = {}
    if f[16] ~= "" then
        for _, item in ipairs(SplitFields(f[16], ",")) do
            local k, v = item:match("^([^=]+)=(.*)$")
            if k and v then
                diplomacy[U(k)] = U(v)
            end
        end
    end

    return {
        houseId = U(f[1]),
        surname = U(f[2]),
        displayName = U(f[3]),
        founderKey = U(f[4]),
        founderName = U(f[5]),
        pubFingerprint = U(f[6]),
        manifestVersion = tonumber(f[7]) or 1,
        verifyPolicy = U(f[8]),
        joinPolicy = U(f[9]),
        channelName = f[10] ~= "" and U(f[10]) or nil,
        signature = f[11] ~= "" and U(f[11]) or nil,
        lastSigner = f[12] ~= "" and U(f[12]) or nil,
        updatedAt = tonumber(f[13]) or 0,
        members = members,
        denied = denied,
        diplomacy = diplomacy,
    }
end

function Sync.SerializePvPEvent(ev)
    if type(ev) ~= "table" then return nil end
    local E = Sync.Escape
    local tags = {}
    if type(ev.tags) == "table" then
        for i = 1, #ev.tags do tags[i] = E(ev.tags[i]) end
    end
    return table.concat({
        E(ev.id or ""),
        tostring(ev.ts or 0),
        E(ev.kind or ""),
        E(ev.surname or ""),
        E(ev.killer or ""),
        E(ev.victim or ""),
        E(ev.zone or ""),
        E(ev.reporter or ""),
        ev.againstMyHouse and "1" or "0",
        table.concat(tags, ","),
    }, "|")
end

function Sync.DeserializePvPEvent(payload)
    if type(payload) ~= "string" then return nil end
    local U = Sync.Unescape
    local f = SplitFields(payload, "|")
    if #f < 10 then return nil end
    local tags = {}
    if f[10] ~= "" then
        for _, t in ipairs(SplitFields(f[10], ",")) do
            if t ~= "" then tags[#tags + 1] = U(t) end
        end
    end
    return {
        externalEventId = f[1] ~= "" and U(f[1]) or nil,
        ts = tonumber(f[2]) or 0,
        kind = U(f[3]),
        surname = U(f[4]),
        killer = f[5] ~= "" and U(f[5]) or nil,
        victim = f[6] ~= "" and U(f[6]) or nil,
        zone = f[7] ~= "" and U(f[7]) or nil,
        reporter = f[8] ~= "" and U(f[8]) or nil,
        againstMyHouse = f[9] == "1",
        tags = tags,
        source = "peer",
    }
end

function Sync.SerializeRating(targetKey, r)
    local E = Sync.Escape
    local tags = {}
    if type(r.tags) == "table" then
        for i = 1, #r.tags do tags[i] = E(r.tags[i]) end
    end
    return table.concat({
        E(targetKey),
        E(r.author or ""),
        tostring(r.sentiment or 0),
        tostring(r.ts or 0),
        table.concat(tags, ","),
    }, "|")
end

function Sync.DeserializeRating(payload)
    local U = Sync.Unescape
    local f = SplitFields(payload, "|")
    if #f < 5 then return nil end
    local tags = {}
    if f[5] ~= "" then
        for _, t in ipairs(SplitFields(f[5], ",")) do
            if t ~= "" then tags[#tags + 1] = U(t) end
        end
    end
    return {
        targetKey = U(f[1]),
        author = U(f[2]),
        sentiment = tonumber(f[3]) or 0,
        ts = tonumber(f[4]) or 0,
        tags = tags,
    }
end

-- ============================================================
-- Digest & Peer LRU Cache (Ring 3 Mesh)
-- ============================================================
local function IsP2PRelayableEvent(ev)
    if not ev then return false end
    if ev.localOnly then return false end
    local src = ev.source or "local"
    return (src == "local" or src == "p2p" or src == "sync")
end

function Sync.ComputeDigest()
    local db = ns.DB.GetAccountDB()
    local hKeys = {}
    for hid, h in pairs(db.houses or {}) do
        hKeys[#hKeys + 1] = hid .. ":" .. tostring(h.manifestVersion or 0)
    end
    table.sort(hKeys)

    local newestEventTs = 0
    local eventCount = 0
    for _, ev in pairs(db.events or {}) do
        if IsP2PRelayableEvent(ev) then -- External extension events default to local enrichment (anti-flood)
            eventCount = eventCount + 1
            if (ev.ts or 0) > newestEventTs then
                newestEventTs = ev.ts
            end
        end
    end

    local raw = table.concat(hKeys, ",") .. "|" .. tostring(eventCount) .. "|" .. tostring(newestEventTs)
    return ns.Crypto.Adler32Hex(raw), newestEventTs
end

function Sync.TouchPeer(fullName, nowTs)
    local compactKey = ns.Api.CompactName(fullName)
    if not compactKey then return nil end
    local me = ns.Api.SafeUnitIdentity("player")
    if me and me.compactKey == compactKey then
        return nil
    end

    local now = Now(nowTs)
    local db = ns.DB.GetAccountDB()
    local existing = db.peers[compactKey]
    if existing then
        existing.fullName = fullName
        existing.lastSeenTs = now
    else
        db.peers[compactKey] = {
            compactKey = compactKey,
            fullName = fullName,
            lastSeenTs = now,
            lastSyncedTs = 0,
        }
    end

    -- Enforce LRU cap (MAX_PEERS = 200)
    local count = 0
    local oldestKey, oldestTs = nil, math.huge
    for k, p in pairs(db.peers) do
        count = count + 1
        if (p.lastSeenTs or 0) < oldestTs then
            oldestTs = p.lastSeenTs or 0
            oldestKey = k
        end
    end
    if count > ns.DB.MAX_PEERS and oldestKey then
        db.peers[oldestKey] = nil
    end
    return db.peers[compactKey]
end

function Sync.GetPeerCount()
    local n = 0
    for _ in pairs(ns.DB.GetAccountDB().peers or {}) do
        n = n + 1
    end
    return n
end

-- ============================================================
-- Outbound Queue & Rate Limiter (Never Uses "CHANNEL")
-- ============================================================
local function ScheduleFlush()
    if flushScheduled then return end
    flushScheduled = true
    ns.Api.After(Sync.FLUSH_INTERVAL, function()
        flushScheduled = false
        Sync.FlushQueue()
    end)
end

function Sync.Enqueue(chatType, target, msgType, payload)
    if chatType == "CHANNEL" then
        return false, "CHANNEL_BLOCKED"
    end
    local envelope = Sync.PackEnvelope(msgType, payload)
    local chunks, err = Sync.ChunkEnvelope(envelope)
    if not chunks then
        return false, err
    end
    for i = 1, #chunks do
        outQueue[#outQueue + 1] = {
            chatType = chatType,
            target = target,
            text = chunks[i],
        }
    end
    ScheduleFlush()
    return true, #chunks
end

function Sync.FlushQueue(nowTs)
    local now = Now(nowTs)
    if #outQueue == 0 then return 0 end
    if ns.Api.InCombatLockdown() or now < backoffUntil then
        ScheduleFlush()
        return 0
    end

    local sent = 0
    while sent < Sync.MAX_SEND_PER_FLUSH and #outQueue > 0 do
        local item = table.remove(outQueue, 1)
        local res = ns.Api.SendAddonMessage(ns.ADDON_PREFIX, item.text, item.chatType, item.target)
        if ns.Api.IsSendSuccess(res) then
            sent = sent + 1
            Sync.stats.sentPackets = Sync.stats.sentPackets + 1
        elseif ns.Api.IsSendLockdown(res) then
            table.insert(outQueue, 1, item)
            backoffUntil = now + 10
            Sync.stats.lockdownBackoffs = Sync.stats.lockdownBackoffs + 1
            break
        elseif ns.Api.IsSendThrottled(res) then
            table.insert(outQueue, 1, item)
            backoffUntil = now + 5
            Sync.stats.throttleBackoffs = Sync.stats.throttleBackoffs + 1
            break
        else
            -- Non-retryable (e.g. NOT_IN_GUILD=10, NOT_IN_GROUP=5): drop cleanly
            ns.Debug("Sync drop (" .. tostring(item.chatType) .. ") res=" .. tostring(res))
        end
    end

    if #outQueue > 0 then
        ScheduleFlush()
    end
    return sent
end

function Sync.FlushAllForTests(nowTs)
    local total = 0
    local guard = 0
    while #outQueue > 0 and guard < 200 do
        guard = guard + 1
        local n = Sync.FlushQueue(nowTs)
        total = total + n
        if n == 0 then break end
    end
    return total
end

function Sync.GetQueueLength()
    return #outQueue
end

function Sync.ClearQueue()
    outQueue = {}
    backoffUntil = 0
end

-- ============================================================
-- High-Level Ring Senders (Ring 1 House/Allies, Ring 2 Group/Guild, Ring 3 Gossip)
-- ============================================================
function Sync.BuildHelloPayload()
    local digest, newestTs = Sync.ComputeDigest()
    local myHouse = ns.House and ns.House.GetMyHouse()
    local hid = myHouse and myHouse.houseId or ""
    local hver = myHouse and tostring(myHouse.manifestVersion or 0) or "0"
    return table.concat({
        tostring(ns.PROTOCOL_VERSION),
        digest,
        tostring(newestTs),
        Sync.Escape(hid),
        hver,
    }, "|")
end

function Sync.SendHello(chatType, target)
    return Sync.Enqueue(chatType, target, "HELLO", Sync.BuildHelloPayload())
end

function Sync.PushHouseManifest(house, chatType, target)
    local ser = Sync.SerializeHouseManifest(house)
    if not ser then return false end
    return Sync.Enqueue(chatType, target, "HOUSE", ser)
end

-- Ring 1: Push to online verified House members (+ optional Allied House known peers)
function Sync.SendToHouse(extId, msgType, payload)
    local members = ns.House and ns.House.GetOnlineMembers() or {}
    local me = ns.Api.SafeUnitIdentity("player")
    local myKey = me and me.compactKey
    local extPayload = Sync.Escape(extId) .. "|" .. Sync.Escape(msgType) .. "|" .. Sync.Escape(payload or "")
    local count = 0
    for i = 1, #members do
        local m = members[i]
        if m.compactKey ~= myKey and m.fullName then
            local ok = Sync.Enqueue("WHISPER", m.fullName, "EXT", extPayload)
            if ok then count = count + 1 end
        end
    end
    return count > 0, count
end

function Sync.SendToPeer(extId, targetFullName, msgType, payload)
    if not targetFullName or targetFullName == "" then
        return false, "TARGET_REQUIRED"
    end
    local extPayload = Sync.Escape(extId) .. "|" .. Sync.Escape(msgType) .. "|" .. Sync.Escape(payload or "")
    return Sync.Enqueue("WHISPER", targetFullName, "EXT", extPayload)
end

-- ============================================================
-- House Invite & Password-Join Wire Flows (Ring 1 WHISPER)
-- ============================================================
function Sync.SendHouseInvite(targetFullName, opts)
    local inv, err = ns.House.CreateInvite(targetFullName, opts)
    if not inv then return false, err end
    local E = Sync.Escape
    local payload = table.concat({
        E(inv.inviteId),
        E(inv.houseId),
        E(inv.houseDisplayName),
        E(inv.surname),
        E(inv.relation or ""),
        E(inv.relatedTo or ""),
        E(inv.channelName or ""),
    }, "|")
    local ok, qErr = Sync.Enqueue("WHISPER", inv.targetFullName, "INVITE", payload)
    return ok, ok and inv or qErr
end

function Sync.SendInviteAccept(invite)
    if type(invite) ~= "table" or not invite.inviter or not invite.houseId then
        return false, "INVALID_INVITE"
    end
    local E = Sync.Escape
    local payload = table.concat({
        E(invite.inviteId or ""),
        E(invite.houseId),
        E(invite.relation or ""),
        E(invite.relatedTo or ""),
    }, "|")
    return Sync.Enqueue("WHISPER", invite.inviter, "INVITE_ACCEPT", payload)
end

function Sync.SendPasswordJoinRequest(houseId, password, leaderFullName)
    if not leaderFullName or leaderFullName == "" then
        return false, "LEADER_REQUIRED"
    end
    local req, err = ns.House.BuildPasswordJoinRequest(houseId, password)
    if not req then return false, err end
    local E = Sync.Escape
    local payload = table.concat({
        E(req.houseId),
        E(req.applicantFullName),
        E(req.nonce),
        E(req.challenge),
    }, "|")
    return Sync.Enqueue("WHISPER", leaderFullName, "JOIN_REQ", payload)
end

function Sync.SendJoinAck(targetFullName, house)
    if not targetFullName or not house then return false end
    Sync.PushHouseManifest(house, "WHISPER", targetFullName)
    local chanPass = ns.DB.GetCharDB().houseChannelPassword or ""
    local payload = Sync.Escape(house.houseId) .. "|" .. Sync.Escape(chanPass)
    return Sync.Enqueue("WHISPER", targetFullName, "JOIN_ACK", payload)
end

function Sync.BroadcastHouseUpdate(house)
    if not house then return 0 end
    local me = ns.Api.SafeUnitIdentity("player")
    local myKey = me and me.compactKey
    local sent = 0

    -- Ring 1: online House members
    local online = ns.House.GetOnlineMembers(house.houseId)
    for i = 1, #online do
        if online[i].compactKey ~= myKey then
            if Sync.PushHouseManifest(house, "WHISPER", online[i].fullName) then
                sent = sent + 1
            end
        end
    end

    -- Ring 2: party / raid if grouped
    if ns.Api.IsInRaid() then
        Sync.PushHouseManifest(house, "RAID")
    elseif ns.Api.IsInGroup() then
        Sync.PushHouseManifest(house, "PARTY")
    end
    return sent
end

function Sync.RelaySOS(sosData)
    if not sosData or not sosData.houseId or not sosData.text then return 0 end
    local house = ns.House.GetHouse(sosData.houseId)
    if not house then return 0 end
    local payload = Sync.Escape(sosData.houseId) .. "|" .. Sync.Escape(sosData.text)
    local sent = 0

    -- Notify known online members of ALLIED Houses via Ring 1 WHISPER
    for alliedHouseId, status in pairs(house.diplomacy or {}) do
        if status == ns.House.DIPLOMACY.ALLIED then
            local allied = ns.House.GetHouse(alliedHouseId)
            if allied and allied.members then
                for ck, m in pairs(allied.members) do
                    local peer = ns.DB.GetAccountDB().peers[ck]
                    if peer and m.fullName then
                        if Sync.Enqueue("WHISPER", m.fullName, "SOS", payload) then
                            sent = sent + 1
                        end
                    end
                end
            end
        end
    end
    return sent
end

-- Ring 3: Pick stalest peer outside cooldown and initiate gentle WHISPER digest exchange
function Sync.GossipTick(nowTs)
    local now = Now(nowTs)
    if ns.Api.InCombatLockdown() then return false, "IN_COMBAT" end
    local peers = ns.DB.GetAccountDB().peers or {}
    local bestPeer = nil
    local oldestSync = math.huge

    for _, p in pairs(peers) do
        local sinceSync = now - (p.lastSyncedTs or 0)
        if sinceSync >= Sync.PEER_SYNC_COOLDOWN and (p.lastSyncedTs or 0) < oldestSync then
            oldestSync = p.lastSyncedTs or 0
            bestPeer = p
        end
    end

    if not bestPeer then
        return false, "NO_ELIGIBLE_PEER"
    end

    bestPeer.lastSyncedTs = now
    Sync.SendHello("WHISPER", bestPeer.fullName)
    return true, bestPeer.fullName
end

function Sync.SendDeltaToPeer(targetFullName, sinceTs)
    local db = ns.DB.GetAccountDB()
    local sent = 0

    -- Send known House manifests
    for _, h in pairs(db.houses or {}) do
        Sync.PushHouseManifest(h, "WHISPER", targetFullName)
        sent = sent + 1
    end

    -- Send recent relayable PvP events newer than sinceTs (capped at MAX_DELTA_EVENTS)
    local candidates = {}
    for _, ev in pairs(db.events or {}) do
        if (ev.ts or 0) > (sinceTs or 0) and IsP2PRelayableEvent(ev) then
            candidates[#candidates + 1] = ev
        end
    end
    table.sort(candidates, function(a, b) return (a.ts or 0) > (b.ts or 0) end)

    local limit = math.min(#candidates, Sync.MAX_DELTA_EVENTS)
    for i = 1, limit do
        local ser = Sync.SerializePvPEvent(candidates[i])
        if ser then
            Sync.Enqueue("WHISPER", targetFullName, "PVP", ser)
            sent = sent + 1
        end
    end

    -- Send same-faction ratings newer than sinceTs
    for targetKey, entry in pairs(db.sameFactionRep or {}) do
        for _, r in pairs(entry.ratings or {}) do
            if (r.ts or 0) > (sinceTs or 0) then
                Sync.Enqueue("WHISPER", targetFullName, "RATE", Sync.SerializeRating(targetKey, r))
                sent = sent + 1
            end
        end
    end

    return sent
end

-- ============================================================
-- Incoming Addon Message Handler
-- ============================================================
function Sync.OnAddonMessage(prefix, rawMessage, channel, sender, nowTs)
    if prefix ~= ns.ADDON_PREFIX then return false end
    local now = Now(nowTs)
    local cleanSender = ns.Api.StripRealm(sender)
    local senderCompact = ns.Api.CompactName(cleanSender)
    if not senderCompact then return false end

    local me = ns.Api.SafeUnitIdentity("player")
    if me and me.compactKey == senderCompact then
        return false -- Ignore own echoed messages
    end

    Sync.stats.receivedPackets = Sync.stats.receivedPackets + 1

    local envelope, complete = Sync.ReassembleChunk(senderCompact, rawMessage, now)
    if not complete or not envelope then
        return true
    end

    local msgType, payload, err = Sync.UnpackEnvelope(envelope)
    if err then
        Sync.stats.corruptDropped = Sync.stats.corruptDropped + 1
        ns.Debug("Dropped corrupt sync packet from " .. tostring(cleanSender) .. ": " .. tostring(err))
        return false
    end

    Sync.stats.receivedMessages = Sync.stats.receivedMessages + 1
    Sync.stats.lastSyncTs = now
    ns.DB.GetAccountDB().meta.lastSyncTs = now

    local peer = Sync.TouchPeer(cleanSender, now)
    if ns.House then
        local myHouse = ns.House.GetMyHouse()
        if myHouse and ns.House.GetMember(myHouse, cleanSender) then
            ns.House.MarkMemberOnline(cleanSender, true)
        end
    end

    if msgType == "HELLO" then
        local f = SplitFields(payload, "|")
        local remoteDigest = f[2]
        local remoteNewestTs = tonumber(f[3]) or 0
        local myDigest, myNewestTs = Sync.ComputeDigest()
        if remoteDigest ~= myDigest then
            -- Request missing data newer than our last known event (or last 7 days on first sync)
            local reqSince = (myNewestTs > 0) and (myNewestTs - 60) or (now - ns.DB.WEEK_SECONDS)
            if remoteNewestTs > myNewestTs or myNewestTs == 0 then
                Sync.Enqueue("WHISPER", cleanSender, "DELTA_REQ", tostring(math.max(0, reqSince)))
            end
            if peer then peer.lastSyncedTs = now end
        end
        ns.FireCallback("PEER_SYNCED", cleanSender, "HELLO")
    elseif msgType == "DELTA_REQ" then
        local sinceTs = tonumber(payload) or 0
        Sync.SendDeltaToPeer(cleanSender, sinceTs)
        ns.FireCallback("PEER_SYNCED", cleanSender, "DELTA_SENT")
    elseif msgType == "HOUSE" then
        local manifest = Sync.DeserializeHouseManifest(payload)
        if manifest and ns.House then
            local isDirect = (channel == "WHISPER" or channel == "PARTY" or channel == "RAID" or channel == "GUILD")
            ns.House.ApplyRemoteManifest(manifest, cleanSender, isDirect)
        end
    elseif msgType == "PVP" then
        local ev = Sync.DeserializePvPEvent(payload)
        if ev and ns.Reputation then
            ns.Reputation.RecordPvPEvent(ev)
        end
    elseif msgType == "RATE" then
        local r = Sync.DeserializeRating(payload)
        if r and ns.Reputation then
            ns.Reputation.RateSameFaction(r.targetKey, {
                sentiment = r.sentiment,
                tags = r.tags,
            }, r.author, true, r.ts)
        end
    elseif msgType == "SOS" then
        local f = SplitFields(payload, "|")
        local fromHouseId = Sync.Unescape(f[1] or "")
        local sosText = Sync.Unescape(f[2] or "")
        if sosText ~= "" then
            ns.Print("|cffff4444[Allied SOS]|r " .. sosText)
            ns.FireCallback("ALLIED_SOS_RECEIVED", fromHouseId, sosText, cleanSender)
        end
    elseif msgType == "INVITE" then
        local f = SplitFields(payload, "|")
        if #f >= 4 then
            local U = Sync.Unescape
            local inv = {
                inviteId = U(f[1]),
                houseId = U(f[2]),
                houseDisplayName = U(f[3]),
                surname = U(f[4]),
                relation = f[5] ~= "" and U(f[5]) or nil,
                relatedTo = f[6] ~= "" and U(f[6]) or nil,
                channelName = f[7] ~= "" and U(f[7]) or nil,
                inviter = cleanSender,
                ts = now,
            }
            ns.FireCallback("HOUSE_INVITE_RECEIVED", inv)
        end
    elseif msgType == "INVITE_ACCEPT" then
        local f = SplitFields(payload, "|")
        if #f >= 2 and ns.House then
            local U = Sync.Unescape
            local targetHouseId = U(f[2])
            local myHouse = ns.House.GetMyHouse()
            if myHouse and myHouse.houseId == targetHouseId and ns.House.CanVerify(myHouse) then
                local ok = ns.House.VerifyMember(cleanSender, {
                    relation = f[3] ~= "" and U(f[3]) or nil,
                    relatedTo = f[4] ~= "" and U(f[4]) or nil,
                })
                if ok then
                    Sync.SendJoinAck(cleanSender, myHouse)
                end
            end
        end
    elseif msgType == "JOIN_REQ" then
        local f = SplitFields(payload, "|")
        if #f >= 4 and ns.House then
            local U = Sync.Unescape
            local req = {
                houseId = U(f[1]),
                applicantFullName = cleanSender, -- Always trust WoW server-authenticated sender!
                nonce = U(f[3]),
                challenge = U(f[4]),
            }
            local ok, status = ns.House.HandlePasswordJoinRequest(req)
            if ok and status == "AUTO_APPROVED" then
                Sync.SendJoinAck(cleanSender, ns.House.GetMyHouse())
            elseif ok and status == "PENDING_APPROVAL" then
                ns.Print("New House join request from " .. cleanSender .. " (review in /fl -> My House).")
            end
        end
    elseif msgType == "JOIN_ACK" then
        local f = SplitFields(payload, "|")
        if #f >= 1 and ns.House then
            local U = Sync.Unescape
            local hid = U(f[1])
            local chanPass = f[2] and U(f[2]) or nil
            ns.House.JoinFromAcceptedManifest(hid, chanPass)
            ns.Print("Joined Family House " .. hid .. "!")
        end
    elseif msgType == "EXT" then
        local f = SplitFields(payload, "|")
        local extId = Sync.Unescape(f[1] or "")
        local extType = Sync.Unescape(f[2] or "")
        local extData = Sync.Unescape(f[3] or "")
        if extId ~= "" and ns.Ext then
            ns.Ext.DispatchSyncMessage(extId, cleanSender, extType, extData, {
                channel = channel,
                ts = now,
            })
        end
    end

    return true
end

function Sync.TriggerManualSync(targetFullName)
    if targetFullName and targetFullName ~= "" then
        return Sync.SendHello("WHISPER", targetFullName)
    end
    local triggered = 0
    if ns.Api.IsInRaid() then
        Sync.SendHello("RAID")
        triggered = triggered + 1
    elseif ns.Api.IsInGroup() then
        Sync.SendHello("PARTY")
        triggered = triggered + 1
    end
    Sync.SendHello("GUILD")
    triggered = triggered + 1

    local myHouse = ns.House and ns.House.GetMyHouse()
    if myHouse then
        triggered = triggered + Sync.BroadcastHouseUpdate(myHouse)
    end

    local okG = Sync.GossipTick()
    if okG then triggered = triggered + 1 end
    return triggered > 0, triggered
end

-- ============================================================
-- Lifecycle Wiring
-- ============================================================
function Sync.Enable()
    if enabled then return true end
    enabled = true

    -- Wire ExtensionAPI transport hooks
    ns._transport = {
        SendToHouse = Sync.SendToHouse,
        SendToPeer = Sync.SendToPeer,
    }

    ns.RegisterCallback("HOUSE_UPDATED", function(houseId, house)
        local myHouse = ns.House and ns.House.GetMyHouse()
        if myHouse and myHouse.houseId == houseId then
            Sync.BroadcastHouseUpdate(house)
        end
    end)

    ns.RegisterCallback("HOUSE_SOS_SENT", function(sosData)
        Sync.RelaySOS(sosData)
    end)

    eventFrame = CreateFrame("Frame")
    eventFrame:RegisterEvent("CHAT_MSG_ADDON")
    eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")

    eventFrame:SetScript("OnEvent", function(_, event, ...)
        if event == "CHAT_MSG_ADDON" then
            local prefix, msg, channel, sender = ...
            Sync.OnAddonMessage(prefix, msg, channel, sender)
        elseif event == "GROUP_ROSTER_UPDATE" then
            local now = Now()
            if (now - lastGroupHelloTs) >= 15 then
                lastGroupHelloTs = now
                if ns.Api.IsInRaid() then
                    Sync.SendHello("RAID")
                elseif ns.Api.IsInGroup() then
                    Sync.SendHello("PARTY")
                end
            end
        end
    end)

    -- Initial Ring 2 guild hello after short settle delay + periodic Ring 3 gossip loop
    ns.Api.After(5, function()
        Sync.SendHello("GUILD")
    end)

    local function GossipLoop()
        Sync.GossipTick()
        ns.Api.After(Sync.GOSSIP_INTERVAL, GossipLoop)
    end
    ns.Api.After(Sync.GOSSIP_INTERVAL, GossipLoop)

    return true
end
