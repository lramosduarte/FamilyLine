local _, ns = ...

local Tracker = {}
ns.Tracker = Tracker

Tracker.HOSTILE_BUFFER_SECONDS = 15
Tracker.GANK_LEVEL_DELTA = 6

local recentHostiles = {} -- [compactKey] = { identity..., seenTs, inCombat, wasTarget }
local eventFrame = nil
local enabled = false

local function Now(nowTs)
    return nowTs or ns.Api.GetServerTime()
end

function Tracker.RecordEncounter(fullNameOrCompact, kind, nowTs)
    local key = ns.Api.CompactName(fullNameOrCompact)
    if not key then return false end
    local me = ns.Api.SafeUnitIdentity("player")
    if me and me.compactKey == key then
        return false
    end
    local cdb = ns.DB.GetCharDB()
    cdb.encounters[key] = {
        ts = Now(nowTs),
        kind = kind or "PROXIMITY",
    }
    return true
end

function Tracker.HasRecentEncounter(fullNameOrCompact, nowTs)
    local key = ns.Api.CompactName(fullNameOrCompact)
    if not key then return false end
    local cdb = ns.DB.GetCharDB()
    local enc = cdb.encounters and cdb.encounters[key]
    if not enc or not enc.ts then return false end
    local now = Now(nowTs)
    return (now - enc.ts) <= ns.DB.ENCOUNTER_TTL_SECONDS
end

local function PruneHostileBuffer(now)
    local cutoff = now - Tracker.HOSTILE_BUFFER_SECONDS
    for key, rec in pairs(recentHostiles) do
        if (rec.seenTs or 0) < cutoff then
            recentHostiles[key] = nil
        end
    end
end

