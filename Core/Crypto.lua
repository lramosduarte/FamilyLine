local _, ns = ...

local Crypto = {}
ns.Crypto = Crypto

local bitlib = _G.bit or _G.bit32
if not bitlib and require then
    local ok, mod = pcall(require, "bit")
    if ok and mod then bitlib = mod end
end

local band = bitlib.band
local bor = bitlib.bor
local bxor = bitlib.bxor
local bnot = bitlib.bnot
local rshift = bitlib.rshift
local lshift = bitlib.lshift

local function u32(x)
    x = x % 4294967296
    if x < 0 then x = x + 4294967296 end
    return x
end

local function ror(x, n)
    return u32(bor(rshift(x, n), lshift(x, 32 - n)))
end

-- ============================================================
-- Adler-32 (8-char lowercase hex) — used for wire framing
-- ============================================================
function Crypto.Adler32Hex(str)
    str = tostring(str or "")
    local a, b = 1, 0
    local MOD = 65521
    for i = 1, #str do
        a = (a + string.byte(str, i)) % MOD
        b = (b + a) % MOD
    end
    return string.format("%08x", b * 65536 + a)
end

-- ============================================================
-- Pure-Lua FIPS 180-4 SHA-256
-- ============================================================
local SHA256_K = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local function SHA256Raw(msg)
    msg = tostring(msg or "")
    local len = #msg
    local bitLenHi = math.floor(len / 536870912) -- floor((len * 8) / 2^32)
    local bitLenLo = (len * 8) % 4294967296

    -- Pad message: 0x80, zero bytes to 56 mod 64, then 64-bit big-endian bit length
    local padZeroCount = (55 - len) % 64
    local padded = msg
        .. "\128"
        .. string.rep("\0", padZeroCount)
        .. string.char(
            math.floor(bitLenHi / 16777216) % 256,
            math.floor(bitLenHi / 65536) % 256,
            math.floor(bitLenHi / 256) % 256,
            bitLenHi % 256,
            math.floor(bitLenLo / 16777216) % 256,
            math.floor(bitLenLo / 65536) % 256,
            math.floor(bitLenLo / 256) % 256,
            bitLenLo % 256
        )

    local h0 = 0x6a09e667
    local h1 = 0xbb67ae85
    local h2 = 0x3c6ef372
    local h3 = 0xa54ff53a
    local h4 = 0x510e527f
    local h5 = 0x9b05688c
    local h6 = 0x1f83d9ab
    local h7 = 0x5be0cd19

    local w = {}
    for offset = 1, #padded, 64 do
        for i = 0, 15 do
            local j = offset + i * 4
            local b1, b2, b3, b4 = string.byte(padded, j, j + 3)
            w[i + 1] = b1 * 16777216 + b2 * 65536 + b3 * 256 + b4
        end
        for i = 17, 64 do
            local w15 = w[i - 15]
            local s0 = bxor(ror(w15, 7), ror(w15, 18), rshift(w15, 3))
            local w2 = w[i - 2]
            local s1 = bxor(ror(w2, 17), ror(w2, 19), rshift(w2, 10))
            w[i] = u32(w[i - 16] + u32(s0) + w[i - 7] + u32(s1))
        end

        local a, b, c, d, e, f, g, h = h0, h1, h2, h3, h4, h5, h6, h7
        for i = 1, 64 do
            local S1 = u32(bxor(ror(e, 6), ror(e, 11), ror(e, 25)))
            local ch = u32(bxor(band(e, f), band(bnot(e), g)))
            local temp1 = u32(h + S1 + ch + SHA256_K[i] + w[i])
            local S0 = u32(bxor(ror(a, 2), ror(a, 13), ror(a, 22)))
            local maj = u32(bxor(band(a, b), band(a, c), band(b, c)))
            local temp2 = u32(S0 + maj)

            h = g
            g = f
            f = e
            e = u32(d + temp1)
            d = c
            c = b
            b = a
            a = u32(temp1 + temp2)
        end

        h0 = u32(h0 + a)
        h1 = u32(h1 + b)
        h2 = u32(h2 + c)
        h3 = u32(h3 + d)
        h4 = u32(h4 + e)
        h5 = u32(h5 + f)
        h6 = u32(h6 + g)
        h7 = u32(h7 + h)
    end

    local words = { h0, h1, h2, h3, h4, h5, h6, h7 }
    local bytes = {}
    for i = 1, 8 do
        local v = words[i]
        bytes[#bytes + 1] = string.char(
            math.floor(v / 16777216) % 256,
            math.floor(v / 65536) % 256,
            math.floor(v / 256) % 256,
            v % 256
        )
    end
    return table.concat(bytes)
end

local function ToHex(raw)
    local out = {}
    for i = 1, #raw do
        out[i] = string.format("%02x", string.byte(raw, i))
    end
    return table.concat(out)
end

function Crypto.SHA256(msg)
    return ToHex(SHA256Raw(msg))
end

