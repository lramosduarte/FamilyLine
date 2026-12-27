local _, ns = ...

local Ext = {}
ns.Ext = Ext

Ext.API_VERSION = 3

local extensions = {}            -- [extId] = manifest + runtime state
local extensionOrder = {}        -- ordered array of extIds
local syncHandlers = {}          -- [extId] = fn
local mainTabs = {}              -- ordered array
local dossierSections = {}       -- ordered array
local contextMenuActions = {}    -- ordered array
local tooltipProviders = {}      -- array of { extId = extId|nil, fn = fn, _seq = n }
local intelProviders = {}        -- [extId] = fn
local ledgerContributors = {}    -- ordered array of { id = extId, extId = extId, fn = fn, order = n, _seq = n }
local catalogProviders = {}      -- ordered array of { id = extId, extId = extId, provider = tbl, order = n, _seq = n }
local enemyFilters = {}          -- ordered array
local enemySortModes = {}        -- ordered array
local settingsOptions = {}       -- ordered array
local slashCommands = {}         -- [subcmdLower] = def
local regSeq = 0
local playerReadyFired = false

local RESERVED_SLASH_COMMANDS = {
    help = true,
    inspect = true,
    status = true,
    house = true,
    rep = true,
    logkill = true,
    rate = true,
    sync = true,
    sos = true,
    ext = true,
    debug = true,
    lang = true,
    version = true,
}

local function InsertOrdered(list, item)
    regSeq = regSeq + 1
    item._seq = regSeq
    item.order = item.order or 100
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

local function GetDisabledMap()
    if not (ns.DB and ns.DB.IsInitialized and ns.DB.IsInitialized()) then
        return nil
    end
    local settings = ns.DB.GetSettings()
    settings.disabledExtensions = settings.disabledExtensions or {}
    return settings.disabledExtensions
end

function Ext.IsExtensionEnabled(extId)
    if not extId or extId == "" then
        return true
    end
    local disabled = GetDisabledMap()
    if disabled and disabled[extId] ~= nil then
        return not disabled[extId]
    end
    local m = extensions[extId]
    if m and m.defaultEnabled == false then
        return false
    end
    return true
end

local function InvokeLifecycle(m, hookName)
    if not m then return true end
    local fn = m[hookName]
    if type(fn) ~= "function" then return true end
    local ok, err = pcall(fn)
    if not ok then
        ns.Warn("Extension " .. hookName .. " error (" .. tostring(m.id) .. "): " .. tostring(err))
        return false
    end
    return true
end

