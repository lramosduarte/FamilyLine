local _, ns = ...

local HHIngestor = {}
ns.HeadhunterIngestor = HHIngestor

HHIngestor.SCAN_INTERVAL = 60

local initialized = false
local scanLoopStarted = false

HHIngestor.stats = {
    lastScanTs = 0,
    totalIngested = 0,
    totalDuplicates = 0,
}

-- Remove any legacy cloned headhunter events & empty stubs from FamilyLineDB so SavedVariables stays tiny & fast
local function PruneLegacyClonedEvents()
    local db = ns.DB.GetAccountDB()
    local removed = 0
    for id, ev in pairs(db.events or {}) do
        if ev and ev.source == "headhunter" then
            db.events[id] = nil
            removed = removed + 1
        end
    end

    -- Also remove orphan enemyFamilies stubs that have no native events and no compacted All-Time totals
    local hasNativeEvent = {}
    for _, ev in pairs(db.events or {}) do
        local sk = ev and (ev.surnameKey or ns.Api.NormalizeSurnameKey(ev.surname))
        if sk then hasNativeEvent[sk] = true end
    end
    local prunedFams = 0
    for sk, fam in pairs(db.enemyFamilies or {}) do
        local at = fam and fam.allTime
        local hasAllTime = at and ((at.killsAgainstFaction or 0) > 0 or (at.deathsToFaction or 0) > 0)
        if not hasNativeEvent[sk] and not hasAllTime then
            db.enemyFamilies[sk] = nil
            prunedFams = prunedFams + 1
        end
    end
    if (removed > 0 or prunedFams > 0) and ns.Reputation and ns.Reputation.InvalidateIndex then
        ns.Reputation.InvalidateIndex()
    end
    return removed, prunedFams
end

function HHIngestor.RunScan(nowTs)
    if not ns.HeadhunterAdapter or not ns.HeadhunterAdapter.IsAvailable() then
        return false, "HEADHUNTER_NOT_LOADED"
    end

    local now = nowTs or ns.Api.GetServerTime()
    PruneLegacyClonedEvents()

    -- Single O(N) in-memory rollup directly from HeadHunter_DB (zero SavedVariables bloat!)
    local idx = ns.HeadhunterAdapter.BuildIndex(now)
    local familyCount, reportCount = 0, 0
    for _, fam in pairs(idx.families or {}) do
        familyCount = familyCount + 1
        reportCount = reportCount + (fam.totalReports or 0)
    end

    HHIngestor.stats.lastScanTs = now
    HHIngestor.stats.indexedFamilies = familyCount
    HHIngestor.stats.indexedReports = reportCount

    ns.RecordLog("HEADHUNTER", string.format("Indexed %d reports across %d families in-memory (read-only)", reportCount, familyCount))
    ns.FireCallback("HEADHUNTER_INGESTED", reportCount, familyCount)
    return true, reportCount, familyCount
end

function HHIngestor.Init()
    if initialized then return true end
    initialized = true

    -- Register read-only External Intel Provider (powers Tooltip [WANTED] & Dossier)
    FamilyLineAPI.RegisterExternalIntelProvider("headhunter", function(ctx)
        if not ns.HeadhunterAdapter.IsAvailable() or not ctx or not ctx.isEnemy then
            return nil
        end
        local pIntel = ctx.fullName and ns.HeadhunterAdapter.GetPlayerIntel(ctx.fullName)
        local fSum = ctx.surname and ns.HeadhunterAdapter.GetFamilyWantedSummary(ctx.surname)
        if not pIntel and not fSum then return nil end

        local isWanted = (pIntel and pIntel.isWanted) or (fSum and fSum.isWanted) or false
        local rankLabel = (pIntel and pIntel.rankLabel) or (fSum and fSum.highestRankLabel) or nil
        return {
            isWanted = isWanted,
            rank = (pIntel and pIntel.rank) or (fSum and fSum.highestRank) or nil,
            rankLabel = rankLabel,
            playerIntel = pIntel,
            familySummary = fSum,
        }
    end)

    -- Register Dossier Section for opposite-faction families when HeadHunter is loaded
    FamilyLineAPI.RegisterDossierSection({
        id = "headhunter_intel",
        title = "HeadHunter Intel",
        order = 10,
        shouldShow = function(ctx)
            return ns.HeadhunterAdapter.IsAvailable() and ctx and ctx.isEnemy and ctx.surname ~= nil
        end,
        render = function(_, ctx)
            local fSum = ns.HeadhunterAdapter.GetFamilyWantedSummary(ctx.surname)
            if not fSum then
                return "No HeadHunter outlaw records for this surname."
            end
            local parts = {}
            if fSum.isWanted then
                parts[#parts + 1] = string.format("|cffff3333WANTED (%s)|r - %d outlaw(s)", tostring(fSum.highestRankLabel or "Outlaw"), fSum.wantedCount)
            else
                parts[#parts + 1] = string.format("%d report(s) recorded", fSum.totalReports)
            end
            if fSum.bullyCount > 0 then parts[#parts + 1] = "Bully:" .. fSum.bullyCount end
            if fSum.packCount > 0 then parts[#parts + 1] = "Pack:" .. fSum.packCount end
            if fSum.activeBounties > 0 then parts[#parts + 1] = "Bounties:" .. fSum.activeBounties end
            return table.concat(parts, " | ")
        end,
    })

    if ns.HeadhunterAdapter.IsAvailable() then
        HHIngestor.RunScan()
        if not scanLoopStarted then
            scanLoopStarted = true
            local function Loop()
                if not ns.Api.InCombatLockdown() then
                    HHIngestor.RunScan()
                end
                ns.Api.After(HHIngestor.SCAN_INTERVAL, Loop)
            end
            ns.Api.After(HHIngestor.SCAN_INTERVAL, Loop)
        end
    end
    return true
end
