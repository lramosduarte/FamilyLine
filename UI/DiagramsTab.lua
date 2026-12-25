local _, ns = ...

local Diagrams = {}
ns.DiagramsTab = Diagrams

local activeMode = "tree" -- "tree" | "diplomacy"

-- Generation tier mapping (0 = top ancestors -> 3 = descendants)
local RELATION_TIER = {
    grandparent = 0,
    grandfather = 0,
    grandmother = 0,
    father = 1,
    mother = 1,
    uncle = 1,
    aunt = 1,
    founder = 2,
    spouse = 2,
    husband = 2,
    wife = 2,
    brother = 2,
    sister = 2,
    cousin = 2,
    son = 3,
    daughter = 3,
    child = 3,
    nephew = 3,
    niece = 3,
}

local function NormalizeRel(rel)
    if type(rel) ~= "string" then return "" end
    return rel:lower():match("^%s*(.-)%s*$") or ""
end

local function Clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

-- ============================================================
-- Pure Layout Engine 1: Generational Family Tree
-- ============================================================
function Diagrams.BuildFamilyTreeLayout(house, canvasW, canvasH)
    local W = canvasW or 620
    local H = canvasH or 340
    local layout = {
        mode = "tree",
        width = W,
        height = H,
        nodes = {},
        edges = {},
        emptyReason = nil,
    }

    if not house or not house.members then
        layout.emptyReason = ns.L.DIAG_EMPTY_NO_HOUSE
        return layout
    end

    local members = ns.House.GetVerifiedMembers(house.houseId)
    if #members == 0 then
        layout.emptyReason = ns.L.DIAG_EMPTY_NO_MEMBERS
        return layout
    end

    -- First pass: separate Alts linked to an existing verified member
    local byCompact = {}
    for i = 1, #members do
        local m = members[i]
        byCompact[m.compactKey] = m
    end

    local altsByMain = {} -- [mainCompactKey] = { altName1, ... }
    local primaryMembers = {}
    for i = 1, #members do
        local m = members[i]
        local relNorm = NormalizeRel(m.relation)
        local mainTarget = m.mainName or m.relatedTo
        local mainKey = mainTarget and ns.Api.CompactName(mainTarget) or nil
        if relNorm == "alt" and mainKey and byCompact[mainKey] and mainKey ~= m.compactKey then
            altsByMain[mainKey] = altsByMain[mainKey] or {}
            altsByMain[mainKey][#altsByMain[mainKey] + 1] = m.fullName
        else
            primaryMembers[#primaryMembers + 1] = m
        end
    end

    -- Group primary members into generation tiers (0..3)
    local tierBuckets = { [0] = {}, [1] = {}, [2] = {}, [3] = {} }
    for i = 1, #primaryMembers do
        local m = primaryMembers[i]
        local relNorm = NormalizeRel(m.relation)
        local tier = RELATION_TIER[relNorm]
        if tier == nil then
            tier = 2 -- default core generation
        end
        tierBuckets[tier][#tierBuckets[tier] + 1] = m
    end

    -- Collect non-empty tiers in top-to-bottom order
    local activeTiers = {}
    for t = 0, 3 do
        if #tierBuckets[t] > 0 then
            activeTiers[#activeTiers + 1] = { tier = t, list = tierBuckets[t] }
        end
    end

    local nodeW = 132
    local nodeH = 44
    local padY = 34
    local numRows = #activeTiers
    local nodeByCompact = {}

    for rowIdx = 1, numRows do
        local row = activeTiers[rowIdx]
        local list = row.list
        local y
        if numRows == 1 then
            y = H / 2
        else
            y = padY + ((rowIdx - 1) * (H - (2 * padY)) / (numRows - 1))
        end

        local count = #list
        local effectiveW = math.min(nodeW, math.floor((W - 24) / math.max(1, count)) - 8)
        effectiveW = math.max(92, effectiveW)
        local spacing = (W - 24) / count

        for colIdx = 1, count do
            local m = list[colIdx]
            local x = 12 + spacing * (colIdx - 0.5)
            local alts = altsByMain[m.compactKey] or {}
            local relLabel = m.relation or m.role
            if #alts > 0 then
                relLabel = relLabel .. string.format(ns.L.DIAG_ALT_BADGE_FMT, #alts)
            end

            local border = { 0.35, 0.72, 0.95 }
            if m.role == ns.House.ROLE.PATRIARCH then
                border = { 1.0, 0.82, 0.25 }
            elseif m.role == ns.House.ROLE.ELDER then
                border = { 0.45, 0.85, 0.55 }
            end

            local shortName = ns.Api.SplitFullName(m.fullName) or m.fullName
            local node = {
                id = m.compactKey,
                title = shortName,
                subtitle = relLabel,
                fullName = m.fullName,
                surname = house.surname,
                houseId = house.houseId,
                role = m.role,
                tier = row.tier,
                alts = alts,
                altCount = #alts,
                x = x,
                y = y,
                w = effectiveW,
                h = nodeH,
                border = border,
                kind = "MEMBER",
            }
            layout.nodes[#layout.nodes + 1] = node
            nodeByCompact[m.compactKey] = node
        end
    end

    -- Build relationship edges
    local founderNode = house.founderKey and nodeByCompact[house.founderKey] or layout.nodes[1]
    local edgeSeen = {}

    local function AddEdge(fromNode, toNode, color, thickness, label)
        if not fromNode or not toNode or fromNode.id == toNode.id then return end
        local keyA = fromNode.id .. "->" .. toNode.id
        local keyB = toNode.id .. "->" .. fromNode.id
        if edgeSeen[keyA] or edgeSeen[keyB] then return end
        edgeSeen[keyA] = true
        layout.edges[#layout.edges + 1] = {
            from = fromNode.id,
            to = toNode.id,
            fromNode = fromNode,
            toNode = toNode,
            color = color,
            thickness = thickness or 2.0,
            label = label,
        }
    end

    for i = 1, #primaryMembers do
        local m = primaryMembers[i]
        local node = nodeByCompact[m.compactKey]
        if node then
            local relNorm = NormalizeRel(m.relation)
            local targetKey = m.relatedTo and ns.Api.CompactName(m.relatedTo) or nil
            local targetNode = (targetKey and nodeByCompact[targetKey]) or nil

            if targetNode then
                local col = { 0.45, 0.78, 0.95, 0.85 }
                if relNorm == "spouse" or relNorm == "husband" or relNorm == "wife" then
                    col = { 1.0, 0.82, 0.35, 0.95 }
                elseif relNorm == "son" or relNorm == "daughter" or relNorm == "father" or relNorm == "mother" then
                    col = { 0.35, 0.9, 0.65, 0.85 }
                end
                AddEdge(targetNode, node, col, 2.2, m.relation)
            elseif founderNode and node.id ~= founderNode.id then
                AddEdge(founderNode, node, { 0.55, 0.62, 0.75, 0.55 }, 1.6, m.relation)
            end
        end
    end

    return layout
end

-- ============================================================
-- Pure Layout Engine 2: Diplomacy & Enemy Feud Graph
-- ============================================================
function Diagrams.BuildDiplomacyGraphLayout(house, canvasW, canvasH, opts)
    opts = opts or {}
    local W = canvasW or 620
    local H = canvasH or 340
    local maxAllies = opts.maxAllies or 5
    local maxEnemies = opts.maxEnemies or 6

    local layout = {
        mode = "diplomacy",
        width = W,
        height = H,
        nodes = {},
        edges = {},
        emptyReason = nil,
    }

    local cx = W / 2
    local cy = H / 2

    -- Center Hub Node (Your House, or Your Surname if no House founded yet)
    local me = ns.Api.SafeUnitIdentity("player")
    local centerTitle = (house and house.displayName) or (me and me.surname and (me.surname .. " (You)")) or ns.L.DIAG_HUB_FALLBACK
    local centerSub = (house and house.houseId) or ns.L.DIAG_HUB_NO_HOUSE
    local centerNode = {
        id = "center_hub",
        title = centerTitle,
        subtitle = centerSub,
        houseId = house and house.houseId or nil,
        surname = (house and house.surname) or (me and me.surname) or nil,
        x = cx,
        y = cy,
        w = 148,
        h = 50,
        border = { 1.0, 0.82, 0.25 },
        kind = "HUB",
    }
    layout.nodes[#layout.nodes + 1] = centerNode

    -- Left Side: Allied & Same-Faction Rival Houses
    local leftEntries = {}
    if house and house.diplomacy then
        for targetHid, status in pairs(house.diplomacy) do
            if status == ns.House.DIPLOMACY.ALLIED or status == ns.House.DIPLOMACY.RIVAL then
                local h = ns.House.GetHouse(targetHid)
                leftEntries[#leftEntries + 1] = {
                    houseId = targetHid,
                    title = (h and h.displayName) or targetHid,
                    surname = (h and h.surname) or targetHid:match("^([^#]+)"),
                    status = status,
                }
            end
        end
        table.sort(leftEntries, function(a, b)
            if a.status ~= b.status then return a.status == "ALLIED" end
            return a.title < b.title
        end)
    end

    local leftCount = math.min(#leftEntries, maxAllies)
    for i = 1, leftCount do
        local item = leftEntries[i]
        local y = (leftCount == 1) and cy or (42 + ((i - 1) * (H - 84) / (leftCount - 1)))
        local isAllied = (item.status == ns.House.DIPLOMACY.ALLIED)
        local border = isAllied and { 0.22, 0.85, 0.95 } or { 1.0, 0.55, 0.2 }
        local edgeColor = isAllied and { 0.22, 0.85, 0.95, 0.85 } or { 1.0, 0.55, 0.2, 0.85 }

        local node = {
            id = "ally:" .. item.houseId,
            title = item.title,
            subtitle = isAllied and ns.L.DIAG_SUB_ALLIED or ns.L.DIAG_SUB_RIVAL,
            houseId = item.houseId,
            surname = item.surname,
            diplomacy = item.status,
            x = 92,
            y = y,
            w = 148,
            h = 42,
            border = border,
            kind = isAllied and "ALLIED" or "RIVAL",
        }
        layout.nodes[#layout.nodes + 1] = node
        layout.edges[#layout.edges + 1] = {
            from = centerNode.id,
            to = node.id,
            fromNode = centerNode,
            toNode = node,
            color = edgeColor,
            thickness = isAllied and 2.5 or 2.2,
            label = item.status,
        }
    end

    -- Right Side: Top Hostile Enemy Families (Weekly Kills -> fallback All-Time)
    local enemyList = ns.LedgerFrame and ns.LedgerFrame.QueryEnemyFamilies("weekly", "", false, "kills") or {}
    local periodUsed = "W"
    if #enemyList == 0 or (enemyList[1] and enemyList[1].kills == 0) then
        enemyList = ns.LedgerFrame and ns.LedgerFrame.QueryEnemyFamilies("allTime", "", false, "kills") or {}
        periodUsed = "All"
    end

    local rightCount = math.min(#enemyList, maxEnemies)
    for i = 1, rightCount do
        local e = enemyList[i]
        local y = (rightCount == 1) and cy or (36 + ((i - 1) * (H - 72) / (rightCount - 1)))
        local thickness = Clamp(1.5 + (e.kills or 0) * 0.15, 1.5, 4.5)
        local wantedTag = e.isWanted and " [WANTED]" or ""
        local node = {
            id = "enemy:" .. e.surnameKey,
            title = string.format(ns.L.DOSSIER_FAMILY_FMT, e.surname) .. wantedTag,
            subtitle = string.format("%s (%d) | %s:%d", e.tier.label, e.score, periodUsed, e.kills or 0),
            surname = e.surname,
            surnameKey = e.surnameKey,
            kills = e.kills or 0,
            isWanted = e.isWanted,
            x = W - 96,
            y = y,
            w = 160,
            h = 42,
            border = e.isWanted and { 1.0, 0.2, 0.2 } or { 0.9, 0.4, 0.25 },
            kind = "ENEMY",
        }
        layout.nodes[#layout.nodes + 1] = node
        layout.edges[#layout.edges + 1] = {
            from = centerNode.id,
            to = node.id,
            fromNode = centerNode,
            toNode = node,
            color = e.isWanted and { 1.0, 0.18, 0.18, 0.92 } or { 0.92, 0.35, 0.25, 0.8 },
            thickness = thickness,
            label = "ENEMY",
        }
    end

    return layout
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

function Diagrams.SetMode(mode)
    if mode == "tree" or mode == "diplomacy" then
        activeMode = mode
    end
end

function Diagrams.GetMode()
    return activeMode
end

function Diagrams.RenderInto(panel)
    if not panel then return end
    if not panel._diagBuilt then
        panel._diagBuilt = true

        local treeBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        treeBtn:SetSize(124, 22)
        treeBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -8)
        treeBtn:SetText(ns.L.DIAG_BTN_TREE)
        treeBtn:SetScript("OnClick", function()
            activeMode = "tree"
            Diagrams.RenderInto(panel)
        end)
        panel.treeBtn = treeBtn

        local dipBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        dipBtn:SetSize(148, 22)
        dipBtn:SetPoint("LEFT", treeBtn, "RIGHT", 6, 0)
        dipBtn:SetText(ns.L.DIAG_BTN_DIPLOMACY)
        dipBtn:SetScript("OnClick", function()
            activeMode = "diplomacy"
            Diagrams.RenderInto(panel)
        end)
        panel.dipBtn = dipBtn

        local refBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        refBtn:SetSize(74, 22)
        refBtn:SetPoint("LEFT", dipBtn, "RIGHT", 6, 0)
        refBtn:SetText(ns.L.DIAG_BTN_REFRESH)
        refBtn:SetScript("OnClick", function()
            Diagrams.RenderInto(panel)
        end)
        panel.refBtn = refBtn

        panel.legendText = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        panel.legendText:SetPoint("LEFT", refBtn, "RIGHT", 10, 0)
        panel.legendText:SetPoint("RIGHT", panel, "RIGHT", -12, 0)
        panel.legendText:SetJustifyH("RIGHT")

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

    panel.treeBtn:SetText(ns.L.DIAG_BTN_TREE)
    panel.dipBtn:SetText(ns.L.DIAG_BTN_DIPLOMACY)
    if panel.refBtn then panel.refBtn:SetText(ns.L.DIAG_BTN_REFRESH) end

    if panel.treeBtn.SetEnabled then panel.treeBtn:SetEnabled(activeMode ~= "tree") end
    if panel.dipBtn.SetEnabled then panel.dipBtn:SetEnabled(activeMode ~= "diplomacy") end

    if activeMode == "tree" then
        panel.legendText:SetText(ns.L.DIAG_LEGEND_TREE)
    else
        panel.legendText:SetText(ns.L.DIAG_LEGEND_DIPLOMACY)
    end

    -- Hide pooled widgets before redrawing
    for _, c in ipairs(panel._cardPool or {}) do c:Hide() end
    for _, l in ipairs(panel._linePool or {}) do l:Hide() end

    local W = (panel.canvas.GetWidth and panel.canvas:GetWidth()) or 0
    local H = (panel.canvas.GetHeight and panel.canvas:GetHeight()) or 0
    if W < 200 then W = 620 end
    if H < 150 then H = 340 end

    local house = ns.House and ns.House.GetMyHouse() or nil
    local layout = (activeMode == "tree")
        and Diagrams.BuildFamilyTreeLayout(house, W, H)
        or Diagrams.BuildDiplomacyGraphLayout(house, W, H)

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
                GameTooltip:AddLine(n.subtitle, 0.85, 0.9, 1)
            end
            if n.alts and #n.alts > 0 then
                GameTooltip:AddLine(string.format(ns.L.DIAG_TOOLTIP_ALTS, table.concat(n.alts, ", ")), 0.65, 0.85, 0.65, true)
            end
            GameTooltip:AddLine(ns.L.DIAG_TOOLTIP_CLICK, 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
        card:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
        card:SetScript("OnClick", function()
            if n.kind == "ENEMY" and n.surname then
                ns.DossierFrame.OpenForSurname(n.surname, true)
            elseif (n.kind == "ALLIED" or n.kind == "RIVAL" or n.kind == "HUB") and n.houseId then
                ns.DossierFrame.OpenForHouse(n.houseId)
            elseif n.kind == "MEMBER" and n.fullName then
                ns.DossierFrame.OpenForContext({
                    fullName = n.fullName,
                    surname = n.surname,
                    houseId = n.houseId,
                    isEnemy = false,
                    isFriend = true,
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
