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
    ns.Print(L.HELP_STATUS)
    ns.Print(L.HELP_DEBUG)
    ns.Print(L.HELP_LANG)
    ns.Print(L.HELP_VERSION)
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

    if cmd == "" or cmd == "help" then
        Bootstrap.PrintHelp()
    elseif cmd == "status" then
        Bootstrap.PrintStatus()
    elseif cmd == "version" then
        local qdb = (type(_G.GetLibQuestieDB) == "function") and "QuestieDB" or nil
        local hh = (type(_G.HeadHunter_DB) == "table") and "HeadHunter" or nil
        local detected = {}
        if qdb then detected[#detected + 1] = qdb end
        if hh then detected[#detected + 1] = hh end
        local detStr = #detected > 0 and table.concat(detected, ", ") or "none"
        ns.Print("v" .. ns.version .. " | Prefix: " .. ns.ADDON_PREFIX .. " | Detected OptionalDeps: " .. detStr)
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
        ns.Warn(string.format(L.UNKNOWN_COMMAND, cmd))
    end
end

function FamilyLine_OnAddonCompartmentClick()
    ns.Print(string.format(ns.L.COMPARTMENT_CLICK, ns.version))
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
        ns.FireCallback("PLAYER_READY")
        local me = ns.Api.SafeUnitIdentity("player")
        local qdb = (type(_G.GetLibQuestieDB) == "function") and "QuestieDB" or nil
        local hh = (type(_G.HeadHunter_DB) == "table") and "HeadHunter" or nil
        ns.RecordLog("BOOT", string.format(
            "v%s ready | player=%s | qdb=%s | hh=%s | locale=%s",
            ns.version,
            me and me.fullName or "unknown",
            qdb and "yes" or "no",
            hh and "yes" or "no",
            ns.GetActiveLocale()
        ))
        ns.Debug(string.format(ns.L.ADDON_LOADED, ns.version))
    end
end)

SLASH_FAMILYLINE1 = "/fl"
SLASH_FAMILYLINE2 = "/familyline"
SlashCmdList["FAMILYLINE"] = Bootstrap.HandleSlashCommand
