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
Assert(FamilyLineDB ~= nil and FamilyLineDB.schemaVersion == 1, "FamilyLineDB initialized with schema v1")
Assert(FamilyLineCharDB ~= nil and FamilyLineCharDB.schemaVersion == 1, "FamilyLineCharDB initialized with schema v1")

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

-- Test E: ExtensionAPI contracts, UI slot ordering & deduplicated external ingestion
Assert(FamilyLineAPI.RegisterExtension("sample_ext", { name = "Sample Ext", version = "1.0.0" }), "RegisterExtension succeeds")
AssertEq(FamilyLineAPI.GetExtensions()["sample_ext"].version, "1.0.0", "GetExtensions exposes registered extension")

local receivedExtMsg = nil
Assert(FamilyLineAPI.RegisterSyncHandler("sample_ext", function(sender, msgType, payload)
    receivedExtMsg = sender .. "|" .. msgType .. "|" .. tostring(payload)
end), "RegisterSyncHandler succeeds")
Assert(ns.Ext.DispatchSyncMessage("sample_ext", "Wolwexx Bodock", "STATE", "ok"), "DispatchSyncMessage invokes handler")
AssertEq(receivedExtMsg, "Wolwexx Bodock|STATE|ok", "Sync handler received payload")

FamilyLineAPI.RegisterMainTab({ id = "tab_b", label = "B", order = 20 })
FamilyLineAPI.RegisterMainTab({ id = "tab_a", label = "A", order = 10 })
local tabs = FamilyLineAPI.GetMainTabs()
AssertEq(tabs[1].id, "tab_a", "Main tabs sorted by order (1st)")
AssertEq(tabs[2].id, "tab_b", "Main tabs sorted by order (2nd)")

FamilyLineAPI.RegisterDossierSection({ id = "sec_hh", title = "HeadHunter", order = 5, render = function() end })
AssertEq(#FamilyLineAPI.GetDossierSections(), 1, "Dossier section registered")

local okIng1, evId1 = FamilyLineAPI.IngestExternalPvPEvent("headhunter", {
    ts = recentTs,
    kind = "PVP_KILL_BY_ENEMY",
    surname = "Frost",
    killer = "Kaelen Frost",
    victim = "Wolwexx Bodock",
})
Assert(okIng1 == true and evId1 ~= nil, "First external PvP ingestion succeeds")
local okIng2, reason2 = FamilyLineAPI.IngestExternalPvPEvent("headhunter", {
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

-- External bulk ingestion (HeadHunter) bypasses interactive 10-per-5min cap
local okBulk = FamilyLineAPI.IngestExternalPvPEvent("headhunter", {
    ts = tNow,
    kind = "PVP_KILL_BY_ENEMY",
    surname = "Spammer",
    killer = "Guy Spammer",
    victim = "Victim99 One",
    reporter = "Flooder One",
})
Assert(okBulk == true, "External HeadHunter ingestion bypasses interactive rate cap")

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
-- Summary
-- ============================================================
origPrint(string.format("FamilyLine Phase 1-5 Tests: %d passed, %d failed", passed, failed))
if failed > 0 then
    os.exit(1)
end