function Ext.RegisterExtension(extId, manifest)
    if type(extId) ~= "string" or extId == "" or type(manifest) ~= "table" then
        return false
    end
    local isNew = (extensions[extId] == nil)
    local prevActive = (extensions[extId] and extensions[extId]._active) and true or false
    extensions[extId] = {
        id = extId,
        name = manifest.name or extId,
        version = manifest.version or "0.0.0",
        description = manifest.description or "",
        category = manifest.category or "utility",
        defaultEnabled = (manifest.defaultEnabled ~= false),
        optionalDeps = manifest.optionalDeps,
        onEnable = manifest.onEnable,
        onDisable = manifest.onDisable,
        _active = prevActive,
    }
    if isNew then
        extensionOrder[#extensionOrder + 1] = extId
    end
    if playerReadyFired and Ext.IsExtensionEnabled(extId) and not extensions[extId]._active then
        extensions[extId]._active = true
        InvokeLifecycle(extensions[extId], "onEnable")
    end
    ns.FireCallback("EXTENSION_REGISTERED", extId, extensions[extId])
    return true
end

function Ext.EnableRegisteredExtensions()
    playerReadyFired = true
    for i = 1, #extensionOrder do
        local extId = extensionOrder[i]
        local m = extensions[extId]
        if m and Ext.IsExtensionEnabled(extId) and not m._active then
            m._active = true
            InvokeLifecycle(m, "onEnable")
        end
    end
end

function Ext.SetExtensionEnabled(extId, enabled)
    if type(extId) ~= "string" or extId == "" then
        return false, "INVALID_EXTENSION_ID"
    end
    local m = extensions[extId]
    if not m then
        return false, "EXTENSION_NOT_FOUND"
    end
    local want = enabled and true or false
    local disabled = GetDisabledMap()
    if disabled then
        disabled[extId] = not want
    end
    if want and not m._active then
        m._active = true
        InvokeLifecycle(m, "onEnable")
    elseif (not want) and m._active then
        m._active = false
        InvokeLifecycle(m, "onDisable")
    end
    if ns.Reputation and ns.Reputation.InvalidateIndex then
        ns.Reputation.InvalidateIndex()
    end
    ns.FireCallback("EXTENSION_TOGGLED", extId, want)
    ns.FireCallback("SETTINGS_CHANGED", "extension:" .. extId, want, extId)
    return true, want
end

function Ext.GetExtensions()
    local copy = {}
    for id, m in pairs(extensions) do
        copy[id] = {
            id = m.id,
            name = m.name,
            version = m.version,
            description = m.description,
            category = m.category,
            enabled = Ext.IsExtensionEnabled(id),
        }
    end
    return copy
end

function Ext.GetExtensionList()
    local list = {}
    for i = 1, #extensionOrder do
        local id = extensionOrder[i]
        local m = extensions[id]
        if m then
            list[#list + 1] = {
                id = m.id,
                name = m.name,
                version = m.version,
                description = m.description,
                category = m.category,
                enabled = Ext.IsExtensionEnabled(id),
            }
        end
    end
    table.sort(list, function(a, b)
        if a.category ~= b.category then return a.category < b.category end
        return a.name < b.name
    end)
    return list
end

-- Namespaced extension storage & settings
function Ext.GetExtensionDB(extId)
    return ns.DB and ns.DB.GetExtensionDB and ns.DB.GetExtensionDB(extId) or nil
end

function Ext.GetExtensionCharDB(extId)
    return ns.DB and ns.DB.GetExtensionCharDB and ns.DB.GetExtensionCharDB(extId) or nil
end

function Ext.GetExtensionSetting(extId, key, fallback)
    if type(extId) ~= "string" or extId == "" or type(key) ~= "string" or key == "" then
        return fallback
    end
    if ns.DB and ns.DB.IsInitialized and ns.DB.IsInitialized() then
        local settings = ns.DB.GetSettings()
        local extMap = settings.extensionSettings and settings.extensionSettings[extId]
        if extMap and extMap[key] ~= nil then
            return extMap[key]
        end
    end
    for i = 1, #settingsOptions do
        local opt = settingsOptions[i]
        if opt.extId == extId and opt.key == key and opt.default ~= nil then
            return opt.default
        end
    end
    return fallback
end

function Ext.SetExtensionSetting(extId, key, value)
    if type(extId) ~= "string" or extId == "" or type(key) ~= "string" or key == "" then
        return false
    end
    local settings = ns.DB.GetSettings()
    settings.extensionSettings = settings.extensionSettings or {}
    settings.extensionSettings[extId] = settings.extensionSettings[extId] or {}
    settings.extensionSettings[extId][key] = value
    for i = 1, #settingsOptions do
        local opt = settingsOptions[i]
        if opt.extId == extId and opt.key == key and type(opt.onChange) == "function" then
            pcall(opt.onChange, value)
        end
    end
    ns.FireCallback("SETTINGS_CHANGED", key, value, extId)
    return true
end

function Ext.RegisterSettingsOption(optDef)
    if type(optDef) ~= "table" or type(optDef.extId) ~= "string" or optDef.extId == ""
        or type(optDef.key) ~= "string" or optDef.key == "" then
        return false
    end
    local optId = optDef.extId .. ":" .. optDef.key
    return InsertOrdered(settingsOptions, {
        id = optId,
        extId = optDef.extId,
        key = optDef.key,
        label = optDef.label or optDef.key,
        locKey = optDef.locKey,
        tooltip = optDef.tooltip,
        type = optDef.type or "checkbox",
        default = optDef.default,
        order = optDef.order,
        onChange = optDef.onChange,
    })
end

function Ext.GetSettingsOptions(includeDisabled)
    local out = {}
    for i = 1, #settingsOptions do
        local opt = settingsOptions[i]
        if includeDisabled or Ext.IsExtensionEnabled(opt.extId) then
            out[#out + 1] = opt
        end
    end
    return out
end

-- Sync Bus hooks (transport wired by Core/Sync.lua)
function Ext.RegisterSyncHandler(extId, handlerFn)
    if type(extId) ~= "string" or extId == "" or type(handlerFn) ~= "function" then
        return false
    end
    syncHandlers[extId] = handlerFn
    return true
end

function Ext.DispatchSyncMessage(extId, senderFullName, msgType, payload, meta)
    if not Ext.IsExtensionEnabled(extId) then return false end
    local fn = syncHandlers[extId]
    if not fn then return false end
    local ok, res = pcall(fn, senderFullName, msgType, payload, meta)
    if not ok then
        ns.Warn("Extension sync handler error (" .. tostring(extId) .. "): " .. tostring(res))
        return false
    end
    return res ~= false
end

function Ext.SendToHouse(extId, msgType, payload)
    if not Ext.IsExtensionEnabled(extId) then
        return false, "EXTENSION_DISABLED"
    end
    if ns._transport and ns._transport.SendToHouse then
        return ns._transport.SendToHouse(extId, msgType, payload)
    end
    return false, "TRANSPORT_NOT_READY"
end

function Ext.SendToPeer(extId, targetFullName, msgType, payload)
    if not Ext.IsExtensionEnabled(extId) then
        return false, "EXTENSION_DISABLED"
    end
    if ns._transport and ns._transport.SendToPeer then
        return ns._transport.SendToPeer(extId, targetFullName, msgType, payload)
    end
    return false, "TRANSPORT_NOT_READY"
end

-- UI extension slots
function Ext.RegisterMainTab(tabDef)
    if type(tabDef) ~= "table" or type(tabDef.id) ~= "string"
        or (type(tabDef.label) ~= "string" and type(tabDef.locKey) ~= "string") then
        return false
    end
    local ok = InsertOrdered(mainTabs, {
        id = tabDef.id,
        extId = tabDef.extId,
        label = tabDef.label or (tabDef.locKey and ns.L[tabDef.locKey]) or tabDef.id,
        locKey = tabDef.locKey,
        order = tabDef.order,
        width = tabDef.width,
        createFrame = tabDef.createFrame,
        onShow = tabDef.onShow,
        onHide = tabDef.onHide,
    })
    if ok then
        ns.FireCallback("MAIN_TABS_CHANGED", tabDef.id)
    end
    return ok
end

function Ext.GetMainTabs(includeDisabled)
    local out = {}
    for i = 1, #mainTabs do
        local t = mainTabs[i]
        if includeDisabled or Ext.IsExtensionEnabled(t.extId) then
            out[#out + 1] = t
        end
    end
    return out
end

function Ext.RegisterDossierSection(sectionDef)
    if type(sectionDef) ~= "table" or type(sectionDef.id) ~= "string" or type(sectionDef.render) ~= "function" then
        return false
    end
    return InsertOrdered(dossierSections, {
        id = sectionDef.id,
        extId = sectionDef.extId,
        title = sectionDef.title or sectionDef.id,
        locKey = sectionDef.locKey,
        order = sectionDef.order,
        shouldShow = sectionDef.shouldShow,
        render = sectionDef.render,
    })
end

function Ext.GetDossierSections()
    local out = {}
    for i = 1, #dossierSections do
        local s = dossierSections[i]
        if Ext.IsExtensionEnabled(s.extId) then
            out[#out + 1] = s
        end
    end
    return out
end

function Ext.RegisterContextMenuAction(actionDef)
    if type(actionDef) ~= "table" or type(actionDef.id) ~= "string" or type(actionDef.onClick) ~= "function" then
        return false
    end
    return InsertOrdered(contextMenuActions, {
        id = actionDef.id,
        extId = actionDef.extId,
        label = actionDef.label or actionDef.id,
        locKey = actionDef.locKey,
        order = actionDef.order,
        shouldShow = actionDef.shouldShow,
        onClick = actionDef.onClick,
    })
end

function Ext.GetContextMenuActions()
    local out = {}
    for i = 1, #contextMenuActions do
        local a = contextMenuActions[i]
        if Ext.IsExtensionEnabled(a.extId) then
            out[#out + 1] = a
        end
    end
    return out
end

-- Backward compatible: accepts (providerFn) or (extId, providerFn)
function Ext.RegisterTooltipProvider(extIdOrFn, maybeFn)
    local extId, providerFn
    if type(extIdOrFn) == "function" then
        extId = nil
        providerFn = extIdOrFn
    elseif type(extIdOrFn) == "string" and extIdOrFn ~= "" and type(maybeFn) == "function" then
        extId = extIdOrFn
        providerFn = maybeFn
    else
        return false
    end
    regSeq = regSeq + 1
    tooltipProviders[#tooltipProviders + 1] = { extId = extId, fn = providerFn, _seq = regSeq }
    return true
end

function Ext.GetTooltipProviders()
    local out = {}
    for i = 1, #tooltipProviders do
        local p = tooltipProviders[i]
        if Ext.IsExtensionEnabled(p.extId) then
            out[#out + 1] = p.fn
        end
    end
    return out
end

-- External data ingestion & read-only enemy intelligence / catalog hooks
function Ext.IngestExternalPvPEvent(extId, event)
    if type(extId) ~= "string" or extId == "" or type(event) ~= "table" then
        return false, "INVALID_ARGUMENT"
    end
    if not Ext.IsExtensionEnabled(extId) then
        return false, "EXTENSION_DISABLED"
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
    local out = {}
    for extId, fn in pairs(intelProviders) do
        if Ext.IsExtensionEnabled(extId) then
            out[extId] = fn
        end
    end
    return out
end

function Ext.RegisterEnemyLedgerContributor(extId, contributorFn, order)
    if type(extId) ~= "string" or extId == "" or type(contributorFn) ~= "function" then
        return false
    end
    local ok = InsertOrdered(ledgerContributors, {
        id = extId,
        extId = extId,
        fn = contributorFn,
        order = order or 100,
    })
    if ok and ns.Reputation and ns.Reputation.InvalidateIndex then
        ns.Reputation.InvalidateIndex()
    end
    return ok
end

function Ext.GetEnemyLedgerContributors()
    local out = {}
    for i = 1, #ledgerContributors do
        local c = ledgerContributors[i]
        if Ext.IsExtensionEnabled(c.extId) then
            out[#out + 1] = c
        end
    end
    return out
end

function Ext.RegisterEnemyCatalogProvider(extId, providerTbl, order)
    if type(extId) ~= "string" or extId == "" or type(providerTbl) ~= "table" then
        return false
    end
    return InsertOrdered(catalogProviders, {
        id = extId,
        extId = extId,
        provider = providerTbl,
        order = order or 100,
    })
end

function Ext.GetEnemyCatalogProviders()
    local out = {}
    for i = 1, #catalogProviders do
        local c = catalogProviders[i]
        if Ext.IsExtensionEnabled(c.extId) then
            out[#out + 1] = c
        end
    end
    return out
end

function Ext.RegisterEnemyFilter(filterDef)
    if type(filterDef) ~= "table" or type(filterDef.id) ~= "string" or type(filterDef.predicate) ~= "function" then
        return false
    end
    return InsertOrdered(enemyFilters, {
        id = filterDef.id,
        extId = filterDef.extId,
        label = filterDef.label or filterDef.id,
        locKey = filterDef.locKey,
        activeLabel = filterDef.activeLabel,
        activeLocKey = filterDef.activeLocKey,
        isAvailable = filterDef.isAvailable,
        order = filterDef.order,
        predicate = filterDef.predicate,
    })
end

function Ext.GetEnemyFilters()
    local out = {}
    for i = 1, #enemyFilters do
        local f = enemyFilters[i]
        if Ext.IsExtensionEnabled(f.extId) then
            local avail = true
            if type(f.isAvailable) == "function" then
                local ok, res = pcall(f.isAvailable)
                avail = ok and (res and true or false)
            end
            if avail then
                out[#out + 1] = f
            end
        end
    end
    return out
end

function Ext.RegisterEnemySortMode(sortDef)
    if type(sortDef) ~= "table" or type(sortDef.id) ~= "string" or type(sortDef.compare) ~= "function" then
        return false
    end
    return InsertOrdered(enemySortModes, {
        id = sortDef.id,
        extId = sortDef.extId,
        label = sortDef.label or sortDef.id,
        locKey = sortDef.locKey,
        isAvailable = sortDef.isAvailable,
        order = sortDef.order,
        compare = sortDef.compare,
    })
end

function Ext.GetEnemySortModes()
    local out = {}
    for i = 1, #enemySortModes do
        local s = enemySortModes[i]
        if Ext.IsExtensionEnabled(s.extId) then
            local avail = true
            if type(s.isAvailable) == "function" then
                local ok, res = pcall(s.isAvailable)
                avail = ok and (res and true or false)
            end
            if avail then
                out[#out + 1] = s
            end
        end
    end
    return out
end

-- Slash command hook
function Ext.RegisterSlashCommand(subcmd, def)
    if type(subcmd) ~= "string" or subcmd == "" or type(def) ~= "table" or type(def.handler) ~= "function" then
        return false, "INVALID_ARGUMENT"
    end
    local key = subcmd:lower():match("^%s*(.-)%s*$")
    if not key or key == "" or RESERVED_SLASH_COMMANDS[key] then
        return false, "RESERVED_COMMAND"
    end
    slashCommands[key] = {
        subcmd = key,
        extId = def.extId,
        usage = def.usage or ("/fl " .. key),
        helpText = def.helpText or "",
        handler = def.handler,
    }
    return true
end

function Ext.GetSlashCommands()
    local list = {}
    for _, def in pairs(slashCommands) do
        if Ext.IsExtensionEnabled(def.extId) then
            list[#list + 1] = def
        end
    end
    table.sort(list, function(a, b) return a.subcmd < b.subcmd end)
    return list
end

function Ext.DispatchSlashCommand(subcmd, arg)
    local key = type(subcmd) == "string" and subcmd:lower() or ""
    local def = slashCommands[key]
    if not def or not Ext.IsExtensionEnabled(def.extId) then
        return false
    end
    local ok, err = pcall(def.handler, arg or "")
    if not ok then
        ns.Warn("Extension slash command error (/fl " .. key .. "): " .. tostring(err))
    end
    return true
end

-- Read-only Core Query & Platform Facade (keeps extensions decoupled from private ns.*)
function Ext.GetVerifiedHouseMembers(houseId)
    if ns.House and ns.House.GetVerifiedMembers then
        return ns.House.GetVerifiedMembers(houseId)
    end
    return {}
end

function Ext.GetOnlineHouseMembers(houseId, maxAgeSeconds)
    if ns.House and ns.House.GetOnlineMembers then
        return ns.House.GetOnlineMembers(houseId, maxAgeSeconds)
    end
    return {}
end

function Ext.GetMyHouse()
    return ns.House and ns.House.GetMyHouse and ns.House.GetMyHouse() or nil
end

function Ext.GetHouse(houseId)
    return ns.House and ns.House.GetHouse and ns.House.GetHouse(houseId) or nil
end

function Ext.GetAllHouses()
    local db = ns.DB and ns.DB.GetAccountDB and ns.DB.GetAccountDB()
    local out = {}
    for id, h in pairs((db and db.houses) or {}) do
        out[id] = h
    end
    return out
end

function Ext.IsVerifiedMember(houseId, fullName)
    local house = houseId and Ext.GetHouse(houseId) or Ext.GetMyHouse()
    if not house or not ns.House or not ns.House.GetMember then
        return false
    end
    return ns.House.GetMember(house, fullName) ~= nil
end

function Ext.GetHouseDiplomacy(targetHouseId)
    if ns.House and ns.House.GetDiplomacy then
        return ns.House.GetDiplomacy(targetHouseId)
    end
    return "NEUTRAL"
end

function Ext.GetCharacterDiplomacy(fullName, optionalHouseId)
    if ns.House and ns.House.GetCharacterDiplomacy then
        return ns.House.GetCharacterDiplomacy(fullName, optionalHouseId)
    end
    return "NEUTRAL", "NONE", nil
end

function Ext.GetGroupedSameFactionFamilies(optionalHouseId)
    if ns.House and ns.House.GetGroupedSameFactionFamilies then
        return ns.House.GetGroupedSameFactionFamilies(optionalHouseId)
    end
    return {}
end

function Ext.SetUnverifiedFamilyDiplomacy(surname, status)
    if ns.House and ns.House.SetUnverifiedFamilyDiplomacy then
        return ns.House.SetUnverifiedFamilyDiplomacy(surname, status)
    end
    return false, "HOUSE_NOT_READY"
end

function Ext.IsHouseLeader(houseId)
    local house = houseId and Ext.GetHouse(houseId) or Ext.GetMyHouse()
    if not house or not ns.House or not ns.House.IsLeader then
        return false
    end
    return ns.House.IsLeader(house)
end

function Ext.SetHouseDiplomacy(targetHouseId, status)
    if ns.House and ns.House.SetDiplomacy then
        return ns.House.SetDiplomacy(targetHouseId, status)
    end
    return false, "HOUSE_NOT_READY"
end

function Ext.SetEnemyFeud(surname, status)
    if ns.House and ns.House.SetEnemyFeud then
        return ns.House.SetEnemyFeud(surname, status)
    end
    return false, "HOUSE_NOT_READY"
end

function Ext.GetEnemyFeud(surname, optionalHouseId)
    if ns.House and ns.House.GetEnemyFeud then
        return ns.House.GetEnemyFeud(surname, optionalHouseId)
    end
    return "NONE"
end

function Ext.GetHouseEnemyFeuds(optionalHouseId)
    if ns.House and ns.House.GetEnemyFeuds then
        return ns.House.GetEnemyFeuds(optionalHouseId)
    end
    return {}
end

function Ext.GetAlliedRelationsForTarget(targetKeyOrSurname, opts)
    if ns.House and ns.House.GetAlliedRelationsForTarget then
        return ns.House.GetAlliedRelationsForTarget(targetKeyOrSurname, opts)
    end
    return {}
end

function Ext.GetCharacterVerificationState(fullName, optionalHouseId)
    if ns.House and ns.House.GetCharacterVerificationState then
        return ns.House.GetCharacterVerificationState(fullName, optionalHouseId)
    end
    return "UNLINKED", nil, nil
end

function Ext.GetEnemyLedger(surname, nowTs)
    if ns.Reputation and ns.Reputation.GetEnemyLedger then
        return ns.Reputation.GetEnemyLedger(surname, nowTs)
    end
    return nil
end

function Ext.ListEnemyFamilies(period, searchQuery, filterIdOrWantedOnly, sortBy)
    if ns.LedgerFrame and ns.LedgerFrame.QueryEnemyFamilies then
        return ns.LedgerFrame.QueryEnemyFamilies(period, searchQuery, filterIdOrWantedOnly, sortBy)
    end
    return {}
end

function Ext.GetSameFactionSummary(targetKey)
    if ns.Reputation and ns.Reputation.GetSameFactionSummary then
        return ns.Reputation.GetSameFactionSummary(targetKey)
    end
    return nil
end

function Ext.InvalidateReputationIndex()
    if ns.Reputation and ns.Reputation.InvalidateIndex then
        ns.Reputation.InvalidateIndex()
    end
end

function Ext.OpenDossierForSurname(surname, isEnemy)
    if ns.DossierFrame and ns.DossierFrame.OpenForSurname then
        return ns.DossierFrame.OpenForSurname(surname, isEnemy)
    end
    return nil
end

function Ext.OpenDossierForHouse(houseId)
    if ns.DossierFrame and ns.DossierFrame.OpenForHouse then
        return ns.DossierFrame.OpenForHouse(houseId)
    end
    return nil
end

function Ext.OpenDossierForPlayer(fullName, opts)
    if not (ns.DossierFrame and ns.DossierFrame.OpenForContext) then
        return nil
    end
    opts = opts or {}
    local first, sur = ns.Api.SplitFullName(fullName or "")
    local surname = opts.surname or sur
    if not surname then return nil end
    return ns.DossierFrame.OpenForContext({
        fullName = fullName or (first and (first .. " " .. surname)) or surname,
        surname = surname,
        surnameKey = ns.Api.NormalizeSurnameKey(surname),
        houseId = opts.houseId,
        isEnemy = opts.isEnemy and true or false,
        isFriend = not (opts.isEnemy and true or false),
    })
end

function Ext.OpenDossierForContext(ctx)
    if ns.DossierFrame and ns.DossierFrame.OpenForContext then
        return ns.DossierFrame.OpenForContext(ctx)
    end
    return nil
end

-- Public global API contract (v2, backward-compatible with v1)
FamilyLineAPI = {
    API_VERSION = Ext.API_VERSION,
    CORE_VERSION = ns.version,

    -- Locale contract
    RegisterLocale = ns.Locale.RegisterLocale,
    RegisterExtensionStrings = ns.Locale.RegisterExtensionStrings,
    GetRegisteredLocales = ns.Locale.GetRegisteredLocales,
    GetActiveLocale = ns.Locale.GetActiveLocale,
    SetLanguage = ns.Locale.SetLanguage,
    GetString = ns.Locale.GetString,

    -- Extension lifecycle & settings
    RegisterExtension = Ext.RegisterExtension,
    GetExtensions = Ext.GetExtensions,
    GetExtensionList = Ext.GetExtensionList,
    IsExtensionEnabled = Ext.IsExtensionEnabled,
    SetExtensionEnabled = Ext.SetExtensionEnabled,
    GetExtensionDB = Ext.GetExtensionDB,
    GetExtensionCharDB = Ext.GetExtensionCharDB,
    RegisterSettingsOption = Ext.RegisterSettingsOption,
    GetSettingsOptions = Ext.GetSettingsOptions,
    GetExtensionSetting = Ext.GetExtensionSetting,
    SetExtensionSetting = Ext.SetExtensionSetting,

    -- Sync bus
    RegisterSyncHandler = Ext.RegisterSyncHandler,
    SendToHouse = Ext.SendToHouse,
    SendToPeer = Ext.SendToPeer,

    -- Platform & identity helpers
    GetPlayerIdentity = function() return ns.Api.SafeUnitIdentity("player") end,
    CompactName = function(name) return ns.Api.CompactName(name) end,
    NormalizeSurnameKey = function(s) return ns.Api.NormalizeSurnameKey(s) end,
    SplitFullName = function(raw) return ns.Api.SplitFullName(raw) end,
    BuildFullName = function(f, s) return ns.Api.BuildFullName(f, s) end,
    SameCharacter = function(a, b) return ns.Api.SameCharacter(a, b) end,
    GetServerTime = function() return ns.Api.GetServerTime() end,
    GetWeeklyResetTimestamp = function(ts) return ns.DB.GetWeeklyResetTimestamp(ts) end,
    GetMonthlyWindowStart = function(ts) return ns.DB.GetMonthlyWindowStart(ts) end,
    InCombatLockdown = function() return ns.Api.InCombatLockdown() end,
    After = function(delay, fn) return ns.Api.After(delay, fn) end,
    GetZoneText = function() return ns.Api.GetZoneText() end,
    GetActiveQuests = function() return ns.Api.GetActiveQuests() end,
    IsQuestCompleted = function(qid) return ns.Api.IsQuestCompleted(qid) end,
    Log = function(level, extId, msg)
        ns.RecordLog(tostring(level or "EXT"), "[" .. tostring(extId or "ext") .. "] " .. tostring(msg))
    end,
    Print = ns.Print,
    Warn = ns.Warn,
    Debug = ns.Debug,

    -- Read-only House & Reputation query facade
    GetMyHouse = Ext.GetMyHouse,
    GetHouse = Ext.GetHouse,
    GetAllHouses = Ext.GetAllHouses,
    GetVerifiedHouseMembers = Ext.GetVerifiedHouseMembers,
    GetOnlineHouseMembers = Ext.GetOnlineHouseMembers,
    IsVerifiedMember = Ext.IsVerifiedMember,
    IsHouseLeader = Ext.IsHouseLeader,
    GetHouseDiplomacy = Ext.GetHouseDiplomacy,
    GetCharacterDiplomacy = Ext.GetCharacterDiplomacy,
    GetGroupedSameFactionFamilies = Ext.GetGroupedSameFactionFamilies,
    SetHouseDiplomacy = Ext.SetHouseDiplomacy,
    SetUnverifiedFamilyDiplomacy = Ext.SetUnverifiedFamilyDiplomacy,
    SetEnemyFeud = Ext.SetEnemyFeud,
    GetEnemyFeud = Ext.GetEnemyFeud,
    GetHouseEnemyFeuds = Ext.GetHouseEnemyFeuds,
    GetAlliedRelationsForTarget = Ext.GetAlliedRelationsForTarget,
    GetCharacterVerificationState = Ext.GetCharacterVerificationState,
    GetEnemyLedger = Ext.GetEnemyLedger,
    ListEnemyFamilies = Ext.ListEnemyFamilies,
    GetSameFactionSummary = Ext.GetSameFactionSummary,
    GetEnemyTier = function(score) return ns.Reputation and ns.Reputation.GetEnemyTier(score) or nil end,
    GetSameFactionTier = function(score) return ns.Reputation and ns.Reputation.GetSameFactionTier(score) or nil end,
    InvalidateReputationIndex = Ext.InvalidateReputationIndex,

    -- Dossier navigation
    OpenDossierForSurname = Ext.OpenDossierForSurname,
    OpenDossierForHouse = Ext.OpenDossierForHouse,
    OpenDossierForPlayer = Ext.OpenDossierForPlayer,
    OpenDossierForContext = Ext.OpenDossierForContext,

    -- UI extension points
    RegisterMainTab = Ext.RegisterMainTab,
    GetMainTabs = Ext.GetMainTabs,
    RegisterDossierSection = Ext.RegisterDossierSection,
    GetDossierSections = Ext.GetDossierSections,
    RegisterContextMenuAction = Ext.RegisterContextMenuAction,
    GetContextMenuActions = Ext.GetContextMenuActions,
    RegisterTooltipProvider = Ext.RegisterTooltipProvider,
    GetTooltipProviders = Ext.GetTooltipProviders,

    -- External data, intelligence & catalog hooks
    IngestExternalPvPEvent = Ext.IngestExternalPvPEvent,
    RegisterExternalIntelProvider = Ext.RegisterExternalIntelProvider,
    GetExternalIntelProviders = Ext.GetExternalIntelProviders,
    RegisterEnemyLedgerContributor = Ext.RegisterEnemyLedgerContributor,
    GetEnemyLedgerContributors = Ext.GetEnemyLedgerContributors,
    RegisterEnemyCatalogProvider = Ext.RegisterEnemyCatalogProvider,
    GetEnemyCatalogProviders = Ext.GetEnemyCatalogProviders,
    RegisterEnemyFilter = Ext.RegisterEnemyFilter,
    GetEnemyFilters = Ext.GetEnemyFilters,
    RegisterEnemySortMode = Ext.RegisterEnemySortMode,
    GetEnemySortModes = Ext.GetEnemySortModes,

    -- Slash commands
    RegisterSlashCommand = Ext.RegisterSlashCommand,
    GetSlashCommands = Ext.GetSlashCommands,

    -- Event bus
    RegisterCallback = ns.RegisterCallback,
    UnregisterCallback = ns.UnregisterCallback,
    FireCallback = ns.FireCallback,
}
