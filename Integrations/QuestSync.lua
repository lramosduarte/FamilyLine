local _, ns = ...

local QuestSync = {}
ns.QuestSync = QuestSync

QuestSync.EXT_ID = "questsync"
QuestSync.DEBOUNCE_SECONDS = 4

local initialized = false
local debouncePending = false
local lastBroadcastSig = nil
local eventFrame = nil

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
        compactKey = ns.Api.CompactName(senderFullName),
        rev = tonumber(rev) or 1,
        level = tonumber(lvl) or 0,
        raceMask = tonumber(rMask) or 0,
        classMask = tonumber(cMask) or 0,
        active = active,
        ts = nowTs or ns.Api.GetServerTime(),
    }
end

function QuestSync.BuildLocalSnapshot()
    local me = ns.Api.SafeUnitIdentity("player")
    local cdb = ns.DB.GetCharDB()
    cdb.questSync = cdb.questSync or { lastRev = 0, memberSnapshots = {} }
    cdb.questSync.lastRev = (cdb.questSync.lastRev or 0) + 1

    return {
        fullName = me and me.fullName or "Player",
        rev = cdb.questSync.lastRev,
        level = me and me.level or 0,
        raceMask = ns.QuestieAdapter.GetPlayerRaceMask() or 0,
        classMask = ns.QuestieAdapter.GetPlayerClassMask() or 0,
        active = ns.Api.GetActiveQuests(),
        ts = ns.Api.GetServerTime(),
    }
end

function QuestSync.BuildLocalSolverState()
    local me = ns.Api.SafeUnitIdentity("player")
    return {
        level = me and me.level or 0,
        raceMask = ns.QuestieAdapter.GetPlayerRaceMask() or 0,
        classMask = ns.QuestieAdapter.GetPlayerClassMask() or 0,
        active = ns.Api.GetActiveQuests(),
        isCompleted = ns.Api.IsQuestCompleted,
    }
end

function QuestSync.BroadcastSnapshot(force)
    local myHouse = ns.House and ns.House.GetMyHouse()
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
    local myHouse = ns.House and ns.House.GetMyHouse()
    if not myHouse or not ns.House.GetMember(myHouse, senderFullName) then
        return false -- Strictly scoped to verified members of your own House
    end

    if msgType == "STATE" then
        local snap = QuestSync.DeserializeSnapshot(senderFullName, payload, meta and meta.ts)
        if not snap or not snap.compactKey then return false end
        local cdb = ns.DB.GetCharDB()
        cdb.questSync = cdb.questSync or { lastRev = 0, memberSnapshots = {} }
        cdb.questSync.memberSnapshots[snap.compactKey] = snap
        ns.FireCallback("QUEST_SYNC_UPDATED", snap.fullName, snap)
        return true
    elseif msgType == "REQ" then
        QuestSync.BroadcastSnapshot(true)
        return true
    end
    return false
end

function QuestSync.GetMemberSnapshots()
    local cdb = ns.DB.GetCharDB()
    local map = (cdb.questSync and cdb.questSync.memberSnapshots) or {}
    local list = {}
    for _, snap in pairs(map) do
        list[#list + 1] = snap
    end
    table.sort(list, function(a, b) return tostring(a.fullName) < tostring(b.fullName) end)
    return list
end

function QuestSync.GetCatchUpPlanForMember(memberFullName)
    local ck = ns.Api.CompactName(memberFullName)
    if not ck then return nil end
    local cdb = ns.DB.GetCharDB()
    local snap = cdb.questSync and cdb.questSync.memberSnapshots and cdb.questSync.memberSnapshots[ck]
    if not snap then return nil end
    return ns.ChainSolver.SolveForFriend(snap, QuestSync.BuildLocalSolverState(), ns.QuestieAdapter)
end

local function ScheduleDebouncedBroadcast()
    if debouncePending then return end
    debouncePending = true
    ns.Api.After(QuestSync.DEBOUNCE_SECONDS, function()
        debouncePending = false
        QuestSync.BroadcastSnapshot(false)
    end)
end

function QuestSync.Init()
    if initialized then return true end
    initialized = true

    ns.QuestieAdapter.Init()

    FamilyLineAPI.RegisterSyncHandler(QuestSync.EXT_ID, function(sender, msgType, payload, meta)
        QuestSync.OnHouseMessage(sender, msgType, payload, meta)
    end)

    -- Register Dossier section for verified members of your own House
    FamilyLineAPI.RegisterDossierSection({
        id = "questsync_summary",
        title = "Quest Sync",
        order = 15,
        shouldShow = function(ctx)
            if not ctx or ctx.isEnemy or not ctx.fullName then return false end
            local myHouse = ns.House and ns.House.GetMyHouse()
            if not myHouse then return false end
            local me = ns.Api.SafeUnitIdentity("player")
            if me and ns.Api.SameCharacter(me.fullName, ctx.fullName) then return false end
            return ns.House.GetMember(myHouse, ctx.fullName) ~= nil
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

    eventFrame = CreateFrame("Frame")
    eventFrame:RegisterEvent("QUEST_ACCEPTED")
    eventFrame:RegisterEvent("QUEST_REMOVED")
    eventFrame:RegisterEvent("QUEST_TURNED_IN")
    eventFrame:RegisterEvent("QUEST_WATCH_UPDATE")
    eventFrame:SetScript("OnEvent", function()
        ScheduleDebouncedBroadcast()
    end)

    ns.RegisterCallback("HOUSE_UPDATED", function()
        ScheduleDebouncedBroadcast()
    end)
    return true
end