function Tracker.GetRecentHostiles(nowTs)
    local now = Now(nowTs)
    PruneHostileBuffer(now)
    local list = {}
    for _, rec in pairs(recentHostiles) do
        list[#list + 1] = rec
    end
    table.sort(list, function(a, b)
        if a.inCombat ~= b.inCombat then return a.inCombat and not b.inCombat end
        if a.wasTarget ~= b.wasTarget then return a.wasTarget and not b.wasTarget end
        return (a.seenTs or 0) > (b.seenTs or 0)
    end)
    return list
end

function Tracker.ClearHostileBuffer()
    recentHostiles = {}
end

-- CLEU-free passive unit observation (12.0 Secret-Value safe)
function Tracker.ObserveUnit(unit, trigger, nowTs)
    local ident = ns.Api.SafeUnitIdentity(unit)
    if not ident or not ident.compactKey then
        return nil
    end

    local me = ns.Api.SafeUnitIdentity("player")
    if me and ident.compactKey == me.compactKey then
        return ident
    end

    local now = Now(nowTs)
    local zone = ns.Api.GetZoneText()
    local coords = ns.Api.GetPlayerCoords()
    local db = ns.DB.GetAccountDB()

    local charRec = db.characters[ident.compactKey] or {}
    charRec.fullName = ident.fullName
    charRec.firstName = ident.firstName
    charRec.surname = ident.surname
    charRec.faction = ident.faction
    charRec.class = ident.class
    charRec.level = ident.level or charRec.level
    charRec.guild = ident.guild or charRec.guild
    charRec.homeServerId = ident.homeServerId or charRec.homeServerId
    charRec.lastZone = zone or charRec.lastZone
    charRec.lastCoords = coords or charRec.lastCoords
    charRec.lastSeenTs = now
    db.characters[ident.compactKey] = charRec

    if ident.isEnemy then
        if ident.surname then
            local fam = ns.DB.EnsureEnemyFamily(ident.surname)
            if fam then
                fam.members[ident.compactKey] = {
                    fullName = ident.fullName,
                    class = ident.class,
                    level = ident.level,
                    guild = ident.guild,
                    lastZone = zone,
                    lastSeenTs = now,
                }
            end
        end

        -- Track nearby hostile players in rolling 15s buffer for death/kill correlation
        local prev = recentHostiles[ident.compactKey]
        recentHostiles[ident.compactKey] = {
            fullName = ident.fullName,
            firstName = ident.firstName,
            surname = ident.surname,
            compactKey = ident.compactKey,
            class = ident.class,
            level = ident.level,
            guild = ident.guild,
            zone = zone,
            inCombat = ident.inCombat or (prev and prev.inCombat) or false,
            wasTarget = (trigger == "PLAYER_TARGET_CHANGED") or (prev and prev.wasTarget) or false,
            seenTs = now,
        }
        PruneHostileBuffer(now)
    else
        -- Same-faction player: record proximity proof-of-encounter & online House presence
        Tracker.RecordEncounter(ident.fullName, "PROXIMITY", now)
        if ns.House then
            local myHouse = ns.House.GetMyHouse()
            if myHouse and ns.House.GetMember(myHouse, ident.fullName) then
                ns.House.MarkMemberOnline(ident.fullName, true)
            end
        end
    end

    ns.FireCallback("UNIT_OBSERVED", ident, trigger)
    return ident
end

function Tracker.ScanGroupRoster(nowTs)
    local now = Now(nowTs)
    local isRaid = ns.Api.IsInRaid()
    local count = ns.Api.GetNumGroupMembers()
    if count <= 0 then return 0 end

    local prefix = isRaid and "raid" or "party"
    local maxIdx = isRaid and count or math.max(0, count - 1)
    local recorded = 0
    for i = 1, maxIdx do
        local unit = prefix .. tostring(i)
        local ident = Tracker.ObserveUnit(unit, "GROUP_ROSTER_UPDATE", now)
        if ident and not ident.isEnemy then
            Tracker.RecordEncounter(ident.fullName, "GROUP", now)
            recorded = recorded + 1
        end
    end
    return recorded
end

function Tracker.OnTradeClosed(tradePartnerName, nowTs)
    local targetName = tradePartnerName
    if not targetName then
        local npc = ns.Api.SafeUnitIdentity("npc")
        targetName = npc and npc.fullName or nil
    end
    if targetName then
        Tracker.RecordEncounter(targetName, "TRADE", nowTs)
        return true
    end
    return false
end

-- Correlate our PvP kills via permitted honor/kill events (no CLEU)
function Tracker.OnHonorOrPvPKill(chatMsg, nowTs)
    local now = Now(nowTs)
    local suspect = nil

    -- Try extracting "FirstName Surname dies" from standard honor gain message if available
    if type(chatMsg) == "string" then
        local first, sur = chatMsg:match("^(%S+)%s+(%S+)%s+dies")
        if first and sur then
            local full = ns.Api.BuildFullName(first, sur)
            suspect = { fullName = full, surname = sur }
        end
    end

    if not suspect then
        local target = ns.Api.SafeUnitIdentity("target")
        if target and target.isEnemy and target.surname then
            suspect = target
        end
    end

    if not suspect then
        local hostiles = Tracker.GetRecentHostiles(now)
        if #hostiles > 0 then
            suspect = hostiles[1]
        end
    end

    if not suspect or not suspect.surname then
        return false, "NO_ENEMY_CORRELATED"
    end

    local me = ns.Api.SafeUnitIdentity("player")
    return ns.Reputation.RecordPvPEvent({
        ts = now,
        kind = "PVP_KILL_BY_US",
        source = "local",
        surname = suspect.surname,
        killer = me and me.fullName or "Player",
        victim = suspect.fullName,
        zone = ns.Api.GetZoneText(),
        reporter = me and me.fullName or nil,
    })
end

-- Correlate player death with recent hostile buffer -> fires PVP_DEATH_SUSPECTED for 1-click Toast
function Tracker.OnPlayerDead(nowTs)
    local now = Now(nowTs)
    local hostiles = Tracker.GetRecentHostiles(now)
    if #hostiles == 0 then
        return nil
    end

    local primary = hostiles[1]
    if not primary.surname then
        return nil
    end

    local me = ns.Api.SafeUnitIdentity("player")
    local myLevel = me and me.level or nil
    local isGanker = (primary.level and myLevel and primary.level > 0 and myLevel > 0 and (primary.level - myLevel) >= Tracker.GANK_LEVEL_DELTA) and true or false
    local isPack = (#hostiles >= 2)

    local ctx = {
        ts = now,
        primary = primary,
        suspects = hostiles,
        isGanker = isGanker,
        isPack = isPack,
        zone = primary.zone or ns.Api.GetZoneText(),
        victim = me and me.fullName or "Player",
    }

    ns.FireCallback("PVP_DEATH_SUSPECTED", ctx)
    return ctx
end

function Tracker.Enable()
    if enabled then return true end
    enabled = true
    eventFrame = CreateFrame("Frame")
    eventFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
    eventFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
    eventFrame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
    eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
    eventFrame:RegisterEvent("TRADE_CLOSED")
    eventFrame:RegisterEvent("CHAT_MSG_COMBAT_HONOR_GAIN")
    eventFrame:RegisterEvent("PLAYER_PVP_KILLS_CHANGED")
    eventFrame:RegisterEvent("PLAYER_DEAD")

    eventFrame:SetScript("OnEvent", function(_, event, arg1)
        if event == "NAME_PLATE_UNIT_ADDED" and arg1 then
            Tracker.ObserveUnit(arg1, event)
        elseif event == "PLAYER_TARGET_CHANGED" then
            Tracker.ObserveUnit("target", event)
        elseif event == "UPDATE_MOUSEOVER_UNIT" then
            Tracker.ObserveUnit("mouseover", event)
        elseif event == "GROUP_ROSTER_UPDATE" then
            Tracker.ScanGroupRoster()
        elseif event == "TRADE_CLOSED" then
            Tracker.OnTradeClosed()
        elseif event == "CHAT_MSG_COMBAT_HONOR_GAIN" then
            Tracker.OnHonorOrPvPKill(arg1)
        elseif event == "PLAYER_PVP_KILLS_CHANGED" then
            Tracker.OnHonorOrPvPKill(nil)
        elseif event == "PLAYER_DEAD" then
            Tracker.OnPlayerDead()
        end
    end)
    return true
end
