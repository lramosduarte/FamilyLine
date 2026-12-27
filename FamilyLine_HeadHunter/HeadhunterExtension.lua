if not FamilyLineAPI or (FamilyLineAPI.API_VERSION or 1) < 2 then return end

local _, extNs = ...

local HHAdapter = extNs.HeadhunterAdapter
if not HHAdapter then return end

local HHExt = {}
extNs.HeadhunterExtension = HHExt

HHExt.SCAN_INTERVAL = 60
HHExt.stats = {
    lastScanTs = 0,
    indexedFamilies = 0,
    indexedReports = 0,
}

local active = false
local scanLoopGeneration = 0

-- Default enUS extension strings (overridable by locale packs)
FamilyLineAPI.RegisterExtensionStrings("headhunter", "enUS", {
    NET_OPT_HH_TIP = "Show HeadHunter [WANTED] badge in tooltips",
    ENEMIES_SORT_WANTED = "WANTED",
    ENEMIES_WANTED_ON = "|cffff4444WANTED: On|r",
    ENEMIES_WANTED_OFF = "WANTED: Off",
    NET_BTN_SCAN_HH = "Refresh HeadHunter",
    NET_HH_SCANNED = "HeadHunter indexed %d report(s) across %d family(s) (read-only).",
    NET_HH_UNAVAILABLE = "HeadHunter addon not loaded or HeadHunter_DB unavailable.",
})

function HHExt.RunScan(nowTs)
    if not HHAdapter.IsAvailable() then
        return false, "HEADHUNTER_NOT_LOADED"
    end

    local now = nowTs or FamilyLineAPI.GetServerTime()
    local idx = HHAdapter.BuildIndex(now)
    local familyCount, reportCount = 0, 0
    for _, fam in pairs(idx.families or {}) do
        familyCount = familyCount + 1
        reportCount = reportCount + (fam.totalReports or 0)
    end

    HHExt.stats.lastScanTs = now
    HHExt.stats.indexedFamilies = familyCount
    HHExt.stats.indexedReports = reportCount

    FamilyLineAPI.Log("HEADHUNTER", "headhunter", string.format("Indexed %d reports across %d families in-memory (read-only)", reportCount, familyCount))
    FamilyLineAPI.InvalidateReputationIndex()
    FamilyLineAPI.FireCallback("HEADHUNTER_INGESTED", reportCount, familyCount)
    return true, reportCount, familyCount
end

local function OnEnable()
    active = true
    scanLoopGeneration = scanLoopGeneration + 1
    local gen = scanLoopGeneration

    if HHAdapter.IsAvailable() then
        HHExt.RunScan()
        local function Loop()
            if not active or gen ~= scanLoopGeneration then return end
            if not FamilyLineAPI.IsExtensionEnabled("headhunter") then return end
            if HHAdapter.IsAvailable() and not FamilyLineAPI.InCombatLockdown() then
                HHExt.RunScan()
            end
            FamilyLineAPI.After(HHExt.SCAN_INTERVAL, Loop)
        end
        FamilyLineAPI.After(HHExt.SCAN_INTERVAL, Loop)
    end
end

local function OnDisable()
    active = false
    scanLoopGeneration = scanLoopGeneration + 1
    HHAdapter.ClearIndex()
    FamilyLineAPI.InvalidateReputationIndex()
end

FamilyLineAPI.RegisterExtension("headhunter", {
    name = "HeadHunter Intel",
    version = FamilyLineAPI.CORE_VERSION or "0.4.0",
    description = "Read-only HeadHunter outlaw & bounty family intelligence",
    category = "integration",
    defaultEnabled = true,
    optionalDeps = { "HeadHunter" },
    onEnable = OnEnable,
    onDisable = OnDisable,
})

FamilyLineAPI.RegisterSettingsOption({
    extId = "headhunter",
    key = "showTooltip",
    locKey = "NET_OPT_HH_TIP",
    label = "Show HeadHunter [WANTED] badge in tooltips",
    type = "checkbox",
    default = true,
    order = 20,
})

-- Read-only External Intel Provider (powers Tooltip [WANTED] & Dossier)
FamilyLineAPI.RegisterExternalIntelProvider("headhunter", function(ctx)
    if not HHAdapter.IsAvailable() or not ctx or not ctx.isEnemy then
        return nil
    end
    local pIntel = ctx.fullName and HHAdapter.GetPlayerIntel(ctx.fullName) or nil
    local fSum = ctx.surname and HHAdapter.GetFamilyWantedSummary(ctx.surname) or nil
    if not pIntel and not fSum then return nil end

    local isWanted = (pIntel and pIntel.isWanted) or (fSum and fSum.isWanted) or false
    local rank = (pIntel and pIntel.rank) or (fSum and fSum.highestRank) or nil
    local rankLabel = (pIntel and pIntel.rankLabel) or (fSum and fSum.highestRankLabel) or nil
    local showInTooltip = FamilyLineAPI.GetExtensionSetting("headhunter", "showTooltip", true) ~= false

    return {
        isWanted = isWanted,
        rank = rank,
        rankLabel = rankLabel,
        playerIntel = pIntel,
        familySummary = fSum,
        showInTooltip = showInTooltip,
    }
end)

