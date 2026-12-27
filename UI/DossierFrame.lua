local _, ns = ...

local Dossier = {}
ns.DossierFrame = Dossier

local frame = nil
local currentCtx = nil
local currentViewModel = nil

local function HexToRGB(hexColor)
    if type(hexColor) ~= "string" then return 0.8, 0.8, 0.8 end
    local h = hexColor:gsub("^ff", "")
    local r = tonumber(h:sub(1, 2), 16) or 204
    local g = tonumber(h:sub(3, 4), 16) or 204
    local b = tonumber(h:sub(5, 6), 16) or 204
    return r / 255, g / 255, b / 255
end

-- Pure, unit-testable ViewModel builder for both enemy and friendly dossiers
function Dossier.BuildViewModel(ctx)
    if not ctx or not ctx.surname then return nil end

    local isEnemy = ctx.isEnemy and true or false
    local vm = {
        fullName = ctx.fullName or ctx.surname,
        surname = ctx.surname,
        isEnemy = isEnemy,
        class = ctx.class,
        level = ctx.level,
        guild = ctx.guild,
        lastZone = ctx.lastZone,
        badges = {},
        members = {},
        topTags = {},
        externalIntel = {},
    }

    if isEnemy then
        local ledger = ns.Reputation.GetEnemyLedger(ctx.surname)
        local score = ledger and ledger.score or ns.Reputation.ENEMY_DEFAULT_SCORE
        local tier = ledger and ledger.tier or ns.Reputation.GetEnemyTier(score)

        vm.title = string.format(ns.L.DOSSIER_FAMILY_FMT, ctx.surname)
        vm.subtitle = ns.L.DOSSIER_OPPOSITE_FACTION
        vm.score = score
        vm.scoreMin = 0
        vm.scoreMax = 1000
        vm.tier = tier
        vm.uniqueSources = ledger and ledger.uniqueReporters or 0
        vm.topTags = ledger and ledger.topTags or {}
        vm.weekly = ledger and ledger.weekly or { killsAgainstFaction = 0, killsAgainstMyHouse = 0, deathsToFaction = 0, deathsToMyHouse = 0 }
        vm.monthly = ledger and ledger.monthly or { killsAgainstFaction = 0, killsAgainstMyHouse = 0, deathsToFaction = 0, deathsToMyHouse = 0 }
        vm.allTime = ledger and ledger.allTime or { killsAgainstFaction = 0, killsAgainstMyHouse = 0, deathsToFaction = 0, deathsToMyHouse = 0 }
        vm.myFeud = (ns.House and ns.House.GetEnemyFeud) and ns.House.GetEnemyFeud(ctx.surname) or "NONE"
        vm.alliedRelations = (ns.House and ns.House.GetAlliedRelationsForTarget)
            and ns.House.GetAlliedRelationsForTarget(ctx.surname, { isEnemy = true })
            or {}

        for _, m in pairs((ledger and ledger.members) or {}) do
            vm.members[#vm.members + 1] = {
                fullName = m.fullName or "Unknown",
                detail = string.format("%s%s%s",
                    m.level and ("Lv " .. tostring(m.level) .. " ") or "",
                    m.class or "",
                    m.lastZone and (" - " .. m.lastZone) or ""
                ),
            }
        end
        table.sort(vm.members, function(a, b) return a.fullName < b.fullName end)

        -- Collect read-only external intel (e.g. HeadHunter WANTED summary)
        if ns.Ext and ns.Ext.GetExternalIntelProviders then
            for extId, providerFn in pairs(ns.Ext.GetExternalIntelProviders()) do
                local ok, intel = pcall(providerFn, ctx)
                if ok and type(intel) == "table" then
                    vm.externalIntel[extId] = intel
                end
            end
        end
    else
        local state, houseId, memRec = ns.House.GetCharacterVerificationState(ctx.fullName or "", ctx.houseId)
        local house = houseId and ns.House.GetHouse(houseId) or (ctx.houseId and ns.House.GetHouse(ctx.houseId))
        vm.verificationState = state
        vm.houseId = house and house.houseId or nil
        vm.targetKey = vm.houseId or (ctx.compactKey and ("char:" .. ctx.compactKey)) or nil

        if house then
            vm.title = house.displayName
            vm.subtitle = string.format(ns.L.DOSSIER_VERIFIED_SUB, house.houseId)
            vm.diplomacy = ns.House.GetDiplomacy(house.houseId)
            local verifiedList = ns.House.GetVerifiedMembers(house.houseId)
            for i = 1, #verifiedList do
                local m = verifiedList[i]
                local rel = m.relation and (m.relation .. (m.relatedTo and (" of " .. m.relatedTo) or "")) or ""
                vm.members[#vm.members + 1] = {
                    fullName = m.fullName,
                    role = m.role,
                    detail = "[" .. m.role .. "]" .. (rel ~= "" and (" " .. rel) or ""),
                }
            end
        else
            vm.title = string.format(ns.L.DOSSIER_UNLINKED_TITLE, ctx.surname)
            vm.subtitle = (state == ns.House.STATE.DENIED) and ns.L.DOSSIER_DENIED_SUB or ns.L.DOSSIER_UNVERIFIED_SUB
            local charDip = (ns.House.GetCharacterDiplomacy and ctx.fullName)
                and ns.House.GetCharacterDiplomacy(ctx.fullName)
                or ns.House.DIPLOMACY.NEUTRAL
            vm.diplomacy = charDip
            -- Populate any allied/rival character contacts tracked under this unverified surname
            if ns.House.GetGroupedSameFactionFamilies then
                local sk = ns.Api.NormalizeSurnameKey(ctx.surname)
                local groups = ns.House.GetGroupedSameFactionFamilies()
                for i = 1, #groups do
                    local g = groups[i]
                    if not g.verified and g.surnameKey == sk then
                        if vm.diplomacy == ns.House.DIPLOMACY.NEUTRAL then
                            vm.diplomacy = g.diplomacy
                        end
                        for j = 1, #(g.contacts or {}) do
                            vm.members[#vm.members + 1] = {
                                fullName = g.contacts[j],
                                detail = "[" .. g.diplomacy .. " Contact]",
                            }
                        end
                        break
                    end
                end
            end
        end

        local repSum = vm.targetKey and ns.Reputation.GetSameFactionSummary(vm.targetKey) or nil
        vm.score = repSum and repSum.score or 0
        vm.scoreMin = -1000
        vm.scoreMax = 1000
        vm.tier = repSum and repSum.tier or ns.Reputation.GetSameFactionTier(0)
        vm.uniqueSources = repSum and repSum.uniqueAuthors or 0
        vm.topTags = repSum and repSum.topTags or {}
        vm.myMemberRec = memRec
    end

    return vm