-- ============================================================
-- RFC 2104 HMAC-SHA256 (lowercase hex)
-- ============================================================
function Crypto.HMAC(key, msg)
    key = tostring(key or "")
    msg = tostring(msg or "")
    if #key > 64 then
        key = SHA256Raw(key)
    end
    if #key < 64 then
        key = key .. string.rep("\0", 64 - #key)
    end
    local opad = {}
    local ipad = {}
    for i = 1, 64 do
        local kb = string.byte(key, i)
        opad[i] = string.char(bxor(kb, 0x5c))
        ipad[i] = string.char(bxor(kb, 0x36))
    end
    local inner = SHA256Raw(table.concat(ipad) .. msg)
    return ToHex(SHA256Raw(table.concat(opad) .. inner))
end

-- ============================================================
-- House Identity, Password Challenge & Manifest Signing Helpers
-- ============================================================
local BASE32_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789" -- unambiguous 32-char set

local secretSeq = 0
function Crypto.GenerateSecret(entropy)
    secretSeq = secretSeq + 1
    local t = (ns.Api and ns.Api.GetServerTime and ns.Api.GetServerTime()) or 0
    local clk = (ns.Api and ns.Api.GetTime and ns.Api.GetTime()) or 0
    local rnd = math.random(1, 2147483646)
    local material = string.format("FL_SEC:%d:%d:%.6f:%d:%s", secretSeq, t, clk, rnd, tostring(entropy or ""))
    return Crypto.SHA256(material):sub(1, 32)
end

function Crypto.GenerateNonce()
    return Crypto.GenerateSecret("nonce"):sub(1, 16)
end

function Crypto.DerivePublicFingerprint(signingKey)
    return Crypto.SHA256("FL_PUB_V1:" .. tostring(signingKey or "")):sub(1, 32)
end

function Crypto.DeriveHouseId(surnameDisplay, pubFingerprint)
    local cleanSurname = (tostring(surnameDisplay or ""):match("^%s*(.-)%s*$"))
    local digest = SHA256Raw("FL_HID_V1:" .. cleanSurname:lower() .. ":" .. tostring(pubFingerprint or ""))
    local code = {}
    for i = 1, 4 do
        local idx = (string.byte(digest, i) % #BASE32_ALPHABET) + 1
        code[i] = BASE32_ALPHABET:sub(idx, idx)
    end
    return cleanSurname .. "#" .. table.concat(code)
end

function Crypto.HashPassword(houseId, password)
    return Crypto.SHA256("FL_PW_V1:" .. tostring(houseId or "") .. ":" .. tostring(password or ""))
end

function Crypto.ComputeChallenge(passwordHash, nonce, applicantCompactKey)
    local payload = tostring(nonce or "") .. ":" .. tostring(applicantCompactKey or "")
    return Crypto.HMAC(passwordHash, payload)
end

function Crypto.VerifyChallenge(passwordHash, nonce, applicantCompactKey, providedChallenge)
    if not passwordHash or passwordHash == "" or not providedChallenge then
        return false
    end
    local expected = Crypto.ComputeChallenge(passwordHash, nonce, applicantCompactKey)
    return expected == providedChallenge
end

local function SortedKeys(tbl)
    local keys = {}
    if type(tbl) == "table" then
        for k in pairs(tbl) do
            keys[#keys + 1] = tostring(k)
        end
        table.sort(keys)
    end
    return keys
end

-- Deterministic canonical serialization of a House Manifest for signing/verification.
function Crypto.CanonicalizeManifest(house)
    if type(house) ~= "table" then return "" end
    local parts = {
        "v1",
        tostring(house.houseId or ""),
        tostring(house.surname or ""),
        tostring(house.displayName or ""),
        tostring(house.founderKey or ""),
        tostring(house.pubFingerprint or ""),
        tostring(house.manifestVersion or 0),
        tostring(house.verifyPolicy or ""),
        tostring(house.joinPolicy or ""),
        tostring(house.channelName or ""),
    }

    local memberKeys = SortedKeys(house.members)
    local memParts = {}
    for i = 1, #memberKeys do
        local k = memberKeys[i]
        local m = house.members[k]
        if type(m) == "table" then
            memParts[#memParts + 1] = table.concat({
                k,
                tostring(m.fullName or ""),
                tostring(m.role or ""),
                tostring(m.relation or ""),
                tostring(m.relatedTo or ""),
                tostring(m.verifiedBy or ""),
            }, ":")
        end
    end
    parts[#parts + 1] = "M[" .. table.concat(memParts, ",") .. "]"

    local deniedKeys = SortedKeys(house.denied)
    parts[#parts + 1] = "D[" .. table.concat(deniedKeys, ",") .. "]"

    local diploKeys = SortedKeys(house.diplomacy)
    local diploParts = {}
    for i = 1, #diploKeys do
        local k = diploKeys[i]
        diploParts[#diploParts + 1] = k .. "=" .. tostring(house.diplomacy[k] or "")
    end
    parts[#parts + 1] = "P[" .. table.concat(diploParts, ",") .. "]"

    return table.concat(parts, "|")
end

-- Signs a House Manifest using HMAC-SHA256 with the House signing key (held only by authorized verifiers).
function Crypto.SignManifest(house, signingKey)
    local canonical = Crypto.CanonicalizeManifest(house)
    return Crypto.HMAC(signingKey, canonical)
end

function Crypto.VerifyManifestSignature(house, signingKey)
    if type(house) ~= "table" or not house.signature or not signingKey or signingKey == "" then
        return false
    end
    return Crypto.SignManifest(house, signingKey) == house.signature
end
