local _, ns = ...

local Tooltip = {}
ns.Tooltip = Tooltip

local hooked = false

local function ColorText(hexColor, text)
    return "|c" .. (hexColor or "ffffffff") .. tostring(text) .. "|r"
end

-- Pure, unit-testable builder returning minimal tooltip lines (max 2 core lines)
function Tooltip.BuildLines(ident)
    if not ident or not ident.surname then
        return {}
    end

    local lines = {}
    local settings = ns.DB and ns.DB.GetSettings() or {}

    if ident.isEnemy then
        local ledger = ns.Reputation and ns.Reputation.GetEnemyLedger(ident.surname)
        local tier = (ledger and ledger.tier) or ns.Reputation.GetEnemyTier(ns.Reputation.ENEMY_DEFAULT_SCORE)
        local wantedBadge = ""

        -- Query read-only external intel providers (enabled extensions only; each honors its own settings)
        if ns.Ext and ns.Ext.GetExternalIntelProviders then
            for _, providerFn in pairs(ns.Ext.GetExternalIntelProviders()) do
                local ok, intel = pcall(providerFn, ident)
                if ok and type(intel) == "table" then
                    if type(intel.tooltipBadge) == "string" and intel.tooltipBadge ~= "" then
                        wantedBadge = " " .. intel.tooltipBadge
                        break
                    elseif intel.isWanted and intel.showInTooltip ~= false then
                        wantedBadge = " " .. ColorText("ffff3333", "[WANTED]")
                        break
                    end
                end
            end
        end

        local header = string.format(
            ns.L.TIP_ENEMY_HEADER_FMT,
            ident.surname,
            ColorText(tier.color, tier.label),
            wantedBadge
        )
        local myFeud = ns.House and ns.House.GetEnemyFeud and ns.House.GetEnemyFeud(ident.surname)
        if myFeud == ns.House.FEUD.SWORN_ENEMY then
            header = header .. " " .. ColorText("ffff2222", ns.L.TIP_SWORN_ENEMY)
        end
        lines[#lines + 1] = { left = header, r = 0.9, g = 0.9, b = 0.9 }

        if ns.House and ns.House.GetAlliedRelationsForTarget then
            local alliedRels = ns.House.GetAlliedRelationsForTarget(ident.surname, { isEnemy = true })
            local swornAllies = {}
            for i = 1, #alliedRels do
                if alliedRels[i].isSwornEnemy then
                    swornAllies[#swornAllies + 1] = alliedRels[i].allyDisplayName
                end
            end
            if #swornAllies > 0 then
                local names = table.concat(swornAllies, ", ", 1, math.min(2, #swornAllies))
                if #swornAllies > 2 then
                    names = names .. string.format(" (+%d)", #swornAllies - 2)
                end
                lines[#lines + 1] = {
                    left = string.format(ns.L.TIP_ALLY_SWORN_ENEMY_FMT, names),
                    r = 1.0, g = 0.42, b = 0.35,
                }
            end
        end

        local wkKills = (ledger and ledger.weekly and ledger.weekly.killsAgainstFaction) or 0
        if wkKills > 0 then
            local wkHouse = (ledger.weekly.killsAgainstMyHouse) or 0
            local wkLine = string.format(ns.L.TIP_WEEKLY_KILLS_FMT, wkKills)
            if wkHouse > 0 then
                wkLine = wkLine .. string.format(ns.L.TIP_WEEKLY_HOUSE_FMT, wkHouse)
            end
            lines[#lines + 1] = { left = wkLine, r = 1.0, g = 0.55, b = 0.45 }
        end
    else
        local state, houseId, memberRec = ns.House.GetCharacterVerificationState(ident.fullName)
        if state == ns.House.STATE.VERIFIED and houseId then
            local house = ns.House.GetHouse(houseId)
            local houseLabel = (house and house.displayName) or ("House " .. ident.surname)
            local diplo = ns.House.GetDiplomacy(houseId)
            local badge = ColorText("ff33ff66", ns.L.TIP_VERIFIED)
            if diplo == ns.House.DIPLOMACY.ALLIED then
                badge = ColorText("ff33ccff", ns.L.TIP_VERIFIED_ALLIED)
            elseif diplo == ns.House.DIPLOMACY.RIVAL then
                badge = ColorText("ffff5555", ns.L.TIP_VERIFIED_RIVAL)
            end

            local repSum = ns.Reputation and ns.Reputation.GetSameFactionSummary(houseId)
            local tierStr = ""
            if repSum and repSum.uniqueAuthors > 0 then
                tierStr = " - " .. ColorText(repSum.tier.color, repSum.tier.label)
            end

            lines[#lines + 1] = {
                left = string.format("%s %s%s", houseLabel, badge, tierStr),
                r = 0.9, g = 0.95, b = 1.0,
            }

            if memberRec and memberRec.relation then
                local relText = memberRec.relation .. (memberRec.relatedTo and (" of " .. memberRec.relatedTo) or "")
                lines[#lines + 1] = { left = relText, r = 0.72, g = 0.85, b = 0.95 }
            end
        elseif state == ns.House.STATE.DENIED then
            lines[#lines + 1] = {
                left = string.format(ns.L.TIP_SURNAME_DENIED_FMT, ident.surname, ColorText("ffff4444", ns.L.TIP_DENIED)),
                r = 0.9, g = 0.5, b = 0.5,
            }
        else
            local charDip, charScope
            if ns.House.GetCharacterDiplomacy then
                charDip, charScope = ns.House.GetCharacterDiplomacy(ident.fullName)
            end
            if charDip == ns.House.DIPLOMACY.ALLIED and charScope == "CHARACTER" then
                lines[#lines + 1] = {
                    left = string.format(ns.L.TIP_SURNAME_CONTACT_FMT, ident.surname, ColorText("ff33ccff", ns.L.TIP_ALLIED_CONTACT)),
                    r = 0.75, g = 0.92, b = 1.0,
                }
            elseif charDip == ns.House.DIPLOMACY.RIVAL and charScope == "CHARACTER" then
                lines[#lines + 1] = {
                    left = string.format(ns.L.TIP_SURNAME_CONTACT_FMT, ident.surname, ColorText("ffff8833", ns.L.TIP_RIVAL_CONTACT)),
                    r = 1.0, g = 0.72, b = 0.5,
                }
            elseif charDip == ns.House.DIPLOMACY.ALLIED and charScope == "SURNAME_GROUP" then
                lines[#lines + 1] = {
                    left = string.format(ns.L.TIP_SURNAME_GROUP_ALLY_FMT, ident.surname),
                    r = 0.58, g = 0.82, b = 0.92,
                }
            elseif charDip == ns.House.DIPLOMACY.RIVAL and charScope == "SURNAME_GROUP" then
                lines[#lines + 1] = {
                    left = string.format(ns.L.TIP_SURNAME_GROUP_RIVAL_FMT, ident.surname),
                    r = 0.9, g = 0.62, b = 0.45,
                }
            elseif settings.showUnverifiedTooltip ~= false then
                lines[#lines + 1] = {
                    left = string.format(ns.L.TIP_SURNAME_UNVERIFIED_FMT, ident.surname),
                    r = 0.65, g = 0.65, b = 0.65,
                }
            end
        end
    end

    return lines
end

function Tooltip.OnUnitTooltip(tooltip)
    if not tooltip or not tooltip.GetUnit or not tooltip.AddLine then return end
    local _, unit = tooltip:GetUnit()
    if not unit then return end

    local ident = ns.Api.SafeUnitIdentity(unit)
    if not ident or not ident.surname then return end

    local lines = Tooltip.BuildLines(ident)
    for i = 1, #lines do
        local ln = lines[i]
        tooltip:AddLine(ln.left, ln.r or 1, ln.g or 1, ln.b or 1)
    end

    -- Invoke optional extension tooltip providers
    if ns.Ext and ns.Ext.GetTooltipProviders then
        local providers = ns.Ext.GetTooltipProviders()
        for i = 1, #providers do
            pcall(providers[i], tooltip, ident)
        end
    end
end

function Tooltip.Init()
    if hooked then return true end
    hooked = true

    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
        and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip)
            if tooltip == GameTooltip then
                Tooltip.OnUnitTooltip(tooltip)
            end
        end)
        return true
    elseif GameTooltip and GameTooltip.HookScript then
        GameTooltip:HookScript("OnTooltipSetUnit", function(tooltip)
            Tooltip.OnUnitTooltip(tooltip)
        end)
        return true
    end
    return false
end