-- Read-only Enemy Ledger Contributor (merged by Core/Reputation.lua)
FamilyLineAPI.RegisterEnemyLedgerContributor("headhunter", function(surnameKey, _nowTs)
    if not HHAdapter.IsAvailable() or not surnameKey then return nil end
    local hhSum = HHAdapter.GetFamilyWantedSummary(surnameKey)
    if not hhSum then return nil end

    local hhWeekly = (hhSum.weekly and hhSum.weekly.killsAgainstFaction) or 0
    local hhMonthlyOnly = math.max(0, ((hhSum.monthly and hhSum.monthly.killsAgainstFaction) or 0) - hhWeekly)
    local scoreDelta = math.min(280, hhWeekly * 18 + hhMonthlyOnly * 8)
        + ((hhSum.weekly and (hhSum.weekly.killsAgainstMyHouse or 0) > 0) and math.min(100, hhSum.weekly.killsAgainstMyHouse * 10) or 0)
        + (hhSum.isWanted and (60 + ((hhSum.highestRankOrder or 1) * 20)) or 0)

    return {
        surname = hhSum.surname,
        scoreDelta = scoreDelta,
        tags = {
            Ganker = (hhSum.bullyCount or 0),
            Pack = (hhSum.packCount or 0),
        },
        weekly = hhSum.weekly,
        monthly = hhSum.monthly,
        allTime = hhSum.allTime,
        members = hhSum.members,
        uniqueReporters = (hhSum.totalReports or 0) > 0 and 1 or 0,
        hostileEvents = hhSum.totalReports or 0,
        latestTs = hhSum.lastSeenTs or 0,
    }
end, 10)

-- Enemy Catalog Provider (exposes HeadHunter-only surnames without SavedVariables bloat)
FamilyLineAPI.RegisterEnemyCatalogProvider("headhunter", {
    listSurnames = function()
        if not HHAdapter.IsAvailable() then return {} end
        local out = {}
        for sk in pairs(HHAdapter.GetAllFamilies()) do
            out[#out + 1] = sk
        end
        return out
    end,
    getMetadata = function(surnameKey)
        if not HHAdapter.IsAvailable() or not surnameKey then return nil end
        local hhSum = HHAdapter.GetFamilyWantedSummary(surnameKey)
        if not hhSum then return nil end
        return {
            isWanted = hhSum.isWanted,
            wantedRankOrder = hhSum.highestRankOrder or 0,
            wantedRank = hhSum.highestRankLabel,
            badgeText = hhSum.isWanted and "|cffff3333[WANTED]|r" or nil,
        }
    end,
}, 10)

-- Enemy Families filter: WANTED only
FamilyLineAPI.RegisterEnemyFilter({
    id = "wanted_only",
    extId = "headhunter",
    locKey = "ENEMIES_WANTED_OFF",
    activeLocKey = "ENEMIES_WANTED_ON",
    label = "WANTED: Off",
    activeLabel = "|cffff4444WANTED: On|r",
    order = 10,
    isAvailable = function()
        return HHAdapter.IsAvailable()
    end,
    predicate = function(entry)
        return entry and entry.isWanted == true
    end,
})

-- Enemy Families sort mode: WANTED rank/status first
FamilyLineAPI.RegisterEnemySortMode({
    id = "wanted",
    extId = "headhunter",
    locKey = "ENEMIES_SORT_WANTED",
    label = "WANTED",
    order = 40,
    isAvailable = function()
        return HHAdapter.IsAvailable()
    end,
    compare = function(a, b)
        local aWanted = a.isWanted and 1 or 0
        local bWanted = b.isWanted and 1 or 0
        if aWanted ~= bWanted then return aWanted > bWanted end
        local aRank = a.wantedRankOrder or 0
        local bRank = b.wantedRankOrder or 0
        if aRank ~= bRank then return aRank > bRank end
        local aScore = a.score or 0
        local bScore = b.score or 0
        if aScore ~= bScore then return aScore > bScore end
        return tostring(a.surname or "") < tostring(b.surname or "")
    end,
})

-- Dossier Section for opposite-faction families
FamilyLineAPI.RegisterDossierSection({
    id = "headhunter_intel",
    extId = "headhunter",
    title = "HeadHunter Intel",
    order = 10,
    shouldShow = function(ctx)
        return HHAdapter.IsAvailable() and ctx and ctx.isEnemy and ctx.surname ~= nil
    end,
    render = function(_, ctx)
        local fSum = HHAdapter.GetFamilyWantedSummary(ctx.surname)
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

-- Slash commands: /fl hh and /fl headhunter
local function HandleSlashCommand()
    local ok, reportsOrErr, families = HHExt.RunScan()
    if ok then
        local fmt = FamilyLineAPI.GetString("NET_HH_SCANNED", "HeadHunter indexed %d report(s) across %d family(s) (read-only).")
        FamilyLineAPI.Print(string.format(fmt, reportsOrErr or 0, families or 0))
    else
        local msg = FamilyLineAPI.GetString("NET_HH_UNAVAILABLE", "HeadHunter addon not loaded or HeadHunter_DB unavailable.")
        FamilyLineAPI.Warn(msg)
    end
end

FamilyLineAPI.RegisterSlashCommand("hh", {
    extId = "headhunter",
    usage = "/fl hh",
    helpText = "Refresh in-memory HeadHunter family index",
    handler = HandleSlashCommand,
})

FamilyLineAPI.RegisterSlashCommand("headhunter", {
    extId = "headhunter",
    usage = "/fl headhunter",
    helpText = "Refresh in-memory HeadHunter family index",
    handler = HandleSlashCommand,
})
