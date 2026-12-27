if not FamilyLineAPI or (FamilyLineAPI.API_VERSION or 1) < 2 then return end

local _, extNs = ...

local EXT_ID = "diagrams"
local LayoutEngine = extNs.LayoutEngine

local Diagrams = {}
extNs.DiagramsTab = Diagrams

local activeMode = "tree" -- "tree" | "diplomacy"
local activeFilter = "ALL" -- "ALL" | "ALLIES" | "ENEMIES" | "FEUDS"
local activeSearch = ""
local activePanel = nil
local isDirty = false
local callbacksRegistered = false

-- Register default enUS strings for the Visual Diagrams extension
FamilyLineAPI.RegisterExtensionStrings(EXT_ID, "enUS", {
    TAB_DIAGRAMS = "Diagrams",
    DIAG_EMPTY_NO_HOUSE = "No active House founded. Create or join a House in the House tab to visualize your Family Tree.",
    DIAG_EMPTY_NO_MEMBERS = "No verified members in this House yet.",
    DIAG_ALT_BADGE_FMT = " (+%d Alt)",
    DIAG_HUB_FALLBACK = "Your Family",
    DIAG_HUB_NO_HOUSE = "No House",
    DIAG_SUB_ALLIED = "Allied House",
    DIAG_SUB_RIVAL = "Rival House",
    DIAG_SUB_NEUTRAL = "Neutral House",
    DIAG_SUB_UNVERIFIED_FMT = "%s (Unverified: %d)",
    DIAG_TIP_CONTACTS = "Contacts: %s",
    DIAG_BTN_TREE = "Family Tree",
    DIAG_BTN_DIPLOMACY = "Diplomacy & Feuds",
    DIAG_BTN_REFRESH = "Refresh",
    DIAG_FILTER_ALL = "All",
    DIAG_FILTER_ALLIES = "Allies",
    DIAG_FILTER_ENEMIES = "Enemies",
    DIAG_FILTER_FEUDS = "Feuds",
    DIAG_SEARCH_LBL = "Search:",
    DIAG_BTN_MARK_SWORN = "Sworn Enemy",
    DIAG_BTN_CLEAR_FEUD = "Clear Feud",
    DIAG_TIP_MY_SWORN = "Sworn Enemy of your House",
    DIAG_TIP_ALLY_SWORN = "Sworn Enemy of Allied: %s",
    DIAG_TIP_ALLY_KILLS = "Killed %d member(s) of Allied: %s",
    DIAG_ALLY_FEUD_COUNT = "Sworn Enemy of %d Ally(s)",
    DIAG_NO_DIRECT_RECORD = "No direct PvP record yet",
    DIAG_BRIDGE_SWORN = "SWORN ENEMY",
    DIAG_BRIDGE_KILLS = "Attacked (%d kills)",
    DIAG_BRIDGE_RIVAL = "RIVAL",
    DIAG_BRIDGE_ALLIED = "ALLIED",
    DIAG_LEGEND_TREE = "Gold: Patriarch | Green: Elder | Blue: Member | Click card for Dossier",
    DIAG_LEGEND_DIPLOMACY = "Left: Allied & Rival Houses | Right: Enemy Families (line width = kills)",
    DIAG_TOOLTIP_ALTS = "Alts: %s",
    DIAG_TOOLTIP_CLICK = "Click to open Dossier",
})

local function Str(key, fallback)
    return FamilyLineAPI.GetString(key, fallback)
end

local function NormalizeMode(mode)
    if type(mode) ~= "string" then return nil end
    local m = mode:lower()
    if m == "tree" or m == "diplomacy" then
        return m
    end
    return nil
end

Diagrams.BuildFamilyTreeLayout = LayoutEngine.BuildFamilyTreeLayout
Diagrams.BuildDiplomacyGraphLayout = LayoutEngine.BuildDiplomacyGraphLayout
Diagrams.BuildFocusedRelationshipLayout = LayoutEngine.BuildFocusedRelationshipLayout

