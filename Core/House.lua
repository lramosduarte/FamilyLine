local _, ns = ...

local House = {}
ns.House = House

House.ROLE = {
    PATRIARCH = "PATRIARCH",
    ELDER = "ELDER",
    MEMBER = "MEMBER",
}

House.VERIFY_POLICY = {
    LEADERS_ONLY = "LEADERS_ONLY",
    ANY_VERIFIED_MEMBER = "ANY_VERIFIED_MEMBER",
}

House.JOIN_POLICY = {
    INVITE_ONLY = "INVITE_ONLY",
    PASSWORD_AUTO = "PASSWORD_AUTO",
    PASSWORD_APPROVAL = "PASSWORD_APPROVAL",
}

House.DIPLOMACY = {
    ALLIED = "ALLIED",
    NEUTRAL = "NEUTRAL",
    RIVAL = "RIVAL",
}

House.FEUD = {
    NONE = "NONE",
    SWORN_ENEMY = "SWORN_ENEMY",
}

House.ENEMY_DIPLO_PREFIX = "enemy:"
House.CHAR_DIPLO_PREFIX = "char:"

House.STATE = {
    VERIFIED = "VERIFIED",
    DENIED = "DENIED",
    UNLINKED = "UNLINKED",
}

House.RELATIONS = {
    "Father",
    "Mother",
    "Brother",
    "Sister",
    "Son",
    "Daughter",
    "Spouse",
    "Cousin",
    "Uncle",
    "Aunt",
    "Grandparent",
    "Alt",
}

local MAX_RELATION_LEN = 24
local onlineMembers = {} -- [compactKey] = lastSeenTs

local function Now()
    return ns.Api.GetServerTime()
end

local function NormalizeRelation(relation)
    if not relation then return nil end
    local s = tostring(relation):match("^%s*(.-)%s*$")
    if s == "" then return nil end
    if #s > MAX_RELATION_LEN then
        s = s:sub(1, MAX_RELATION_LEN)
    end
    return s
end

local function SanitizeChannelName(name)
    if not name then return nil end
    local s = tostring(name):gsub("[^%w_]", "")
    if s == "" then return nil end
    return s:sub(1, 31)
end

local function GetActorIdentity(overrideFullName)
    if overrideFullName and overrideFullName ~= "" then
        local first, surname = ns.Api.SplitFullName(overrideFullName)
        local full = ns.Api.BuildFullName(first, surname)
        if not full then return nil end
        return {
            fullName = full,
            firstName = first,
            surname = surname,
            surnameKey = ns.Api.NormalizeSurnameKey(surname),
            compactKey = ns.Api.CompactName(full),
        }
    end
    return ns.Api.SafeUnitIdentity("player")
end

local function IndexCharacterHouse(compactKey, fullName, surname, houseId)
    local db = ns.DB.GetAccountDB()
    local charRec = db.characters[compactKey]
    if not charRec then
        local first, sur = ns.Api.SplitFullName(fullName)
        charRec = {
            fullName = fullName,
            firstName = first,
            surname = surname or sur,
            lastSeenTs = Now(),
        }
        db.characters[compactKey] = charRec
    end
    charRec.houseId = houseId
end

local function BumpAndSign(house, signingKey, signerFullName)
    house.manifestVersion = (house.manifestVersion or 0) + 1
    house.updatedAt = Now()
    house.lastSigner = signerFullName
    if signingKey and signingKey ~= "" then
        house.signature = ns.Crypto.SignManifest(house, signingKey)
    end
end

-- ============================================================
-- Queries
-- ============================================================
function House.GetHouse(houseId)
    if not houseId then return nil end
    return ns.DB.GetAccountDB().houses[houseId]
end

function House.GetMyHouse()
    local cdb = ns.DB.GetCharDB()
    if not cdb.myHouseId then return nil end
    return House.GetHouse(cdb.myHouseId)
end

function House.GetMySigningKey()
    return ns.DB.GetCharDB().housePrivateKey
end

function House.GetMyPasswordHash()
    return ns.DB.GetCharDB().housePasswordHash
end

