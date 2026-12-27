# AGENTS.md — FamilyLine_Locale_ptBR Satellite Language Pack

Local agent instructions for `FamilyLine_Locale_ptBR/`.

## Required Reading
1. [../specs/extensions/locales.md](../specs/extensions/locales.md) — Locale pack contract & parity rules.
2. [../Locales/enUS.lua](../Locales/enUS.lua) — Canonical English source keys.

## Owned Files
- `FamilyLine_Locale_ptBR.toc`
- `ptBR.lua` — Registers Brazilian Portuguese translations exclusively via `FamilyLineAPI.RegisterLocale("ptBR", ...)`.

## Strict Boundaries
- **100% Key Parity:** Every key in `Locales/enUS.lua` MUST exist in `ptBR.lua`, with zero orphan/unused keys.
- **Format Specifier Parity:** Every `%s` / `%d` placeholder count and order MUST match `Locales/enUS.lua` exactly (enforced by CI).
- **No Logic:** This addon only registers strings via `FamilyLineAPI` and never mutates Core state.

## Verification
```bash
luajit Tests/run_tests.lua
```
