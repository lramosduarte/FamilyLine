if not FamilyLineAPI or (FamilyLineAPI.API_VERSION or 1) < 2 then return end

local addonName, extNs = ...
local EXT_ID = "questsync"

local QAdapter = {}
extNs.QuestieAdapter = QAdapter

local bitlib = _G.bit or _G.bit32
if not bitlib and require then
    local ok, mod = pcall(require, "bit")
    if ok and mod then bitlib = mod end
end

local libRef = nil
local initTried = false
local metaCache = {}

-- Safely acquire QuestieDB via verified WoW: Forever public contract v7: GetLibQuestieDB(7, addonName)
function QAdapter.Init()
    if initTried and libRef then return true end
    initTried = true
    if type(_G.GetLibQuestieDB) == "function" then
        local ok, lib, err = pcall(_G.GetLibQuestieDB, 7, addonName or "FamilyLine_QuestSync")
        if ok and type(lib) == "table" and lib.Quest then
            libRef = lib
            if FamilyLineAPI.Log then
                FamilyLineAPI.Log("INFO", EXT_ID, "QuestieDB v7 adapter initialized.")
            end
            return true
        elseif FamilyLineAPI.Log then
            FamilyLineAPI.Log("DEBUG", EXT_ID, "QuestieDB v7 unavailable: " .. tostring(err or lib))
        end
    end
    return false
end

function QAdapter.ResetForTests(mockLib)
    libRef = mockLib
    initTried = (mockLib ~= nil)
    metaCache = {}
end

function QAdapter.IsAvailable()
    if not libRef and not initTried then
        QAdapter.Init()
    end
    return libRef ~= nil and libRef.Quest ~= nil
end

function QAdapter.GetPlayerRaceMask()
    local me = FamilyLineAPI.GetPlayerIdentity and FamilyLineAPI.GetPlayerIdentity()
    local raceId = me and me.raceId
    if not raceId and type(_G.UnitRace) == "function" then
        local _, _, rId = _G.UnitRace("player")
        raceId = rId
    end
    if not raceId then return nil end
    if libRef and libRef.Enum and libRef.Enum.raceMaskById and libRef.Enum.raceMaskById[raceId] then
        return libRef.Enum.raceMaskById[raceId]
    end
    if bitlib and bitlib.lshift then
        return bitlib.lshift(1, raceId - 1)
    end
    return nil
end

function QAdapter.GetPlayerClassMask()
    local me = FamilyLineAPI.GetPlayerIdentity and FamilyLineAPI.GetPlayerIdentity()
    local classId = me and me.classId
    if not classId and type(_G.UnitClass) == "function" then
        local _, _, cId = _G.UnitClass("player")
        classId = cId
    end
    if not classId then return nil end
    if bitlib and bitlib.lshift then
        return bitlib.lshift(1, classId - 1)
    end
    return nil
end

function QAdapter.IsMaskMatch(requiredMask, playerMask)
    if not requiredMask or requiredMask == 0 or not playerMask or playerMask == 0 then
        return true
    end
    if bitlib and bitlib.band then
        return bitlib.band(requiredMask, playerMask) ~= 0
    end
    return true
end

local function ResolveZoneName(zoneOrSort)
    if type(zoneOrSort) ~= "number" or zoneOrSort <= 0 then
        return nil
    end
    if _G.C_Map and type(_G.C_Map.GetAreaInfo) == "function" then
        local ok, areaName = pcall(_G.C_Map.GetAreaInfo, zoneOrSort)
        if ok and type(areaName) == "string" and areaName ~= "" then
            return areaName
        end
    end
    if libRef and libRef.Support and type(libRef.Support.Get) == "function" then
        local ok, zoneDB = pcall(libRef.Support.Get, "ZoneDB")
        if ok and type(zoneDB) == "table" then
            local fn = zoneDB.GetAreaName or zoneDB.GetZoneName
            if type(fn) == "function" then
                local ok2, areaName = pcall(fn, zoneOrSort)
                if ok2 and type(areaName) == "string" and areaName ~= "" then
                    return areaName
                end
            elseif type(zoneDB[zoneOrSort]) == "string" and zoneDB[zoneOrSort] ~= "" then
                return zoneDB[zoneOrSort]
            end
        end
    end
    return nil
end

function QAdapter.GetQuestMeta(questId)
    if type(questId) ~= "number" or questId <= 0 then return nil end
    if metaCache[questId] ~= nil then
        return metaCache[questId] or nil
    end
    if not QAdapter.IsAvailable() then return nil end

    local Q = libRef.Quest
    if Q.Exists and not Q.Exists(questId) then
        metaCache[questId] = false
        return nil
    end

    local name, startedBy, reqLevel, reqRaces, reqClasses, preGroup, preSingle, zoneOrSort, questLevel
    if Q.GetAll then
        local ok, packed = pcall(Q.GetAll, questId, {
            "name",
            "startedBy",
            "requiredLevel",
            "requiredRaces",
            "requiredClasses",
            "preQuestGroup",
            "preQuestSingle",
            "zoneOrSort",
            "questLevel",
        })
        if ok and type(packed) == "table" then
            name, startedBy, reqLevel, reqRaces, reqClasses, preGroup, preSingle, zoneOrSort, questLevel =
                packed[1], packed[2], packed[3], packed[4], packed[5], packed[6], packed[7], packed[8], packed[9]
        end
    else
        name = Q.name and Q.name(questId)
        startedBy = Q.startedBy and Q.startedBy(questId)
        reqLevel = Q.requiredLevel and Q.requiredLevel(questId)
        reqRaces = Q.requiredRaces and Q.requiredRaces(questId)
        reqClasses = Q.requiredClasses and Q.requiredClasses(questId)
        preGroup = Q.preQuestGroup and Q.preQuestGroup(questId)
        preSingle = Q.preQuestSingle and Q.preQuestSingle(questId)
        zoneOrSort = Q.zoneOrSort and Q.zoneOrSort(questId)
        questLevel = Q.questLevel and Q.questLevel(questId)
    end

    if not name and not preSingle and not preGroup and not startedBy then
        metaCache[questId] = false
        return nil
    end

    local starterNpcId, starterNpcName
    if type(startedBy) == "table" and type(startedBy[1]) == "table" and startedBy[1][1] then
        starterNpcId = startedBy[1][1]
        if libRef.Npc and libRef.Npc.name then
            local ok, npcName = pcall(libRef.Npc.name, starterNpcId)
            if ok and type(npcName) == "string" then
                starterNpcName = npcName
            end
        end
    end

    local zoneName = ResolveZoneName(zoneOrSort)

    local meta = {
        id = questId,
        name = name or ("Quest #" .. tostring(questId)),
        questLevel = tonumber(questLevel) or 0,
        requiredLevel = tonumber(reqLevel) or 0,
        requiredRaces = tonumber(reqRaces) or 0,
        requiredClasses = tonumber(reqClasses) or 0,
        preQuestSingle = type(preSingle) == "table" and preSingle or nil,
        preQuestGroup = type(preGroup) == "table" and preGroup or nil,
        zoneOrSort = zoneOrSort,
        zoneName = zoneName,
        starterNpcId = starterNpcId,
        starterNpcName = starterNpcName,
    }
    metaCache[questId] = meta
    return meta
end
