local _, ns = ...

local ChatChannel = {}
ns.ChatChannel = ChatChannel

local filterInstalled = false

-- ASCII-safe colored tags (standard WoW Friz Quadrata font does not render Unicode checkmarks cleanly)
local ROLE_TAGS = {
    PATRIARCH = "|cffffd100[Patriarch]|r",
    ELDER = "|cff66ccff[Elder]|r",
    MEMBER = "|cff33ff66[Verified]|r",
    UNLINKED = "|cff999999[Unverified]|r",
}

function ChatChannel.JoinHouseChannel()
    local house = ns.House and ns.House.GetMyHouse()
    if not house or not house.channelName or house.channelName == "" then
        return false, "NO_HOUSE_CHANNEL"
    end

    local cdb = ns.DB.GetCharDB()
    local password = cdb.houseChannelPassword
    ns.Api.JoinPermanentChannel(house.channelName, password)
    ns.Api.AddChannelToChatFrame(house.channelName)

    -- Re-subscribe chat frame slightly after join in case server confirms asynchronously on login
    local chanNameCopy = house.channelName
    ns.Api.After(1, function()
        ns.Api.AddChannelToChatFrame(chanNameCopy)
    end)

    -- Restore channel password when a Patriarch or Elder logs in (WoW resets password when channel empties)
    if password and password ~= "" and ns.House.IsLeader(house) then
        ns.Api.SetChannelPassword(house.channelName, password)
    end

    local channelId = ns.Api.GetChannelName(house.channelName)
    ns.RecordLog("CHAT", string.format("Joined house channel '%s' (id=%s)", house.channelName, tostring(channelId)))
    ns.FireCallback("HOUSE_CHANNEL_JOINED", house.channelName, channelId)
    return true, channelId
end

function ChatChannel.SendMessage(text)
    local clean = (text and tostring(text):match("^%s*(.-)%s*$")) or ""
    if clean == "" then return false, "EMPTY_MESSAGE" end
    local house = ns.House and ns.House.GetMyHouse()
    if not house or not house.channelName then
        return false, "NO_HOUSE"
    end
    local channelId = ns.Api.GetChannelName(house.channelName)
    if not channelId or channelId == 0 then
        ChatChannel.JoinHouseChannel()
        channelId = ns.Api.GetChannelName(house.channelName)
    end
    if not channelId or channelId == 0 then
        return false, "CHANNEL_NOT_JOINED"
    end
    ns.Api.SendChatMessage(clean, "CHANNEL", nil, channelId)
    return true, channelId
end

function ChatChannel.FormatSenderTag(senderFullName)
    local house = ns.House and ns.House.GetMyHouse()
    if not house then return nil, "PASS" end

    local state, _, rec = ns.House.GetCharacterVerificationState(senderFullName, house.houseId)
    if state == ns.House.STATE.VERIFIED and rec then
        local tag = ROLE_TAGS[rec.role] or ROLE_TAGS.MEMBER
        return tag, "VERIFIED"
    elseif state == ns.House.STATE.DENIED then
        return nil, "SUPPRESS"
    end

    local settings = ns.DB.GetSettings()
    if settings and settings.hideUnverifiedInChannel then
        return nil, "SUPPRESS"
    end
    return ROLE_TAGS.UNLINKED, "UNLINKED"
end

-- ChatFrame_AddMessageEventFilter callback for CHAT_MSG_CHANNEL
-- Signature: (self, event, msg, sender, languageName, channelNameWithNumber, target, flags, zoneChannelID, channelIndex, channelBaseName, ...)
function ChatChannel.FilterMessage(_, _, msg, sender, languageName, channelNameWithNumber, target, flags, zoneChannelID, channelIndex, channelBaseName, ...)
    local house = ns.House and ns.House.GetMyHouse()
    if not house or not house.channelName then
        return false
    end

    local base = channelBaseName
    if (not base or base == "") and type(channelNameWithNumber) == "string" then
        base = channelNameWithNumber:match("^%d+%.%s*(.+)$") or channelNameWithNumber
    end
    if not base or base:lower() ~= house.channelName:lower() then
        return false
    end

    local cleanSender = ns.Api.SafeString(sender)
    if not cleanSender then
        return false
    end

    local tag, action = ChatChannel.FormatSenderTag(cleanSender)
    if action == "SUPPRESS" then
        return true -- Hide message from denied/filtered sender
    end

    if action == "VERIFIED" then
        ns.House.MarkMemberOnline(cleanSender, true)
    end

    if tag and type(msg) == "string" then
        local newMsg = tag .. " " .. msg
        return false, newMsg, sender, languageName, channelNameWithNumber, target, flags, zoneChannelID, channelIndex, channelBaseName, ...
    end
    return false
end

function ChatChannel.InstallFilter()
    if filterInstalled then return true end
    if ns.Api.AddChatMessageEventFilter then
        ns.Api.AddChatMessageEventFilter("CHAT_MSG_CHANNEL", ChatChannel.FilterMessage)
        filterInstalled = true
        return true
    end
    return false
end

function ChatChannel.BuildSOSMessage(attackerIdentity, zoneName, coords)
    local me = ns.Api.SafeUnitIdentity("player")
    local myName = (me and me.fullName) or "Family Member"
    local zone = (zoneName and zoneName ~= "") and zoneName or (ns.Api.GetZoneText() or "Unknown Zone")
    local coordStr = ""
    if coords and coords.x and coords.y then
        coordStr = string.format(" (%.1f, %.1f)", coords.x * 100, coords.y * 100)
    end

    if attackerIdentity and attackerIdentity.fullName then
        local details = {}
        if attackerIdentity.level and attackerIdentity.level > 0 then
            details[#details + 1] = "Lv " .. tostring(attackerIdentity.level)
        end
        if attackerIdentity.class then
            details[#details + 1] = attackerIdentity.class
        end
        if attackerIdentity.surname then
            details[#details + 1] = attackerIdentity.surname .. " Family"
        end
        local detailStr = (#details > 0) and (" (" .. table.concat(details, " ") .. ")") or ""
        return string.format("[SOS] %s under attack by %s%s in %s%s!", myName, attackerIdentity.fullName, detailStr, zone, coordStr)
    end

    return string.format("[SOS] %s needs PvP backup in %s%s!", myName, zone, coordStr)
end

function ChatChannel.SendSOS()
    local house = ns.House and ns.House.GetMyHouse()
    if not house or not house.channelName then
        return false, "NO_HOUSE"
    end

    local channelId = ns.Api.GetChannelName(house.channelName)
    if not channelId or channelId == 0 then
        ChatChannel.JoinHouseChannel()
        channelId = ns.Api.GetChannelName(house.channelName)
    end
    if not channelId or channelId == 0 then
        return false, "CHANNEL_NOT_JOINED"
    end

    local target = ns.Api.SafeUnitIdentity("target")
    if target and not target.isEnemy then
        target = nil
    end

    local zone = ns.Api.GetZoneText()
    local coords = ns.Api.GetPlayerCoords()
    local sosText = ChatChannel.BuildSOSMessage(target, zone, coords)

    ns.Api.SendChatMessage(sosText, "CHANNEL", nil, channelId)
    ns.RecordLog("SOS", sosText)
    ns.FireCallback("HOUSE_SOS_SENT", {
        houseId = house.houseId,
        text = sosText,
        attacker = target,
        zone = zone,
        coords = coords,
        ts = ns.Api.GetServerTime(),
    })
    return true, sosText
end
