local _, ns = ...

local DB = {}
ns.DB = DB
DB._initialized = false

function DB.IsInitialized()
    return DB._initialized == true
end

DB.RETENTION_SECONDS = 35 * 86400        -- 35 days granular events (exact Weekly + Monthly)
DB.ENCOUNTER_TTL_SECONDS = 72 * 3600     -- 72 hours proof-of-encounter window
DB.MAX_PEERS = 200
DB.WEEK_SECONDS = 7 * 86400
DB.MONTH_SECONDS = 30 * 86400

local DEFAULT_SETTINGS = {
    language = "AUTO",
    debug = nil, -- Defaults to ns.isDevBuild (true locally, false in packaged releases)
    showUnverifiedTooltip = true,
    hideUnverifiedInChannel = false,
    monthlyMode = "ROLLING_30D",
    disabledExtensions = {},
    extensionSettings = {},
}

local function ApplyDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if target[k] == nil then
            if type(v) == "table" then
                target[k] = {}
                ApplyDefaults(target[k], v)
            else
                target[k] = v
            end
        end
    end
end

function DB.Init()
    local now = ns.Api.GetServerTime()

    FamilyLineDB = FamilyLineDB or {}
    local db = FamilyLineDB
    db.schemaVersion = db.schemaVersion or 1
    db.settings = db.settings or {}
    ApplyDefaults(db.settings, DEFAULT_SETTINGS)
    if db.settings.debug == nil then
        db.settings.debug = ns.isDevBuild and true or false
    end

    db.houses = db.houses or {}
    db.characters = db.characters or {}
    db.enemyFamilies = db.enemyFamilies or {}
    db.sameFactionRep = db.sameFactionRep or {}
    db.events = db.events or {}
    db.peers = db.peers or {}
    db.extensions = db.extensions or {}
    db.debugLog = db.debugLog or {}
    db.meta = db.meta or {}
    db.meta.createdAt = db.meta.createdAt or now
    db.meta.lastCompactionTs = db.meta.lastCompactionTs or 0
    db.meta.lastSyncTs = db.meta.lastSyncTs or 0

    FamilyLineCharDB = FamilyLineCharDB or {}
    local cdb = FamilyLineCharDB
    cdb.schemaVersion = cdb.schemaVersion or 1
    cdb.encounters = cdb.encounters or {}
    cdb.extensions = cdb.extensions or {}

    DB.Migrate(db, cdb)
    DB._initialized = true

    if ns.FlushPendingLogs then
        ns.FlushPendingLogs()
    end

    ns.debugMode = db.settings.debug and true or false
    if ns.Locale and ns.Locale.ApplySavedPreference then
        ns.Locale.ApplySavedPreference()
    end

    return db, cdb
end

function DB.Migrate(db, cdb)
    -- v1 -> v2: Move legacy in-core extension settings and per-char tables into namespaced extension containers.
    -- Must remain strictly idempotent.
    db.settings = db.settings or {}
    db.settings.disabledExtensions = db.settings.disabledExtensions or {}
    db.settings.extensionSettings = db.settings.extensionSettings or {}
    db.extensions = db.extensions or {}
    cdb.extensions = cdb.extensions or {}

    if (db.schemaVersion or 1) < 2 then
        if db.settings.showHeadhunterTooltip ~= nil or db.settings.shareHeadhunterToHouse ~= nil then
            db.settings.extensionSettings.headhunter = db.settings.extensionSettings.headhunter or {}
            local hhSet = db.settings.extensionSettings.headhunter
            if hhSet.showTooltip == nil and db.settings.showHeadhunterTooltip ~= nil then
                hhSet.showTooltip = db.settings.showHeadhunterTooltip and true or false
            end
            if hhSet.shareToHouse == nil and db.settings.shareHeadhunterToHouse ~= nil then
                hhSet.shareToHouse = db.settings.shareHeadhunterToHouse and true or false
            end
            db.settings.showHeadhunterTooltip = nil
            db.settings.shareHeadhunterToHouse = nil
        end
        db.schemaVersion = 2
    end

    if (cdb.schemaVersion or 1) < 2 then
        if type(cdb.questSync) == "table" and cdb.extensions.questsync == nil then
            cdb.extensions.questsync = cdb.questSync
            cdb.questSync = nil
        end
        if type(cdb.headhunter) == "table" and cdb.extensions.headhunter == nil then
            cdb.extensions.headhunter = cdb.headhunter
            cdb.headhunter = nil
        end
        cdb.schemaVersion = 2
    end

    if (db.schemaVersion or 0) < ns.SCHEMA_VERSION then
        db.schemaVersion = ns.SCHEMA_VERSION
    end
    if (cdb.schemaVersion or 0) < ns.SCHEMA_VERSION then
        cdb.schemaVersion = ns.SCHEMA_VERSION
    end
end

function DB.GetAccountDB()
    if not FamilyLineDB then
        DB.Init()
    end
    return FamilyLineDB
end

function DB.GetCharDB()
    if not FamilyLineCharDB then
        DB.Init()
    end
    return FamilyLineCharDB
end

function DB.GetSettings()
    return DB.GetAccountDB().settings
end

