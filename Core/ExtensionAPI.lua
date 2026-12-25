local _, ns = ...

local Ext = {}
ns.Ext = Ext

local extensions = {}          -- [extId] = manifest
local syncHandlers = {}        -- [extId] = fn
local mainTabs = {}            -- ordered array
local dossierSections = {}     -- ordered array
local contextMenuActions = {}  -- ordered array
local tooltipProviders = {}    -- array of { extId, fn }
local intelProviders = {}      -- [extId] = fn
local regSeq = 0

local function InsertOrdered(list, item)
    regSeq = regSeq + 1
    item._seq = regSeq
    item.order = item.order or 100
    -- Replace if same id already registered
    if item.id then
        for i = 1, #list do
            if list[i].id == item.id then
                list[i] = item
                table.sort(list, function(a, b)
                    if a.order ~= b.order then return a.order < b.order end
                    return a._seq < b._seq
                end)
                return true
            end
        end
    end
    list[#list + 1] = item
    table.sort(list, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a._seq < b._seq
    end)
    return true
end

function Ext.RegisterExtension(extId, manifest)
    if type(extId) ~= "string" or extId == "" or type(manifest) ~= "table" then
        return false
    end
    extensions[extId] = {
        id = extId,
        name = manifest.name or extId,
        version = manifest.version or "0.0.0",
        onEnable = manifest.onEnable,
        onDisable = manifest.onDisable,
    }
    ns.FireCallback("EXTENSION_REGISTERED", extId, extensions[extId])
    return true
end

function Ext.GetExtensions()
    local copy = {}
    for id, m in pairs(extensions) do
        copy[id] = { id = m.id, name = m.name, version = m.version }
    end
    return copy
end

-- Sync Bus hooks (transport wired by Core/Sync.lua in Phase 4)
function Ext.RegisterSyncHandler(extId, handlerFn)
    if type(extId) ~= "string" or extId == "" or type(handlerFn) ~= "function" then
        return false
    end
    syncHandlers[extId] = handlerFn
    return true
end

function Ext.DispatchSyncMessage(extId, senderFullName, msgType, payload, meta)
    local fn = syncHandlers[extId]
    if not fn then return false end
    local ok, err = pcall(fn, senderFullName, msgType, payload, meta)
    if not ok then
        ns.Warn("Extension sync handler error (" .. tostring(extId) .. "): " .. tostring(err))
        return false
    end
    return true
end

function Ext.SendToHouse(extId, msgType, payload)
    if ns._transport and ns._transport.SendToHouse then
        return ns._transport.SendToHouse(extId, msgType, payload)
    end
    return false, "TRANSPORT_NOT_READY"
end

function Ext.SendToPeer(extId, targetFullName, msgType, payload)
    if ns._transport and ns._transport.SendToPeer then
        return ns._transport.SendToPeer(extId, targetFullName, msgType, payload)
    end
    return false, "TRANSPORT_NOT_READY"
end

function Ext.GetVerifiedHouseMembers()
    if ns.House and ns.House.GetVerifiedMembers then
        return ns.House.GetVerifiedMembers()
    end
    return {}
end

function Ext.GetOnlineHouseMembers()
    if ns.House and ns.House.GetOnlineMembers then
        return ns.House.GetOnlineMembers()
    end
    return {}
end

-- UI extension slots
function Ext.RegisterMainTab(tabDef)
    if type(tabDef) ~= "table" or type(tabDef.id) ~= "string" or type(tabDef.label) ~= "string" then
        return false
    end
    return InsertOrdered(mainTabs, {
        id = tabDef.id,
        label = tabDef.label,
        order = tabDef.order,
        createFrame = tabDef.createFrame,
        onShow = tabDef.onShow,
    })
end

function Ext.GetMainTabs()
    return mainTabs
end

function Ext.RegisterDossierSection(sectionDef)
    if type(sectionDef) ~= "table" or type(sectionDef.id) ~= "string" or type(sectionDef.render) ~= "function" then
        return false
    end
    return InsertOrdered(dossierSections, {
        id = sectionDef.id,
        title = sectionDef.title or sectionDef.id,
        order = sectionDef.order,
        shouldShow = sectionDef.shouldShow,
        render = sectionDef.render,
    })
end

function Ext.GetDossierSections()
    return dossierSections
end

function Ext.RegisterContextMenuAction(actionDef)
    if type(actionDef) ~= "table" or type(actionDef.id) ~= "string" or type(actionDef.onClick) ~= "function" then
        return false
    end
    return InsertOrdered(contextMenuActions, {
        id = actionDef.id,
        label = actionDef.label or actionDef.id,
        order = actionDef.order,
        shouldShow = actionDef.shouldShow,
        onClick = actionDef.onClick,
    })
end

function Ext.GetContextMenuActions()
    return contextMenuActions
end

function Ext.RegisterTooltipProvider(providerFn)
    if type(providerFn) ~= "function" then
        return false
    end
    tooltipProviders[#tooltipProviders + 1] = providerFn
    return true
end

function Ext.GetTooltipProviders()
    return tooltipProviders
end

-- External data ingestion (used by built-in HeadHunter integration & future bridge plugins)
function Ext.IngestExternalPvPEvent(extId, event)
    if type(extId) ~= "string" or extId == "" or type(event) ~= "table" then
        return false, "INVALID_ARGUMENT"
    end
    if type(event.surname) ~= "string" or event.surname == "" then
        return false, "MISSING_SURNAME"
    end
    if type(event.kind) ~= "string" or event.kind == "" then
        return false, "MISSING_KIND"
    end

    if ns._externalPvPIngestor then
        return ns._externalPvPIngestor(extId, event)
    end

    -- Baseline Phase 1 deduplicated storage directly into DB.events
    local db = ns.DB.GetAccountDB()
    local ts = tonumber(event.ts) or ns.Api.GetServerTime()
    local bucket = math.floor(ts / 60)
    local extEventId = event.externalEventId
    if not extEventId or extEventId == "" then
        local victimKey = ns.Api.CompactName(event.victim or "") or "unknown"
        local killerKey = ns.Api.CompactName(event.killer or event.surname) or "unknown"
        extEventId = string.format("%s:%s:%s:%s:%d", extId, event.kind, victimKey, killerKey, bucket)
    end

    if db.events[extEventId] then
        return false, "DUPLICATE"
    end

    local fam = ns.DB.EnsureEnemyFamily(event.surname)
    if fam and ts > (fam.lastEventTs or 0) then
        fam.lastEventTs = ts
    end

    db.events[extEventId] = {
        id = extEventId,
        ts = ts,
        kind = event.kind,
        source = extId,
        surname = event.surname,
        killer = event.killer,
        victim = event.victim,
        againstMyHouse = event.againstMyHouse and true or false,
        tags = event.tags,
    }
    ns.FireCallback("EXTERNAL_PVP_INGESTED", extId, db.events[extEventId])
    return true, extEventId
end

function Ext.RegisterExternalIntelProvider(extId, providerFn)
    if type(extId) ~= "string" or extId == "" or type(providerFn) ~= "function" then
        return false
    end
    intelProviders[extId] = providerFn
    return true
end

function Ext.GetExternalIntelProviders()
    return intelProviders
end

-- Public global API contract (modeled after LockInventoryAPI)
FamilyLineAPI = {
    -- Locale contract
    RegisterLocale = ns.Locale.RegisterLocale,
    GetRegisteredLocales = ns.Locale.GetRegisteredLocales,
    GetActiveLocale = ns.Locale.GetActiveLocale,
    SetLanguage = ns.Locale.SetLanguage,

    -- Extension contract
    RegisterExtension = Ext.RegisterExtension,
    GetExtensions = Ext.GetExtensions,
    RegisterSyncHandler = Ext.RegisterSyncHandler,
    SendToHouse = Ext.SendToHouse,
    SendToPeer = Ext.SendToPeer,
    GetVerifiedHouseMembers = Ext.GetVerifiedHouseMembers,
    GetOnlineHouseMembers = Ext.GetOnlineHouseMembers,

    -- UI extension points
    RegisterMainTab = Ext.RegisterMainTab,
    GetMainTabs = Ext.GetMainTabs,
    RegisterDossierSection = Ext.RegisterDossierSection,
    GetDossierSections = Ext.GetDossierSections,
    RegisterContextMenuAction = Ext.RegisterContextMenuAction,
    GetContextMenuActions = Ext.GetContextMenuActions,
    RegisterTooltipProvider = Ext.RegisterTooltipProvider,
    GetTooltipProviders = Ext.GetTooltipProviders,

    -- External data bridge
    IngestExternalPvPEvent = Ext.IngestExternalPvPEvent,
    RegisterExternalIntelProvider = Ext.RegisterExternalIntelProvider,
    GetExternalIntelProviders = Ext.GetExternalIntelProviders,

    -- Event bus
    RegisterCallback = ns.RegisterCallback,
    UnregisterCallback = ns.UnregisterCallback,
}
