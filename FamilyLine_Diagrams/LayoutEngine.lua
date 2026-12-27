if not FamilyLineAPI or (FamilyLineAPI.API_VERSION or 1) < 2 then return end

local _, extNs = ...

local LayoutEngine = {}
extNs.LayoutEngine = LayoutEngine

-- Generation tier mapping (0 = top ancestors -> 3 = descendants)
local RELATION_TIER = {
    -- English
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
    partner = 2,
    brother = 2,
    sister = 2,
    cousin = 2,
    son = 3,
    daughter = 3,
    child = 3,
    nephew = 3,
    niece = 3,
    -- Portuguese synonyms
    avo = 0,
    ["avô"] = 0,
    ["avó"] = 0,
    pai = 1,
    mae = 1,
    ["mãe"] = 1,
    tio = 1,
    tia = 1,
    fundador = 2,
    fundadora = 2,
    esposa = 2,
    esposo = 2,
    marido = 2,
    conjuge = 2,
    ["cônjuge"] = 2,
    irmao = 2,
    ["irmão"] = 2,
    irma = 2,
    ["irmã"] = 2,
    primo = 2,
    prima = 2,
    filho = 3,
    filha = 3,
    sobrinho = 3,
    sobrinha = 3,
}

local SPOUSE_RELATIONS = {
    spouse = true,
    husband = true,
    wife = true,
    partner = true,
    esposa = true,
    esposo = true,
    marido = true,
    conjuge = true,
    ["cônjuge"] = true,
}

local PARENT_CHILD_RELATIONS = {
    son = true,
    daughter = true,
    child = true,
    father = true,
    mother = true,
    filho = true,
    filha = true,
    pai = true,
    mae = true,
    ["mãe"] = true,
}

local function IsSpouseRelation(relNorm)
    return SPOUSE_RELATIONS[relNorm] == true
end

local function NormalizeRel(rel)
    if type(rel) ~= "string" then return "" end
    return rel:lower():match("^%s*(.-)%s*$") or ""
end

local function Clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function Str(key, fallback)
    if FamilyLineAPI and FamilyLineAPI.GetString then
        return FamilyLineAPI.GetString(key, fallback)
    end
    return fallback
end

