if not FamilyLineAPI or (FamilyLineAPI.API_VERSION or 1) < 2 then return end

local _, extNs = ...

local QuestSyncTab = {}
extNs.QuestSyncTab = QuestSyncTab

local selectedMemberName = nil
local activePanel = nil

local function S(key, fallback)
    return FamilyLineAPI.GetString(key, fallback or key)
end

function QuestSyncTab.SelectMember(fullName)
    selectedMemberName = fullName
end

function QuestSyncTab.RenderInto(panel)
    if not panel then return end
    activePanel = panel

    if not panel._qsBuilt then
        panel._qsBuilt = true
        if panel.infoText then panel.infoText:Hide() end

        panel.qsHeader = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        panel.qsHeader:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, -10)
        panel.qsHeader:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -14, -10)
        panel.qsHeader:SetJustifyH("LEFT")

        local syncBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        syncBtn:SetSize(150, 22)
        syncBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, -34)
        syncBtn:SetText(S("QS_BTN_BROADCAST", "Broadcast My Quests"))
        syncBtn:SetScript("OnClick", function()
            local ok, res = extNs.QuestSync.BroadcastSnapshot(true)
            if ok then
                FamilyLineAPI.Print(S("QS_BROADCAST_OK", "Broadcasted your active quests to online House members."))
            else
                FamilyLineAPI.Warn(string.format(S("QS_BROADCAST_SKIP", "Quest sync skipped (%s)."), tostring(res)))
            end
            QuestSyncTab.RenderInto(panel)
        end)
        panel.syncBtn = syncBtn

        local reqBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        reqBtn:SetSize(136, 22)
        reqBtn:SetPoint("LEFT", syncBtn, "RIGHT", 8, 0)
        reqBtn:SetText(S("QS_BTN_REQUEST", "Request House Sync"))
        reqBtn:SetScript("OnClick", function()
            FamilyLineAPI.SendToHouse(extNs.QuestSync.EXT_ID, "REQ", "1")
            FamilyLineAPI.Print(S("QS_REQUEST_SENT", "Requested quest snapshots from online House members."))
        end)
        panel.reqBtn = reqBtn

        panel.memberBtns = {}
        for i = 1, 5 do
            local mBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
            mBtn:SetSize(110, 20)
            mBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 14 + (i - 1) * 114, -62)
            mBtn:Hide()
            panel.memberBtns[i] = mBtn
        end

        panel.qsBody = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        panel.qsBody:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, -90)
        panel.qsBody:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -14, 14)
        panel.qsBody:SetJustifyH("LEFT")
        panel.qsBody:SetJustifyV("TOP")
    end

    if panel.syncBtn then panel.syncBtn:SetText(S("QS_BTN_BROADCAST", "Broadcast My Quests")) end
    if panel.reqBtn then panel.reqBtn:SetText(S("QS_BTN_REQUEST", "Request House Sync")) end

    local hasQdb = extNs.QuestieAdapter and extNs.QuestieAdapter.IsAvailable()
    local snaps = extNs.QuestSync.GetMemberSnapshots()

    for i = 1, #(panel.memberBtns or {}) do
        local btn = panel.memberBtns[i]
        local snap = snaps[i]
        if snap then
            local shortName = FamilyLineAPI.SplitFullName(snap.fullName) or snap.fullName
            btn:SetText(shortName)
            btn:SetScript("OnClick", function()
                selectedMemberName = snap.fullName
                QuestSyncTab.RenderInto(panel)
            end)
            btn:Show()
        else
            btn:Hide()
        end
    end

    panel.qsHeader:SetText(string.format(
        S("QS_HEADER_FMT", "Quest Sync (%s)  |  House Members Synced: %d"),
        hasQdb and S("QS_QDB_ACTIVE", "QuestieDB Active") or S("QS_QDB_MISSING", "Basic Mode - QuestieDB not installed"),
        #snaps
    ))

    if #snaps == 0 then
        panel.qsBody:SetText(string.format(
            S("QS_EMPTY_BODY", "No House member quest snapshots received yet.\n\nClick 'Broadcast My Quests' or 'Request House Sync' while House members are online.\n%s"),
            hasQdb and S("QS_EMPTY_QDB_ON", "QuestieDB is active: prerequisite catch-up chains will be solved automatically.")
                or S("QS_EMPTY_QDB_OFF", "Tip: install QuestieDB to unlock prerequisite catch-up chain solving.")
        ))
        return
    end

    if not selectedMemberName then
        selectedMemberName = snaps[1].fullName
    end
    local plan = extNs.QuestSync.GetCatchUpPlanForMember(selectedMemberName)
    if not plan then
        selectedMemberName = snaps[1].fullName
        plan = extNs.QuestSync.GetCatchUpPlanForMember(selectedMemberName)
    end

    local lines = {}
    lines[#lines + 1] = string.format(
        S("QS_COMPARE_FMT", "Comparing with %s — Synced: %d | Ready: %d | Needs Prereqs: %d | Completed: %d"),
        plan.friendName, #plan.synced, #plan.ready, #plan.needsPrereqs, #plan.completed
    )
    lines[#lines + 1] = ""

    if #plan.combinedSteps > 0 then
        lines[#lines + 1] = S("QS_CHECKLIST_HDR", "Catch-Up Checklist:")
        for i = 1, math.min(12, #plan.combinedSteps) do
            local st = plan.combinedSteps[i]
            local statusTag = st.inLog and S("QS_TAG_IN_LOG", "[In Log]") or S("QS_TAG_PICKUP", "[Pick Up]")
            local where = ""
            if st.starterNpcName then
                where = string.format(S("QS_FROM_NPC", " — from %s"), st.starterNpcName)
            end
            if st.zoneName then where = where .. " (" .. st.zoneName .. ")" end
            local targetMark = st.isTarget and S("QS_FRIEND_ACTIVE", " [Friend's Quest]") or ""
            lines[#lines + 1] = string.format("  %d. %s %s%s%s", i, statusTag, st.name, where, targetMark)
        end
    elseif #plan.synced > 0 then
        lines[#lines + 1] = string.format(
            S("QS_FULLY_SYNCED_FMT", "You are fully synced with %s's active quests!"),
            plan.friendName
        )
    end

    if #plan.synced > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = S("QS_SYNCED_HDR", "Shared Active Quests:")
        for i = 1, math.min(6, #plan.synced) do
            local s = plan.synced[i]
            lines[#lines + 1] = string.format(
                S("QS_SYNCED_ROW_FMT", "  = %s (Them: %s | You: %s)"),
                s.name, s.friendProgress, s.myProgress
            )
        end
    end

    if #plan.ineligible > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = S("QS_INELIGIBLE_HDR", "Ineligible Quests:")
        for i = 1, math.min(4, #plan.ineligible) do
            local x = plan.ineligible[i]
            lines[#lines + 1] = string.format("  - %s (%s)", x.name, x.reason)
        end
    end

    panel.qsBody:SetText(table.concat(lines, "\n"))
end

FamilyLineAPI.RegisterCallback("QUEST_SYNC_UPDATED", function()
    if activePanel and FamilyLineAPI.IsExtensionEnabled(extNs.QuestSync.EXT_ID)
        and type(activePanel.IsShown) == "function" and activePanel:IsShown() then
        QuestSyncTab.RenderInto(activePanel)
    end
end)

FamilyLineAPI.RegisterMainTab({
    id = "questsync",
    extId = extNs.QuestSync.EXT_ID,
    locKey = "TAB_QUEST_SYNC",
    label = "Quest Sync",
    order = 50,
    width = 90,
    createFrame = function(panel)
        QuestSyncTab.RenderInto(panel)
    end,
    onShow = function(panel)
        QuestSyncTab.RenderInto(panel)
    end,
})
