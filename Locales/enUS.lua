local _, ns = ...

ns.RegisterLocale("enUS", "English (US)", {
    ADDON_LOADED = "Loaded v%s (WoW: Forever). Type /fl help for commands.",
    HELP_HEADER = "FamilyLine v%s commands:",
    HELP_STATUS = "  /fl status - Show addon status, character identity, and database summary.",
    HELP_DEBUG = "  /fl debug [on|off] - Toggle debug logging.",
    HELP_LANG = "  /fl lang [AUTO|code] - Show or change active language.",
    HELP_VERSION = "  /fl version - Show addon version and active integrations.",
    STATUS_SUMMARY = "Identity: %s | House: %s | Houses: %d | Enemy Families: %d | Events: %d | Locale: %s",
    STATUS_NO_HOUSE = "None",
    DEBUG_ENABLED = "Debug logging enabled.",
    DEBUG_DISABLED = "Debug logging disabled.",
    LANG_CURRENT = "Active language: %s (preference: %s). Registered: %s",
    LANG_UPDATED = "Language preference set to %s (active: %s).",
    UNKNOWN_COMMAND = "Unknown command '%s'. Type /fl help for usage.",
    COMPARTMENT_CLICK = "FamilyLine v%s is active. Main UI arrives in Phase 5; use /fl status for now.",
})