function DB.GetExtensionDB(extId)
    if type(extId) ~= "string" or extId == "" then return nil end
    local db = DB.GetAccountDB()
    db.extensions = db.extensions or {}
    db.extensions[extId] = db.extensions[extId] or {}
    return db.extensions[extId]
end

function DB.GetExtensionCharDB(extId)
    if type(extId) ~= "string" or extId == "" then return nil end
    local cdb = DB.GetCharDB()
    cdb.extensions = cdb.extensions or {}
    cdb.extensions[extId] = cdb.extensions[extId] or {}
    return cdb.extensions[extId]
end

function DB.EnsureEnemyFamily(surnameDisplay)
    local key = ns.Api.NormalizeSurnameKey(surnameDisplay)
    if not key then return nil, nil end
    local db = DB.GetAccountDB()
    local fam = db.enemyFamilies[key]
    if not fam then
        fam = {
            surnameKey = key,
            surname = surnameDisplay,
            score = 250, -- Neutral default
            tags = {},
            allTime = {
                killsAgainstFaction = 0,
                killsAgainstMyHouse = 0,
                deathsToFaction = 0,
                deathsToMyHouse = 0,
            },
            members = {},
            lastEventTs = 0,
        }
        db.enemyFamilies[key] = fam
    elseif not fam.allTime then
        fam.allTime = {
            killsAgainstFaction = 0,
            killsAgainstMyHouse = 0,
            deathsToFaction = 0,
            deathsToMyHouse = 0,
        }
    end
    return fam, key
end

-- Computes the timestamp of the most recent weekly reset.
-- Uses C_DateAndTime.GetSecondsUntilWeeklyReset() when live, with Tuesday 15:00 UTC fallback.
function DB.GetWeeklyResetTimestamp(nowTs)
    local now = nowTs or ns.Api.GetServerTime()
    if not nowTs and C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset then
        local ok, secsUntil = pcall(C_DateAndTime.GetSecondsUntilWeeklyReset)
        if ok and type(secsUntil) == "number" and secsUntil > 0 and secsUntil <= DB.WEEK_SECONDS then
            return (now + secsUntil) - DB.WEEK_SECONDS
        end
    end
    -- Deterministic UTC fallback: anchor 2024-01-02 15:00:00 UTC (Tuesday) = 1704207600
    local anchor = 1704207600
    local elapsed = now - anchor
    local weeks = math.floor(elapsed / DB.WEEK_SECONDS)
    return anchor + (weeks * DB.WEEK_SECONDS)
end

function DB.GetMonthlyWindowStart(nowTs)
    local now = nowTs or ns.Api.GetServerTime()
    return now - DB.MONTH_SECONDS
end

-- Folds granular events older than 35 days into All-Time aggregates and prunes stale encounters.
function DB.CompactEvents(nowTs)
    local now = nowTs or ns.Api.GetServerTime()
    local db = DB.GetAccountDB()
    local cdb = DB.GetCharDB()
    local cutoff = now - DB.RETENTION_SECONDS
    local compacted = 0

    for eventId, ev in pairs(db.events) do
        local ts = ev and ev.ts or 0
        if ts < cutoff then
            if ev.surname and (ev.kind == "PVP_KILL_BY_ENEMY" or ev.kind == "PVP_KILL_BY_US") then
                local fam = DB.EnsureEnemyFamily(ev.surname)
                if fam then
                    if ev.kind == "PVP_KILL_BY_ENEMY" then
                        fam.allTime.killsAgainstFaction = (fam.allTime.killsAgainstFaction or 0) + 1
                        if ev.againstMyHouse then
                            fam.allTime.killsAgainstMyHouse = (fam.allTime.killsAgainstMyHouse or 0) + 1
                        end
                    elseif ev.kind == "PVP_KILL_BY_US" then
                        fam.allTime.deathsToFaction = (fam.allTime.deathsToFaction or 0) + 1
                        if ev.againstMyHouse then
                            fam.allTime.deathsToMyHouse = (fam.allTime.deathsToMyHouse or 0) + 1
                        end
                    end
                end
            end
            db.events[eventId] = nil
            compacted = compacted + 1
        end
    end

    local prunedEncounters = 0
    local encCutoff = now - DB.ENCOUNTER_TTL_SECONDS
    for key, enc in pairs(cdb.encounters) do
        if not enc or (enc.ts or 0) < encCutoff then
            cdb.encounters[key] = nil
            prunedEncounters = prunedEncounters + 1
        end
    end

    db.meta.lastCompactionTs = now
    if ns.Reputation and ns.Reputation.InvalidateIndex then
        ns.Reputation.InvalidateIndex()
    end
    return {
        compactedEvents = compacted,
        prunedEncounters = prunedEncounters,
    }
end

function DB.GetCounts()
    local db = DB.GetAccountDB()
    local function countKeys(t)
        local n = 0
        for _ in pairs(t) do n = n + 1 end
        return n
    end
    return {
        houses = countKeys(db.houses),
        characters = countKeys(db.characters),
        enemyFamilies = countKeys(db.enemyFamilies),
        sameFactionRep = countKeys(db.sameFactionRep),
        events = countKeys(db.events),
        peers = countKeys(db.peers),
    }
end
