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
-- Pure Layout Engine 2: Diplomacy & Enemy Feud Graph (Filterable)
-- ============================================================
local function CollectSameFactionEntries(house, includeNeutral)
    local allHouses = (FamilyLineAPI.GetAllHouses and FamilyLineAPI.GetAllHouses()) or {}
    local myHouse = (FamilyLineAPI.GetMyHouse and FamilyLineAPI.GetMyHouse()) or nil
    local entries = {}
    local seenHouses = {}

    if house and house.diplomacy then
        for targetHid, status in pairs(house.diplomacy) do
            if type(targetHid) == "string" and targetHid:sub(1, 6) ~= "enemy:" and targetHid:sub(1, 5) ~= "char:" then
                if status == "ALLIED" or status == "RIVAL" then
                    local h = allHouses[targetHid] or (FamilyLineAPI.GetHouse and FamilyLineAPI.GetHouse(targetHid))
                    seenHouses[targetHid] = true
                    entries[#entries + 1] = {
                        verified = true,
                        houseId = targetHid,
                        groupKey = targetHid,
                        title = (h and h.displayName) or targetHid,
                        surname = (h and h.surname) or targetHid:match("^([^#]+)"),
                        status = status,
                        contacts = {},
                    }
                end
            end
        end
    end

    if myHouse and house and house.houseId == myHouse.houseId and FamilyLineAPI.GetHouseDiplomacy then
        for hid, h in pairs(allHouses) do
            if hid ~= house.houseId and not seenHouses[hid] then
                local status = FamilyLineAPI.GetHouseDiplomacy(hid)
                if status == "ALLIED" or status == "RIVAL" then
                    seenHouses[hid] = true
                    entries[#entries + 1] = {
                        verified = true,
                        houseId = hid,
                        groupKey = hid,
                        title = (h and h.displayName) or hid,
                        surname = (h and h.surname) or hid:match("^([^#]+)"),
                        status = status,
                        contacts = {},
                    }
                end
            end
        end
    end

    -- Include unverified surname groups built from char:<FirstName Surname> allies/rivals!
    if house and FamilyLineAPI.GetGroupedSameFactionFamilies then
        local grouped = FamilyLineAPI.GetGroupedSameFactionFamilies(house.houseId) or {}
        for i = 1, #grouped do
            local g = grouped[i]
            if not g.verified and (g.diplomacy == "ALLIED" or g.diplomacy == "RIVAL") then
                entries[#entries + 1] = {
                    verified = false,
                    houseId = nil,
                    groupKey = g.groupKey,
                    title = g.displayName,
                    surname = g.surname,
                    status = g.diplomacy,
                    contacts = g.contacts or {},
                }
            end
        end
    end

    -- Include known Neutral same-faction Houses when requested (or as fallback when user has no Allies/Rivals yet)
    if includeNeutral or #entries == 0 then
        for hid, h in pairs(allHouses) do
            if (not house or hid ~= house.houseId) and not seenHouses[hid] then
                seenHouses[hid] = true
                entries[#entries + 1] = {
                    verified = true,
                    houseId = hid,
                    groupKey = hid,
                    title = (h and h.displayName) or hid,
                    surname = (h and h.surname) or hid:match("^([^#]+)"),
                    status = "NEUTRAL",
                    contacts = {},
                }
            end
        end
    end

    local ord = { ALLIED = 1, RIVAL = 2, NEUTRAL = 3 }
    table.sort(entries, function(a, b)
        if a.status ~= b.status then
            return (ord[a.status] or 9) < (ord[b.status] or 9)
        end
        if a.verified ~= b.verified then
            return a.verified and not b.verified
        end
        return tostring(a.title) < tostring(b.title)
    end)
    return entries
end

