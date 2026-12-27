if not FamilyLineAPI or (FamilyLineAPI.API_VERSION or 1) < 2 then return end

local _, extNs = ...

local HHAdapter = {}
extNs.HeadhunterAdapter = HHAdapter

-- HeadHunter outlaw rank thresholds (verified from HeadHunter/Rules/Engine.lua)
HHAdapter.RANK_TIERS = {
    { min = 50, id = "deadoralive", label = "Dead or Alive", order = 5 },
    { min = 30, id = "mostwanted",  label = "Most Wanted",   order = 4 },
    { min = 20, id = "desperado",   label = "Desperado",     order = 3 },
    { min = 10, id = "outlaw",      label = "Outlaw",        order = 2 },
    { min = 5,  id = "ganker",      label = "Ganker",        order = 1 },
}

local BULLY_WINDOW_SECONDS = 10 * 86400
local DEFAULT_RETENTION_SECONDS = 90 * 86400

local indexCache = {
    builtAt = 0,
    players = {},   -- [compactKey] = playerIntel
    families = {},  -- [surnameKey] = familySummary
}

local function ComputeRank(kills)
    for i = 1, #HHAdapter.RANK_TIERS do
        local tier = HHAdapter.RANK_TIERS[i]
        if kills >= tier.min then
            return tier
        end
    end
    return nil
end

local function ExtractNameFromKey(rawKey)
    if type(rawKey) ~= "string" or rawKey == "" then return nil, nil, nil end
    -- HeadHunter keys can be "Given Family", "Given Family-Realm", or "guid:..."
    if rawKey:match("^guid:") then return nil, nil, nil end
    local first, surname = FamilyLineAPI.SplitFullName(rawKey)
    if not first or not surname then return nil, nil, nil end
    local full = FamilyLineAPI.BuildFullName(first, surname)
    return full, surname, FamilyLineAPI.CompactName(full)
end

local function GetKillerKeyFromReport(rep)
    if type(rep) ~= "table" then return nil end
    if type(rep.killer) == "string" then
        return rep.killer
    elseif type(rep.killer) == "table" then
        return rep.killer.key or rep.killer.name
    end
    return nil
end

local function GetVictimKeyFromReport(rep)
    if type(rep) ~= "table" then return nil end
    if type(rep.victim) == "string" then
        return rep.victim
    elseif type(rep.victim) == "table" then
        return rep.victim.key or rep.victim.name
    end
    return nil
end

local function GetKillerLevelFromReport(rep)
    if type(rep) == "table" and type(rep.killer) == "table" then
        return tonumber(rep.killer.level)
    end
    return nil
end

local function GetVictimLevelFromReport(rep)
    if type(rep) == "table" and type(rep.victim) == "table" then
        return tonumber(rep.victim.level)
    end
    return nil
end

local function CountAssists(rep)
    if type(rep) ~= "table" or type(rep.assists) ~= "table" then return 0 end
    local n = 0
    for _ in pairs(rep.assists) do n = n + 1 end
    return n
end

function HHAdapter.IsAvailable()
    local db = _G.HeadHunter_DB
    return type(db) == "table" and type(db.homes) == "table"
end

function HHAdapter.ClearIndex()
    indexCache = {
        builtAt = 0,
        players = {},
        families = {},
    }
end

