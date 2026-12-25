local _, ns = ...

local Toast = {}
ns.Toast = Toast

Toast.AUTO_DISMISS_SECONDS = 8

local currentCtx = nil
local dismissToken = 0
local frame = nil

local function BuildPromptText(ctx)
    if not ctx or not ctx.primary then return "" end
    local L = ns.L
    local p = ctx.primary
    local hints = {}
    if ctx.isGanker then hints[#hints + 1] = L.TOAST_HINT_GANK end
    if ctx.isPack then hints[#hints + 1] = string.format(L.TOAST_HINT_PACK_FMT, #ctx.suspects) end
    local hintStr = (#hints > 0) and (" [" .. table.concat(hints, ", ") .. "]") or ""
    return string.format(
        L.TOAST_PROMPT_FMT,
        tostring(p.fullName),
        tostring(p.surname or "Unknown"),
        hintStr
    )
end

local function EnsureFrame()
    if frame then return frame end
    if not CreateFrame or not UIParent then return nil end

    local ok, f = pcall(CreateFrame, "Frame", "FamilyLinePvPToast", UIParent, "BackdropTemplate")
    if not ok or not f then
        f = CreateFrame("Frame", "FamilyLinePvPToast", UIParent)
    end
    if not f or not f.SetSize then
        return nil
    end

    f:SetSize(360, 88)
    f:SetPoint("TOP", UIParent, "TOP", 0, -140)
    f:SetFrameStrata("DIALOG")
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = false, edgeSize = 14,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        if f.SetBackdropColor then
            f:SetBackdropColor(0.08, 0.05, 0.06, 0.95)
        end
        if f.SetBackdropBorderColor then
            f:SetBackdropBorderColor(0.85, 0.3, 0.25, 0.95)
        end
    end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -10)
    title:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -10)
    title:SetJustifyH("CENTER")
    f.titleText = title

    local function MakeBtn(label, xOffset, mode)
        local btn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        btn:SetSize(102, 24)
        btn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", xOffset, 12)
        btn:SetText(label)
        btn:SetScript("OnClick", function()
            Toast.Confirm(mode)
        end)
        return btn
    end

    f.btnFair = MakeBtn(ns.L.TOAST_BTN_FAIR, 14, "FAIR")
    f.btnGank = MakeBtn(ns.L.TOAST_BTN_GANK, 129, "GANK")
    f.btnIgnore = MakeBtn(ns.L.TOAST_BTN_IGNORE, 244, "IGNORE")
    f:Hide()

    frame = f
    return frame
end

function Toast.GetCurrentContext()
    return currentCtx
end

function Toast.Dismiss()
    currentCtx = nil
    dismissToken = dismissToken + 1
    if frame and frame.Hide then
        frame:Hide()
    end
end

function Toast.Show(ctx)
    if not ctx or not ctx.primary or not ctx.primary.surname then
        return false
    end
    currentCtx = ctx
    dismissToken = dismissToken + 1
    local myToken = dismissToken

    local text = BuildPromptText(ctx)
    local f = EnsureFrame()
    if f and f.titleText and f.Show then
        f.titleText:SetText(text)
        if f.btnFair then f.btnFair:SetText(ns.L.TOAST_BTN_FAIR) end
        if f.btnGank then f.btnGank:SetText(ns.L.TOAST_BTN_GANK) end
        if f.btnIgnore then f.btnIgnore:SetText(ns.L.TOAST_BTN_IGNORE) end
        f:Show()
    end

    ns.FireCallback("TOAST_SHOWN", ctx, text)

    ns.Api.After(Toast.AUTO_DISMISS_SECONDS, function()
        if dismissToken == myToken then
            Toast.Dismiss()
        end
    end)
    return true, text
end

-- mode: "FAIR" | "GANK" | "KOS" | "IGNORE"
function Toast.Confirm(mode)
    local ctx = currentCtx
    if not ctx or not ctx.primary then
        Toast.Dismiss()
        return false, "NO_ACTIVE_TOAST"
    end

    Toast.Dismiss()
    local m = tostring(mode or "IGNORE"):upper()
    if m == "IGNORE" then
        return true, "IGNORED"
    end

    local tags = {}
    if m == "FAIR" then
        tags[#tags + 1] = "FairDuelist"
    elseif m == "GANK" then
        tags[#tags + 1] = ctx.isGanker and "Ganker" or "KoS"
        if ctx.isPack then
            tags[#tags + 1] = "Pack"
        end
    elseif m == "KOS" then
        tags[#tags + 1] = "KoS"
    end

    local ok, evId, rec = ns.Reputation.RecordPvPEvent({
        ts = ctx.ts,
        kind = "PVP_KILL_BY_ENEMY",
        source = "local",
        surname = ctx.primary.surname,
        killer = ctx.primary.fullName,
        victim = ctx.victim,
        zone = ctx.zone,
        tags = tags,
    })
    return ok, evId, rec
end

function Toast.Init()
    ns.RegisterCallback("PVP_DEATH_SUSPECTED", function(ctx)
        Toast.Show(ctx)
    end)
end
