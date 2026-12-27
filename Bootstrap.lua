local ADDON_NAME, ns = ...

local Bootstrap = {}
ns.Bootstrap = Bootstrap

local function FormatRegisteredLocales()
    local list = ns.GetRegisteredLocales()
    local parts = {}
    for i = 1, #list do
        parts[i] = list[i].code
    end
    return table.concat(parts, ", ")
end

function Bootstrap.PrintHelp()
    local L = ns.L
    ns.Print(string.format(L.HELP_HEADER, ns.version))
    ns.Print(L.HELP_INSPECT)
    ns.Print(L.HELP_STATUS)
    ns.Print(L.HELP_HOUSE)
    ns.Print(L.HELP_REP)
    ns.Print(L.HELP_LOGKILL)
    ns.Print(L.HELP_RATE)
    ns.Print(L.HELP_SYNC)
    ns.Print(L.HELP_SOS)
    ns.Print(L.HELP_EXT)
    ns.Print(L.HELP_DEBUG)
    ns.Print(L.HELP_LANG)
    ns.Print(L.HELP_VERSION)
    if ns.Ext and ns.Ext.GetSlashCommands then
        local extCmds = ns.Ext.GetSlashCommands()
        for i = 1, #extCmds do
            local c = extCmds[i]
            ns.Print(string.format("  %s - %s", c.usage, c.helpText))
        end
    end
end