function Diagrams.SetFilter(filter)
    local f = type(filter) == "string" and filter:upper() or nil
    if f ~= "ALL" and f ~= "ALLIES" and f ~= "ENEMIES" and f ~= "FEUDS" then return end
    activeFilter = f
    local db = FamilyLineAPI.GetExtensionCharDB(EXT_ID)
    if db then
        db.lastFilter = f
    end
end

function Diagrams.GetFilter()
    local db = FamilyLineAPI.GetExtensionCharDB(EXT_ID)
    if db and db.lastFilter then
        local f = type(db.lastFilter) == "string" and db.lastFilter:upper() or nil
        if f == "ALL" or f == "ALLIES" or f == "ENEMIES" or f == "FEUDS" then
            activeFilter = f
        end
    end
    return activeFilter
end

function Diagrams.SetSearch(query)
    activeSearch = (type(query) == "string" and query:match("^%s*(.-)%s*$")) or ""
end

function Diagrams.GetSearch()
    return activeSearch
end

function Diagrams.SetMode(mode)
    local m = NormalizeMode(mode)
    if not m then return end
    activeMode = m
    local db = FamilyLineAPI.GetExtensionCharDB(EXT_ID)
    if db then
        db.lastMode = m
    end
end

function Diagrams.GetMode()
    local db = FamilyLineAPI.GetExtensionCharDB(EXT_ID)
    if db and db.lastMode then
        local m = NormalizeMode(db.lastMode)
        if m then
            activeMode = m
        end
    end
    return activeMode
end

-- ============================================================
-- WoW Canvas Renderer (Pooled Clickable Cards + CreateLine())
-- ============================================================
local function AcquireCard(panel, idx)
    panel._cardPool = panel._cardPool or {}
    local card = panel._cardPool[idx]
    if card then return card end

    local ok, btn = pcall(CreateFrame, "Button", nil, panel.canvas, "BackdropTemplate")
    if not ok or not btn then
        btn = CreateFrame("Button", nil, panel.canvas)
    end
    if btn.SetBackdrop then
        btn:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = false, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        if btn.SetBackdropColor then
            btn:SetBackdropColor(0.08, 0.1, 0.14, 0.96)
        end
    end
    btn:SetFrameLevel((panel.canvas:GetFrameLevel() or 1) + 3)

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(btn)
    hl:SetColorTexture(1, 1, 1, 0.12)

    btn.titleFs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    btn.titleFs:SetPoint("TOPLEFT", btn, "TOPLEFT", 6, -6)
    btn.titleFs:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -6, -6)
    btn.titleFs:SetJustifyH("CENTER")

    btn.subFs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    btn.subFs:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 6, 6)
    btn.subFs:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -6, 6)
    btn.subFs:SetJustifyH("CENTER")

    panel._cardPool[idx] = btn
    return btn
end

local function AcquireLine(panel, idx)
    panel._linePool = panel._linePool or {}
    local line = panel._linePool[idx]
    if line then return line end
    if panel.canvas and panel.canvas.CreateLine then
        line = panel.canvas:CreateLine(nil, "ARTWORK")
        panel._linePool[idx] = line
        return line
    end
    return nil
end