-- Strictly read-only scan across all HeadHunter_DB.homes["forever|*"] tables
function HHAdapter.BuildIndex(nowTs)
    local now = nowTs or FamilyLineAPI.GetServerTime()
    local players = {}
    local families = {}

    if not HHAdapter.IsAvailable() then
        indexCache = { builtAt = now, players = players, families = families }
        return indexCache
    end

    local hhDb = _G.HeadHunter_DB
    local myFaction = nil
    local me = FamilyLineAPI.GetPlayerIdentity()
    if me then myFaction = me.faction end
    local myHouse = FamilyLineAPI.GetMyHouse()
    local myHouseId = myHouse and myHouse.houseId or nil
    local weekStart = FamilyLineAPI.GetWeeklyResetTimestamp(now)
    local monthStart = FamilyLineAPI.GetMonthlyWindowStart(now)

    local function EnsurePlayer(fullName, surname, compactKey)
        local p = players[compactKey]
        if not p then
            p = {
                fullName = fullName,
                surname = surname,
                surnameKey = FamilyLineAPI.NormalizeSurnameKey(surname),
                compactKey = compactKey,
                killCount = 0,
                bullyKills = 0,
                packKills = 0,
                duoKills = 0,
                activeBountyCopper = 0,
                activePosterCount = 0,
                lastZone = nil,
                lastSeenTs = 0,
                isWanted = false,
                rank = nil,
                rankLabel = nil,
                rankOrder = 0,
                badges = {},
            }
            players[compactKey] = p
        end
        return p
    end

    local function EnsureFamily(surname)
        local sk = FamilyLineAPI.NormalizeSurnameKey(surname)
        if not sk then return nil end
        local f = families[sk]
        if not f then
            f = {
                surname = surname,
                surnameKey = sk,
                isWanted = false,
                wantedCount = 0,
                highestRank = nil,
                highestRankLabel = nil,
                highestRankOrder = 0,
                wantedMembers = {},
                members = {},
                bullyCount = 0,
                packCount = 0,
                activeBounties = 0,
                totalReports = 0,
                lastSeenTs = 0,
                weekly = { killsAgainstFaction = 0, killsAgainstMyHouse = 0 },
                monthly = { killsAgainstFaction = 0, killsAgainstMyHouse = 0 },
                allTime = { killsAgainstFaction = 0, killsAgainstMyHouse = 0 },
            }
            families[sk] = f
        end
        return f
    end

    local areaNameCache = {}
    local function CachedAreaName(mapId)
        if not mapId then return nil end
        local cached = areaNameCache[mapId]
        if cached ~= nil then return cached or nil end
        local name = (_G.C_Map and _G.C_Map.GetAreaInfo and _G.C_Map.GetAreaInfo(mapId)) or nil
        areaNameCache[mapId] = name or false
        return name
    end

    for homeKey, home in pairs(hhDb.homes) do
        if type(home) == "table" and tostring(homeKey):match("^forever|") then
            -- 1. Single O(N) pass over death reports (zero disk duplication into FamilyLineDB!)
            if type(home.reports) == "table" then
                for _, rep in pairs(home.reports) do
                    if type(rep) == "table" then
                        local kRaw = GetKillerKeyFromReport(rep)
                        local full, surname, ck = ExtractNameFromKey(kRaw)
                        if full and surname and ck then
                            local vFaction = type(rep.victim) == "table" and rep.victim.faction or nil
                            if not myFaction or not vFaction or vFaction == myFaction then
                                local p = EnsurePlayer(full, surname, ck)
                                local ts = tonumber(rep.t) or 0
                                p.killCount = p.killCount + 1
                                if ts > p.lastSeenTs then
                                    p.lastSeenTs = ts
                                    if rep.mapID then
                                        p.lastZone = CachedAreaName(rep.mapID) or p.lastZone
                                    end
                                end

                                local kLvl = GetKillerLevelFromReport(rep)
                                local vLvl = GetVictimLevelFromReport(rep)
                                local isCoward = (rep.classification == "coward")
                                    or (kLvl and vLvl and kLvl > 0 and vLvl > 0 and (kLvl - vLvl) >= 6)
                                if isCoward and (now - ts) <= BULLY_WINDOW_SECONDS then
                                    p.bullyKills = p.bullyKills + 1
                                end

                                local assists = CountAssists(rep)
                                if assists >= 2 or rep.classification == "gang" then
                                    p.packKills = p.packKills + 1
                                elseif assists == 1 or rep.classification == "duo" then
                                    p.duoKills = p.duoKills + 1
                                end

                                local fam = EnsureFamily(surname)
                                if fam then
                                    fam.totalReports = fam.totalReports + 1
                                    if ts > fam.lastSeenTs then fam.lastSeenTs = ts end
                                    fam.members[ck] = {
                                        fullName = full,
                                        level = kLvl,
                                        lastZone = p.lastZone,
                                        lastSeenTs = p.lastSeenTs,
                                    }

                                    local vKey = GetVictimKeyFromReport(rep)
                                    local againstHouse = (myHouseId and vKey and FamilyLineAPI.IsVerifiedMember(myHouseId, vKey)) and true or false
                                    fam.allTime.killsAgainstFaction = fam.allTime.killsAgainstFaction + 1
                                    if againstHouse then fam.allTime.killsAgainstMyHouse = fam.allTime.killsAgainstMyHouse + 1 end
                                    if ts >= monthStart then
                                        fam.monthly.killsAgainstFaction = fam.monthly.killsAgainstFaction + 1
                                        if againstHouse then fam.monthly.killsAgainstMyHouse = fam.monthly.killsAgainstMyHouse + 1 end
                                    end
                                    if ts >= weekStart then
                                        fam.weekly.killsAgainstFaction = fam.weekly.killsAgainstFaction + 1
                                        if againstHouse then fam.weekly.killsAgainstMyHouse = fam.weekly.killsAgainstMyHouse + 1 end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            -- 2. Aggregate active bounty posters
            if type(home.posters) == "table" then
                for _, poster in pairs(home.posters) do
                    if type(poster) == "table" then
                        local untilTs = tonumber(poster["until"]) or 0
                        if untilTs == 0 or untilTs > now then
                            local full, surname, ck = ExtractNameFromKey(poster.target)
                            if full and surname and ck then
                                local p = EnsurePlayer(full, surname, ck)
                                p.activePosterCount = p.activePosterCount + 1
                                p.activeBountyCopper = p.activeBountyCopper + (tonumber(poster.gold) or 0)
                                local fam = EnsureFamily(surname)
                                if fam then
                                    fam.activeBounties = fam.activeBounties + 1
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- 3. Finalize outlaw ranks, badges & family WANTED rollups
    for _, p in pairs(players) do
        local tier = ComputeRank(p.killCount)
        if tier then
            p.isWanted = true
            p.rank = tier.id
            p.rankLabel = tier.label
            p.rankOrder = tier.order
        elseif p.activePosterCount > 0 then
            p.isWanted = true
            p.rank = "bounty"
            p.rankLabel = "Bounty Target"
            p.rankOrder = 1
        end

        if p.bullyKills > 0 then p.badges[#p.badges + 1] = "Bully" end
        if p.packKills > 0 then p.badges[#p.badges + 1] = "Pack" end
        if p.duoKills > 0 then p.badges[#p.badges + 1] = "Duo" end

        local fam = EnsureFamily(p.surname)
        if fam then
            if p.bullyKills > 0 then fam.bullyCount = fam.bullyCount + 1 end
            if p.packKills > 0 or p.duoKills > 0 then fam.packCount = fam.packCount + 1 end
            if p.isWanted then
                fam.isWanted = true
                fam.wantedCount = fam.wantedCount + 1
                fam.wantedMembers[#fam.wantedMembers + 1] = p
                if p.rankOrder > fam.highestRankOrder then
                    fam.highestRankOrder = p.rankOrder
                    fam.highestRank = p.rank
                    fam.highestRankLabel = p.rankLabel
                end
            end
        end
    end

    for _, fam in pairs(families) do
        table.sort(fam.wantedMembers, function(a, b)
            if a.killCount ~= b.killCount then return a.killCount > b.killCount end
            return a.fullName < b.fullName
        end)
    end

    indexCache = {
        builtAt = now,
        players = players,
        families = families,
    }
    return indexCache
end

function HHAdapter.GetPlayerIntel(fullName)
    if not HHAdapter.IsAvailable() or not fullName then return nil end
    local ck = FamilyLineAPI.CompactName(fullName)
    if not ck then return nil end
    return indexCache.players[ck]
end

function HHAdapter.GetFamilyWantedSummary(surname)
    if not HHAdapter.IsAvailable() or not surname then return nil end
    local sk = FamilyLineAPI.NormalizeSurnameKey(surname)
    if not sk then return nil end
    return indexCache.families[sk]
end

function HHAdapter.GetAllFamilies()
    if not HHAdapter.IsAvailable() then return {} end
    return indexCache.families
end

-- Returns normalized HeadHunter death reports newer than sinceTs (strictly read-only)
function HHAdapter.CollectReportsSince(sinceTs, nowTs)
    local out = {}
    if not HHAdapter.IsAvailable() then return out end

    local now = nowTs or FamilyLineAPI.GetServerTime()
    local cutoff = math.max(tonumber(sinceTs) or 0, now - DEFAULT_RETENTION_SECONDS)
    local myFaction = nil
    local me = FamilyLineAPI.GetPlayerIdentity()
    if me then myFaction = me.faction end

    for homeKey, home in pairs(_G.HeadHunter_DB.homes) do
        if type(home) == "table" and tostring(homeKey):match("^forever|") and type(home.reports) == "table" then
            for reportId, rep in pairs(home.reports) do
                if type(rep) == "table" then
                    local ts = tonumber(rep.t) or 0
                    if ts > cutoff then
                        local kFull, surname, kCk = ExtractNameFromKey(GetKillerKeyFromReport(rep))
                        if kFull and surname and kCk then
                            local vFaction = type(rep.victim) == "table" and rep.victim.faction or nil
                            if not myFaction or not vFaction or vFaction == myFaction then
                                local vFull = ExtractNameFromKey(GetVictimKeyFromReport(rep)) or tostring(GetVictimKeyFromReport(rep) or "Unknown")
                                local tags = {}
                                local kLvl = GetKillerLevelFromReport(rep)
                                local vLvl = GetVictimLevelFromReport(rep)
                                if rep.classification == "coward" or (kLvl and vLvl and kLvl > 0 and vLvl > 0 and (kLvl - vLvl) >= 6) then
                                    tags[#tags + 1] = "Ganker"
                                end
                                if CountAssists(rep) >= 1 or rep.classification == "gang" or rep.classification == "duo" then
                                    tags[#tags + 1] = "Pack"
                                end

                                out[#out + 1] = {
                                    externalEventId = "hh:" .. tostring(reportId),
                                    ts = ts,
                                    kind = "PVP_KILL_BY_ENEMY",
                                    surname = surname,
                                    killer = kFull,
                                    victim = vFull,
                                    tags = tags,
                                }
                            end
                        end
                    end
                end
            end
        end
    end

    table.sort(out, function(a, b) return a.ts < b.ts end)
    return out
end
