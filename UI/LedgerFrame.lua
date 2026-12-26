local _, ns = ...

local Ledger = {}
ns.LedgerFrame = Ledger

local frame = nil
local blizzPanel = nil
local activeTabId = "myhouse"
local enemyPeriod = "weekly" -- "weekly" | "monthly" | "allTime"
local enemySearch = ""
local enemyWantedOnly = false
local enemySortBy = "kills"  -- "kills" | "recent" | "score" | "name" | "wanted"
local enemyPage = 1
local ENEMY_PAGE_SIZE = 11
local cachedEnemyList = nil
local enemyLogTagIdx = 1
local ENEMY_LOG_TAGS = { "Ganker", "KoS", "FairDuelist", "Pack" }
local allyFilter = "ALL"     -- "ALL" | "ALLIED" | "TRUSTED" | "RIVAL"
local allySearch = ""
local rosterPage = 1
local ROSTER_PAGE_SIZE = 7
local locBindings = {}
local localeHooked = false

local SORT_CYCLE = { "kills", "recent", "score", "wanted", "name" }
local SORT_LOC_KEYS = {
    kills = "ENEMIES_SORT_KILLS",
    recent = "ENEMIES_SORT_RECENT",
    score = "ENEMIES_SORT_SCORE",
    wanted = "ENEMIES_SORT_WANTED",
    name = "ENEMIES_SORT_NAME",
}

local function GetSortLabel(sortId)
    local key = SORT_LOC_KEYS[sortId]
    return key and ns.L[key] or sortId
end

