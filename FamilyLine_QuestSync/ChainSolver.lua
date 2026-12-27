if not FamilyLineAPI or (FamilyLineAPI.API_VERSION or 1) < 2 then return end

local _, extNs = ...

local Solver = {}
extNs.ChainSolver = Solver

Solver.MAX_DEPTH = 25

Solver.STATUS = {
    SYNCED = "SYNCED",
    ALREADY_COMPLETED = "ALREADY_COMPLETED",
    READY_TO_PICKUP = "READY_TO_PICKUP",
    NEEDS_PREREQS = "NEEDS_PREREQS",
    INELIGIBLE = "INELIGIBLE",
}

local function MakeStep(questId, meta, localActive, isTarget)
    local inLog = (localActive and localActive[questId] ~= nil) and true or false
    return {
        questId = questId,
        name = (meta and meta.name) or ("Quest #" .. tostring(questId)),
        requiredLevel = (meta and meta.requiredLevel) or 0,
        zoneName = meta and meta.zoneName or nil,
        starterNpcName = meta and meta.starterNpcName or nil,
        inLog = inLog,
        isTarget = isTarget and true or false,
    }
end

local function CheckEligibility(meta, localState, adapter)
    if not meta then return true, nil end
    if meta.requiredLevel and meta.requiredLevel > 0 and localState.level and localState.level > 0 then
        if localState.level < meta.requiredLevel then
            return false, "NEEDS_LEVEL:" .. tostring(meta.requiredLevel)
        end
    end
    if adapter then
        if not adapter.IsMaskMatch(meta.requiredRaces, localState.raceMask) then
            return false, "RACE_RESTRICTED"
        end
        if not adapter.IsMaskMatch(meta.requiredClasses, localState.classMask) then
            return false, "CLASS_RESTRICTED"
        end
    end
    return true, nil
end