function House.FindHousesBySurname(surname)
    local key = ns.Api.NormalizeSurnameKey(surname)
    if not key then return {} end
    local out = {}
    for _, h in pairs(ns.DB.GetAccountDB().houses) do
        if ns.Api.NormalizeSurnameKey(h.surname) == key then
            out[#out + 1] = h
        end
    end
    table.sort(out, function(a, b)
        return tostring(a.houseId) < tostring(b.houseId)
    end)
    return out
end

function House.GetMember(house, fullNameOrCompact)
    if not house or not house.members or not fullNameOrCompact then return nil end
    local key = ns.Api.CompactName(fullNameOrCompact)
    if not key then return nil end
    return house.members[key]
end

function House.GetCharacterVerificationState(fullName, optionalHouseId)
    local compactKey = ns.Api.CompactName(fullName)
    if not compactKey then return House.STATE.UNLINKED, nil, nil end

    -- Check preferred House first (e.g., player's own House)
    if optionalHouseId then
        local h = House.GetHouse(optionalHouseId)
        if h then
            if h.members and h.members[compactKey] then
                return House.STATE.VERIFIED, h.houseId, h.members[compactKey]
            end
            if h.denied and h.denied[compactKey] then
                return House.STATE.DENIED, h.houseId, h.denied[compactKey]
            end
        end
    end

    -- Check all known Houses (verified takes precedence over denied in another House)
    local deniedHouseId, deniedRec
    for houseId, h in pairs(ns.DB.GetAccountDB().houses) do
        if h.members and h.members[compactKey] then
            return House.STATE.VERIFIED, houseId, h.members[compactKey]
        end
        if not deniedHouseId and h.denied and h.denied[compactKey] then
            deniedHouseId = houseId
            deniedRec = h.denied[compactKey]
        end
    end

    if deniedHouseId then
        return House.STATE.DENIED, deniedHouseId, deniedRec
    end
    return House.STATE.UNLINKED, nil, nil
end

function House.CanVerify(house, actorFullName)
    if not house then return false end
    local actor = GetActorIdentity(actorFullName)
    if not actor or not actor.compactKey then return false end
    local mem = house.members and house.members[actor.compactKey]
    if not mem then return false end
    if mem.role == House.ROLE.PATRIARCH or mem.role == House.ROLE.ELDER then
        return true
    end
    if house.verifyPolicy == House.VERIFY_POLICY.ANY_VERIFIED_MEMBER and mem.role == House.ROLE.MEMBER then
        return true
    end
    return false
end

function House.IsPatriarch(house, actorFullName)
    if not house then return false end
    local actor = GetActorIdentity(actorFullName)
    if not actor or not actor.compactKey then return false end
    local mem = house.members and house.members[actor.compactKey]
    return mem ~= nil and mem.role == House.ROLE.PATRIARCH
end

function House.IsLeader(house, actorFullName)
    if not house then return false end
    local actor = GetActorIdentity(actorFullName)
    if not actor or not actor.compactKey then return false end
    local mem = house.members and house.members[actor.compactKey]
    return mem ~= nil and (mem.role == House.ROLE.PATRIARCH or mem.role == House.ROLE.ELDER)
end

-- ============================================================
-- Founding & Administration
-- ============================================================
function House.Found(displayName, channelName, channelPassword)
    local me = ns.Api.SafeUnitIdentity("player")
    if not me or not me.surname or me.surname == "" then
        return nil, "SURNAME_REQUIRED"
    end

    local cdb = ns.DB.GetCharDB()
    if cdb.myHouseId and House.GetHouse(cdb.myHouseId) then
        return nil, "ALREADY_IN_HOUSE"
    end

    local signingKey = ns.Crypto.GenerateSecret(me.fullName .. ":" .. tostring(me.guid or ""))
    local pubFingerprint = ns.Crypto.DerivePublicFingerprint(signingKey)
    local houseId = ns.Crypto.DeriveHouseId(me.surname, pubFingerprint)
    local defaultChan = SanitizeChannelName(channelName) or SanitizeChannelName("Fam" .. houseId:gsub("#", ""))

    local house = {
        houseId = houseId,
        surname = me.surname,
        displayName = (displayName and displayName ~= "") and displayName or ("House " .. me.surname),
        founderKey = me.compactKey,
        founderName = me.fullName,
        pubFingerprint = pubFingerprint,
        manifestVersion = 0,
        verifyPolicy = House.VERIFY_POLICY.LEADERS_ONLY,
        joinPolicy = House.JOIN_POLICY.INVITE_ONLY,
        channelName = defaultChan,
        members = {
            [me.compactKey] = {
                fullName = me.fullName,
                compactKey = me.compactKey,
                role = House.ROLE.PATRIARCH,
                relation = "Founder",
                relatedTo = nil,
                verifiedBy = me.fullName,
                verifiedAt = Now(),
            },
        },
        denied = {},
        diplomacy = {},
        pendingRequests = {},
        createdAt = Now(),
    }

    BumpAndSign(house, signingKey, me.fullName)

    ns.DB.GetAccountDB().houses[houseId] = house
    cdb.myHouseId = houseId
    cdb.housePrivateKey = signingKey
    cdb.houseChannelPassword = (channelPassword and channelPassword ~= "") and channelPassword or nil
    IndexCharacterHouse(me.compactKey, me.fullName, me.surname, houseId)
    House.MarkMemberOnline(me.fullName, true)

    ns.FireCallback("HOUSE_FOUNDED", houseId, house)
    ns.FireCallback("HOUSE_UPDATED", houseId, house)
    ns.RecordLog("HOUSE", "Founded " .. houseId .. " (" .. house.displayName .. ") ch=" .. tostring(house.channelName))
    return house, nil
end

function House.SetVerifyPolicy(policy, actorFullName)
    local house = House.GetMyHouse()
    if not house then return false, "NO_HOUSE" end
    if not House.IsPatriarch(house, actorFullName) then
        return false, "PATRIARCH_ONLY"
    end
    if policy ~= House.VERIFY_POLICY.LEADERS_ONLY and policy ~= House.VERIFY_POLICY.ANY_VERIFIED_MEMBER then
        return false, "INVALID_POLICY"
    end
    house.verifyPolicy = policy
    local actor = GetActorIdentity(actorFullName)
    BumpAndSign(house, House.GetMySigningKey(), actor and actor.fullName or nil)
    ns.FireCallback("HOUSE_UPDATED", house.houseId, house)
    return true
end

function House.SetHousePassword(password, joinPolicy, actorFullName)
    local house = House.GetMyHouse()
    if not house then return false, "NO_HOUSE" end
    if not House.IsPatriarch(house, actorFullName) then
        return false, "PATRIARCH_ONLY"
    end
    if not password or password == "" then
        ns.DB.GetCharDB().housePasswordHash = nil
        house.joinPolicy = House.JOIN_POLICY.INVITE_ONLY
    else
        local jp = joinPolicy or House.JOIN_POLICY.PASSWORD_APPROVAL
        if jp ~= House.JOIN_POLICY.PASSWORD_AUTO and jp ~= House.JOIN_POLICY.PASSWORD_APPROVAL then
            return false, "INVALID_JOIN_POLICY"
        end
        ns.DB.GetCharDB().housePasswordHash = ns.Crypto.HashPassword(house.houseId, password)
        house.joinPolicy = jp
    end
    local actor = GetActorIdentity(actorFullName)
    BumpAndSign(house, House.GetMySigningKey(), actor and actor.fullName or nil)
    ns.FireCallback("HOUSE_UPDATED", house.houseId, house)
    return true
end

function House.Rename(newDisplayName, actorFullName)
    local house = House.GetMyHouse()
    if not house then return false, "NO_HOUSE" end
    if not House.IsPatriarch(house, actorFullName) then
        return false, "PATRIARCH_ONLY"
    end
    local clean = (newDisplayName and tostring(newDisplayName):match("^%s*(.-)%s*$")) or ""
    if clean == "" then
        return false, "INVALID_DISPLAY_NAME"
    end
    if #clean > 40 then
        clean = clean:sub(1, 40)
    end
    house.displayName = clean
    local actor = GetActorIdentity(actorFullName)
    BumpAndSign(house, House.GetMySigningKey(), actor and actor.fullName or nil)
    ns.FireCallback("HOUSE_UPDATED", house.houseId, house)
    ns.RecordLog("HOUSE", "Renamed " .. house.houseId .. " to '" .. clean .. "'")
    return true, clean
end

function House.SetChannelConfig(channelName, channelPassword, actorFullName)
    local house = House.GetMyHouse()
    if not house then return false, "NO_HOUSE" end
    if not House.IsLeader(house, actorFullName) then
        return false, "LEADER_ONLY"
    end
    local clean = SanitizeChannelName(channelName)
    if not clean then return false, "INVALID_CHANNEL_NAME" end
    local oldChannel = house.channelName
    house.channelName = clean
    ns.DB.GetCharDB().houseChannelPassword = (channelPassword and channelPassword ~= "") and channelPassword or nil
    local actor = GetActorIdentity(actorFullName)
    BumpAndSign(house, House.GetMySigningKey(), actor and actor.fullName or nil)
    ns.FireCallback("HOUSE_UPDATED", house.houseId, house)
    ns.RecordLog("HOUSE", string.format("Changed channel for %s: '%s' -> '%s'", house.houseId, tostring(oldChannel), clean))
    return true, oldChannel, clean
end

-- ============================================================
-- Member Verification, Kinship Relations & Roles
-- ============================================================
function House.VerifyMember(targetFullName, opts, actorFullName)
    opts = opts or {}
    local house = House.GetMyHouse()
    if not house then return false, "NO_HOUSE" end
    if not House.CanVerify(house, actorFullName) then
        return false, "NOT_AUTHORIZED"
    end

    local first, surname = ns.Api.SplitFullName(targetFullName)
    if not first or not surname then
        return false, "FULL_NAME_REQUIRED"
    end
    if ns.Api.NormalizeSurnameKey(surname) ~= ns.Api.NormalizeSurnameKey(house.surname) then
        return false, "SURNAME_MISMATCH"
    end

    local fullName = ns.Api.BuildFullName(first, surname)
    local compactKey = ns.Api.CompactName(fullName)
    local actor = GetActorIdentity(actorFullName)
    local existing = house.members[compactKey]

    local role = opts.role or (existing and existing.role) or House.ROLE.MEMBER
    if role == House.ROLE.PATRIARCH and (not existing or existing.role ~= House.ROLE.PATRIARCH) then
        role = House.ROLE.MEMBER -- Patriarch promotion uses SetMemberRole explicitly
    end
    if role == House.ROLE.ELDER and not House.IsPatriarch(house, actorFullName) then
        role = House.ROLE.MEMBER
    end

    local member = {
        fullName = fullName,
        compactKey = compactKey,
        role = role,
        relation = NormalizeRelation(opts.relation) or (existing and existing.relation) or nil,
        relatedTo = (opts.relatedTo and opts.relatedTo ~= "") and opts.relatedTo or (existing and existing.relatedTo) or nil,
        mainName = (opts.mainName and opts.mainName ~= "") and opts.mainName or (existing and existing.mainName) or nil,
        verifiedBy = actor and actor.fullName or "Unknown",
        verifiedAt = existing and existing.verifiedAt or Now(),
    }

    house.members[compactKey] = member
    if house.denied then
        house.denied[compactKey] = nil
    end
    if house.pendingRequests then
        house.pendingRequests[compactKey] = nil
    end

    BumpAndSign(house, House.GetMySigningKey(), actor and actor.fullName or nil)
    IndexCharacterHouse(compactKey, fullName, surname, house.houseId)

    ns.FireCallback("MEMBER_VERIFIED", house.houseId, member)
    ns.FireCallback("HOUSE_UPDATED", house.houseId, house)
    ns.RecordLog("HOUSE", string.format("Verified %s (%s) in %s", fullName, tostring(member.relation or "Member"), house.houseId))
    return true, member
end

function House.SetMemberRelation(targetFullName, relation, relatedTo, actorFullName)
    local house = House.GetMyHouse()
    if not house then return false, "NO_HOUSE" end
    if not House.CanVerify(house, actorFullName) then
        return false, "NOT_AUTHORIZED"
    end
    local compactKey = ns.Api.CompactName(targetFullName)
    local mem = compactKey and house.members[compactKey]
    if not mem then return false, "MEMBER_NOT_FOUND" end

    mem.relation = NormalizeRelation(relation)
    mem.relatedTo = (relatedTo and relatedTo ~= "") and relatedTo or nil
    local actor = GetActorIdentity(actorFullName)
    BumpAndSign(house, House.GetMySigningKey(), actor and actor.fullName or nil)
    ns.FireCallback("HOUSE_UPDATED", house.houseId, house)
    return true, mem
end

local function CountPatriarchs(house)
    local n = 0
    if house and house.members then
        for _, m in pairs(house.members) do
            if m.role == House.ROLE.PATRIARCH then
                n = n + 1
            end
        end
    end
    return n
end

function House.SetMemberRole(targetFullName, newRole, actorFullName)
    local house = House.GetMyHouse()
    if not house then return false, "NO_HOUSE" end
    if not House.IsPatriarch(house, actorFullName) then
        return false, "PATRIARCH_ONLY"
    end
    if newRole ~= House.ROLE.PATRIARCH and newRole ~= House.ROLE.ELDER and newRole ~= House.ROLE.MEMBER then
        return false, "INVALID_ROLE"
    end
    local compactKey = ns.Api.CompactName(targetFullName)
    local mem = compactKey and house.members[compactKey]
    if not mem then return false, "MEMBER_NOT_FOUND" end

    -- Multiple co-founders (PATRIARCH) are allowed; never allow demoting the last remaining Patriarch.
    if mem.role == House.ROLE.PATRIARCH and newRole ~= House.ROLE.PATRIARCH then
        if CountPatriarchs(house) <= 1 then
            return false, "LAST_PATRIARCH"
        end
    end

    local actor = GetActorIdentity(actorFullName)
    mem.role = newRole
    BumpAndSign(house, House.GetMySigningKey(), actor and actor.fullName or nil)
    ns.FireCallback("HOUSE_UPDATED", house.houseId, house)
    return true, mem
end

function House.CanReclaimPatriarch(actorFullName)
    local house = House.GetMyHouse()
    if not house then return false end
    if House.IsPatriarch(house, actorFullName) then return false end
    local key = House.GetMySigningKey()
    if not key or key == "" then return false end
    if house.pubFingerprint and ns.Crypto.DerivePublicFingerprint(key) ~= house.pubFingerprint then
        return false
    end
    local actor = GetActorIdentity(actorFullName)
    if not actor or not actor.compactKey then return false end
    return house.members[actor.compactKey] ~= nil
end

function House.ReclaimPatriarchWithKey(actorFullName)
    local house = House.GetMyHouse()
    if not house then return false, "NO_HOUSE" end
    local key = House.GetMySigningKey()
    if not key or key == "" then
        return false, "NO_HOUSE_KEY"
    end
    local expectedFp = ns.Crypto.DerivePublicFingerprint(key)
    if house.pubFingerprint and house.pubFingerprint ~= expectedFp then
        return false, "KEY_FINGERPRINT_MISMATCH"
    end
    local actor = GetActorIdentity(actorFullName)
    if not actor or not actor.compactKey then
        return false, "NO_PLAYER_IDENTITY"
    end
    local mem = house.members[actor.compactKey]
    if not mem then
        return false, "MEMBER_NOT_FOUND"
    end
    mem.role = House.ROLE.PATRIARCH
    BumpAndSign(house, key, actor.fullName)
    ns.FireCallback("HOUSE_UPDATED", house.houseId, house)
    ns.RecordLog("HOUSE", "Reclaimed PATRIARCH role using local House signing key for " .. house.houseId)
    return true, mem
end

function House.RemoveMember(targetFullName, actorFullName)
    local house = House.GetMyHouse()
    if not house then return false, "NO_HOUSE" end
    if not House.IsLeader(house, actorFullName) then
        return false, "LEADER_ONLY"
    end
    local compactKey = ns.Api.CompactName(targetFullName)
    local mem = compactKey and house.members[compactKey]
    if not mem then return false, "MEMBER_NOT_FOUND" end
    if mem.role == House.ROLE.PATRIARCH then
        if not House.IsPatriarch(house, actorFullName) then
            return false, "PATRIARCH_ONLY"
        end
        if CountPatriarchs(house) <= 1 then
            return false, "LAST_PATRIARCH"
        end
    end
    if mem.role == House.ROLE.ELDER and not House.IsPatriarch(house, actorFullName) then
        return false, "PATRIARCH_ONLY"
    end

    house.members[compactKey] = nil
    local charRec = ns.DB.GetAccountDB().characters[compactKey]
    if charRec and charRec.houseId == house.houseId then
        charRec.houseId = nil
    end

    local actor = GetActorIdentity(actorFullName)
    BumpAndSign(house, House.GetMySigningKey(), actor and actor.fullName or nil)
    ns.FireCallback("HOUSE_UPDATED", house.houseId, house)
    return true
end

function House.MarkDenied(targetFullName, reason, actorFullName)
    local house = House.GetMyHouse()
    if not house then return false, "NO_HOUSE" end
    if not House.IsLeader(house, actorFullName) then
        return false, "LEADER_ONLY"
    end
    local compactKey = ns.Api.CompactName(targetFullName)
    if not compactKey then return false, "INVALID_NAME" end
    if house.members[compactKey] and house.members[compactKey].role == House.ROLE.PATRIARCH then
        return false, "CANNOT_DENY_PATRIARCH"
    end
    house.members[compactKey] = nil
    house.denied = house.denied or {}
    house.denied[compactKey] = {
        fullName = targetFullName,
        reason = reason or "Not affiliated",
        markedAt = Now(),
    }
    local actor = GetActorIdentity(actorFullName)
    BumpAndSign(house, House.GetMySigningKey(), actor and actor.fullName or nil)
    ns.FireCallback("HOUSE_UPDATED", house.houseId, house)
    return true
end

function House.UnmarkDenied(targetFullName, actorFullName)
    local house = House.GetMyHouse()
    if not house then return false, "NO_HOUSE" end
    if not House.IsLeader(house, actorFullName) then
        return false, "LEADER_ONLY"
    end
    local compactKey = ns.Api.CompactName(targetFullName)
    if not compactKey or not house.denied or not house.denied[compactKey] then
        return false, "NOT_DENIED"
    end
    house.denied[compactKey] = nil
    local actor = GetActorIdentity(actorFullName)
    BumpAndSign(house, House.GetMySigningKey(), actor and actor.fullName or nil)
    ns.FireCallback("HOUSE_UPDATED", house.houseId, house)
    return true
end

-- ============================================================
-- Direct Invite & Password-Challenge Join Flows
-- ============================================================
function House.CreateInvite(targetFullName, opts, actorFullName)
    opts = opts or {}
    local house = House.GetMyHouse()
    if not house then return nil, "NO_HOUSE" end
    if not House.CanVerify(house, actorFullName) then
        return nil, "NOT_AUTHORIZED"
    end
    local first, surname = ns.Api.SplitFullName(targetFullName)
    if not first or not surname then
        return nil, "FULL_NAME_REQUIRED"
    end
    if ns.Api.NormalizeSurnameKey(surname) ~= ns.Api.NormalizeSurnameKey(house.surname) then
        return nil, "SURNAME_MISMATCH"
    end
    local actor = GetActorIdentity(actorFullName)
    local invite = {
        inviteId = ns.Crypto.GenerateNonce(),
        houseId = house.houseId,
        houseDisplayName = house.displayName,
        surname = house.surname,
        targetFullName = ns.Api.BuildFullName(first, surname),
        relation = NormalizeRelation(opts.relation),
        relatedTo = opts.relatedTo,
        inviter = actor and actor.fullName or "Unknown",
        channelName = house.channelName,
        ts = Now(),
    }
    ns.FireCallback("HOUSE_INVITE_CREATED", invite)
    return invite, nil
end

function House.BuildPasswordJoinRequest(houseId, password, applicantFullName, nonce)
    local applicant = GetActorIdentity(applicantFullName)
    if not applicant or not applicant.surname then
        return nil, "SURNAME_REQUIRED"
    end
    if not houseId or not password or password == "" then
        return nil, "INVALID_ARGUMENT"
    end
    local useNonce = nonce or ns.Crypto.GenerateNonce()
    local pwHash = ns.Crypto.HashPassword(houseId, password)
    local challenge = ns.Crypto.ComputeChallenge(pwHash, useNonce, applicant.compactKey)
    return {
        houseId = houseId,
        applicantFullName = applicant.fullName,
        applicantCompactKey = applicant.compactKey,
        nonce = useNonce,
        challenge = challenge,
        ts = Now(),
    }, nil
end

function House.HandlePasswordJoinRequest(request, actorFullName)
    if type(request) ~= "table" then return false, "INVALID_REQUEST" end
    local house = House.GetMyHouse()
    if not house or house.houseId ~= request.houseId then
        return false, "WRONG_HOUSE"
    end
    if not House.CanVerify(house, actorFullName) then
        return false, "NOT_AUTHORIZED"
    end
    if house.joinPolicy == House.JOIN_POLICY.INVITE_ONLY then
        return false, "PASSWORD_JOIN_DISABLED"
    end
    local pwHash = House.GetMyPasswordHash()
    if not pwHash then
        return false, "NO_PASSWORD_CONFIGURED"
    end
    local first, surname = ns.Api.SplitFullName(request.applicantFullName)
    if not surname or ns.Api.NormalizeSurnameKey(surname) ~= ns.Api.NormalizeSurnameKey(house.surname) then
        return false, "SURNAME_MISMATCH"
    end
    local applicantKey = ns.Api.CompactName(request.applicantFullName)
    if not ns.Crypto.VerifyChallenge(pwHash, request.nonce, applicantKey, request.challenge) then
        return false, "INVALID_PASSWORD"
    end

    if house.joinPolicy == House.JOIN_POLICY.PASSWORD_AUTO then
        local ok, member = House.VerifyMember(request.applicantFullName, { role = House.ROLE.MEMBER }, actorFullName)
        return ok, ok and "AUTO_APPROVED" or member
    end

    house.pendingRequests = house.pendingRequests or {}
    house.pendingRequests[applicantKey] = {
        fullName = request.applicantFullName,
        compactKey = applicantKey,
        ts = Now(),
    }
    ns.FireCallback("HOUSE_JOIN_REQUEST", house.houseId, house.pendingRequests[applicantKey])
    return true, "PENDING_APPROVAL"
end

function House.ApprovePendingRequest(applicantFullName, opts, actorFullName)
    local house = House.GetMyHouse()
    if not house then return false, "NO_HOUSE" end
    local key = ns.Api.CompactName(applicantFullName)
    if not key or not house.pendingRequests or not house.pendingRequests[key] then
        return false, "REQUEST_NOT_FOUND"
    end
    local req = house.pendingRequests[key]
    return House.VerifyMember(req.fullName, opts, actorFullName)
end

function House.RejectPendingRequest(applicantFullName, actorFullName)
    local house = House.GetMyHouse()
    if not house then return false, "NO_HOUSE" end
    if not House.CanVerify(house, actorFullName) then
        return false, "NOT_AUTHORIZED"
    end
    local key = ns.Api.CompactName(applicantFullName)
    if not key or not house.pendingRequests or not house.pendingRequests[key] then
        return false, "REQUEST_NOT_FOUND"
    end
    house.pendingRequests[key] = nil
    ns.FireCallback("HOUSE_UPDATED", house.houseId, house)
    return true
end

function House.GetPendingRequests()
    local house = House.GetMyHouse()
    if not house or not house.pendingRequests then return {} end
    local list = {}
    for _, req in pairs(house.pendingRequests) do
        list[#list + 1] = req
    end
    table.sort(list, function(a, b) return (a.ts or 0) < (b.ts or 0) end)
    return list
end

-- ============================================================
-- House Key Backup / Restore (Adler-32 verified portable string)
-- ============================================================
function House.ExportKeyBackup()
    local house = House.GetMyHouse()
    local key = House.GetMySigningKey()
    if not house or not key or key == "" then
        return nil, "NO_HOUSE_KEY"
    end
    local body = "FLK1;" .. house.houseId .. ";" .. key
    return body .. "#" .. ns.Crypto.Adler32Hex(body), nil
end

function House.ImportKeyBackup(rawCode)
    if type(rawCode) ~= "string" then return false, "INVALID_CODE" end
    local trimmed = rawCode:match("^%s*(.-)%s*$")
    local body, csum = trimmed:match("^(.-)#(%x%x%x%x%x%x%x%x)$")
    if not body or not csum then
        return false, "BAD_FORMAT"
    end
    if ns.Crypto.Adler32Hex(body) ~= csum:lower() then
        return false, "BAD_CHECKSUM"
    end
    local ver, houseId, signingKey = body:match("^([^;]+);([^;]+);([^;]+)$")
    if ver ~= "FLK1" or not houseId or not signingKey or signingKey == "" then
        return false, "BAD_PAYLOAD"
    end

    local expectedFp = ns.Crypto.DerivePublicFingerprint(signingKey)
    local existing = House.GetHouse(houseId)
    if existing and existing.pubFingerprint and existing.pubFingerprint ~= expectedFp then
        return false, "KEY_FINGERPRINT_MISMATCH"
    end
    local sur = houseId:match("^([^#]+)#")
    if not sur or ns.Crypto.DeriveHouseId(sur, expectedFp) ~= houseId then
        return false, "HOUSE_ID_MISMATCH"
    end

    local cdb = ns.DB.GetCharDB()
    cdb.myHouseId = houseId
    cdb.housePrivateKey = signingKey
    ns.RecordLog("HOUSE", "Restored House signing key for " .. houseId)
    ns.FireCallback("HOUSE_KEY_RESTORED", houseId)
    return true, houseId
end

function House.JoinFromAcceptedManifest(houseId, channelPassword)
    if not houseId or houseId == "" then return false, "INVALID_HOUSE_ID" end
    local cdb = ns.DB.GetCharDB()
    cdb.myHouseId = houseId
    if channelPassword and channelPassword ~= "" then
        cdb.houseChannelPassword = channelPassword
    end
    if ns.ChatChannel and ns.ChatChannel.JoinHouseChannel then
        ns.ChatChannel.JoinHouseChannel()
    end
    ns.FireCallback("HOUSE_JOINED", houseId)
    return true, houseId
end

-- ============================================================
-- House Diplomacy (Same Faction: Verified Houses & Pre-House Characters)
-- & Sworn Enemy Feuds (Opposite Faction)
-- ============================================================
local function RemoveCharDiploByCompact(diploMap, targetCompact)
    if not diploMap or not targetCompact then return end
    local pfxLen = #House.CHAR_DIPLO_PREFIX
    local toRemove = {}
    for k in pairs(diploMap) do
        if type(k) == "string" and k:sub(1, pfxLen) == House.CHAR_DIPLO_PREFIX then
            local namePart = k:sub(pfxLen + 1)
            if ns.Api.CompactName(namePart) == targetCompact then
                toRemove[#toRemove + 1] = k
            end
        end
    end
    for i = 1, #toRemove do
        diploMap[toRemove[i]] = nil
    end
end

function House.SetDiplomacy(targetHouseIdOrName, status, actorFullName)
    local house = House.GetMyHouse()
    if not house then return false, "NO_HOUSE" end
    if not House.IsLeader(house, actorFullName) then
        return false, "LEADER_ONLY"
    end
    local raw = (type(targetHouseIdOrName) == "string" and targetHouseIdOrName:match("^%s*(.-)%s*$")) or ""
    if raw == "" or raw == house.houseId
        or raw:sub(1, #House.ENEMY_DIPLO_PREFIX) == House.ENEMY_DIPLO_PREFIX then
        return false, "INVALID_TARGET_HOUSE"
    end
    if status ~= House.DIPLOMACY.ALLIED and status ~= House.DIPLOMACY.NEUTRAL and status ~= House.DIPLOMACY.RIVAL then
        return false, "INVALID_DIPLOMACY"
    end

    house.diplomacy = house.diplomacy or {}
    local resolvedKey = raw
    local isVerifiedTarget = true

    if raw:find("#", 1, true) and raw:sub(1, #House.CHAR_DIPLO_PREFIX) ~= House.CHAR_DIPLO_PREFIX then
        -- Verified HouseId target (e.g. "Silva#A7F2")
        if status == House.DIPLOMACY.NEUTRAL then
            house.diplomacy[raw] = nil
        else
            house.diplomacy[raw] = status
        end
    else
        -- Character name target ("FirstName Surname" or "char:FirstName Surname")
        local charRaw = raw
        if charRaw:sub(1, #House.CHAR_DIPLO_PREFIX) == House.CHAR_DIPLO_PREFIX then
            charRaw = charRaw:sub(#House.CHAR_DIPLO_PREFIX + 1)
        end
        local first, sur = ns.Api.SplitFullName(charRaw)
        if not first or not sur then
            return false, "INVALID_TARGET_HOUSE"
        end
        local fullName = ns.Api.BuildFullName(first, sur)
        local ck = ns.Api.CompactName(fullName)
        if house.members and house.members[ck] then
            return false, "CANNOT_ALLY_OWN_HOUSE"
        end

        -- Auto-resolve to verified HouseId if this character already belongs to a verified House!
        local state, verifiedHid = House.GetCharacterVerificationState(fullName)
        RemoveCharDiploByCompact(house.diplomacy, ck)
        if state == House.STATE.VERIFIED and verifiedHid and verifiedHid ~= house.houseId then
            resolvedKey = verifiedHid
            isVerifiedTarget = true
            if status == House.DIPLOMACY.NEUTRAL then
                house.diplomacy[verifiedHid] = nil
            else
                house.diplomacy[verifiedHid] = status
            end
        else
            resolvedKey = House.CHAR_DIPLO_PREFIX .. fullName
            isVerifiedTarget = false
            if status ~= House.DIPLOMACY.NEUTRAL then
                house.diplomacy[resolvedKey] = status
            end
        end
    end

    local actor = GetActorIdentity(actorFullName)
    BumpAndSign(house, House.GetMySigningKey(), actor and actor.fullName or nil)
    ns.FireCallback("DIPLOMACY_UPDATED", resolvedKey, status)
    ns.FireCallback("HOUSE_UPDATED", house.houseId, house)
    return true, resolvedKey, isVerifiedTarget
end

function House.SetUnverifiedFamilyDiplomacy(surname, status, actorFullName)
    local house = House.GetMyHouse()
    if not house then return false, "NO_HOUSE" end
    if not House.IsLeader(house, actorFullName) then
        return false, "LEADER_ONLY"
    end
    local sk = ns.Api.NormalizeSurnameKey(surname)
    if not sk then return false, "INVALID_SURNAME" end
    if status ~= House.DIPLOMACY.ALLIED and status ~= House.DIPLOMACY.NEUTRAL and status ~= House.DIPLOMACY.RIVAL then
        return false, "INVALID_DIPLOMACY"
    end

    house.diplomacy = house.diplomacy or {}
    local pfxLen = #House.CHAR_DIPLO_PREFIX
    local matched = {}
    for k in pairs(house.diplomacy) do
        if type(k) == "string" and k:sub(1, pfxLen) == House.CHAR_DIPLO_PREFIX then
            local fullName = k:sub(pfxLen + 1)
            local _, sur = ns.Api.SplitFullName(fullName)
            if sur and ns.Api.NormalizeSurnameKey(sur) == sk then
                matched[#matched + 1] = k
            end
        end
    end
    if #matched == 0 then
        return false, "NO_CONTACTS_FOR_SURNAME"
    end
    for i = 1, #matched do
        if status == House.DIPLOMACY.NEUTRAL then
            house.diplomacy[matched[i]] = nil
        else
            house.diplomacy[matched[i]] = status
        end
    end

    local actor = GetActorIdentity(actorFullName)
    BumpAndSign(house, House.GetMySigningKey(), actor and actor.fullName or nil)
    ns.FireCallback("DIPLOMACY_UPDATED", "unverified:" .. sk, status)
    ns.FireCallback("HOUSE_UPDATED", house.houseId, house)
    return true, status
end

function House.GetDiplomacy(targetHouseId)
    local house = House.GetMyHouse()
    if not house or not targetHouseId then
        return House.DIPLOMACY.NEUTRAL
    end
    local s = tostring(targetHouseId)
    if s:sub(1, #House.ENEMY_DIPLO_PREFIX) == House.ENEMY_DIPLO_PREFIX
        or s:sub(1, #House.CHAR_DIPLO_PREFIX) == House.CHAR_DIPLO_PREFIX then
        return House.DIPLOMACY.NEUTRAL
    end
    local st = house.diplomacy and house.diplomacy[targetHouseId]
    if st == House.DIPLOMACY.ALLIED or st == House.DIPLOMACY.RIVAL then
        return st
    end
    return House.DIPLOMACY.NEUTRAL
end

-- Resolves same-faction diplomacy for any character:
-- Returns (status, scope, verifiedHouseId) where scope is "HOUSE" | "CHARACTER" | "SURNAME_GROUP" | "NONE".
function House.GetCharacterDiplomacy(fullName, optionalHouseId)
    local house = optionalHouseId and House.GetHouse(optionalHouseId) or House.GetMyHouse()
    if not house or not fullName or fullName == "" then
        return House.DIPLOMACY.NEUTRAL, "NONE", nil
    end

    local state, verifiedHid = House.GetCharacterVerificationState(fullName)
    if state == House.STATE.VERIFIED and verifiedHid then
        local st = (house.diplomacy and house.diplomacy[verifiedHid]) or House.DIPLOMACY.NEUTRAL
        if st ~= House.DIPLOMACY.ALLIED and st ~= House.DIPLOMACY.RIVAL then
            st = House.DIPLOMACY.NEUTRAL
        end
        return st, "HOUSE", verifiedHid
    end

    local ck = ns.Api.CompactName(fullName)
    local _, sur = ns.Api.SplitFullName(fullName)
    local sk = sur and ns.Api.NormalizeSurnameKey(sur) or nil
    local pfxLen = #House.CHAR_DIPLO_PREFIX
    local surnameStatus = nil

    for k, v in pairs(house.diplomacy or {}) do
        if type(k) == "string" and k:sub(1, pfxLen) == House.CHAR_DIPLO_PREFIX
            and (v == House.DIPLOMACY.ALLIED or v == House.DIPLOMACY.RIVAL) then
            local cname = k:sub(pfxLen + 1)
            if ck and ns.Api.CompactName(cname) == ck then
                return v, "CHARACTER", nil
            end
            if sk then
                local _, csur = ns.Api.SplitFullName(cname)
                if csur and ns.Api.NormalizeSurnameKey(csur) == sk then
                    if v == House.DIPLOMACY.ALLIED or surnameStatus == nil then
                        surnameStatus = v
                    end
                end
            end
        end
    end

    if surnameStatus then
        return surnameStatus, "SURNAME_GROUP", nil
    end
    return House.DIPLOMACY.NEUTRAL, "NONE", nil
end

-- Returns a unified list of same-faction Houses + unverified surname groups built from char:* diplomacy entries.
function House.GetGroupedSameFactionFamilies(optionalHouseId)
    local db = ns.DB.GetAccountDB()
    local myHouse = optionalHouseId and House.GetHouse(optionalHouseId) or House.GetMyHouse()
    local myHid = myHouse and myHouse.houseId or nil
    local list = {}

    -- 1. All known Verified Houses
    for hid, h in pairs(db.houses or {}) do
        if hid ~= myHid then
            local dip = (myHouse and myHouse.diplomacy and myHouse.diplomacy[hid]) or House.DIPLOMACY.NEUTRAL
            if dip ~= House.DIPLOMACY.ALLIED and dip ~= House.DIPLOMACY.RIVAL then
                dip = House.DIPLOMACY.NEUTRAL
            end
            local members = House.GetVerifiedMembers(hid)
            list[#list + 1] = {
                verified = true,
                houseId = hid,
                groupKey = hid,
                displayName = h.displayName or hid,
                surname = h.surname,
                surnameKey = ns.Api.NormalizeSurnameKey(h.surname),
                diplomacy = dip,
                memberCount = #members,
                contacts = {},
            }
        end
    end

    -- 2. Group unverified char:<FirstName> <Surname> entries from myHouse.diplomacy by surname
    if myHouse and myHouse.diplomacy then
        local pfxLen = #House.CHAR_DIPLO_PREFIX
        local groups = {}
        for k, v in pairs(myHouse.diplomacy) do
            if type(k) == "string" and k:sub(1, pfxLen) == House.CHAR_DIPLO_PREFIX
                and (v == House.DIPLOMACY.ALLIED or v == House.DIPLOMACY.RIVAL) then
                local fullName = k:sub(pfxLen + 1)
                local _, sur = ns.Api.SplitFullName(fullName)
                local sk = sur and ns.Api.NormalizeSurnameKey(sur) or nil
                if sk then
                    local g = groups[sk]
                    if not g then
                        g = {
                            verified = false,
                            houseId = nil,
                            groupKey = "unverified:" .. sk,
                            displayName = sur .. " Family",
                            surname = sur,
                            surnameKey = sk,
                            diplomacy = v,
                            contacts = {},
                        }
                        groups[sk] = g
                    end
                    g.contacts[#g.contacts + 1] = fullName
                    if v == House.DIPLOMACY.ALLIED then
                        g.diplomacy = House.DIPLOMACY.ALLIED
                    end
                end
            end
        end

        for _, g in pairs(groups) do
            table.sort(g.contacts)
            g.memberCount = #g.contacts
            list[#list + 1] = g
        end
    end

    local ord = { ALLIED = 1, NEUTRAL = 2, RIVAL = 3 }
    table.sort(list, function(a, b)
        if a.diplomacy ~= b.diplomacy then
            return (ord[a.diplomacy] or 9) < (ord[b.diplomacy] or 9)
        end
        if a.verified ~= b.verified then
            return a.verified and not b.verified
        end
        return tostring(a.displayName) < tostring(b.displayName)
    end)
    return list
end

-- Auto-upgrades char:<FullName> diplomacy entries in myHouse to verifiedHouse.houseId
-- ONLY when that exact character is verified inside verifiedHouse.members (prevents namesake hijacking).
function House.ReconcileCharacterDiplomacyForHouse(verifiedHouse)
    if type(verifiedHouse) ~= "table" or not verifiedHouse.houseId or not verifiedHouse.members then
        return 0
    end
    local myHouse = House.GetMyHouse()
    if not myHouse or myHouse.houseId == verifiedHouse.houseId or not myHouse.diplomacy then
        return 0
    end

    local pfxLen = #House.CHAR_DIPLO_PREFIX
    local matchedKeys = {}
    local promotedStatus = nil

    for k, v in pairs(myHouse.diplomacy) do
        if type(k) == "string" and k:sub(1, pfxLen) == House.CHAR_DIPLO_PREFIX
            and (v == House.DIPLOMACY.ALLIED or v == House.DIPLOMACY.RIVAL) then
            local fullName = k:sub(pfxLen + 1)
            local ck = ns.Api.CompactName(fullName)
            if ck and verifiedHouse.members[ck] then
                matchedKeys[#matchedKeys + 1] = k
                if v == House.DIPLOMACY.ALLIED or promotedStatus == nil then
                    promotedStatus = v
                end
            end
        end
    end

    if #matchedKeys == 0 then
        return 0
    end

    for i = 1, #matchedKeys do
        myHouse.diplomacy[matchedKeys[i]] = nil
    end
    local existingHouseStatus = myHouse.diplomacy[verifiedHouse.houseId]
    if existingHouseStatus ~= House.DIPLOMACY.ALLIED then
        myHouse.diplomacy[verifiedHouse.houseId] = promotedStatus
    end

    local key = House.GetMySigningKey()
    if House.IsLeader(myHouse) and key and key ~= "" then
        local actor = GetActorIdentity()
        BumpAndSign(myHouse, key, actor and actor.fullName or nil)
    end

    ns.RecordLog("HOUSE", string.format(
        "Auto-upgraded %d character ally contact(s) to verified House %s (%s)",
        #matchedKeys, verifiedHouse.houseId, tostring(myHouse.diplomacy[verifiedHouse.houseId])
    ))
    ns.FireCallback("DIPLOMACY_UPDATED", verifiedHouse.houseId, myHouse.diplomacy[verifiedHouse.houseId])
    ns.FireCallback("HOUSE_UPDATED", myHouse.houseId, myHouse)
    return #matchedKeys
end

function House.SetEnemyFeud(surname, status, actorFullName)
    local house = House.GetMyHouse()
    if not house then return false, "NO_HOUSE" end
    if not House.IsLeader(house, actorFullName) then
        return false, "LEADER_ONLY"
    end
    local surnameKey = ns.Api.NormalizeSurnameKey(surname)
    if not surnameKey then
        return false, "INVALID_SURNAME"
    end
    local st = (status and tostring(status):upper()) or House.FEUD.SWORN_ENEMY
    if st == "CLEAR" or st == "NEUTRAL" then
        st = House.FEUD.NONE
    elseif st == "SWORN" or st == "NEMESIS" then
        st = House.FEUD.SWORN_ENEMY
    end
    if st ~= House.FEUD.NONE and st ~= House.FEUD.SWORN_ENEMY then
        return false, "INVALID_FEUD_STATUS"
    end

    house.diplomacy = house.diplomacy or {}
    local key = House.ENEMY_DIPLO_PREFIX .. surnameKey
    if st == House.FEUD.NONE then
        house.diplomacy[key] = nil
    else
        house.diplomacy[key] = House.FEUD.SWORN_ENEMY
    end

    local actor = GetActorIdentity(actorFullName)
    BumpAndSign(house, House.GetMySigningKey(), actor and actor.fullName or nil)
    ns.FireCallback("FEUD_UPDATED", surnameKey, st, house.houseId)
    ns.FireCallback("HOUSE_UPDATED", house.houseId, house)
    ns.RecordLog("HOUSE", string.format("Feud with '%s' set to %s", surnameKey, st))
    return true, st
end

function House.GetEnemyFeud(surname, optionalHouseId)
    local house = optionalHouseId and House.GetHouse(optionalHouseId) or House.GetMyHouse()
    local surnameKey = ns.Api.NormalizeSurnameKey(surname)
    if not house or not surnameKey or not house.diplomacy then
        return House.FEUD.NONE
    end
    local val = house.diplomacy[House.ENEMY_DIPLO_PREFIX .. surnameKey]
    if val == House.FEUD.SWORN_ENEMY then
        return House.FEUD.SWORN_ENEMY
    end
    return House.FEUD.NONE
end

function House.GetEnemyFeuds(optionalHouseId)
    local house = optionalHouseId and House.GetHouse(optionalHouseId) or House.GetMyHouse()
    local list = {}
    if not house or not house.diplomacy then return list end
    local pfxLen = #House.ENEMY_DIPLO_PREFIX
    for k, v in pairs(house.diplomacy) do
        if type(k) == "string" and k:sub(1, pfxLen) == House.ENEMY_DIPLO_PREFIX and v == House.FEUD.SWORN_ENEMY then
            local sk = k:sub(pfxLen + 1)
            if sk ~= "" then
                list[#list + 1] = { surnameKey = sk, status = v }
            end
        end
    end
    table.sort(list, function(a, b) return a.surnameKey < b.surnameKey end)
    return list
end

-- 2-Hop Allied Relation Discovery:
-- For an opposite-faction surname (isEnemy=true), checks which Allied Houses declared them SWORN_ENEMY
-- or suffered PvP kills from them in recent events.
-- For a same-faction House (isEnemy=false / houseId), checks which Allied Houses marked them RIVAL or ALLIED.
function House.GetAlliedRelationsForTarget(targetKeyOrSurname, opts)
    opts = opts or {}
    local myHouse = opts.houseId and House.GetHouse(opts.houseId) or House.GetMyHouse()
    if not myHouse or not myHouse.diplomacy then return {} end

    local db = ns.DB.GetAccountDB()
    local isEnemy = (opts.isEnemy ~= false)
    local includeRivals = opts.includeRivals == true
    local targetHouseId = opts.targetHouseId
    local surnameKey = nil
    if isEnemy then
        surnameKey = ns.Api.NormalizeSurnameKey(targetKeyOrSurname)
        if not surnameKey then return {} end
    else
        targetHouseId = targetHouseId or targetKeyOrSurname
        if not targetHouseId or targetHouseId == "" then return {} end
    end

    -- Collect Allied (and optionally Rival) Houses from myHouse.diplomacy
    local bridgeHouses = {}
    local pfxLen = #House.ENEMY_DIPLO_PREFIX
    for hid, status in pairs(myHouse.diplomacy) do
        if type(hid) == "string" and hid:sub(1, pfxLen) ~= House.ENEMY_DIPLO_PREFIX then
            if status == House.DIPLOMACY.ALLIED or (includeRivals and status == House.DIPLOMACY.RIVAL) then
                local h = db.houses[hid]
                if h and hid ~= targetHouseId then
                    bridgeHouses[#bridgeHouses + 1] = { house = h, status = status }
                end
            end
        end
    end

    if #bridgeHouses == 0 then return {} end

    -- For enemy targets, pre-count recent PvP kills by surnameKey against each bridge House's verified members
    local killsByAllyHouse = {}
    if isEnemy then
        for _, ev in pairs(db.events or {}) do
            if ev and ev.kind == "PVP_KILL_BY_ENEMY" then
                local evSk = ev.surnameKey or ns.Api.NormalizeSurnameKey(ev.surname)
                if evSk == surnameKey then
                    local victimKey = ns.Api.CompactName(ev.victim or ev.reporter or "")
                    if victimKey then
                        for i = 1, #bridgeHouses do
                            local bh = bridgeHouses[i].house
                            if bh.members and bh.members[victimKey] then
                                killsByAllyHouse[bh.houseId] = (killsByAllyHouse[bh.houseId] or 0) + 1
                            end
                        end
                    end
                end
            end
        end
    end

    local results = {}
    for i = 1, #bridgeHouses do
        local bh = bridgeHouses[i].house
        local allyStatus = bridgeHouses[i].status
        if isEnemy then
            local feud = House.GetEnemyFeud(surnameKey, bh.houseId)
            local kills = killsByAllyHouse[bh.houseId] or 0
            if feud == House.FEUD.SWORN_ENEMY or kills > 0 then
                results[#results + 1] = {
                    allyHouseId = bh.houseId,
                    allyDisplayName = bh.displayName or bh.houseId,
                    allySurname = bh.surname,
                    allyStatus = allyStatus,
                    targetRelation = (feud == House.FEUD.SWORN_ENEMY) and House.FEUD.SWORN_ENEMY or "ATTACKED_ALLY",
                    isSwornEnemy = (feud == House.FEUD.SWORN_ENEMY),
                    killsAgainstAlly = kills,
                }
            end
        else
            local rel = bh.diplomacy and bh.diplomacy[targetHouseId]
            if rel == House.DIPLOMACY.RIVAL or rel == House.DIPLOMACY.ALLIED then
                results[#results + 1] = {
                    allyHouseId = bh.houseId,
                    allyDisplayName = bh.displayName or bh.houseId,
                    allySurname = bh.surname,
                    allyStatus = allyStatus,
                    targetRelation = rel,
                    isSwornEnemy = false,
                    killsAgainstAlly = 0,
                }
            end
        end
    end

    local relRank = { SWORN_ENEMY = 1, ATTACKED_ALLY = 2, RIVAL = 3, ALLIED = 4 }
    table.sort(results, function(a, b)
        local ra = relRank[a.targetRelation] or 9
        local rb = relRank[b.targetRelation] or 9
        if ra ~= rb then return ra < rb end
        if a.killsAgainstAlly ~= b.killsAgainstAlly then
            return a.killsAgainstAlly > b.killsAgainstAlly
        end
        return tostring(a.allyDisplayName) < tostring(b.allyDisplayName)
    end)
    return results
end

-- ============================================================
-- Remote Manifest Application (Zero-Trust Validation)
-- ============================================================
function House.ApplyRemoteManifest(manifest, senderFullName, isDirectFromSender)
    if type(manifest) ~= "table" or not manifest.houseId or not manifest.surname then
        return false, "INVALID_MANIFEST"
    end
    if type(manifest.pubFingerprint) ~= "string" or manifest.pubFingerprint == "" then
        return false, "MISSING_FINGERPRINT"
    end

    -- Verify houseId binds cryptographically to (surname, pubFingerprint)
    local expectedHouseId = ns.Crypto.DeriveHouseId(manifest.surname, manifest.pubFingerprint)
    if expectedHouseId ~= manifest.houseId then
        return false, "HOUSE_ID_MISMATCH"
    end

    local db = ns.DB.GetAccountDB()
    local existing = db.houses[manifest.houseId]
    if existing and (manifest.manifestVersion or 0) <= (existing.manifestVersion or 0) then
        return false, "STALE_VERSION"
    end
    if existing and existing.pubFingerprint ~= manifest.pubFingerprint then
        return false, "FINGERPRINT_MISMATCH"
    end

    -- If this is our own House and we hold the signing key, cryptographically verify signature!
    local cdb = ns.DB.GetCharDB()
    if cdb.myHouseId == manifest.houseId and cdb.housePrivateKey then
        if not ns.Crypto.VerifyManifestSignature(manifest, cdb.housePrivateKey) then
            return false, "INVALID_SIGNATURE"
        end
    elseif existing and isDirectFromSender then
        -- Direct update from WoW server-authenticated sender: sender must be authorized in existing House
        if not House.CanVerify(existing, senderFullName) then
            return false, "UNAUTHORIZED_SENDER"
        end
    elseif not existing and isDirectFromSender and senderFullName then
        -- Brand new House sent directly: sender must be a verified member/founder in the manifest
        local senderKey = ns.Api.CompactName(senderFullName)
        if not (manifest.members and senderKey and manifest.members[senderKey]) then
            return false, "SENDER_NOT_IN_MANIFEST"
        end
    end

    -- Deep-enough copy to avoid shared table mutation
    local stored = {
        houseId = manifest.houseId,
        surname = manifest.surname,
        displayName = manifest.displayName or ("House " .. manifest.surname),
        founderKey = manifest.founderKey,
        founderName = manifest.founderName,
        pubFingerprint = manifest.pubFingerprint,
        manifestVersion = manifest.manifestVersion or 1,
        verifyPolicy = manifest.verifyPolicy or House.VERIFY_POLICY.LEADERS_ONLY,
        joinPolicy = manifest.joinPolicy or House.JOIN_POLICY.INVITE_ONLY,
        channelName = manifest.channelName,
        signature = manifest.signature,
        lastSigner = manifest.lastSigner,
        updatedAt = manifest.updatedAt or Now(),
        members = {},
        denied = {},
        diplomacy = {},
        pendingRequests = existing and existing.pendingRequests or {},
    }

    if type(manifest.members) == "table" then
        for k, m in pairs(manifest.members) do
            stored.members[k] = {
                fullName = m.fullName,
                compactKey = k,
                role = m.role or House.ROLE.MEMBER,
                relation = m.relation,
                relatedTo = m.relatedTo,
                mainName = m.mainName,
                verifiedBy = m.verifiedBy,
                verifiedAt = m.verifiedAt,
            }
            IndexCharacterHouse(k, m.fullName, stored.surname, stored.houseId)
        end
    end
    if type(manifest.denied) == "table" then
        for k, d in pairs(manifest.denied) do
            stored.denied[k] = d
        end
    end
    if type(manifest.diplomacy) == "table" then
        for k, v in pairs(manifest.diplomacy) do
            stored.diplomacy[k] = v
        end
    end

    db.houses[stored.houseId] = stored
    House.ReconcileCharacterDiplomacyForHouse(stored)
    ns.FireCallback("HOUSE_UPDATED", stored.houseId, stored)
    return true, stored
end

-- ============================================================
-- Roster & Online Presence Helpers (used by ExtensionAPI / Sync)
-- ============================================================
function House.GetVerifiedMembers(houseId)
    local house = houseId and House.GetHouse(houseId) or House.GetMyHouse()
    if not house or not house.members then return {} end
    local list = {}
    for _, m in pairs(house.members) do
        list[#list + 1] = m
    end
    table.sort(list, function(a, b)
        if a.role ~= b.role then
            local order = { PATRIARCH = 1, ELDER = 2, MEMBER = 3 }
            return (order[a.role] or 9) < (order[b.role] or 9)
        end
        return tostring(a.fullName) < tostring(b.fullName)
    end)
    return list
end

function House.MarkMemberOnline(fullName, isOnline)
    local key = ns.Api.CompactName(fullName)
    if not key then return end
    if isOnline then
        local wasOnline = onlineMembers[key] ~= nil
        onlineMembers[key] = Now()
        if not wasOnline then
            ns.FireCallback("MEMBER_ONLINE", fullName, key)
        end
    else
        onlineMembers[key] = nil
    end
end

function House.GetOnlineMembers(houseId, maxAgeSeconds)
    local house = houseId and House.GetHouse(houseId) or House.GetMyHouse()
    if not house or not house.members then return {} end
    local now = Now()
    local ttl = maxAgeSeconds or 600
    local list = {}
    for key, m in pairs(house.members) do
        local seen = onlineMembers[key]
        if seen and (now - seen) <= ttl then
            list[#list + 1] = m
        end
    end
    table.sort(list, function(a, b)
        return tostring(a.fullName) < tostring(b.fullName)
    end)
    return list
end
