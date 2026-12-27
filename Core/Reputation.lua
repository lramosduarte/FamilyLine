local _, ns = ...

local Rep = {}
ns.Reputation = Rep

Rep.ENEMY_DEFAULT_SCORE = 250
Rep.ENEMY_TIERS = {
    { min = 0,   max = 149,  id = "PEACEFUL",      label = "Peaceful",         color = "ff44dd66" },
    { min = 150, max = 349,  id = "NEUTRAL",       label = "Neutral",          color = "ffcccccc" },
    { min = 350, max = 549,  id = "OPPORTUNISTIC", label = "Opportunistic",    color = "ffffcc44" },
    { min = 550, max = 749,  id = "HOSTILE",       label = "Hostile",          color = "ffff8833" },
    { min = 750, max = 899,  id = "AGGRESSIVE",    label = "Aggressive (KoS)", color = "ffff3333" },
    { min = 900, max = 1000, id = "NEMESIS",       label = "Nemesis",          color = "ffcc11ff" },
}

Rep.ALLY_TIERS = {
    { min = -1000, max = -600, id = "INFAMOUS",   label = "Infamous",   color = "ffff3333" },
    { min = -599,  max = -200, id = "DISTRUSTED", label = "Distrusted", color = "ffff8833" },
    { min = -199,  max = 199,  id = "NEUTRAL",    label = "Neutral",    color = "ffcccccc" },
    { min = 200,   max = 549,  id = "TRUSTED",    label = "Trusted",    color = "ff66dd88" },
    { min = 550,   max = 849,  id = "HONORED",    label = "Honored",    color = "ff33ccff" },
    { min = 850,   max = 1000, id = "REVERED",    label = "Revered",    color = "ffffd100" },
}

Rep.PVP_TAGS = {
    KoS = "Kill on Sight (KoS)",
    Ganker = "Low-Level Ganker",
    CorpseCamper = "Corpse Camper",
    Pack = "Zerg / Pack",
    FairDuelist = "Fair Duelist (1v1)",
    Peaceful = "Peaceful",
}

Rep.SOCIAL_TAGS = {
    HelpedWPvP = "Helped in WPvP",
    ReliableDungeon = "Reliable in Dungeons",
    FairTrader = "Fair Trader",
    Helpful = "Helpful",
    Griefer = "Griefer",
    NinjaLoot = "Ninja Loot",
    Leaver = "Leaver",
    Toxic = "Toxic",
}

local PVP_TAG_WEIGHTS = {
    KoS = 25,
    Ganker = 25,
    CorpseCamper = 30,
    Pack = 12,
    FairDuelist = 5,
    Peaceful = -30,
}

local RATE_WINDOW_SECONDS = 300 -- 5 minutes
local MAX_REPORTS_PER_WINDOW = 10
local authorRateBuckets = {} -- [reporterCompactKey] = { ts1, ts2, ... }
local eventsBySurname = nil  -- lazy O(1) runtime index: [surnameKey] = { [eventId] = ev }

local function EnsureEventIndex()
    if eventsBySurname then return eventsBySurname end
    eventsBySurname = {}
    local db = ns.DB.GetAccountDB()
    for id, ev in pairs(db.events or {}) do
        local sk = ev.surnameKey or ns.Api.NormalizeSurnameKey(ev.surname)
        if sk then
            eventsBySurname[sk] = eventsBySurname[sk] or {}
            eventsBySurname[sk][id] = ev
        end
    end
    return eventsBySurname
end

function Rep.InvalidateIndex()
    eventsBySurname = nil
end

local function IndexEvent(id, ev)
    if not eventsBySurname then return end
    local sk = ev.surnameKey or ns.Api.NormalizeSurnameKey(ev.surname)
    if sk then
        eventsBySurname[sk] = eventsBySurname[sk] or {}
        eventsBySurname[sk][id] = ev
    end
end

local function Clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function Now(nowTs)
    return nowTs or ns.Api.GetServerTime()
end

