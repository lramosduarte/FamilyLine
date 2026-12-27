local _, ns = ...

local Api = {}
ns.Api = Api

-- SendAddonMessage numeric return codes verified on WoW: Forever 16001
Api.SEND_RESULT = {
    SUCCESS = 0,
    INVALID_PREFIX = 1,
    INVALID_MESSAGE = 2,
    THROTTLED = 3,
    INVALID_CHAT_TYPE = 4,
    NOT_IN_GROUP = 5,
    TARGET_REQUIRED = 6,
    INVALID_CHANNEL = 7,
    CHANNEL_THROTTLED = 8,
    GENERAL_ERROR = 9,
    NOT_IN_GUILD = 10,
    LOCKDOWN = 11,
}

-- Secret Value guards (12.0 / Midnight / Forever 16001+)
function Api.IsSecretValue(val)
    if issecretvalue then
        local ok, res = pcall(issecretvalue, val)
        if ok and res then
            return true
        end
    end
    return false
end

function Api.CanAccessValue(val)
    if Api.IsSecretValue(val) then
        return false
    end
    if canaccessvalue then
        local ok, res = pcall(canaccessvalue, val)
        if ok then
            return res and true or false
        end
    end
    return true
end

function Api.IsSecretTable(tbl)
    if issecrettable then
        local ok, res = pcall(issecrettable, tbl)
        if ok and res then
            return true
        end
    end
    return false
end

function Api.SafeString(val)
    if val == nil or not Api.CanAccessValue(val) then
        return nil
    end
    if type(val) == "string" then
        return val
    end
    return tostring(val)
end

function Api.SafeNumber(val)
    if val == nil or not Api.CanAccessValue(val) then
        return nil
    end
    return tonumber(val)
end

-- Name & Surname normalization for WoW: Forever
function Api.StripRealm(raw)
    local s = Api.SafeString(raw)
    if not s then return nil end
    s = s:match("^%s*(.-)%s*$")
    if s == "" then return nil end
    local dash = s:find("-", 1, true)
    if dash then
        s = s:sub(1, dash - 1):match("^%s*(.-)%s*$")
    end
    if s == "" then return nil end
    return s
end

function Api.SplitFullName(raw)
    local clean = Api.StripRealm(raw)
    if not clean then return nil, nil end
    local first, surname = clean:match("^(%S+)%s+(%S+)$")
    if first and surname then
        return first, surname
    end
    local multiFirst, multiLast = clean:match("^(%S+)%s+(.+)$")
    if multiFirst and multiLast then
        return multiFirst, multiLast
    end
    return clean, nil
end

function Api.BuildFullName(firstName, surname)
    local f = Api.SafeString(firstName)
    local s = Api.SafeString(surname)
    if not f or f == "" then return nil end
    f = f:match("^%s*(.-)%s*$")
    if s then
        s = s:match("^%s*(.-)%s*$")
    end
    if s and s ~= "" then
        return f .. " " .. s
    end
    return f
end

-- Normalizes "Wolwexx Bodock", "WolwexxBodock", "Wolwexx Bodock-Realm" -> "wolwexxbodock"
function Api.CompactName(raw)
    local clean = Api.StripRealm(raw)
    if not clean then return nil end
    local compact = clean:gsub("%s+", ""):lower()
    if compact == "" then return nil end
    return compact
end

function Api.SameCharacter(nameA, nameB)
    local a = Api.CompactName(nameA)
    local b = Api.CompactName(nameB)
    return a ~= nil and a == b
end

function Api.NormalizeSurnameKey(surname)
    local s = Api.SafeString(surname)
    if not s then return nil end
    s = s:match("^%s*(.-)%s*$")
    if s == "" then return nil end
    return s:lower()
end

function Api.ExtractHomeServerFromGUID(guid)
    local g = Api.SafeString(guid)
    if not g then return nil end
    local serverId = g:match("^Player%-(%d+)%-")
    return serverId
end