local function BindLoc(widget, key)
    if widget and key then
        locBindings[#locBindings + 1] = { widget = widget, key = key }
        if widget.SetText then
            widget:SetText(ns.L[key])
        end
    end
    return widget
end

local function GetLanguageDisplayLabel()
    local pref = ns.Locale and ns.Locale.GetLanguagePreference and ns.Locale.GetLanguagePreference() or "AUTO"
    if pref == "AUTO" then
        return ns.L.LANG_AUTO
    end
    local regs = ns.GetRegisteredLocales and ns.GetRegisteredLocales() or {}
    for i = 1, #regs do
        if regs[i].code == pref then
            return regs[i].name
        end
    end
    return pref
end

function Ledger.CycleLanguage()
    local options = { "AUTO" }
    local regs = ns.GetRegisteredLocales and ns.GetRegisteredLocales() or {}
    for i = 1, #regs do
        options[#options + 1] = regs[i].code
    end
    local current = ns.Locale and ns.Locale.GetLanguagePreference and ns.Locale.GetLanguagePreference() or "AUTO"
    local nextIdx = 1
    for i = 1, #options do
        if options[i] == current then
            nextIdx = (i % #options) + 1
            break
        end
    end
    local chosen = options[nextIdx]
    ns.SetLanguage(chosen)
    return chosen
end

-- Pure UI Management Helpers (100% unit-testable in LuaJIT)
function Ledger.CycleMemberRole(targetFullName)
    local house = ns.House and ns.House.GetMyHouse()
    if not house then return false, "NO_HOUSE" end
    local mem = ns.House.GetMember(house, targetFullName)
    if not mem then return false, "MEMBER_NOT_FOUND" end
    local nextRole = ns.House.ROLE.ELDER
    if mem.role == ns.House.ROLE.ELDER then
        nextRole = ns.House.ROLE.PATRIARCH
    elseif mem.role == ns.House.ROLE.PATRIARCH then
        nextRole = ns.House.ROLE.MEMBER
    end
    return ns.House.SetMemberRole(mem.fullName, nextRole)
end

function Ledger.CycleHouseDiplomacy(targetHouseId)
    if not targetHouseId or targetHouseId == "" then return false, "INVALID_HOUSE_ID" end
    local cur = ns.House.GetDiplomacy(targetHouseId)
    local nextDip = ns.House.DIPLOMACY.ALLIED
    if cur == ns.House.DIPLOMACY.ALLIED then
        nextDip = ns.House.DIPLOMACY.RIVAL
    elseif cur == ns.House.DIPLOMACY.RIVAL then
        nextDip = ns.House.DIPLOMACY.NEUTRAL
    end
    local ok, err = ns.House.SetDiplomacy(targetHouseId, nextDip)
    return ok, ok and nextDip or err
end

function Ledger.LogEnemyKillFromUI(fullName, tag)
    local first, sur = ns.Api.SplitFullName(fullName)
    if not first or not sur then
        return false, "FULL_NAME_REQUIRED"
    end
    local canonical = ns.Api.BuildFullName(first, sur)
    local tags = (tag and tag ~= "") and { tag } or {}
    return ns.Reputation.RecordPvPEvent({
        kind = "PVP_KILL_BY_ENEMY",
        source = "local",
        surname = sur,
        killer = canonical,
        zone = ns.Api.GetZoneText(),
        tags = tags,
    })
end

function Ledger.ToggleSetting(key, explicitVal)
    local settings = ns.DB and ns.DB.GetSettings()
    if not settings then return nil end
    local newVal
    if explicitVal ~= nil then
        newVal = explicitVal and true or false
    else
        newVal = not (settings[key] and true or false)
    end
    settings[key] = newVal
    if key == "debug" then
        ns.debugMode = newVal
    end
    ns.FireCallback("SETTINGS_CHANGED", key, newVal)
    return newVal
end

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

local function CreateLabeledInput(parent, locKey, x, y, width)
    local lbl = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lbl:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    BindLoc(lbl, locKey)

    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetSize(width, 20)
    box:SetPoint("TOPLEFT", lbl, "BOTTOMLEFT", 4, -4)
    box:SetAutoFocus(false)
    if box.SetFontObject then box:SetFontObject("ChatFontNormal") end
    if box.SetTextColor then box:SetTextColor(1, 1, 1, 1) end
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return box, lbl
end

local function CreateButton(parent, locKey, x, y, w, h, onClick)
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(w, h or 22)
    btn:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    if locKey then
        BindLoc(btn, locKey)
    end
    btn:SetScript("OnClick", onClick)
    return btn
end

local function CreateSettingCheckbox(parent, locKey, settingKey, x, y, onChanged)
    local ok, cb = pcall(CreateFrame, "CheckButton", nil, parent, "UICheckButtonTemplate")
    if not ok or not cb then
        cb = CreateFrame("CheckButton", nil, parent)
    end
    cb:SetSize(22, 22)
    cb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    cb.label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cb.label:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    BindLoc(cb.label, locKey)
    cb:SetScript("OnClick", function(self)
        local checked = self.GetChecked and self:GetChecked()
        Ledger.ToggleSetting(settingKey, checked)
        if onChanged then onChanged(checked) end
    end)
    cb.settingKey = settingKey
    return cb
end

local function CreateRowPool(parent, startY, rowCount, rowHeight)
    local rows = {}
    for i = 1, rowCount do
        local row = CreateFrame("Button", nil, parent)
        row:SetSize(616, rowHeight)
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
    foundBox.nameInput = CreateLabeledInput(foundBox, "HOUSE_LBL_DISPLAY_OPT", 14, -38, 220)
    foundBox.chanInput = CreateLabeledInput(foundBox, "HOUSE_LBL_CHANNEL_OPT", 14, -84, 220)
    foundBox.passInput = CreateLabeledInput(foundBox, "HOUSE_LBL_CHAN_PASS_OPT", 260, -84, 180)
    foundBox.foundBtn = CreateButton(foundBox, "HOUSE_BTN_FOUND", 14, -134, 170, 24, function()
        local dn = foundBox.nameInput:GetText()
        local ch = foundBox.chanInput:GetText()
        local pw = foundBox.passInput:GetText()
        local h, err = ns.House.Found(dn ~= "" and dn or nil, ch ~= "" and ch or nil, pw ~= "" and pw or nil)
        if not h then
            ns.Warn(string.format(ns.L.HOUSE_ERR_FOUND, tostring(err)))
            return
        end
        ns.ChatChannel.JoinHouseChannel()
        Ledger.RefreshActiveTab()
    end)

    -- Join existing House with password (flow B)
    local joinHdr = foundBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    joinHdr:SetPoint("TOPLEFT", foundBox, "TOPLEFT", 14, -176)
    BindLoc(joinHdr, "HOUSE_JOIN_HDR")
    foundBox.joinHouseIdInput = CreateLabeledInput(foundBox, "HOUSE_LBL_HOUSE_ID", 14, -198, 175)
    foundBox.joinLeaderInput = CreateLabeledInput(foundBox, "HOUSE_LBL_ONLINE_LEADER", 202, -198, 185)
    foundBox.joinPwInput = CreateLabeledInput(foundBox, "HOUSE_LBL_PASSWORD", 400, -198, 140)
    foundBox.joinBtn = CreateButton(foundBox, "HOUSE_BTN_REQUEST_JOIN", 14, -248, 145, 22, function()
        local ok, err = ns.Sync.SendPasswordJoinRequest(
            foundBox.joinHouseIdInput:GetText(),
            foundBox.joinPwInput:GetText(),
            foundBox.joinLeaderInput:GetText()
        )
        if ok then
            ns.Print(ns.L.HOUSE_JOIN_SENT)
        else
            ns.Warn(string.format(ns.L.HOUSE_ERR_JOIN, tostring(err)))
        end
    end)

    -- Restore House Key Backup
    local restHdr = foundBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    restHdr:SetPoint("TOPLEFT", foundBox, "TOPLEFT", 14, -286)
    BindLoc(restHdr, "HOUSE_RESTORE_HDR")
    foundBox.restoreKeyInput = CreateLabeledInput(foundBox, "HOUSE_LBL_BACKUP_STR", 14, -308, 400)
    foundBox.restoreBtn = CreateButton(foundBox, "HOUSE_BTN_RESTORE_KEY", 426, -323, 120, 22, function()
        local ok, res = ns.House.ImportKeyBackup(foundBox.restoreKeyInput:GetText())
        if ok then
            ns.Print(string.format(ns.L.HOUSE_RESTORE_OK, tostring(res)))
            Ledger.RefreshActiveTab()
        else
            ns.Warn(string.format(ns.L.HOUSE_ERR_RESTORE, tostring(res)))
        end
    end)

    -- Manage House panel (shown when player is in a House)
    local manageBox = CreateFrame("Frame", nil, panel)
    manageBox:SetAllPoints(panel)
    panel.manageBox = manageBox

    -- Row 1: Rename + Channel/Password
    manageBox.renameInput = CreateLabeledInput(manageBox, "HOUSE_LBL_DISPLAY", 14, -32, 165)
    manageBox.renameBtn = CreateButton(manageBox, "HOUSE_BTN_RENAME", 186, -47, 78, 20, function()
        local ok, err = ns.House.Rename(manageBox.renameInput:GetText())
        if not ok then ns.Warn(string.format(ns.L.HOUSE_ERR_RENAME, tostring(err))) end
        Ledger.RefreshActiveTab()
    end)

    manageBox.chanInput = CreateLabeledInput(manageBox, "HOUSE_LBL_CHANNEL", 274, -32, 120)
    manageBox.chanPassInput = CreateLabeledInput(manageBox, "HOUSE_LBL_CHAN_PASS", 402, -32, 92)
    manageBox.saveChanBtn = CreateButton(manageBox, "HOUSE_BTN_SAVE", 502, -47, 64, 20, function()
        local cn = manageBox.chanInput:GetText()
        local cp = manageBox.chanPassInput:GetText()
        local ok, oldC, newC = ns.House.SetChannelConfig(cn, cp ~= "" and cp or nil)
        if not ok then
            ns.Warn(string.format(ns.L.HOUSE_ERR_CHANNEL, tostring(oldC)))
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
    manageBox.joinPassInput = CreateLabeledInput(manageBox, "HOUSE_LBL_INVITE_PASS", 14, -76, 125)
    manageBox.approvalBtn = CreateButton(manageBox, "HOUSE_BTN_APPROVAL", 146, -91, 80, 20, function()
        local ok, err = ns.House.SetHousePassword(manageBox.joinPassInput:GetText(), ns.House.JOIN_POLICY.PASSWORD_APPROVAL)
        if not ok then ns.Warn(string.format(ns.L.HOUSE_ERR_PASS, tostring(err))) else ns.Print(ns.L.HOUSE_PASS_APPROVAL_OK) end
        Ledger.RefreshActiveTab()
    end)
    manageBox.autoBtn = CreateButton(manageBox, "HOUSE_BTN_AUTO", 230, -91, 56, 20, function()
        local ok, err = ns.House.SetHousePassword(manageBox.joinPassInput:GetText(), ns.House.JOIN_POLICY.PASSWORD_AUTO)
        if not ok then ns.Warn(string.format(ns.L.HOUSE_ERR_PASS, tostring(err))) else ns.Print(ns.L.HOUSE_PASS_AUTO_OK) end
        Ledger.RefreshActiveTab()
    end)
    manageBox.policyBtn = CreateButton(manageBox, nil, 292, -91, 132, 20, function()
        local h = ns.House.GetMyHouse()
        if not h then return end
        local nextPol = (h.verifyPolicy == ns.House.VERIFY_POLICY.LEADERS_ONLY)
            and ns.House.VERIFY_POLICY.ANY_VERIFIED_MEMBER
            or ns.House.VERIFY_POLICY.LEADERS_ONLY
        local ok, err = ns.House.SetVerifyPolicy(nextPol)
        if not ok then ns.Warn(string.format(ns.L.HOUSE_ERR_POLICY, tostring(err))) end
        Ledger.RefreshActiveTab()
    end)
    manageBox.policyBtn:SetText(ns.L.HOUSE_POLICY_LEADERS)

    manageBox.backupBtn = CreateButton(manageBox, "HOUSE_BTN_BACKUP_KEY", 430, -91, 98, 20, function()
        local code, err = ns.House.ExportKeyBackup()
        if not code then
            ns.Warn(string.format(ns.L.HOUSE_ERR_BACKUP, tostring(err)))
            return
        end
        manageBox.keyBackupInput:SetText(code)
        manageBox.keyBackupInput:Show()
        if manageBox.keyBackupInput.SetFocus then manageBox.keyBackupInput:SetFocus() end
        if manageBox.keyBackupInput.HighlightText then manageBox.keyBackupInput:HighlightText() end
        ns.Print(ns.L.HOUSE_BACKUP_SHOWN)
    end)
    manageBox.sosBtn = CreateButton(manageBox, "HOUSE_BTN_SOS", 534, -91, 84, 20, function()
        local ok, err = ns.ChatChannel.SendSOS()
        if not ok then ns.Warn(string.format(ns.L.SOS_FAILED, tostring(err))) end
    end)

    -- Hidden-until-clicked copyable Backup Key box
    manageBox.keyBackupInput = CreateFrame("EditBox", nil, manageBox, "InputBoxTemplate")
    manageBox.keyBackupInput:SetSize(602, 18)
    manageBox.keyBackupInput:SetPoint("TOPLEFT", manageBox, "TOPLEFT", 18, -114)
    manageBox.keyBackupInput:SetAutoFocus(false)
    if manageBox.keyBackupInput.SetFontObject then manageBox.keyBackupInput:SetFontObject("ChatFontNormal") end
    manageBox.keyBackupInput:SetScript("OnEscapePressed", function(self) self:ClearFocus(); self:Hide() end)
    manageBox.keyBackupInput:Hide()

    -- Row 3: Verify / Invite / Set Relation / Deny Member (Zero slash commands needed!)
    manageBox.verNameInput = CreateLabeledInput(manageBox, "HOUSE_LBL_MEMBER", 14, -134, 136)
    manageBox.verRelInput = CreateLabeledInput(manageBox, "HOUSE_LBL_RELATION", 158, -134, 108)
    manageBox.verRelToInput = CreateLabeledInput(manageBox, "HOUSE_LBL_RELATED_TO", 274, -134, 108)
    manageBox.verifyBtn = CreateButton(manageBox, "HOUSE_BTN_VERIFY", 390, -149, 58, 20, function()
        local ok, res = ns.House.VerifyMember(manageBox.verNameInput:GetText(), {
            relation = manageBox.verRelInput:GetText(),
            relatedTo = manageBox.verRelToInput:GetText(),
        })
        if not ok then
            ns.Warn(string.format(ns.L.HOUSE_ERR_VERIFY, tostring(res)))
        else
            ns.Print(string.format(ns.L.HOUSE_VERIFY_OK, res.fullName))
            manageBox.verNameInput:SetText("")
        end
        Ledger.RefreshActiveTab()
    end)
    manageBox.inviteBtn = CreateButton(manageBox, "HOUSE_BTN_INVITE", 452, -149, 58, 20, function()
        local ok, res = ns.Sync.SendHouseInvite(manageBox.verNameInput:GetText(), {
            relation = manageBox.verRelInput:GetText(),
            relatedTo = manageBox.verRelToInput:GetText(),
        })
        if not ok then
            ns.Warn(string.format(ns.L.HOUSE_ERR_INVITE, tostring(res)))
        else
            ns.Print(string.format(ns.L.HOUSE_INVITE_SENT, res.targetFullName))
            manageBox.verNameInput:SetText("")
        end
    end)
    manageBox.setRelBtn = CreateButton(manageBox, "HOUSE_BTN_SET_REL", 514, -149, 58, 20, function()
        local ok, res = ns.House.SetMemberRelation(
            manageBox.verNameInput:GetText(),
            manageBox.verRelInput:GetText(),
            manageBox.verRelToInput:GetText()
        )
        if not ok then
            ns.Warn(string.format(ns.L.HOUSE_ERROR, tostring(res)))
        else
            local ofStr = res.relatedTo and (" of " .. res.relatedTo) or ""
            ns.Print(string.format(ns.L.HOUSE_RELATION_SET, res.fullName, tostring(res.relation or ""), ofStr))
        end
        Ledger.RefreshActiveTab()
    end)
    manageBox.denyBtn = CreateButton(manageBox, "HOUSE_BTN_DENY", 576, -149, 52, 20, function()
        local targetName = manageBox.verNameInput:GetText()
        local ok, err = ns.House.MarkDenied(targetName)
        if not ok then
            ns.Warn(string.format(ns.L.HOUSE_ERROR, tostring(err)))
        else
            ns.Print(string.format(ns.L.HOUSE_DENIED, targetName, ns.House.GetMyHouse().houseId))
            manageBox.verNameInput:SetText("")
        end
        Ledger.RefreshActiveTab()
    end)

    -- Pending Requests banner (shown dynamically when password-join requests are waiting)
    manageBox.pendingBar = CreateFrame("Frame", nil, manageBox)
    manageBox.pendingBar:SetSize(610, 22)
    manageBox.pendingBar:SetPoint("TOPLEFT", manageBox, "TOPLEFT", 14, -174)
    manageBox.pendingText = manageBox.pendingBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    manageBox.pendingText:SetPoint("LEFT", manageBox.pendingBar, "LEFT", 0, 0)
    manageBox.pendingApproveBtn = CreateButton(manageBox.pendingBar, "HOUSE_BTN_APPROVE", 446, 0, 78, 20, function()
        local reqs = ns.House.GetPendingRequests()
        if reqs[1] then
            local ok = ns.House.ApprovePendingRequest(reqs[1].fullName, {})
            if ok then
                ns.Sync.SendJoinAck(reqs[1].fullName, ns.House.GetMyHouse())
            end
            Ledger.RefreshActiveTab()
        end
    end)
    manageBox.pendingRejectBtn = CreateButton(manageBox.pendingBar, "HOUSE_BTN_REJECT", 528, 0, 74, 20, function()
        local reqs = ns.House.GetPendingRequests()
        if reqs[1] then
            ns.House.RejectPendingRequest(reqs[1].fullName)
            Ledger.RefreshActiveTab()
        end
    end)
    manageBox.pendingBar:Hide()

    -- Roster header + pagination buttons
    manageBox.rosterLabel = manageBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    manageBox.rosterLabel:SetPoint("TOPLEFT", manageBox, "TOPLEFT", 14, -198)
    BindLoc(manageBox.rosterLabel, "HOUSE_ROSTER_HDR")

    manageBox.rosterPrevBtn = CreateButton(manageBox, "ENEMIES_BTN_PREV", 482, -195, 70, 18, function()
        if rosterPage > 1 then rosterPage = rosterPage - 1; panel.Refresh() end
    end)
    manageBox.rosterNextBtn = CreateButton(manageBox, "ENEMIES_BTN_NEXT", 556, -195, 70, 18, function()
        rosterPage = rosterPage + 1; panel.Refresh()
    end)

    -- Roster rows with inline Role / Rel / Remove controls
    manageBox.rows = CreateRowPool(manageBox, -218, ROSTER_PAGE_SIZE, 22)
    for i = 1, #manageBox.rows do
        local row = manageBox.rows[i]
        row.text:SetPoint("RIGHT", row, "RIGHT", -166, 0)

        local roleBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        roleBtn:SetSize(78, 18)
        roleBtn:SetPoint("RIGHT", row, "RIGHT", -82, 0)
        row.roleBtn = roleBtn

        local relBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        relBtn:SetSize(44, 18)
        relBtn:SetPoint("RIGHT", row, "RIGHT", -34, 0)
        BindLoc(relBtn, "HOUSE_BTN_ROW_REL")
        row.relBtn = relBtn

        local rmBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        rmBtn:SetSize(26, 18)
        rmBtn:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        BindLoc(rmBtn, "HOUSE_BTN_ROW_REMOVE")
        row.rmBtn = rmBtn
    end

    function panel.Refresh()
        local L = ns.L
        local house = ns.House.GetMyHouse()
        if not house then
            panel.headerText:SetText(L.HOUSE_NOT_IN_HOUSE)
            foundBox:Show()
            manageBox:Hide()
            return
        end
        foundBox:Hide()
        manageBox:Show()

        local members = ns.House.GetVerifiedMembers(house.houseId)
        local isPatriarch = ns.House.IsPatriarch(house)
        local isLeader = ns.House.IsLeader(house)
        local canVerify = ns.House.CanVerify(house)
        local me = ns.Api.SafeUnitIdentity("player")
        local myKey = me and me.compactKey or nil

        panel.headerText:SetText(string.format(
            L.HOUSE_HEADER_FMT,
            house.displayName, house.houseId, house.manifestVersion or 1, #members, house.joinPolicy
        ))
        manageBox.renameInput:SetText(house.displayName or "")
        if manageBox.renameInput.SetCursorPosition then manageBox.renameInput:SetCursorPosition(0) end
        manageBox.chanInput:SetText(house.channelName or "")
        if manageBox.chanInput.SetCursorPosition then manageBox.chanInput:SetCursorPosition(0) end
        manageBox.policyBtn:SetText(
            house.verifyPolicy == ns.House.VERIFY_POLICY.ANY_VERIFIED_MEMBER and L.HOUSE_POLICY_ANY or L.HOUSE_POLICY_LEADERS
        )

        local reqs = ns.House.GetPendingRequests()
        if #reqs > 0 then
            manageBox.pendingText:SetText(string.format(L.HOUSE_PENDING_FMT, #reqs, reqs[1].fullName))
            manageBox.pendingBar:Show()
        else
            manageBox.pendingBar:Hide()
        end

        local pg = Ledger.PaginateList(members, rosterPage, ROSTER_PAGE_SIZE)
        rosterPage = pg.page
        if pg.totalPages > 1 then
            manageBox.rosterLabel:SetText(string.format(L.HOUSE_ROSTER_PAGE_FMT, pg.page, pg.totalPages))
            manageBox.rosterPrevBtn:Show()
            manageBox.rosterNextBtn:Show()
            if manageBox.rosterPrevBtn.SetEnabled then manageBox.rosterPrevBtn:SetEnabled(pg.page > 1) end
            if manageBox.rosterNextBtn.SetEnabled then manageBox.rosterNextBtn:SetEnabled(pg.page < pg.totalPages) end
        else
            manageBox.rosterLabel:SetText(L.HOUSE_ROSTER_HDR)
            manageBox.rosterPrevBtn:Hide()
            manageBox.rosterNextBtn:Hide()
        end

        for i = 1, #manageBox.rows do
            local row = manageBox.rows[i]
            local m = pg.items[i]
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

                if isPatriarch then
                    row.roleBtn:SetText(m.role)
                    row.roleBtn:SetScript("OnClick", function()
                        local ok, res = Ledger.CycleMemberRole(m.fullName)
                        if not ok then
                            ns.Warn(string.format(L.HOUSE_ERR_ROLE, tostring(res)))
                        else
                            ns.Print(string.format(L.HOUSE_ROLE_SET, res.fullName, res.role))
                        end
                        panel.Refresh()
                    end)
                    row.roleBtn:Show()
                else
                    row.roleBtn:Hide()
                end

                if canVerify then
                    row.relBtn:SetScript("OnClick", function()
                        manageBox.verNameInput:SetText(m.fullName or "")
                        manageBox.verRelInput:SetText(m.relation or "")
                        manageBox.verRelToInput:SetText(m.relatedTo or "")
                    end)
                    row.relBtn:Show()
                else
                    row.relBtn:Hide()
                end

                if isLeader and m.compactKey ~= myKey then
                    row.rmBtn:SetScript("OnClick", function()
                        local ok, err = ns.House.RemoveMember(m.fullName)
                        if not ok then
                            ns.Warn(string.format(L.HOUSE_ERR_REMOVE, tostring(err)))
                        else
                            ns.Print(string.format(L.HOUSE_REMOVED_OK, m.fullName))
                        end
                        panel.Refresh()
                    end)
                    row.rmBtn:Show()
                else
                    row.rmBtn:Hide()
                end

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

    panel.searchBox = CreateLabeledInput(panel, "ENEMIES_SEARCH_LBL", 14, -6, 150)
    panel.searchBox:SetScript("OnTextChanged", function(self)
        enemySearch = self:GetText() or ""
        ResetAndRefresh()
    end)

    CreateButton(panel, "ENEMIES_BTN_WEEKLY", 174, -20, 66, 20, function() enemyPeriod = "weekly"; ResetAndRefresh() end)
    CreateButton(panel, "ENEMIES_BTN_MONTHLY", 244, -20, 66, 20, function() enemyPeriod = "monthly"; ResetAndRefresh() end)
    CreateButton(panel, "ENEMIES_BTN_ALLTIME", 314, -20, 68, 20, function() enemyPeriod = "allTime"; ResetAndRefresh() end)

    panel.sortBtn = CreateButton(panel, nil, 386, -20, 120, 20, function()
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

    panel.wantedBtn = CreateButton(panel, nil, 512, -20, 114, 20, function()
        enemyWantedOnly = not enemyWantedOnly
        ResetAndRefresh()
    end)

    panel.rows = CreateRowPool(panel, -50, ENEMY_PAGE_SIZE, 21)

    -- Quick manual PvP Kill Logger bar (replaces /fl logkill)
    local logLbl = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    logLbl:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, -314)
    BindLoc(logLbl, "ENEMIES_LOG_LBL")

    local logNameBox = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    logNameBox:SetSize(172, 20)
    logNameBox:SetPoint("LEFT", logLbl, "RIGHT", 10, 0)
    logNameBox:SetAutoFocus(false)
    if logNameBox.SetFontObject then logNameBox:SetFontObject("ChatFontNormal") end
    if logNameBox.SetTextColor then logNameBox:SetTextColor(1, 1, 1, 1) end
    logNameBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    panel.logNameBox = logNameBox

    panel.useTargetBtn = CreateButton(panel, "ENEMIES_BTN_USE_TARGET", 296, -309, 64, 20, function()
        local ident = ns.Api.SafeUnitIdentity("target")
        if ident and ident.isEnemy and ident.fullName then
            logNameBox:SetText(ident.fullName)
        else
            ns.Warn(ns.L.ENEMIES_ERR_NO_TARGET)
        end
    end)

    panel.logTagBtn = CreateButton(panel, nil, 366, -309, 98, 20, function()
        enemyLogTagIdx = (enemyLogTagIdx % #ENEMY_LOG_TAGS) + 1
        panel.logTagBtn:SetText(ENEMY_LOG_TAGS[enemyLogTagIdx])
    end)
    panel.logTagBtn:SetText(ENEMY_LOG_TAGS[enemyLogTagIdx])

    panel.logKillBtn = CreateButton(panel, "ENEMIES_BTN_LOG_KILL", 470, -309, 92, 20, function()
        local name = logNameBox:GetText()
        local tag = ENEMY_LOG_TAGS[enemyLogTagIdx]
        local ok, res = Ledger.LogEnemyKillFromUI(name, tag)
        if ok then
            local _, sur = ns.Api.SplitFullName(name)
            ns.Print(string.format(ns.L.LOGKILL_OK, name, tostring(sur or "")))
            logNameBox:SetText("")
            ResetAndRefresh()
        else
            ns.Warn(string.format(ns.L.LOGKILL_ERR, tostring(res)))
        end
    end)

    -- Pagination footer bar
    panel.prevBtn = CreateButton(panel, "ENEMIES_BTN_PREV", 14, -356, 86, 22, function()
        if enemyPage > 1 then
            enemyPage = enemyPage - 1
            panel.RenderPageOnly()
        end
    end)
    panel.pageText = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.pageText:SetPoint("LEFT", panel.prevBtn, "RIGHT", 12, 0)
    panel.pageText:SetSize(410, 20)
    panel.pageText:SetJustifyH("CENTER")

    panel.nextBtn = CreateButton(panel, "ENEMIES_BTN_NEXT", 538, -356, 86, 22, function()
        if cachedEnemyList then
            local maxP = math.max(1, math.ceil(#cachedEnemyList / ENEMY_PAGE_SIZE))
            if enemyPage < maxP then
                enemyPage = enemyPage + 1
                panel.RenderPageOnly()
            end
        end
    end)

    function panel.RenderPageOnly()
        local L = ns.L
        local pg = Ledger.PaginateList(cachedEnemyList or {}, enemyPage, ENEMY_PAGE_SIZE)
        enemyPage = pg.page
        local periodLabel = (enemyPeriod == "monthly" and L.ENEMIES_BTN_MONTHLY)
            or (enemyPeriod == "allTime" and L.ENEMIES_BTN_ALLTIME)
            or L.ENEMIES_BTN_WEEKLY
        panel.pageText:SetText(string.format(
            L.ENEMIES_PAGE_FMT,
            pg.page, pg.totalPages, pg.totalItems, periodLabel, GetSortLabel(enemySortBy)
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
                    L.ENEMIES_ROW_FMT,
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
        local L = ns.L
        local hasHH = ns.HeadhunterAdapter and ns.HeadhunterAdapter.IsAvailable()
        if panel.wantedBtn then
            if hasHH then
                panel.wantedBtn:SetText(enemyWantedOnly and L.ENEMIES_WANTED_ON or L.ENEMIES_WANTED_OFF)
                panel.wantedBtn:Show()
            else
                enemyWantedOnly = false
                panel.wantedBtn:Hide()
            end
        end
        if panel.sortBtn then
            panel.sortBtn:SetText(string.format(L.ENEMIES_SORT_BTN_FMT, GetSortLabel(enemySortBy)))
        end
        cachedEnemyList = Ledger.QueryEnemyFamilies(enemyPeriod, enemySearch, enemyWantedOnly, enemySortBy)
        panel.RenderPageOnly()
    end
end

local function BuildAlliesPanel(panel)
    panel.searchBox = CreateLabeledInput(panel, "ALLIES_SEARCH_LBL", 14, -8, 180)
    panel.searchBox:SetScript("OnTextChanged", function(self)
        allySearch = self:GetText() or ""
        panel.Refresh()
    end)

    CreateButton(panel, "ALLIES_BTN_ALL", 214, -22, 66, 20, function() allyFilter = "ALL"; panel.Refresh() end)
    CreateButton(panel, "ALLIES_BTN_ALLIED", 286, -22, 74, 20, function() allyFilter = "ALLIED"; panel.Refresh() end)
    CreateButton(panel, "ALLIES_BTN_TRUSTED", 366, -22, 84, 20, function() allyFilter = "TRUSTED"; panel.Refresh() end)
    CreateButton(panel, "ALLIES_BTN_RIVAL", 456, -22, 68, 20, function() allyFilter = "RIVAL"; panel.Refresh() end)

    panel.rows = CreateRowPool(panel, -54, 12, 22)
    for i = 1, #panel.rows do
        local row = panel.rows[i]
        row.text:SetPoint("RIGHT", row, "RIGHT", -92, 0)
        local dipBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        dipBtn:SetSize(82, 18)
        dipBtn:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        row.dipBtn = dipBtn
    end

    -- Direct Diplomacy bar by HouseId (replaces /fl house ally|rival|neutral)
    local dipLbl = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dipLbl:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, -354)
    BindLoc(dipLbl, "ALLIES_DIPLO_LBL")

    local dipInput = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    dipInput:SetSize(160, 20)
    dipInput:SetPoint("LEFT", dipLbl, "RIGHT", 10, 0)
    dipInput:SetAutoFocus(false)
    if dipInput.SetFontObject then dipInput:SetFontObject("ChatFontNormal") end
    if dipInput.SetTextColor then dipInput:SetTextColor(1, 1, 1, 1) end
    dipInput:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    panel.dipInput = dipInput

    local function ApplyManualDiplo(status)
        local hid = (dipInput:GetText() or ""):match("^%s*(.-)%s*$")
        local ok, err = ns.House.SetDiplomacy(hid, status)
        if not ok then
            ns.Warn(string.format(ns.L.HOUSE_ERROR, tostring(err)))
        else
            ns.Print(string.format(ns.L.HOUSE_DIPLO_SET, hid, status))
            dipInput:SetText("")
            panel.Refresh()
        end
    end
    CreateButton(panel, "ALLIES_BTN_ALLIED", 386, -349, 72, 20, function() ApplyManualDiplo(ns.House.DIPLOMACY.ALLIED) end)
    CreateButton(panel, "ALLIES_BTN_RIVAL", 464, -349, 72, 20, function() ApplyManualDiplo(ns.House.DIPLOMACY.RIVAL) end)
    CreateButton(panel, "ALLIES_BTN_NEUTRAL", 542, -349, 76, 20, function() ApplyManualDiplo(ns.House.DIPLOMACY.NEUTRAL) end)

    function panel.Refresh()
        local list = Ledger.QuerySameFactionHouses(allyFilter, allySearch)
        local myHouse = ns.House.GetMyHouse()
        local canDiplo = myHouse and ns.House.IsLeader(myHouse)
        for i = 1, #panel.rows do
            local row = panel.rows[i]
            local item = list[i]
            if item then
                row.text:SetText(string.format(
                    ns.L.ALLIES_ROW_FMT,
                    item.displayName, item.houseId, item.diplomacy,
                    item.tier.color, item.tier.label, item.score, item.memberCount
                ))
                row:SetScript("OnClick", function()
                    ns.DossierFrame.OpenForHouse(item.houseId)
                end)
                if canDiplo and myHouse.houseId ~= item.houseId then
                    row.dipBtn:SetText(item.diplomacy)
                    row.dipBtn:SetScript("OnClick", function()
                        local ok, res = Ledger.CycleHouseDiplomacy(item.houseId)
                        if ok then
                            ns.Print(string.format(ns.L.HOUSE_DIPLO_SET, item.houseId, res))
                        else
                            ns.Warn(string.format(ns.L.HOUSE_ERROR, tostring(res)))
                        end
                        panel.Refresh()
                    end)
                    row.dipBtn:Show()
                else
                    row.dipBtn:Hide()
                end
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
    end
end

local function BuildNetworkPanel(panel)
    panel.statsText = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    panel.statsText:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, -10)
    panel.statsText:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -14, -10)
    panel.statsText:SetJustifyH("LEFT")

    panel.syncBtn = CreateButton(panel, "NET_BTN_SYNC", 14, -56, 102, 22, function()
        ns.Sync.TriggerManualSync()
        panel.Refresh()
    end)
    panel.inspectBtn = CreateButton(panel, "NET_BTN_INSPECT", 122, -56, 122, 22, function()
        local vm, err = ns.DossierFrame.OpenForUnit("target")
        if not vm then
            ns.Warn(string.format(ns.L.NET_ERR_INSPECT, tostring(err)))
        end
    end)
    panel.scanHHBtn = CreateButton(panel, "NET_BTN_SCAN_HH", 250, -56, 128, 22, function()
        local ok, repCount, famCount = ns.HeadhunterIngestor.RunScan()
        if ok then
            ns.Print(string.format(ns.L.NET_HH_SCANNED, repCount or 0, famCount or 0))
            panel.Refresh()
        else
            ns.Warn(ns.L.NET_HH_UNAVAILABLE)
        end
    end)
    panel.langBtn = CreateButton(panel, nil, 384, -56, 234, 22, function()
        Ledger.CycleLanguage()
    end)

    -- Settings Checkboxes (replaces /fl debug and exposes tooltip preferences)
    panel.cbUnverified = CreateSettingCheckbox(panel, "NET_OPT_UNVERIFIED_TIP", "showUnverifiedTooltip", 14, -84)
    panel.cbHHTip = CreateSettingCheckbox(panel, "NET_OPT_HH_TIP", "showHeadhunterTooltip", 14, -106)
    panel.cbDebug = CreateSettingCheckbox(panel, "NET_OPT_DEBUG", "debug", 14, -128)

    panel.langHint = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.langHint:SetPoint("TOPLEFT", panel, "TOPLEFT", 360, -88)
    panel.langHint:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -14, -88)
    panel.langHint:SetJustifyH("LEFT")
    BindLoc(panel.langHint, "NET_LANG_HINT")

    panel.logText = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.logText:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, -158)
    panel.logText:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -14, 14)
    panel.logText:SetJustifyH("LEFT")
    panel.logText:SetJustifyV("TOP")

    function panel.Refresh()
        local L = ns.L
        local counts = ns.DB.GetCounts()
        local settings = ns.DB.GetSettings()
        local qdb = (type(_G.GetLibQuestieDB) == "function") and "QuestieDB" or nil
        local hh = (type(_G.HeadHunter_DB) == "table") and "HeadHunter" or nil
        local deps = {}
        if qdb then deps[#deps + 1] = qdb end
        if hh then deps[#deps + 1] = hh end

        if panel.scanHHBtn then
            if hh then panel.scanHHBtn:Show() else panel.scanHHBtn:Hide() end
        end
        if panel.langBtn then
            panel.langBtn:SetText(string.format(L.NET_LANG_BTN_FMT, GetLanguageDisplayLabel()))
        end
        if panel.cbUnverified and panel.cbUnverified.SetChecked then
            panel.cbUnverified:SetChecked(settings.showUnverifiedTooltip ~= false)
        end
        if panel.cbHHTip and panel.cbHHTip.SetChecked then
            panel.cbHHTip:SetChecked(settings.showHeadhunterTooltip ~= false)
        end
        if panel.cbDebug and panel.cbDebug.SetChecked then
            panel.cbDebug:SetChecked(settings.debug == true)
        end

        panel.statsText:SetText(string.format(
            L.NET_STATS_FMT,
            ns.Sync.GetPeerCount(), ns.Sync.stats.sentPackets, ns.Sync.stats.receivedMessages, ns.Sync.GetQueueLength(),
            counts.houses, counts.enemyFamilies, counts.events,
            #deps > 0 and table.concat(deps, ", ") or L.NET_DEPS_NONE
        ))

        local log = ns.DB.GetAccountDB().debugLog or {}
        local recent = {}
        local startIdx = math.max(1, #log - 11)
        for i = #log, startIdx, -1 do
            recent[#recent + 1] = log[i]
        end
        panel.logText:SetText(L.NET_LOG_HDR .. "\n" .. table.concat(recent, "\n"))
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
    BindLoc(author, "SUPPORT_AUTHOR")

    local msg = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    msg:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", 0, -22)
    msg:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -20, -88)
    msg:SetJustifyH("LEFT")
    BindLoc(msg, "SUPPORT_BODY")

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
    BindLoc(copyHint, "SUPPORT_COPY_HINT")

    local fillMailBtn = CreateButton(panel, "SUPPORT_BTN_FILL_MAIL", 18, -214, 150, 24, function()
        if ns.SupportPopup and ns.SupportPopup.FillInGameMail then
            ns.SupportPopup.FillInGameMail(mailBox)
        end
    end)
    panel.fillMailBtn = fillMailBtn

    function panel.Refresh()
        mailBox:SetText("Golddigger Tips")
        if mailBox.SetCursorPosition then mailBox.SetCursorPosition(0) end
    end
end

-- ============================================================
-- Blizzard Options > AddOns Panel (Settings API — WoW: Forever 16001)
-- ============================================================
function Ledger.RegisterBlizzardSettings()
    if blizzPanel then return blizzPanel end
    if not CreateFrame or not UIParent then return nil end

    local panel = CreateFrame("Frame", "FamilyLineOptionsPanel", UIParent)
    panel.name = "FamilyLine"

    local iconTex = panel:CreateTexture(nil, "ARTWORK")
    iconTex:SetSize(32, 32)
    iconTex:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -14)
    if iconTex.SetTexture then
        iconTex:SetTexture("Interface\\AddOns\\FamilyLine\\Media\\Icon")
    end

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", iconTex, "TOPRIGHT", 10, -2)
    title:SetText("FamilyLine  |cff999999v" .. ns.version .. "|r")

    local desc = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    desc:SetPoint("RIGHT", panel, "RIGHT", -24, 0)
    desc:SetJustifyH("LEFT")
    BindLoc(desc, "BLIZZ_DESC")
    panel.desc = desc

    panel.openBtn = CreateButton(panel, "BLIZZ_OPEN_BTN", 16, -64, 150, 24, function()
        if _G.HideUIPanel and _G.SettingsPanel and _G.SettingsPanel:IsShown() then
            _G.HideUIPanel(_G.SettingsPanel)
        end
        Ledger.Show("myhouse")
    end)
    panel.langBtn = CreateButton(panel, nil, 176, -64, 220, 24, function()
        Ledger.CycleLanguage()
    end)

    panel.cbUnverified = CreateSettingCheckbox(panel, "NET_OPT_UNVERIFIED_TIP", "showUnverifiedTooltip", 16, -104)
    panel.cbHHTip = CreateSettingCheckbox(panel, "NET_OPT_HH_TIP", "showHeadhunterTooltip", 16, -130)
    panel.cbDebug = CreateSettingCheckbox(panel, "NET_OPT_DEBUG", "debug", 16, -156)

    function panel.Refresh()
        local settings = ns.DB and ns.DB.GetSettings() or {}
        if panel.langBtn then
            panel.langBtn:SetText(string.format(ns.L.NET_LANG_BTN_FMT, GetLanguageDisplayLabel()))
        end
        if panel.cbUnverified and panel.cbUnverified.SetChecked then
            panel.cbUnverified:SetChecked(settings.showUnverifiedTooltip ~= false)
        end
        if panel.cbHHTip and panel.cbHHTip.SetChecked then
            panel.cbHHTip:SetChecked(settings.showHeadhunterTooltip ~= false)
        end
        if panel.cbDebug and panel.cbDebug.SetChecked then
            panel.cbDebug:SetChecked(settings.debug == true)
        end
    end

    panel:SetScript("OnShow", function()
        panel.Refresh()
    end)
    panel.Refresh()
    blizzPanel = panel

    if _G.Settings and _G.Settings.RegisterCanvasLayoutCategory and _G.Settings.RegisterAddOnCategory then
        local cat = _G.Settings.RegisterCanvasLayoutCategory(panel, "FamilyLine")
        if cat then
            _G.Settings.RegisterAddOnCategory(cat)
            Ledger.settingsCategory = cat
        end
    elseif _G.InterfaceOptions_AddCategory then
        _G.InterfaceOptions_AddCategory(panel)
    end
    return panel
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
        { id = "myhouse",   locKey = "TAB_MY_HOUSE",   builder = BuildMyHousePanel,         w = 88 },
        { id = "enemies",   locKey = "TAB_ENEMIES",    builder = BuildEnemiesPanel,         w = 82 },
        { id = "allies",    locKey = "TAB_ALLIES",     builder = BuildAlliesPanel,          w = 74 },
        { id = "diagrams",  locKey = "TAB_DIAGRAMS",   builder = BuildDiagramsPanel,        w = 86 },
        { id = "questsync", locKey = "TAB_QUEST_SYNC", builder = BuildQuestSyncPlaceholder, w = 90 },
        { id = "network",   locKey = "TAB_NETWORK",    builder = BuildNetworkPanel,         w = 76 },
        { id = "support",   locKey = "TAB_SUPPORT",    builder = BuildSupportPanel,         w = 76 },
    }

    local xPos = 12
    for i = 1, #coreTabs do
        local t = coreTabs[i]
        local p = CreateFrame("Frame", nil, f.content)
        p:SetAllPoints(f.content)
        p:Hide()
        t.builder(p)
        f.panels[t.id] = p

        local btn = CreateButton(f, t.locKey, xPos, -38, t.w, 22, function()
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
                local btn = CreateButton(f, nil, xPos, -38, 96, 22, function()
                    Ledger.SelectTab(et.id)
                end)
                btn:SetText(et.label)
                f.tabButtons[et.id] = btn
                xPos = xPos + 100
            end
        end
    end

    if not localeHooked then
        localeHooked = true
        ns.RegisterCallback("LOCALE_CHANGED", function()
            Ledger.RefreshLocale()
        end)
        ns.RegisterCallback("SETTINGS_CHANGED", function()
            if blizzPanel and blizzPanel.Refresh then blizzPanel.Refresh() end
            if frame and frame.panels and frame.panels.network and frame.panels.network.Refresh then
                frame.panels.network.Refresh()
            end
        end)
    end

    f:Hide()
    frame = f
    return frame
end

function Ledger.RefreshLocale()
    for i = 1, #locBindings do
        local b = locBindings[i]
        if b.widget and b.widget.SetText then
            b.widget:SetText(ns.L[b.key])
        end
    end
    if blizzPanel and blizzPanel.Refresh then
        blizzPanel.Refresh()
    end
    if frame and frame.panels then
        if frame.panels.network and frame.panels.network.langBtn then
            frame.panels.network.langBtn:SetText(string.format(ns.L.NET_LANG_BTN_FMT, GetLanguageDisplayLabel()))
        end
        local activePanel = frame.panels[activeTabId]
        if activePanel and activePanel.Refresh then
            activePanel.Refresh()
        end
    end
    if ns.DossierFrame and ns.DossierFrame.GetCurrentViewModel and ns.DossierFrame.GetCurrentViewModel() then
        ns.DossierFrame.Refresh()
    end
end

function Ledger.GetFrame()
    return EnsureFrame()
end

function Ledger.GetBlizzardPanel()
    return blizzPanel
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
    if ns.SupportPopup and ns.SupportPopup.RecordUse then
        ns.SupportPopup.RecordUse()
    end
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