end

local function CreateActionButton(parent, text, width, onClick)
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(width, 22)
    btn:SetText(text)
    btn:SetScript("OnClick", onClick)
    return btn
end

local function EnsureFrame()
    if frame then return frame end
    if not CreateFrame or not UIParent then return nil end

    local ok, f = pcall(CreateFrame, "Frame", "FamilyLineDossierFrame", UIParent, "BackdropTemplate")
    if not ok or not f then
        f = CreateFrame("Frame", "FamilyLineDossierFrame", UIParent)
    end
    if not f or not f.SetSize then return nil end

    f:SetSize(420, 500)
    f:SetPoint("CENTER", UIParent, "CENTER", 220, 20)
    f:SetFrameStrata("HIGH")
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
        table.insert(UISpecialFrames, "FamilyLineDossierFrame")
    end

    -- Close button
    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)

    -- Header
    f.titleText = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.titleText:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -14)
    f.titleText:SetPoint("TOPRIGHT", f, "TOPRIGHT", -36, -14)
    f.titleText:SetJustifyH("LEFT")

    f.subText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.subText:SetPoint("TOPLEFT", f.titleText, "BOTTOMLEFT", 0, -4)
    f.subText:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -34)
    f.subText:SetJustifyH("LEFT")

    f.metaText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.metaText:SetPoint("TOPLEFT", f.subText, "BOTTOMLEFT", 0, -3)
    f.metaText:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -50)
    f.metaText:SetJustifyH("LEFT")

    -- Reputation StatusBar
    local bar = CreateFrame("StatusBar", nil, f)
    bar:SetSize(388, 18)
    bar:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -72)
    if bar.SetStatusBarTexture then
        bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    end
    local barBg = bar:CreateTexture(nil, "BACKGROUND")
    barBg:SetAllPoints(bar)
    barBg:SetColorTexture(0.1, 0.1, 0.1, 0.8)
    bar.label = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.label:SetPoint("CENTER", bar, "CENTER", 0, 0)
    f.repBar = bar

    -- Tags line
    f.tagsText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.tagsText:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
    f.tagsText:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -6)
    f.tagsText:SetJustifyH("LEFT")

    -- Kill / Death Ledger block (shown for enemy families)
    f.ledgerText = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.ledgerText:SetPoint("TOPLEFT", f.tagsText, "BOTTOMLEFT", 0, -8)
    f.ledgerText:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -118)
    f.ledgerText:SetJustifyH("LEFT")

    -- Members & Extension Info Scroll Area
    f.bodyText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.bodyText:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -172)
    f.bodyText:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 78)
    f.bodyText:SetJustifyH("LEFT")
    f.bodyText:SetJustifyV("TOP")

    -- Extension section container (bottom above actions)
    f.extContainer = CreateFrame("Frame", nil, f)
    f.extContainer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 44)
    f.extContainer:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 44)
    f.extContainer:SetHeight(32)
    f.extText = f.extContainer:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.extText:SetAllPoints(f.extContainer)
    f.extText:SetJustifyH("LEFT")

    -- Action Buttons Footer
    f.actionBtns = {}
    local function ResetButtons()
        for i = 1, #f.actionBtns do
            f.actionBtns[i]:Hide()
        end
    end
    f.ResetButtons = ResetButtons

    f.btn1 = CreateActionButton(f, "", 92, function() end)
    f.btn1:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 14)
    f.btn2 = CreateActionButton(f, "", 92, function() end)
    f.btn2:SetPoint("LEFT", f.btn1, "RIGHT", 6, 0)
    f.btn3 = CreateActionButton(f, "", 92, function() end)
    f.btn3:SetPoint("LEFT", f.btn2, "RIGHT", 6, 0)
    f.btn4 = CreateActionButton(f, "", 92, function() end)
    f.btn4:SetPoint("LEFT", f.btn3, "RIGHT", 6, 0)
    f.actionBtns = { f.btn1, f.btn2, f.btn3, f.btn4 }

    f:Hide()
    frame = f
    return frame
