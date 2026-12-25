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
    acceptBtn:SetText("Accept Invite")
    acceptBtn:SetScript("OnClick", function()
        InvitePopup.Respond(true)
    end)

    local declineBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    declineBtn:SetSize(120, 24)
    declineBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -52, 12)
    declineBtn:SetText("Decline")
    declineBtn:SetScript("OnClick", function()
        InvitePopup.Respond(false)
    end)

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

    local relStr = invite.relation and (" as " .. invite.relation .. (invite.relatedTo and (" of " .. invite.relatedTo) or "")) or ""
    local title = string.format("Family House Invite: %s", tostring(invite.houseDisplayName or invite.houseId))
    local detail = string.format("%s invited you to join (%s)%s.", tostring(invite.inviter or "A leader"), tostring(invite.houseId), relStr)

    local f = EnsureFrame()
    if f then
        f.titleText:SetText(title)
        f.detailText:SetText(detail)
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
            ns.Print("Accepted invite to " .. tostring(inv.houseDisplayName or inv.houseId) .. ". Waiting for House manifest...")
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
