return function(ctx)
    local extNs = ctx.LoadAddonFromToc("FamilyLine_Diagrams", "FamilyLine_Diagrams.toc")
    ctx.Assert(extNs ~= nil, "FamilyLine_Diagrams should load cleanly from TOC")
    ctx.Assert(extNs.LayoutEngine ~= nil, "extNs.LayoutEngine should be exported")
    ctx.Assert(extNs.DiagramsTab ~= nil, "extNs.DiagramsTab should be exported")

    -- 1. Extension registration & default enabled state
    local exts = FamilyLineAPI.GetExtensions()
    ctx.Assert(exts and exts.diagrams ~= nil, "diagrams extension should be registered")
    ctx.AssertEq(exts.diagrams.enabled, true, "diagrams extension should be enabled by default")
    ctx.AssertEq(exts.diagrams.category, "ui", "diagrams category should be ui")

    -- 2. Main Tab registration
    local function FindMainTab(id)
        local tabs = FamilyLineAPI.GetMainTabs() or {}
        for i = 1, #tabs do
            if tabs[i].id == id then
                return tabs[i]
            end
        end
        return nil
    end

    local tab = FindMainTab("diagrams")
    ctx.Assert(tab ~= nil, "diagrams tab should appear in GetMainTabs()")
    ctx.AssertEq(tab.locKey, "TAB_DIAGRAMS", "diagrams tab locKey")
    ctx.AssertEq(tab.order, 40, "diagrams tab order")
    ctx.AssertEq(tab.width, 86, "diagrams tab width")

    -- 3. Empty / no-house state & live ctx.myHouse smoke test
    local emptyTree = extNs.DiagramsTab.BuildFamilyTreeLayout(nil, 600, 320)
    ctx.Assert(emptyTree.emptyReason ~= nil, "nil house should return emptyReason")
    ctx.AssertEq(#emptyTree.nodes, 0, "nil house should have 0 nodes")

    local liveTree = extNs.DiagramsTab.BuildFamilyTreeLayout(ctx.myHouse, 620, 340)
    ctx.AssertEq(liveTree.mode, "tree", "live house tree mode")
    for i = 1, #liveTree.nodes do
        local n = liveTree.nodes[i]
        ctx.Assert(n.x >= 0 and n.x <= 620, "live node x within canvas")
        ctx.Assert(n.y >= 0 and n.y <= 340, "live node y within canvas")
    end

    -- 4. Family Tree layout: multi-generation tiers, Alt grouping, bounds
    local origGetMembers = FamilyLineAPI.GetVerifiedHouseMembers
    local mockHouse = {
        houseId = "Stark#100",
        displayName = "House Stark",
        surname = "Stark",
        founderKey = "eddardstark",
        members = {
            rickardstark = true,
            brandons = true,
            eddardstark = true,
            catelynstark = true,
            eddardalt = true,
            robbstark = true,
        },
    }
    FamilyLineAPI.GetVerifiedHouseMembers = function(houseId)
        if houseId ~= mockHouse.houseId then return {} end
        return {
            { compactKey = "rickardstark", fullName = "Rickard Stark", role = "ELDER", relation = "Grandparent" },
            { compactKey = "brandons", fullName = "Benjen Stark", role = "MEMBER", relation = "Father", relatedTo = "Rickard Stark" },
            { compactKey = "eddardstark", fullName = "Eddard Stark", role = "PATRIARCH", relation = "Founder", relatedTo = "Benjen Stark" },
            { compactKey = "catelynstark", fullName = "Catelyn Stark", role = "MEMBER", relation = "Spouse", relatedTo = "Eddard Stark" },
            { compactKey = "eddardalt", fullName = "Nedtwo Stark", role = "MEMBER", relation = "Alt", relatedTo = "Eddard Stark" },
            { compactKey = "robbstark", fullName = "Robb Stark", role = "MEMBER", relation = "Son", relatedTo = "Eddard Stark" },
        }
    end

    local okTree, treeErr = pcall(function()
        local layout = extNs.DiagramsTab.BuildFamilyTreeLayout(mockHouse, 640, 360)
        ctx.AssertEq(layout.emptyReason, nil, "populated house should have no emptyReason")
        ctx.AssertEq(#layout.nodes, 5, "Alt should fold onto main card instead of creating a separate node")

        local byId = {}
        for i = 1, #layout.nodes do
            local n = layout.nodes[i]
            byId[n.id] = n
            ctx.Assert(n.x >= 0 and n.x <= 640, "node x inside canvas")
            ctx.Assert(n.y >= 0 and n.y <= 360, "node y inside canvas")
        end

        ctx.AssertEq(byId.rickardstark.tier, 0, "Grandparent tier 0")
        ctx.AssertEq(byId.brandons.tier, 1, "Father tier 1")
        ctx.AssertEq(byId.eddardstark.tier, 2, "Founder tier 2")
        ctx.AssertEq(byId.catelynstark.tier, 2, "Spouse tier 2")
        ctx.AssertEq(byId.robbstark.tier, 3, "Son tier 3")

        ctx.Assert(byId.rickardstark.y < byId.brandons.y, "tier 0 above tier 1")
        ctx.Assert(byId.brandons.y < byId.eddardstark.y, "tier 1 above tier 2")
        ctx.Assert(byId.eddardstark.y < byId.robbstark.y, "tier 2 above tier 3")

        ctx.AssertEq(byId.eddardstark.altCount, 1, "Eddard should group 1 Alt")
        ctx.Assert(byId.eddardstark.subtitle:find("%+1 Alt") ~= nil, "Eddard subtitle should include +1 Alt badge")
        ctx.AssertEq(byId.eddardalt, nil, "Alt should not be emitted as its own node")
        ctx.Assert(#layout.edges >= 4, "tree edges should connect related nodes")
    end)
    FamilyLineAPI.GetVerifiedHouseMembers = origGetMembers
    if not okTree then error(treeErr) end

    -- 4B. Same-generation Founder + Wife + Co-Patriarch friends fan-out (no overlapping horizontal skewer!)
    local fanHouse = {
        houseId = "Bodock#100",
        displayName = "House Bodock",
        surname = "Bodock",
        founderKey = "wolwexxbodock",
        members = {
            wolwexxbodock = true,
            idrilbodock = true,
            alricbodock = true,
            brambodock = true,
            cyrusbodock = true,
        },
    }
    FamilyLineAPI.GetVerifiedHouseMembers = function(houseId)
        if houseId ~= fanHouse.houseId then return {} end
        return {
            { compactKey = "alricbodock", fullName = "Alric Bodock", role = "PATRIARCH" },
            { compactKey = "brambodock", fullName = "Bram Bodock", role = "PATRIARCH" },
            { compactKey = "cyrusbodock", fullName = "Cyrus Bodock", role = "PATRIARCH" },
            { compactKey = "idrilbodock", fullName = "Idril Bodock", role = "MEMBER", relation = "Wife", relatedTo = "Wolwexx Bodock" },
            { compactKey = "wolwexxbodock", fullName = "Wolwexx Bodock", role = "PATRIARCH", relation = "Founder" },
        }
    end
    local okFan, fanErr = pcall(function()
        local fanLayout = extNs.DiagramsTab.BuildFamilyTreeLayout(fanHouse, 620, 340)
        local byId = {}
        for i = 1, #fanLayout.nodes do byId[fanLayout.nodes[i].id] = fanLayout.nodes[i] end
        ctx.AssertEq(byId.wolwexxbodock.y, byId.idrilbodock.y, "Founder and Wife sit side-by-side on the same core row")
        ctx.Assert(byId.alricbodock.y > byId.wolwexxbodock.y, "Co-Patriarch peers sit cleanly on a separate row below Founder + Wife")
        ctx.AssertEq(byId.alricbodock.y, byId.brambodock.y, "Co-Patriarch peers align horizontally on the peer row")
        ctx.AssertEq(byId.brambodock.y, byId.cyrusbodock.y, "All 3 Co-Patriarchs align on peer row")
    end)
    FamilyLineAPI.GetVerifiedHouseMembers = origGetMembers
    if not okFan then error(fanErr) end

    -- 5. Diplomacy & Feud layout: Hub center, Allied/Rival left, Enemy right, thickness [1.5, 4.5]
    local origGetAllHouses = FamilyLineAPI.GetAllHouses
    local origGetDip = FamilyLineAPI.GetHouseDiplomacy
    local origListEnemies = FamilyLineAPI.ListEnemyFamilies
    local origGetLedger = FamilyLineAPI.GetEnemyLedger

    local dipHouse = {
        houseId = "Stark#100",
        displayName = "House Stark",
        surname = "Stark",
        diplomacy = {
            ["Tully#200"] = "ALLIED",
            ["Bolton#300"] = "RIVAL",
        },
    }
    FamilyLineAPI.GetAllHouses = function()
        return {
            ["Stark#100"] = dipHouse,
            ["Tully#200"] = { houseId = "Tully#200", displayName = "House Tully", surname = "Tully" },
            ["Bolton#300"] = { houseId = "Bolton#300", displayName = "House Bolton", surname = "Bolton" },
        }
    end
    FamilyLineAPI.GetHouseDiplomacy = function(hid)
        return dipHouse.diplomacy[hid] or "NEUTRAL"
    end
    FamilyLineAPI.ListEnemyFamilies = function(period)
        if period ~= "weekly" then return {} end
        return {
            {
                surname = "Lannister",
                surnameKey = "lannister",
                kills = 50, -- tests upper clamp -> 4.5
                score = 180,
                isWanted = true,
                tier = { label = "Arch-Enemy" },
            },
            {
                surname = "Frey",
                surnameKey = "frey",
                kills = 0, -- tests lower clamp -> 1.5
                score = 20,
                isWanted = false,
                tier = { label = "Rival" },
            },
        }
    end
    FamilyLineAPI.GetEnemyLedger = function(surname)
        return { surname = surname, score = 10, tier = { label = "Hostile" } }
    end

    local okDip, dipErr = pcall(function()
        local W, H = 620, 340
        local dipLayout = extNs.DiagramsTab.BuildDiplomacyGraphLayout(dipHouse, W, H)
        ctx.AssertEq(dipLayout.mode, "diplomacy", "diplomacy layout mode")

        local byId = {}
        for i = 1, #dipLayout.nodes do
            byId[dipLayout.nodes[i].id] = dipLayout.nodes[i]
        end

        local hub = byId.center_hub
        ctx.Assert(hub ~= nil, "HUB node should exist")
        ctx.AssertEq(hub.x, W / 2, "HUB centered X")
        ctx.AssertEq(hub.y, H / 2, "HUB centered Y")

        local allied = byId["ally:Tully#200"]
        local rival = byId["ally:Bolton#300"]
        ctx.Assert(allied ~= nil and allied.kind == "ALLIED", "Allied node present")
        ctx.Assert(rival ~= nil and rival.kind == "RIVAL", "Rival node present")
        ctx.Assert(allied.x < hub.x and rival.x < hub.x, "Allied and Rival nodes placed on left")

        local enemyHigh = byId["enemy:lannister"]
        local enemyLow = byId["enemy:frey"]
        ctx.Assert(enemyHigh ~= nil and enemyHigh.kind == "ENEMY", "High-kill Enemy node present")
        ctx.Assert(enemyLow ~= nil and enemyLow.kind == "ENEMY", "Low-kill Enemy node present")
        ctx.Assert(enemyHigh.x > hub.x and enemyLow.x > hub.x, "Enemy nodes placed on right")
        ctx.Assert(enemyHigh.title:find("%[WANTED%]") ~= nil, "Wanted enemy node shows [WANTED]")

        local edgeByTo = {}
        for i = 1, #dipLayout.edges do
            edgeByTo[dipLayout.edges[i].to] = dipLayout.edges[i]
        end
        ctx.AssertEq(edgeByTo["enemy:lannister"].thickness, 4.5, "High kills thickness clamped to 4.5")
        ctx.AssertEq(edgeByTo["enemy:frey"].thickness, 1.5, "Zero kills thickness clamped to 1.5")
    end)
    FamilyLineAPI.GetAllHouses = origGetAllHouses
    FamilyLineAPI.GetHouseDiplomacy = origGetDip
    FamilyLineAPI.ListEnemyFamilies = origListEnemies
    FamilyLineAPI.GetEnemyLedger = origGetLedger
    if not okDip then error(dipErr) end

    -- 6. Diplomacy Filters (ALLIES including Neutral, FEUDS) & 2-Hop Spotlight Search ("Enemy of My Ally")
    do
        local origGetAllHouses = FamilyLineAPI.GetAllHouses
        local origGetDip = FamilyLineAPI.GetHouseDiplomacy
        local origListEnemies = FamilyLineAPI.ListEnemyFamilies
        local origGetLedger = FamilyLineAPI.GetEnemyLedger
        local origGetFeuds = FamilyLineAPI.GetHouseEnemyFeuds
        local origGetFeud = FamilyLineAPI.GetEnemyFeud
        local origGetAlliedRels = FamilyLineAPI.GetAlliedRelationsForTarget
        local origGetGrouped = FamilyLineAPI.GetGroupedSameFactionFamilies

        local dipHouse = {
            houseId = "Bodock#100",
            displayName = "House Bodock",
            surname = "Bodock",
            diplomacy = {
                ["Silva#200"] = "ALLIED",
                ["enemy:frost"] = "SWORN_ENEMY",
            },
        }
        FamilyLineAPI.GetAllHouses = function()
            return {
                ["Bodock#100"] = dipHouse,
                ["Silva#200"] = { houseId = "Silva#200", displayName = "House Silva", surname = "Silva", diplomacy = { ["enemy:shadow"] = "SWORN_ENEMY", ["Storm#400"] = "RIVAL" } },
                ["Storm#400"] = { houseId = "Storm#400", displayName = "House Storm", surname = "Storm", diplomacy = {} },
            }
        end
        FamilyLineAPI.GetHouseDiplomacy = function(hid) return dipHouse.diplomacy[hid] or "NEUTRAL" end
        FamilyLineAPI.ListEnemyFamilies = function()
            return {
                { surname = "Frost", surnameKey = "frost", kills = 4, score = 700, tier = { label = "Hostile" } },
                { surname = "Shadow", surnameKey = "shadow", kills = 2, score = 450, tier = { label = "Opportunistic" } },
                { surname = "Random", surnameKey = "random", kills = 1, score = 300, tier = { label = "Neutral" } },
            }
        end
        FamilyLineAPI.GetEnemyLedger = function(sur)
            return { surname = sur, score = 500, tier = { label = "Hostile" }, weekly = { killsAgainstFaction = 2 } }
        end
        FamilyLineAPI.GetHouseEnemyFeuds = function(hid)
            if hid == "Bodock#100" then return { { surnameKey = "frost", status = "SWORN_ENEMY" } } end
            if hid == "Silva#200" then return { { surnameKey = "shadow", status = "SWORN_ENEMY" } } end
            return {}
        end
        FamilyLineAPI.GetEnemyFeud = function(sur, hid)
            local k = tostring(sur):lower()
            if (not hid or hid == "Bodock#100") and k == "frost" then return "SWORN_ENEMY" end
            if hid == "Silva#200" and k == "shadow" then return "SWORN_ENEMY" end
            return "NONE"
        end
        FamilyLineAPI.GetGroupedSameFactionFamilies = function()
            return {
                { verified = false, houseId = nil, groupKey = "unverified:valerion", displayName = "Valerion Family", surname = "Valerion", diplomacy = "ALLIED", contacts = { "Kael Valerion", "Mira Valerion" } },
            }
        end
        FamilyLineAPI.GetAlliedRelationsForTarget = function(target, opts)
            if opts and opts.isEnemy == false and target == "Storm#400" then
                return {
                    { allyHouseId = "Silva#200", allyDisplayName = "House Silva", allySurname = "Silva", allyStatus = "ALLIED", targetRelation = "RIVAL", isSwornEnemy = false, killsAgainstAlly = 0 },
                }
            end
            if tostring(target):lower() == "shadow" then
                return {
                    { allyHouseId = "Silva#200", allyDisplayName = "House Silva", allySurname = "Silva", allyStatus = "ALLIED", targetRelation = "SWORN_ENEMY", isSwornEnemy = true, killsAgainstAlly = 3 },
                }
            end
            return {}
        end

        local okF, fErr = pcall(function()
            -- ALLIES filter shows Allied House Silva, Neutral House Storm, AND Unverified Allied Family Valerion!
            local alliesLayout = extNs.DiagramsTab.BuildDiplomacyGraphLayout(dipHouse, 620, 340, { filter = "ALLIES" })
            local hasSilva, hasStorm, hasValerion, hasEnemyInAllies = false, false, false, false
            for _, n in ipairs(alliesLayout.nodes) do
                if n.houseId == "Silva#200" then hasSilva = true end
                if n.houseId == "Storm#400" and n.kind == "NEUTRAL" then hasStorm = true end
                if n.verified == false and n.surname == "Valerion" and n.kind == "ALLIED" then hasValerion = true end
                if n.kind == "ENEMY" then hasEnemyInAllies = true end
            end
            ctx.Assert(hasSilva and hasStorm and hasValerion, "ALLIES filter displays Verified Allied, Neutral Houses, and Unverified Character-Allied Family Groups")
            ctx.AssertEq(hasEnemyInAllies, false, "ALLIES filter excludes enemy families")

            -- FEUDS filter shows Frost (my Sworn Enemy) & Shadow (Ally's Sworn Enemy), excluding Random
            local feudsLayout = extNs.DiagramsTab.BuildDiplomacyGraphLayout(dipHouse, 620, 340, { filter = "FEUDS" })
            local hasFrost, hasShadow, hasRandom = false, false, false
            for _, n in ipairs(feudsLayout.nodes) do
                if n.surnameKey == "frost" and n.isSwornEnemy then hasFrost = true end
                if n.surnameKey == "shadow" and n.alliedSwornCount == 1 then hasShadow = true end
                if n.surnameKey == "random" then hasRandom = true end
            end
            ctx.Assert(hasFrost and hasShadow, "FEUDS filter includes own Sworn Enemy and Allied Sworn Enemy")
            ctx.AssertEq(hasRandom, false, "FEUDS filter excludes non-feud hostile families")

            -- 2-Hop Spotlight Search for enemy "Shadow" -> Hub(left) -> House Silva(middle, SWORN ENEMY) -> Shadow(right)
            local focusEnemy = extNs.DiagramsTab.BuildFocusedRelationshipLayout(dipHouse, "Shadow", 620, 340)
            ctx.AssertEq(focusEnemy.focused, true, "Search activates 2-hop focused spotlight layout")
            ctx.Assert(focusEnemy.focusTarget ~= nil and focusEnemy.focusTarget.kind == "ENEMY" and focusEnemy.focusTarget.alliedSwornCount == 1, "Focus target reports 1 Allied House Sworn Enemy")
            local fById = {}
            for _, n in ipairs(focusEnemy.nodes) do fById[n.id] = n end
            ctx.Assert(fById.center_hub ~= nil and fById["bridge:Silva#200"] ~= nil and fById["focus:enemy:shadow"] ~= nil, "3-column spotlight creates Hub, Allied Bridge, and Enemy Target nodes")
            ctx.Assert(fById.center_hub.x < fById["bridge:Silva#200"].x and fById["bridge:Silva#200"].x < fById["focus:enemy:shadow"].x, "Spotlight columns ordered Left(Hub) < Middle(Ally) < Right(Target)")
            ctx.Assert(fById["bridge:Silva#200"].y ~= fById.center_hub.y, "Single bridge card offset vertically from direct Hub->Target line")

            -- 2-Hop Spotlight Search for same-faction House "Storm" -> shows House Silva (ALLIED) has Storm as RIVAL
            local focusHouse = extNs.DiagramsTab.BuildFocusedRelationshipLayout(dipHouse, "Storm", 620, 340)
            ctx.Assert(focusHouse.focusTarget ~= nil and focusHouse.focusTarget.kind == "HOUSE" and focusHouse.focusTarget.houseId == "Storm#400", "Search matches same-faction House Storm")
            local foundRivalBridge = false
            for _, e in ipairs(focusHouse.edges) do
                if e.from == "bridge:Silva#200" and e.label == "RIVAL" then foundRivalBridge = true end
            end
            ctx.Assert(foundRivalBridge, "2-hop spotlight connects Allied House Silva to Rival House Storm")

            -- Filter persistence in ExtensionCharDB
            extNs.DiagramsTab.SetFilter("FEUDS")
            ctx.AssertEq(extNs.DiagramsTab.GetFilter(), "FEUDS", "SetFilter persists FEUDS in ExtensionCharDB")
            extNs.DiagramsTab.SetFilter("ALL")
        end)

        FamilyLineAPI.GetAllHouses = origGetAllHouses
        FamilyLineAPI.GetHouseDiplomacy = origGetDip
        FamilyLineAPI.ListEnemyFamilies = origListEnemies
        FamilyLineAPI.GetEnemyLedger = origGetLedger
        FamilyLineAPI.GetHouseEnemyFeuds = origGetFeuds
        FamilyLineAPI.GetEnemyFeud = origGetFeud
        FamilyLineAPI.GetAlliedRelationsForTarget = origGetAlliedRels
        FamilyLineAPI.GetGroupedSameFactionFamilies = origGetGrouped
        if not okF then error(fErr) end
    end

    -- 7. SetMode / GetMode persistence in ExtensionCharDB
    extNs.DiagramsTab.SetMode("diplomacy")
    ctx.AssertEq(extNs.DiagramsTab.GetMode(), "diplomacy", "SetMode diplomacy should persist")
    local charDB = FamilyLineAPI.GetExtensionCharDB("diagrams")
    ctx.AssertEq(charDB and charDB.lastMode, "diplomacy", "lastMode persisted in ExtensionCharDB")

    extNs.DiagramsTab.SetMode("tree")
    ctx.AssertEq(extNs.DiagramsTab.GetMode(), "tree", "SetMode tree should persist")
    ctx.AssertEq(charDB and charDB.lastMode, "tree", "lastMode updated to tree in ExtensionCharDB")

    -- 7. Extension disable / re-enable toggles tab visibility in GetMainTabs()
    local okDisable = FamilyLineAPI.SetExtensionEnabled("diagrams", false)
    ctx.Assert(okDisable, "SetExtensionEnabled(false) should succeed")
    ctx.Assert(FindMainTab("diagrams") == nil, "diagrams tab must be removed from GetMainTabs() when disabled")

    local okEnable = FamilyLineAPI.SetExtensionEnabled("diagrams", true)
    ctx.Assert(okEnable, "SetExtensionEnabled(true) should succeed")
    ctx.Assert(FindMainTab("diagrams") ~= nil, "diagrams tab must reappear in GetMainTabs() when re-enabled")
end
