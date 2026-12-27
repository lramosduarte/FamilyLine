return function(ctx)
    local Assert = ctx.Assert
    local AssertEq = ctx.AssertEq
    local coreNs = ctx.coreNs

    -- Save globals & Core internals to restore cleanly at end of test
    local origGetLibQuestieDB = _G.GetLibQuestieDB
    local origCMap = _G.C_Map
    local origUnitRace = _G.UnitRace
    local origUnitClass = _G.UnitClass
    local origTransport = coreNs._transport
    local origGetMyHouse = coreNs.House and coreNs.House.GetMyHouse
    local origGetMember = coreNs.House and coreNs.House.GetMember
    local origSafeUnitIdentity = coreNs.Api and coreNs.Api.SafeUnitIdentity
    local origGetActiveQuests = coreNs.Api and coreNs.Api.GetActiveQuests
    local origIsQuestCompleted = coreNs.Api and coreNs.Api.IsQuestCompleted

    local function Cleanup()
        _G.GetLibQuestieDB = origGetLibQuestieDB
        _G.C_Map = origCMap
        _G.UnitRace = origUnitRace
        _G.UnitClass = origUnitClass
        coreNs._transport = origTransport
        if coreNs.House then
            coreNs.House.GetMyHouse = origGetMyHouse
            coreNs.House.GetMember = origGetMember
        end
        if coreNs.Api then
            coreNs.Api.SafeUnitIdentity = origSafeUnitIdentity
            coreNs.Api.GetActiveQuests = origGetActiveQuests
            coreNs.Api.IsQuestCompleted = origIsQuestCompleted
        end
    end

    local okRun, errRun = pcall(function()
        -- 1. Load FamilyLine_QuestSync satellite addon from TOC
        local extNs = ctx.LoadAddonFromToc("FamilyLine_QuestSync", "FamilyLine_QuestSync.toc")
        Assert(type(extNs) == "table", "FamilyLine_QuestSync TOC should load and return extNs")
        Assert(type(extNs.QuestieAdapter) == "table", "QuestieAdapter loaded on extNs")
        Assert(type(extNs.ChainSolver) == "table", "ChainSolver loaded on extNs")
        Assert(type(extNs.QuestSync) == "table", "QuestSync loaded on extNs")
        Assert(type(extNs.QuestSyncTab) == "table", "QuestSyncTab loaded on extNs")

        if coreNs.Ext and coreNs.Ext.EnableRegisteredExtensions then
            coreNs.Ext.EnableRegisteredExtensions()
        end

        local exts = FamilyLineAPI.GetExtensions()
        Assert(exts.questsync ~= nil, "questsync extension registered")
        AssertEq(exts.questsync.name, "Family Quest Sync", "extension display name")
        AssertEq(exts.questsync.category, "integration", "extension category")
        AssertEq(FamilyLineAPI.IsExtensionEnabled("questsync"), true, "questsync enabled by default")

        -- 2. QuestieDB v7 mock adapter (GetQuestMeta, NPC, zone)
        _G.C_Map = {
            GetAreaInfo = function(areaId)
                if areaId == 12 then return "Elwynn Forest" end
                if areaId == 40 then return "Westfall" end
                return nil
            end,
        }
        _G.UnitRace = function() return "Human", "Human", 1 end
        _G.UnitClass = function() return "Warrior", "WARRIOR", 1 end

        local questDB = {
            [100] = {
                name = "Kobold Cleanup",
                startedBy = { { 900 } },
                requiredLevel = 1,
                requiredRaces = 0,
                requiredClasses = 0,
                preQuestGroup = nil,
                preQuestSingle = nil,
                zoneOrSort = 12,
                questLevel = 5,
            },
            [101] = {
                name = "Report to Goldshire",
                startedBy = { { 900 } },
                requiredLevel = 1,
                requiredRaces = 0,
                requiredClasses = 0,
                preQuestGroup = nil,
                preQuestSingle = nil,
                zoneOrSort = 12,
                questLevel = 4,
            },
            [102] = {
                name = "Shared Prereq",
                startedBy = { { 901 } },
                requiredLevel = 1,
                requiredRaces = 0,
                requiredClasses = 0,
                preQuestGroup = nil,
                preQuestSingle = nil,
                zoneOrSort = 12,
                questLevel = 5,
            },
            [103] = {
                name = "Short Branch",
                startedBy = { { 902 } },
                requiredLevel = 1,
                requiredRaces = 0,
                requiredClasses = 0,
                preQuestGroup = nil,
                preQuestSingle = { 102 },
                zoneOrSort = 12,
                questLevel = 6,
            },
            [104] = {
                name = "Long Branch",
                startedBy = { { 902 } },
                requiredLevel = 1,
                requiredRaces = 0,
                requiredClasses = 0,
                preQuestGroup = nil,
                preQuestSingle = { 103 },
                zoneOrSort = 40,
                questLevel = 8,
            },
            [105] = {
                name = "Defias Threat",
                startedBy = { { 903 } },
                requiredLevel = 5,
                requiredRaces = 0,
                requiredClasses = 0,
                preQuestGroup = nil,
                preQuestSingle = { 104, 103 },
                zoneOrSort = 40,
                questLevel = 10,
            },
            [106] = {
                name = "Combined Orders",
                startedBy = { { 903 } },
                requiredLevel = 5,
                requiredRaces = 0,
                requiredClasses = 0,
                preQuestGroup = { 102, -999 },
                preQuestSingle = nil,
                zoneOrSort = 40,
                questLevel = 10,
            },
            [107] = {
                name = "Ready Patrol",
                startedBy = { { 901 } },
                requiredLevel = 2,
                requiredRaces = 0,
                requiredClasses = 0,
                preQuestGroup = nil,
                preQuestSingle = nil,
                zoneOrSort = 12,
                questLevel = 5,
            },
            [108] = {
                name = "High Level Raid",
                startedBy = { { 904 } },
                requiredLevel = 60,
                requiredRaces = 0,
                requiredClasses = 0,
                preQuestGroup = nil,
                preQuestSingle = nil,
                zoneOrSort = 40,
                questLevel = 60,
            },
            [109] = {
                name = "Cycle Alpha",
                startedBy = { { 901 } },
                requiredLevel = 1,
                requiredRaces = 0,
                requiredClasses = 0,
                preQuestGroup = { 110 },
                preQuestSingle = nil,
                zoneOrSort = 12,
                questLevel = 5,
            },
            [110] = {
                name = "Cycle Beta",
                startedBy = { { 901 } },
                requiredLevel = 1,
                requiredRaces = 0,
                requiredClasses = 0,
                preQuestGroup = { 109 },
                preQuestSingle = nil,
                zoneOrSort = 12,
                questLevel = 5,
            },
        }
        local npcNames = {
            [900] = "Deputy Willem",
            [901] = "Marshal Dughan",
            [902] = "Gryan Stoutmantle",
            [903] = "Captain Danuvin",
            [904] = "Commander Althea",
        }
        local mockLib = {
            Quest = {
                Exists = function(qid) return questDB[qid] ~= nil end,
                GetAll = function(qid, fields)
                    local q = questDB[qid]
                    if not q then return nil end
                    local out = {}
                    for i = 1, #fields do
                        out[i] = q[fields[i]]
                    end
                    return out
                end,
            },
            Npc = {
                name = function(npcId) return npcNames[npcId] end,
            },
            Enum = {
                raceMaskById = { [1] = 1 },
            },
        }

        _G.GetLibQuestieDB = function(ver)
            if ver == 7 then return mockLib end
            return nil, "UNSUPPORTED_VERSION"
        end
        extNs.QuestieAdapter.ResetForTests(nil)
        AssertEq(extNs.QuestieAdapter.Init(), true, "QuestieDB v7 Init succeeds")
        AssertEq(extNs.QuestieAdapter.IsAvailable(), true, "QuestieDB adapter available")

        local meta105 = extNs.QuestieAdapter.GetQuestMeta(105)
        Assert(meta105 ~= nil, "GetQuestMeta(105) returns metadata")
        AssertEq(meta105.name, "Defias Threat", "GetQuestMeta quest name")
        AssertEq(meta105.starterNpcName, "Captain Danuvin", "GetQuestMeta starter NPC name")
        AssertEq(meta105.zoneName, "Westfall", "GetQuestMeta zone name from C_Map.GetAreaInfo")
        AssertEq(extNs.QuestieAdapter.GetQuestMeta(999999), nil, "GetQuestMeta missing quest returns nil")

        -- 3. Full ChainSolver suite
        local friendSnap = {
            fullName = "Liana Bodock",
            active = {
                [100] = { questId = 100, done = 2, total = 8, complete = false },
                [101] = { questId = 101, done = 1, total = 1, complete = true },
                [105] = { questId = 105, done = 0, total = 1, complete = false },
                [106] = { questId = 106, done = 0, total = 1, complete = false },
                [107] = { questId = 107, done = 0, total = 1, complete = false },
                [108] = { questId = 108, done = 0, total = 1, complete = false },
                [109] = { questId = 109, done = 0, total = 1, complete = false },
            },
        }
        local localState = {
            level = 10,
            raceMask = 1,
            classMask = 1,
            active = {
                [100] = { questId = 100, done = 4, total = 8, complete = false },
            },
            isCompleted = function(qid)
                return qid == 101
            end,
        }

        local plan = extNs.ChainSolver.SolveForFriend(friendSnap, localState, extNs.QuestieAdapter)
        AssertEq(plan.hasQuestieDB, true, "plan uses QuestieDB")
        AssertEq(#plan.synced, 1, "1 synced quest (100)")
        AssertEq(plan.synced[1].questId, 100, "synced quest id 100")
        AssertEq(#plan.completed, 1, "1 completed quest (101)")
        AssertEq(plan.completed[1].questId, 101, "completed quest id 101")
        AssertEq(#plan.ready, 1, "1 ready quest (107)")
        AssertEq(plan.ready[1].questId, 107, "ready quest id 107")
        AssertEq(#plan.ineligible, 1, "1 ineligible quest (108)")
        AssertEq(plan.ineligible[1].questId, 108, "ineligible quest id 108")
        AssertEq(plan.ineligible[1].reason, "NEEDS_LEVEL:60", "ineligible reason NEEDS_LEVEL:60")

        local prereqById = {}
        for i = 1, #plan.needsPrereqs do
            prereqById[plan.needsPrereqs[i].questId] = plan.needsPrereqs[i]
        end
        Assert(prereqById[105] ~= nil, "105 resolved as NEEDS_PREREQS")
        AssertEq(#prereqById[105].steps, 3, "105 picks shortest OR branch [102, 103, 105]")
        AssertEq(prereqById[105].steps[1].questId, 102, "105 step 1 is 102")
        AssertEq(prereqById[105].steps[2].questId, 103, "105 step 2 is 103 (not 104)")
        AssertEq(prereqById[105].steps[3].questId, 105, "105 step 3 is target 105")
        AssertEq(prereqById[105].alternativeBranches, 1, "105 records 1 alternative OR branch")

        Assert(prereqById[106] ~= nil, "106 resolved as NEEDS_PREREQS")
        AssertEq(#prereqById[106].steps, 2, "106 ignores negative -999 in preQuestGroup [102, 106]")
        AssertEq(prereqById[106].steps[1].questId, 102, "106 step 1 is 102")
        AssertEq(prereqById[106].steps[2].questId, 106, "106 step 2 is 106")

        Assert(prereqById[109] ~= nil, "109 terminates safely despite 109<->110 cycle")

        -- Verify shared prereq 102 deduplication and topological order in combinedSteps
        local count102 = 0
        local pos = {}
        for i = 1, #plan.combinedSteps do
            local qid = plan.combinedSteps[i].questId
            if qid == 102 then count102 = count102 + 1 end
            pos[qid] = i
        end
        AssertEq(count102, 1, "shared prereq 102 deduplicated to 1 occurrence")
        Assert(pos[102] < pos[103] and pos[103] < pos[105], "combinedSteps topological order 102 -> 103 -> 105")
        Assert(pos[102] < pos[106], "combinedSteps topological order 102 -> 106")

        -- 4. Graceful no-QuestieDB basic mode
        _G.GetLibQuestieDB = nil
        extNs.QuestieAdapter.ResetForTests(nil)
        AssertEq(extNs.QuestieAdapter.IsAvailable(), false, "adapter unavailable without QuestieDB")
        local basicPlan = extNs.ChainSolver.SolveForFriend({
            fullName = "Liana Bodock",
            active = {
                [100] = { questId = 100, done = 1, total = 2, complete = false },
                [101] = { questId = 101, done = 1, total = 1, complete = true },
                [107] = { questId = 107, done = 0, total = 1, complete = false },
            },
        }, localState, extNs.QuestieAdapter)
        AssertEq(basicPlan.hasQuestieDB, false, "basic mode flags hasQuestieDB=false")
        AssertEq(#basicPlan.synced, 1, "basic mode detects SYNCED")
        AssertEq(#basicPlan.completed, 1, "basic mode detects ALREADY_COMPLETED")
        AssertEq(#basicPlan.ready, 1, "basic mode detects READY_TO_PICKUP")

        -- 5. House-scoped EXT sync & storage strictly in FamilyLineCharDB.extensions.questsync
        local myHouse = { houseId = "house_bodock", name = "Bodock" }
        coreNs.House.GetMyHouse = function() return myHouse end
        coreNs.House.GetMember = function(house, fullName)
            if house and house.houseId == "house_bodock" and fullName == "Liana Bodock" then
                return { fullName = "Liana Bodock" }
            end
            return nil
        end
        coreNs.Api.SafeUnitIdentity = function()
            return { fullName = "Theron Bodock", level = 10, raceId = 1, classId = 1 }
        end
        coreNs.Api.GetActiveQuests = function()
            return {
                [100] = { questId = 100, done = 4, total = 8, complete = false },
            }
        end
        coreNs.Api.IsQuestCompleted = function(qid) return qid == 101 end

        local sentPackets = {}
        coreNs._transport = {
            SendToHouse = function(extId, msgType, payload)
                sentPackets[#sentPackets + 1] = { extId = extId, msgType = msgType, payload = payload }
                return true
            end,
            SendToPeer = function() return true end,
        }

        local prevLegacy = _G.FamilyLineCharDB and _G.FamilyLineCharDB.questSync

        local elenaPayload = extNs.QuestSync.SerializeSnapshot({
            rev = 1,
            level = 10,
            raceMask = 1,
            classMask = 1,
            active = { [107] = { questId = 107, done = 0, total = 1, complete = false } },
        })
        local okElena = coreNs.Ext.DispatchSyncMessage("questsync", "Elena Storm", "STATE", elenaPayload, { ts = ctx.tNow })
        AssertEq(okElena, false, "non-member Elena Storm rejected by House security scope")

        local lianaPayload = extNs.QuestSync.SerializeSnapshot({
            rev = 2,
            level = 11,
            raceMask = 1,
            classMask = 1,
            active = { [107] = { questId = 107, done = 0, total = 1, complete = false } },
        })
        local okLiana = coreNs.Ext.DispatchSyncMessage("questsync", "Liana Bodock", "STATE", lianaPayload, { ts = ctx.tNow })
        AssertEq(okLiana, true, "verified House member Liana Bodock accepted")

        local extDB = _G.FamilyLineCharDB and _G.FamilyLineCharDB.extensions and _G.FamilyLineCharDB.extensions.questsync
        Assert(type(extDB) == "table" and type(extDB.memberSnapshots) == "table", "storage exists in FamilyLineCharDB.extensions.questsync")
        local lianaKey = FamilyLineAPI.CompactName("Liana Bodock")
        local elenaKey = FamilyLineAPI.CompactName("Elena Storm")
        Assert(extDB.memberSnapshots[lianaKey] ~= nil, "Liana Bodock snapshot persisted in extensions.questsync")
        Assert(extDB.memberSnapshots[elenaKey] == nil, "Elena Storm snapshot NOT persisted")
        AssertEq(_G.FamilyLineCharDB.questSync, prevLegacy, "legacy FamilyLineCharDB.questSync untouched by extension")

        -- Verify REQ triggers outbound STATE broadcast
        local sentBeforeReq = #sentPackets
        local okReq = coreNs.Ext.DispatchSyncMessage("questsync", "Liana Bodock", "REQ", "1", { ts = ctx.tNow })
        AssertEq(okReq, true, "verified member REQ triggers broadcast")
        AssertEq(#sentPackets, sentBeforeReq + 1, "REQ produced 1 outbound STATE packet")
        AssertEq(sentPackets[#sentPackets].extId, "questsync", "outbound packet extId is questsync")
        AssertEq(sentPackets[#sentPackets].msgType, "STATE", "outbound packet msgType is STATE")

        -- 6. Main Tab, Dossier Section, Slash Command registration & toggle disable/enable
        local function HasByField(list, field, val)
            for i = 1, #list do
                if list[i][field] == val then return true end
            end
            return false
        end

        Assert(HasByField(coreNs.Ext.GetMainTabs(), "id", "questsync"), "Main Tab 'questsync' registered")
        Assert(HasByField(coreNs.Ext.GetDossierSections(), "id", "questsync_summary"), "Dossier Section 'questsync_summary' registered")
        Assert(HasByField(coreNs.Ext.GetSlashCommands(), "subcmd", "qsync"), "Slash command '/fl qsync' registered")

        local sentBeforeSlash = #sentPackets
        local okSlash = coreNs.Ext.DispatchSlashCommand("qsync", "")
        AssertEq(okSlash, true, "/fl qsync slash command dispatches cleanly")
        AssertEq(#sentPackets, sentBeforeSlash + 1, "/fl qsync triggers broadcast")

        -- Disable extension: hides tab/section/slash and blocks EXT dispatch
        local okDisable = coreNs.Ext.SetExtensionEnabled("questsync", false)
        AssertEq(okDisable, true, "SetExtensionEnabled('questsync', false) succeeds")
        AssertEq(FamilyLineAPI.IsExtensionEnabled("questsync"), false, "questsync reports disabled")
        AssertEq(HasByField(coreNs.Ext.GetMainTabs(), "id", "questsync"), false, "Main Tab hidden when disabled")
        AssertEq(HasByField(coreNs.Ext.GetDossierSections(), "id", "questsync_summary"), false, "Dossier Section hidden when disabled")
        AssertEq(HasByField(coreNs.Ext.GetSlashCommands(), "subcmd", "qsync"), false, "/fl qsync hidden when disabled")
        AssertEq(
            coreNs.Ext.DispatchSyncMessage("questsync", "Liana Bodock", "STATE", lianaPayload, { ts = ctx.tNow + 5 }),
            false,
            "EXT sync dispatch blocked when disabled"
        )

        -- Re-enable extension: restores tab/section/slash and EXT dispatch
        local okEnable = coreNs.Ext.SetExtensionEnabled("questsync", true)
        AssertEq(okEnable, true, "SetExtensionEnabled('questsync', true) succeeds")
        AssertEq(FamilyLineAPI.IsExtensionEnabled("questsync"), true, "questsync reports enabled")
        Assert(HasByField(coreNs.Ext.GetMainTabs(), "id", "questsync"), "Main Tab restored when re-enabled")
        Assert(HasByField(coreNs.Ext.GetDossierSections(), "id", "questsync_summary"), "Dossier Section restored when re-enabled")
        Assert(HasByField(coreNs.Ext.GetSlashCommands(), "subcmd", "qsync"), "/fl qsync restored when re-enabled")
        AssertEq(
            coreNs.Ext.DispatchSyncMessage("questsync", "Liana Bodock", "STATE", lianaPayload, { ts = ctx.tNow + 10 }),
            true,
            "EXT sync dispatch restored when re-enabled"
        )
    end)

    Cleanup()
    if not okRun then
        error(errRun, 0)
    end
end
