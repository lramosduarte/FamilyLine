return function(ctx)
    local Assert = ctx.Assert
    local AssertEq = ctx.AssertEq
    local coreNs = ctx.coreNs
    local tNow = ctx.tNow

    local prevHeadHunterDB = _G.HeadHunter_DB

    -- Determine player faction & verified house member for house-kill detection
    local me = FamilyLineAPI.GetPlayerIdentity()
    local myFaction = (me and me.faction) or "Alliance"
    local myHouse = FamilyLineAPI.GetMyHouse()
    local houseVictimName = nil
    if myHouse then
        local verified = FamilyLineAPI.GetVerifiedHouseMembers(myHouse.houseId)
        if verified and verified[1] and verified[1].fullName then
            houseVictimName = verified[1].fullName
        elseif me and me.fullName and FamilyLineAPI.IsVerifiedMember(myHouse.houseId, me.fullName) then
            houseVictimName = me.fullName
        end
    end

    local weekStart = FamilyLineAPI.GetWeeklyResetTimestamp(tNow)
    local function RecentTs(offset)
        return math.max(weekStart + 5, tNow - offset)
    end

    -- Build synthetic HeadHunter_DB (6 reports across Blade family, 1 bounty poster on Mira Blade)
    local reports = {
        r1 = {
            id = "r1",
            t = RecentTs(60),
            killer = { key = "Grom Blade", level = 60 },
            victim = { key = houseVictimName or "Alden Vance", level = 50, faction = myFaction },
            assists = {},
            classification = "coward",
        },
        r2 = {
            id = "r2",
            t = RecentTs(50),
            killer = { key = "Grom Blade", level = 60 },
            victim = { key = "Lyra Vance", level = 58, faction = myFaction },
            assists = { a1 = true, a2 = true },
            classification = "gang",
        },
        r3 = {
            id = "r3",
            t = RecentTs(40),
            killer = { key = "Grom Blade", level = 60 },
            victim = { key = "Kael Storm", level = 60, faction = myFaction },
            assists = {},
        },
        r4 = {
            id = "r4",
            t = RecentTs(30),
            killer = { key = "Grom Blade", level = 60 },
            victim = { key = "Nora Dawn", level = 60, faction = myFaction },
            assists = {},
        },
        r5 = {
            id = "r5",
            t = RecentTs(20),
            killer = { key = "Grom Blade", level = 60 },
            victim = { key = "Soren Vale", level = 60, faction = myFaction },
            assists = {},
        },
        r6 = {
            id = "r6",
            t = RecentTs(10),
            killer = { key = "Vex Blade", level = 60 },
            victim = { key = "Talia Crest", level = 60, faction = myFaction },
            assists = {},
        },
    }

    local posters = {
        p1 = {
            id = "p1",
            owner = "Guard Captain",
            target = "Mira Blade",
            reason = "Outlaw raids",
            gold = 50000,
            ["until"] = tNow + 3600,
            t = RecentTs(15),
        },
    }

    _G.HeadHunter_DB = {
        schemaVersion = 7,
        homes = {
            ["forever|6934"] = {
                reports = reports,
                posters = posters,
            },
        },
    }

    local accDb = coreNs.DB.GetAccountDB()
    local initialEventCount = 0
    for _ in pairs(accDb.events or {}) do
        initialEventCount = initialEventCount + 1
    end

    -- 1. TOC loads cleanly and registers extension
    local r1, r2 = ctx.LoadAddonFromToc("FamilyLine_HeadHunter", "FamilyLine_HeadHunter.toc")
    local extNs = (type(r1) == "table" and r1) or r2
    Assert(type(extNs) == "table", "FamilyLine_HeadHunter TOC must load cleanly and return extNs")
    Assert(type(extNs.HeadhunterAdapter) == "table", "HeadhunterAdapter must be exposed on extNs")
    Assert(type(extNs.HeadhunterExtension) == "table", "HeadhunterExtension must be exposed on extNs")

    local exts = FamilyLineAPI.GetExtensions()
    Assert(exts.headhunter ~= nil, "headhunter extension must be registered")
    AssertEq(FamilyLineAPI.IsExtensionEnabled("headhunter"), true, "headhunter should be enabled by default")

    -- Ensure deterministic scan with tNow
    local scanOk, scanReports, scanFamilies = extNs.HeadhunterExtension.RunScan(tNow)
    AssertEq(scanOk, true, "RunScan(tNow) should succeed")
    AssertEq(scanReports, 6, "RunScan should index 6 reports")
    AssertEq(scanFamilies, 1, "RunScan should index 1 family (Blade)")

    -- 2. Zero SavedVariables bloat in FamilyLineDB.events
    local afterEventCount = 0
    for _, ev in pairs(accDb.events or {}) do
        afterEventCount = afterEventCount + 1
        Assert(ev.source ~= "headhunter", "FamilyLineDB.events must not contain cloned headhunter events")
    end
    AssertEq(afterEventCount, initialEventCount, "HeadHunter scan must not add entries to FamilyLineDB.events")

    -- 3. Player & Family adapter intel
    local grom = extNs.HeadhunterAdapter.GetPlayerIntel("Grom Blade")
    Assert(grom ~= nil, "GetPlayerIntel('Grom Blade') must return intel")
    AssertEq(grom.killCount, 5, "Grom Blade should have 5 kills")
    AssertEq(grom.isWanted, true, "Grom Blade should be WANTED at 5 kills")
    AssertEq(grom.rank, "ganker", "Grom Blade rank should be ganker")

    local mira = extNs.HeadhunterAdapter.GetPlayerIntel("Mira Blade")
    Assert(mira ~= nil, "GetPlayerIntel('Mira Blade') must return bounty intel")
    AssertEq(mira.isWanted, true, "Mira Blade should be WANTED via active bounty poster")

    local bladeSummary = extNs.HeadhunterAdapter.GetFamilyWantedSummary("Blade")
    Assert(bladeSummary ~= nil, "GetFamilyWantedSummary('Blade') must return summary")
    AssertEq(bladeSummary.isWanted, true, "Blade family should be WANTED")
    AssertEq(bladeSummary.totalReports, 6, "Blade family should have 6 total reports")
    AssertEq(bladeSummary.activeBounties, 1, "Blade family should have 1 active bounty")
    AssertEq(bladeSummary.weekly.killsAgainstFaction, 6, "Blade family weekly kills should be 6")
    if houseVictimName then
        AssertEq(bladeSummary.weekly.killsAgainstMyHouse, 1, "Blade family weekly houseKills should be 1")
    end

    -- 4. Reputation.GetEnemyLedger via EnemyLedgerContributor
    local ledger = coreNs.Reputation.GetEnemyLedger("Blade", tNow)
    Assert(ledger ~= nil, "Reputation.GetEnemyLedger('Blade') should return merged entry")
    Assert(ledger.weekly ~= nil, "Ledger entry must include weekly totals")
    AssertEq(ledger.weekly.killsAgainstFaction, 6, "Ledger weekly kills must be 6")
    if houseVictimName then
        AssertEq(ledger.weekly.killsAgainstMyHouse, 1, "Ledger weekly houseKills must be 1")
    end

    -- 5. Tooltip [WANTED] intel provider & showTooltip setting toggle
    local providers = FamilyLineAPI.GetExternalIntelProviders()
    Assert(type(providers.headhunter) == "function", "headhunter ExternalIntelProvider must be registered")
    local intelShown = providers.headhunter({ fullName = "Grom Blade", surname = "Blade", isEnemy = true })
    Assert(intelShown ~= nil, "Intel provider must return data for enemy Grom Blade")
    AssertEq(intelShown.isWanted, true, "Tooltip intel must indicate WANTED")
    AssertEq(intelShown.showInTooltip, true, "showInTooltip should default to true")

    FamilyLineAPI.SetExtensionSetting("headhunter", "showTooltip", false)
    local intelHidden = providers.headhunter({ fullName = "Grom Blade", surname = "Blade", isEnemy = true })
    Assert(intelHidden ~= nil, "Intel provider should still return struct when showTooltip=false")
    AssertEq(intelHidden.showInTooltip, false, "showTooltip=false must hide [WANTED] in Tooltip")
    FamilyLineAPI.SetExtensionSetting("headhunter", "showTooltip", true)

    -- 6. LedgerFrame.QueryEnemyFamilies with wanted_only filter & wanted sort
    local queryRows = coreNs.LedgerFrame.QueryEnemyFamilies("weekly", "", "wanted_only", "wanted")
    Assert(type(queryRows) == "table" and #queryRows >= 1, "QueryEnemyFamilies should return at least 1 WANTED family")
    local foundBlade = false
    for i = 1, #queryRows do
        if queryRows[i].surname == "Blade" then
            foundBlade = true
            AssertEq(queryRows[i].isWanted, true, "Blade catalog row must be marked isWanted")
        end
    end
    Assert(foundBlade, "QueryEnemyFamilies('weekly', '', 'wanted_only', 'wanted') must include Blade")

    -- 7. Slash command /fl hh dispatches cleanly
    local slashOk = coreNs.Ext.DispatchSlashCommand("hh", "")
    AssertEq(slashOk, true, "/fl hh must dispatch cleanly")

    -- 8. Disable extension -> hides [WANTED] and reverts GetEnemyLedger("Blade")
    local disOk = FamilyLineAPI.SetExtensionEnabled("headhunter", false)
    AssertEq(disOk, true, "SetExtensionEnabled('headhunter', false) should succeed")
    AssertEq(FamilyLineAPI.IsExtensionEnabled("headhunter"), false, "headhunter must report disabled")
    Assert(FamilyLineAPI.GetExternalIntelProviders().headhunter == nil, "Intel provider must be hidden when disabled")

    local ledgerDisabled = coreNs.Reputation.GetEnemyLedger("Blade", tNow)
    local disabledWeekly = ledgerDisabled and ledgerDisabled.weekly and ledgerDisabled.weekly.killsAgainstFaction or 0
    AssertEq(disabledWeekly, 0, "GetEnemyLedger('Blade') must revert to nil/native-only when disabled")

    -- 9. Re-enable extension -> restores [WANTED] and GetEnemyLedger("Blade")
    local enOk = FamilyLineAPI.SetExtensionEnabled("headhunter", true)
    AssertEq(enOk, true, "SetExtensionEnabled('headhunter', true) should succeed")
    AssertEq(FamilyLineAPI.IsExtensionEnabled("headhunter"), true, "headhunter must report enabled")
    local restoredProviders = FamilyLineAPI.GetExternalIntelProviders()
    Assert(type(restoredProviders.headhunter) == "function", "Intel provider must be restored after re-enabling")

    local ledgerRestored = coreNs.Reputation.GetEnemyLedger("Blade", tNow)
    Assert(ledgerRestored ~= nil and ledgerRestored.weekly ~= nil, "GetEnemyLedger('Blade') must be restored after re-enabling")
    AssertEq(ledgerRestored.weekly.killsAgainstFaction, 6, "Restored ledger weekly kills must be 6")

    -- 10. Verify _G.HeadHunter_DB remains completely untouched (read-only guarantee)
    local home = _G.HeadHunter_DB and _G.HeadHunter_DB.homes and _G.HeadHunter_DB.homes["forever|6934"]
    Assert(home ~= nil, "HeadHunter_DB home must still exist")
    local rCount, pCount = 0, 0
    for _ in pairs(home.reports) do rCount = rCount + 1 end
    for _ in pairs(home.posters) do pCount = pCount + 1 end
    AssertEq(rCount, 6, "HeadHunter_DB reports count must remain untouched (6)")
    AssertEq(pCount, 1, "HeadHunter_DB posters count must remain untouched (1)")
    AssertEq(home.reports.r1.killer.key, "Grom Blade", "HeadHunter_DB report entries must remain untouched")
    AssertEq(home.posters.p1.target, "Mira Blade", "HeadHunter_DB poster entries must remain untouched")

    -- Restore global HeadHunter_DB
    _G.HeadHunter_DB = prevHeadHunterDB
end
