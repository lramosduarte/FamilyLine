local _, ns = ...

local Ledger = {}
ns.LedgerFrame = Ledger

local frame = nil
local activeTabId = "myhouse"
local enemyPeriod = "weekly" -- "weekly" | "monthly" | "allTime"
local enemySearch = ""
local enemyWantedOnly = false
local enemySortBy = "kills"  -- "kills" | "recent" | "score" | "name" | "wanted"
local enemyPage = 1
local ENEMY_PAGE_SIZE = 13
local cachedEnemyList = nil
local allyFilter = "ALL"     -- "ALL" | "ALLIED" | "TRUSTED" | "RIVAL"
local allySearch = ""

local SORT_CYCLE = { "kills", "recent", "score", "wanted", "name" }
local SORT_LABELS = {
    kills = "Kills",
    recent = "Recent",
    score = "Score",
    wanted = "WANTED",
    name = "A-Z",
}

function Ledger.PaginateList(list, page, pageSize)
    list = list or {}
    local size = math.max(1, tonumber(pageSize) or ENEMY_PAGE_SIZE)
    local totalItems = #list
    local totalPages = math.max(1, math.ceil(totalItems / size))
    local p = math.max(1, math.min(tonumber(page) or 1, totalPages))
    local startIdx = (p - 1) * size + 1
    local endIdx = math.min(totalItems, startIdx + size - 1)
    local items = {}
    for i = startIdx, endIdx do
        items[#items + 1] = list[i]
    end
    return {
        items = items,
        page = p,
        totalPages = totalPages,
        totalItems = totalItems,
        pageSize = size,
    }
end

-- Pure query helpers (100% unit-testable in LuaJIT)
function Ledger.QueryEnemyFamilies(period, searchQuery, wantedOnly, sortBy)
    local db = ns.DB.GetAccountDB()
    local q = (searchQuery and searchQuery:lower():match("^%s*(.-)%s*$")) or ""
    local p = period or "weekly"
    local sBy = (sortBy or "kills"):lower()
    local list = {}

    -- Collect union of native enemyFamilies + live in-memory HeadHunter families
    local keys = {}
    for key in pairs(db.enemyFamilies or {}) do
        keys[key] = true
    end
    if ns.HeadhunterAdapter and ns.HeadhunterAdapter.IsAvailable() then
        for key in pairs(ns.HeadhunterAdapter.GetAllFamilies()) do
            keys[key] = true
        end
    end

    local hasHH = ns.HeadhunterAdapter and ns.HeadhunterAdapter.IsAvailable()
    for key in pairs(keys) do
        -- Pre-filter by search query and wantedOnly BEFORE computing full ledger (fast even with 2000+ families)
        local matchQuery = (q == "") or key:find(q, 1, true)
        if matchQuery then
            local hhSum = hasHH and ns.HeadhunterAdapter.GetFamilyWantedSummary(key) or nil
            local isWanted = (hhSum and hhSum.isWanted) and true or false
            if not wantedOnly or isWanted then
                local led = ns.Reputation.GetEnemyLedger(key)
                if led then
                    local win = led[p] or led.weekly
                    list[#list + 1] = {
                        surname = led.surname,
                        surnameKey = led.surnameKey,
                        score = led.score,
                        tier = led.tier,
                        kills = win.killsAgainstFaction or 0,
                        houseKills = win.killsAgainstMyHouse or 0,
                        ourKills = win.deathsToFaction or 0,
                        topTag = led.topTags[1] and led.topTags[1].id or nil,
                        uniqueReporters = led.uniqueReporters,
                        lastEventTs = led.lastEventTs or 0,
                        isWanted = isWanted,
                        wantedRankOrder = (hhSum and hhSum.highestRankOrder) or 0,
                        wantedRank = hhSum and hhSum.highestRankLabel or nil,
                    }
                end
            end
        end
    end

    table.sort(list, function(a, b)
        if sBy == "recent" then
            if a.lastEventTs ~= b.lastEventTs then return a.lastEventTs > b.lastEventTs end
            if a.kills ~= b.kills then return a.kills > b.kills end
        elseif sBy == "score" then
            if a.score ~= b.score then return a.score > b.score end
            if a.kills ~= b.kills then return a.kills > b.kills end
        elseif sBy == "wanted" then
            if a.isWanted ~= b.isWanted then return a.isWanted and not b.isWanted end
            if a.wantedRankOrder ~= b.wantedRankOrder then return a.wantedRankOrder > b.wantedRankOrder end
            if a.kills ~= b.kills then return a.kills > b.kills end
        elseif sBy == "name" then
            return a.surname:lower() < b.surname:lower()
        else -- "kills" (default)
            if a.kills ~= b.kills then return a.kills > b.kills end
            if a.score ~= b.score then return a.score > b.score end
        end
        return a.surname:lower() < b.surname:lower()
    end)
    return list
end

function Ledger.QuerySameFactionHouses(filterMode, searchQuery)
    local db = ns.DB.GetAccountDB()
    local q = (searchQuery and searchQuery:lower():match("^%s*(.-)%s*$")) or ""
    local fm = (filterMode or "ALL"):upper()
    local list = {}

    for houseId, h in pairs(db.houses or {}) do
        local rep = ns.Reputation.GetSameFactionSummary(houseId)
        local diplo = rep and rep.diplomacy or ns.House.DIPLOMACY.NEUTRAL
        local matchFilter = (fm == "ALL")
            or (fm == "ALLIED" and diplo == ns.House.DIPLOMACY.ALLIED)
            or (fm == "RIVAL" and diplo == ns.House.DIPLOMACY.RIVAL)
            or (fm == "TRUSTED" and rep and rep.score >= 200)
        local matchSearch = (q == "")
            or h.displayName:lower():find(q, 1, true)
            or h.surname:lower():find(q, 1, true)
            or houseId:lower():find(q, 1, true)

        if matchFilter and matchSearch then
            local members = ns.House.GetVerifiedMembers(houseId)
            list[#list + 1] = {
                houseId = houseId,
                displayName = h.displayName,
                surname = h.surname,
                memberCount = #members,
                diplomacy = diplo,
                score = rep and rep.score or 0,
                tier = rep and rep.tier or ns.Reputation.GetSameFactionTier(0),
            }
        end
    end

    table.sort(list, function(a, b)
        if a.diplomacy ~= b.diplomacy then
            local ord = { ALLIED = 1, NEUTRAL = 2, RIVAL = 3 }
            return (ord[a.diplomacy] or 9) < (ord[b.diplomacy] or 9)
        end
        if a.score ~= b.score then return a.score > b.score end
        return a.displayName < b.displayName
    end)
    return list
end

local function CreateLabeledInput(parent, label, x, y, width)
    local lbl = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lbl:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    lbl:SetText(label)

    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetSize(width, 20)
    box:SetPoint("TOPLEFT", lbl, "BOTTOMLEFT", 4, -4)
    box:SetAutoFocus(false)
    if box.SetFontObject then box:SetFontObject("ChatFontNormal") end
    if box.SetTextColor then box:SetTextColor(1, 1, 1, 1) end
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return box, lbl
end

local function CreateButton(parent, label, x, y, w, h, onClick)
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(w, h or 22)
    btn:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    btn:SetText(label)
    btn:SetScript("OnClick", onClick)
    return btn
end

local function CreateRowPool(parent, startY, rowCount, rowHeight)
    local rows = {}
    for i = 1, rowCount do
        local row = CreateFrame("Button", nil, parent)
        row:SetSize(576, rowHeight)
        row:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, startY - ((i - 1) * (rowHeight + 2)))
        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(row)
        bg:SetColorTexture(0.14, 0.14, 0.18, (i % 2 == 0) and 0.55 or 0.35)
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(row)
        hl:SetColorTexture(0.3, 0.5, 0.8, 0.25)
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", row, "LEFT", 8, 0)
        row.text:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        row.text:SetJustifyH("LEFT")
        row:Hide()
        rows[i] = row
    end
    return rows