-- ============================================================
-- Pure Layout Engine 1: Generational Family Tree
-- ============================================================
function LayoutEngine.BuildFamilyTreeLayout(house, canvasW, canvasH)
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
        layout.emptyReason = Str(
            "DIAG_EMPTY_NO_HOUSE",
            "No active House founded. Create or join a House in the House tab to visualize your Family Tree."
        )
        return layout
    end

    local members = FamilyLineAPI.GetVerifiedHouseMembers(house.houseId) or {}
    if #members == 0 then
        layout.emptyReason = Str("DIAG_EMPTY_NO_MEMBERS", "No verified members in this House yet.")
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
        local mainKey = mainTarget and FamilyLineAPI.CompactName(mainTarget) or nil
        if relNorm == "alt" and mainKey and byCompact[mainKey] and mainKey ~= m.compactKey then
            altsByMain[mainKey] = altsByMain[mainKey] or {}
            altsByMain[mainKey][#altsByMain[mainKey] + 1] = m.fullName
        else
            primaryMembers[#primaryMembers + 1] = m
        end
    end

    -- Identify Founder key (prefer house.founderKey, else explicit Founder relation, else first Patriarch/member)
    local founderKey = (house.founderKey and byCompact[house.founderKey]) and house.founderKey or nil
    if not founderKey then
        for i = 1, #primaryMembers do
            if NormalizeRel(primaryMembers[i].relation) == "founder" then
                founderKey = primaryMembers[i].compactKey
                break
            end
        end
    end
    if not founderKey and primaryMembers[1] then
        founderKey = primaryMembers[1].compactKey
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

    -- Build ordered visual rows:
    -- Inside tier 2, pair the Founder with their Spouse(s) cleanly on the primary row,
    -- and place remaining same-generation peers/co-Patriarchs on a separate sub-row below
    -- so edges fan out cleanly instead of piercing horizontally through other cards.
    local MAX_PER_ROW = 5
    local function AppendWrappedRows(activeRows, tierNum, list)
        if #list == 0 then return end
        local idx = 1
        while idx <= #list do
            local chunk = {}
            local stopIdx = math.min(#list, idx + MAX_PER_ROW - 1)
            for j = idx, stopIdx do
                chunk[#chunk + 1] = list[j]
            end
            activeRows[#activeRows + 1] = { tier = tierNum, list = chunk }
            idx = stopIdx + 1
        end
    end

    local activeRows = {}
    for t = 0, 3 do
        local bucket = tierBuckets[t]
        if #bucket > 0 then
            if t == 2 and founderKey then
                local coupleRow = {}
                local peerRow = {}
                local founderRec = nil
                local founderSpouses = {}

                for i = 1, #bucket do
                    local m = bucket[i]
                    local relNorm = NormalizeRel(m.relation)
                    local relToKey = m.relatedTo and FamilyLineAPI.CompactName(m.relatedTo) or nil
                    if m.compactKey == founderKey then
                        founderRec = m
                    elseif IsSpouseRelation(relNorm) and (relToKey == nil or relToKey == founderKey) then
                        founderSpouses[#founderSpouses + 1] = m
                    else
                        peerRow[#peerRow + 1] = m
                    end
                end

                if founderRec then
                    coupleRow[#coupleRow + 1] = founderRec
                end
                for i = 1, #founderSpouses do
                    coupleRow[#coupleRow + 1] = founderSpouses[i]
                end

                -- Reorder peerRow so any spouse pairs among peers also sit side-by-side
                local orderedPeers = {}
                local usedPeer = {}
                for i = 1, #peerRow do
                    local m = peerRow[i]
                    if not usedPeer[m.compactKey] then
                        usedPeer[m.compactKey] = true
                        orderedPeers[#orderedPeers + 1] = m
                        -- Immediately pull any spouse pointing to m
                        for j = 1, #peerRow do
                            local cand = peerRow[j]
                            if not usedPeer[cand.compactKey] and IsSpouseRelation(NormalizeRel(cand.relation)) then
                                local ck = cand.relatedTo and FamilyLineAPI.CompactName(cand.relatedTo) or nil
                                if ck == m.compactKey then
                                    usedPeer[cand.compactKey] = true
                                    orderedPeers[#orderedPeers + 1] = cand
                                end
                            end
                        end
                    end
                end

                AppendWrappedRows(activeRows, 2, coupleRow)
                AppendWrappedRows(activeRows, 2, orderedPeers)
            else
                AppendWrappedRows(activeRows, t, bucket)
            end
        end
    end

    local nodeW = 132
    local nodeH = 44
    local padY = 34
    local numRows = #activeRows
    local nodeByCompact = {}
    local altBadgeFmt = Str("DIAG_ALT_BADGE_FMT", " (+%d Alt)")

    for rowIdx = 1, numRows do
        local row = activeRows[rowIdx]
        local list = row.list
        local y
        if numRows == 1 then
            y = H / 2
        elseif numRows == 2 then
            y = (rowIdx == 1) and (H * 0.30) or (H * 0.70)
        else
            y = padY + ((rowIdx - 1) * (H - (2 * padY)) / (numRows - 1))
        end

        local count = #list
        local effectiveW = math.min(nodeW, math.floor((W - 24) / math.max(1, count)) - 10)
        effectiveW = math.max(92, effectiveW)

        -- Keep small rows (1-2 cards, e.g. Founder + Wife) comfortably grouped near center
        local maxSpan = math.min(W - 24, count * (effectiveW + 48))
        local startX = (W - maxSpan) / 2
        local spacing = maxSpan / count

        for colIdx = 1, count do
            local m = list[colIdx]
            local x = startX + spacing * (colIdx - 0.5)
            local alts = altsByMain[m.compactKey] or {}
            local relLabel = m.relation or m.role or ""
            if #alts > 0 then
                relLabel = relLabel .. string.format(altBadgeFmt, #alts)
            end

            local border = { 0.35, 0.72, 0.95 }
            if m.role == "PATRIARCH" then
                border = { 1.0, 0.82, 0.25 }
            elseif m.role == "ELDER" then
                border = { 0.45, 0.85, 0.55 }
            end

            local shortName = FamilyLineAPI.SplitFullName(m.fullName) or m.fullName
            local node = {
                id = m.compactKey,
                title = shortName,
                subtitle = relLabel,
                fullName = m.fullName,
                surname = house.surname,
                houseId = house.houseId,
                role = m.role,
                relation = m.relation,
                relatedTo = m.relatedTo,
                tier = row.tier,
                rowIdx = rowIdx,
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
    local founderNode = (founderKey and nodeByCompact[founderKey]) or layout.nodes[1]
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
            local targetKey = m.relatedTo and FamilyLineAPI.CompactName(m.relatedTo) or nil
            local targetNode = (targetKey and nodeByCompact[targetKey]) or nil

            if targetNode then
                local col = { 0.45, 0.78, 0.95, 0.85 }
                local thick = 2.2
                if IsSpouseRelation(relNorm) then
                    col = { 1.0, 0.82, 0.35, 0.95 }
                    thick = 2.6
                elseif PARENT_CHILD_RELATIONS[relNorm] then
                    col = { 0.35, 0.9, 0.65, 0.85 }
                end
                AddEdge(targetNode, node, col, thick, m.relation)
            elseif founderNode and node.id ~= founderNode.id then
                local col = IsSpouseRelation(relNorm)
                    and { 1.0, 0.82, 0.35, 0.95 }
                    or { 0.55, 0.62, 0.75, 0.55 }
                local thick = IsSpouseRelation(relNorm) and 2.6 or 1.6
                AddEdge(founderNode, node, col, thick, m.relation)
            end
        end
    end

    return layout
end

-- ============================================================
-- Pure Layout Engine 2: Diplomacy & Enemy Feud Graph
-- ============================================================
function LayoutEngine.BuildDiplomacyGraphLayout(house, canvasW, canvasH, opts)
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
    local me = FamilyLineAPI.GetPlayerIdentity and FamilyLineAPI.GetPlayerIdentity() or nil
    local centerTitle = (house and house.displayName)
        or (me and me.surname and (me.surname .. " (You)"))
        or Str("DIAG_HUB_FALLBACK", "Your Family")
    local centerSub = (house and house.houseId) or Str("DIAG_HUB_NO_HOUSE", "No House")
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
    local allHouses = (FamilyLineAPI.GetAllHouses and FamilyLineAPI.GetAllHouses()) or {}
    local myHouse = (FamilyLineAPI.GetMyHouse and FamilyLineAPI.GetMyHouse()) or nil
    local leftEntries = {}
    local seenHouses = {}

    if house and house.diplomacy then
        for targetHid, status in pairs(house.diplomacy) do
            if status == "ALLIED" or status == "RIVAL" then
                local h = allHouses[targetHid] or (FamilyLineAPI.GetHouse and FamilyLineAPI.GetHouse(targetHid))
                seenHouses[targetHid] = true
                leftEntries[#leftEntries + 1] = {
                    houseId = targetHid,
                    title = (h and h.displayName) or targetHid,
                    surname = (h and h.surname) or targetHid:match("^([^#]+)"),
                    status = status,
                }
            end
        end
    end

    if myHouse and house and house.houseId == myHouse.houseId and FamilyLineAPI.GetHouseDiplomacy then
        for hid, h in pairs(allHouses) do
            if hid ~= house.houseId and not seenHouses[hid] then
                local status = FamilyLineAPI.GetHouseDiplomacy(hid)
                if status == "ALLIED" or status == "RIVAL" then
                    seenHouses[hid] = true
                    leftEntries[#leftEntries + 1] = {
                        houseId = hid,
                        title = (h and h.displayName) or hid,
                        surname = (h and h.surname) or hid:match("^([^#]+)"),
                        status = status,
                    }
                end
            end
        end
    end

    table.sort(leftEntries, function(a, b)
        if a.status ~= b.status then return a.status == "ALLIED" end
        return a.title < b.title
    end)

    local subAllied = Str("DIAG_SUB_ALLIED", "Allied House")
    local subRival = Str("DIAG_SUB_RIVAL", "Rival House")

    local leftCount = math.min(#leftEntries, maxAllies)
    for i = 1, leftCount do
        local item = leftEntries[i]
        local y = (leftCount == 1) and cy or (42 + ((i - 1) * (H - 84) / (leftCount - 1)))
        local isAllied = (item.status == "ALLIED")
        local border = isAllied and { 0.22, 0.85, 0.95 } or { 1.0, 0.55, 0.2 }
        local edgeColor = isAllied and { 0.22, 0.85, 0.95, 0.85 } or { 1.0, 0.55, 0.2, 0.85 }

        local node = {
            id = "ally:" .. item.houseId,
            title = item.title,
            subtitle = isAllied and subAllied or subRival,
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
    local enemyList = (FamilyLineAPI.ListEnemyFamilies and FamilyLineAPI.ListEnemyFamilies("weekly", "", nil, "kills")) or {}
    local periodUsed = "W"
    if #enemyList == 0 or (enemyList[1] and (enemyList[1].kills or 0) == 0) then
        enemyList = (FamilyLineAPI.ListEnemyFamilies and FamilyLineAPI.ListEnemyFamilies("allTime", "", nil, "kills")) or {}
        periodUsed = "All"
    end

    local familyFmt = Str("DOSSIER_FAMILY_FMT", "Family %s")

    local rightCount = math.min(#enemyList, maxEnemies)
    for i = 1, rightCount do
        local e = enemyList[i]
        local y = (rightCount == 1) and cy or (36 + ((i - 1) * (H - 72) / (rightCount - 1)))
        local kills = e.kills or 0
        local thickness = Clamp(1.5 + kills * 0.15, 1.5, 4.5)
        local ledger = ((not e.tier or e.score == nil) and FamilyLineAPI.GetEnemyLedger and e.surname)
            and FamilyLineAPI.GetEnemyLedger(e.surname)
            or nil
        local tierLabel = (e.tier and e.tier.label) or (ledger and ledger.tier and ledger.tier.label) or "Hostile"
        local score = e.score
        if score == nil then
            score = (ledger and ledger.score) or 0
        end
        local isWanted = (e.isWanted or (ledger and ledger.isWanted)) and true or false
        local wantedTag = isWanted and " [WANTED]" or ""

        local node = {
            id = "enemy:" .. (e.surnameKey or tostring(i)),
            title = string.format(familyFmt, e.surname or "") .. wantedTag,
            subtitle = string.format("%s (%d) | %s:%d", tierLabel, score, periodUsed, kills),
            surname = e.surname,
            surnameKey = e.surnameKey,
            kills = kills,
            isWanted = isWanted,
            x = W - 96,
            y = y,
            w = 160,
            h = 42,
            border = isWanted and { 1.0, 0.2, 0.2 } or { 0.9, 0.4, 0.25 },
            kind = "ENEMY",
        }
        layout.nodes[#layout.nodes + 1] = node
        layout.edges[#layout.edges + 1] = {
            from = centerNode.id,
            to = node.id,
            fromNode = centerNode,
            toNode = node,
            color = isWanted and { 1.0, 0.18, 0.18, 0.92 } or { 0.92, 0.35, 0.25, 0.8 },
            thickness = thickness,
            label = "ENEMY",
        }
    end

    return layout
end