function Diagrams.RenderInto(panel)
    if not panel then return nil end
    activePanel = panel

    local mode = Diagrams.GetMode()

    if not panel._diagBuilt then
        panel._diagBuilt = true

        local treeBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        treeBtn:SetSize(124, 22)
        treeBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -8)
        treeBtn:SetText(Str("DIAG_BTN_TREE", "Family Tree"))
        treeBtn:SetScript("OnClick", function()
            Diagrams.SetMode("tree")
            Diagrams.RenderInto(panel)
        end)
        panel.treeBtn = treeBtn

        local dipBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        dipBtn:SetSize(148, 22)
        dipBtn:SetPoint("LEFT", treeBtn, "RIGHT", 6, 0)
        dipBtn:SetText(Str("DIAG_BTN_DIPLOMACY", "Diplomacy & Feuds"))
        dipBtn:SetScript("OnClick", function()
            Diagrams.SetMode("diplomacy")
            Diagrams.RenderInto(panel)
        end)
        panel.dipBtn = dipBtn

        local refBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        refBtn:SetSize(74, 22)
        refBtn:SetPoint("LEFT", dipBtn, "RIGHT", 6, 0)
        refBtn:SetText(Str("DIAG_BTN_REFRESH", "Refresh"))
        refBtn:SetScript("OnClick", function()
            Diagrams.RenderInto(panel)
        end)
        panel.refBtn = refBtn

        panel.legendText = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        panel.legendText:SetPoint("LEFT", refBtn, "RIGHT", 10, 0)
        panel.legendText:SetPoint("RIGHT", panel, "RIGHT", -12, 0)
        panel.legendText:SetJustifyH("RIGHT")

        -- Diplomacy sub-toolbar (Filters + Live 2-Hop Spotlight Search + Quick Mark Action)
        local dipBar = CreateFrame("Frame", nil, panel)
        dipBar:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -34)
        dipBar:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -12, -34)
        dipBar:SetHeight(24)
        panel.dipBar = dipBar

        local filterDefs = {
            { id = "ALL",     key = "DIAG_FILTER_ALL",     fb = "All",     w = 46 },
            { id = "ALLIES",  key = "DIAG_FILTER_ALLIES",  fb = "Allies",  w = 56 },
            { id = "ENEMIES", key = "DIAG_FILTER_ENEMIES", fb = "Enemies", w = 64 },
            { id = "FEUDS",   key = "DIAG_FILTER_FEUDS",   fb = "Feuds",   w = 54 },
        }
        panel.filterBtns = {}
        local fx = 0
        for i = 1, #filterDefs do
            local fd = filterDefs[i]
            local fb = CreateFrame("Button", nil, dipBar, "UIPanelButtonTemplate")
            fb:SetSize(fd.w, 20)
            fb:SetPoint("LEFT", dipBar, "LEFT", fx, 0)
            fb:SetText(Str(fd.key, fd.fb))
            fb:SetScript("OnClick", function()
                Diagrams.SetFilter(fd.id)
                Diagrams.SetSearch("")
                if panel.searchBox and panel.searchBox.SetText then panel.searchBox:SetText("") end
                Diagrams.RenderInto(panel)
            end)
            panel.filterBtns[fd.id] = { btn = fb, def = fd }
            fx = fx + fd.w + 4
        end

        local sLbl = dipBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        sLbl:SetPoint("LEFT", dipBar, "LEFT", fx + 6, 0)
        sLbl:SetText(Str("DIAG_SEARCH_LBL", "Search:"))
        panel.searchLbl = sLbl

        local sBox = CreateFrame("EditBox", nil, dipBar, "InputBoxTemplate")
        sBox:SetSize(134, 20)
        sBox:SetPoint("LEFT", sLbl, "RIGHT", 8, 0)
        sBox:SetAutoFocus(false)
        if sBox.SetFontObject then sBox:SetFontObject("ChatFontNormal") end
        if sBox.SetTextColor then sBox:SetTextColor(1, 1, 1, 1) end
        sBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        sBox:SetScript("OnTextChanged", function(self)
            Diagrams.SetSearch(self:GetText() or "")
            Diagrams.RenderInto(panel)
        end)
        panel.searchBox = sBox

        local clearBtn = CreateFrame("Button", nil, dipBar, "UIPanelButtonTemplate")
        clearBtn:SetSize(22, 20)
        clearBtn:SetPoint("LEFT", sBox, "RIGHT", 4, 0)
        clearBtn:SetText("X")
        clearBtn:SetScript("OnClick", function()
            Diagrams.SetSearch("")
            if sBox.SetText then sBox:SetText("") end
            Diagrams.RenderInto(panel)
        end)
        panel.clearSearchBtn = clearBtn

        local quickActBtn = CreateFrame("Button", nil, dipBar, "UIPanelButtonTemplate")
        quickActBtn:SetSize(112, 20)
        quickActBtn:SetPoint("RIGHT", dipBar, "RIGHT", 0, 0)
        quickActBtn:Hide()
        panel.quickActBtn = quickActBtn

        local okC, canvas = pcall(CreateFrame, "Frame", nil, panel, "BackdropTemplate")
        if not okC or not canvas then
            canvas = CreateFrame("Frame", nil, panel)
        end
        canvas:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -36)
        canvas:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -12, 10)
        if canvas.SetBackdrop then
            canvas:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8x8",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = false, edgeSize = 10,
                insets = { left = 2, right = 2, top = 2, bottom = 2 },
            })
            if canvas.SetBackdropColor then
                canvas:SetBackdropColor(0.03, 0.04, 0.06, 0.9)
            end
            if canvas.SetBackdropBorderColor then
                canvas:SetBackdropBorderColor(0.3, 0.35, 0.45, 0.8)
            end
        end
        panel.canvas = canvas

        panel.emptyText = canvas:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        panel.emptyText:SetPoint("CENTER", canvas, "CENTER", 0, 0)
        panel.emptyText:SetWidth(480)
        panel.emptyText:SetJustifyH("CENTER")
        panel.emptyText:Hide()
    end

    panel.treeBtn:SetText(Str("DIAG_BTN_TREE", "Family Tree"))
    panel.dipBtn:SetText(Str("DIAG_BTN_DIPLOMACY", "Diplomacy & Feuds"))
    if panel.refBtn then panel.refBtn:SetText(Str("DIAG_BTN_REFRESH", "Refresh")) end

    if panel.treeBtn.SetEnabled then panel.treeBtn:SetEnabled(mode ~= "tree") end
    if panel.dipBtn.SetEnabled then panel.dipBtn:SetEnabled(mode ~= "diplomacy") end

    if mode == "tree" then
        panel.legendText:SetText(Str("DIAG_LEGEND_TREE", "Gold: Patriarch | Green: Elder | Blue: Member | Click card for Dossier"))
        if panel.dipBar then panel.dipBar:Hide() end
        if panel.canvas and panel.canvas.ClearAllPoints then
            panel.canvas:ClearAllPoints()
            panel.canvas:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -36)
            panel.canvas:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -12, 10)
        end
    else
        panel.legendText:SetText(Str("DIAG_LEGEND_DIPLOMACY", "Left: Allied & Rival Houses | Right: Enemy Families (line width = kills)"))
        if panel.dipBar then panel.dipBar:Show() end
        local curFilter = Diagrams.GetFilter()
        for fId, entry in pairs(panel.filterBtns or {}) do
            entry.btn:SetText(Str(entry.def.key, entry.def.fb))
            if entry.btn.SetEnabled then
                entry.btn:SetEnabled(activeSearch ~= "" or curFilter ~= fId)
            end
        end
        if panel.searchLbl then panel.searchLbl:SetText(Str("DIAG_SEARCH_LBL", "Search:")) end
        if panel.canvas and panel.canvas.ClearAllPoints then
            panel.canvas:ClearAllPoints()
            panel.canvas:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -62)
            panel.canvas:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -12, 10)
        end
    end

    -- Hide pooled widgets before redrawing
    for _, c in ipairs(panel._cardPool or {}) do c:Hide() end
    for _, l in ipairs(panel._linePool or {}) do l:Hide() end

    local W = (panel.canvas.GetWidth and panel.canvas:GetWidth()) or 0
    local H = (panel.canvas.GetHeight and panel.canvas:GetHeight()) or 0
    if W < 200 then W = 620 end
    if H < 150 then H = (mode == "diplomacy") and 314 or 340 end

    local house = FamilyLineAPI.GetMyHouse()
    local layout
    if mode == "tree" then
        layout = Diagrams.BuildFamilyTreeLayout(house, W, H)
    elseif activeSearch ~= "" then
        layout = Diagrams.BuildFocusedRelationshipLayout(house, activeSearch, W, H)
    else
        layout = Diagrams.BuildDiplomacyGraphLayout(house, W, H, { filter = Diagrams.GetFilter() })
    end

    -- Configure leader Quick Action button when focused on a searched target
    if panel.quickActBtn then
        local ft = layout and layout.focusTarget
        local isLeader = house and FamilyLineAPI.IsHouseLeader and FamilyLineAPI.IsHouseLeader(house.houseId)
        if mode == "diplomacy" and ft and isLeader then
            if ft.kind == "ENEMY" and FamilyLineAPI.SetEnemyFeud then
                local nextSt = ft.isSwornEnemy and "NONE" or "SWORN_ENEMY"
                panel.quickActBtn:SetText(ft.isSwornEnemy
                    and Str("DIAG_BTN_CLEAR_FEUD", "Clear Feud")
                    or Str("DIAG_BTN_MARK_SWORN", "Sworn Enemy"))
                panel.quickActBtn:SetScript("OnClick", function()
                    FamilyLineAPI.SetEnemyFeud(ft.surname, nextSt)
                    Diagrams.RenderInto(panel)
                end)
                panel.quickActBtn:Show()
            elseif ft.kind == "HOUSE" and FamilyLineAPI.SetHouseDiplomacy then
                local nextDip = (ft.myDiplomacy == "ALLIED") and "RIVAL"
                    or ((ft.myDiplomacy == "RIVAL") and "NEUTRAL" or "ALLIED")
                panel.quickActBtn:SetText("Set " .. nextDip)
                panel.quickActBtn:SetScript("OnClick", function()
                    FamilyLineAPI.SetHouseDiplomacy(ft.houseId, nextDip)
                    Diagrams.RenderInto(panel)
                end)
                panel.quickActBtn:Show()
            else
                panel.quickActBtn:Hide()
            end
        else
            panel.quickActBtn:Hide()
        end
    end

    isDirty = false

    if layout.emptyReason then
        panel.emptyText:SetText(layout.emptyReason)
        panel.emptyText:Show()
        return layout
    end
    panel.emptyText:Hide()

    -- Draw cards
    local cardById = {}
    for i = 1, #layout.nodes do
        local n = layout.nodes[i]
        local card = AcquireCard(panel, i)
        card:SetSize(n.w, n.h)
        card:ClearAllPoints()
        card:SetPoint("CENTER", panel.canvas, "TOPLEFT", n.x, -n.y)
        if card.SetBackdropBorderColor and n.border then
            card:SetBackdropBorderColor(n.border[1], n.border[2], n.border[3], 0.95)
        end
        card.titleFs:SetText(n.title)
        card.subFs:SetText(n.subtitle or "")
        card:SetScript("OnEnter", function(self)
            if not GameTooltip then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:ClearLines()
            GameTooltip:AddLine(n.fullName or n.title, 1, 0.82, 0)
            if n.subtitle and n.subtitle ~= "" then
                local sub = n.subtitle
                if n.relatedTo and n.relatedTo ~= "" then
                    sub = sub .. " (" .. n.relatedTo .. ")"
                end
                GameTooltip:AddLine(sub, 0.85, 0.9, 1)
            end
            if n.extraTooltipLines and #n.extraTooltipLines > 0 then
                for j = 1, #n.extraTooltipLines do
                    GameTooltip:AddLine(n.extraTooltipLines[j], 1.0, 0.45, 0.35, true)
                end
            end
            if n.alts and #n.alts > 0 then
                GameTooltip:AddLine(string.format(Str("DIAG_TOOLTIP_ALTS", "Alts: %s"), table.concat(n.alts, ", ")), 0.65, 0.85, 0.65, true)
            end
            GameTooltip:AddLine(Str("DIAG_TOOLTIP_CLICK", "Click to open Dossier"), 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
        card:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
        card:SetScript("OnClick", function()
            if n.kind == "ENEMY" and n.surname then
                FamilyLineAPI.OpenDossierForSurname(n.surname, true)
            elseif (n.kind == "ALLIED" or n.kind == "RIVAL" or n.kind == "NEUTRAL" or n.kind == "HUB") and n.houseId then
                FamilyLineAPI.OpenDossierForHouse(n.houseId)
            elseif (n.kind == "ALLIED" or n.kind == "RIVAL" or n.kind == "NEUTRAL") and n.surname then
                FamilyLineAPI.OpenDossierForPlayer((n.contacts and n.contacts[1]) or n.title, {
                    surname = n.surname,
                    isEnemy = false,
                })
            elseif n.kind == "HUB" and n.surname then
                FamilyLineAPI.OpenDossierForSurname(n.surname, false)
            elseif n.kind == "MEMBER" and n.fullName then
                FamilyLineAPI.OpenDossierForPlayer(n.fullName, {
                    surname = n.surname,
                    houseId = n.houseId,
                    isEnemy = false,
                })
            end
        end)
        card:Show()
        cardById[n.id] = card
    end

    -- Draw native CreateLine() edges connecting cards
    for i = 1, #layout.edges do
        local e = layout.edges[i]
        local fromCard = cardById[e.from]
        local toCard = cardById[e.to]
        local line = AcquireLine(panel, i)
        if line and fromCard and toCard then
            line:SetThickness(e.thickness or 2.0)
            if e.color then
                line:SetColorTexture(e.color[1], e.color[2], e.color[3], e.color[4] or 0.85)
            end
            line:SetStartPoint("CENTER", fromCard, "CENTER")
            line:SetEndPoint("CENTER", toCard, "CENTER")
            line:Show()
        end
    end

    return layout
end

-- ============================================================
-- Extension Lifecycle, Callbacks & Main Tab Registration
-- ============================================================
local WATCHED_EVENTS = {
    "HOUSE_UPDATED",
    "DIPLOMACY_UPDATED",
    "FEUD_UPDATED",
    "REPUTATION_UPDATED",
    "LOCALE_CHANGED",
}

local function OnWatchedEvent()
    isDirty = true
    if activePanel and activePanel.IsShown and activePanel:IsShown() then
        Diagrams.RenderInto(activePanel)
    end
end

local function RegisterCallbacks()
    if callbacksRegistered or not FamilyLineAPI.RegisterCallback then return end
    callbacksRegistered = true
    for i = 1, #WATCHED_EVENTS do
        FamilyLineAPI.RegisterCallback(WATCHED_EVENTS[i], OnWatchedEvent)
    end
end

local function UnregisterCallbacks()
    if not callbacksRegistered or not FamilyLineAPI.UnregisterCallback then return end
    callbacksRegistered = false
    for i = 1, #WATCHED_EVENTS do
        FamilyLineAPI.UnregisterCallback(WATCHED_EVENTS[i], OnWatchedEvent)
    end
end

FamilyLineAPI.RegisterExtension(EXT_ID, {
    name = "Visual Diagrams",
    version = FamilyLineAPI.CORE_VERSION or "0.4.0",
    description = "Interactive Family Tree and Diplomacy & Feud Map",
    category = "ui",
    defaultEnabled = true,
    onEnable = function()
        Diagrams.GetMode()
        isDirty = true
        RegisterCallbacks()
        if activePanel and activePanel.IsShown and activePanel:IsShown() then
            Diagrams.RenderInto(activePanel)
        end
    end,
    onDisable = function()
        UnregisterCallbacks()
        isDirty = false
        if activePanel and activePanel.Hide then
            activePanel:Hide()
        end
    end,
})

FamilyLineAPI.RegisterMainTab({
    id = "diagrams",
    extId = EXT_ID,
    locKey = "TAB_DIAGRAMS",
    label = "Diagrams",
    order = 40,
    width = 86,
    createFrame = function(panel)
        activePanel = panel
        Diagrams.RenderInto(panel)
    end,
    onShow = function(panel)
        activePanel = panel
        Diagrams.RenderInto(panel)
    end,
})