end

-- ============================================================
-- Tab Panels
-- ============================================================
local function BuildMyHousePanel(panel)
    panel.headerText = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    panel.headerText:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -8)
    panel.headerText:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -12, -8)
    panel.headerText:SetJustifyH("LEFT")

    -- Found or Join House form (shown when player has no House)
    local foundBox = CreateFrame("Frame", nil, panel)
    foundBox:SetAllPoints(panel)
    panel.foundBox = foundBox
    foundBox.nameInput = CreateLabeledInput(foundBox, "House Display Name (optional):", 14, -38, 220)
    foundBox.chanInput = CreateLabeledInput(foundBox, "Channel Name (optional):", 14, -84, 220)
    foundBox.passInput = CreateLabeledInput(foundBox, "Channel Password (optional):", 260, -84, 180)
    CreateButton(foundBox, "Found Family House", 14, -134, 160, 24, function()
        local dn = foundBox.nameInput:GetText()
        local ch = foundBox.chanInput:GetText()
        local pw = foundBox.passInput:GetText()
        local h, err = ns.House.Found(dn ~= "" and dn or nil, ch ~= "" and ch or nil, pw ~= "" and pw or nil)
        if not h then
            ns.Warn("Could not found House: " .. tostring(err))
            return
        end
        ns.ChatChannel.JoinHouseChannel()
        Ledger.RefreshActiveTab()
    end)

    -- Join existing House with password (flow B)
    local joinHdr = foundBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    joinHdr:SetPoint("TOPLEFT", foundBox, "TOPLEFT", 14, -176)
    joinHdr:SetText("Or Join an Existing House (Password):")
    foundBox.joinHouseIdInput = CreateLabeledInput(foundBox, "House ID (e.g. Bodock#AXM9):", 14, -198, 175)
    foundBox.joinLeaderInput = CreateLabeledInput(foundBox, "Online Leader (First Surname):", 202, -198, 185)
    foundBox.joinPwInput = CreateLabeledInput(foundBox, "House Password:", 400, -198, 140)
    CreateButton(foundBox, "Request Join", 14, -248, 130, 22, function()
        local ok, err = ns.Sync.SendPasswordJoinRequest(
            foundBox.joinHouseIdInput:GetText(),
            foundBox.joinPwInput:GetText(),
            foundBox.joinLeaderInput:GetText()
        )
        if ok then
            ns.Print("Password join request sent! Waiting for leader response...")
        else
            ns.Warn("Join request failed: " .. tostring(err))
        end
    end)

    -- Restore House Key Backup
    local restHdr = foundBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    restHdr:SetPoint("TOPLEFT", foundBox, "TOPLEFT", 14, -286)
    restHdr:SetText("Restore Leader Key Backup:")
    foundBox.restoreKeyInput = CreateLabeledInput(foundBox, "Backup String (FLK1;...#checksum):", 14, -308, 400)
    CreateButton(foundBox, "Restore Key", 426, -323, 110, 22, function()
        local ok, res = ns.House.ImportKeyBackup(foundBox.restoreKeyInput:GetText())
        if ok then
            ns.Print("House key restored for " .. tostring(res) .. ".")
            Ledger.RefreshActiveTab()
        else
            ns.Warn("Restore failed: " .. tostring(res))
        end
    end)

    -- Manage House panel (shown when player is in a House)
    local manageBox = CreateFrame("Frame", nil, panel)
    manageBox:SetAllPoints(panel)
    panel.manageBox = manageBox

    -- Row 1: Rename + Channel/Password
    manageBox.renameInput = CreateLabeledInput(manageBox, "House Display Name:", 14, -32, 165)
    CreateButton(manageBox, "Rename", 186, -47, 72, 20, function()
        local ok, err = ns.House.Rename(manageBox.renameInput:GetText())
        if not ok then ns.Warn("Rename failed: " .. tostring(err)) end
        Ledger.RefreshActiveTab()
    end)

    manageBox.chanInput = CreateLabeledInput(manageBox, "Channel Name:", 270, -32, 120)
    manageBox.chanPassInput = CreateLabeledInput(manageBox, "Channel Pass:", 398, -32, 92)
    CreateButton(manageBox, "Save", 498, -47, 56, 20, function()
        local cn = manageBox.chanInput:GetText()
        local cp = manageBox.chanPassInput:GetText()
        local ok, oldC, newC = ns.House.SetChannelConfig(cn, cp ~= "" and cp or nil)
        if not ok then
            ns.Warn("Channel update failed: " .. tostring(oldC))
            return
        end
        if oldC and oldC ~= "" and oldC:lower() ~= newC:lower() then
            ns.Api.RemoveChannelFromChatFrame(oldC)
            ns.Api.LeaveChannelByName(oldC)
        end
        ns.ChatChannel.JoinHouseChannel()
        Ledger.RefreshActiveTab()
    end)

    -- Row 2: Invite Password + Verify Policy + Backup Key + SOS
    manageBox.joinPassInput = CreateLabeledInput(manageBox, "House Invite Password:", 14, -76, 125)
    CreateButton(manageBox, "Approval", 146, -91, 74, 20, function()
        local ok, err = ns.House.SetHousePassword(manageBox.joinPassInput:GetText(), ns.House.JOIN_POLICY.PASSWORD_APPROVAL)
        if not ok then ns.Warn("Password failed: " .. tostring(err)) else ns.Print("Invite password set (Approval mode).") end
        Ledger.RefreshActiveTab()
    end)
    CreateButton(manageBox, "Auto", 224, -91, 56, 20, function()
        local ok, err = ns.House.SetHousePassword(manageBox.joinPassInput:GetText(), ns.House.JOIN_POLICY.PASSWORD_AUTO)
        if not ok then ns.Warn("Password failed: " .. tostring(err)) else ns.Print("Invite password set (Auto mode).") end
        Ledger.RefreshActiveTab()
    end)
    manageBox.policyBtn = CreateButton(manageBox, "Policy: Leaders", 286, -91, 118, 20, function()
        local h = ns.House.GetMyHouse()
        if not h then return end
        local nextPol = (h.verifyPolicy == ns.House.VERIFY_POLICY.LEADERS_ONLY)
            and ns.House.VERIFY_POLICY.ANY_VERIFIED_MEMBER
            or ns.House.VERIFY_POLICY.LEADERS_ONLY
        local ok, err = ns.House.SetVerifyPolicy(nextPol)
        if not ok then ns.Warn("Policy failed: " .. tostring(err)) end
        Ledger.RefreshActiveTab()
    end)
    CreateButton(manageBox, "Backup Key", 410, -91, 90, 20, function()
        local code, err = ns.House.ExportKeyBackup()
        if not code then
            ns.Warn("Backup Key unavailable: " .. tostring(err))
            return
        end
        manageBox.keyBackupInput:SetText(code)
        manageBox.keyBackupInput:Show()
        if manageBox.keyBackupInput.SetFocus then manageBox.keyBackupInput:SetFocus() end
        if manageBox.keyBackupInput.HighlightText then manageBox.keyBackupInput:HighlightText() end
        ns.Print("House key backup shown — press Ctrl+C to copy and store safely.")
    end)
    CreateButton(manageBox, "PvP SOS!", 506, -91, 80, 20, function()
        local ok, err = ns.ChatChannel.SendSOS()
        if not ok then ns.Warn("SOS failed: " .. tostring(err)) end
    end)

    -- Hidden-until-clicked copyable Backup Key box
    manageBox.keyBackupInput = CreateFrame("EditBox", nil, manageBox, "InputBoxTemplate")
    manageBox.keyBackupInput:SetSize(572, 18)
    manageBox.keyBackupInput:SetPoint("TOPLEFT", manageBox, "TOPLEFT", 18, -114)
    manageBox.keyBackupInput:SetAutoFocus(false)
    if manageBox.keyBackupInput.SetFontObject then manageBox.keyBackupInput:SetFontObject("ChatFontNormal") end
    manageBox.keyBackupInput:SetScript("OnEscapePressed", function(self) self:ClearFocus(); self:Hide() end)
    manageBox.keyBackupInput:Hide()

    -- Row 3: Verify / Invite Member + Kinship Relation
    manageBox.verNameInput = CreateLabeledInput(manageBox, "Member (First Surname):", 14, -134, 155)
    manageBox.verRelInput = CreateLabeledInput(manageBox, "Relation (Brother, Son...):", 178, -134, 130)
    manageBox.verRelToInput = CreateLabeledInput(manageBox, "Related To (optional):", 316, -134, 130)
    CreateButton(manageBox, "Verify", 454, -149, 64, 20, function()
        local ok, res = ns.House.VerifyMember(manageBox.verNameInput:GetText(), {
            relation = manageBox.verRelInput:GetText(),
            relatedTo = manageBox.verRelToInput:GetText(),
        })
        if not ok then
            ns.Warn("Verify failed: " .. tostring(res))
        else
            ns.Print("Verified " .. res.fullName .. ".")
            manageBox.verNameInput:SetText("")
        end
        Ledger.RefreshActiveTab()
    end)
    CreateButton(manageBox, "Invite", 522, -149, 64, 20, function()
        local ok, res = ns.Sync.SendHouseInvite(manageBox.verNameInput:GetText(), {
            relation = manageBox.verRelInput:GetText(),
            relatedTo = manageBox.verRelToInput:GetText(),
        })
        if not ok then
            ns.Warn("Invite failed: " .. tostring(res))
        else
            ns.Print("Sent live House invite to " .. res.targetFullName .. ".")
            manageBox.verNameInput:SetText("")
        end
    end)

    -- Pending Requests banner (shown dynamically when password-join requests are waiting)
    manageBox.pendingBar = CreateFrame("Frame", nil, manageBox)
    manageBox.pendingBar:SetSize(580, 22)
    manageBox.pendingBar:SetPoint("TOPLEFT", manageBox, "TOPLEFT", 14, -174)
    manageBox.pendingText = manageBox.pendingBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    manageBox.pendingText:SetPoint("LEFT", manageBox.pendingBar, "LEFT", 0, 0)
    manageBox.pendingApproveBtn = CreateButton(manageBox.pendingBar, "Approve", 422, 0, 74, 20, function()
        local reqs = ns.House.GetPendingRequests()
        if reqs[1] then
            local ok = ns.House.ApprovePendingRequest(reqs[1].fullName, {})
            if ok then
                ns.Sync.SendJoinAck(reqs[1].fullName, ns.House.GetMyHouse())
            end
            Ledger.RefreshActiveTab()
        end
    end)
    manageBox.pendingRejectBtn = CreateButton(manageBox.pendingBar, "Reject", 500, 0, 68, 20, function()
        local reqs = ns.House.GetPendingRequests()
        if reqs[1] then
            ns.House.RejectPendingRequest(reqs[1].fullName)
            Ledger.RefreshActiveTab()
        end
    end)
    manageBox.pendingBar:Hide()

    -- Roster list
    manageBox.rosterLabel = manageBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    manageBox.rosterLabel:SetPoint("TOPLEFT", manageBox, "TOPLEFT", 14, -198)
    manageBox.rosterLabel:SetText("Verified Members (click to inspect):")
    manageBox.rows = CreateRowPool(manageBox, -216, 8, 20)

    function panel.Refresh()
        local house = ns.House.GetMyHouse()
        if not house then
            panel.headerText:SetText("You are not in a Family House yet.")
            foundBox:Show()
            manageBox:Hide()
            return
        end
        foundBox:Hide()
        manageBox:Show()

        local members = ns.House.GetVerifiedMembers(house.houseId)
        panel.headerText:SetText(string.format(
            "%s (%s)  |  v%d  |  Members: %d  |  Join: %s",
            house.displayName, house.houseId, house.manifestVersion or 1, #members, house.joinPolicy
        ))
        manageBox.renameInput:SetText(house.displayName or "")
        if manageBox.renameInput.SetCursorPosition then manageBox.renameInput:SetCursorPosition(0) end
        manageBox.chanInput:SetText(house.channelName or "")
        if manageBox.chanInput.SetCursorPosition then manageBox.chanInput:SetCursorPosition(0) end
        manageBox.policyBtn:SetText(
            house.verifyPolicy == ns.House.VERIFY_POLICY.ANY_VERIFIED_MEMBER and "Policy: Any Member" or "Policy: Leaders"
        )

        local reqs = ns.House.GetPendingRequests()
        if #reqs > 0 then
            manageBox.pendingText:SetText(string.format("|cffffcc44Pending Request (%d):|r %s", #reqs, reqs[1].fullName))
            manageBox.pendingBar:Show()
        else
            manageBox.pendingBar:Hide()
        end

        for i = 1, #manageBox.rows do
            local row = manageBox.rows[i]
            local m = members[i]
            if m then
                local rel = m.relation and (" - " .. m.relation .. (m.relatedTo and (" of " .. m.relatedTo) or "")) or ""
                row.text:SetText(string.format("[%s] %s%s", m.role, m.fullName, rel))
                row:SetScript("OnClick", function()
                    ns.DossierFrame.OpenForContext({
                        fullName = m.fullName,
                        surname = house.surname,
                        houseId = house.houseId,
                        isEnemy = false,
                        isFriend = true,
                    })
                end)
                row:Show()
            else
                row:Hide()
            end
        end
    end
end

local function BuildEnemiesPanel(panel)
    local function ResetAndRefresh()
        enemyPage = 1
        cachedEnemyList = nil
        panel.Refresh()
    end

    panel.searchBox = CreateLabeledInput(panel, "Search Enemy Surname:", 14, -6, 150)
    panel.searchBox:SetScript("OnTextChanged", function(self)
        enemySearch = self:GetText() or ""
        ResetAndRefresh()
    end)

    CreateButton(panel, "Weekly", 174, -20, 62, 20, function() enemyPeriod = "weekly"; ResetAndRefresh() end)
    CreateButton(panel, "Monthly", 240, -20, 64, 20, function() enemyPeriod = "monthly"; ResetAndRefresh() end)
    CreateButton(panel, "All-Time", 308, -20, 64, 20, function() enemyPeriod = "allTime"; ResetAndRefresh() end)

    panel.sortBtn = CreateButton(panel, "Sort: Kills", 378, -20, 102, 20, function()
        local nextIdx = 1
        for i = 1, #SORT_CYCLE do
            if SORT_CYCLE[i] == enemySortBy then
                nextIdx = (i % #SORT_CYCLE) + 1
                break
            end
        end
        enemySortBy = SORT_CYCLE[nextIdx]
        ResetAndRefresh()
    end)

    panel.wantedBtn = CreateButton(panel, "WANTED: Off", 486, -20, 96, 20, function()
        enemyWantedOnly = not enemyWantedOnly
        ResetAndRefresh()
    end)

    panel.rows = CreateRowPool(panel, -50, ENEMY_PAGE_SIZE, 21)

    -- Pagination footer bar
    panel.prevBtn = CreateButton(panel, "< Prev", 14, -356, 74, 22, function()
        if enemyPage > 1 then
            enemyPage = enemyPage - 1
            panel.RenderPageOnly()
        end
    end)
    panel.pageText = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.pageText:SetPoint("LEFT", panel.prevBtn, "RIGHT", 12, 0)
    panel.pageText:SetSize(390, 20)
    panel.pageText:SetJustifyH("CENTER")

    panel.nextBtn = CreateButton(panel, "Next >", 508, -356, 74, 22, function()
        if cachedEnemyList then
            local maxP = math.max(1, math.ceil(#cachedEnemyList / ENEMY_PAGE_SIZE))
            if enemyPage < maxP then
                enemyPage = enemyPage + 1
                panel.RenderPageOnly()
            end
        end
    end)

    function panel.RenderPageOnly()
        local pg = Ledger.PaginateList(cachedEnemyList or {}, enemyPage, ENEMY_PAGE_SIZE)
        enemyPage = pg.page
        panel.pageText:SetText(string.format(
            "Page %d / %d  (%d families | Window: %s | Sort: %s)",
            pg.page, pg.totalPages, pg.totalItems, enemyPeriod, SORT_LABELS[enemySortBy] or enemySortBy
        ))
        if panel.prevBtn.SetEnabled then panel.prevBtn:SetEnabled(pg.page > 1) end
        if panel.nextBtn.SetEnabled then panel.nextBtn:SetEnabled(pg.page < pg.totalPages) end

        for i = 1, #panel.rows do
            local row = panel.rows[i]
            local item = pg.items[i]
            if item then
                local tagStr = item.topTag and (" [" .. item.topTag .. "]") or ""
                local wantedStr = item.isWanted and " |cffff3333[WANTED]|r" or ""
                row.text:SetText(string.format(
                    "%s Family%s  |  |c%s%s (%d)|r  |  Kills: %d (House: %d)  |  Our Kills: %d%s",
                    item.surname, wantedStr, item.tier.color, item.tier.label, item.score,
                    item.kills, item.houseKills, item.ourKills, tagStr
                ))
                row:SetScript("OnClick", function()
                    ns.DossierFrame.OpenForSurname(item.surname, true)
                end)
                row:Show()
            else
                row:Hide()
            end
        end
    end

    function panel.Refresh()
        local hasHH = ns.HeadhunterAdapter and ns.HeadhunterAdapter.IsAvailable()
        if panel.wantedBtn then
            if hasHH then
                panel.wantedBtn:SetText(enemyWantedOnly and "|cffff4444WANTED: On|r" or "WANTED: Off")
                panel.wantedBtn:Show()
            else
                enemyWantedOnly = false
                panel.wantedBtn:Hide()
            end
        end
        if panel.sortBtn then
            panel.sortBtn:SetText("Sort: " .. (SORT_LABELS[enemySortBy] or enemySortBy))
        end
        cachedEnemyList = Ledger.QueryEnemyFamilies(enemyPeriod, enemySearch, enemyWantedOnly, enemySortBy)
        panel.RenderPageOnly()
    end
end

local function BuildAlliesPanel(panel)
    panel.searchBox = CreateLabeledInput(panel, "Search Same-Faction House:", 14, -8, 180)
    panel.searchBox:SetScript("OnTextChanged", function(self)
        allySearch = self:GetText() or ""
        panel.Refresh()
    end)

    CreateButton(panel, "All", 214, -22, 60, 20, function() allyFilter = "ALL"; panel.Refresh() end)
    CreateButton(panel, "Allied", 280, -22, 66, 20, function() allyFilter = "ALLIED"; panel.Refresh() end)
    CreateButton(panel, "Trusted", 352, -22, 72, 20, function() allyFilter = "TRUSTED"; panel.Refresh() end)
    CreateButton(panel, "Rival", 430, -22, 62, 20, function() allyFilter = "RIVAL"; panel.Refresh() end)

    panel.rows = CreateRowPool(panel, -54, 15, 21)

    function panel.Refresh()
        local list = Ledger.QuerySameFactionHouses(allyFilter, allySearch)
        for i = 1, #panel.rows do
            local row = panel.rows[i]
            local item = list[i]
            if item then
                row.text:SetText(string.format(
                    "%s (%s)  |  [%s]  |  |c%s%s (%d)|r  |  Members: %d",
                    item.displayName, item.houseId, item.diplomacy,
                    item.tier.color, item.tier.label, item.score, item.memberCount
                ))
                row:SetScript("OnClick", function()
                    ns.DossierFrame.OpenForHouse(item.houseId)
                end)
                row:Show()
            else
                row:Hide()
            end
        end
    end
end

local function BuildQuestSyncPlaceholder(panel)
    panel.infoText = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    panel.infoText:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -24)
    panel.infoText:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -16, -24)
    panel.infoText:SetJustifyH("LEFT")

    function panel.Refresh()
        if ns.QuestSyncTab and ns.QuestSyncTab.RenderInto then
            ns.QuestSyncTab.RenderInto(panel)
            return
        end
        local hasQdb = (type(_G.GetLibQuestieDB) == "function")
        panel.infoText:SetText(string.format(
            "Family Quest Sync (Phase 6)\n\nQuestieDB detected: %s\n\nWhen Phase 6 loads, this tab syncs active quests with verified members of your House and builds step-by-step prerequisite catch-up chains.",
            hasQdb and "|cff33ff66YES (Contract v7 ready)|r" or "|cffffaa00NO (basic C_QuestLog mode)|r"
        ))
    end
end

local function BuildNetworkPanel(panel)
    panel.statsText = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    panel.statsText:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, -12)
    panel.statsText:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -14, -12)
    panel.statsText:SetJustifyH("LEFT")

    CreateButton(panel, "Sync Now", 14, -64, 100, 22, function()
        ns.Sync.TriggerManualSync()
        panel.Refresh()
    end)
    CreateButton(panel, "Inspect Target", 122, -64, 114, 22, function()
        local vm, err = ns.DossierFrame.OpenForUnit("target")
        if not vm then
            ns.Warn("Inspect Target: " .. tostring(err))
        end
    end)

    panel.logText = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.logText:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, -98)
    panel.logText:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -14, 14)
    panel.logText:SetJustifyH("LEFT")
    panel.logText:SetJustifyV("TOP")

    function panel.Refresh()
        local counts = ns.DB.GetCounts()
        local qdb = (type(_G.GetLibQuestieDB) == "function") and "QuestieDB" or nil
        local hh = (type(_G.HeadHunter_DB) == "table") and "HeadHunter" or nil
        local deps = {}
        if qdb then deps[#deps + 1] = qdb end
        if hh then deps[#deps + 1] = hh end

        panel.statsText:SetText(string.format(
            "Peers: %d  |  Sent: %d  |  Received: %d  |  Queued: %d\nHouses: %d  |  Enemy Families: %d  |  Events: %d  |  OptionalDeps: %s",
            ns.Sync.GetPeerCount(), ns.Sync.stats.sentPackets, ns.Sync.stats.receivedMessages, ns.Sync.GetQueueLength(),
            counts.houses, counts.enemyFamilies, counts.events,
            #deps > 0 and table.concat(deps, ", ") or "none"
        ))

        local log = ns.DB.GetAccountDB().debugLog or {}
        local recent = {}
        local startIdx = math.max(1, #log - 14)
        for i = #log, startIdx, -1 do
            recent[#recent + 1] = log[i]
        end
        panel.logText:SetText("Recent Activity Log:\n" .. table.concat(recent, "\n"))
    end
end

local function BuildDiagramsPanel(panel)
    function panel.Refresh()
        if ns.DiagramsTab and ns.DiagramsTab.RenderInto then
            ns.DiagramsTab.RenderInto(panel)
        end
    end
end

local function BuildSupportPanel(panel)
    local icon = panel:CreateTexture(nil, "ARTWORK")
    icon:SetSize(48, 48)
    icon:SetPoint("TOPLEFT", panel, "TOPLEFT", 18, -18)
    if icon.SetTexture then
        icon:SetTexture("Interface\\AddOns\\FamilyLine\\Media\\Icon")
    end

    local hdr = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    hdr:SetPoint("TOPLEFT", icon, "TOPRIGHT", 14, -2)
    hdr:SetText("FamilyLine  |cff999999v" .. ns.version .. "|r")

    local author = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    author:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 0, -4)
    author:SetText("Created by Leonardo  |  github.com/lramosduarte/FamilyLine")

    local msg = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    msg:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", 0, -22)
    msg:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -20, -88)
    msg:SetJustifyH("LEFT")
    msg:SetText(
        "Enjoying FamilyLine?\n\n"
        .. "If you would like to say thanks and support ongoing development, tips or a kind message via in-game Mail are always appreciated!\n\n"
        .. "|cffffd100Server:|r WoW: Forever (PvP)\n"
        .. "|cffffd100Character (in-game Mail):|r"
    )

    local mailBox = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    mailBox:SetSize(220, 22)
    mailBox:SetPoint("TOPLEFT", msg, "BOTTOMLEFT", 4, -8)
    mailBox:SetAutoFocus(false)
    if mailBox.SetFontObject then mailBox:SetFontObject("ChatFontNormal") end
    if mailBox.SetTextColor then mailBox:SetTextColor(1, 0.88, 0.35, 1) end
    mailBox:SetText("Golddigger Tips")
    if mailBox.SetCursorPosition then mailBox:SetCursorPosition(0) end
    mailBox:SetScript("OnEditFocusGained", function(self)
        self:SetText("Golddigger Tips")
        if self.HighlightText then self:HighlightText() end
    end)
    mailBox:SetScript("OnTextChanged", function(self, userInput)
        if userInput then
            self:SetText("Golddigger Tips")
            if self.HighlightText then self:HighlightText() end
        end
    end)
    mailBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    local copyHint = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    copyHint:SetPoint("LEFT", mailBox, "RIGHT", 10, 0)
    copyHint:SetText("Click and press Ctrl+C to copy for Mail")

    function panel.Refresh()
        mailBox:SetText("Golddigger Tips")
        if mailBox.SetCursorPosition then mailBox:SetCursorPosition(0) end
    end
end

local function EnsureFrame()
    if frame then return frame end
    if not CreateFrame or not UIParent then return nil end

    local ok, f = pcall(CreateFrame, "Frame", "FamilyLineLedgerFrame", UIParent, "BackdropTemplate")
    if not ok or not f then
        f = CreateFrame("Frame", "FamilyLineLedgerFrame", UIParent)
    end
    if not f or not f.SetSize then return nil end

    f:SetSize(660, 480)
    f:SetPoint("CENTER", UIParent, "CENTER", -80, 20)
    f:SetFrameStrata("MEDIUM")
    if f.SetMovable then
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
    end
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = false, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        if f.SetBackdropColor then
            f:SetBackdropColor(0.05, 0.06, 0.09, 0.95)
        end
        if f.SetBackdropBorderColor then
            f:SetBackdropBorderColor(0.65, 0.58, 0.38, 0.95)
        end
    end
    if UISpecialFrames then
        table.insert(UISpecialFrames, "FamilyLineLedgerFrame")
    end

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)

    f.titleIcon = f:CreateTexture(nil, "ARTWORK")
    f.titleIcon:SetSize(20, 20)
    f.titleIcon:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -10)
    if f.titleIcon.SetTexture then
        f.titleIcon:SetTexture("Interface\\AddOns\\FamilyLine\\Media\\Icon")
    end

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("LEFT", f.titleIcon, "RIGHT", 8, 0)
    f.title:SetText("FamilyLine v" .. ns.version)

    f.content = CreateFrame("Frame", nil, f)
    f.content:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -66)
    f.content:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 10)

    f.panels = {}
    f.tabButtons = {}

    local coreTabs = {
        { id = "myhouse",   label = "My House",    builder = BuildMyHousePanel,         w = 84 },
        { id = "enemies",   label = "Enemies",     builder = BuildEnemiesPanel,         w = 82 },
        { id = "allies",    label = "Allies",      builder = BuildAlliesPanel,          w = 72 },
        { id = "diagrams",  label = "Diagrams",    builder = BuildDiagramsPanel,        w = 86 },
        { id = "questsync", label = "Quest Sync",  builder = BuildQuestSyncPlaceholder, w = 92 },
        { id = "network",   label = "Network",     builder = BuildNetworkPanel,         w = 82 },
        { id = "support",   label = "Support",     builder = BuildSupportPanel,         w = 78 },
    }

    local xPos = 12
    for i = 1, #coreTabs do
        local t = coreTabs[i]
        local p = CreateFrame("Frame", nil, f.content)
        p:SetAllPoints(f.content)
        p:Hide()
        t.builder(p)
        f.panels[t.id] = p

        local btn = CreateButton(f, t.label, xPos, -38, t.w, 22, function()
            Ledger.SelectTab(t.id)
        end)
        f.tabButtons[t.id] = btn
        xPos = xPos + t.w + 5
    end

    -- Append any dynamic extension tabs registered via FamilyLineAPI.RegisterMainTab
    if ns.Ext and ns.Ext.GetMainTabs then
        local extTabs = ns.Ext.GetMainTabs()
        for i = 1, #extTabs do
            local et = extTabs[i]
            if not f.panels[et.id] then
                local p = CreateFrame("Frame", nil, f.content)
                p:SetAllPoints(f.content)
                p:Hide()
                if type(et.createFrame) == "function" then
                    pcall(et.createFrame, p)
                end
                p.Refresh = function()
                    if type(et.onShow) == "function" then
                        pcall(et.onShow, p)
                    end
                end
                f.panels[et.id] = p
                local btn = CreateButton(f, et.label, xPos, -38, 96, 22, function()
                    Ledger.SelectTab(et.id)
                end)
                f.tabButtons[et.id] = btn
                xPos = xPos + 100
            end
        end
    end

    f:Hide()
    frame = f
    return frame
end

function Ledger.SelectTab(tabId)
    activeTabId = tabId or "myhouse"
    local f = EnsureFrame()
    if not f then return end
    for id, p in pairs(f.panels) do
        local btn = f.tabButtons and f.tabButtons[id]
        if id == activeTabId then
            p:Show()
            if p.Refresh then p.Refresh() end
            if btn and btn.SetEnabled then btn:SetEnabled(false) end
        else
            p:Hide()
            if btn and btn.SetEnabled then btn:SetEnabled(true) end
        end
    end
end

function Ledger.RefreshActiveTab()
    if not frame or not frame.IsShown or not frame:IsShown() then return end
    local p = frame.panels and frame.panels[activeTabId]
    if p and p.Refresh then
        p.Refresh()
    end
end

function Ledger.Show(tabId)
    local f = EnsureFrame()
    if not f then return false end
    f:Show()
    Ledger.SelectTab(tabId or activeTabId)
    return true
end

function Ledger.Hide()
    if frame and frame.Hide then
        frame:Hide()
    end
end

function Ledger.Toggle(tabId)
    local f = EnsureFrame()
    if not f then return false end
    if f:IsShown() and not tabId then
        f:Hide()
    else
        Ledger.Show(tabId)
    end
    return true
end