end

local function BindAction(btn, label, fn)
    btn:SetText(label)
    btn:SetScript("OnClick", fn)
    btn:Show()
end

function Dossier.Refresh()
    if not currentCtx then return end
    local vm = Dossier.BuildViewModel(currentCtx)
    currentViewModel = vm
    if not vm then return end

    local f = EnsureFrame()
    if not f then return vm end

    local L = ns.L
    f.titleText:SetText(vm.title)
    local sub = vm.subtitle
    if vm.diplomacy and vm.diplomacy ~= "NEUTRAL" then
        sub = sub .. string.format(L.DOSSIER_DIPLO_FMT, vm.diplomacy)
    end
    if vm.isEnemy then
        if vm.myFeud == "SWORN_ENEMY" then
            sub = sub .. " | |cffff3333" .. L.DOSSIER_SWORN_ENEMY .. "|r"
        end
        if vm.alliedRelations and #vm.alliedRelations > 0 then
            local swornNames = {}
            for i = 1, #vm.alliedRelations do
                if vm.alliedRelations[i].isSwornEnemy then
                    swornNames[#swornNames + 1] = vm.alliedRelations[i].allyDisplayName
                end
            end
            if #swornNames > 0 then
                sub = sub .. " | " .. string.format(L.DOSSIER_ALLY_SWORN_FMT, swornNames[1])
            end
        end
    end
    f.subText:SetText(sub)

    local metaParts = { vm.fullName }
    if vm.level and vm.level > 0 then metaParts[#metaParts + 1] = "Lv " .. tostring(vm.level) end
    if vm.class then metaParts[#metaParts + 1] = vm.class end
    if vm.guild then metaParts[#metaParts + 1] = "<" .. vm.guild .. ">" end
    if vm.lastZone then metaParts[#metaParts + 1] = vm.lastZone end
    f.metaText:SetText(table.concat(metaParts, "  |  "))

    -- StatusBar
    local r, g, b = HexToRGB(vm.tier.color)
    f.repBar:SetMinMaxValues(vm.scoreMin, vm.scoreMax)
    f.repBar:SetValue(vm.score)
    if f.repBar.SetStatusBarColor then
        f.repBar:SetStatusBarColor(r, g, b, 1)
    end
    f.repBar.label:SetText(string.format(L.DOSSIER_SCORE_FMT, vm.tier.label, vm.score, vm.uniqueSources))

    -- Tags
    local tagParts = {}
    for i = 1, math.min(4, #vm.topTags) do
        local t = vm.topTags[i]
        tagParts[#tagParts + 1] = string.format("[%s (%d)]", t.id, t.count)
    end
    f.tagsText:SetText(#tagParts > 0 and string.format(L.DOSSIER_TAGS_FMT, table.concat(tagParts, " ")) or L.DOSSIER_TAGS_NONE)

    -- Ledger / Members
    if vm.isEnemy then
        f.ledgerText:SetText(string.format(
            L.DOSSIER_ENEMY_LEDGER_FMT,
            vm.weekly.killsAgainstFaction, vm.weekly.killsAgainstMyHouse, vm.monthly.killsAgainstFaction, vm.allTime.killsAgainstFaction,
            vm.weekly.deathsToFaction, vm.monthly.deathsToFaction, vm.allTime.deathsToFaction
        ))
    else
        f.ledgerText:SetText(L.DOSSIER_SAME_FACTION_HDR)
    end

    local lines = {}
    lines[#lines + 1] = vm.isEnemy and L.DOSSIER_OBSERVED_MEMBERS or L.DOSSIER_VERIFIED_MEMBERS
    if #vm.members == 0 then
        lines[#lines + 1] = L.DOSSIER_NO_MEMBERS
    else
        for i = 1, math.min(12, #vm.members) do
            local m = vm.members[i]
            lines[#lines + 1] = string.format("  - %s  %s", m.fullName, m.detail or "")
        end
    end
    f.bodyText:SetText(table.concat(lines, "\n"))

    -- Extension / Built-in Integration Dossier Sections
    local extLines = {}
    if ns.Ext and ns.Ext.GetDossierSections then
        local sections = ns.Ext.GetDossierSections()
        for i = 1, #sections do
            local sec = sections[i]
            local show = true
            if type(sec.shouldShow) == "function" then
                local ok, res = pcall(sec.shouldShow, currentCtx, vm)
                show = ok and (res and true or false)
            end
            if show then
                local ok, rendered = pcall(sec.render, f.extContainer, currentCtx, vm)
                if ok and type(rendered) == "string" and rendered ~= "" then
                    local secTitle = (sec.locKey and ns.L[sec.locKey]) or sec.title
                    extLines[#extLines + 1] = secTitle .. ": " .. rendered
                end
            end
        end
    end
    f.extText:SetText(table.concat(extLines, "\n"))

    -- Context-sensitive footer buttons
    f.ResetButtons()
    if vm.isEnemy then
        BindAction(f.btn1, L.DOSSIER_BTN_LOG_KILL, function()
            ns.Reputation.RecordPvPEvent({
                kind = "PVP_KILL_BY_ENEMY",
                source = "local",
                surname = vm.surname,
                killer = vm.fullName,
                zone = ns.Api.GetZoneText(),
            })
            Dossier.Refresh()
        end)
        BindAction(f.btn2, L.DOSSIER_BTN_LOG_GANK, function()
            ns.Reputation.RecordPvPEvent({
                kind = "PVP_KILL_BY_ENEMY",
                source = "local",
                surname = vm.surname,
                killer = vm.fullName,
                zone = ns.Api.GetZoneText(),
                tags = { "Ganker" },
            })
            Dossier.Refresh()
        end)
        BindAction(f.btn3, L.DOSSIER_BTN_TAG_KOS, function()
            ns.Reputation.TagEnemyFamily(vm.surname, "KoS")
            Dossier.Refresh()
        end)
        local myHouse = ns.House and ns.House.GetMyHouse and ns.House.GetMyHouse()
        if myHouse and ns.House.IsLeader(myHouse) then
            local isSworn = (vm.myFeud == ns.House.FEUD.SWORN_ENEMY)
            BindAction(f.btn4, isSworn and L.DOSSIER_BTN_CLEAR_FEUD or L.DOSSIER_BTN_SWORN_ENEMY, function()
                local nextSt = isSworn and ns.House.FEUD.NONE or ns.House.FEUD.SWORN_ENEMY
                local ok, res = ns.House.SetEnemyFeud(vm.surname, nextSt)
                if ok then
                    ns.Print(string.format(L.HOUSE_FEUD_SET, vm.surname, res))
                else
                    ns.Warn(string.format(L.HOUSE_ERROR, tostring(res)))
                end
                Dossier.Refresh()
            end)
        else
            BindAction(f.btn4, L.DOSSIER_BTN_TAG_PEACEFUL, function()
                ns.Reputation.TagEnemyFamily(vm.surname, "Peaceful")
                Dossier.Refresh()
            end)
        end
    else
        local tKey = vm.targetKey
        if tKey then
            BindAction(f.btn1, L.DOSSIER_BTN_RATE_POS, function()
                local ok, err = ns.Reputation.RateSameFaction(tKey, {
                    sentiment = 1,
                    tags = { "Helpful" },
                    targetCharacterFullName = vm.fullName,
                })
                if not ok then ns.Warn(string.format(L.DOSSIER_ERR_RATE, tostring(err))) end
                Dossier.Refresh()
            end)
            BindAction(f.btn2, L.DOSSIER_BTN_RATE_NEG, function()
                local ok, err = ns.Reputation.RateSameFaction(tKey, {
                    sentiment = -1,
                    tags = { "Griefer" },
                    targetCharacterFullName = vm.fullName,
                })
                if not ok then ns.Warn(string.format(L.DOSSIER_ERR_RATE, tostring(err))) end
                Dossier.Refresh()
            end)
        end
        local myHouse = ns.House.GetMyHouse()
        local isOtherHouse = vm.houseId and myHouse and vm.houseId ~= myHouse.houseId
        local canAllyChar = (not vm.houseId) and myHouse and vm.fullName
            and ns.Api.SplitFullName(vm.fullName) ~= nil
            and (not ns.House.GetMember(myHouse, vm.fullName))
        if myHouse and ns.House.IsLeader(myHouse) and (isOtherHouse or canAllyChar) then
            local nextDip = ns.House.DIPLOMACY.ALLIED
            local btnLbl = L.DOSSIER_BTN_SET_ALLIED
            if vm.diplomacy == ns.House.DIPLOMACY.ALLIED then
                nextDip = ns.House.DIPLOMACY.RIVAL
                btnLbl = L.DOSSIER_BTN_SET_RIVAL
            elseif vm.diplomacy == ns.House.DIPLOMACY.RIVAL then
                nextDip = ns.House.DIPLOMACY.NEUTRAL
                btnLbl = L.DOSSIER_BTN_CLEAR_DIPLO
            end
            BindAction(f.btn3, btnLbl, function()
                local dipTarget = vm.houseId or vm.fullName
                local ok, res = ns.House.SetDiplomacy(dipTarget, nextDip)
                if not ok then
                    ns.Warn(string.format(L.HOUSE_ERROR, tostring(res)))
                end
                Dossier.Refresh()
                if ns.LedgerFrame and ns.LedgerFrame.RefreshActiveTab then
                    ns.LedgerFrame.RefreshActiveTab()
                end
            end)
        end
        if myHouse and ns.House.CanVerify(myHouse) and ns.Api.NormalizeSurnameKey(vm.surname) == ns.Api.NormalizeSurnameKey(myHouse.surname) then
            if vm.verificationState ~= ns.House.STATE.VERIFIED then
                BindAction(f.btn4, L.DOSSIER_BTN_VERIFY, function()
                    ns.House.VerifyMember(vm.fullName, {})
                    Dossier.Refresh()
                end)
            end
        end
    end

    f:Show()
    return vm
end

function Dossier.OpenForContext(ctx)
    if not ctx or not ctx.surname then return nil end
    currentCtx = ctx
    local vm = Dossier.Refresh()
    return vm
end

function Dossier.OpenForUnit(unit)
    local ident = ns.Api.SafeUnitIdentity(unit or "target")
    if not ident or not ident.surname then return nil, "NO_VALID_PLAYER_TARGET" end
    return Dossier.OpenForContext(ident)
end

function Dossier.OpenForSurname(surname, isEnemy)
    if not surname or surname == "" then return nil end
    return Dossier.OpenForContext({
        fullName = surname .. " Family",
        surname = surname,
        surnameKey = ns.Api.NormalizeSurnameKey(surname),
        isEnemy = (isEnemy ~= false),
        isFriend = (isEnemy == false),
    })
end

function Dossier.OpenForHouse(houseId)
    local house = ns.House.GetHouse(houseId)
    if not house then return nil end
    return Dossier.OpenForContext({
        fullName = house.founderName or house.displayName,
        surname = house.surname,
        surnameKey = ns.Api.NormalizeSurnameKey(house.surname),
        houseId = house.houseId,
        isEnemy = false,
        isFriend = true,
    })
end

function Dossier.GetCurrentViewModel()
    return currentViewModel
end

function Dossier.Hide()
    if frame and frame.Hide then
        frame:Hide()
    end
end
