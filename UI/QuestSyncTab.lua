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
        syncBtn:SetSize(145, 22)
        syncBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, -34)
        syncBtn:SetText("Broadcast My Quests")
        syncBtn:SetScript("OnClick", function()
            local ok, res = ns.QuestSync.BroadcastSnapshot(true)
            if ok then
                ns.Print("Broadcasted active quests to online House members.")
            else
                ns.Warn("Quest broadcast skipped: " .. tostring(res))
            end
            QuestSyncTab.RenderInto(panel)
        end)

        local reqBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        reqBtn:SetSize(130, 22)
        reqBtn:SetPoint("LEFT", syncBtn, "RIGHT", 8, 0)
        reqBtn:SetText("Request Family")
        reqBtn:SetScript("OnClick", function()
            FamilyLineAPI.SendToHouse(ns.QuestSync.EXT_ID, "REQ", "1")
            ns.Print("Requested active quests from online House members.")
        end)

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
        "Family Quest Sync  |  QuestieDB: %s  |  Synced Members: %d",
        hasQdb and "|cff33ff66Active (v7)|r" or "|cffffaa00Not Installed (Basic Mode)|r",
        #snaps
    ))

    if #snaps == 0 then
        panel.qsBody:SetText(
            "No family member quest snapshots received yet.\n\n"
            .. "Click 'Broadcast My Quests' or 'Request Family' when verified members of your House are online.\n"
            .. (hasQdb
                and "QuestieDB is active: prerequisite catch-up chains will be calculated automatically."
                or "Tip: Install QuestieDB (Forever) to automatically solve prerequisite catch-up chains.")
        )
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
        "Comparing with: %s  |  Synced: %d  |  Ready: %d  |  Needs Catch-Up: %d  |  Done: %d",
        plan.friendName, #plan.synced, #plan.ready, #plan.needsPrereqs, #plan.completed
    )
    lines[#lines + 1] = ""

    if #plan.combinedSteps > 0 then
        lines[#lines + 1] = "|cffffd100Ordered Catch-Up Checklist:|r"
        for i = 1, math.min(12, #plan.combinedSteps) do
            local st = plan.combinedSteps[i]
            local statusTag = st.inLog and "|cff33ccff[In Log]|r" or "|cff33ff66[Pick Up]|r"
            local where = ""
            if st.starterNpcName then where = " from " .. st.starterNpcName end
            if st.zoneName then where = where .. " (" .. st.zoneName .. ")" end
            local targetMark = st.isTarget and " |cffffcc44<Friend Active>|r" or ""
            lines[#lines + 1] = string.format("  %d. %s %s%s%s", i, statusTag, st.name, where, targetMark)
        end
    elseif #plan.synced > 0 then
        lines[#lines + 1] = "|cff33ff66You are fully synced with " .. plan.friendName .. "!|r"
    end

    if #plan.synced > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cff33ccffCurrently Synced Quests:|r"
        for i = 1, math.min(6, #plan.synced) do
            local s = plan.synced[i]
            lines[#lines + 1] = string.format("  - %s (Friend: %s | You: %s)", s.name, s.friendProgress, s.myProgress)
        end
    end

    if #plan.ineligible > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cffff6666Ineligible Quests:|r"
        for i = 1, math.min(4, #plan.ineligible) do
            local x = plan.ineligible[i]
            lines[#lines + 1] = string.format("  - %s (%s)", x.name, x.reason)
        end
    end

    panel.qsBody:SetText(table.concat(lines, "\n"))
end