-- Recursively resolves missing prerequisite steps in topological order (prerequisites first, target last).
-- Returns: orderedSteps (array of step tables), blockedReason (string or nil), altBranchesCount (number)
local function ResolveMissingChain(questId, localState, adapter, visited, depth)
    if depth > Solver.MAX_DEPTH then
        return {}, nil, 0
    end
    if visited[questId] then
        return {}, nil, 0 -- Cycle guard
    end
    if localState.isCompleted(questId) then
        return {}, nil, 0
    end

    local meta = adapter and adapter.GetQuestMeta(questId) or nil
    local eligible, reason = CheckEligibility(meta, localState, adapter)
    if not eligible then
        return nil, reason, 0
    end

    visited[questId] = true
    local prereqSteps = {}
    local seenInBranch = {}
    local altCount = 0

    local function AppendUnique(steps)
        for i = 1, #steps do
            local st = steps[i]
            if not seenInBranch[st.questId] then
                seenInBranch[st.questId] = true
                prereqSteps[#prereqSteps + 1] = st
            end
        end
    end

    if meta then
        -- 1. preQuestSingle (OR semantics: any ONE completed fulfills; otherwise pick shortest eligible branch)
        if type(meta.preQuestSingle) == "table" and #meta.preQuestSingle > 0 then
            local satisfied = false
            for i = 1, #meta.preQuestSingle do
                local preId = meta.preQuestSingle[i]
                if type(preId) == "number" and preId > 0 and localState.isCompleted(preId) then
                    satisfied = true
                    break
                end
            end

            if not satisfied then
                local bestBranch = nil
                local validBranchCount = 0
                for i = 1, #meta.preQuestSingle do
                    local preId = meta.preQuestSingle[i]
                    if type(preId) == "number" and preId > 0 then
                        local branchVisited = {}
                        for k, v in pairs(visited) do branchVisited[k] = v end
                        local subSteps, subErr = ResolveMissingChain(preId, localState, adapter, branchVisited, depth + 1)
                        if subSteps and not subErr then
                            validBranchCount = validBranchCount + 1
                            if not bestBranch or #subSteps < #bestBranch then
                                bestBranch = subSteps
                            end
                        end
                    end
                end
                if bestBranch then
                    AppendUnique(bestBranch)
                    if validBranchCount > 1 then
                        altCount = altCount + (validBranchCount - 1)
                    end
                end
            end
        end

        -- 2. preQuestGroup (AND semantics: ALL positive IDs must be completed; negative IDs ignored per QuestieDB rules)
        if type(meta.preQuestGroup) == "table" and #meta.preQuestGroup > 0 then
            for i = 1, #meta.preQuestGroup do
                local preId = meta.preQuestGroup[i]
                if type(preId) == "number" and preId > 0 and not localState.isCompleted(preId) then
                    local subSteps, subErr = ResolveMissingChain(preId, localState, adapter, visited, depth + 1)
                    if subErr then
                        visited[questId] = nil
                        return nil, subErr, altCount
                    end
                    if subSteps then
                        AppendUnique(subSteps)
                    end
                end
            end
        end
    end

    visited[questId] = nil
    local selfStep = MakeStep(questId, meta, localState.active, depth == 0)
    if not seenInBranch[questId] then
        prereqSteps[#prereqSteps + 1] = selfStep
    end
    return prereqSteps, nil, altCount
end

-- Compares a verified family member's active quests against local player state.
-- Produces per-quest classification AND a deduplicated combined topological catch-up checklist!
function Solver.SolveForFriend(friendSnapshot, localState, adapter)
    local result = {
        friendName = friendSnapshot and friendSnapshot.fullName or "Unknown",
        hasQuestieDB = (adapter and adapter.IsAvailable and adapter.IsAvailable()) and true or false,
        synced = {},
        completed = {},
        ready = {},
        needsPrereqs = {},
        ineligible = {},
        combinedSteps = {},
    }

    if type(friendSnapshot) ~= "table" or type(friendSnapshot.active) ~= "table" then
        return result
    end

    local localActive = localState.active or {}
    local isCompleted = localState.isCompleted or function() return false end
    local state = {
        level = localState.level or 0,
        raceMask = localState.raceMask or 0,
        classMask = localState.classMask or 0,
        active = localActive,
        isCompleted = isCompleted,
    }

    local qids = {}
    for qid in pairs(friendSnapshot.active) do
        qids[#qids + 1] = tonumber(qid)
    end
    table.sort(qids)

    local combinedSeen = {}
    local function AddToCombined(step)
        if not combinedSeen[step.questId] then
            combinedSeen[step.questId] = true
            result.combinedSteps[#result.combinedSteps + 1] = step
        end
    end

    for i = 1, #qids do
        local qid = qids[i]
        local friendQ = friendSnapshot.active[qid]
        local meta = (result.hasQuestieDB and adapter.GetQuestMeta(qid)) or nil
        local title = (meta and meta.name) or (friendQ and friendQ.title) or ("Quest #" .. tostring(qid))

        if localActive[qid] then
            result.synced[#result.synced + 1] = {
                questId = qid,
                name = title,
                status = Solver.STATUS.SYNCED,
                friendProgress = string.format("%d/%d", friendQ.done or 0, friendQ.total or 0),
                myProgress = string.format("%d/%d", localActive[qid].done or 0, localActive[qid].total or 0),
            }
        elseif isCompleted(qid) then
            result.completed[#result.completed + 1] = {
                questId = qid,
                name = title,
                status = Solver.STATUS.ALREADY_COMPLETED,
            }
        else
            local chain, blockedReason, altCount = ResolveMissingChain(qid, state, result.hasQuestieDB and adapter or nil, {}, 0)
            if blockedReason then
                result.ineligible[#result.ineligible + 1] = {
                    questId = qid,
                    name = title,
                    status = Solver.STATUS.INELIGIBLE,
                    reason = blockedReason,
                }
            elseif chain and #chain > 1 then
                result.needsPrereqs[#result.needsPrereqs + 1] = {
                    questId = qid,
                    name = title,
                    status = Solver.STATUS.NEEDS_PREREQS,
                    prereqCount = #chain - 1,
                    steps = chain,
                    alternativeBranches = altCount,
                }
                for s = 1, #chain do
                    AddToCombined(chain[s])
                end
            else
                local step = (chain and chain[1]) or MakeStep(qid, meta, localActive, true)
                result.ready[#result.ready + 1] = {
                    questId = qid,
                    name = title,
                    status = Solver.STATUS.READY_TO_PICKUP,
                    zoneName = step.zoneName,
                    starterNpcName = step.starterNpcName,
                    requiredLevel = step.requiredLevel,
                }
                AddToCombined(step)
            end
        end
    end

    return result
end
