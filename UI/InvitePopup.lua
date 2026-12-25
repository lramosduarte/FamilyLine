local _, ns = ...

local InvitePopup = {}
ns.InvitePopup = InvitePopup

local currentInvite = nil
local frame = nil

local function EnsureFrame()
    if frame then return frame end
    if not CreateFrame or not UIParent then return nil end

    local ok, f = pcall(CreateFrame, "Frame", "FamilyLineInvitePopup", UIParent, "BackdropTemplate")
    if not ok or not f then
        f = CreateFrame("Frame", "FamilyLineInvitePopup", UIParent)
    end
    if not f or not f.SetSize then return nil end

    f:SetSize(380, 102)
    f:SetPoint("TOP", UIParent, "TOP", 0, -240)
    f:SetFrameStrata("DIALOG")
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = false, edgeSize = 14,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        if f.SetBackdropColor then
            f:SetBackdropColor(0.05, 0.07, 0.11, 0.96)
        end
        if f.SetBackdropBorderColor then
            f:SetBackdropBorderColor(0.35, 0.72, 0.95, 0.95)
        end
    end

    f.titleText = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.titleText:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
    f.titleText:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -12)
    f.titleText:SetJustifyH("CENTER")

    f.detailText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.detailText:SetPoint("TOPLEFT", f.titleText, "BOTTOMLEFT", 0, -6)
    f.detailText:SetPoint("TOPRIGHT", f.titleText, "BOTTOMRIGHT", 0, -6)
    f.detailText:SetJustifyH("CENTER")

    local acceptBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    acceptBtn:SetSize(120, 24)
    acceptBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 52, 12)
    acceptBtn:SetText(ns.L.INVITE_BTN_ACCEPT)
    acceptBtn:SetScript("OnClick", function()
        InvitePopup.Respond(true)
    end)
    f.acceptBtn = acceptBtn

    local declineBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    declineBtn:SetSize(120, 24)
    declineBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -52, 12)
    declineBtn:SetText(ns.L.INVITE_BTN_DECLINE)
    declineBtn:SetScript("OnClick", function()
        InvitePopup.Respond(false)
    end)
    f.declineBtn = declineBtn

    f:Hide()
    frame = f
    return frame
end

function InvitePopup.GetCurrentInvite()
    return currentInvite
end

function InvitePopup.Dismiss()
    currentInvite = nil
    if frame and frame.Hide then
        frame:Hide()
    end
end

function InvitePopup.Show(invite)
    if type(invite) ~= "table" or not invite.houseId then return false end
    currentInvite = invite

    local L = ns.L
    local relBase = invite.relation and (invite.relation .. (invite.relatedTo and (" of " .. invite.relatedTo) or "")) or nil
    local relStr = relBase and string.format(L.INVITE_AS_REL_FMT, relBase) or ""
    local title = string.format(L.INVITE_TITLE_FMT, tostring(invite.houseDisplayName or invite.houseId))
    local detail = string.format(L.INVITE_DETAIL_FMT, tostring(invite.inviter or "A leader"), tostring(invite.houseId), relStr)

    local f = EnsureFrame()
    if f then
        f.titleText:SetText(title)
        f.detailText:SetText(detail)
        if f.acceptBtn then f.acceptBtn:SetText(L.INVITE_BTN_ACCEPT) end
        if f.declineBtn then f.declineBtn:SetText(L.INVITE_BTN_DECLINE) end
        f:Show()
    end
    ns.Print(title .. " - " .. detail)
    return true
end

function InvitePopup.Respond(accepted)
    local inv = currentInvite
    InvitePopup.Dismiss()
    if not inv then return false, "NO_ACTIVE_INVITE" end
    if not accepted then
        return true, "DECLINED"
    end
    if ns.Sync and ns.Sync.SendInviteAccept then
        local ok, err = ns.Sync.SendInviteAccept(inv)
        if ok then
            ns.Print(string.format(ns.L.INVITE_ACCEPTED_MSG, tostring(inv.houseDisplayName or inv.houseId)))
        end
        return ok, err
    end
    return false, "SYNC_NOT_READY"
end

function InvitePopup.Init()
    ns.RegisterCallback("HOUSE_INVITE_RECEIVED", function(inv)
        InvitePopup.Show(inv)
    end)
end
