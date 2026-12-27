local _, ns = ...

local ContextMenu = {}
ns.ContextMenu = ContextMenu

local hooked = false

ContextMenu.MENU_TAGS = {
    "MENU_UNIT_ENEMY_PLAYER",
    "MENU_UNIT_PLAYER",
    "MENU_UNIT_PARTY",
    "MENU_UNIT_RAID_PLAYER",
    "MENU_UNIT_FRIEND",
    "MENU_UNIT_COMMUNITIES_GUILD_MEMBER",
}

function ContextMenu.ResolveContext(tag, contextData)
    if type(contextData) ~= "table" then return nil end

    -- Prefer live unit inspection when available (handles enemy targets cleanly)
    local unit = ns.Api.SafeString(contextData.unit)
    if unit then
        local ident = ns.Api.SafeUnitIdentity(unit)
        if ident and ident.surname then
            return ident
        end
    end

    -- Fallback to name string (chat/friend/guild right-click)
    local rawName = ns.Api.SafeString(contextData.name)
    if not rawName then return nil end
    local first, surname = ns.Api.SplitFullName(rawName)
    if not first or not surname then return nil end

    local fullName = ns.Api.BuildFullName(first, surname)
    local compactKey = ns.Api.CompactName(fullName)
    local charRec = ns.DB.GetAccountDB().characters[compactKey]
    local isEnemy = (tag == "MENU_UNIT_ENEMY_PLAYER")
    if charRec and charRec.faction then
        local me = ns.Api.SafeUnitIdentity("player")
        if me and me.faction then
            isEnemy = (charRec.faction ~= me.faction)
        end
    end

    return {
        fullName = fullName,
        firstName = first,
        surname = surname,
        surnameKey = ns.Api.NormalizeSurnameKey(surname),
        compactKey = compactKey,
        class = charRec and charRec.class or nil,
        level = charRec and charRec.level or nil,
        guild = charRec and charRec.guild or nil,
        faction = charRec and charRec.faction or nil,
        lastZone = charRec and charRec.lastZone or nil,
        isEnemy = isEnemy,
        isFriend = not isEnemy,
    }
end

function ContextMenu.BuildMenuEntries(tag, rootDescription, contextData)
    if not rootDescription or not rootDescription.CreateButton then return false end
    local ctx = ContextMenu.ResolveContext(tag, contextData)
    if not ctx or not ctx.surname then return false end

    if rootDescription.CreateDivider then
        rootDescription:CreateDivider()
    end
    rootDescription:CreateButton(ns.L.CTX_INSPECT_FAMILY, function()
        if ns.DossierFrame and ns.DossierFrame.OpenForContext then
            ns.DossierFrame.OpenForContext(ctx)
        end
    end)

    -- Extension context menu actions
    if ns.Ext and ns.Ext.GetContextMenuActions then
        local actions = ns.Ext.GetContextMenuActions()
        for i = 1, #actions do
            local act = actions[i]
            local show = true
            if type(act.shouldShow) == "function" then
                local ok, res = pcall(act.shouldShow, ctx)
                show = ok and (res and true or false)
            end
            if show then
                local lbl = (act.locKey and ns.L[act.locKey]) or act.label
                rootDescription:CreateButton(lbl, function()
                    pcall(act.onClick, ctx)
                end)
            end
        end
    end
    return true
end

function ContextMenu.Init()
    if hooked then return true end
    if not (Menu and Menu.ModifyMenu) then
        return false
    end
    hooked = true
    for i = 1, #ContextMenu.MENU_TAGS do
        local tag = ContextMenu.MENU_TAGS[i]
        pcall(Menu.ModifyMenu, tag, function(_, rootDescription, contextData)
            ContextMenu.BuildMenuEntries(tag, rootDescription, contextData)
        end)
    end
    return true
end
