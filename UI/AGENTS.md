# AGENTS.md — FamilyLine Core UI (`UI/`)

Local agent instructions for `FamilyLine/UI/`.

## Required Reading
1. [../specs/specs.md](../specs/specs.md) — Master architecture & UI overview.
2. [../specs/modules/core-ui.md](../specs/modules/core-ui.md) — Core UI shell, extension slot host rules, and localization bindings.
3. [../specs/modules/extension-platform.md](../specs/modules/extension-platform.md) — Extension slot contracts (`MainTab`, `DossierSection`, `ContextMenuAction`, `TooltipProvider`, `EnemyFilter`, `EnemySortMode`, `SettingsOption`).

## Non-Negotiable Boundaries
- **Taint-Free Only:** Never hook legacy `UnitPopup_ShowMenu`; use `Menu.ModifyMenu` and `TooltipDataProcessor`.
- **Core UI Is a Host Shell:** Never hardcode extension tabs, filters, or checkboxes in `LedgerFrame.lua` or `Tooltip.lua`. Render all extension slots dynamically via `ns.Ext.*` with `pcall` fault isolation.
- **Safety Popups:** Destructive or privilege-sensitive actions (Patriarch promote/demote, member removal) MUST require confirmation and protect against accidental self-demotion.
- **English Only + Live Locale Binding:** All strings live in `Locales/enUS.lua` (with `FamilyLine_Locale_ptBR/ptBR.lua` parity) and must refresh live on `LOCALE_CHANGED`.

## Verification
```bash
luajit Tests/run_tests.lua
```