local function CollectEnemyFeudEntries(house, feudsOnly)
    local byKey = {}
    local periodUsed = "W"

    local function EnsureEntry(surnameKey, displayName)
        if not surnameKey or surnameKey == "" then return nil end
        local e = byKey[surnameKey]
        if not e then
            local ledger = FamilyLineAPI.GetEnemyLedger and FamilyLineAPI.GetEnemyLedger(displayName or surnameKey) or nil
            local disp = (ledger and ledger.surname) or displayName or (surnameKey:sub(1, 1):upper() .. surnameKey:sub(2))
            e = {
                surnameKey = surnameKey,
                surname = disp,
                kills = (ledger and ledger.weekly and ledger.weekly.killsAgainstFaction) or 0,
                score = (ledger and ledger.score) or 250,
                tierLabel = (ledger and ledger.tier and ledger.tier.label) or "Hostile",
                isWanted = (ledger and ledger.isWanted) and true or false,
                isSwornEnemy = false,
                alliedRelations = {},
                alliedSwornCount = 0,
            }
            byKey[surnameKey] = e
        end
        return e
    end

    -- 1. Include declared Sworn Enemies of your own House
    if house and FamilyLineAPI.GetHouseEnemyFeuds then
        local myFeuds = FamilyLineAPI.GetHouseEnemyFeuds(house.houseId) or {}
        for i = 1, #myFeuds do
            local f = myFeuds[i]
            local e = EnsureEntry(f.surnameKey, f.surnameKey)
            if e then e.isSwornEnemy = true end
        end
    end

    -- 2. Include declared Sworn Enemies of your Allied Houses
    if house and house.diplomacy and FamilyLineAPI.GetHouseEnemyFeuds then
        for hid, st in pairs(house.diplomacy) do
            if type(hid) == "string" and hid:sub(1, 6) ~= "enemy:" and st == "ALLIED" then
                local allyFeuds = FamilyLineAPI.GetHouseEnemyFeuds(hid) or {}
                for i = 1, #allyFeuds do
                    EnsureEntry(allyFeuds[i].surnameKey, allyFeuds[i].surnameKey)
                end
            end
        end
    end

    -- 3. Include top hostile Enemy Families from catalog (unless feudsOnly)
    if not feudsOnly then
        local enemyList = (FamilyLineAPI.ListEnemyFamilies and FamilyLineAPI.ListEnemyFamilies("weekly", "", nil, "kills")) or {}
        if #enemyList == 0 or (enemyList[1] and (enemyList[1].kills or 0) == 0) then
            enemyList = (FamilyLineAPI.ListEnemyFamilies and FamilyLineAPI.ListEnemyFamilies("allTime", "", nil, "kills")) or {}
            periodUsed = "All"
        end
        for i = 1, #enemyList do
            local item = enemyList[i]
            local sk = item.surnameKey or (FamilyLineAPI.NormalizeSurnameKey and FamilyLineAPI.NormalizeSurnameKey(item.surname))
            local e = EnsureEntry(sk, item.surname)
            if e then
                e.surname = item.surname or e.surname
                e.kills = item.kills or e.kills
                if item.score ~= nil then e.score = item.score end
                if item.tier and item.tier.label then e.tierLabel = item.tier.label end
                if item.isWanted then e.isWanted = true end
            end
        end
    end

    -- 4. Enrich every entry with 2-hop Allied relations
    local list = {}
    for sk, e in pairs(byKey) do
        if house and FamilyLineAPI.GetEnemyFeud then
            if FamilyLineAPI.GetEnemyFeud(sk, house.houseId) == "SWORN_ENEMY" then
                e.isSwornEnemy = true
            end
        end
        if FamilyLineAPI.GetAlliedRelationsForTarget then
            local rels = FamilyLineAPI.GetAlliedRelationsForTarget(sk, { isEnemy = true, houseId = house and house.houseId }) or {}
            e.alliedRelations = rels
            local swornCnt = 0
            for i = 1, #rels do
                if rels[i].isSwornEnemy then swornCnt = swornCnt + 1 end
            end
            e.alliedSwornCount = swornCnt
        end
        if (not feudsOnly) or e.isSwornEnemy or e.alliedSwornCount > 0 then
            list[#list + 1] = e
        end
    end

    table.sort(list, function(a, b)
        if a.isSwornEnemy ~= b.isSwornEnemy then return a.isSwornEnemy end
        if a.alliedSwornCount ~= b.alliedSwornCount then return a.alliedSwornCount > b.alliedSwornCount end
        if a.kills ~= b.kills then return a.kills > b.kills end
        if a.score ~= b.score then return a.score > b.score end
        return tostring(a.surname) < tostring(b.surname)
    end)

    return list, periodUsed
end

function LayoutEngine.BuildDiplomacyGraphLayout(house, canvasW, canvasH, opts)
    opts = opts or {}
    local W = canvasW or 620
    local H = canvasH or 340
    local filter = (type(opts.filter) == "string" and opts.filter:upper()) or "ALL"
    if filter ~= "ALL" and filter ~= "ALLIES" and filter ~= "ENEMIES" and filter ~= "FEUDS" then
        filter = "ALL"
    end
    local maxAllies = opts.maxAllies or ((filter == "ALLIES") and 6 or 5)
    local maxEnemies = opts.maxEnemies or ((filter == "ENEMIES" or filter == "FEUDS") and 6 or 6)

    local layout = {
        mode = "diplomacy",
        filter = filter,
        width = W,
        height = H,
        nodes = {},
        edges = {},
        emptyReason = nil,
    }

    local cx = (filter == "ALL") and (W / 2) or 108
    local cy = H / 2

    -- Hub Node (Your House, or Your Surname if no House founded yet)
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

    local subAllied = Str("DIAG_SUB_ALLIED", "Allied House")
    local subRival = Str("DIAG_SUB_RIVAL", "Rival House")
    local subNeutral = Str("DIAG_SUB_NEUTRAL", "Neutral House")

    -- Same-faction Houses (Left in ALL mode; Right in ALLIES mode)
    if filter == "ALL" or filter == "ALLIES" then
        local houseEntries = CollectSameFactionEntries(house, filter == "ALLIES")
        local targetX = (filter == "ALL") and 92 or (W - 118)
        local leftCount = math.min(#houseEntries, maxAllies)
        for i = 1, leftCount do
            local item = houseEntries[i]
            local y = (leftCount == 1) and cy or (38 + ((i - 1) * (H - 76) / (leftCount - 1)))
            local isAllied = (item.status == "ALLIED")
            local isRival = (item.status == "RIVAL")
            local border = isAllied and { 0.22, 0.85, 0.95 }
                or (isRival and { 1.0, 0.55, 0.2 } or { 0.55, 0.62, 0.72 })
            local edgeColor = isAllied and { 0.22, 0.85, 0.95, 0.85 }
                or (isRival and { 1.0, 0.55, 0.2, 0.85 } or { 0.5, 0.56, 0.66, 0.45 })
            local sub = isAllied and subAllied or (isRival and subRival or subNeutral)
            local extraTips = {}
            if not item.verified then
                sub = string.format(
                    Str("DIAG_SUB_UNVERIFIED_FMT", "%s (Unverified: %d)"),
                    item.status,
                    #(item.contacts or {})
                )
                if #(item.contacts or {}) > 0 then
                    extraTips[#extraTips + 1] = string.format(
                        Str("DIAG_TIP_CONTACTS", "Contacts: %s"),
                        table.concat(item.contacts, ", ")
                    )
                end
            end

            local node = {
                id = "ally:" .. (item.groupKey or item.houseId or tostring(i)),
                title = item.title,
                subtitle = sub,
                houseId = item.houseId,
                surname = item.surname,
                verified = item.verified,
                contacts = item.contacts,
                extraTooltipLines = extraTips,
                diplomacy = item.status,
                x = targetX,
                y = y,
                w = 152,
                h = 42,
                border = border,
                kind = isAllied and "ALLIED" or (isRival and "RIVAL" or "NEUTRAL"),
            }
            layout.nodes[#layout.nodes + 1] = node
            layout.edges[#layout.edges + 1] = {
                from = centerNode.id,
                to = node.id,
                fromNode = centerNode,
                toNode = node,
                color = edgeColor,
                thickness = isAllied and 2.5 or (isRival and 2.2 or 1.4),
                label = item.status,
            }
        end
    end

    -- Opposite-faction Enemies & Sworn Feuds (Right side)
    if filter == "ALL" or filter == "ENEMIES" or filter == "FEUDS" then
        local enemyList, periodUsed = CollectEnemyFeudEntries(house, filter == "FEUDS")
        local familyFmt = Str("DOSSIER_FAMILY_FMT", "%s Family")
        local targetX = (filter == "ALL") and (W - 96) or (W - 118)
        local cardW = (filter == "ALL") and 164 or 204
        local rightCount = math.min(#enemyList, maxEnemies)

        for i = 1, rightCount do
            local e = enemyList[i]
            local y = (rightCount == 1) and cy or (36 + ((i - 1) * (H - 72) / (rightCount - 1)))
            local kills = e.kills or 0
            local thickness = e.isSwornEnemy and 3.8 or Clamp(1.5 + kills * 0.15, 1.5, 4.5)
            local tag = ""
            if e.isSwornEnemy then
                tag = " [SWORN]"
            elseif e.alliedSwornCount > 0 then
                tag = " [ALLY FEUD]"
            elseif e.isWanted then
                tag = " [WANTED]"
            end

            local extraTips = {}
            if e.isSwornEnemy then
                extraTips[#extraTips + 1] = Str("DIAG_TIP_MY_SWORN", "Sworn Enemy of your House")
            end
            for j = 1, #e.alliedRelations do
                local ar = e.alliedRelations[j]
                if ar.isSwornEnemy then
                    extraTips[#extraTips + 1] = string.format(
                        Str("DIAG_TIP_ALLY_SWORN", "Sworn Enemy of Allied: %s"),
                        ar.allyDisplayName
                    )
                elseif ar.killsAgainstAlly > 0 then
                    extraTips[#extraTips + 1] = string.format(
                        Str("DIAG_TIP_ALLY_KILLS", "Killed %d member(s) of Allied: %s"),
                        ar.killsAgainstAlly,
                        ar.allyDisplayName
                    )
                end
            end

            local border = e.isSwornEnemy and { 1.0, 0.12, 0.12 }
                or (e.alliedSwornCount > 0 and { 1.0, 0.4, 0.15 })
                or (e.isWanted and { 1.0, 0.2, 0.2 } or { 0.9, 0.4, 0.25 })
            local edgeColor = e.isSwornEnemy and { 1.0, 0.12, 0.12, 0.96 }
                or (e.alliedSwornCount > 0 and { 1.0, 0.42, 0.15, 0.9 })
                or (e.isWanted and { 1.0, 0.18, 0.18, 0.92 } or { 0.92, 0.35, 0.25, 0.8 })

            local node = {
                id = "enemy:" .. (e.surnameKey or tostring(i)),
                title = string.format(familyFmt, e.surname or "") .. tag,
                subtitle = string.format("%s (%d) | %s:%d", e.tierLabel, e.score, periodUsed, kills),
                surname = e.surname,
                surnameKey = e.surnameKey,
                kills = kills,
                isWanted = e.isWanted,
                isSwornEnemy = e.isSwornEnemy,
                alliedSwornCount = e.alliedSwornCount,
                extraTooltipLines = extraTips,
                x = targetX,
                y = y,
                w = cardW,
                h = 42,
                border = border,
                kind = "ENEMY",
            }
            layout.nodes[#layout.nodes + 1] = node
            layout.edges[#layout.edges + 1] = {
                from = centerNode.id,
                to = node.id,
                fromNode = centerNode,
                toNode = node,
                color = edgeColor,
                thickness = thickness,
                label = e.isSwornEnemy and "SWORN_ENEMY" or "ENEMY",
            }
        end
    end

    return layout
end

-- ============================================================
-- Pure Layout Engine 3: 2-Hop Spotlight Search ("Enemy of My Ally")
-- ============================================================
function LayoutEngine.BuildFocusedRelationshipLayout(house, rawQuery, canvasW, canvasH, opts)
    opts = opts or {}
    local W = canvasW or 620
    local H = canvasH or 340
    local q = (type(rawQuery) == "string" and rawQuery:match("^%s*(.-)%s*$")) or ""
    if q == "" then
        return LayoutEngine.BuildDiplomacyGraphLayout(house, W, H, opts)
    end
    local qLower = q:lower()

    -- Resolve target: match same-faction House or opposite-faction surname
    local allHouses = (FamilyLineAPI.GetAllHouses and FamilyLineAPI.GetAllHouses()) or {}
    local matchedHouse = nil
    for hid, h in pairs(allHouses) do
        if not house or hid ~= house.houseId then
            local idLow = hid:lower()
            local dnLow = (h.displayName or ""):lower()
            local surLow = (h.surname or ""):lower()
            if idLow == qLower or dnLow == qLower or surLow == qLower then
                matchedHouse = h
                break
            elseif not matchedHouse and (idLow:find(qLower, 1, true) or dnLow:find(qLower, 1, true) or surLow:find(qLower, 1, true)) then
                matchedHouse = h
            end
        end
    end

    local enemyList = CollectEnemyFeudEntries(house, false)
    local matchedEnemy = nil
    for i = 1, #enemyList do
        local e = enemyList[i]
        local sk = (e.surnameKey or ""):lower()
        if sk == qLower then
            matchedEnemy = e
            break
        elseif not matchedEnemy and sk:find(qLower, 1, true) then
            matchedEnemy = e
        end
    end

    -- Decide whether focus target is a same-faction House or an enemy surname
    local targetIsEnemy = true
    if matchedHouse and not matchedEnemy then
        targetIsEnemy = false
    elseif matchedHouse and matchedEnemy then
        -- Prefer exact House ID/displayName match, otherwise prefer enemy if exact surname match
        if matchedHouse.houseId:lower() == qLower or (matchedHouse.displayName or ""):lower() == qLower then
            targetIsEnemy = false
        end
    end

    local layout = {
        mode = "diplomacy",
        focused = true,
        query = q,
        width = W,
        height = H,
        nodes = {},
        edges = {},
        focusTarget = nil,
        emptyReason = nil,
    }

    local cy = H / 2
    local me = FamilyLineAPI.GetPlayerIdentity and FamilyLineAPI.GetPlayerIdentity() or nil
    local hubNode = {
        id = "center_hub",
        title = (house and house.displayName) or (me and me.surname) or Str("DIAG_HUB_FALLBACK", "Your Family"),
        subtitle = (house and house.houseId) or Str("DIAG_HUB_NO_HOUSE", "No House"),
        houseId = house and house.houseId or nil,
        surname = (house and house.surname) or (me and me.surname) or nil,
        x = 96,
        y = cy,
        w = 144,
        h = 48,
        border = { 1.0, 0.82, 0.25 },
        kind = "HUB",
    }
    layout.nodes[#layout.nodes + 1] = hubNode

    local targetNode
    local alliedRels = {}

    if not targetIsEnemy and matchedHouse then
        local myDip = (FamilyLineAPI.GetHouseDiplomacy and FamilyLineAPI.GetHouseDiplomacy(matchedHouse.houseId)) or "NEUTRAL"
        if FamilyLineAPI.GetAlliedRelationsForTarget then
            alliedRels = FamilyLineAPI.GetAlliedRelationsForTarget(matchedHouse.houseId, {
                isEnemy = false,
                targetHouseId = matchedHouse.houseId,
                houseId = house and house.houseId,
                includeRivals = true,
            }) or {}
        end
        local isAllied = (myDip == "ALLIED")
        local isRival = (myDip == "RIVAL")
        local border = isAllied and { 0.22, 0.85, 0.95 }
            or (isRival and { 1.0, 0.55, 0.2 } or { 0.65, 0.72, 0.82 })
        targetNode = {
            id = "focus:house:" .. matchedHouse.houseId,
            title = matchedHouse.displayName or matchedHouse.houseId,
            subtitle = string.format("%s | %s", matchedHouse.houseId, myDip),
            houseId = matchedHouse.houseId,
            surname = matchedHouse.surname,
            diplomacy = myDip,
            x = W - 104,
            y = cy,
            w = 166,
            h = 50,
            border = border,
            kind = isAllied and "ALLIED" or (isRival and "RIVAL" or "NEUTRAL"),
        }
        layout.nodes[#layout.nodes + 1] = targetNode
        layout.focusTarget = {
            kind = "HOUSE",
            houseId = matchedHouse.houseId,
            displayName = matchedHouse.displayName,
            surname = matchedHouse.surname,
            myDiplomacy = myDip,
            alliedCount = #alliedRels,
        }
        local directCol = isAllied and { 0.22, 0.85, 0.95, 0.85 }
            or (isRival and { 1.0, 0.55, 0.2, 0.85 } or { 0.5, 0.56, 0.66, 0.45 })
        layout.edges[#layout.edges + 1] = {
            from = hubNode.id,
            to = targetNode.id,
            fromNode = hubNode,
            toNode = targetNode,
            color = directCol,
            thickness = (isAllied or isRival) and 2.4 or 1.4,
            label = myDip,
        }
    else
        local displaySur = (matchedEnemy and matchedEnemy.surname) or (q:sub(1, 1):upper() .. q:sub(2))
        local sk = (matchedEnemy and matchedEnemy.surnameKey)
            or (FamilyLineAPI.NormalizeSurnameKey and FamilyLineAPI.NormalizeSurnameKey(displaySur))
            or qLower
        local myFeud = (house and FamilyLineAPI.GetEnemyFeud and FamilyLineAPI.GetEnemyFeud(sk, house.houseId)) or "NONE"
        local isSworn = (myFeud == "SWORN_ENEMY")
        if FamilyLineAPI.GetAlliedRelationsForTarget then
            alliedRels = FamilyLineAPI.GetAlliedRelationsForTarget(sk, {
                isEnemy = true,
                houseId = house and house.houseId,
                includeRivals = false,
            }) or {}
        end
        local swornAllies = 0
        local extraTips = {}
        if isSworn then
            extraTips[#extraTips + 1] = Str("DIAG_TIP_MY_SWORN", "Sworn Enemy of your House")
        end
        for i = 1, #alliedRels do
            local ar = alliedRels[i]
            if ar.isSwornEnemy then
                swornAllies = swornAllies + 1
                extraTips[#extraTips + 1] = string.format(
                    Str("DIAG_TIP_ALLY_SWORN", "Sworn Enemy of Allied: %s"),
                    ar.allyDisplayName
                )
            elseif ar.killsAgainstAlly > 0 then
                extraTips[#extraTips + 1] = string.format(
                    Str("DIAG_TIP_ALLY_KILLS", "Killed %d member(s) of Allied: %s"),
                    ar.killsAgainstAlly,
                    ar.allyDisplayName
                )
            end
        end

        local familyFmt = Str("DOSSIER_FAMILY_FMT", "%s Family")
        local tag = isSworn and " [SWORN]" or (swornAllies > 0 and " [ALLY FEUD]" or "")
        local sub
        if matchedEnemy then
            sub = string.format("%s (%d) | Allies:%d", matchedEnemy.tierLabel, matchedEnemy.score, #alliedRels)
        else
            sub = (isSworn and Str("DOSSIER_SWORN_ENEMY", "Sworn Enemy"))
                or (swornAllies > 0 and string.format(Str("DIAG_ALLY_FEUD_COUNT", "Sworn Enemy of %d Ally(s)"), swornAllies))
                or Str("DIAG_NO_DIRECT_RECORD", "No direct PvP record yet")
        end

        local border = isSworn and { 1.0, 0.12, 0.12 }
            or (swornAllies > 0 and { 1.0, 0.4, 0.15 } or { 0.85, 0.45, 0.3 })
        targetNode = {
            id = "focus:enemy:" .. sk,
            title = string.format(familyFmt, displaySur) .. tag,
            subtitle = sub,
            surname = displaySur,
            surnameKey = sk,
            isSwornEnemy = isSworn,
            alliedSwornCount = swornAllies,
            extraTooltipLines = extraTips,
            x = W - 104,
            y = cy,
            w = 176,
            h = 50,
            border = border,
            kind = "ENEMY",
        }
        layout.nodes[#layout.nodes + 1] = targetNode
        layout.focusTarget = {
            kind = "ENEMY",
            surname = displaySur,
            surnameKey = sk,
            myFeud = myFeud,
            isSwornEnemy = isSworn,
            alliedCount = #alliedRels,
            alliedSwornCount = swornAllies,
        }
        local directCol = isSworn and { 1.0, 0.12, 0.12, 0.95 }
            or (matchedEnemy and { 0.85, 0.4, 0.25, 0.75 } or { 0.5, 0.56, 0.66, 0.4 })
        layout.edges[#layout.edges + 1] = {
            from = hubNode.id,
            to = targetNode.id,
            fromNode = hubNode,
            toNode = targetNode,
            color = directCol,
            thickness = isSworn and 3.6 or 1.6,
            label = isSworn and "SWORN_ENEMY" or "DIRECT",
        }
    end

    -- Middle Column: Bridge Allied Houses (2-hop relations!)
    local bridgeCount = math.min(#alliedRels, 4)
    local bridgeYSlots = {}
    if bridgeCount == 1 then
        -- Offset above center so direct Hub -> Target line does not cut through the bridge card!
        bridgeYSlots[1] = math.floor(H * 0.24)
    elseif bridgeCount == 2 then
        bridgeYSlots[1] = math.floor(H * 0.22)
        bridgeYSlots[2] = math.floor(H * 0.78)
    elseif bridgeCount == 3 then
        bridgeYSlots[1] = math.floor(H * 0.18)
        bridgeYSlots[2] = math.floor(H * 0.37)
        bridgeYSlots[3] = math.floor(H * 0.78)
    elseif bridgeCount == 4 then
        bridgeYSlots[1] = math.floor(H * 0.16)
        bridgeYSlots[2] = math.floor(H * 0.35)
        bridgeYSlots[3] = math.floor(H * 0.65)
        bridgeYSlots[4] = math.floor(H * 0.84)
    end

    for i = 1, bridgeCount do
        local ar = alliedRels[i]
        local isBridgeAlly = (ar.allyStatus == "ALLIED")
        local relLabel
        local edge2Col
        local edge2Thick = 2.4
        if ar.targetRelation == "SWORN_ENEMY" then
            relLabel = Str("DIAG_BRIDGE_SWORN", "SWORN ENEMY")
            edge2Col = { 1.0, 0.14, 0.14, 0.95 }
            edge2Thick = 3.2
        elseif ar.targetRelation == "ATTACKED_ALLY" then
            relLabel = string.format(Str("DIAG_BRIDGE_KILLS", "Attacked (%d kills)"), ar.killsAgainstAlly)
            edge2Col = { 1.0, 0.58, 0.18, 0.9 }
        elseif ar.targetRelation == "RIVAL" then
            relLabel = Str("DIAG_BRIDGE_RIVAL", "RIVAL")
            edge2Col = { 1.0, 0.55, 0.2, 0.9 }
        else
            relLabel = Str("DIAG_BRIDGE_ALLIED", "ALLIED")
            edge2Col = { 0.22, 0.85, 0.95, 0.85 }
        end

        local bNode = {
            id = "bridge:" .. ar.allyHouseId,
            title = ar.allyDisplayName,
            subtitle = relLabel,
            houseId = ar.allyHouseId,
            surname = ar.allySurname,
            diplomacy = ar.allyStatus,
            targetRelation = ar.targetRelation,
            x = W / 2,
            y = bridgeYSlots[i],
            w = 154,
            h = 42,
            border = isBridgeAlly and { 0.22, 0.85, 0.95 } or { 1.0, 0.55, 0.2 },
            kind = isBridgeAlly and "ALLIED" or "RIVAL",
        }
        layout.nodes[#layout.nodes + 1] = bNode

        -- Edge 1: Hub -> Bridge House
        layout.edges[#layout.edges + 1] = {
            from = hubNode.id,
            to = bNode.id,
            fromNode = hubNode,
            toNode = bNode,
            color = isBridgeAlly and { 0.22, 0.85, 0.95, 0.85 } or { 1.0, 0.55, 0.2, 0.85 },
            thickness = 2.2,
            label = ar.allyStatus,
        }
        -- Edge 2: Bridge House -> Focused Target
        layout.edges[#layout.edges + 1] = {
            from = bNode.id,
            to = targetNode.id,
            fromNode = bNode,
            toNode = targetNode,
            color = edge2Col,
            thickness = edge2Thick,
            label = ar.targetRelation,
        }
    end

    return layout
end
