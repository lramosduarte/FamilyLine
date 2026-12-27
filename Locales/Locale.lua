local _, ns = ...

local Locale = {}
ns.Locale = Locale

local registered = {}      -- [code] = { code = code, name = displayName, strings = tbl }
local activeOverride = "AUTO"

local function GetClientLocale()
    if GetLocale then
        return GetLocale() or "enUS"
    end
    return "enUS"
end

function Locale.GetActiveLocale()
    if activeOverride and activeOverride ~= "AUTO" and registered[activeOverride] then
        return activeOverride
    end
    local client = GetClientLocale()
    if registered[client] then
        return client
    end
    return "enUS"
end

function Locale.RegisterLocale(code, displayName, strings)
    if type(code) ~= "string" or code == "" or type(strings) ~= "table" then
        return false
    end
    local existing = registered[code]
    if existing then
        existing.name = displayName or existing.name or code
        for k, v in pairs(strings) do
            existing.strings[k] = v
        end
    else
        local copy = {}
        for k, v in pairs(strings) do
            copy[k] = v
        end
        registered[code] = {
            code = code,
            name = displayName or code,
            strings = copy,
        }
    end
    ns.FireCallback("LOCALE_CHANGED", Locale.GetActiveLocale(), activeOverride)
    return true
end

-- Allows extensions to supply default enUS strings and allows locale packs to override them cleanly.
function Locale.RegisterExtensionStrings(extId, code, strings)
    if type(extId) ~= "string" or extId == "" then return false end
    if type(code) ~= "string" or code == "" or type(strings) ~= "table" then
        return false
    end
    local existing = registered[code]
    if not existing then
        existing = {
            code = code,
            name = code,
            strings = {},
        }
        registered[code] = existing
    end
    for k, v in pairs(strings) do
        if code == "enUS" then
            -- Never overwrite an existing core enUS string unless unset
            if existing.strings[k] == nil then
                existing.strings[k] = v
            end
        else
            existing.strings[k] = v
        end
    end
    if Locale.GetActiveLocale() == code then
        ns.FireCallback("LOCALE_CHANGED", Locale.GetActiveLocale(), activeOverride)
    end
    return true
end

function Locale.GetString(key, fallback)
    local active = Locale.GetActiveLocale()
    local entry = registered[active]
    if entry and entry.strings[key] ~= nil then
        return entry.strings[key]
    end
    local en = registered["enUS"]
    if en and en.strings[key] ~= nil then
        return en.strings[key]
    end
    if fallback ~= nil then
        return fallback
    end
    return tostring(key)
end

function Locale.GetRegisteredLocales()
    local list = {}
    for _, entry in pairs(registered) do
        list[#list + 1] = {
            code = entry.code,
            name = entry.name,
        }
    end
    table.sort(list, function(a, b)
        if a.code == "enUS" then return true end
        if b.code == "enUS" then return false end
        return a.code < b.code
    end)
    return list
end

function Locale.GetLanguagePreference()
    return activeOverride
end

function Locale.SetLanguage(code)
    if type(code) ~= "string" or code == "" then
        return false
    end
    activeOverride = code
    if ns.DB and ns.DB.IsInitialized and ns.DB.IsInitialized() then
        local settings = ns.DB.GetSettings()
        if settings then
            settings.language = code
        end
    end
    ns.FireCallback("LOCALE_CHANGED", Locale.GetActiveLocale(), activeOverride)
    return true
end

function Locale.ApplySavedPreference()
    if ns.DB and ns.DB.IsInitialized and ns.DB.IsInitialized() then
        local settings = ns.DB.GetSettings()
        if settings and type(settings.language) == "string" and settings.language ~= "" then
            if activeOverride == "AUTO" then
                activeOverride = settings.language
            else
                settings.language = activeOverride
            end
        end
    end
end

-- Fallback metatable: activeLocale -> enUS -> key
ns.L = setmetatable({}, {
    __index = function(_, key)
        return Locale.GetString(key)
    end,
})

ns.RegisterLocale = Locale.RegisterLocale
ns.SetLanguage = Locale.SetLanguage
ns.GetActiveLocale = Locale.GetActiveLocale
ns.GetRegisteredLocales = Locale.GetRegisteredLocales
