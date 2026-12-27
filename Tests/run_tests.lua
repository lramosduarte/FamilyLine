-- Offline LuaJIT test suite for FamilyLine (WoW: Forever 16001-16003)
-- Run: luajit Tests/run_tests.lua

local passed = 0
local failed = 0

local function Assert(cond, msg)
    if cond then
        passed = passed + 1
    else
        failed = failed + 1
        io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
    end
end

local function AssertEq(actual, expected, msg)
    if actual == expected then
        passed = passed + 1
    else
        failed = failed + 1
        io.stderr:write(string.format(
            "FAIL: %s (expected=%s, actual=%s)\n",
            tostring(msg),
            tostring(expected),
            tostring(actual)
        ))
    end
end

-- ============================================================
-- 1. Parse FamilyLine.toc & verify Lua syntax of every file
-- ============================================================
local function ParseTocFiles(tocPath)
    local f, err = io.open(tocPath, "r")
    assert(f, "Failed to open " .. tocPath .. ": " .. tostring(err))
    local files = {}
    for line in f:lines() do
        line = line:gsub("\r$", ""):match("^%s*(.-)%s*$")
        if line ~= "" and not line:match("^##") and not line:match("^#") then
            files[#files + 1] = line:gsub("\\", "/")
        end
    end
    f:close()
    return files
end

local tocFiles = ParseTocFiles("FamilyLine.toc")
Assert(#tocFiles >= 6, "TOC lists at least 6 Lua files")

for _, relPath in ipairs(tocFiles) do
    local chunk, err = loadfile(relPath)
    Assert(chunk ~= nil, "Syntax OK: " .. relPath .. (err and (" -> " .. err) or ""))
end

-- ============================================================
-- 2. Mock WoW: Forever 16001 runtime environment
-- ============================================================
local printedLines = {}
local origPrint = print
_G.print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do
        parts[i] = tostring(select(i, ...))
    end
    printedLines[#printedLines + 1] = table.concat(parts, " ")
end

local mockClock = 1798210000
_G.time = function() return mockClock end
_G.GetServerTime = function() return mockClock end
_G.GetTime = function() return mockClock end

local mockClientLocale = "enUS"
_G.GetLocale = function() return mockClientLocale end
_G.InCombatLockdown = function() return false end

_G.C_AddOns = {
    GetAddOnMetadata = function(name, field)
        if name == "FamilyLine" and field == "Version" then
            return "@project-version@"
        end
        return nil
    end,
}

-- Secret Value mock sentinel
local SECRET_TAG = {}
local function MakeSecret(raw)
    return { [SECRET_TAG] = true, raw = raw }
end

_G.issecretvalue = function(val)
    return type(val) == "table" and val[SECRET_TAG] == true
end

_G.canaccessvalue = function(val)
    return not _G.issecretvalue(val)
end

_G.issecrettable = function(val)
    return type(val) == "table" and val[SECRET_TAG] == true
end

-- Unit mocks (WoW: Forever dual-return UnitName / UnitFullName)
local mockUnits = {
    player = {
        exists = true,
        isPlayer = true,
        first = "Wolwexx",
        surname = "Bodock",
        guid = "Player-6934-0109BB13",
        class = "ROGUE",
        level = 60,
        faction = "Horde",
        guild = "Blood Pact",
        isEnemy = false,
        isFriend = true,
        isPvP = true,
        inCombat = false,
    },
    target = {
        exists = true,
        isPlayer = true,
        first = "Kaelen",
        surname = "Frost",
        guid = "Player-6798-0559D2D7",
        class = "MAGE",
        level = 58,
        faction = "Alliance",
        guild = "Frost Guard",
        isEnemy = true,
        isFriend = false,
        isPvP = true,
        inCombat = true,
    },
    secretTarget = {
        exists = true,
        isPlayer = true,
        first = MakeSecret("Hidden"),
        surname = MakeSecret("Enemy"),
        guid = MakeSecret("Player-6798-99999999"),
        class = "WARRIOR",
        level = MakeSecret(60),
        faction = "Alliance",
        guild = nil,
        isEnemy = true,
        isFriend = false,
        isPvP = true,
        inCombat = true,
    },
}

_G.UnitExists = function(u) return mockUnits[u] and mockUnits[u].exists or false end
_G.UnitIsPlayer = function(u) return mockUnits[u] and mockUnits[u].isPlayer or false end
_G.UnitName = function(u)
    local m = mockUnits[u]
    if not m then return nil, nil end
    return m.first, m.surname
end
_G.UnitFullName = function(u)
    local m = mockUnits[u]
    if not m then return nil, nil end
    return m.first, m.surname
end
_G.GetUnitName = function(u)
    local m = mockUnits[u]
    if not m then return nil end
    if _G.issecretvalue(m.first) then return m.first end
    return m.surname and (m.first .. " " .. m.surname) or m.first
end
_G.UnitGUID = function(u) return mockUnits[u] and mockUnits[u].guid or nil end
_G.UnitClass = function(u)
    local m = mockUnits[u]
    if not m then return nil, nil end
    return m.class, m.class
end
_G.UnitLevel = function(u) return mockUnits[u] and mockUnits[u].level or nil end
_G.UnitFactionGroup = function(u) return mockUnits[u] and mockUnits[u].faction or nil end
_G.GetGuildInfo = function(u) return mockUnits[u] and mockUnits[u].guild or nil end
_G.UnitIsEnemy = function(_, u) return mockUnits[u] and mockUnits[u].isEnemy or false end
_G.UnitIsFriend = function(_, u) return mockUnits[u] and mockUnits[u].isFriend or false end
_G.UnitIsPVP = function(u) return mockUnits[u] and mockUnits[u].isPvP or false end
_G.UnitAffectingCombat = function(u) return mockUnits[u] and mockUnits[u].inCombat or false end

-- Chat & SendAddonMessage mock (matching live WoW: Forever 16001 behavior!)
local registeredPrefixes = {}
local sentMessages = {}
local nextSendCode = 0

_G.C_ChatInfo = {
    -- Verified live on Forever 16001: returns true globally even while WHISPER works!
    AreOutgoingAddonChatMessagesRestricted = function() return true end,
    RegisterAddonMessagePrefix = function(prefix)
        registeredPrefixes[prefix] = true
        return 0
    end,
    SendAddonMessage = function(prefix, msg, chatType, target)
        sentMessages[#sentMessages + 1] = {
            prefix = prefix,
            msg = msg,
            chatType = chatType,
            target = target,
        }
        if chatType == "CHANNEL" then
            return 7
        end
        return nextSendCode
    end,
}

_G.C_Map = {
    GetAreaInfo = function(id)
        if id == 9 then return "Northshire Valley" end
        return nil
    end,
    GetBestMapForUnit = function(unit)
        if unit == "player" then return 1434 end
        return nil
    end,
    GetPlayerMapPosition = function(mapId, unit)
        if mapId == 1434 and unit == "player" then
            return {
                GetXY = function() return 0.342, 0.518 end,
            }
        end
        return nil
    end,
}

_G.GetRealZoneText = function() return "Stranglethorn Vale" end
_G.GetZoneText = function() return "Stranglethorn Vale" end

-- Custom channel & chat filter mocks
local joinedChannels = {}
local channelPasswords = {}
local sentChatMessages = {}
local chatFilters = {}
local chatFrameChannels = {}

_G.DEFAULT_CHAT_FRAME = {
    AddChannel = function(_, name)
        chatFrameChannels[name] = true
    end,
    RemoveChannel = function(_, name)
        chatFrameChannels[name] = nil
    end,
}

_G.JoinPermanentChannel = function(name, pass)
    joinedChannels[name] = { id = 4, name = name, pass = pass }
    return 0
end
_G.SetChannelPassword = function(name, pass)
    channelPasswords[name] = pass
end
_G.LeaveChannelByName = function(name)
    joinedChannels[name] = nil
end
_G.GetChannelName = function(name)
    local ch = joinedChannels[name]
    if ch then return ch.id, ch.name end
    return 0, nil
end
_G.SendChatMessage = function(msg, chatType, lang, target)
    sentChatMessages[#sentChatMessages + 1] = {
        msg = msg,
        chatType = chatType,
        lang = lang,
        target = target,
    }
end
_G.ChatFrame_AddMessageEventFilter = function(event, fn)
    chatFilters[event] = chatFilters[event] or {}
    chatFilters[event][#chatFilters[event] + 1] = fn
end

local pendingTimers = {}
_G.C_Timer = {
    After = function(delay, fn)
        pendingTimers[#pendingTimers + 1] = { delay = delay, fn = fn }
    end,
}

local function FlushTimers()
    local list = pendingTimers
    pendingTimers = {}
    for i = 1, #list do
        list[i].fn()
    end
end

local mockInRaid = false
local mockGroupCount = 0
_G.IsInRaid = function() return mockInRaid end
_G.IsInGroup = function() return mockGroupCount > 0 end
_G.GetNumGroupMembers = function() return mockGroupCount end

-- Minimal Frame & Event mock
local createdFrames = {}
_G.CreateFrame = function()
    local frame = {
        events = {},
        scripts = {},
    }
    function frame:RegisterEvent(ev) self.events[ev] = true end
    function frame:UnregisterEvent(ev) self.events[ev] = nil end
    function frame:SetScript(name, fn) self.scripts[name] = fn end
    function frame:Fire(ev, ...)
        if self.events[ev] and self.scripts.OnEvent then
            self.scripts.OnEvent(self, ev, ...)
        end
    end
    createdFrames[#createdFrames + 1] = frame
    return frame
end

_G.SlashCmdList = {}

-- Mock Menu.ModifyMenu & TooltipDataProcessor (WoW: Forever 16001)
local hookedMenuTags = {}
_G.Menu = {
    ModifyMenu = function(tag, fn)
        hookedMenuTags[tag] = fn
    end,
}

local tooltipPostCalls = {}
_G.Enum = { TooltipDataType = { Unit = 2 } }
_G.TooltipDataProcessor = {
    AddTooltipPostCall = function(dataType, fn)
        tooltipPostCalls[dataType] = fn
    end,
}

-- ============================================================
-- 3. Load all addon modules in exact .toc order
-- ============================================================
local ns = {}
for _, relPath in ipairs(tocFiles) do
    local chunk = assert(loadfile(relPath))
    chunk("FamilyLine", ns)
end

-- ============================================================
-- 4. Phase 1 Functional Tests
-- ============================================================

-- Test A: Init & Callback Bus
AssertEq(ns.name, "FamilyLine", "Init sets ns.name")
AssertEq(ns.ADDON_PREFIX, "FamLn1", "Init sets ADDON_PREFIX")
AssertEq(ns.version, "0.1.0", "Init resolves @project-version@ fallback")
AssertEq(ns.isDevBuild, true, "Unpackaged @project-version@ sets isDevBuild=true")
AssertEq(ns.debugMode, true, "Dev build defaults debugMode=true")

local cbHits = {}
local cbFn = function(a, b) cbHits[#cbHits + 1] = a .. ":" .. b end
Assert(ns.RegisterCallback("TEST_EVT", cbFn), "RegisterCallback succeeds")
AssertEq(ns.FireCallback("TEST_EVT", "hello", "world"), 1, "FireCallback invokes listener")
AssertEq(cbHits[1], "hello:world", "Callback received args")
Assert(ns.UnregisterCallback("TEST_EVT", cbFn), "UnregisterCallback succeeds")
AssertEq(ns.FireCallback("TEST_EVT", "x", "y"), 0, "Unregistered callback not invoked")

-- Test B: Locale system & satellite locale extension contract
AssertEq(ns.GetActiveLocale(), "enUS", "Default locale is enUS")
Assert(ns.L.ADDON_LOADED:find("WoW: Forever") ~= nil, "enUS string resolved")
AssertEq(ns.L.MISSING_KEY_XYZ, "MISSING_KEY_XYZ", "Unknown key falls back to key name")

local localeChangedCount = 0
ns.RegisterCallback("LOCALE_CHANGED", function() localeChangedCount = localeChangedCount + 1 end)
Assert(FamilyLineAPI.RegisterLocale("ptBR", "Português (Brasil)", {
    STATUS_NO_HOUSE = "Nenhuma",
}), "Satellite locale registers via FamilyLineAPI")
Assert(FamilyLineAPI.SetLanguage("ptBR"), "SetLanguage switches to ptBR")
AssertEq(FamilyLineAPI.GetActiveLocale(), "ptBR", "Active locale is ptBR")
AssertEq(ns.L.STATUS_NO_HOUSE, "Nenhuma", "Translated key returns ptBR string")
Assert(ns.L.HELP_HEADER:find("FamilyLine") ~= nil, "Untranslated key falls back to enUS")
Assert(localeChangedCount >= 2, "LOCALE_CHANGED callback fired on register and switch")
FamilyLineAPI.SetLanguage("AUTO")
AssertEq(FamilyLineAPI.GetActiveLocale(), "enUS", "AUTO reverts to client enUS")

-- Test C: ApiCompat surname handling, CompactName, Secret Values & SendAddonMessage
AssertEq(ns.Api.CompactName("Wolwexx Bodock"), "wolwexxbodock", "CompactName handles space")
AssertEq(ns.Api.CompactName("WolwexxBodock"), "wolwexxbodock", "CompactName handles spaceless")
AssertEq(ns.Api.CompactName("Wolwexx Bodock-SomeRealm"), "wolwexxbodock", "CompactName strips realm")
Assert(ns.Api.SameCharacter("Wolwexx Bodock", "wolwexxbodock-Realm"), "SameCharacter matches across formats")

local f1, s1 = ns.Api.SplitFullName("Orcäne Mage-Realm")
AssertEq(f1, "Orcäne", "SplitFullName extracts firstName")
AssertEq(s1, "Mage", "SplitFullName extracts surname")

local me = ns.Api.SafeUnitIdentity("player")
Assert(me ~= nil, "SafeUnitIdentity returns player")
AssertEq(me.fullName, "Wolwexx Bodock", "Player fullName built from dual-return")
AssertEq(me.surname, "Bodock", "Player surname extracted")
AssertEq(me.surnameKey, "bodock", "Player surnameKey normalized")
AssertEq(me.homeServerId, "6934", "Home server ID extracted from GUID")

local enemy = ns.Api.SafeUnitIdentity("target")
Assert(enemy ~= nil and enemy.isEnemy, "Enemy SafeUnitIdentity works")
AssertEq(enemy.fullName, "Kaelen Frost", "Enemy fullName works")
AssertEq(enemy.homeServerId, "6798", "Enemy homeServerId extracted")

local sec = ns.Api.SafeUnitIdentity("secretTarget")
AssertEq(sec, nil, "Secret Value unit identity returns nil cleanly without Lua error")
AssertEq(ns.Api.SafeString(MakeSecret("abc")), nil, "SafeString blocks Secret Value")
AssertEq(ns.Api.SafeNumber(MakeSecret(42)), nil, "SafeNumber blocks Secret Value")

-- SendAddonMessage must NOT be blocked by AreOutgoingAddonChatMessagesRestricted() == true
AssertEq(ns.Api.SendAddonMessage("FamLn1", "ping", "WHISPER", "Wolwexx Bodock"), 0, "WHISPER succeeds despite AreOutgoingAddonChatMessagesRestricted=true")
Assert(ns.Api.IsSendSuccess(0), "IsSendSuccess(0) is true")
AssertEq(ns.Api.SendAddonMessage("FamLn1", "x", "CHANNEL", 1), 7, "CHANNEL is disallowed locally and returns 7")
nextSendCode = 11
Assert(ns.Api.IsSendLockdown(ns.Api.SendAddonMessage("FamLn1", "x", "GUILD")), "Detects lockdown return code 11")
nextSendCode = 0

-- Test D: Bootstrap lifecycle & Database schema + 35-day compaction
for _, fr in ipairs(createdFrames) do
    fr:Fire("ADDON_LOADED", "FamilyLine")
end
Assert(registeredPrefixes["FamLn1"] == true, "ADDON_LOADED registers FamLn1 prefix")
Assert(FamilyLineDB ~= nil and FamilyLineDB.schemaVersion == 2, "FamilyLineDB initialized with schema v2")
Assert(FamilyLineCharDB ~= nil and FamilyLineCharDB.schemaVersion == 2, "FamilyLineCharDB initialized with schema v2")

-- Test v1 -> v2 idempotent DB migration for legacy SavedVariables
do
    local legDB = {
        schemaVersion = 1,
        settings = {
            showHeadhunterTooltip = false,
            shareHeadhunterToHouse = true,
        },
    }
    local legCharDB = {
        schemaVersion = 1,
        questSync = { lastRev = 5, memberSnapshots = { test = { rev = 1 } } },
        headhunter = { lastIngestedTs = 12345 },
    }
    ns.DB.Migrate(legDB, legCharDB)
    AssertEq(legDB.schemaVersion, 2, "DB.Migrate upgrades AccountDB v1 -> v2")
    AssertEq(legCharDB.schemaVersion, 2, "DB.Migrate upgrades CharDB v1 -> v2")
    AssertEq(legDB.settings.extensionSettings.headhunter.showTooltip, false, "Migrates showHeadhunterTooltip to extensionSettings.headhunter.showTooltip")
    AssertEq(legDB.settings.extensionSettings.headhunter.shareToHouse, true, "Migrates shareHeadhunterToHouse to extensionSettings.headhunter.shareToHouse")
    AssertEq(legDB.settings.showHeadhunterTooltip, nil, "Clears legacy showHeadhunterTooltip key")
    Assert(legCharDB.extensions.questsync ~= nil and legCharDB.extensions.questsync.lastRev == 5, "Migrates cdb.questSync into cdb.extensions.questsync")
    AssertEq(legCharDB.questSync, nil, "Clears legacy cdb.questSync key")
    Assert(legCharDB.extensions.headhunter ~= nil and legCharDB.extensions.headhunter.lastIngestedTs == 12345, "Migrates cdb.headhunter into cdb.extensions.headhunter")
    -- Re-running Migrate must be strictly idempotent
    ns.DB.Migrate(legDB, legCharDB)
    AssertEq(legDB.settings.extensionSettings.headhunter.showTooltip, false, "Second Migrate call preserves migrated settings idempotently")
end

-- Seed events: 1 old (>35d) and 1 recent (<35d) + 1 stale encounter (>72h)
local oldTs = mockClock - (40 * 86400)
local recentTs = mockClock - (2 * 86400)
FamilyLineDB.events["old_kill_1"] = {
    id = "old_kill_1",
    ts = oldTs,
    kind = "PVP_KILL_BY_ENEMY",
    surname = "Frost",
    againstMyHouse = true,
}
FamilyLineDB.events["old_death_1"] = {
    id = "old_death_1",
    ts = oldTs,
    kind = "PVP_KILL_BY_US",
    surname = "Frost",
    againstMyHouse = false,
}
FamilyLineDB.events["recent_kill_1"] = {
    id = "recent_kill_1",
    ts = recentTs,
    kind = "PVP_KILL_BY_ENEMY",
    surname = "Frost",
    againstMyHouse = false,
}
FamilyLineCharDB.encounters["staleplayer"] = { ts = mockClock - (80 * 3600), kind = "GROUP" }
FamilyLineCharDB.encounters["freshplayer"] = { ts = mockClock - (2 * 3600), kind = "TRADE" }

local compactRes = ns.DB.CompactEvents(mockClock)
AssertEq(compactRes.compactedEvents, 2, "Compacts exactly 2 events older than 35 days")
AssertEq(compactRes.prunedEncounters, 1, "Prunes 1 encounter older than 72 hours")
Assert(FamilyLineDB.events["old_kill_1"] == nil, "Old kill removed from raw events")
Assert(FamilyLineDB.events["recent_kill_1"] ~= nil, "Recent kill preserved in raw events")
Assert(FamilyLineCharDB.encounters["freshplayer"] ~= nil, "Fresh encounter preserved")

local frost = FamilyLineDB.enemyFamilies["frost"]
Assert(frost ~= nil, "Compaction creates/updates enemy family aggregate")
AssertEq(frost.allTime.killsAgainstFaction, 1, "Old enemy kill folded into allTime.killsAgainstFaction")
AssertEq(frost.allTime.killsAgainstMyHouse, 1, "Old enemy kill folded into allTime.killsAgainstMyHouse")
AssertEq(frost.allTime.deathsToFaction, 1, "Old enemy death folded into allTime.deathsToFaction")
AssertEq(frost.allTime.deathsToMyHouse, 0, "Non-house death not added to deathsToMyHouse")

local wkReset = ns.DB.GetWeeklyResetTimestamp(mockClock)
Assert(wkReset <= mockClock and (mockClock - wkReset) < ns.DB.WEEK_SECONDS, "Weekly reset timestamp is within [now-7d, now]")

-- Test E: ExtensionAPI v3 contracts, lifecycle, storage isolation, fault isolation & UI slot ordering
AssertEq(FamilyLineAPI.API_VERSION, 3, "FamilyLineAPI exports API_VERSION == 3")
local sampleEnableHits, sampleDisableHits = 0, 0
Assert(FamilyLineAPI.RegisterExtension("sample_ext", {
    name = "Sample Ext",
    version = "1.0.0",
    category = "utility",
    onEnable = function() sampleEnableHits = sampleEnableHits + 1 end,
    onDisable = function() sampleDisableHits = sampleDisableHits + 1 end,
}), "RegisterExtension succeeds")
AssertEq(FamilyLineAPI.GetExtensions()["sample_ext"].version, "1.0.0", "GetExtensions exposes registered extension")

-- Namespaced extension storage & settings
local sampleAccDB = FamilyLineAPI.GetExtensionDB("sample_ext")
local sampleCharDB = FamilyLineAPI.GetExtensionCharDB("sample_ext")
sampleAccDB.flag = "yes"
sampleCharDB.count = 3
AssertEq(FamilyLineDB.extensions.sample_ext.flag, "yes", "GetExtensionDB isolates account storage under FamilyLineDB.extensions")
AssertEq(FamilyLineCharDB.extensions.sample_ext.count, 3, "GetExtensionCharDB isolates char storage under FamilyLineCharDB.extensions")
Assert(FamilyLineAPI.RegisterSettingsOption({ extId = "sample_ext", key = "optA", label = "Sample Option", default = true }), "RegisterSettingsOption succeeds")
AssertEq(FamilyLineAPI.GetExtensionSetting("sample_ext", "optA"), true, "GetExtensionSetting returns registered default")
Assert(FamilyLineAPI.SetExtensionSetting("sample_ext", "optA", false), "SetExtensionSetting persists override")
AssertEq(FamilyLineAPI.GetExtensionSetting("sample_ext", "optA"), false, "GetExtensionSetting reads persisted override")

-- Reserved slash command protection & custom slash command dispatch
local okResSlash, errResSlash = FamilyLineAPI.RegisterSlashCommand("house", { extId = "sample_ext", handler = function() end })
AssertEq(okResSlash, false, "RegisterSlashCommand rejects reserved Core command 'house'")
AssertEq(errResSlash, "RESERVED_COMMAND", "Reserved slash collision returns RESERVED_COMMAND")
local customSlashArg = nil
Assert(FamilyLineAPI.RegisterSlashCommand("samplecmd", {
    extId = "sample_ext",
    usage = "/fl samplecmd <x>",
    helpText = "Sample extension command",
    handler = function(arg) customSlashArg = arg end,
}), "RegisterSlashCommand registers custom subcommand")
ns.Bootstrap.HandleSlashCommand("samplecmd hello")
AssertEq(customSlashArg, "hello", "Bootstrap dispatches custom extension slash command")

-- Fault-isolated EnemyLedgerContributor (throwing contributor must never break Core Reputation)
Assert(FamilyLineAPI.RegisterEnemyLedgerContributor("broken_contrib_test", function()
    error("simulated extension crash")
end, 999), "Registers throwing contributor for fault-isolation test")
local safeScore = ns.Reputation.RecalculateEnemyScore("Frost", mockClock)
Assert(type(safeScore) == "number", "Core Reputation stays resilient when an EnemyLedgerContributor throws")
-- Disable throwing contributor so subsequent tests stay quiet
FamilyLineAPI.RegisterExtension("broken_contrib_test", { name = "Broken Test", version = "0.0.1" })
FamilyLineAPI.SetExtensionEnabled("broken_contrib_test", false)

local receivedExtMsg = nil
Assert(FamilyLineAPI.RegisterSyncHandler("sample_ext", function(sender, msgType, payload)
    receivedExtMsg = sender .. "|" .. msgType .. "|" .. tostring(payload)
end), "RegisterSyncHandler succeeds")
Assert(ns.Ext.DispatchSyncMessage("sample_ext", "Wolwexx Bodock", "STATE", "ok"), "DispatchSyncMessage invokes handler")
AssertEq(receivedExtMsg, "Wolwexx Bodock|STATE|ok", "Sync handler received payload")

-- Toggle sample_ext via /fl ext disable|enable
ns.Bootstrap.HandleSlashCommand("ext disable sample_ext")
AssertEq(FamilyLineAPI.IsExtensionEnabled("sample_ext"), false, "/fl ext disable disables extension")
AssertEq(ns.Ext.DispatchSyncMessage("sample_ext", "Wolwexx Bodock", "STATE", "blocked"), false, "Disabled extension drops EXT sync messages")
AssertEq(ns.Ext.DispatchSlashCommand("samplecmd", "ignored"), false, "Disabled extension blocks slash command")
ns.Bootstrap.HandleSlashCommand("ext enable sample_ext")
AssertEq(FamilyLineAPI.IsExtensionEnabled("sample_ext"), true, "/fl ext enable re-enables extension")
Assert(sampleEnableHits >= 1, "onEnable lifecycle hook executed")
-- Cleanly disable sample_ext so Core-only checks stay clean
FamilyLineAPI.SetExtensionEnabled("sample_ext", false)

FamilyLineAPI.RegisterMainTab({ id = "tab_b", extId = "sample_ext", label = "B", order = 20 })
FamilyLineAPI.RegisterMainTab({ id = "tab_a", extId = "sample_ext", label = "A", order = 10 })
FamilyLineAPI.SetExtensionEnabled("sample_ext", true)
local tabs = FamilyLineAPI.GetMainTabs()
AssertEq(tabs[1].id, "tab_a", "Main tabs sorted by order (1st)")
AssertEq(tabs[2].id, "tab_b", "Main tabs sorted by order (2nd)")

FamilyLineAPI.RegisterDossierSection({ id = "sec_sample", extId = "sample_ext", title = "Sample", order = 5, render = function() end })
AssertEq(#FamilyLineAPI.GetDossierSections(), 1, "Dossier section registered")

local okIng1, evId1 = FamilyLineAPI.IngestExternalPvPEvent("sample_ext", {
    ts = recentTs,
    kind = "PVP_KILL_BY_ENEMY",
    surname = "Frost",
    killer = "Kaelen Frost",
    victim = "Wolwexx Bodock",
})
Assert(okIng1 == true and evId1 ~= nil, "First external PvP ingestion succeeds")
local okIng2, reason2 = FamilyLineAPI.IngestExternalPvPEvent("sample_ext", {
    ts = recentTs + 10, -- same 60s bucket
    kind = "PVP_KILL_BY_ENEMY",
    surname = "Frost",
    killer = "Kaelen Frost",
    victim = "Wolwexx Bodock",
})
AssertEq(okIng2, false, "Duplicate external PvP ingestion rejected")
AssertEq(reason2, "DUPLICATE", "Duplicate rejection returns DUPLICATE")

-- Test F: Slash commands & PLAYER_LOGIN
printedLines = {}
SlashCmdList["FAMILYLINE"]("status")
Assert(#printedLines >= 1 and printedLines[1]:find("Wolwexx Bodock") ~= nil, "/fl status outputs character identity")

printedLines = {}
SlashCmdList["FAMILYLINE"]("debug on")
AssertEq(ns.debugMode, true, "/fl debug on enables debugMode")
SlashCmdList["FAMILYLINE"]("debug off")
AssertEq(ns.debugMode, false, "/fl debug off disables debugMode")

for _, fr in ipairs(createdFrames) do
    fr:Fire("PLAYER_LOGIN")
end

-- Verify debugLog ring buffer persisted boot & command entries
Assert(type(FamilyLineDB.debugLog) == "table" and #FamilyLineDB.debugLog > 0, "debugLog records boot and command entries")
local foundBoot = false
for _, line in ipairs(FamilyLineDB.debugLog) do
    if line:find("%[BOOT%]") and line:find("Wolwexx Bodock") then
        foundBoot = true
        break
    end
end
Assert(foundBoot, "debugLog captured PLAYER_LOGIN boot diagnostics")

-- Verify ring buffer cap (200 max)
for i = 1, 220 do
    ns.RecordLog("TEST", "entry " .. i)
end
AssertEq(#FamilyLineDB.debugLog, 200, "debugLog ring buffer caps at 200 entries")

-- ============================================================
-- 5. Phase 2 Functional Tests (Crypto, House, ChatChannel)
-- ============================================================

-- Test G: Pure-Lua Crypto (NIST SHA-256, RFC HMAC-SHA256, Adler-32, Challenges & Signing)
AssertEq(
    ns.Crypto.SHA256(""),
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
    "SHA256 empty string matches NIST vector"
)
AssertEq(
    ns.Crypto.SHA256("abc"),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
    "SHA256 'abc' matches NIST vector"
)
AssertEq(
    ns.Crypto.SHA256("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
    "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
    "SHA256 multi-block matches NIST vector"
)
AssertEq(
    ns.Crypto.HMAC("key", "The quick brown fox jumps over the lazy dog"),
    "f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8",
    "HMAC-SHA256 matches reference vector"
)
AssertEq(ns.Crypto.Adler32Hex("Wikipedia"), "11e60398", "Adler32Hex matches Wikipedia vector")

local testHid = ns.Crypto.DeriveHouseId("Bodock", "deadbeef12345678")
Assert(testHid:match("^Bodock#[A-Z2-9][A-Z2-9][A-Z2-9][A-Z2-9]$") ~= nil, "DeriveHouseId format is Surname#4base32")
AssertEq(ns.Crypto.DeriveHouseId("bodock", "deadbeef12345678"):sub(-4), testHid:sub(-4), "DeriveHouseId code is case-insensitive on surname")

-- Test H: Founding House, Separate Houses, Verification, Kinship Relations & Policies
local myHouse, foundErr = ns.House.Found("House Bodock", "FamBodock", "secret99")
Assert(myHouse ~= nil and foundErr == nil, "Founding a House succeeds")
AssertEq(myHouse.surname, "Bodock", "House surname matches player surname")
AssertEq(myHouse.manifestVersion, 1, "Initial manifestVersion is 1")
Assert(ns.Crypto.VerifyManifestSignature(myHouse, ns.House.GetMySigningKey()), "Founded House manifest signature verifies")

local dupHouse, dupErr = ns.House.Found("Duplicate")
AssertEq(dupHouse, nil, "Cannot found a second House while already in one")
AssertEq(dupErr, "ALREADY_IN_HOUSE", "Duplicate founding returns ALREADY_IN_HOUSE")

-- Verify family member with kinship relation
local okV1, mem1 = ns.House.VerifyMember("Liana Bodock", {
    relation = "Sister",
    relatedTo = "Wolwexx Bodock",
})
Assert(okV1 == true and mem1 ~= nil, "Patriarch verifies Sister successfully")
AssertEq(mem1.relation, "Sister", "Kinship relation stored")
AssertEq(mem1.relatedTo, "Wolwexx Bodock", "Kinship relatedTo stored")
AssertEq(myHouse.manifestVersion, 2, "Manifest version incremented on verification")

-- Reject surname mismatch
local okMis, errMis = ns.House.VerifyMember("Kaelen Frost", { relation = "Brother" })
AssertEq(okMis, false, "Rejects member with different surname")
AssertEq(errMis, "SURNAME_MISMATCH", "Surname mismatch error code")

-- Verify policy: LEADERS_ONLY vs ANY_VERIFIED_MEMBER
local okUnauth, errUnauth = ns.House.VerifyMember("Marcus Bodock", { relation = "Brother" }, "Liana Bodock")
AssertEq(okUnauth, false, "Regular member cannot verify under LEADERS_ONLY")
AssertEq(errUnauth, "NOT_AUTHORIZED", "Returns NOT_AUTHORIZED under LEADERS_ONLY")

Assert(ns.House.SetVerifyPolicy(ns.House.VERIFY_POLICY.ANY_VERIFIED_MEMBER), "Patriarch enables ANY_VERIFIED_MEMBER policy")
local okByMem, mem2 = ns.House.VerifyMember("Marcus Bodock", {
    relation = "Brother",
    relatedTo = "Liana Bodock",
}, "Liana Bodock")
Assert(okByMem == true and mem2 ~= nil, "Verified member can verify newcomer under ANY_VERIFIED_MEMBER")
AssertEq(mem2.verifiedBy, "Liana Bodock", "Records actual verifier name")

-- Kinship relation update & role promotion
Assert(ns.House.SetMemberRelation("Marcus Bodock", "Son", "Wolwexx Bodock"), "SetMemberRelation updates kinship")
AssertEq(ns.House.GetMember(myHouse, "Marcus Bodock").relation, "Son", "Updated kinship persisted")
Assert(ns.House.SetMemberRole("Liana Bodock", ns.House.ROLE.ELDER), "Patriarch promotes member to ELDER")
AssertEq(ns.House.GetMember(myHouse, "Liana Bodock").role, "ELDER", "ELDER role persisted")

-- Multiple co-founders (PATRIARCH) allowed; last remaining Patriarch protected
local okDemoteLast, errDemoteLast = ns.House.SetMemberRole("Wolwexx Bodock", ns.House.ROLE.ELDER)
AssertEq(okDemoteLast, false, "Cannot demote the last remaining Patriarch")
AssertEq(errDemoteLast, "LAST_PATRIARCH", "Returns LAST_PATRIARCH")

Assert(ns.House.SetMemberRole("Liana Bodock", ns.House.ROLE.PATRIARCH), "Can promote co-founder to PATRIARCH")
AssertEq(ns.House.GetMember(myHouse, "Wolwexx Bodock").role, "PATRIARCH", "Original Patriarch remains PATRIARCH alongside co-founder")
AssertEq(ns.House.GetMember(myHouse, "Liana Bodock").role, "PATRIARCH", "Co-founder now has PATRIARCH role")
Assert(ns.House.SetMemberRole("Liana Bodock", ns.House.ROLE.ELDER), "Can demote extra Patriarch back to ELDER while another remains")

-- Password challenge join flows (APPROVAL and AUTO)
Assert(ns.House.SetHousePassword("myFamilyPass!", ns.House.JOIN_POLICY.PASSWORD_APPROVAL), "Sets House password with approval policy")
local badReq = ns.House.BuildPasswordJoinRequest(myHouse.houseId, "wrongPass", "Dorian Bodock", "nonce123")
local okBadPw, errBadPw = ns.House.HandlePasswordJoinRequest(badReq)
AssertEq(okBadPw, false, "Rejects wrong password challenge")
AssertEq(errBadPw, "INVALID_PASSWORD", "Returns INVALID_PASSWORD")

local goodReq = ns.House.BuildPasswordJoinRequest(myHouse.houseId, "myFamilyPass!", "Dorian Bodock", "nonce456")
local okGoodPw, statusGoodPw = ns.House.HandlePasswordJoinRequest(goodReq)
AssertEq(okGoodPw, true, "Accepts valid password challenge")
AssertEq(statusGoodPw, "PENDING_APPROVAL", "Queues applicant for approval under PASSWORD_APPROVAL")
local okApprove, approvedMem = ns.House.ApprovePendingRequest("Dorian Bodock", { relation = "Cousin" })
Assert(okApprove == true and approvedMem.relation == "Cousin", "Leader approves pending request with relation")

Assert(ns.House.SetHousePassword("autoPass99", ns.House.JOIN_POLICY.PASSWORD_AUTO), "Switches to PASSWORD_AUTO")
local autoReq = ns.House.BuildPasswordJoinRequest(myHouse.houseId, "autoPass99", "Talia Bodock", "nonce789")
local okAuto, statusAuto = ns.House.HandlePasswordJoinRequest(autoReq)
AssertEq(okAuto, true, "Auto-approves valid password under PASSWORD_AUTO")
AssertEq(statusAuto, "AUTO_APPROVED", "Returns AUTO_APPROVED")
Assert(ns.House.GetMember(myHouse, "Talia Bodock") ~= nil, "Auto-approved member is verified immediately")

-- Denied / Impostor & Verification State lookup
Assert(ns.House.MarkDenied("Fake Bodock", "Impostor"), "Leader marks namesake as DENIED")
local stVer, hidVer = ns.House.GetCharacterVerificationState("Liana Bodock")
AssertEq(stVer, ns.House.STATE.VERIFIED, "Verified member state is VERIFIED")
AssertEq(hidVer, myHouse.houseId, "Verified member returns houseId")
local stDen = ns.House.GetCharacterVerificationState("Fake Bodock")
AssertEq(stDen, ns.House.STATE.DENIED, "Denied namesake state is DENIED")
local stUnl = ns.House.GetCharacterVerificationState("Stranger Bodock")
AssertEq(stUnl, ns.House.STATE.UNLINKED, "Unknown namesake state is UNLINKED")

-- Separate House with the SAME surname ("Bodock") coexisting cleanly (Option B)
local otherKey = ns.Crypto.GenerateSecret("other_bodock_house")
local otherFp = ns.Crypto.DerivePublicFingerprint(otherKey)
local otherHid = ns.Crypto.DeriveHouseId("Bodock", otherFp)
local remoteManifest = {
    houseId = otherHid,
    surname = "Bodock",
    displayName = "Other Bodock Clan",
    founderKey = "otherbodock",
    founderName = "Other Bodock",
    pubFingerprint = otherFp,
    manifestVersion = 1,
    verifyPolicy = ns.House.VERIFY_POLICY.LEADERS_ONLY,
    joinPolicy = ns.House.JOIN_POLICY.INVITE_ONLY,
    channelName = "OtherBodock",
    members = {
        otherbodock = { fullName = "Other Bodock", role = "PATRIARCH", relation = "Founder" },
    },
    denied = {},
    diplomacy = {},
}
remoteManifest.signature = ns.Crypto.SignManifest(remoteManifest, otherKey)
local okRem, errRem = ns.House.ApplyRemoteManifest(remoteManifest, "Other Bodock", true)
Assert(okRem == true, "Remote separate House with same surname accepted: " .. tostring(errRem))
AssertEq(#ns.House.FindHousesBySurname("Bodock"), 2, "Two independent Bodock Houses coexist cleanly")

-- Diplomacy with the other House
Assert(ns.House.SetDiplomacy(otherHid, ns.House.DIPLOMACY.ALLIED), "Sets diplomacy to ALLIED")
AssertEq(ns.House.GetDiplomacy(otherHid), ns.House.DIPLOMACY.ALLIED, "Diplomacy returns ALLIED")

-- Zero-Trust Manifest Rejection Tests
local tampered = {}
for k, v in pairs(myHouse) do tampered[k] = v end
tampered.manifestVersion = myHouse.manifestVersion + 5
tampered.displayName = "Hacked House"
local okTamp, errTamp = ns.House.ApplyRemoteManifest(tampered, "Attacker Bodock", false)
AssertEq(okTamp, false, "Tampered own-House manifest rejected")
AssertEq(errTamp, "INVALID_SIGNATURE", "Returns INVALID_SIGNATURE on tampered own-House manifest")

local stale = {}
for k, v in pairs(remoteManifest) do stale[k] = v end
local okStale, errStale = ns.House.ApplyRemoteManifest(stale, "Other Bodock", true)
AssertEq(okStale, false, "Stale remote manifest rejected")
AssertEq(errStale, "STALE_VERSION", "Returns STALE_VERSION")

local forgedId = {}
for k, v in pairs(remoteManifest) do forgedId[k] = v end
forgedId.houseId = "Bodock#ZZZZ"
forgedId.manifestVersion = 2
local okForged, errForged = ns.House.ApplyRemoteManifest(forgedId, "Other Bodock", true)
AssertEq(okForged, false, "Forged houseId mismatch rejected")
AssertEq(errForged, "HOUSE_ID_MISMATCH", "Returns HOUSE_ID_MISMATCH")

local unauthUpdate = {}
for k, v in pairs(remoteManifest) do unauthUpdate[k] = v end
unauthUpdate.manifestVersion = 2
local okUnauthRem, errUnauthRem = ns.House.ApplyRemoteManifest(unauthUpdate, "Random Bodock", true)
AssertEq(okUnauthRem, false, "Direct update from unauthorized sender rejected")
AssertEq(errUnauthRem, "UNAUTHORIZED_SENDER", "Returns UNAUTHORIZED_SENDER")

-- ExtensionAPI House member helpers now return live House data
AssertEq(#FamilyLineAPI.GetVerifiedHouseMembers(), 5, "FamilyLineAPI.GetVerifiedHouseMembers returns all 5 verified members")

-- Test I: Family Chat Channel (auto-join, password restore, badges, impostor suppression, PvP SOS)
local okJoin, chId = ns.ChatChannel.JoinHouseChannel()
Assert(okJoin == true and chId == 4, "JoinHouseChannel joins native custom channel")
Assert(chatFrameChannels["FamBodock"] == true, "JoinHouseChannel subscribes DEFAULT_CHAT_FRAME to House channel")
AssertEq(channelPasswords["FamBodock"], "secret99", "Leader auto-restores custom channel password on join")

-- /fc quick family chat shortcut
SlashCmdList["FAMILYLINECHAT"]("Hello via /fc!")
AssertEq(sentChatMessages[#sentChatMessages].msg, "Hello via /fc!", "/fc sends message to House channel")
AssertEq(sentChatMessages[#sentChatMessages].target, 4, "/fc targets House channel ID")

Assert(ns.ChatChannel.InstallFilter(), "Installs CHAT_MSG_CHANNEL filter")
local supPat, msgPat = ns.ChatChannel.FilterMessage(nil, "CHAT_MSG_CHANNEL", "Hello fam!", "Wolwexx Bodock", nil, "4. FamBodock", nil, nil, nil, 4, "FamBodock")
AssertEq(supPat, false, "Patriarch message passes filter")
Assert(msgPat:find("%[Patriarch%]") and msgPat:find("Hello fam!"), "Patriarch badge prepended")

local supVer, msgVer = ns.ChatChannel.FilterMessage(nil, "CHAT_MSG_CHANNEL", "On my way!", "Liana Bodock", nil, "4. FamBodock", nil, nil, nil, 4, "FamBodock")
AssertEq(supVer, false, "Elder message passes filter")
Assert(msgVer:find("%[Elder%]"), "Elder badge prepended")
Assert(#FamilyLineAPI.GetOnlineHouseMembers() >= 2, "Speaking in House channel marks verified member online")

local supDen = ns.ChatChannel.FilterMessage(nil, "CHAT_MSG_CHANNEL", "Spam!", "Fake Bodock", nil, "4. FamBodock", nil, nil, nil, 4, "FamBodock")
AssertEq(supDen, true, "Denied impostor message suppressed in House channel")

local supOther = ns.ChatChannel.FilterMessage(nil, "CHAT_MSG_CHANNEL", "WTS wool", "Fake Bodock", nil, "1. Trade", nil, nil, nil, 1, "Trade")
AssertEq(supOther, false, "Filter never touches unrelated channels like Trade")

FamilyLineDB.settings.hideUnverifiedInChannel = true
local supStr = ns.ChatChannel.FilterMessage(nil, "CHAT_MSG_CHANNEL", "Who are you?", "Stranger Bodock", nil, "4. FamBodock", nil, nil, nil, 4, "FamBodock")
AssertEq(supStr, true, "Unverified namesake suppressed when hideUnverifiedInChannel=true")
FamilyLineDB.settings.hideUnverifiedInChannel = false

-- PvP SOS broadcast
local sosEventPayload = nil
ns.RegisterCallback("HOUSE_SOS_SENT", function(payload) sosEventPayload = payload end)
local okSos, sosText = ns.ChatChannel.SendSOS()
Assert(okSos == true, "SendSOS succeeds against enemy target")
Assert(sosText:find("%[SOS%]") and sosText:find("Kaelen Frost") and sosText:find("Stranglethorn Vale") and sosText:find("34.2, 51.8"), "SOS includes attacker, zone and coordinates")
AssertEq(sentChatMessages[#sentChatMessages].target, 4, "SOS sent to House custom channel ID")
Assert(sosEventPayload ~= nil and sosEventPayload.houseId == myHouse.houseId, "HOUSE_SOS_SENT callback fired for Allied relay")

-- Slash commands for Phase 2 (including rename & channel switch)
printedLines = {}
SlashCmdList["FAMILYLINE"]("house info")
Assert(#printedLines >= 2 and printedLines[1]:find("House Bodock") ~= nil, "/fl house info displays House roster")

local okRen, newDisplay = ns.House.Rename("Clan Bodock")
Assert(okRen == true and newDisplay == "Clan Bodock", "Patriarch can rename House displayName")
AssertEq(myHouse.displayName, "Clan Bodock", "Updated displayName persisted")
Assert(ns.Crypto.VerifyManifestSignature(myHouse, ns.House.GetMySigningKey()), "Manifest signature stays valid after rename")
local okRenUnauth, errRenUnauth = ns.House.Rename("Hacked", "Liana Bodock")
AssertEq(okRenUnauth, false, "Non-Patriarch cannot rename House")
AssertEq(errRenUnauth, "PATRIARCH_ONLY", "Rename returns PATRIARCH_ONLY for Elder")

SlashCmdList["FAMILYLINE"]("house channel FamBodockNew newpass42")
AssertEq(myHouse.channelName, "FamBodockNew", "/fl house channel updates channel name")
Assert(joinedChannels["FamBodock"] == nil, "Left previous House channel on switch")
Assert(joinedChannels["FamBodockNew"] ~= nil, "Joined new House channel on switch")
AssertEq(channelPasswords["FamBodockNew"], "newpass42", "Applied new password to switched House channel")

-- ============================================================
-- 6. Phase 3 Functional Tests (Reputation, Tracker, Toast)
-- ============================================================

-- Test J: Opposite Faction PvP Ledger (Weekly / Monthly / All-Time + Dedup + Rate Cap)
ns.Reputation.ResetRateLimits()
local tNow = mockClock
local tTwoDaysAgo = tNow - (2 * 86400)
local tFifteenDaysAgo = tNow - (15 * 86400)

-- Clear previous test events for clean ledger verification on a fresh surname "Vex"
local okP1, idP1 = ns.Reputation.RecordPvPEvent({
    ts = tTwoDaysAgo,
    kind = "PVP_KILL_BY_ENEMY",
    source = "local",
    surname = "Vex",
    killer = "Zara Vex",
    victim = "Liana Bodock", -- verified member of our House -> againstMyHouse = true!
    reporter = "Wolwexx Bodock",
    tags = { "Ganker", "KoS" },
})
Assert(okP1 == true and idP1 ~= nil, "Records recent PvP kill by enemy")

-- Same kill reported by another witness within 60s bucket -> deduplicated, witness merged
local okDup, dupCode = ns.Reputation.RecordPvPEvent({
    ts = tTwoDaysAgo + 25,
    kind = "PVP_KILL_BY_ENEMY",
    source = "peer",
    surname = "Vex",
    killer = "Zara Vex",
    victim = "Liana Bodock",
    reporter = "Marcus Bodock",
    tags = { "Pack" },
})
AssertEq(okDup, false, "Duplicate witness kill rejected from double counting")
AssertEq(dupCode, "DUPLICATE", "Returns DUPLICATE on same 60s kill bucket")

-- Add a 15-day-old kill (counts in Monthly & All-Time, NOT Weekly)
local okP2 = ns.Reputation.RecordPvPEvent({
    ts = tFifteenDaysAgo,
    kind = "PVP_KILL_BY_ENEMY",
    source = "peer",
    surname = "Vex",
    killer = "Dax Vex",
    victim = "Random Ally",
    reporter = "Random Ally",
})
Assert(okP2 == true, "Records 15-day-old kill for monthly window test")

-- Seed 5 compacted historical All-Time kills
local vexFam = ns.DB.EnsureEnemyFamily("Vex")
vexFam.allTime.killsAgainstFaction = 5
vexFam.allTime.killsAgainstMyHouse = 2

local vexLedger = ns.Reputation.GetEnemyLedger("Vex", tNow)
Assert(vexLedger ~= nil, "GetEnemyLedger returns Vex ledger")
AssertEq(vexLedger.weekly.killsAgainstFaction, 1, "Weekly counts only 2-day-old kill")
AssertEq(vexLedger.weekly.killsAgainstMyHouse, 1, "Weekly detects victim is in my House")
AssertEq(vexLedger.monthly.killsAgainstFaction, 2, "Monthly counts 2d + 15d kills")
AssertEq(vexLedger.allTime.killsAgainstFaction, 7, "All-Time sums 5 compacted + 2 active kills")
AssertEq(vexLedger.allTime.killsAgainstMyHouse, 3, "All-Time House kills sums 2 compacted + 1 active")
AssertEq(vexLedger.uniqueReporters, 3, "Tracks 3 unique witnesses/reporters")
Assert(vexLedger.score > 250, "Hostile kills and tags push enemy score above Neutral")

-- Tagging an enemy family as Peaceful lowers score
local okTagP = ns.Reputation.TagEnemyFamily("Zen", "Peaceful", "Wolwexx Bodock", tNow)
Assert(okTagP == true, "TagEnemyFamily accepts Peaceful tag")
local okTagP2 = ns.Reputation.TagEnemyFamily("Zen", "Peaceful", "Liana Bodock", tNow)
local okTagP3 = ns.Reputation.TagEnemyFamily("Zen", "Peaceful", "Marcus Bodock", tNow)
local okTagP4 = ns.Reputation.TagEnemyFamily("Zen", "Peaceful", "Dorian Bodock", tNow)
Assert(okTagP2 and okTagP3 and okTagP4, "Multiple unique reporters tag Peaceful")
local zenLedger = ns.Reputation.GetEnemyLedger("Zen", tNow)
AssertEq(zenLedger.tier.id, "PEACEFUL", "Peaceful tags push family into PEACEFUL tier")

-- Per-author rate cap (10 reports per 5 min for interactive/peer)
ns.Reputation.ResetRateLimits()
for i = 1, 10 do
    local okR = ns.Reputation.RecordPvPEvent({
        ts = tNow,
        kind = "PVP_KILL_BY_ENEMY",
        source = "peer",
        surname = "Spammer",
        killer = "Guy Spammer",
        victim = "Victim" .. i .. " One",
        reporter = "Flooder One",
    })
    Assert(okR == true, "Rate-cap allows report #" .. i)
end
local ok11, err11 = ns.Reputation.RecordPvPEvent({
    ts = tNow,
    kind = "PVP_KILL_BY_ENEMY",
    source = "peer",
    surname = "Spammer",
    killer = "Guy Spammer",
    victim = "Victim11 One",
    reporter = "Flooder One",
})
AssertEq(ok11, false, "11th interactive report in 5min is rate-limited")
AssertEq(err11, "RATE_LIMITED", "Returns RATE_LIMITED")

-- External bulk ingestion bypasses interactive 10-per-5min cap
local okBulk = FamilyLineAPI.IngestExternalPvPEvent("sample_ext", {
    ts = tNow,
    kind = "PVP_KILL_BY_ENEMY",
    surname = "Spammer",
    killer = "Guy Spammer",
    victim = "Victim99 One",
    reporter = "Flooder One",
})
Assert(okBulk == true, "External extension ingestion bypasses interactive rate cap")

-- Test K: Same-Faction Social Trust, Proof-of-Encounter Gate & 1-per-Author Anti-Brigading
local okOwn, errOwn = ns.Reputation.RateSameFaction(myHouse.houseId, { sentiment = 1 })
AssertEq(okOwn, false, "Cannot rate your own House")
AssertEq(errOwn, "CANNOT_RATE_OWN_HOUSE", "Returns CANNOT_RATE_OWN_HOUSE")

local okNoEnc, errNoEnc = ns.Reputation.RateSameFaction(otherHid, { sentiment = 1, tags = { "Helpful" } })
AssertEq(okNoEnc, false, "Local rating blocked without recent proof-of-encounter")
AssertEq(errNoEnc, "NO_RECENT_ENCOUNTER", "Returns NO_RECENT_ENCOUNTER")

-- Encounter a member of otherHid via trade -> unlocks rating!
Assert(ns.Tracker.OnTradeClosed("Other Bodock", tNow), "Trade records proof-of-encounter")
Assert(ns.Tracker.HasRecentEncounter("Other Bodock", tNow), "HasRecentEncounter returns true within 72h")

local okRate1 = ns.Reputation.RateSameFaction(otherHid, { sentiment = 1, tags = { "FairTrader", "Helpful" } }, nil, false, tNow)
Assert(okRate1 == true, "Same-faction rating succeeds after proof-of-encounter")
local sum1 = ns.Reputation.GetSameFactionSummary(otherHid)
Assert(sum1.score > 200 and sum1.score < 500, "Single positive vote is confidence-damped (cannot jump to +1000)")
AssertEq(sum1.tier.id, "TRUSTED", "Single positive vote yields TRUSTED tier")
AssertEq(sum1.diplomacy, ns.House.DIPLOMACY.ALLIED, "Same-faction summary reflects ALLIED diplomacy")

-- Same author rating again replaces previous rating (does NOT stack!)
Assert(ns.Reputation.RateSameFaction(otherHid, { sentiment = -1, tags = { "Leaver" } }, nil, false, tNow), "Author can update their own rating")
local sumReplaced = ns.Reputation.GetSameFactionSummary(otherHid)
AssertEq(sumReplaced.uniqueAuthors, 1, "Updated rating replaces previous rating (still 1 author)")
Assert(sumReplaced.score < 0, "Updated negative rating flips score negative")

-- Multiple unique synced authors push consensus cleanly to HONORED
ns.Reputation.RateSameFaction(otherHid, { sentiment = 1, tags = { "HelpedWPvP" } }, nil, false, tNow)
for i = 1, 5 do
    ns.Reputation.RateSameFaction(otherHid, { sentiment = 1, tags = { "HelpedWPvP" } }, "Ally" .. i .. " Test", true, tNow)
end
local sumMulti = ns.Reputation.GetSameFactionSummary(otherHid)
AssertEq(sumMulti.uniqueAuthors, 6, "Tracks 6 unique rating authors")
AssertEq(sumMulti.tier.id, "HONORED", "6 unanimous positive authors reach HONORED tier")

-- Test L: CLEU-Free Tracker (Secret-Value safe, Hostile Buffer, Honor Kill, Death Suspect -> Toast)
ns.Tracker.ClearHostileBuffer()
AssertEq(ns.Tracker.ObserveUnit("secretTarget", "NAME_PLATE_UNIT_ADDED", tNow), nil, "Tracker ignores Secret Value target cleanly")

-- Add a second high-level enemy to simulate a high-level Pack gank (level 60 vs 50)
mockUnits.player.level = 50
mockUnits.enemy2 = {
    exists = true,
    isPlayer = true,
    first = "Vorn",
    surname = "Frost",
    guid = "Player-6798-0559D2D9",
    class = "ROGUE",
    level = 60,
    faction = "Alliance",
    guild = "Frost Guard",
    isEnemy = true,
    isFriend = false,
    isPvP = true,
    inCombat = true,
}

Assert(ns.Tracker.ObserveUnit("target", "PLAYER_TARGET_CHANGED", tNow) ~= nil, "Observes enemy target Kaelen Frost")
Assert(ns.Tracker.ObserveUnit("enemy2", "NAME_PLATE_UNIT_ADDED", tNow) ~= nil, "Observes second hostile nameplate Vorn Frost")
AssertEq(#ns.Tracker.GetRecentHostiles(tNow), 2, "Rolling 15s hostile buffer tracks both enemies")
Assert(FamilyLineDB.enemyFamilies["frost"].members["kaelenfrost"] ~= nil, "Enemy character indexed under Frost family")

-- Honor kill correlation (PVP_KILL_BY_US)
local okKillUs = ns.Tracker.OnHonorOrPvPKill("Kaelen Frost dies, honorable kill Rank: Grunt", tNow + 1)
Assert(okKillUs == true, "OnHonorOrPvPKill logs PVP_KILL_BY_US from honor text")

-- Player death -> triggers PVP_DEATH_SUSPECTED -> Toast.Show -> 1-click Confirm("GANK")
local suspectedCtx = ns.Tracker.OnPlayerDead(tNow + 2)
Assert(suspectedCtx ~= nil, "OnPlayerDead correlates recent hostile suspect")
AssertEq(suspectedCtx.isGanker, true, "Detects high-level gank (Lv58/60 vs Lv50 >= 6 gap)")
AssertEq(suspectedCtx.isPack, true, "Detects Pack (2+ hostile suspects)")
Assert(ns.Toast.GetCurrentContext() ~= nil, "PVP_DEATH_SUSPECTED automatically opens 1-click Toast")

local okToastConfirm, toastEvId, toastRec = ns.Toast.Confirm("GANK")
Assert(okToastConfirm == true and toastEvId ~= nil, "1-click Toast Confirm('GANK') records enemy kill")
AssertEq(ns.Toast.GetCurrentContext(), nil, "Toast dismisses immediately after Confirm")
local hasGankerTag, hasPackTag = false, false
for _, tg in ipairs(toastRec.tags or {}) do
    if tg == "Ganker" then hasGankerTag = true end
    if tg == "Pack" then hasPackTag = true end
end
Assert(hasGankerTag and hasPackTag, "Toast auto-attaches Ganker and Pack tags on high-level pack gank")

-- Test Toast auto-dismiss via timer
ns.Toast.Show(suspectedCtx)
Assert(ns.Toast.GetCurrentContext() ~= nil, "Toast re-shown for auto-dismiss test")
FlushTimers()
AssertEq(ns.Toast.GetCurrentContext(), nil, "Toast auto-dismisses when 8s timer fires")

-- Restore player level & test Phase 3 slash commands
mockUnits.player.level = 60
printedLines = {}
SlashCmdList["FAMILYLINE"]("rep Frost")
Assert(#printedLines >= 1 and printedLines[1]:find("Frost Family") ~= nil, "/fl rep Frost prints enemy family ledger")

-- ============================================================
-- 7. Phase 4 Functional Tests (3-Ring P2P Mesh Sync)
-- ============================================================
do
-- Test M: Escaping, Envelope Framing, Adler-32 Tamper Check & Out-of-Order Chunk Reassembly
local tricky = "A|B;C=D,E:F#G%H"
AssertEq(ns.Sync.Unescape(ns.Sync.Escape(tricky)), tricky, "Escape/Unescape roundtrip preserves all delimiters")

local env = ns.Sync.PackEnvelope("HELLO", "1|deadbeef|12345|Bodock#AXM9|1")
local mType, mPay, mErr = ns.Sync.UnpackEnvelope(env)
AssertEq(mErr, nil, "Valid envelope unpacks without error")
AssertEq(mType, "HELLO", "UnpackEnvelope extracts msgType")
AssertEq(mPay, "1|deadbeef|12345|Bodock#AXM9|1", "UnpackEnvelope extracts payload")

local badEnv = env:sub(1, #env - 1) .. (env:sub(-1) == "a" and "b" or "a")
local _, _, badErr = ns.Sync.UnpackEnvelope(badEnv)
AssertEq(badErr, "BAD_CHECKSUM", "Tampered envelope rejected with BAD_CHECKSUM")

-- Multi-chunk splitting & out-of-order reassembly
local bigPayload = string.rep("Alpha|Beta;Gamma,", 35) -- > 500 bytes -> multiple 210B chunks
local bigEnv = ns.Sync.PackEnvelope("EXT", bigPayload)
local chunks, cErr = ns.Sync.ChunkEnvelope(bigEnv)
Assert(cErr == nil and chunks ~= nil and #chunks >= 3, "Large envelope splits into >= 3 chunks")
for i = 1, #chunks do
    Assert(#chunks[i] <= ns.Sync.CHUNK_SIZE, "Chunk #" .. i .. " respects 210-byte max size")
end

-- Feed chunks out of order (last, first, middle...)
local reOut, reDone = ns.Sync.ReassembleChunk("peerone", chunks[#chunks], tNow)
AssertEq(reDone, false, "First out-of-order chunk does not complete reassembly")
for i = 1, #chunks - 1 do
    reOut, reDone = ns.Sync.ReassembleChunk("peerone", chunks[i], tNow)
end
AssertEq(reDone, true, "All chunks received completes reassembly")
AssertEq(reOut, bigEnv, "Out-of-order reassembly reproduces exact original envelope")

-- Test N: Invariant enforcement (CHANNEL blocked) + Lockdown/Throttle Backoff
ns.Sync.ClearQueue()
local okChBlock, errChBlock = ns.Sync.Enqueue("CHANNEL", 1, "HELLO", "x")
AssertEq(okChBlock, false, "Sync.Enqueue refuses CHANNEL chatType")
AssertEq(errChBlock, "CHANNEL_BLOCKED", "Returns CHANNEL_BLOCKED")

sentMessages = {}
nextSendCode = 11 -- LOCKDOWN
ns.Sync.Enqueue("WHISPER", "Liana Bodock", "HELLO", "1|abcd|0||0")
local sentLock = ns.Sync.FlushQueue(tNow)
AssertEq(sentLock, 0, "Lockdown (11) halts flush and keeps item queued")
AssertEq(ns.Sync.GetQueueLength(), 1, "Failed lockdown item stays at head of queue")
Assert(ns.Sync.stats.lockdownBackoffs >= 1, "Lockdown backoff counter incremented")

nextSendCode = 0
local sentAfterBackoff = ns.Sync.FlushQueue(tNow + 15)
AssertEq(sentAfterBackoff, 1, "Queue resumes cleanly after lockdown backoff window")
AssertEq(ns.Sync.GetQueueLength(), 0, "Queue drained after successful retry")

-- Test O: End-to-End Incoming Wire Handling (House Manifest, PvP Event, Same-Faction Rating, SOS, EXT)
local syncKey = ns.Crypto.GenerateSecret("synced_house_key")
local syncFp = ns.Crypto.DerivePublicFingerprint(syncKey)
local syncHid = ns.Crypto.DeriveHouseId("Storm", syncFp)
local stormHouse = {
    houseId = syncHid,
    surname = "Storm",
    displayName = "House Storm",
    founderKey = "elenaStorm",
    founderName = "Elena Storm",
    pubFingerprint = syncFp,
    manifestVersion = 1,
    verifyPolicy = ns.House.VERIFY_POLICY.LEADERS_ONLY,
    joinPolicy = ns.House.JOIN_POLICY.INVITE_ONLY,
    channelName = "FamStorm",
    members = {
        elenastorm = { fullName = "Elena Storm", role = "PATRIARCH", relation = "Founder", verifiedBy = "Elena Storm", verifiedAt = tNow },
    },
    denied = {},
    diplomacy = {},
}
stormHouse.signature = ns.Crypto.SignManifest(stormHouse, syncKey)
local stormEnv = ns.Sync.PackEnvelope("HOUSE", ns.Sync.SerializeHouseManifest(stormHouse))
local stormChunks = ns.Sync.ChunkEnvelope(stormEnv)
for i = 1, #stormChunks do
    ns.Sync.OnAddonMessage(ns.ADDON_PREFIX, stormChunks[i], "WHISPER", "Elena Storm", tNow)
end
Assert(ns.House.GetHouse(syncHid) ~= nil, "Chunked HOUSE manifest over WHISPER applied to FamilyLineDB.houses")
AssertEq(ns.House.GetHouse(syncHid).displayName, "House Storm", "Synced House displayName matches")
Assert(FamilyLineDB.peers["elenastorm"] ~= nil, "Incoming sync message registers sender in Ring 3 peer cache")

-- Incoming PvP event over wire
local pvpSer = ns.Sync.SerializePvPEvent({
    id = "wire_pvp_001",
    ts = tNow - 120,
    kind = "PVP_KILL_BY_ENEMY",
    surname = "Darkfang",
    killer = "Rex Darkfang",
    victim = "Elena Storm",
    zone = "Tanaris",
    reporter = "Elena Storm",
    againstMyHouse = false,
    tags = { "KoS", "Ganker" },
})
ns.Sync.OnAddonMessage(ns.ADDON_PREFIX, ns.Sync.PackEnvelope("PVP", pvpSer), "WHISPER", "Elena Storm", tNow)
local dfLedger = ns.Reputation.GetEnemyLedger("Darkfang", tNow)
Assert(dfLedger ~= nil and dfLedger.weekly.killsAgainstFaction == 1, "Incoming PVP wire packet updates enemy family weekly ledger")

-- Incoming Same-Faction Rating over wire
local rateSer = ns.Sync.SerializeRating(syncHid, {
    author = "Elena Storm",
    sentiment = 1,
    ts = tNow,
    tags = { "ReliableDungeon", "Helpful" },
})
ns.Sync.OnAddonMessage(ns.ADDON_PREFIX, ns.Sync.PackEnvelope("RATE", rateSer), "WHISPER", "Elena Storm", tNow)
local stormRep = ns.Reputation.GetSameFactionSummary(syncHid)
Assert(stormRep ~= nil and stormRep.uniqueAuthors == 1 and stormRep.score > 0, "Incoming RATE wire packet updates same-faction trust")

-- Ring 1 Extension Sync Bus (SendToHouse -> WHISPER -> EXT handler dispatch)
local extReceived = nil
FamilyLineAPI.RegisterSyncHandler("questsync", function(sender, msgType, payload)
    extReceived = sender .. "|" .. msgType .. "|" .. payload
end)
ns.Sync.ClearQueue()
sentMessages = {}
ns.House.MarkMemberOnline("Liana Bodock", true)
local okExtSend, extCount = FamilyLineAPI.SendToHouse("questsync", "STATE", "rev=3;q=7:1/8")
Assert(okExtSend == true and extCount >= 1, "FamilyLineAPI.SendToHouse queues WHISPER EXT payload to online House members")
ns.Sync.FlushAllForTests(tNow + 20)
Assert(#sentMessages >= 1 and sentMessages[1].chatType == "WHISPER", "Ring 1 SendToHouse transmits over WHISPER")

-- Deliver that exact wire message on receiver side (simulating Liana sending back)
for i = 1, #sentMessages do
    ns.Sync.OnAddonMessage(ns.ADDON_PREFIX, sentMessages[i].msg, "WHISPER", "Liana Bodock", tNow + 20)
end
AssertEq(extReceived, "Liana Bodock|STATE|rev=3;q=7:1/8", "Extension sync handler received reassembled EXT payload")

-- Ring 1 Allied SOS Relay
ns.Sync.TouchPeer("Other Bodock", tNow)
ns.Sync.ClearQueue()
sentMessages = {}
local alliedRelayed = ns.Sync.RelaySOS({ houseId = myHouse.houseId, text = "[SOS] Test backup in STV!" })
Assert(alliedRelayed >= 1, "RelaySOS queues WHISPER SOS to known peer in ALLIED House")
ns.Sync.FlushAllForTests(tNow + 25)
local alliedSosHit = nil
ns.RegisterCallback("ALLIED_SOS_RECEIVED", function(hid, text, sender)
    alliedSosHit = hid .. "|" .. sender .. "|" .. text
end)
for i = 1, #sentMessages do
    ns.Sync.OnAddonMessage(ns.ADDON_PREFIX, sentMessages[i].msg, "WHISPER", "Other Bodock", tNow + 25)
end
Assert(alliedSosHit ~= nil and alliedSosHit:find("Test backup in STV") ~= nil, "Incoming Allied SOS triggers ALLIED_SOS_RECEIVED")

-- Anti-flood check: HeadHunter-sourced events excluded from SendDeltaToPeer
ns.Sync.ClearQueue()
sentMessages = {}
ns.Sync.SendDeltaToPeer("Elena Storm", 0)
ns.Sync.FlushAllForTests(tNow + 30)
local leakedHH = false
for i = 1, #sentMessages do
    if sentMessages[i].msg:find("Victim99") then
        leakedHH = true
    end
end
AssertEq(leakedHH, false, "HeadHunter-sourced events are NOT flooded over P2P delta sync")

-- Ring 3 Gossip Tick + Per-Peer Cooldown
ns.Sync.ClearQueue()
local okG1, peerG1 = ns.Sync.GossipTick(tNow + 1000)
Assert(okG1 == true and peerG1 ~= nil, "Ring 3 GossipTick selects eligible peer and sends HELLO")
-- Immediate second gossip tick after syncing all peers should respect 15m cooldown
for _, p in pairs(FamilyLineDB.peers) do p.lastSyncedTs = tNow + 1000 end
local okG2, errG2 = ns.Sync.GossipTick(tNow + 1060)
AssertEq(okG2, false, "Ring 3 GossipTick respects per-peer cooldown")
AssertEq(errG2, "NO_ELIGIBLE_PEER", "Returns NO_ELIGIBLE_PEER during cooldown")

-- /fl sync slash command
printedLines = {}
SlashCmdList["FAMILYLINE"]("sync")
Assert(#printedLines >= 1 and printedLines[1]:find("Sync triggered") ~= nil, "/fl sync triggers sync and prints network stats")
end

-- ============================================================
-- 8. Phase 5 Functional Tests (Tooltip, ContextMenu, Dossier, Ledger)
-- ============================================================
do
-- Test P: Minimal Tooltip (Enemy + WANTED external intel + Verified Ally + Denied + Unverified)
local enemyIdent = ns.Api.SafeUnitIdentity("target") -- Kaelen Frost
local enemyLines = ns.Tooltip.BuildLines(enemyIdent)
Assert(#enemyLines >= 1 and enemyLines[1].left:find("Frost Family") ~= nil, "Enemy tooltip shows Surname Family + Tier")
Assert(#enemyLines == 2 and enemyLines[2].left:find("Weekly kills:") ~= nil, "Enemy tooltip shows Weekly kills line")

-- External intel provider (simulating HeadHunter WANTED badge)
FamilyLineAPI.RegisterExternalIntelProvider("mock_hh", function(ident)
    if ident.surname == "Frost" then
        return { isWanted = true, rank = "Most Wanted" }
    end
end)
local wantedLines = ns.Tooltip.BuildLines(enemyIdent)
Assert(wantedLines[1].left:find("%[WANTED%]") ~= nil, "Enemy tooltip appends [WANTED] when external intel reports active outlaw")

local allyIdent = { fullName = "Other Bodock", firstName = "Other", surname = "Bodock", isEnemy = false, isFriend = true }
local allyLines = ns.Tooltip.BuildLines(allyIdent)
Assert(#allyLines >= 1 and allyLines[1].left:find("Verified %- Allied") ~= nil, "Allied verified House member tooltip shows [Verified - Allied]")

local deniedIdent = { fullName = "Fake Bodock", firstName = "Fake", surname = "Bodock", isEnemy = false, isFriend = true }
local deniedLines = ns.Tooltip.BuildLines(deniedIdent)
Assert(#deniedLines == 1 and deniedLines[1].left:find("%[Denied%]") ~= nil, "Denied namesake tooltip shows [Denied]")

local unlinkedIdent = { fullName = "Stranger Bodock", firstName = "Stranger", surname = "Bodock", isEnemy = false, isFriend = true }
local unlLines = ns.Tooltip.BuildLines(unlinkedIdent)
Assert(#unlLines == 1 and unlLines[1].left:find("Unverified") ~= nil, "Unlinked namesake tooltip shows (Unverified)")
FamilyLineDB.settings.showUnverifiedTooltip = false
AssertEq(#ns.Tooltip.BuildLines(unlinkedIdent), 0, "Unlinked tooltip hidden when showUnverifiedTooltip=false")
FamilyLineDB.settings.showUnverifiedTooltip = true

-- Test Q: ContextMenu (Menu.ModifyMenu on Enemy & Friendly targets -> opens Dossier)
Assert(hookedMenuTags["MENU_UNIT_ENEMY_PLAYER"] ~= nil, "ContextMenu hooks MENU_UNIT_ENEMY_PLAYER")
Assert(hookedMenuTags["MENU_UNIT_PLAYER"] ~= nil, "ContextMenu hooks MENU_UNIT_PLAYER")

local mockMenuButtons = {}
local mockRoot = {
    CreateDivider = function() end,
    CreateButton = function(_, label, onClick)
        mockMenuButtons[#mockMenuButtons + 1] = { label = label, onClick = onClick }
    end,
}
local okMenu = ns.ContextMenu.BuildMenuEntries("MENU_UNIT_ENEMY_PLAYER", mockRoot, { unit = "target" })
Assert(okMenu == true and #mockMenuButtons >= 1, "ContextMenu adds Inspect Family button on enemy player")
AssertEq(mockMenuButtons[1].label, "Inspect Family", "Button label is 'Inspect Family'")
mockMenuButtons[1].onClick()
local dossierVM = ns.DossierFrame.GetCurrentViewModel()
Assert(dossierVM ~= nil and dossierVM.surname == "Frost" and dossierVM.isEnemy == true, "Clicking Inspect Family opens enemy Family Dossier")
Assert(dossierVM.externalIntel["mock_hh"] ~= nil and dossierVM.externalIntel["mock_hh"].rank == "Most Wanted", "Enemy Dossier captures external intel providers")

-- Friendly House Dossier ViewModel
local allyVM = ns.DossierFrame.OpenForHouse(myHouse.houseId)
Assert(allyVM ~= nil and allyVM.isEnemy == false and allyVM.houseId == myHouse.houseId, "OpenForHouse builds friendly House Dossier")
AssertEq(#allyVM.members, 5, "Friendly House Dossier lists all 5 verified members with roles/kinship")

-- Test R: LedgerFrame queries (EnemyFamilies & SameFactionHouses filtering/sorting)
local enemyListW = ns.LedgerFrame.QueryEnemyFamilies("weekly", "")
Assert(#enemyListW >= 2, "QueryEnemyFamilies returns catalog of enemy surnames")
local enemyListFiltered = ns.LedgerFrame.QueryEnemyFamilies("allTime", "vex")
AssertEq(#enemyListFiltered, 1, "Enemy search filters cleanly by surname")
AssertEq(enemyListFiltered[1].kills, 7, "All-Time filter returns exact 7 kills for Vex")

local alliedOnly = ns.LedgerFrame.QuerySameFactionHouses("ALLIED", "")
AssertEq(#alliedOnly, 1, "Same-faction ALLIED filter returns only allied Houses")
AssertEq(alliedOnly[1].houseId, otherHid, "ALLIED filter returns Other Bodock Clan")
end

-- ============================================================
-- 9. Phase 8E Modular Satellite Extension Suites (Core-Only Check + HeadHunter + QuestSync + Diagrams)
-- ============================================================
local function LoadAddonFromToc(folderName, tocFileName)
    local tocPath = folderName .. "/" .. tocFileName
    local files = ParseTocFiles(tocPath)
    Assert(#files >= 1, tocPath .. " lists at least 1 Lua file")
    local extNs = {}
    for _, relFile in ipairs(files) do
        local fullPath = folderName .. "/" .. relFile
        local chunk, err = loadfile(fullPath)
        Assert(chunk ~= nil, "Syntax OK: " .. fullPath .. (err and (" -> " .. err) or ""))
        if chunk then
            chunk(folderName, extNs)
        end
    end
    return extNs, files
end

do
-- First verify Core-only multi-sort & pagination work with ZERO extensions loaded
-- (Disable sample_ext so only true Core tabs exist)
FamilyLineAPI.SetExtensionEnabled("sample_ext", false)
AssertEq(#FamilyLineAPI.GetMainTabs(), 0, "Core-only mode has zero extension tabs before loading satellite addons")

local byName = ns.LedgerFrame.QueryEnemyFamilies("allTime", "", nil, "name")
Assert(#byName >= 2 and byName[1].surname:lower() <= byName[2].surname:lower(), "Sort 'name' orders enemy families A-Z in Core-only mode")
local byRecent = ns.LedgerFrame.QueryEnemyFamilies("allTime", "", nil, "recent")
Assert(#byRecent >= 2 and byRecent[1].lastEventTs >= byRecent[2].lastEventTs, "Sort 'recent' orders enemy families by newest activity")
local byScore = ns.LedgerFrame.QueryEnemyFamilies("allTime", "", nil, "score")
Assert(#byScore >= 2 and byScore[1].score >= byScore[2].score, "Sort 'score' orders enemy families by highest aggression score")
local pg1 = ns.LedgerFrame.PaginateList(byName, 1, 1)
local pg2 = ns.LedgerFrame.PaginateList(byName, 2, 1)
AssertEq(#pg1.items, 1, "PaginateList page 1 returns exact pageSize items")
Assert(pg1.totalPages >= 2 and pg2.page == 2 and pg2.items[1].surname ~= pg1.items[1].surname, "PaginateList page 2 advances cleanly")

local extTestCtx = {
    Assert = Assert,
    AssertEq = AssertEq,
    ParseTocFiles = ParseTocFiles,
    LoadAddonFromToc = LoadAddonFromToc,
    coreNs = ns,
    myHouse = myHouse,
    tNow = tNow,
    FlushTimers = FlushTimers,
}

-- Run isolated satellite extension test suites (each loads via its own .toc + FamilyLineAPI v2 ONLY)
local hhTest = assert(loadfile("Tests/test_ext_headhunter.lua"))()
hhTest(extTestCtx)

local qsTest = assert(loadfile("Tests/test_ext_questsync.lua"))()
qsTest(extTestCtx)
end

-- ============================================================
-- 10. v0.2 Frente 1 Tests (Key Backup, Live Invite Popup, Password Wire Join)
-- ============================================================
do
-- House Key Backup / Restore + tamper rejection
local backupStr, bErr = ns.House.ExportKeyBackup()
Assert(backupStr ~= nil and bErr == nil and backupStr:match("^FLK1;"), "ExportKeyBackup generates FLK1 string with checksum")
local badBackup = backupStr:sub(1, #backupStr - 1) .. (backupStr:sub(-1) == "0" and "1" or "0")
local okBadB, errBadB = ns.House.ImportKeyBackup(badBackup)
AssertEq(okBadB, false, "Tampered House key backup rejected")
AssertEq(errBadB, "BAD_CHECKSUM", "Tampered backup returns BAD_CHECKSUM")

local origKey = FamilyLineCharDB.housePrivateKey
FamilyLineCharDB.housePrivateKey = nil
local okRest, restHid = ns.House.ImportKeyBackup(backupStr)
Assert(okRest == true and restHid == myHouse.houseId, "ImportKeyBackup restores House signing key")
AssertEq(FamilyLineCharDB.housePrivateKey, origKey, "Restored signing key matches original exactly")

-- End-to-end Live Invite over WHISPER -> InvitePopup -> Accept -> Verify + JOIN_ACK
ns.Sync.ClearQueue()
sentMessages = {}
local okInvSend, invObj = ns.Sync.SendHouseInvite("Sora Bodock", { relation = "Cousin", relatedTo = "Wolwexx Bodock" })
Assert(okInvSend == true and invObj ~= nil, "SendHouseInvite queues WHISPER INVITE")
ns.Sync.FlushAllForTests(tNow + 200)
Assert(#sentMessages >= 1 and sentMessages[1].chatType == "WHISPER", "Invite transmitted over WHISPER")

-- Simulate recipient receiving INVITE -> opens InvitePopup
for i = 1, #sentMessages do
    ns.Sync.OnAddonMessage(ns.ADDON_PREFIX, sentMessages[i].msg, "WHISPER", "Liana Bodock", tNow + 201)
end
local activeInv = ns.InvitePopup.GetCurrentInvite()
Assert(activeInv ~= nil and activeInv.houseId == myHouse.houseId and activeInv.relation == "Cousin", "Incoming INVITE opens InvitePopup with relation")

ns.Sync.ClearQueue()
sentMessages = {}
local okAcc = ns.InvitePopup.Respond(true)
Assert(okAcc == true, "InvitePopup.Respond(true) queues INVITE_ACCEPT")
AssertEq(ns.InvitePopup.GetCurrentInvite(), nil, "InvitePopup dismisses after Respond")
ns.Sync.FlushAllForTests(tNow + 202)

-- Simulate leader receiving INVITE_ACCEPT from Sora Bodock -> verifies member & queues JOIN_ACK!
for i = 1, #sentMessages do
    ns.Sync.OnAddonMessage(ns.ADDON_PREFIX, sentMessages[i].msg, "WHISPER", "Sora Bodock", tNow + 203)
end
local soraMem = ns.House.GetMember(myHouse, "Sora Bodock")
Assert(soraMem ~= nil and soraMem.relation == "Cousin", "INVITE_ACCEPT verifies Sora Bodock with Cousin kinship")

-- End-to-end Password Join over WHISPER (Approval mode -> GetPendingRequests)
Assert(ns.House.SetHousePassword("wirePass77", ns.House.JOIN_POLICY.PASSWORD_APPROVAL), "Sets approval password for wire join test")
local joinReqObj = ns.House.BuildPasswordJoinRequest(myHouse.houseId, "wirePass77", "Bram Bodock", "n999")
local joinPayload = table.concat({
    ns.Sync.Escape(joinReqObj.houseId),
    ns.Sync.Escape(joinReqObj.applicantFullName),
    ns.Sync.Escape(joinReqObj.nonce),
    ns.Sync.Escape(joinReqObj.challenge),
}, "|")
ns.Sync.OnAddonMessage(ns.ADDON_PREFIX, ns.Sync.PackEnvelope("JOIN_REQ", joinPayload), "WHISPER", "Bram Bodock", tNow + 210)
local pend = ns.House.GetPendingRequests()
Assert(#pend >= 1 and pend[#pend].fullName == "Bram Bodock", "Incoming valid JOIN_REQ queues Bram Bodock in Pending Requests")
end

-- ============================================================
-- 11. Phase 7 / 8B Satellite Tests (FamilyLine_Diagrams)
-- ============================================================
do
-- Add a Father and an Alt linked to Wolwexx Bodock to exercise multi-generation + Alt grouping
Assert(ns.House.VerifyMember("Alden Bodock", { relation = "Father", relatedTo = "Wolwexx Bodock" }), "Adds Father for Family Tree test")
Assert(ns.House.VerifyMember("Wolalt Bodock", { relation = "Alt", relatedTo = "Wolwexx Bodock" }), "Adds Alt linked to Wolwexx Bodock")

local stormHouseId = nil
for hid, h in pairs(FamilyLineDB.houses) do
    if h.surname == "Storm" then stormHouseId = hid end
end
Assert(stormHouseId ~= nil, "Found synced House Storm for RIVAL diplomacy graph test")
Assert(ns.House.SetDiplomacy(stormHouseId, ns.House.DIPLOMACY.RIVAL), "Marks House Storm as RIVAL")

local diagTest = assert(loadfile("Tests/test_ext_diagrams.lua"))()
diagTest({
    Assert = Assert,
    AssertEq = AssertEq,
    ParseTocFiles = ParseTocFiles,
    LoadAddonFromToc = LoadAddonFromToc,
    coreNs = ns,
    myHouse = myHouse,
    tNow = tNow,
    FlushTimers = FlushTimers,
})
end

-- ============================================================
-- 12. Internationalization & FamilyLine_Locale_ptBR Parity Tests
-- ============================================================
do
-- Enable full widget mock + UIParent for live UI RefreshLocale testing
local origCreateFrame = _G.CreateFrame
local origUIParent = _G.UIParent
local function NewMockWidget()
    local w = { _text = "", _shown = false, _checked = false, _scripts = {} }
    local mt = {
        __index = function(self, k)
            if k == "SetText" then return function(_, t) self._text = t end
            elseif k == "GetText" then return function() return self._text end
            elseif k == "SetChecked" then return function(_, v) self._checked = v and true or false end
            elseif k == "GetChecked" then return function() return self._checked end
            elseif k == "Show" then return function() self._shown = true end
            elseif k == "Hide" then return function() self._shown = false end
            elseif k == "IsShown" then return function() return self._shown end
            elseif k == "SetScript" then return function(_, ev, fn) self._scripts[ev] = fn end
            elseif k == "CreateFontString" or k == "CreateTexture" or k == "CreateLine" then
                return function() return NewMockWidget() end
            elseif k == "GetWidth" then return function() return 620 end
            elseif k == "GetHeight" then return function() return 340 end
            elseif k == "GetFrameLevel" then return function() return 10 end
            elseif k == "SetSize" or k == "SetPoint" or k == "SetAllPoints" or k == "ClearAllPoints"
                or k == "SetJustifyH" or k == "SetJustifyV" or k == "SetAutoFocus" or k == "SetFontObject"
                or k == "SetTextColor" or k == "SetColorTexture" or k == "SetTexture" or k == "SetBackdrop"
                or k == "SetBackdropColor" or k == "SetBackdropBorderColor" or k == "SetMovable"
                or k == "EnableMouse" or k == "RegisterForDrag" or k == "SetFrameStrata"
                or k == "SetFrameLevel" or k == "SetEnabled" or k == "SetCursorPosition"
                or k == "SetMinMaxValues" or k == "SetValue" or k == "SetStatusBarTexture"
                or k == "SetStatusBarColor" or k == "SetHeight" or k == "SetWidth"
                or k == "SetThickness" or k == "SetStartPoint" or k == "SetEndPoint"
                or k == "HighlightText" or k == "SetFocus" or k == "ClearFocus" then
                return function() end
            end
            return nil
        end,
    }
    return setmetatable(w, mt)
end
_G.CreateFrame = function() return NewMockWidget() end
_G.UIParent = NewMockWidget()

-- Check syntax & load satellite ptBR pack
local ptPath = "FamilyLine_Locale_ptBR/ptBR.lua"
local ptChunk, ptErr = loadfile(ptPath)
Assert(ptChunk ~= nil, "FamilyLine_Locale_ptBR/ptBR.lua compiles cleanly: " .. tostring(ptErr))

-- Verify unknown locale preference falls back cleanly to enUS
FamilyLineAPI.SetLanguage("frFR")
AssertEq(FamilyLineAPI.GetActiveLocale(), "enUS", "Unregistered locale preference falls back cleanly to enUS")

-- Build main Ledger frame while in enUS so we verify live RefreshLocale
FamilyLineAPI.SetLanguage("enUS")
local ledgerF = ns.LedgerFrame.GetFrame()
Assert(ledgerF ~= nil and ledgerF.tabButtons.myhouse ~= nil, "LedgerFrame builds tab buttons")
AssertEq(ledgerF.tabButtons.myhouse._text, "My House", "Tab 'My House' starts in English")
AssertEq(ledgerF.panels.network.syncBtn._text, "Sync Now", "Network Sync button starts in English")

-- Load companion addon & activate ptBR -> refreshes entire UI live!
ptChunk("FamilyLine_Locale_ptBR", {})
FamilyLineAPI.SetLanguage("ptBR")
AssertEq(FamilyLineAPI.GetActiveLocale(), "ptBR", "ptBR activates cleanly after loading FamilyLine_Locale_ptBR")
Assert(#FamilyLineAPI.GetRegisteredLocales() >= 2, "At least two locales registered (enUS + ptBR)")
AssertEq(ns.L.TAB_MY_HOUSE, "Minha Casa", "ns.L switches live to ptBR")
AssertEq(ledgerF.tabButtons.myhouse._text, "Minha Casa", "RefreshLocale updates 'My House' tab live to 'Minha Casa'")
AssertEq(ledgerF.tabButtons.diagrams._text, "Diagramas", "RefreshLocale updates 'Diagrams' tab live to 'Diagramas'")
AssertEq(ledgerF.panels.network.syncBtn._text, "Sincronizar", "RefreshLocale updates static buttons live to ptBR")

-- Context menu & tooltip render in ptBR
local ptMenuBtns = {}
ns.ContextMenu.BuildMenuEntries("MENU_UNIT_ENEMY_PLAYER", {
    CreateDivider = function() end,
    CreateButton = function(_, label) ptMenuBtns[#ptMenuBtns + 1] = label end,
}, { unit = "target" })
AssertEq(ptMenuBtns[1], "Inspecionar Família", "Right-click context menu translates live to ptBR")

-- CycleLanguage cycles AUTO -> enUS -> ptBR -> AUTO
FamilyLineAPI.SetLanguage("AUTO")
AssertEq(ns.LedgerFrame.CycleLanguage(), "enUS", "CycleLanguage advances AUTO -> enUS")
AssertEq(ns.LedgerFrame.CycleLanguage(), "ptBR", "CycleLanguage advances enUS -> ptBR")
AssertEq(ns.LedgerFrame.CycleLanguage(), "AUTO", "CycleLanguage wraps ptBR -> AUTO")

-- Strict key & format placeholder (%s/%d) parity between enUS.lua and ptBR.lua
local enTbl, ptTbl = nil, nil
local origNsReg = ns.RegisterLocale
ns.RegisterLocale = function(code, _, tbl)
    if code == "enUS" then enTbl = tbl end
end
assert(loadfile("Locales/enUS.lua"))("FamilyLine", ns)
ns.RegisterLocale = origNsReg

local origApiReg = FamilyLineAPI.RegisterLocale
FamilyLineAPI.RegisterLocale = function(code, _, tbl)
    if code == "ptBR" then ptTbl = tbl end
end
assert(loadfile(ptPath))("FamilyLine_Locale_ptBR", {})
FamilyLineAPI.RegisterLocale = origApiReg

local function ExtractFormatSpecs(str)
    local specs = {}
    local cleaned = tostring(str):gsub("%%%%", "")
    for spec in cleaned:gmatch("%%[sd]") do
        specs[#specs + 1] = spec
    end
    return table.concat(specs, ",")
end

local missingCount, extraCount, mismatchCount = 0, 0, 0
for k, enVal in pairs(enTbl) do
    if ptTbl[k] == nil then
        missingCount = missingCount + 1
        origPrint("  [LOCALE MISSING in ptBR] " .. tostring(k))
    elseif ExtractFormatSpecs(ptTbl[k]) ~= ExtractFormatSpecs(enVal) then
        mismatchCount = mismatchCount + 1
        origPrint("  [LOCALE FORMAT MISMATCH] " .. tostring(k) .. " en=" .. ExtractFormatSpecs(enVal) .. " pt=" .. ExtractFormatSpecs(ptTbl[k]))
    end
end
for k in pairs(ptTbl) do
    if enTbl[k] == nil then
        extraCount = extraCount + 1
        origPrint("  [LOCALE EXTRA in ptBR] " .. tostring(k))
    end
end
AssertEq(missingCount, 0, "Zero missing keys in FamilyLine_Locale_ptBR/ptBR.lua")
AssertEq(extraCount, 0, "Zero extra unused keys in FamilyLine_Locale_ptBR/ptBR.lua")
AssertEq(mismatchCount, 0, "Zero format specifier (%s/%d) mismatches between enUS and ptBR")

-- Restore enUS & original mocks cleanly
FamilyLineAPI.SetLanguage("enUS")
AssertEq(FamilyLineAPI.GetActiveLocale(), "enUS", "Active locale restored to enUS")
AssertEq(ledgerF.tabButtons.myhouse._text, "My House", "Tab label restored to English")

-- ============================================================
-- 14. Full UI Management (Zero Slash Commands Needed) & Blizzard Options
-- ============================================================
-- Inline Role Cycling: MEMBER -> ELDER -> PATRIARCH -> MEMBER (with confirmation flags & self-demotion guard)
do
Assert(ns.House.VerifyMember("Talia Bodock", { relation = "Sister", relatedTo = "Wolwexx Bodock" }), "Adds Talia Bodock for UI management test")
local cR1, nR1, conf1 = ns.LedgerFrame.GetNextMemberRole("Talia Bodock")
AssertEq(cR1, "MEMBER", "Talia starts as MEMBER")
AssertEq(nR1, "ELDER", "Next role after MEMBER is ELDER")
AssertEq(conf1, false, "MEMBER -> ELDER does not require Patriarch confirmation popup")
local okRole1, memR1 = ns.LedgerFrame.CycleMemberRole("Talia Bodock")
Assert(okRole1 and memR1.role == "ELDER", "CycleMemberRole promotes MEMBER -> ELDER")

local _, nR2, conf2 = ns.LedgerFrame.GetNextMemberRole("Talia Bodock")
AssertEq(nR2, "PATRIARCH", "Next role after ELDER is PATRIARCH")
AssertEq(conf2, true, "ELDER -> PATRIARCH requires explicit confirmation popup")
local okRole2, memR2 = ns.LedgerFrame.CycleMemberRole("Talia Bodock")
Assert(okRole2 and memR2.role == "PATRIARCH", "CycleMemberRole promotes ELDER -> PATRIARCH (co-founder)")

-- Self-demotion via UI CycleMemberRole is blocked even when another Patriarch exists!
local okSelfBlock, errSelfBlock = ns.LedgerFrame.CycleMemberRole("Wolwexx Bodock")
AssertEq(okSelfBlock, false, "CycleMemberRole refuses accidental self-demotion in UI")
AssertEq(errSelfBlock, "SELF_ROLE_PROTECTED", "Returns SELF_ROLE_PROTECTED on self role cycle")

-- If player was demoted externally/manually while holding the valid signing key, ReclaimPatriarchWithKey restores PATRIARCH
Assert(ns.House.SetMemberRole("Wolwexx Bodock", "MEMBER"), "Simulates accidental self-demotion while Talia is co-Patriarch")
AssertEq(ns.House.IsPatriarch(myHouse), false, "Player is temporarily MEMBER")
AssertEq(ns.House.CanReclaimPatriarch(), true, "CanReclaimPatriarch returns true for valid signing-key holder")
local okReclaim, recMem = ns.House.ReclaimPatriarchWithKey()
Assert(okReclaim == true and recMem.role == "PATRIARCH", "ReclaimPatriarchWithKey restores PATRIARCH and re-signs manifest")
AssertEq(ns.House.CanReclaimPatriarch(), false, "CanReclaimPatriarch returns false once already PATRIARCH")

local _, nR3, conf3 = ns.LedgerFrame.GetNextMemberRole("Talia Bodock")
AssertEq(nR3, "MEMBER", "Next role after PATRIARCH is MEMBER")
AssertEq(conf3, true, "PATRIARCH -> MEMBER requires explicit confirmation popup")
local okRole3, memR3 = ns.LedgerFrame.CycleMemberRole("Talia Bodock")
Assert(okRole3 and memR3.role == "MEMBER", "CycleMemberRole cycles PATRIARCH -> MEMBER cleanly")
end

-- Inline Diplomacy Cycling: ALLIED -> RIVAL -> NEUTRAL -> ALLIED
local okDip1, dip1 = ns.LedgerFrame.CycleHouseDiplomacy(otherHid)
Assert(okDip1 and dip1 == "RIVAL", "CycleHouseDiplomacy cycles ALLIED -> RIVAL")
local okDip2, dip2 = ns.LedgerFrame.CycleHouseDiplomacy(otherHid)
Assert(okDip2 and dip2 == "NEUTRAL", "CycleHouseDiplomacy cycles RIVAL -> NEUTRAL")
local okDip3, dip3 = ns.LedgerFrame.CycleHouseDiplomacy(otherHid)
Assert(okDip3 and dip3 == "ALLIED", "CycleHouseDiplomacy cycles NEUTRAL -> ALLIED")

-- Manual PvP Kill Logging via UI helper (replaces /fl logkill)
local okUiKill, evUiKill = ns.LedgerFrame.LogEnemyKillFromUI("Drax Shadow", "Ganker")
Assert(okUiKill == true and evUiKill ~= nil, "LogEnemyKillFromUI records local enemy PvP kill")
local shadowLed = ns.Reputation.GetEnemyLedger("Shadow")
Assert(shadowLed ~= nil and shadowLed.weekly.killsAgainstFaction == 1, "Shadow family weekly kills incremented via UI")
local okBadKill, errBadKill = ns.LedgerFrame.LogEnemyKillFromUI("SingleNameOnly", "KoS")
AssertEq(okBadKill, false, "LogEnemyKillFromUI rejects name without surname")
AssertEq(errBadKill, "FULL_NAME_REQUIRED", "Returns FULL_NAME_REQUIRED")

-- Settings Checkboxes & ToggleSetting (replaces /fl debug and exposes tooltip toggles)
AssertEq(ns.LedgerFrame.ToggleSetting("showUnverifiedTooltip", false), false, "ToggleSetting updates showUnverifiedTooltip=false")
AssertEq(FamilyLineDB.settings.showUnverifiedTooltip, false, "Persisted showUnverifiedTooltip in FamilyLineDB.settings")
AssertEq(ns.LedgerFrame.ToggleSetting("showUnverifiedTooltip", true), true, "Restored showUnverifiedTooltip=true")
AssertEq(ns.LedgerFrame.ToggleSetting("debug", true), true, "ToggleSetting enables debug logging")
AssertEq(ns.debugMode, true, "Syncs ns.debugMode with debug checkbox")
AssertEq(ns.LedgerFrame.ToggleSetting("debug", false), false, "ToggleSetting disables debug logging")

-- Blizzard Options > AddOns registration (Settings API)
local regBlizzName, addedBlizzCat = nil, nil
_G.Settings = {
    RegisterCanvasLayoutCategory = function(panel, name)
        regBlizzName = name
        return { _panel = panel, _name = name }
    end,
    RegisterAddOnCategory = function(cat)
        addedBlizzCat = cat
    end,
}
local blizzP = ns.LedgerFrame.RegisterBlizzardSettings()
Assert(blizzP ~= nil, "RegisterBlizzardSettings creates Blizzard options panel")
AssertEq(regBlizzName, "FamilyLine", "Registers under 'FamilyLine' in Options > AddOns")
Assert(addedBlizzCat ~= nil, "Calls Settings.RegisterAddOnCategory")
_G.Settings = nil

-- Cleanup test member & restore mocks
ns.House.RemoveMember("Talia Bodock")

-- ============================================================
-- 15. Phase 8E Monorepo Packaging (.pkgmeta) & Live Tab Toggle Checks
-- ============================================================
local pkgFile = assert(io.open(".pkgmeta", "r"))
local pkgText = pkgFile:read("*a")
pkgFile:close()
Assert(pkgText:find("FamilyLine/FamilyLine_Diagrams:%s*FamilyLine_Diagrams") ~= nil, ".pkgmeta maps FamilyLine_Diagrams")
Assert(pkgText:find("FamilyLine/FamilyLine_HeadHunter:%s*FamilyLine_HeadHunter") ~= nil, ".pkgmeta maps FamilyLine_HeadHunter")
Assert(pkgText:find("FamilyLine/FamilyLine_QuestSync:%s*FamilyLine_QuestSync") ~= nil, ".pkgmeta maps FamilyLine_QuestSync")
Assert(pkgText:find("FamilyLine/FamilyLine_Locale_ptBR:%s*FamilyLine_Locale_ptBR") ~= nil, ".pkgmeta maps FamilyLine_Locale_ptBR")

-- Verify live LedgerFrame tab visibility toggles dynamically when disabling/enabling extensions
Assert(ledgerF.tabButtons.diagrams ~= nil and ledgerF.tabButtons.diagrams._shown == true, "Diagrams dynamic tab button visible when enabled")
Assert(ledgerF.tabButtons.questsync ~= nil and ledgerF.tabButtons.questsync._shown == true, "Quest Sync dynamic tab button visible when enabled")
FamilyLineAPI.SetExtensionEnabled("diagrams", false)
AssertEq(ledgerF.tabButtons.diagrams._shown, false, "Disabling diagrams hides its LedgerFrame tab live")
FamilyLineAPI.SetExtensionEnabled("diagrams", true)
AssertEq(ledgerF.tabButtons.diagrams._shown, true, "Re-enabling diagrams restores its LedgerFrame tab live")

-- ============================================================
-- 16. v0.5.0 Sworn Enemy Feuds & 2-Hop Allied Relation Discovery Tests
-- ============================================================
do
    -- Declare Frost as SWORN_ENEMY of player's own House (via FamilyLineAPI v3 & slash)
    local okFeud1, stFeud1 = FamilyLineAPI.SetEnemyFeud("Frost", "SWORN_ENEMY")
    AssertEq(okFeud1, true, "SetEnemyFeud declares Frost as SWORN_ENEMY")
    AssertEq(stFeud1, "SWORN_ENEMY", "SetEnemyFeud returns SWORN_ENEMY")
    AssertEq(FamilyLineAPI.GetEnemyFeud("Frost"), "SWORN_ENEMY", "GetEnemyFeud reads SWORN_ENEMY")
    AssertEq(ns.House.GetDiplomacy("enemy:frost"), "NEUTRAL", "GetDiplomacy ignores enemy: feud keys cleanly")

    -- Manifest wire serialization preserves enemy:frost feud across P2P sync!
    local serM = ns.Sync.SerializeHouseManifest(myHouse)
    local desM = ns.Sync.DeserializeHouseManifest(serM)
    Assert(desM ~= nil and desM.diplomacy and desM.diplomacy["enemy:frost"] == "SWORN_ENEMY", "House manifest serialization preserves SWORN_ENEMY feuds over FamLn1")

    -- Tooltip shows [SWORN ENEMY] for own House Sworn Enemy
    local swornTip = ns.Tooltip.BuildLines({ fullName = "Kaelen Frost", firstName = "Kaelen", surname = "Frost", isEnemy = true })
    Assert(#swornTip >= 1 and swornTip[1].left:find("SWORN ENEMY") ~= nil, "Enemy tooltip displays [SWORN ENEMY] badge")

    -- Simulate Allied House (otherHid) declaring 'Shadow' as SWORN_ENEMY and 'Storm' house as RIVAL
    local alliedH = FamilyLineDB.houses[otherHid]
    alliedH.diplomacy = alliedH.diplomacy or {}
    alliedH.diplomacy["enemy:shadow"] = "SWORN_ENEMY"

    local alliedForShadow = FamilyLineAPI.GetAlliedRelationsForTarget("Shadow", { isEnemy = true })
    Assert(#alliedForShadow >= 1, "GetAlliedRelationsForTarget discovers Allied House declaring Shadow as SWORN_ENEMY")
    AssertEq(alliedForShadow[1].allyHouseId, otherHid, "Bridge ally house matches otherHid")
    AssertEq(alliedForShadow[1].targetRelation, "SWORN_ENEMY", "Bridge relation is SWORN_ENEMY")
    AssertEq(alliedForShadow[1].isSwornEnemy, true, "Bridge relation flags isSwornEnemy=true")

    -- Enemy tooltip also alerts when target is Sworn Enemy of an Allied House
    local allySwornTip = ns.Tooltip.BuildLines({ fullName = "Drax Shadow", firstName = "Drax", surname = "Shadow", isEnemy = true })
    local foundAllySwornLine = false
    for i = 1, #allySwornTip do
        if allySwornTip[i].left:find("Sworn Enemy of Allied") and allySwornTip[i].left:find(alliedH.displayName, 1, true) then
            foundAllySwornLine = true
        end
    end
    Assert(foundAllySwornLine, "Enemy tooltip displays 'Sworn Enemy of Allied: <House>' alert")

    -- Enemy Dossier ViewModel surfaces both myFeud and alliedRelations
    local shadowVm = ns.DossierFrame.BuildViewModel({ fullName = "Drax Shadow", surname = "Shadow", isEnemy = true })
    Assert(shadowVm ~= nil and #shadowVm.alliedRelations >= 1 and shadowVm.alliedRelations[1].isSwornEnemy == true, "Dossier ViewModel surfaces Allied Sworn Enemy relations")

    -- Clear feud via /fl house feud Frost clear
    ns.Bootstrap.HandleSlashCommand("house feud Frost clear")
    AssertEq(FamilyLineAPI.GetEnemyFeud("Frost"), "NONE", "/fl house feud Frost clear clears SWORN_ENEMY cleanly")
    alliedH.diplomacy["enemy:shadow"] = nil
end

-- ============================================================
-- 17. Character-Based Allies -> Family Grouping -> Safe Auto-Upgrade on Verified Manifest
-- ============================================================
(function()
    -- Add two characters of the same unverified family ("Theron Silva" & "Ana Silva") as ALLIED
    local okC1, resC1, verC1 = ns.House.SetDiplomacy("Theron Silva", ns.House.DIPLOMACY.ALLIED)
    Assert(okC1 == true and resC1 == "char:Theron Silva" and verC1 == false, "SetDiplomacy accepts unverified character name Theron Silva")
    local okC2, resC2, verC2 = ns.House.SetDiplomacy("Ana Silva", ns.House.DIPLOMACY.ALLIED)
    Assert(okC2 == true and resC2 == "char:Ana Silva" and verC2 == false, "SetDiplomacy accepts second character Ana Silva")

    -- Grouped automatically into ONE unverified "Silva Family" with 2 contacts!
    local grouped = FamilyLineAPI.GetGroupedSameFactionFamilies()
    local silvaGroup = nil
    for i = 1, #grouped do
        if not grouped[i].verified and grouped[i].surnameKey == "silva" then
            silvaGroup = grouped[i]
        end
    end
    Assert(silvaGroup ~= nil, "Unverified character allies grouped into single Silva Family entry")
    AssertEq(silvaGroup.diplomacy, "ALLIED", "Grouped Silva Family has ALLIED status")
    AssertEq(silvaGroup.memberCount, 2, "Grouped Silva Family contains both Theron Silva and Ana Silva")

    -- Tooltip shows [Allied Contact] for Theron Silva and (Unverified - Allied Family) for namesake Joao Silva
    local theronTip = ns.Tooltip.BuildLines({ fullName = "Theron Silva", firstName = "Theron", surname = "Silva", isEnemy = false })
    Assert(#theronTip >= 1 and theronTip[1].left:find("Allied Contact") ~= nil, "Tooltip displays [Allied Contact] for marked character")
    local joaoTip = ns.Tooltip.BuildLines({ fullName = "Joao Silva", firstName = "Joao", surname = "Silva", isEnemy = false })
    Assert(#joaoTip >= 1 and joaoTip[1].left:find("Allied Family") ~= nil, "Tooltip displays (Unverified - Allied Family) for unverified namesake")

    -- Manifest wire serialization preserves char:Theron Silva cleanly across P2P sync
    local serCharM = ns.Sync.SerializeHouseManifest(myHouse)
    local desCharM = ns.Sync.DeserializeHouseManifest(serCharM)
    Assert(desCharM ~= nil and desCharM.diplomacy["char:Theron Silva"] == "ALLIED", "Signed manifest preserves char:Theron Silva across FamLn1")

    -- Security test: An unrelated namesake House ("Evil Silva", WITHOUT Theron/Ana) must NOT steal the alliance!
    local fakeKey = ns.Crypto.GenerateSecret("fake_silva_house")
    local fakeFp = ns.Crypto.DerivePublicFingerprint(fakeKey)
    local fakeHid = ns.Crypto.DeriveHouseId("Silva", fakeFp)
    local fakeManifest = {
        houseId = fakeHid,
        surname = "Silva",
        displayName = "Impostor Silva Clan",
        founderKey = "evilsilva",
        founderName = "Evil Silva",
        pubFingerprint = fakeFp,
        manifestVersion = 1,
        verifyPolicy = "LEADERS_ONLY",
        joinPolicy = "INVITE_ONLY",
        channelName = "FakeSilva",
        updatedAt = tNow + 300,
        members = {
            evilsilva = { fullName = "Evil Silva", compactKey = "evilsilva", role = "PATRIARCH", relation = "Founder" },
        },
        denied = {},
        diplomacy = {},
    }
    fakeManifest.signature = ns.Crypto.SignManifest(fakeManifest, fakeKey)
    Assert(ns.House.ApplyRemoteManifest(fakeManifest, "Evil Silva", true), "Applies unrelated Silva namesake manifest")
    AssertEq(ns.House.GetDiplomacy(fakeHid), "NEUTRAL", "Namesake House WITHOUT Theron/Ana does NOT steal alliance")

    -- Real House Silva manifest WITH Theron Silva verified -> AUTOMATICALLY upgrades alliance to Verified House!
    local realKey = ns.Crypto.GenerateSecret("real_silva_house")
    local realFp = ns.Crypto.DerivePublicFingerprint(realKey)
    local realHid = ns.Crypto.DeriveHouseId("Silva", realFp)
    local realManifest = {
        houseId = realHid,
        surname = "Silva",
        displayName = "House Silva",
        founderKey = "theronsilva",
        founderName = "Theron Silva",
        pubFingerprint = realFp,
        manifestVersion = 1,
        verifyPolicy = "LEADERS_ONLY",
        joinPolicy = "INVITE_ONLY",
        channelName = "RealSilva",
        updatedAt = tNow + 310,
        members = {
            theronsilva = { fullName = "Theron Silva", compactKey = "theronsilva", role = "PATRIARCH", relation = "Founder" },
            anasilva = { fullName = "Ana Silva", compactKey = "anasilva", role = "MEMBER", relation = "Sister" },
        },
        denied = {},
        diplomacy = {},
    }
    realManifest.signature = ns.Crypto.SignManifest(realManifest, realKey)
    Assert(ns.House.ApplyRemoteManifest(realManifest, "Theron Silva", true), "Applies verified House Silva manifest")
    AssertEq(ns.House.GetDiplomacy(realHid), "ALLIED", "Auto-upgrades alliance to verified House Silva (realHid)!")
    AssertEq(myHouse.diplomacy["char:Theron Silva"], nil, "Cleans up old char:Theron Silva after auto-upgrade")
    AssertEq(myHouse.diplomacy["char:Ana Silva"], nil, "Cleans up old char:Ana Silva after auto-upgrade")

    -- Verified tooltip now shows [Verified - Allied]!
    local upgradedTip = ns.Tooltip.BuildLines({ fullName = "Theron Silva", firstName = "Theron", surname = "Silva", isEnemy = false })
    Assert(#upgradedTip >= 1 and upgradedTip[1].left:find("Verified %- Allied") ~= nil, "Tooltip automatically upgrades to [Verified - Allied] after House verification")

    -- Clean up test Houses & diplomacy
    ns.House.SetDiplomacy(realHid, ns.House.DIPLOMACY.NEUTRAL)
    FamilyLineDB.houses[fakeHid] = nil
    FamilyLineDB.houses[realHid] = nil
end)()

_G.CreateFrame = origCreateFrame
_G.UIParent = origUIParent
end

-- ============================================================
-- Summary
-- ============================================================
origPrint(string.format("FamilyLine Tests: %d passed, %d failed", passed, failed))
if failed > 0 then
    os.exit(1)
end