local function CheckAuthorRateLimit(reporterKey, now)
    if not reporterKey or reporterKey == "" then return true end
    local bucket = authorRateBuckets[reporterKey]
    if not bucket then
        bucket = {}
        authorRateBuckets[reporterKey] = bucket
    end
    local cutoff = now - RATE_WINDOW_SECONDS
    local kept = {}
    for i = 1, #bucket do
        if bucket[i] >= cutoff then
            kept[#kept + 1] = bucket[i]
        end
    end
    authorRateBuckets[reporterKey] = kept
    if #kept >= MAX_REPORTS_PER_WINDOW then
        return false
    end
    kept[#kept + 1] = now
    return true
end

function Rep.ResetRateLimits()
    authorRateBuckets = {}
end

function Rep.GetEnemyTier(score)
    local s = Clamp(math.floor(tonumber(score) or Rep.ENEMY_DEFAULT_SCORE), 0, 1000)
    for i = 1, #Rep.ENEMY_TIERS do
        local t = Rep.ENEMY_TIERS[i]
        if s >= t.min and s <= t.max then
            return t
        end
    end
    return Rep.ENEMY_TIERS[2]
end

function Rep.GetSameFactionTier(score)
    local s = Clamp(math.floor(tonumber(score) or 0), -1000, 1000)
    for i = 1, #Rep.ALLY_TIERS do
        local t = Rep.ALLY_TIERS[i]
        if s >= t.min and s <= t.max then
            return t
        end
    end
    return Rep.ALLY_TIERS[3]
end

local function NormalizeTagList(tags, allowedMap)
    local out = {}
    if type(tags) ~= "table" then return out end
    local seen = {}
    for k, v in pairs(tags) do
        local tagName
        if type(k) == "number" and type(v) == "string" then
            tagName = v
        elseif type(k) == "string" and v then
            tagName = k
        end
        if tagName and allowedMap[tagName] and not seen[tagName] then
            seen[tagName] = true
            out[#out + 1] = tagName
        end
    end
    table.sort(out)
    return out
end

local function IsVictimInMyHouse(victimFullName)
    if not victimFullName or not ns.House then return false end
    local myHouse = ns.House.GetMyHouse()
    if not myHouse then return false end
    return ns.House.GetMember(myHouse, victimFullName) ~= nil
end

local function BuildDedupEventId(kind, victim, killerOrSurname, ts, bucketOffset)
    local bucket = math.floor(ts / 60) + (bucketOffset or 0)
    local vKey = ns.Api.CompactName(victim or "") or "unknown"
    local kKey = ns.Api.CompactName(killerOrSurname or "") or "unknown"
    local raw = string.format("FL_EV:%s:%s:%s:%d", tostring(kind), vKey, kKey, bucket)
    return ns.Crypto.SHA256(raw):sub(1, 20)
end

local function FindNearbyDuplicate(db, kind, victim, killerOrSurname, ts)
    for offset = -1, 1 do
        local candidateId = BuildDedupEventId(kind, victim, killerOrSurname, ts, offset)
        local existing = db.events[candidateId]
        if existing and math.abs((existing.ts or 0) - ts) <= 60 then
            return existing, candidateId
        end
    end
    return nil, nil
end

-- ============================================================
-- Opposite Faction (PvP Events, Deduplication, Score & Ledger)
-- ============================================================
function Rep.RecordPvPEvent(ev)
    if type(ev) ~= "table" then return false, "INVALID_EVENT" end
    local kind = ev.kind
    if kind ~= "PVP_KILL_BY_ENEMY" and kind ~= "PVP_KILL_BY_US" and kind ~= "PVP_TAG" then
        return false, "INVALID_KIND"
    end

    local surname = ev.surname
    if (not surname or surname == "") and ev.killer then
        local _, sur = ns.Api.SplitFullName(ev.killer)
        surname = sur
    end
    local surnameKey = ns.Api.NormalizeSurnameKey(surname)
    if not surnameKey then
        return false, "MISSING_SURNAME"
    end

    local ts = tonumber(ev.ts) or Now()
    local source = ev.source or "local"
    local me = ns.Api.SafeUnitIdentity("player")
    local reporter = ev.reporter or (me and me.fullName) or "Unknown"
    local reporterKey = ns.Api.CompactName(reporter) or "unknown"

    local db = ns.DB.GetAccountDB()
    local cleanTags = NormalizeTagList(ev.tags, Rep.PVP_TAGS)
    local dedupId = ev.externalEventId
    local existing = nil

    if dedupId and dedupId ~= "" then
        existing = db.events[dedupId]
    else
        local targetRef = ev.killer or surname
        local victimRef = ev.victim or ((kind == "PVP_KILL_BY_ENEMY") and reporter or targetRef)
        local nearby, nearbyId = FindNearbyDuplicate(db, kind, victimRef, targetRef, ts)
        if nearby then
            existing = nearby
            dedupId = nearbyId
        else
            dedupId = BuildDedupEventId(kind, victimRef, targetRef, ts, 0)
        end
    end

    if existing then
        -- Merge witness & tags without double-counting the kill
        existing.witnesses = existing.witnesses or {}
        existing.witnesses[reporterKey] = true
        if #cleanTags > 0 then
            existing.tags = existing.tags or {}
            local seen = {}
            for i = 1, #existing.tags do seen[existing.tags[i]] = true end
            for i = 1, #cleanTags do
                if not seen[cleanTags[i]] then
                    existing.tags[#existing.tags + 1] = cleanTags[i]
                end
            end
        end
        if ev.againstMyHouse then
            existing.againstMyHouse = true
        end
        if not ev.deferRecalc then
            Rep.RecalculateEnemyScore(surnameKey)
        end
        return false, "DUPLICATE", dedupId
    end

    -- Per-author rate cap for interactive / peer reports (skip for bulk read-only external adapters)
    local isExternalBulk = (ev.bypassRateCap == true) or (source ~= "local" and source ~= "peer")
    if not isExternalBulk and not CheckAuthorRateLimit(reporterKey, ts) then
        return false, "RATE_LIMITED"
    end

    local againstMyHouse = ev.againstMyHouse and true or false
    if not againstMyHouse and kind == "PVP_KILL_BY_ENEMY" and IsVictimInMyHouse(ev.victim or reporter) then
        againstMyHouse = true
    elseif not againstMyHouse and kind == "PVP_KILL_BY_US" and IsVictimInMyHouse(ev.killer or reporter) then
        againstMyHouse = true
    end

    local fam = ns.DB.EnsureEnemyFamily(surname)
    if ts > (fam.lastEventTs or 0) then
        fam.lastEventTs = ts
    end
    if ev.killer and kind ~= "PVP_KILL_BY_US" then
        local kCompact = ns.Api.CompactName(ev.killer)
        if kCompact then
            fam.members[kCompact] = fam.members[kCompact] or { fullName = ev.killer, lastSeenTs = ts }
            if ts > (fam.members[kCompact].lastSeenTs or 0) then
                fam.members[kCompact].lastSeenTs = ts
            end
        end
    end

    local record = {
        id = dedupId,
        ts = ts,
        kind = kind,
        source = source,
        surname = fam.surname,
        surnameKey = surnameKey,
        killer = ev.killer,
        victim = ev.victim,
        zone = ev.zone,
        reporter = reporter,
        reporterKey = reporterKey,
        againstMyHouse = againstMyHouse,
        tags = cleanTags,
        witnesses = { [reporterKey] = true },
    }
    db.events[dedupId] = record
    IndexEvent(dedupId, record)

    if not ev.deferRecalc then
        Rep.RecalculateEnemyScore(surnameKey)
    end
    ns.FireCallback("PVP_EVENT_RECORDED", record)
    return true, dedupId, record
end

function Rep.TagEnemyFamily(surname, tag, actorFullName, nowTs)
    if not Rep.PVP_TAGS[tag] then
        return false, "INVALID_TAG"
    end
    local ts = Now(nowTs)
    local me = ns.Api.SafeUnitIdentity("player")
    local reporter = actorFullName or (me and me.fullName) or "Unknown"
    local reporterKey = ns.Api.CompactName(reporter) or "unknown"
    local surnameKey = ns.Api.NormalizeSurnameKey(surname)
    if not surnameKey then return false, "MISSING_SURNAME" end

    -- 1 active direct tag vote per (reporter, surname, tag) using deterministic event ID
    local tagEventId = "tag:" .. surnameKey .. ":" .. reporterKey .. ":" .. tag
    local db = ns.DB.GetAccountDB()
    local fam = ns.DB.EnsureEnemyFamily(surname)
    if ts > (fam.lastEventTs or 0) then
        fam.lastEventTs = ts
    end

    db.events[tagEventId] = {
        id = tagEventId,
        ts = ts,
        kind = "PVP_TAG",
        source = "local",
        surname = fam.surname,
        surnameKey = surnameKey,
        reporter = reporter,
        reporterKey = reporterKey,
        tags = { tag },
        witnesses = { [reporterKey] = true },
    }
    IndexEvent(tagEventId, db.events[tagEventId])
    Rep.RecalculateEnemyScore(surnameKey, ts)
    ns.FireCallback("ENEMY_REPUTATION_UPDATED", surnameKey, fam)
    return true, tagEventId
end

local function CollectEnemyContributions(surnameKey, nowTs)
    local contribs = {}
    if not (ns.Ext and ns.Ext.GetEnemyLedgerContributors) then
        return contribs
    end
    local list = ns.Ext.GetEnemyLedgerContributors()
    for i = 1, #list do
        local c = list[i]
        local ok, res = pcall(c.fn, surnameKey, nowTs)
        if ok and type(res) == "table" then
            contribs[#contribs + 1] = { extId = c.extId, data = res }
        elseif not ok then
            ns.Warn("EnemyLedgerContributor error (" .. tostring(c.extId) .. "): " .. tostring(res))
        end
    end
    return contribs
end

function Rep.RecalculateEnemyScore(surnameKey, nowTs)
    local key = ns.Api.NormalizeSurnameKey(surnameKey)
    if not key then return Rep.ENEMY_DEFAULT_SCORE end
    local db = ns.DB.GetAccountDB()
    local fam = db.enemyFamilies[key]
    local now = Now(nowTs)
    local contribs = CollectEnemyContributions(key, now)
    if not fam and #contribs == 0 then return Rep.ENEMY_DEFAULT_SCORE end

    local score = Rep.ENEMY_DEFAULT_SCORE
    local tagReporters = {} -- [tag] = { [reporterKey] = true }
    local hostileEvents = 0
    local latestHostileTs = 0

    local idx = EnsureEventIndex()
    local famEvents = idx[key]
    if famEvents then
        for _, ev in pairs(famEvents) do
            local ageDays = math.max(0, (now - (ev.ts or now)) / 86400)
            local recencyWeight = (ageDays <= 7) and 1.0 or ((ageDays <= 21) and 0.7 or 0.45)

            if ev.kind == "PVP_KILL_BY_ENEMY" then
                hostileEvents = hostileEvents + 1
                if (ev.ts or 0) > latestHostileTs then latestHostileTs = ev.ts end
                score = score + (18 * recencyWeight)
                if ev.againstMyHouse then
                    score = score + (10 * recencyWeight)
                end
            end

            if type(ev.tags) == "table" then
                local rKey = ev.reporterKey or ns.Api.CompactName(ev.reporter or "") or "anon"
                for i = 1, #ev.tags do
                    local tg = ev.tags[i]
                    tagReporters[tg] = tagReporters[tg] or {}
                    tagReporters[tg][rKey] = true
                    if tg ~= "Peaceful" and (ev.ts or 0) > latestHostileTs then
                        latestHostileTs = ev.ts
                    end
                end
            end
        end
    end

    -- Merge read-only contributions from registered EnemyLedgerContributors
    local contribAllTimeKills = 0
    for i = 1, #contribs do
        local extId = contribs[i].extId
        local c = contribs[i].data
        if type(c.scoreDelta) == "number" then
            score = score + c.scoreDelta
        end
        if type(c.tags) == "table" then
            for tg, count in pairs(c.tags) do
                if type(count) == "number" and count > 0 then
                    tagReporters[tg] = tagReporters[tg] or {}
                    tagReporters[tg]["ext:" .. extId .. ":" .. tg] = true
                elseif count == true then
                    tagReporters[tg] = tagReporters[tg] or {}
                    tagReporters[tg]["ext:" .. extId .. ":" .. tg] = true
                end
            end
        end
        if type(c.hostileEvents) == "number" and c.hostileEvents > 0 then
            hostileEvents = hostileEvents + c.hostileEvents
        end
        if c.allTime and type(c.allTime.killsAgainstFaction) == "number" then
            contribAllTimeKills = contribAllTimeKills + c.allTime.killsAgainstFaction
        end
    end

    -- Apply unique-reporter tag weights & cache tag counts
    local tagCounts = {}
    for tg, reps in pairs(tagReporters) do
        local cnt = 0
        for _ in pairs(reps) do cnt = cnt + 1 end
        tagCounts[tg] = cnt
        local w = PVP_TAG_WEIGHTS[tg] or 0
        local delta = Clamp(cnt * w, -180, 240)
        score = score + delta
    end

    -- Historical All-Time memory (logarithmic so notorious families keep reputation)
    local histKills = ((fam and fam.allTime and fam.allTime.killsAgainstFaction) or 0) + contribAllTimeKills
    if histKills > 0 then
        score = score + math.min(150, math.floor(math.log(histKills + 1) * 32))
    end

    -- Gentle inactivity decay toward Neutral if no hostile events in 30+ days
    if fam and hostileEvents == 0 and latestHostileTs == 0 and fam.lastEventTs and fam.lastEventTs > 0 then
        local quietDays = (now - fam.lastEventTs) / 86400
        if quietDays > 30 then
            local factor = math.max(0.25, 1 - ((quietDays - 30) / 120))
            score = Rep.ENEMY_DEFAULT_SCORE + (score - Rep.ENEMY_DEFAULT_SCORE) * factor
        end
    end

    local finalScore = Clamp(math.floor(score + 0.5), 0, 1000)
    if fam then
        fam.score = finalScore
        fam.tags = tagCounts
    end
    return finalScore, tagCounts
end

function Rep.GetEnemyLedger(surname, nowTs)
    local key = ns.Api.NormalizeSurnameKey(surname)
    if not key then return nil end
    local db = ns.DB.GetAccountDB()
    local fam = db.enemyFamilies[key]
    local now = Now(nowTs)
    local contribs = CollectEnemyContributions(key, now)
    if not fam and #contribs == 0 then return nil end

    local weekStart = ns.DB.GetWeeklyResetTimestamp(now)
    local monthStart = ns.DB.GetMonthlyWindowStart(now)

    local weekly = {
        killsAgainstFaction = 0,
        killsAgainstMyHouse = 0,
        deathsToFaction = 0,
        deathsToMyHouse = 0,
    }
    local monthly = {
        killsAgainstFaction = 0,
        killsAgainstMyHouse = 0,
        deathsToFaction = 0,
        deathsToMyHouse = 0,
    }
    local allTime = {
        killsAgainstFaction = (fam and fam.allTime and fam.allTime.killsAgainstFaction) or 0,
        killsAgainstMyHouse = (fam and fam.allTime and fam.allTime.killsAgainstMyHouse) or 0,
        deathsToFaction = (fam and fam.allTime and fam.allTime.deathsToFaction) or 0,
        deathsToMyHouse = (fam and fam.allTime and fam.allTime.deathsToMyHouse) or 0,
    }

    local reporters = {}
    local mergedMembers = {}
    if fam and fam.members then
        for mk, m in pairs(fam.members) do
            mergedMembers[mk] = m
        end
    end

    local contribSurname = nil
    local latestEventTs = (fam and fam.lastEventTs) or 0

    for i = 1, #contribs do
        local extId = contribs[i].extId
        local c = contribs[i].data
        if not contribSurname and type(c.surname) == "string" and c.surname ~= "" then
            contribSurname = c.surname
        end
        if type(c.latestTs) == "number" and c.latestTs > latestEventTs then
            latestEventTs = c.latestTs
        end
        if type(c.uniqueReporters) == "number" and c.uniqueReporters > 0 then
            reporters["ext:" .. extId] = true
        end
        if type(c.weekly) == "table" then
            weekly.killsAgainstFaction = weekly.killsAgainstFaction + (c.weekly.killsAgainstFaction or 0)
            weekly.killsAgainstMyHouse = weekly.killsAgainstMyHouse + (c.weekly.killsAgainstMyHouse or 0)
            weekly.deathsToFaction = weekly.deathsToFaction + (c.weekly.deathsToFaction or 0)
            weekly.deathsToMyHouse = weekly.deathsToMyHouse + (c.weekly.deathsToMyHouse or 0)
        end
        if type(c.monthly) == "table" then
            monthly.killsAgainstFaction = monthly.killsAgainstFaction + (c.monthly.killsAgainstFaction or 0)
            monthly.killsAgainstMyHouse = monthly.killsAgainstMyHouse + (c.monthly.killsAgainstMyHouse or 0)
            monthly.deathsToFaction = monthly.deathsToFaction + (c.monthly.deathsToFaction or 0)
            monthly.deathsToMyHouse = monthly.deathsToMyHouse + (c.monthly.deathsToMyHouse or 0)
        end
        if type(c.allTime) == "table" then
            allTime.killsAgainstFaction = allTime.killsAgainstFaction + (c.allTime.killsAgainstFaction or 0)
            allTime.killsAgainstMyHouse = allTime.killsAgainstMyHouse + (c.allTime.killsAgainstMyHouse or 0)
            allTime.deathsToFaction = allTime.deathsToFaction + (c.allTime.deathsToFaction or 0)
            allTime.deathsToMyHouse = allTime.deathsToMyHouse + (c.allTime.deathsToMyHouse or 0)
        end
        if type(c.members) == "table" then
            for mk, m in pairs(c.members) do
                if not mergedMembers[mk] then
                    mergedMembers[mk] = m
                end
            end
        end
    end

    local idx = EnsureEventIndex()
    local famEvents = idx[key]
    if famEvents then
        for _, ev in pairs(famEvents) do
            if type(ev.witnesses) == "table" then
                for wk in pairs(ev.witnesses) do reporters[wk] = true end
            elseif ev.reporterKey then
                reporters[ev.reporterKey] = true
            end

            local ts = ev.ts or 0
            local function bump(win)
                if ev.kind == "PVP_KILL_BY_ENEMY" then
                    win.killsAgainstFaction = win.killsAgainstFaction + 1
                    if ev.againstMyHouse then
                        win.killsAgainstMyHouse = win.killsAgainstMyHouse + 1
                    end
                elseif ev.kind == "PVP_KILL_BY_US" then
                    win.deathsToFaction = win.deathsToFaction + 1
                    if ev.againstMyHouse then
                        win.deathsToMyHouse = win.deathsToMyHouse + 1
                    end
                end
            end

            bump(allTime)
            if ts >= monthStart then bump(monthly) end
            if ts >= weekStart then bump(weekly) end
        end
    end

    local uniqueReporters = 0
    for _ in pairs(reporters) do uniqueReporters = uniqueReporters + 1 end

    local score, tagCounts = Rep.RecalculateEnemyScore(key, now)
    local tier = Rep.GetEnemyTier(score)

    local topTags = {}
    for tg, cnt in pairs(tagCounts or {}) do
        if cnt > 0 then
            topTags[#topTags + 1] = { id = tg, label = Rep.PVP_TAGS[tg] or tg, count = cnt }
        end
    end
    table.sort(topTags, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.id < b.id
    end)

    return {
        surnameKey = key,
        surname = (fam and fam.surname) or contribSurname or surname,
        score = score,
        tier = tier,
        topTags = topTags,
        uniqueReporters = uniqueReporters,
        weekly = weekly,
        monthly = monthly,
        allTime = allTime,
        members = mergedMembers,
        lastEventTs = latestEventTs,
    }
end

-- ============================================================
-- Same Faction (Social Trust, 1-per-Author, Proof-of-Encounter)
-- ============================================================
local function HasEncounterWithTarget(targetKey, targetCharacterFullName, nowTs)
    if not ns.Tracker or not ns.Tracker.HasRecentEncounter then
        return true
    end
    if targetCharacterFullName and ns.Tracker.HasRecentEncounter(targetCharacterFullName, nowTs) then
        return true
    end
    if targetKey:match("^char:(.+)$") then
        local ck = targetKey:match("^char:(.+)$")
        return ns.Tracker.HasRecentEncounter(ck, nowTs)
    end
    -- For a verified House, having encountered ANY verified member of that House unlocks rating
    local house = ns.House and ns.House.GetHouse(targetKey)
    if house and house.members then
        for ck in pairs(house.members) do
            if ns.Tracker.HasRecentEncounter(ck, nowTs) then
                return true
            end
        end
    end
    return false
end

function Rep.RateSameFaction(targetKey, ratingOpts, actorFullName, bypassEncounterGate, nowTs)
    if type(targetKey) ~= "string" or targetKey == "" or type(ratingOpts) ~= "table" then
        return false, "INVALID_ARGUMENT"
    end

    local sentiment = tonumber(ratingOpts.sentiment)
    if sentiment ~= 1 and sentiment ~= 0 and sentiment ~= -1 then
        return false, "INVALID_SENTIMENT"
    end

    local now = Now(nowTs)
    local me = ns.Api.SafeUnitIdentity("player")
    local author = actorFullName or (me and me.fullName) or "Unknown"
    local authorKey = ns.Api.CompactName(author)
    if not authorKey then return false, "INVALID_AUTHOR" end

    -- Prevent rating your own House
    local myHouse = ns.House and ns.House.GetMyHouse()
    if myHouse and targetKey == myHouse.houseId and not actorFullName then
        return false, "CANNOT_RATE_OWN_HOUSE"
    end

    -- Proof-of-Encounter Gate (anti-brigading for local ratings)
    if not bypassEncounterGate then
        if not HasEncounterWithTarget(targetKey, ratingOpts.targetCharacterFullName, now) then
            return false, "NO_RECENT_ENCOUNTER"
        end
    end

    local db = ns.DB.GetAccountDB()
    local entry = db.sameFactionRep[targetKey]
    if not entry then
        entry = {
            targetKey = targetKey,
            score = 0,
            ratings = {},
            tags = {},
            lastEventTs = 0,
        }
        db.sameFactionRep[targetKey] = entry
    end

    -- Strictly 1 active rating per author (replaces previous rating)
    local cleanTags = NormalizeTagList(ratingOpts.tags, Rep.SOCIAL_TAGS)
    entry.ratings[authorKey] = {
        author = author,
        authorKey = authorKey,
        sentiment = sentiment,
        tags = cleanTags,
        ts = now,
    }
    if now > (entry.lastEventTs or 0) then
        entry.lastEventTs = now
    end

    Rep.RecalculateSameFactionScore(targetKey)
    ns.FireCallback("SAME_FACTION_REP_UPDATED", targetKey, entry)
    return true, entry
end

function Rep.RecalculateSameFactionScore(targetKey)
    local db = ns.DB.GetAccountDB()
    local entry = db.sameFactionRep[targetKey]
    if not entry then return 0 end

    local totalSentiment = 0
    local count = 0
    local tagCounts = {}

    for _, r in pairs(entry.ratings or {}) do
        count = count + 1
        totalSentiment = totalSentiment + (tonumber(r.sentiment) or 0)
        if type(r.tags) == "table" then
            for i = 1, #r.tags do
                local tg = r.tags[i]
                tagCounts[tg] = (tagCounts[tg] or 0) + 1
            end
        end
    end

    if count == 0 then
        entry.score = 0
        entry.tags = {}
        return 0
    end

    -- Bayesian / confidence damping: single player cannot push a House to +1000 or -1000 alone
    local avg = totalSentiment / count
    local confidence = count / (count + 2)
    entry.score = Clamp(math.floor(avg * confidence * 1000 + (avg >= 0 and 0.5 or -0.5)), -1000, 1000)
    entry.tags = tagCounts
    return entry.score
end

function Rep.GetSameFactionSummary(targetKey)
    if not targetKey then return nil end
    local db = ns.DB.GetAccountDB()
    local entry = db.sameFactionRep[targetKey]
    local score = entry and Rep.RecalculateSameFactionScore(targetKey) or 0
    local tier = Rep.GetSameFactionTier(score)

    local pos, neg, neu = 0, 0, 0
    local me = ns.Api.SafeUnitIdentity("player")
    local myKey = me and me.compactKey
    local myRating = nil

    if entry and entry.ratings then
        for ak, r in pairs(entry.ratings) do
            if r.sentiment == 1 then pos = pos + 1
            elseif r.sentiment == -1 then neg = neg + 1
            else neu = neu + 1 end
            if myKey and ak == myKey then
                myRating = r
            end
        end
    end

    local topTags = {}
    for tg, cnt in pairs((entry and entry.tags) or {}) do
        if cnt > 0 then
            topTags[#topTags + 1] = { id = tg, label = Rep.SOCIAL_TAGS[tg] or tg, count = cnt }
        end
    end
    table.sort(topTags, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.id < b.id
    end)

    local diplomacy = (ns.House and ns.House.GetDiplomacy) and ns.House.GetDiplomacy(targetKey) or "NEUTRAL"

    return {
        targetKey = targetKey,
        score = score,
        tier = tier,
        uniqueAuthors = pos + neg + neu,
        positiveCount = pos,
        negativeCount = neg,
        neutralCount = neu,
        topTags = topTags,
        diplomacy = diplomacy,
        myRating = myRating,
    }
end

-- Wire into ExtensionAPI's external PvP ingestion hook
ns._externalPvPIngestor = function(extId, event)
    local ev = {}
    for k, v in pairs(event) do ev[k] = v end
    ev.source = extId
    ev.bypassRateCap = true
    return Rep.RecordPvPEvent(ev)
end
