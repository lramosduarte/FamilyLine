local _, ns = ...

local QuestSyncTab = {}
ns.QuestSyncTab = QuestSyncTab

local selectedMemberName = nil

function QuestSyncTab.SelectMember(fullName)
    selectedMemberName = fullName
end

function QuestSyncTab.RenderInto(panel)
    if not panel then return end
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
        syncBtn:SetText(ns.L.QS_BTN_BROADCAST)
        syncBtn:SetScript("OnClick", function()
            local ok, res = ns.QuestSync.BroadcastSnapshot(true)
            if ok then
                ns.Print(ns.L.QS_BROADCAST_OK)
            else
                ns.Warn(string.format(ns.L.QS_BROADCAST_SKIP, tostring(res)))
            end
            QuestSyncTab.RenderInto(panel)
        end)
        panel.syncBtn = syncBtn

        local reqBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        reqBtn:SetSize(136, 22)
        reqBtn:SetPoint("LEFT", syncBtn, "RIGHT", 8, 0)
        reqBtn:SetText(ns.L.QS_BTN_REQUEST)
        reqBtn:SetScript("OnClick", function()
            FamilyLineAPI.SendToHouse(ns.QuestSync.EXT_ID, "REQ", "1")
            ns.Print(ns.L.QS_REQUEST_SENT)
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

    local L = ns.L
    if panel.syncBtn then panel.syncBtn:SetText(L.QS_BTN_BROADCAST) end
    if panel.reqBtn then panel.reqBtn:SetText(L.QS_BTN_REQUEST) end

    local hasQdb = ns.QuestieAdapter and ns.QuestieAdapter.IsAvailable()
    local snaps = ns.QuestSync.GetMemberSnapshots()

    for i = 1, #(panel.memberBtns or {}) do
        local btn = panel.memberBtns[i]
        local snap = snaps[i]
        if snap then
            local shortName = ns.Api.SplitFullName(snap.fullName) or snap.fullName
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
        L.QS_HEADER_FMT,
        hasQdb and L.QS_QDB_ACTIVE or L.QS_QDB_MISSING,
        #snaps
    ))

    if #snaps == 0 then
        panel.qsBody:SetText(string.format(
            L.QS_EMPTY_BODY,
            hasQdb and L.QS_EMPTY_QDB_ON or L.QS_EMPTY_QDB_OFF
        ))
        return
    end

    if not selectedMemberName then
        selectedMemberName = snaps[1].fullName
    end
    local plan = ns.QuestSync.GetCatchUpPlanForMember(selectedMemberName)
    if not plan then
        selectedMemberName = snaps[1].fullName
        plan = ns.QuestSync.GetCatchUpPlanForMember(selectedMemberName)
    end

    local lines = {}
    lines[#lines + 1] = string.format(
        L.QS_COMPARE_FMT,
        plan.friendName, #plan.synced, #plan.ready, #plan.needsPrereqs, #plan.completed
    )
    lines[#lines + 1] = ""

    if #plan.combinedSteps > 0 then
        lines[#lines + 1] = L.QS_CHECKLIST_HDR
        for i = 1, math.min(12, #plan.combinedSteps) do
            local st = plan.combinedSteps[i]
            local statusTag = st.inLog and L.QS_TAG_IN_LOG or L.QS_TAG_PICKUP
            local where = ""
            if st.starterNpcName then where = string.format(L.QS_FROM_NPC, st.starterNpcName) end
            if st.zoneName then where = where .. " (" .. st.zoneName .. ")" end
            local targetMark = st.isTarget and L.QS_FRIEND_ACTIVE or ""
            lines[#lines + 1] = string.format("  %d. %s %s%s%s", i, statusTag, st.name, where, targetMark)
        end
    elseif #plan.synced > 0 then
        lines[#lines + 1] = string.format(L.QS_FULLY_SYNCED_FMT, plan.friendName)
    end

    if #plan.synced > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = L.QS_SYNCED_HDR
        for i = 1, math.min(6, #plan.synced) do
            local s = plan.synced[i]
            lines[#lines + 1] = string.format(L.QS_SYNCED_ROW_FMT, s.name, s.friendProgress, s.myProgress)
        end
    end

    if #plan.ineligible > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = L.QS_INELIGIBLE_HDR
        for i = 1, math.min(4, #plan.ineligible) do
            local x = plan.ineligible[i]
            lines[#lines + 1] = string.format("  - %s (%s)", x.name, x.reason)
        end
    end

    panel.qsBody:SetText(table.concat(lines, "\n"))
end