local function HandleExtCommand(rest)
    local L = ns.L
    local sub, targetId = (rest or ""):match("^(%S*)%s*(%S*)$")
    sub = (sub and sub ~= "" and sub:lower()) or "list"

    if sub == "list" then
        local list = ns.Ext and ns.Ext.GetExtensionList and ns.Ext.GetExtensionList() or {}
        if #list == 0 then
            ns.Print(L.EXT_LIST_NONE)
            return
        end
        ns.Print(string.format(L.EXT_LIST_HEADER, #list))
        for i = 1, #list do
            local m = list[i]
            local st = m.enabled and L.EXT_STATE_ON or L.EXT_STATE_OFF
            ns.Print(string.format(L.EXT_LIST_ROW_FMT, st, m.id, m.name, m.version, m.category))
        end
    elseif sub == "enable" or sub == "disable" then
        if not targetId or targetId == "" then
            ns.Warn("Usage: /fl ext " .. sub .. " <extId>")
            return
        end
        local want = (sub == "enable")
        local ok, err = ns.Ext.SetExtensionEnabled(targetId, want)
        if ok then
            ns.Print(string.format(want and L.EXT_ENABLED_MSG or L.EXT_DISABLED_MSG, targetId))
        else
            ns.Warn(string.format(L.EXT_ERR_MSG, tostring(err)))
        end
    else
        ns.Warn(string.format(L.UNKNOWN_COMMAND, "ext " .. sub))
    end
end

local function HandleHouseCommand(rest)
    local L = ns.L
    local sub, args = (rest or ""):match("^(%S+)%s*(.-)$")
    sub = sub and sub:lower() or "info"

    if sub == "info" or sub == "" then
        local house = ns.House.GetMyHouse()
        if not house then
            ns.Print(L.HOUSE_NONE)
            return
        end
        local members = ns.House.GetVerifiedMembers(house.houseId)
        ns.Print(string.format(
            L.HOUSE_INFO,
            house.displayName,
            house.houseId,
            #members,
            house.verifyPolicy,
            house.joinPolicy,
            tostring(house.channelName or "none")
        ))
        for i = 1, #members do
            local m = members[i]
            local rel = m.relation and (" - " .. m.relation .. (m.relatedTo and (" of " .. m.relatedTo) or "")) or ""
            ns.Print(string.format("  [%s] %s%s", m.role, m.fullName, rel))
        end
    elseif sub == "found" then
        local a1, a2, a3 = args:match("^(%S*)%s*(%S*)%s*(%S*)$")
        local displayName = (a1 ~= "" and a1) or nil
        local chanName = (a2 ~= "" and a2) or nil
        local chanPass = (a3 ~= "" and a3) or nil
        local house, err = ns.House.Found(displayName, chanName, chanPass)
        if not house then
            ns.Warn(string.format(L.HOUSE_ERROR, tostring(err)))
            return
        end
        ns.ChatChannel.JoinHouseChannel()
        ns.Print(string.format(L.HOUSE_FOUNDED, house.displayName, house.houseId, tostring(house.channelName)))
    elseif sub == "rename" then
        local newName = (args or ""):match("^%s*(.-)%s*$")
        if newName == "" then
            ns.Warn("Usage: /fl house rename <New Display Name>")
            return
        end
        local ok, res = ns.House.Rename(newName)
        if not ok then
            ns.Warn(string.format(L.HOUSE_ERROR, tostring(res)))
            return
        end
        ns.Print(string.format(L.HOUSE_RENAMED, res, ns.House.GetMyHouse().houseId))
    elseif sub == "channel" then
        local chanName, chanPass = args:match("^(%S+)%s*(%S*)$")
        if not chanName then
            ns.Warn("Usage: /fl house channel <ChannelName> [Password]")
            return
        end
        local ok, oldChan, newChan = ns.House.SetChannelConfig(chanName, (chanPass ~= "" and chanPass) or nil)
        if not ok then
            ns.Warn(string.format(L.HOUSE_ERROR, tostring(oldChan)))
            return
        end
        if oldChan and oldChan ~= "" and oldChan:lower() ~= newChan:lower() then
            ns.Api.RemoveChannelFromChatFrame(oldChan)
            ns.Api.LeaveChannelByName(oldChan)
        end
        ns.ChatChannel.JoinHouseChannel()
        ns.Print(string.format(L.HOUSE_CHANNEL_UPDATED, newChan))
    elseif sub == "verify" then
        -- /fl house verify FirstName Surname [Relation] [RelatedTo...]
        local first, sur, rel, relTo = args:match("^(%S+)%s+(%S+)%s*(%S*)%s*(.-)$")
        if not first or not sur then
            ns.Warn("Usage: /fl house verify FirstName Surname [Relation] [RelatedTo]")
            return
        end
        local full = first .. " " .. sur
        local ok, res = ns.House.VerifyMember(full, {
            relation = (rel ~= "" and rel) or nil,
            relatedTo = (relTo ~= "" and relTo) or nil,
        })
        if not ok then
            ns.Warn(string.format(L.HOUSE_ERROR, tostring(res)))
            return
        end
        local relSuffix = res.relation and (" (" .. res.relation .. ")") or ""
        ns.Print(string.format(L.HOUSE_VERIFIED, res.fullName, ns.House.GetMyHouse().houseId, relSuffix))
    elseif sub == "relation" then
        local first, sur, rel, relTo = args:match("^(%S+)%s+(%S+)%s+(%S+)%s*(.-)$")
        if not first or not sur or not rel then
            ns.Warn("Usage: /fl house relation FirstName Surname Relation [RelatedTo]")
            return
        end
        local full = first .. " " .. sur
        local ok, res = ns.House.SetMemberRelation(full, rel, (relTo ~= "" and relTo) or nil)
        if not ok then
            ns.Warn(string.format(L.HOUSE_ERROR, tostring(res)))
            return
        end
        local ofStr = res.relatedTo and (" of " .. res.relatedTo) or ""
        ns.Print(string.format(L.HOUSE_RELATION_SET, res.fullName, tostring(res.relation), ofStr))
    elseif sub == "role" then
        local first, sur, role = args:match("^(%S+)%s+(%S+)%s+(%S+)$")
        if not first or not sur or not role then
            ns.Warn("Usage: /fl house role FirstName Surname <PATRIARCH|ELDER|MEMBER>")
            return
        end
        local ok, res = ns.House.SetMemberRole(first .. " " .. sur, role:upper())
        if not ok then
            ns.Warn(string.format(L.HOUSE_ERROR, tostring(res)))
            return
        end
        ns.Print(string.format(L.HOUSE_ROLE_SET, res.fullName, res.role))
    elseif sub == "reclaim" then
        local ok, res = ns.House.ReclaimPatriarchWithKey()
        if not ok then
            ns.Warn(string.format(L.HOUSE_ERROR, tostring(res)))
            return
        end
        ns.Print(string.format(L.HOUSE_RECLAIMED, res.fullName))
    elseif sub == "deny" then
        local first, sur, reason = args:match("^(%S+)%s+(%S+)%s*(.-)$")
        if not first or not sur then
            ns.Warn("Usage: /fl house deny FirstName Surname [Reason]")
            return
        end
        local full = first .. " " .. sur
        local ok, err = ns.House.MarkDenied(full, reason ~= "" and reason or nil)
        if not ok then
            ns.Warn(string.format(L.HOUSE_ERROR, tostring(err)))
            return
        end
        ns.Print(string.format(L.HOUSE_DENIED, full, ns.House.GetMyHouse().houseId))
    elseif sub == "policy" then
        local mode = (args or ""):lower()
        local policy = (mode == "any") and ns.House.VERIFY_POLICY.ANY_VERIFIED_MEMBER or ns.House.VERIFY_POLICY.LEADERS_ONLY
        local ok, err = ns.House.SetVerifyPolicy(policy)
        if not ok then
            ns.Warn(string.format(L.HOUSE_ERROR, tostring(err)))
            return
        end
        ns.Print(string.format(L.HOUSE_POLICY_SET, policy))
    elseif sub == "pass" then
        local pw, mode = args:match("^(%S+)%s*(%S*)$")
        if not pw then
            ns.Warn("Usage: /fl house pass <password> [auto|approval]")
            return
        end
        local jp = (mode:lower() == "auto") and ns.House.JOIN_POLICY.PASSWORD_AUTO or ns.House.JOIN_POLICY.PASSWORD_APPROVAL
        local ok, err = ns.House.SetHousePassword(pw, jp)
        if not ok then
            ns.Warn(string.format(L.HOUSE_ERROR, tostring(err)))
            return
        end
        ns.Print(string.format(L.HOUSE_PASS_SET, jp))
    elseif sub == "ally" or sub == "rival" or sub == "neutral" then
        local targetId = (args or ""):match("^%s*(.-)%s*$")
        if not targetId or targetId == "" then
            ns.Warn("Usage: /fl house " .. sub .. " <FirstName Surname | HouseId>")
            return
        end
        local map = {
            ally = ns.House.DIPLOMACY.ALLIED,
            rival = ns.House.DIPLOMACY.RIVAL,
            neutral = ns.House.DIPLOMACY.NEUTRAL,
        }
        local ok, res = ns.House.SetDiplomacy(targetId, map[sub])
        if not ok then
            ns.Warn(string.format(L.HOUSE_ERROR, tostring(res)))
            return
        end
        ns.Print(string.format(L.HOUSE_DIPLO_SET, tostring(res or targetId), map[sub]))
    elseif sub == "feud" then
        local sur, mode = args:match("^(%S+)%s*(%S*)$")
        if not sur then
            ns.Warn("Usage: /fl house feud <EnemySurname> [sworn|clear]")
            return
        end
        local st = (mode and mode:lower() == "clear") and ns.House.FEUD.NONE or ns.House.FEUD.SWORN_ENEMY
        local ok, res = ns.House.SetEnemyFeud(sur, st)
        if not ok then
            ns.Warn(string.format(L.HOUSE_ERROR, tostring(res)))
            return
        end
        ns.Print(string.format(L.HOUSE_FEUD_SET, sur, res))
    else
        ns.Warn(string.format(L.UNKNOWN_COMMAND, "house " .. sub))
    end
end

function Bootstrap.PrintStatus()
    local L = ns.L
    local me = ns.Api.SafeUnitIdentity("player")
    local idStr = me and me.fullName or "Unknown"
    local cdb = ns.DB.GetCharDB()
    local houseStr = cdb.myHouseId or L.STATUS_NO_HOUSE
    local counts = ns.DB.GetCounts()
    ns.Print(string.format(
        L.STATUS_SUMMARY,
        idStr,
        houseStr,
        counts.houses,
        counts.enemyFamilies,
        counts.events,
        ns.GetActiveLocale()
    ))
end

function Bootstrap.HandleSlashCommand(rawMsg)
    local L = ns.L
    local msg = (rawMsg or ""):match("^%s*(.-)%s*$")
    local cmd, arg = msg:match("^(%S+)%s*(.-)$")
    cmd = cmd and cmd:lower() or ""

    if cmd == "" then
        if ns.LedgerFrame and ns.LedgerFrame.Toggle and UIParent then
            ns.LedgerFrame.Toggle()
        else
            Bootstrap.PrintHelp()
        end
    elseif cmd == "help" then
        Bootstrap.PrintHelp()
    elseif cmd == "inspect" then
        local sur = (arg or ""):match("^(%S+)")
        if sur then
            ns.DossierFrame.OpenForSurname(sur, true)
        else
            local vm, err = ns.DossierFrame.OpenForUnit("target")
            if not vm then
                ns.Warn("Inspect failed: " .. tostring(err))
            end
        end
    elseif cmd == "status" then
        Bootstrap.PrintStatus()
    elseif cmd == "house" then
        HandleHouseCommand(arg)
    elseif cmd == "rep" then
        local sur = (arg or ""):match("^(%S+)")
        if not sur then
            ns.Warn("Usage: /fl rep <Surname>")
            return
        end
        local ledger = ns.Reputation.GetEnemyLedger(sur)
        if not ledger then
            ns.Print(string.format(L.REP_NOT_FOUND, sur))
            return
        end
        ns.Print(string.format(
            L.REP_SUMMARY,
            ledger.surname,
            ledger.score,
            ledger.tier.label,
            ledger.weekly.killsAgainstFaction,
            ledger.monthly.killsAgainstFaction,
            ledger.allTime.killsAgainstFaction,
            ledger.allTime.deathsToFaction,
            ledger.uniqueReporters
        ))
    elseif cmd == "logkill" then
        local first, sur, tagArg = arg:match("^(%S+)%s+(%S+)%s*(%S*)$")
        if not first or not sur then
            ns.Warn("Usage: /fl logkill <FirstName Surname> [gank|kos|fair|pack]")
            return
        end
        local tagMap = { gank = "Ganker", kos = "KoS", fair = "FairDuelist", pack = "Pack", camp = "CorpseCamper" }
        local tags = {}
        if tagArg ~= "" and tagMap[tagArg:lower()] then
            tags[1] = tagMap[tagArg:lower()]
        end
        local ok, res = ns.Reputation.RecordPvPEvent({
            kind = "PVP_KILL_BY_ENEMY",
            source = "local",
            surname = sur,
            killer = first .. " " .. sur,
            zone = ns.Api.GetZoneText(),
            tags = tags,
        })
        if ok then
            ns.Print(string.format(L.LOGKILL_OK, first .. " " .. sur, sur))
        else
            ns.Warn(string.format(L.LOGKILL_ERR, tostring(res)))
        end
    elseif cmd == "rate" then
        local targetKey, sentStr, tagArg = arg:match("^(%S+)%s+(%S+)%s*(%S*)$")
        local sentMap = { pos = 1, neu = 0, neg = -1 }
        local sentiment = sentStr and sentMap[sentStr:lower()] or nil
        if not targetKey or sentiment == nil then
            ns.Warn("Usage: /fl rate <HouseId> <pos|neu|neg> [tag]")
            return
        end
        local tags = (tagArg ~= "") and { tagArg } or {}
        local ok, res = ns.Reputation.RateSameFaction(targetKey, { sentiment = sentiment, tags = tags })
        if ok then
            local sum = ns.Reputation.GetSameFactionSummary(targetKey)
            ns.Print(string.format(L.RATE_OK, targetKey, sum.score, sum.tier.label))
        else
            ns.Warn(string.format(L.RATE_ERR, targetKey, tostring(res)))
        end
    elseif cmd == "sync" then
        local target = (arg or ""):match("^%s*(.-)%s*$")
        ns.Sync.TriggerManualSync(target ~= "" and target or nil)
        ns.Print(string.format(
            L.SYNC_STATUS,
            ns.Sync.GetPeerCount(),
            ns.Sync.stats.sentPackets,
            ns.Sync.stats.receivedMessages,
            ns.Sync.GetQueueLength()
        ))
    elseif cmd == "ext" then
        HandleExtCommand(arg)
    elseif cmd == "sos" then
        local ok, res = ns.ChatChannel.SendSOS()
        if ok then
            ns.Print(L.SOS_SENT)
        else
            ns.Warn(string.format(L.SOS_FAILED, tostring(res)))
        end
    elseif cmd == "version" then
        local extList = ns.Ext and ns.Ext.GetExtensionList and ns.Ext.GetExtensionList() or {}
        local activeNames = {}
        for i = 1, #extList do
            if extList[i].enabled then
                activeNames[#activeNames + 1] = extList[i].id
            end
        end
        local extStr = #activeNames > 0 and table.concat(activeNames, ", ") or "none"
        ns.Print("v" .. ns.version .. " (API v" .. tostring(ns.Ext and ns.Ext.API_VERSION or 1) .. ") | Prefix: " .. ns.ADDON_PREFIX .. " | Extensions: " .. extStr)
    elseif cmd == "debug" then
        local settings = ns.DB.GetSettings()
        local a = arg:lower()
        if a == "on" then
            settings.debug = true
        elseif a == "off" then
            settings.debug = false
        else
            settings.debug = not settings.debug
        end
        ns.debugMode = settings.debug
        ns.Print(ns.debugMode and L.DEBUG_ENABLED or L.DEBUG_DISABLED)
    elseif cmd == "lang" then
        if arg == "" then
            ns.Print(string.format(
                L.LANG_CURRENT,
                ns.GetActiveLocale(),
                ns.Locale.GetLanguagePreference(),
                FormatRegisteredLocales()
            ))
        else
            ns.SetLanguage(arg)
            ns.Print(string.format(L.LANG_UPDATED, arg, ns.GetActiveLocale()))
        end
    else
        if ns.Ext and ns.Ext.DispatchSlashCommand and ns.Ext.DispatchSlashCommand(cmd, arg) then
            return
        end
        ns.Warn(string.format(L.UNKNOWN_COMMAND, cmd))
    end
end

function FamilyLine_OnAddonCompartmentClick()
    if ns.LedgerFrame and ns.LedgerFrame.Toggle and UIParent then
        ns.LedgerFrame.Toggle()
    else
        ns.Print(string.format(ns.L.COMPARTMENT_CLICK, ns.version))
    end
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")

eventFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ns.name then
        ns.DB.Init()
        ns.Api.RegisterAddonMessagePrefix(ns.ADDON_PREFIX)
        ns.FireCallback("ADDON_INITIALIZED")
    elseif event == "PLAYER_LOGIN" then
        ns.DB.CompactEvents()
        ns.ChatChannel.InstallFilter()
        ns.Tracker.Enable()
        ns.Sync.Enable()
        ns.Toast.Init()
        ns.InvitePopup.Init()
        ns.Tooltip.Init()
        ns.ContextMenu.Init()
        if ns.LedgerFrame and ns.LedgerFrame.RegisterBlizzardSettings then
            ns.LedgerFrame.RegisterBlizzardSettings()
        end
        if ns.House.GetMyHouse() then
            ns.ChatChannel.JoinHouseChannel()
        end
        if ns.Ext and ns.Ext.EnableRegisteredExtensions then
            ns.Ext.EnableRegisteredExtensions()
        end
        ns.FireCallback("PLAYER_READY")
        local me = ns.Api.SafeUnitIdentity("player")
        local extList = ns.Ext and ns.Ext.GetExtensionList and ns.Ext.GetExtensionList() or {}
        ns.RecordLog("BOOT", string.format(
            "v%s ready | player=%s | extensions=%d | locale=%s",
            ns.version,
            me and me.fullName or "unknown",
            #extList,
            ns.GetActiveLocale()
        ))
        ns.Debug(string.format(ns.L.ADDON_LOADED, ns.version))
    end
end)

SLASH_FAMILYLINE1 = "/fl"
SLASH_FAMILYLINE2 = "/familyline"
SlashCmdList["FAMILYLINE"] = Bootstrap.HandleSlashCommand

SLASH_FAMILYLINECHAT1 = "/fc"
SlashCmdList["FAMILYLINECHAT"] = function(msg)
    local ok, err = ns.ChatChannel.SendMessage(msg)
    if not ok then
        ns.Warn(string.format(ns.L.HOUSE_ERROR, tostring(err)))
    end
end