-- Safe unit identity extraction (handles Forever dual-return UnitName/UnitFullName & Secret Values)
function Api.SafeUnitIdentity(unit)
    if not unit or not UnitExists or not UnitExists(unit) then
        return nil
    end
    local isPlayer = UnitIsPlayer and UnitIsPlayer(unit) and true or false
    if not isPlayer then
        return nil
    end

    local rawFirst, rawSecond
    if UnitFullName then
        rawFirst, rawSecond = UnitFullName(unit)
    end
    if not rawFirst and UnitName then
        rawFirst, rawSecond = UnitName(unit)
    end

    local firstName = Api.SafeString(rawFirst)
    local surname = Api.SafeString(rawSecond)

    -- Fallback to GetUnitName(unit, true) if dual-return was missing surname
    if (not firstName or not surname or surname == "") and GetUnitName then
        local gun = Api.SafeString(GetUnitName(unit, true))
        if gun then
            local f, s = Api.SplitFullName(gun)
            firstName = firstName or f
            if (not surname or surname == "") and s then
                surname = s
            end
        end
    end

    -- Handle case where firstName itself already contains "First Surname"
    if firstName and (not surname or surname == "") and firstName:find("%s") then
        firstName, surname = Api.SplitFullName(firstName)
    end

    if not firstName or firstName == "" then
        return nil
    end

    local fullName = Api.BuildFullName(firstName, surname)
    local compactKey = Api.CompactName(fullName)
    local guid = UnitGUID and Api.SafeString(UnitGUID(unit)) or nil
    local cls
    if UnitClass then
        local _, classFile = UnitClass(unit)
        cls = Api.SafeString(classFile)
    end
    local lvl = UnitLevel and Api.SafeNumber(UnitLevel(unit)) or nil
    local fac = UnitFactionGroup and Api.SafeString(UnitFactionGroup(unit)) or nil
    local guildName = GetGuildInfo and Api.SafeString(GetGuildInfo(unit)) or nil

    return {
        fullName = fullName,
        firstName = firstName,
        surname = (surname and surname ~= "") and surname or nil,
        surnameKey = Api.NormalizeSurnameKey(surname),
        compactKey = compactKey,
        guid = guid,
        homeServerId = Api.ExtractHomeServerFromGUID(guid),
        class = cls,
        level = lvl,
        faction = fac,
        guild = guildName,
        isEnemy = (UnitIsEnemy and UnitIsEnemy("player", unit)) and true or false,
        isFriend = (UnitIsFriend and UnitIsFriend("player", unit)) and true or false,
        isPvP = (UnitIsPVP and UnitIsPVP(unit)) and true or false,
        inCombat = (UnitAffectingCombat and UnitAffectingCombat(unit)) and true or false,
    }
end

-- Addon messaging wrappers (NEVER gates WHISPER/GUILD/PARTY/RAID on AreOutgoingAddonChatMessagesRestricted)
function Api.RegisterAddonMessagePrefix(prefix)
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        return C_ChatInfo.RegisterAddonMessagePrefix(prefix)
    end
    return false
end

function Api.SendAddonMessage(prefix, message, chatType, target)
    if chatType == "CHANNEL" then
        -- Blocked on WoW: Forever 16001 (returns 7); disallow by invariant
        return Api.SEND_RESULT.INVALID_CHANNEL
    end
    if C_ChatInfo and C_ChatInfo.SendAddonMessage then
        local ok, res = pcall(C_ChatInfo.SendAddonMessage, prefix, message, chatType, target)
        if not ok then
            return Api.SEND_RESULT.GENERAL_ERROR
        end
        return res
    end
    return Api.SEND_RESULT.GENERAL_ERROR
end

function Api.IsSendSuccess(resultCode)
    return resultCode == Api.SEND_RESULT.SUCCESS or resultCode == true
end

function Api.IsSendLockdown(resultCode)
    return resultCode == Api.SEND_RESULT.LOCKDOWN
end

function Api.IsSendThrottled(resultCode)
    return resultCode == Api.SEND_RESULT.THROTTLED or resultCode == Api.SEND_RESULT.CHANNEL_THROTTLED
end

-- Custom chat channel & chat filter wrappers
function Api.JoinPermanentChannel(channelName, password)
    if JoinPermanentChannel then
        return JoinPermanentChannel(channelName, password)
    end
    return nil
end

function Api.SetChannelPassword(channelName, password)
    if SetChannelPassword then
        return SetChannelPassword(channelName, password)
    end
    return nil
end

function Api.LeaveChannelByName(channelName)
    if LeaveChannelByName then
        return LeaveChannelByName(channelName)
    end
    return nil
end

function Api.GetChannelName(channelName)
    if GetChannelName then
        return GetChannelName(channelName)
    end
    return 0, nil
end

function Api.AddChannelToChatFrame(channelName)
    local frame = DEFAULT_CHAT_FRAME or ChatFrame1
    if not frame or not channelName or channelName == "" then return false end
    if frame.AddChannel then
        return pcall(frame.AddChannel, frame, channelName)
    elseif ChatFrame_AddChannel then
        return pcall(ChatFrame_AddChannel, frame, channelName)
    end
    return false
end

