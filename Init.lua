local ADDON_NAME, ns = ...

ns.name = ADDON_NAME or "FamilyLine"
ns.title = "FamilyLine"
ns.ADDON_PREFIX = "FamLn1"
ns.PROTOCOL_VERSION = 1
ns.SCHEMA_VERSION = 1
ns.debugMode = false

local function ResolveVersion()
    local meta
    if C_AddOns and C_AddOns.GetAddOnMetadata then
        meta = C_AddOns.GetAddOnMetadata(ns.name, "Version")
    elseif GetAddOnMetadata then
        meta = GetAddOnMetadata(ns.name, "Version")
    end
    if not meta or meta == "" or meta:find("@project%-version@") then
        return "0.1.0", true
    end
    return meta, false
end

ns.version, ns.isDevBuild = ResolveVersion()
ns.debugMode = ns.isDevBuild and true or false

local PREFIX_CHAT = "|cff33ccff[FamilyLine]|r "
local PREFIX_WARN = "|cffffaa00[FamilyLine]|r "
local PREFIX_DEBUG = "|cff999999[FamilyLine Debug]|r "

local MAX_LOG_ENTRIES = 200
local pendingLogs = {}

function ns.RecordLog(level, msg)
    local ts = (ns.Api and ns.Api.GetServerTime and ns.Api.GetServerTime()) or (time and time()) or 0
    local entry = string.format("[%d][%s] %s", ts, tostring(level), tostring(msg))
    if ns.DB and ns.DB.IsInitialized and ns.DB.IsInitialized() then
        local db = ns.DB.GetAccountDB()
        db.debugLog = db.debugLog or {}
        if #pendingLogs > 0 then
            for i = 1, #pendingLogs do
                db.debugLog[#db.debugLog + 1] = pendingLogs[i]
            end
            pendingLogs = {}
        end
        db.debugLog[#db.debugLog + 1] = entry
        while #db.debugLog > MAX_LOG_ENTRIES do
            table.remove(db.debugLog, 1)
        end
    else
        pendingLogs[#pendingLogs + 1] = entry
        if #pendingLogs > MAX_LOG_ENTRIES then
            table.remove(pendingLogs, 1)
        end
    end
end

function ns.FlushPendingLogs()
    if not (ns.DB and ns.DB.IsInitialized and ns.DB.IsInitialized()) then return end
    if #pendingLogs == 0 then return end
    local db = ns.DB.GetAccountDB()
    db.debugLog = db.debugLog or {}
    for i = 1, #pendingLogs do
        db.debugLog[#db.debugLog + 1] = pendingLogs[i]
    end
    pendingLogs = {}
    while #db.debugLog > MAX_LOG_ENTRIES do
        table.remove(db.debugLog, 1)
    end
end

function ns.Print(msg)
    local text = tostring(msg)
    ns.RecordLog("INFO", text)
    print(PREFIX_CHAT .. text)
end

function ns.Warn(msg)
    local text = tostring(msg)
    ns.RecordLog("WARN", text)
    print(PREFIX_WARN .. text)
end

function ns.Debug(msg)
    local text = tostring(msg)
    if ns.debugMode then
        ns.RecordLog("DEBUG", text)
        print(PREFIX_DEBUG .. text)
    end
end

-- Simple deterministic callback bus
ns._callbacks = {}

function ns.RegisterCallback(event, fn)
    if type(event) ~= "string" or event == "" or type(fn) ~= "function" then
        return false
    end
    local list = ns._callbacks[event]
    if not list then
        list = {}
        ns._callbacks[event] = list
    end
    for i = 1, #list do
        if list[i] == fn then
            return true
        end
    end
    list[#list + 1] = fn
    return true
end

function ns.UnregisterCallback(event, fn)
    local list = ns._callbacks[event]
    if not list then return false end
    for i = #list, 1, -1 do
        if list[i] == fn then
            table.remove(list, i)
            return true
        end
    end
    return false
end

function ns.FireCallback(event, ...)
    local list = ns._callbacks[event]
    if not list or #list == 0 then return 0 end
    local snapshot = {}
    for i = 1, #list do
        snapshot[i] = list[i]
    end
    local count = 0
    for i = 1, #snapshot do
        local ok, err = pcall(snapshot[i], ...)
        if not ok then
            ns.Warn("Callback error (" .. tostring(event) .. "): " .. tostring(err))
        else
            count = count + 1
        end
    end
    return count
end
