if not FamilyLineAPI or (FamilyLineAPI.API_VERSION or 1) < 2 then return end

local _, extNs = ...

local QuestSync = {}
extNs.QuestSync = QuestSync

QuestSync.EXT_ID = "questsync"
QuestSync.DEBOUNCE_SECONDS = 4

local QUEST_EVENTS = {
    "QUEST_ACCEPTED",
    "QUEST_REMOVED",
    "QUEST_TURNED_IN",
    "QUEST_WATCH_UPDATE",
}

local enabled = false
local debouncePending = false
local lastBroadcastSig = nil
local eventFrame = nil
local houseCallbackRegistered = false

FamilyLineAPI.RegisterExtensionStrings(QuestSync.EXT_ID, "enUS", {
    TAB_QUEST_SYNC = "Quest Sync",
    QS_HEADER_FMT = "Quest Sync (%s)  |  House Members Synced: %d",
    QS_QDB_ACTIVE = "QuestieDB Active",
    QS_QDB_MISSING = "Basic Mode - QuestieDB not installed",
    QS_BTN_BROADCAST = "Broadcast My Quests",
    QS_BTN_REQUEST = "Request House Sync",
    QS_BROADCAST_OK = "Broadcasted your active quests to online House members.",
    QS_BROADCAST_SKIP = "Quest sync skipped (%s).",
    QS_REQUEST_SENT = "Requested quest snapshots from online House members.",
    QS_EMPTY_BODY = "No House member quest snapshots received yet.\n\nClick 'Broadcast My Quests' or 'Request House Sync' while House members are online.\n%s",
    QS_EMPTY_QDB_ON = "QuestieDB is active: prerequisite catch-up chains will be solved automatically.",
    QS_EMPTY_QDB_OFF = "Tip: install QuestieDB to unlock prerequisite catch-up chain solving.",
    QS_COMPARE_FMT = "Comparing with %s — Synced: %d | Ready: %d | Needs Prereqs: %d | Completed: %d",
    QS_CHECKLIST_HDR = "Catch-Up Checklist:",
    QS_TAG_IN_LOG = "[In Log]",
    QS_TAG_PICKUP = "[Pick Up]",
    QS_FROM_NPC = " — from %s",
    QS_FRIEND_ACTIVE = " [Friend's Quest]",
    QS_FULLY_SYNCED_FMT = "You are fully synced with %s's active quests!",
    QS_SYNCED_HDR = "Shared Active Quests:",
    QS_SYNCED_ROW_FMT = "  = %s (Them: %s | You: %s)",
    QS_INELIGIBLE_HDR = "Ineligible Quests:",
})

local function GetCharState()
    local db = FamilyLineAPI.GetExtensionCharDB(QuestSync.EXT_ID)
    if type(db) ~= "table" then
        return { lastRev = 0, memberSnapshots = {} }
    end
    db.lastRev = db.lastRev or 0
    db.memberSnapshots = db.memberSnapshots or {}
    return db
end