function Api.RemoveChannelFromChatFrame(channelName)
    local frame = DEFAULT_CHAT_FRAME or ChatFrame1
    if not frame or not channelName or channelName == "" then return false end
    if frame.RemoveChannel then
        return pcall(frame.RemoveChannel, frame, channelName)
    elseif ChatFrame_RemoveChannel then
        return pcall(ChatFrame_RemoveChannel, frame, channelName)
    end
    return false
end

function Api.SendChatMessage(msg, chatType, languageId, target)
    if C_ChatInfo and C_ChatInfo.SendChatMessage then
        return C_ChatInfo.SendChatMessage(msg, chatType, languageId, target)
    elseif SendChatMessage then
        return SendChatMessage(msg, chatType, languageId, target)
    end
    return nil
end

function Api.AddChatMessageEventFilter(event, filterFn)
    if ChatFrame_AddMessageEventFilter then
        ChatFrame_AddMessageEventFilter(event, filterFn)
        return true
    end
    return false
end

function Api.GetZoneText()
    if GetRealZoneText then
        local z = Api.SafeString(GetRealZoneText())
        if z and z ~= "" then return z end
    end
    if GetZoneText then
        return Api.SafeString(GetZoneText())
    end
    return nil
end

function Api.GetPlayerCoords()
    if C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition then
        local mapId = C_Map.GetBestMapForUnit("player")
        if mapId then
            local pos = C_Map.GetPlayerMapPosition(mapId, "player")
            if pos and pos.GetXY then
                local x, y = pos:GetXY()
                if x and y and (x > 0 or y > 0) then
                    return { mapId = mapId, x = x, y = y }
                end
            end
        end
    end
    return nil
end

-- Time, combat, map & timer wrappers
function Api.GetServerTime()
    if GetServerTime then
        return GetServerTime()
    end
    return time()
end

function Api.GetTime()
    if GetTime then
        return GetTime()
    end
    return os.clock()
end

function Api.InCombatLockdown()
    if InCombatLockdown then
        return InCombatLockdown() and true or false
    end
    return false
end

function Api.GetAreaInfo(areaId)
    if C_Map and C_Map.GetAreaInfo and type(areaId) == "number" then
        return Api.SafeString(C_Map.GetAreaInfo(areaId))
    end
    return nil
end

function Api.IsInRaid()
    if IsInRaid then
        return IsInRaid() and true or false
    end
    return false
end

function Api.IsInGroup()
    if IsInGroup then
        return IsInGroup() and true or false
    end
    return false
end

function Api.GetNumGroupMembers()
    if GetNumGroupMembers then
        return GetNumGroupMembers() or 0
    end
    return 0
end

function Api.After(delaySeconds, callback)
    if C_Timer and C_Timer.After then
        C_Timer.After(delaySeconds, callback)
        return true
    end
    callback()
    return false
end

-- QuestLog & Character Race/Class bitmask helpers (exposed via FamilyLineAPI)
function Api.IsQuestCompleted(questId)
    if type(questId) ~= "number" then return false end
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
        local ok, res = pcall(C_QuestLog.IsQuestFlaggedCompleted, questId)
        return ok and (res and true or false)
    end
    if IsQuestFlaggedCompleted then
        local ok, res = pcall(IsQuestFlaggedCompleted, questId)
        return ok and (res and true or false)
    end
    return false
end

function Api.GetActiveQuests()
    local active = {}
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        local numEntries = C_QuestLog.GetNumQuestLogEntries() or 0
        for i = 1, numEntries do
            local info = C_QuestLog.GetInfo(i)
            if info and not info.isHeader and info.questID and info.questID > 0 then
                local qid = info.questID
                local done, total = 0, 0
                if C_QuestLog.GetQuestObjectives then
                    local ok, objs = pcall(C_QuestLog.GetQuestObjectives, qid)
                    if ok and type(objs) == "table" then
                        for j = 1, #objs do
                            local o = objs[j]
                            local req = tonumber(o.numRequired) or 1
                            local ful = tonumber(o.numFulfilled) or (o.finished and req or 0)
                            total = total + req
                            done = done + math.min(ful, req)
                        end
                    end
                end
                local isComplete = (C_QuestLog.IsComplete and C_QuestLog.IsComplete(qid)) and true or false
                active[qid] = {
                    questId = qid,
                    title = Api.SafeString(info.title) or ("Quest #" .. tostring(qid)),
                    done = done,
                    total = total,
                    complete = isComplete,
                }
            end
        end
    end
    return active
end

function Api.GetPlayerRaceId()
    if UnitRace then
        local _, _, raceId = UnitRace("player")
        return Api.SafeNumber(raceId)
    end
    return nil
end

function Api.GetPlayerClassId()
    if UnitClass then
        local _, _, classId = UnitClass("player")
        return Api.SafeNumber(classId)
    end
    return nil
end