-- Compact serialization: rev|level|raceMask|classMask|qid:done:total:complete,...
function QuestSync.SerializeSnapshot(snap)
    local qParts = {}
    local qids = {}
    for qid in pairs(snap.active or {}) do
        qids[#qids + 1] = tonumber(qid)
    end
    table.sort(qids)
    for i = 1, #qids do
        local qid = qids[i]
        local q = snap.active[qid]
        qParts[#qParts + 1] = string.format(
            "%d:%d:%d:%d",
            qid,
            tonumber(q.done) or 0,
            tonumber(q.total) or 0,
            q.complete and 1 or 0
        )
    end
    return table.concat({
        tostring(snap.rev or 1),
        tostring(snap.level or 0),
        tostring(snap.raceMask or 0),
        tostring(snap.classMask or 0),
        table.concat(qParts, ","),
    }, "|")
end

function QuestSync.DeserializeSnapshot(senderFullName, raw, nowTs)
    if type(raw) ~= "string" then return nil end
    local rev, lvl, rMask, cMask, listStr = raw:match("^(%d+)|(%d+)|(%d+)|(%d+)|(.*)$")
    if not rev then return nil end
    local active = {}
    if listStr and listStr ~= "" then
        for token in listStr:gmatch("[^,]+") do
            local qid, done, total, comp = token:match("^(%d+):(%d+):(%d+):(%d+)$")
            local nQid = tonumber(qid)
            if nQid then
                active[nQid] = {
                    questId = nQid,
                    done = tonumber(done) or 0,
                    total = tonumber(total) or 0,
                    complete = comp == "1",
                }
            end
        end
    end
    return {
        fullName = senderFullName,
        compactKey = FamilyLineAPI.CompactName(senderFullName),
        rev = tonumber(rev) or 1,
        level = tonumber(lvl) or 0,
        raceMask = tonumber(rMask) or 0,
        classMask = tonumber(cMask) or 0,
        active = active,
        ts = nowTs or FamilyLineAPI.GetServerTime(),
    }
end

function QuestSync.BuildLocalSnapshot()
    local me = FamilyLineAPI.GetPlayerIdentity()
    local db = GetCharState()
    db.lastRev = (db.lastRev or 0) + 1

    return {
        fullName = me and me.fullName or "Player",
        rev = db.lastRev,
        level = me and me.level or 0,
        raceMask = extNs.QuestieAdapter.GetPlayerRaceMask() or 0,
        classMask = extNs.QuestieAdapter.GetPlayerClassMask() or 0,
        active = FamilyLineAPI.GetActiveQuests(),
        ts = FamilyLineAPI.GetServerTime(),
    }
end

function QuestSync.BuildLocalSolverState()
    local me = FamilyLineAPI.GetPlayerIdentity()
    return {
        level = me and me.level or 0,
        raceMask = extNs.QuestieAdapter.GetPlayerRaceMask() or 0,
        classMask = extNs.QuestieAdapter.GetPlayerClassMask() or 0,
        active = FamilyLineAPI.GetActiveQuests(),
        isCompleted = FamilyLineAPI.IsQuestCompleted,
    }
end

function QuestSync.BroadcastSnapshot(force)
    local myHouse = FamilyLineAPI.GetMyHouse()
    if not myHouse then return false, "NO_HOUSE" end

    local snap = QuestSync.BuildLocalSnapshot()
    local payload = QuestSync.SerializeSnapshot(snap)
    local sig = payload:gsub("^%d+|", "") -- ignore rev for change detection
    if not force and sig == lastBroadcastSig then
        return false, "UNCHANGED"
    end
    lastBroadcastSig = sig
    return FamilyLineAPI.SendToHouse(QuestSync.EXT_ID, "STATE", payload)
end

function QuestSync.OnHouseMessage(senderFullName, msgType, payload, meta)
    local myHouse = FamilyLineAPI.GetMyHouse()
    if not myHouse or not FamilyLineAPI.IsVerifiedMember(myHouse.houseId, senderFullName) then
        return false -- Strictly scoped to verified members of your own House
    end

    if msgType == "STATE" then
        local snap = QuestSync.DeserializeSnapshot(senderFullName, payload, meta and meta.ts)
        if not snap or not snap.compactKey then return false end
        local db = GetCharState()
        db.memberSnapshots[snap.compactKey] = snap
        FamilyLineAPI.FireCallback("QUEST_SYNC_UPDATED", snap.fullName, snap)
        return true
    elseif msgType == "REQ" then
        QuestSync.BroadcastSnapshot(true)
        return true
    end
    return false
end

function QuestSync.GetMemberSnapshots()
    local db = GetCharState()
    local map = db.memberSnapshots or {}
    local list = {}
    for _, snap in pairs(map) do
        list[#list + 1] = snap
    end
    table.sort(list, function(a, b) return tostring(a.fullName) < tostring(b.fullName) end)
    return list
end

function QuestSync.GetCatchUpPlanForMember(memberFullName)
    local ck = FamilyLineAPI.CompactName(memberFullName)
    if not ck then return nil end
    local db = GetCharState()
    local snap = db.memberSnapshots and db.memberSnapshots[ck]
    if not snap then return nil end
    return extNs.ChainSolver.SolveForFriend(snap, QuestSync.BuildLocalSolverState(), extNs.QuestieAdapter)
end

local function ScheduleDebouncedBroadcast()
    if not enabled or debouncePending then return end
    debouncePending = true
    FamilyLineAPI.After(QuestSync.DEBOUNCE_SECONDS, function()
        debouncePending = false
        if enabled then
            QuestSync.BroadcastSnapshot(false)
        end
    end)
end

local function OnHouseUpdated()
    ScheduleDebouncedBroadcast()
end

local function OnEnable()
    enabled = true
    extNs.QuestieAdapter.Init()

    if not eventFrame and type(_G.CreateFrame) == "function" then
        eventFrame = _G.CreateFrame("Frame")
        eventFrame:SetScript("OnEvent", function()
            ScheduleDebouncedBroadcast()
        end)
    end
    if eventFrame then
        for i = 1, #QUEST_EVENTS do
            eventFrame:RegisterEvent(QUEST_EVENTS[i])
        end
    end

    if not houseCallbackRegistered then
        houseCallbackRegistered = true
        FamilyLineAPI.RegisterCallback("HOUSE_UPDATED", OnHouseUpdated)
    end
end

local function OnDisable()
    enabled = false
    debouncePending = false
    if eventFrame then
        if type(eventFrame.UnregisterAllEvents) == "function" then
            eventFrame:UnregisterAllEvents()
        else
            for i = 1, #QUEST_EVENTS do
                eventFrame:UnregisterEvent(QUEST_EVENTS[i])
            end
        end
    end
    if houseCallbackRegistered then
        houseCallbackRegistered = false
        FamilyLineAPI.UnregisterCallback("HOUSE_UPDATED", OnHouseUpdated)
    end
end

FamilyLineAPI.RegisterSyncHandler(QuestSync.EXT_ID, function(sender, msgType, payload, meta)
    return QuestSync.OnHouseMessage(sender, msgType, payload, meta)
end)

FamilyLineAPI.RegisterDossierSection({
    id = "questsync_summary",
    extId = QuestSync.EXT_ID,
    title = "Quest Sync",
    order = 15,
    shouldShow = function(ctx)
        if not ctx or ctx.isEnemy or not ctx.fullName then return false end
        local myHouse = FamilyLineAPI.GetMyHouse()
        if not myHouse then return false end
        local me = FamilyLineAPI.GetPlayerIdentity()
        if me and FamilyLineAPI.SameCharacter(me.fullName, ctx.fullName) then return false end
        return FamilyLineAPI.IsVerifiedMember(myHouse.houseId, ctx.fullName)
    end,
    render = function(_, ctx)
        local plan = QuestSync.GetCatchUpPlanForMember(ctx.fullName)
        if not plan then
            return "No quest snapshot received yet (ask member to sync)."
        end
        return string.format(
            "Synced: %d | Ready: %d | Needs Catch-Up: %d (%d steps) | Done: %d",
            #plan.synced, #plan.ready, #plan.needsPrereqs, #plan.combinedSteps, #plan.completed
        )
    end,
})

FamilyLineAPI.RegisterSlashCommand("qsync", {
    extId = QuestSync.EXT_ID,
    usage = "/fl qsync",
    helpText = "Broadcast active quests to online House members",
    handler = function()
        local ok, res = QuestSync.BroadcastSnapshot(true)
        if ok then
            FamilyLineAPI.Print(FamilyLineAPI.GetString("QS_BROADCAST_OK", "Broadcasted your active quests to online House members."))
        else
            FamilyLineAPI.Warn(string.format(FamilyLineAPI.GetString("QS_BROADCAST_SKIP", "Quest sync skipped (%s)."), tostring(res)))
        end
    end,
})

FamilyLineAPI.RegisterExtension(QuestSync.EXT_ID, {
    name = "Family Quest Sync",
    version = FamilyLineAPI.CORE_VERSION or "0.4.0",
    description = "House quest comparison and QuestieDB catch-up chains",
    category = "integration",
    defaultEnabled = true,
    optionalDeps = { "QuestieDB", "Questie" },
    onEnable = OnEnable,
    onDisable = OnDisable,
})
